import SwiftUI
import UniformTypeIdentifiers

struct MainMenuView: View {
    @ObservedObject var store: SongLibraryStore
    @ObservedObject var controllerManager: GameControllerManager

    let onPlay: (SongItem, Difficulty) -> Void
    let onEditChart: (SongItem, Difficulty) -> Void

    @State private var selectedSongID: UUID? = nil
    @State private var selectedDifficulty: Difficulty = .medium
    @State private var showFileImporter: Bool = false
    @State private var showSettings: Bool = false
    @State private var songToDelete: SongItem? = nil

    private var selectedSong: SongItem? {
        if let id = selectedSongID, let found = store.songs.first(where: { $0.id == id }) {
            return found
        }
        return store.songs.first
    }

    var body: some View {
        GeometryReader { geo in
            let isWideLayout = geo.size.width >= 760

            ZStack {
                // Concert stage dark background
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.04, blue: 0.11),
                        Color(red: 0.09, green: 0.05, blue: 0.18),
                        Color(red: 0.03, green: 0.03, blue: 0.07)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 16) {
                    headerBar

                    if isWideLayout {
                        HStack(alignment: .top, spacing: 18) {
                            songLibraryPanel
                                .frame(maxWidth: geo.size.width * 0.46)
                            stageDetailPanel
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 16) {
                                stageDetailPanel
                                songLibraryPanel
                                    .frame(height: 360)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                // Importing & Auto-Charting Progress Overlay
                if store.isImporting {
                    importingOverlay
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let first = urls.first {
                    store.importAudioFile(from: first)
                }
            case .failure(let error):
                store.importError = error.localizedDescription
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsAndCalibrationView(store: store, controllerManager: controllerManager)
        }
        .alert("Import Error", isPresented: Binding(
            get: { store.importError != nil },
            set: { if !$0 { store.importError = nil } }
        )) {
            Button("OK", role: .cancel) { store.importError = nil }
        } message: {
            Text(store.importError ?? "")
        }
        .alert("Delete Imported Song?", isPresented: Binding(
            get: { songToDelete != nil },
            set: { if !$0 { songToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let target = songToDelete {
                    store.deleteSong(target)
                    if selectedSongID == target.id {
                        selectedSongID = store.songs.first?.id
                    }
                }
                songToDelete = nil
            }
            Button("Cancel", role: .cancel) { songToDelete = nil }
        } message: {
            Text("This removes the song audio and all its charts from FretPulse.")
        }
        .onAppear {
            if selectedSongID == nil {
                selectedSongID = store.songs.first?.id
            }
            controllerManager.preset = store.settings.controllerPreset
            controllerManager.leftyFlip = store.settings.leftyFlip
        }
        .onChange(of: store.songs.count) { _ in
            if let first = store.songs.first, !store.songs.contains(where: { $0.id == selectedSongID }) {
                selectedSongID = first.id
            } else if let newest = store.songs.first, !newest.isBuiltIn {
                selectedSongID = newest.id
            }
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 14) {
            // Logo
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [.purple, .pink, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 42, height: 42)
                    Image(systemName: "guitars.fill")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("FRETPULSE")
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                        .tracking(1.5)
                    Text("Rhythm Stage & Auto-Charter")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.6))
                }
            }

            Spacer()

            // Controller connection status badge
            Button {
                showSettings = true
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(controllerManager.isControllerConnected ? Color.green : Color.cyan)
                        .frame(width: 8, height: 8)
                    #if os(macOS)
                    Image(systemName: controllerManager.isControllerConnected ? "gamecontroller.fill" : "keyboard.fill")
                        .foregroundColor(.white)
                    Text(controllerManager.isControllerConnected ? controllerManager.controllerName : "Keyboard / Pair Controller")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    #else
                    Image(systemName: controllerManager.isControllerConnected ? "gamecontroller.fill" : "hand.tap.fill")
                        .foregroundColor(.white)
                    Text(controllerManager.isControllerConnected ? controllerManager.controllerName : "Touch / Pair Controller")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    #endif
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.10), in: Capsule())
                .overlay(Capsule().stroke(controllerManager.isControllerConnected ? Color.green.opacity(0.6) : Color.white.opacity(0.14), lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Import Music button
            Button {
                showFileImporter = true
            } label: {
                Label("Add Music", systemImage: "plus.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing), in: Capsule())
                    .foregroundColor(.black)
            }
            .buttonStyle(.plain)

            // Settings button
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Song Library List

    private var songLibraryPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SETLIST (\(store.songs.count))")
                    .font(.caption.weight(.black))
                    .foregroundColor(.white.opacity(0.65))
                    .tracking(1.2)
                Spacer()
                Text("MP3 · M4A · WAV · FLAC")
                    .font(.caption2.bold())
                    .foregroundColor(.cyan.opacity(0.8))
            }

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(store.songs) { song in
                        songRowCard(song)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func songRowCard(_ song: SongItem) -> some View {
        let isSelected = (selectedSong?.id == song.id)
        let chart = song.chart(for: selectedDifficulty)
        let best = song.highScore(for: selectedDifficulty)

        return Button {
            selectedSongID = song.id
        } label: {
            HStack(spacing: 12) {
                // Accent art tile
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [song.accentColor, song.accentColor.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 50, height: 50)
                    Image(systemName: song.isBuiltIn ? "bolt.fill" : "music.note")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(song.title)
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .lineLimit(1)
                        if chart.isCustomEdited {
                            Text("EDITED")
                                .font(.system(size: 9, weight: .black))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.cyan.opacity(0.25), in: Capsule())
                                .foregroundColor(.cyan)
                        }
                    }

                    Text("\(song.artist) · \(Int(song.bpm.rounded())) BPM · \(song.formattedDuration)")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                }

                Spacer()

                if let record = best {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(record.grade)
                            .font(.headline.weight(.black))
                            .foregroundColor(.cyan)
                        Text("\(record.score)")
                            .font(.caption2.bold())
                            .monospacedDigit()
                            .foregroundColor(.white.opacity(0.75))
                    }
                } else {
                    Text("\(chart.notes.count) notes")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(isSelected ? song.accentColor.opacity(0.22) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? song.accentColor : Color.white.opacity(0.08), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Stage Detail & Launch Panel

    private var stageDetailPanel: some View {
        Group {
            if let song = selectedSong {
                let activeChart = song.chart(for: selectedDifficulty)
                let bestScore = song.highScore(for: selectedDifficulty)

                VStack(alignment: .leading, spacing: 16) {
                    // Song Hero Card with Waveform Preview
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(LinearGradient(
                                colors: [song.accentColor.opacity(0.55), Color(red: 0.10, green: 0.08, blue: 0.20)],
                                startPoint: .topTrailing,
                                endPoint: .bottomLeading
                            ))
                            .frame(height: 145)

                        // Mini waveform art
                        WaveformPreviewView(peaks: song.waveformPeaks, color: .white.opacity(0.24))
                            .frame(height: 80)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 26)

                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(song.isBuiltIn ? "BUILT-IN STAGE TRACK" : "CUSTOM IMPORTED TRACK")
                                    .font(.system(size: 10, weight: .black))
                                    .foregroundColor(.cyan)
                                    .tracking(1.1)
                                Text(song.title)
                                    .font(.system(size: 28, weight: .black, design: .rounded))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text("\(song.artist) · \(Int(song.bpm.rounded())) BPM · \(song.formattedDuration)")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            Spacer()
                            if !song.isBuiltIn {
                                Button {
                                    songToDelete = song
                                } label: {
                                    Image(systemName: "trash.fill")
                                        .foregroundColor(.white.opacity(0.85))
                                        .padding(10)
                                        .background(Color.black.opacity(0.35), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(18)
                    }

                    // Difficulty Selector
                    VStack(alignment: .leading, spacing: 8) {
                        Text("DIFFICULTY")
                            .font(.caption.weight(.black))
                            .foregroundColor(.white.opacity(0.65))
                            .tracking(1.1)

                        HStack(spacing: 8) {
                            ForEach(Difficulty.allCases) { diff in
                                let diffChart = song.chart(for: diff)
                                let isChosen = (selectedDifficulty == diff)

                                Button {
                                    selectedDifficulty = diff
                                } label: {
                                    VStack(spacing: 3) {
                                        Text(diff.displayName)
                                            .font(.subheadline.weight(.black))
                                        Text("\(diffChart.notes.count) notes")
                                            .font(.caption2.bold())
                                            .opacity(0.85)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(isChosen ? diff.color : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(isChosen ? Color.white : Color.clear, lineWidth: 2))
                                    .foregroundColor(isChosen ? .black : .white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Quick Controller & Mode Summary Strip
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            #if os(macOS)
                            Text(controllerManager.isControllerConnected ? "CONTROLLER" : "KEYBOARD (OR 1–5 · SPACE OVERDRIVE · ESC PAUSE)")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(.white.opacity(0.55))
                            #else
                            Text("CONTROLS")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(.white.opacity(0.55))
                            #endif
                            HStack(spacing: 5) {
                                ForEach(0..<LanePalette.laneCount, id: \.self) { lane in
                                    Text(controllerManager.displayLabel(for: lane, preset: store.settings.controllerPreset))
                                        .font(.system(size: 11, weight: .black, design: .rounded))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(LanePalette.color(for: lane).opacity(0.28), in: RoundedRectangle(cornerRadius: 7))
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(LanePalette.color(for: lane), lineWidth: 1))
                                        .foregroundColor(.white)
                                }
                            }
                        }

                        Spacer()

                        // Quick Strum Mode Toggle
                        Button {
                            store.settings.strumMode.toggle()
                            store.saveSettings()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.settings.strumMode ? "bolt.horizontal.fill" : "hand.tap.fill")
                                Text(store.settings.strumMode ? "Strum: ON" : "Tap Mode")
                                    .font(.caption.bold())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(store.settings.strumMode ? Color.orange.opacity(0.28) : Color.white.opacity(0.10), in: Capsule())
                            .overlay(Capsule().stroke(store.settings.strumMode ? Color.orange : Color.white.opacity(0.15), lineWidth: 1))
                            .foregroundColor(store.settings.strumMode ? .orange : .white)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

                    // Best Score Strip
                    if let record = bestScore {
                        HStack(spacing: 16) {
                            Label("Best: \(record.score)", systemImage: "trophy.fill")
                                .font(.subheadline.bold())
                                .foregroundColor(.yellow)
                            Text(String(format: "%.1f%%", record.accuracy * 100))
                                .font(.subheadline.bold())
                                .foregroundColor(.cyan)
                            Text("Streak \(record.maxCombo)")
                                .font(.subheadline.bold())
                                .foregroundColor(.white.opacity(0.8))
                            if record.fullCombo {
                                Text("FC")
                                    .font(.caption.weight(.black))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.yellow, in: Capsule())
                                    .foregroundColor(.black)
                            }
                            Spacer()
                            Text("Grade \(record.grade)")
                                .font(.headline.weight(.black))
                                .foregroundColor(.cyan)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                    }

                    Spacer(minLength: 4)

                    // Primary Action Buttons
                    HStack(spacing: 12) {
                        Button {
                            onPlay(song, selectedDifficulty)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.fill")
                                    .font(.title3.bold())
                                Text("PLAY STAGE")
                                    .font(.title3.weight(.black))
                                    .tracking(1.0)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                LinearGradient(colors: [.purple, .pink, .orange], startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 18)
                            )
                            .foregroundColor(.white)
                            .shadow(color: .purple.opacity(0.55), radius: 14)
                        }
                        .buttonStyle(.plain)

                        Button {
                            onEditChart(song, selectedDifficulty)
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.headline.bold())
                                Text("Edit Chart")
                                    .font(.caption.bold())
                            }
                            .frame(width: 112)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.cyan.opacity(0.55), lineWidth: 1.5))
                            .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                    }

                    if activeChart.notes.isEmpty {
                        Text("This chart currently has 0 notes — tap Edit Chart to add notes or run Auto-Chart!")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
                .padding(18)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.10), lineWidth: 1))
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 48))
                        .foregroundColor(.purple)
                    Text("Add Your First Song")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Button("Import Audio File") {
                        showFileImporter = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Importing Overlay

    private var importingOverlay: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 44))
                    .foregroundColor(.cyan)

                Text("Auto-Charting Your Track")
                    .font(.title2.weight(.black))
                    .foregroundColor(.white)

                Text(store.importStatus)
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.8))

                ProgressView(value: store.importProgress, total: 1.0)
                    .tint(.cyan)
                    .frame(width: 260)

                Text("\(Int(store.importProgress * 100))%")
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundColor(.cyan)
            }
            .padding(32)
            .background(Color(red: 0.09, green: 0.08, blue: 0.16), in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.cyan.opacity(0.4), lineWidth: 1.5))
            .shadow(radius: 25)
        }
    }
}

private struct WaveformPreviewView: View {
    let peaks: [Float]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard !peaks.isEmpty else { return }
            let count = min(peaks.count, 160)
            let strideStep = max(1, peaks.count / count)
            let barWidth = max(2, size.width / CGFloat(count))
            let midY = size.height * 0.5

            for i in 0..<count {
                let sampleIdx = min(peaks.count - 1, i * strideStep)
                let amp = max(0.06, CGFloat(peaks[sampleIdx])) * (size.height * 0.48)
                let x = CGFloat(i) * barWidth
                let rect = CGRect(x: x, y: midY - amp, width: max(1.5, barWidth - 1.5), height: amp * 2)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
            }
        }
    }
}
