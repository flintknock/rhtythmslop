import Foundation
import SwiftUI

enum Difficulty: String, CaseIterable, Codable, Identifiable, Hashable {
    case easy
    case medium
    case hard
    case expert

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .easy: return "Easy"
        case .medium: return "Medium"
        case .hard: return "Hard"
        case .expert: return "Expert"
        }
    }

    var shortName: String {
        switch self {
        case .easy: return "EASY"
        case .medium: return "MED"
        case .hard: return "HARD"
        case .expert: return "EXP"
        }
    }

    var color: Color {
        switch self {
        case .easy: return Color(red: 0.22, green: 0.88, blue: 0.45)
        case .medium: return Color(red: 0.98, green: 0.78, blue: 0.16)
        case .hard: return Color(red: 1.0, green: 0.44, blue: 0.18)
        case .expert: return Color(red: 0.95, green: 0.2, blue: 0.45)
        }
    }

    var activeLaneCount: Int {
        switch self {
        case .easy: return 3
        case .medium: return 4
        case .hard, .expert: return 5
        }
    }

    var minNoteInterval: Double {
        switch self {
        case .easy: return 0.38
        case .medium: return 0.24
        case .hard: return 0.16
        case .expert: return 0.105
        }
    }

    var gridSubdivision: Double {
        switch self {
        case .easy: return 2.0      // 1/8th
        case .medium: return 2.0    // 1/8th
        case .hard: return 4.0      // 1/16th
        case .expert: return 4.0    // 1/16th
        }
    }

    var thresholdMultiplier: Float {
        switch self {
        case .easy: return 1.45
        case .medium: return 1.05
        case .hard: return 0.72
        case .expert: return 0.42
        }
    }

    var allowsChords: Bool {
        switch self {
        case .easy: return false
        case .medium, .hard, .expert: return true
        }
    }

    var maxChordSize: Int {
        switch self {
        case .easy: return 1
        case .medium: return 2
        case .hard: return 2
        case .expert: return 3
        }
    }
}

enum LanePalette {
    static let laneCount = 5

    static func color(for lane: Int) -> Color {
        switch lane {
        case 0: return Color(red: 0.18, green: 0.92, blue: 0.36) // Green
        case 1: return Color(red: 0.98, green: 0.22, blue: 0.28) // Red
        case 2: return Color(red: 1.00, green: 0.84, blue: 0.16) // Yellow
        case 3: return Color(red: 0.20, green: 0.62, blue: 1.00) // Blue
        case 4: return Color(red: 1.00, green: 0.52, blue: 0.12) // Orange
        default: return .white
        }
    }

    static func glowColor(for lane: Int) -> Color {
        color(for: lane).opacity(0.85)
    }

    static func name(for lane: Int) -> String {
        switch lane {
        case 0: return "Green"
        case 1: return "Red"
        case 2: return "Yellow"
        case 3: return "Blue"
        case 4: return "Orange"
        default: return "Lane \(lane + 1)"
        }
    }
}

enum ControllerPreset: String, CaseIterable, Codable, Identifiable {
    case classicTriggers
    case festivalSplit
    case bumpersAndFace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classicTriggers:
            return "GH Triggers (L2 · L1 · R1 · R2 · A/✕)"
        case .festivalSplit:
            return "Festival Split (◀ · ▶ · X/□ · Y/△ · B/○)"
        case .bumpersAndFace:
            return "Bumpers + Face (L1 · X/□ · Y/△ · B/○ · R1)"
        }
    }

    var subtitle: String {
        switch self {
        case .classicTriggers:
            return "Classic Guitar Hero gamepad layout using triggers + A/Cross."
        case .festivalSplit:
            return "Two-thumb ergonomic split using D-Pad Left/Right + Face buttons."
        case .bumpersAndFace:
            return "Shoulders on the outer lanes with face buttons in the center."
        }
    }

    func label(for lane: Int) -> String {
        switch self {
        case .classicTriggers:
            return ["L2", "L1", "R1", "R2", "A/✕"][safe: lane] ?? ""
        case .festivalSplit:
            return ["◀", "▶", "X/□", "Y/△", "B/○"][safe: lane] ?? ""
        case .bumpersAndFace:
            return ["L1", "X/□", "Y/△", "B/○", "R1"][safe: lane] ?? ""
        }
    }

    func keyboardLabel(for lane: Int) -> String {
        ["A", "S", "J", "K", "L"][safe: lane] ?? ""
    }
}

struct Note: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var time: Double          // Seconds from track start
    var lane: Int             // 0..4
    var duration: Double      // 0 = tap note, >= 0.14 = sustain note
    var isStarPower: Bool     // Glowing Overdrive phrase note
    var isHopo: Bool          // Hammer-on / Pull-off in Strum Mode

    init(
        id: UUID = UUID(),
        time: Double,
        lane: Int,
        duration: Double = 0.0,
        isStarPower: Bool = false,
        isHopo: Bool = false
    ) {
        self.id = id
        self.time = max(0, time)
        self.lane = min(max(0, lane), LanePalette.laneCount - 1)
        self.duration = max(0, duration)
        self.isStarPower = isStarPower
        self.isHopo = isHopo
    }

    var endTime: Double {
        time + duration
    }

    var isSustain: Bool {
        duration >= 0.14
    }
}

struct SongChart: Identifiable, Codable, Equatable {
    var id: UUID
    var difficulty: Difficulty
    var notes: [Note]
    var isCustomEdited: Bool
    var lastModified: Date

    init(
        id: UUID = UUID(),
        difficulty: Difficulty,
        notes: [Note],
        isCustomEdited: Bool = false,
        lastModified: Date = Date()
    ) {
        self.id = id
        self.difficulty = difficulty
        self.notes = notes.sorted { lhs, rhs in
            if abs(lhs.time - rhs.time) < 0.0005 {
                return lhs.lane < rhs.lane
            }
            return lhs.time < rhs.time
        }
        self.isCustomEdited = isCustomEdited
        self.lastModified = lastModified
    }
}

struct HighScoreRecord: Codable, Equatable {
    var score: Int
    var accuracy: Double
    var maxCombo: Int
    var grade: String
    var fullCombo: Bool
    var achievedAt: Date
}

struct SongItem: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var artist: String
    var audioFileName: String
    var duration: Double
    var bpm: Double
    var beatOffset: Double
    var waveformPeaks: [Float]
    var charts: [SongChart]
    var highScores: [String: HighScoreRecord]
    var isBuiltIn: Bool
    var createdAt: Date
    var accentHex: String

    init(
        id: UUID = UUID(),
        title: String,
        artist: String,
        audioFileName: String,
        duration: Double,
        bpm: Double,
        beatOffset: Double = 0.0,
        waveformPeaks: [Float] = [],
        charts: [SongChart] = [],
        highScores: [String: HighScoreRecord] = [:],
        isBuiltIn: Bool = false,
        createdAt: Date = Date(),
        accentHex: String = "#8B5CF6"
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.audioFileName = audioFileName
        self.duration = duration
        self.bpm = bpm
        self.beatOffset = beatOffset
        self.waveformPeaks = waveformPeaks
        self.charts = charts
        self.highScores = highScores
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
        self.accentHex = accentHex
    }

    func chart(for difficulty: Difficulty) -> SongChart {
        if let found = charts.first(where: { $0.difficulty == difficulty }) {
            return found
        }
        if let fallback = charts.first {
            return fallback
        }
        return SongChart(difficulty: difficulty, notes: [])
    }

    mutating func setChart(_ chart: SongChart) {
        if let idx = charts.firstIndex(where: { $0.difficulty == chart.difficulty }) {
            charts[idx] = chart
        } else {
            charts.append(chart)
        }
    }

    func highScore(for difficulty: Difficulty) -> HighScoreRecord? {
        highScores[difficulty.rawValue]
    }

    var accentColor: Color {
        Color(hex: accentHex) ?? .purple
    }

    var formattedDuration: String {
        let totalSeconds = max(0, Int(duration.rounded()))
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

enum HitJudgement: String, CaseIterable {
    case perfect = "PERFECT"
    case great = "GREAT"
    case good = "GOOD"
    case miss = "MISS"

    var baseScore: Int {
        switch self {
        case .perfect: return 100
        case .great: return 75
        case .good: return 50
        case .miss: return 0
        }
    }

    var accuracyWeight: Double {
        switch self {
        case .perfect: return 1.0
        case .great: return 0.78
        case .good: return 0.50
        case .miss: return 0.0
        }
    }

    var rockMeterDelta: Double {
        switch self {
        case .perfect: return 0.032
        case .great: return 0.022
        case .good: return 0.010
        case .miss: return -0.075
        }
    }

    var color: Color {
        switch self {
        case .perfect: return Color(red: 0.28, green: 0.96, blue: 1.0)
        case .great: return Color(red: 0.35, green: 0.96, blue: 0.52)
        case .good: return Color(red: 1.0, green: 0.84, blue: 0.24)
        case .miss: return Color(red: 1.0, green: 0.26, blue: 0.34)
        }
    }
}

struct PlaySettings: Codable, Equatable {
    var controllerPreset: ControllerPreset = .classicTriggers
    var strumMode: Bool = false
    var highwaySpeed: Double = 1.0
    var audioOffsetMs: Double = 0.0
    var noFailMode: Bool = false
    var leftyFlip: Bool = false
    #if os(macOS)
    var showTouchControls: Bool = false
    #else
    var showTouchControls: Bool = true
    #endif
    var hitSoundsEnabled: Bool = true
    var musicVolume: Float = 0.95
    var sfxVolume: Float = 0.60
    var practiceSpeed: Double = 1.0

    /// Seconds a note takes to travel from the horizon to the strikeline.
    var highwayWindowSeconds: Double {
        let clamped = min(max(highwaySpeed, 0.5), 2.2)
        return 1.65 / clamped
    }
}

struct GameResults: Identifiable, Equatable {
    let id = UUID()
    let songID: UUID
    let songTitle: String
    let songArtist: String
    let difficulty: Difficulty
    let score: Int
    let maxCombo: Int
    let perfectCount: Int
    let greatCount: Int
    let goodCount: Int
    let missCount: Int
    let totalNotes: Int
    let accuracy: Double
    let grade: String
    let fullCombo: Bool
    let isNewHighScore: Bool
    let failed: Bool

    static func computeGrade(accuracy: Double, fullCombo: Bool, failed: Bool) -> String {
        if failed { return "F" }
        if fullCombo && accuracy >= 0.96 { return "S+" }
        if accuracy >= 0.95 { return "S" }
        if accuracy >= 0.88 { return "A" }
        if accuracy >= 0.78 { return "B" }
        if accuracy >= 0.65 { return "C" }
        return "D"
    }
}

struct HitBurstEvent: Identifiable {
    let id = UUID()
    let lane: Int
    let judgement: HitJudgement
    let createdAt: Double
    let isStarPower: Bool
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else { return nil }
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            r = (int >> 16) & 0xFF
            g = (int >> 8) & 0xFF
            b = int & 0xFF
        default:
            return nil
        }
        self.init(
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0
        )
    }
}
