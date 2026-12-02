import Foundation
import AVFoundation
import SwiftUI

@MainActor
final class SongLibraryStore: ObservableObject {
    @Published var songs: [SongItem] = []
    @Published var settings: PlaySettings = PlaySettings()
    @Published var isImporting: Bool = false
    @Published var importProgress: Double = 0.0
    @Published var importStatus: String = ""
    @Published var importError: String? = nil

    private let fileManager = FileManager.default
    private let rootDirectory: URL
    private let audioDirectory: URL
    private let libraryFileURL: URL
    private let settingsFileURL: URL

    private let paletteHexes = [
        "#8B5CF6", "#EC4899", "#06B6D4", "#F59E0B", "#10B981", "#EF4444", "#6366F1"
    ]

    init() {
        let resolvedRoot = Self.resolveWritableRootDirectory(fileManager: fileManager)
        rootDirectory = resolvedRoot
        audioDirectory = rootDirectory.appendingPathComponent("Audio", isDirectory: true)
        libraryFileURL = rootDirectory.appendingPathComponent("library.json")
        settingsFileURL = rootDirectory.appendingPathComponent("settings.json")

        ensureDirectories()
        loadSettings()
        loadLibraryAndEnsureDemos()
    }

    /// Selects a writable app data directory without assuming Documents is always writable.
    /// Avoids macOS Documents permission prompts and iPadOS Swift Playgrounds Documents sandbox errors.
    private static func resolveWritableRootDirectory(fileManager: FileManager) -> URL {
        var candidates: [URL] = []
        #if os(macOS)
        if let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSupport.appendingPathComponent("FretPulse", isDirectory: true))
        }
        if let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first {
            candidates.append(caches.appendingPathComponent("FretPulse", isDirectory: true))
        }
        #else
        if let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSupport.appendingPathComponent("FretPulse", isDirectory: true))
        }
        if let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            candidates.append(docs.appendingPathComponent("FretPulse", isDirectory: true))
        }
        if let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first {
            candidates.append(caches.appendingPathComponent("FretPulse", isDirectory: true))
        }
        #endif
        candidates.append(fileManager.temporaryDirectory.appendingPathComponent("FretPulse", isDirectory: true))

        for dir in candidates {
            do {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
                let probeURL = dir.appendingPathComponent(".write_probe")
                try Data("ok".utf8).write(to: probeURL, options: .atomic)
                try? fileManager.removeItem(at: probeURL)
                return dir
            } catch {
                continue
            }
        }

        return fileManager.temporaryDirectory.appendingPathComponent("FretPulse", isDirectory: true)
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
    }

    func audioURL(for song: SongItem) -> URL {
        audioDirectory.appendingPathComponent(song.audioFileName)
    }

    // MARK: - Persistence

    func saveSettings() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    private func loadSettings() {
        guard let data = try? Data(contentsOf: settingsFileURL),
              let decoded = try? JSONDecoder().decode(PlaySettings.self, from: data) else {
            return
        }
        settings = decoded
    }

    func saveLibrary() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(songs) {
            try? data.write(to: libraryFileURL, options: .atomic)
        }
    }

    private func loadLibraryAndEnsureDemos() {
        var loadedSongs: [SongItem] = []
        if let data = try? Data(contentsOf: libraryFileURL),
           let decoded = try? JSONDecoder().decode([SongItem].self, from: data) {
            loadedSongs = decoded
        }

        // Ensure all built-in demo songs exist and have their WAV files on disk
        var changed = false
        for spec in SynthDemoGenerator.demoSpecs {
            let expectedAudio = audioDirectory.appendingPathComponent(spec.fileName)
            let alreadyInLibrary = loadedSongs.contains(where: { $0.id == spec.id })
            let audioExists = fileManager.fileExists(atPath: expectedAudio.path)

            if !alreadyInLibrary || !audioExists {
                if let demoSong = try? SynthDemoGenerator.ensureDemoTrack(spec: spec, audioDirectory: audioDirectory) {
                    if !alreadyInLibrary {
                        loadedSongs.append(demoSong)
                        changed = true
                    }
                }
            }
        }

        songs = loadedSongs
        if changed || !fileManager.fileExists(atPath: libraryFileURL.path) {
            saveLibrary()
        }
    }

    // MARK: - Import User Audio + Auto-Chart

    func importAudioFile(from sourceURL: URL) {
        isImporting = true
        importProgress = 0.02
        importStatus = "Preparing audio file..."
        importError = nil

        let targetAudioDir = self.audioDirectory
        let accentHex = paletteHexes[songs.count % paletteHexes.count]
        let progressCallback: @Sendable (Double, String) -> Void = { [weak self] prog, status in
            Task { @MainActor [weak self] in
                self?.importProgress = prog
                self?.importStatus = status
            }
        }

        Task {
            do {
                let importedSong: SongItem = try await Task.detached(priority: .userInitiated) {
                    let hasAccess = sourceURL.startAccessingSecurityScopedResource()
                    defer {
                        if hasAccess {
                            sourceURL.stopAccessingSecurityScopedResource()
                        }
                    }

                    let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
                    let newID = UUID()
                    let localFileName = "\(newID.uuidString).\(ext)"
                    let destinationURL = targetAudioDir.appendingPathComponent(localFileName)

                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)

                    // Extract metadata title/artist if available
                    let rawBaseName = sourceURL.deletingPathExtension().lastPathComponent
                    var parsedTitle = rawBaseName.replacingOccurrences(of: "_", with: " ")
                    var parsedArtist = "Custom Import"

                    let asset = AVURLAsset(url: destinationURL)
                    if let commonMetadata = try? await asset.load(.commonMetadata) {
                        for item in commonMetadata {
                            if item.commonKey == .commonKeyTitle,
                               let val = try? await item.load(.stringValue),
                               !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                parsedTitle = val
                            } else if item.commonKey == .commonKeyArtist,
                                      let val = try? await item.load(.stringValue),
                                      !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                parsedArtist = val
                            }
                        }
                    }

                    // Run DSP FFT & Auto-Chart Generator
                    let analysis = try AudioAnalyzer.analyzeAudio(
                        at: destinationURL,
                        sensitivity: 1.0,
                        progressHandler: progressCallback
                    )

                    return SongItem(
                        id: newID,
                        title: parsedTitle,
                        artist: parsedArtist,
                        audioFileName: localFileName,
                        duration: analysis.duration,
                        bpm: analysis.bpm,
                        beatOffset: analysis.beatOffset,
                        waveformPeaks: analysis.waveformPeaks,
                        charts: analysis.charts,
                        isBuiltIn: false,
                        accentHex: accentHex
                    )
                }.value

                self.songs.insert(importedSong, at: 0)
                self.saveLibrary()
                self.isImporting = false
                self.importProgress = 1.0
                self.importStatus = ""
            } catch {
                self.isImporting = false
                self.importError = error.localizedDescription
            }
        }
    }

    // MARK: - Chart Editing & Regeneration

    func updateChart(
        _ chart: SongChart,
        for songID: UUID,
        bpm: Double? = nil,
        beatOffset: Double? = nil,
        title: String? = nil,
        artist: String? = nil
    ) {
        guard let idx = songs.firstIndex(where: { $0.id == songID }) else { return }
        var updated = songs[idx]
        var editedChart = chart
        editedChart.isCustomEdited = true
        editedChart.lastModified = Date()
        updated.setChart(editedChart)
        if let bpm = bpm { updated.bpm = max(40, min(300, bpm)) }
        if let beatOffset = beatOffset { updated.beatOffset = max(0, beatOffset) }
        if let title = title, !title.trimmingCharacters(in: .whitespaces).isEmpty { updated.title = title }
        if let artist = artist, !artist.trimmingCharacters(in: .whitespaces).isEmpty { updated.artist = artist }
        songs[idx] = updated
        saveLibrary()
    }

    func regenerateChart(
        for songID: UUID,
        difficulty: Difficulty,
        sensitivity: Double,
        bpmOverride: Double?,
        beatOffsetOverride: Double?
    ) async throws -> SongChart {
        guard let song = songs.first(where: { $0.id == songID }) else {
            throw AudioAnalyzerError.unreadableAudio
        }
        let url = audioURL(for: song)
        let newChart = try await Task.detached(priority: .userInitiated) {
            try AudioAnalyzer.regenerateChart(
                at: url,
                difficulty: difficulty,
                bpmOverride: bpmOverride,
                beatOffsetOverride: beatOffsetOverride,
                sensitivity: sensitivity
            )
        }.value

        if let idx = songs.firstIndex(where: { $0.id == songID }) {
            var updated = songs[idx]
            updated.setChart(newChart)
            songs[idx] = updated
            saveLibrary()
        }
        return newChart
    }

    // MARK: - Scores & Deletion

    @discardableResult
    func recordResult(_ results: GameResults) -> Bool {
        guard !results.failed,
              let idx = songs.firstIndex(where: { $0.id == results.songID }) else {
            return false
        }
        var song = songs[idx]
        let existing = song.highScore(for: results.difficulty)
        let isNewBest = existing == nil || results.score > (existing?.score ?? -1)
        if isNewBest {
            song.highScores[results.difficulty.rawValue] = HighScoreRecord(
                score: results.score,
                accuracy: results.accuracy,
                maxCombo: results.maxCombo,
                grade: results.grade,
                fullCombo: results.fullCombo,
                achievedAt: Date()
            )
            songs[idx] = song
            saveLibrary()
        }
        return isNewBest
    }

    func deleteSong(_ song: SongItem) {
        guard !song.isBuiltIn else { return }
        let fileURL = audioURL(for: song)
        try? fileManager.removeItem(at: fileURL)
        songs.removeAll { $0.id == song.id }
        saveLibrary()
    }
}
