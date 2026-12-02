import SwiftUI
import Combine
import QuartzCore

enum GridSnapOption: Double, CaseIterable, Identifiable {
    case quarter = 1.0      // 1/4 note (1 per beat)
    case eighth = 2.0       // 1/8 note (2 per beat)
    case sixteenth = 4.0    // 1/16 note (4 per beat)
    case triplet = 3.0      // 1/12 triplet (3 per beat)
    case free = 0.0         // Unsnapped

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .quarter: return "1/4"
        case .eighth: return "1/8"
        case .sixteenth: return "1/16"
        case .triplet: return "1/12"
        case .free: return "Free"
        }
    }
}

/// Full-featured in-game 5-lane Chart Editor with live waveform visualization,
/// beat-grid snapping, sustain editing, Star Power / HOPO toggles, live controller/touch recording,
/// Re-Auto-Charting with custom sensitivity, Undo/Redo, and instant mid-song Playtest.
struct ChartEditorView: View {
    @ObservedObject var store: SongLibraryStore
    @ObservedObject var controllerManager: GameControllerManager

    let songID: UUID
    let initialDifficulty: Difficulty
    let onClose: () -> Void
    let onPlaytest: (SongItem, Difficulty, Double) -> Void

    @StateObject private var audioEngine = AudioPlaybackEngine()

    @State private var difficulty: Difficulty
    @State private var notes: [Note] = []
    @State private var undoStack: [[Note]] = []
    @State private var redoStack: [[Note]] = []
    @State private var selectedNoteID: UUID? = nil

    @State private var bpm: Double = 120.0
    @State private var beatOffset: Double = 0.0
    @State private var playheadTime: Double = 0.0
    @State private var viewportStartTime: Double = 0.0
    @State private var pixelsPerSecond: CGFloat = 170.0

    @State private var snapOption: GridSnapOption = .eighth
    @State private var playbackRate: Double = 1.0
    @State private var isRecording: Bool = false
    @State private var metronomeEnabled: Bool = false
    @State private var lastMetronomeBeat: Int = -1

    @State private var showAutoChartSheet: Bool = false
    @State private var autoChartSensitivity: Double = 1.0
    @State private var isRegenerating: Bool = false
    @State private var statusBanner: String? = nil

    @State private var dragStartViewportTime: Double? = nil
    @State private var hasUnsavedChanges: Bool = false

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    init(
        songID: UUID,
        difficulty: Difficulty,
        store: SongLibraryStore,
        controllerManager: GameControllerManager,
        onClose: @escaping () -> Void,
        onPlaytest: @escaping (SongItem, Difficulty, Double) -> Void
    ) {
        self.songID = songID
        self.initialDifficulty = difficulty
        self.store = store
        self.controllerManager = controllerManager
        self.onClose = onClose
        self.onPlaytest = onPlaytest
        _difficulty = State(initialValue: difficulty)
    }

    private var song: SongItem? {
        store.songs.first(where: { $0.id == songID })
    }

    private var songDuration: Double {
        max(1.0, song?.duration ?? 30.0)
    }

    private var selectedNoteIndex: Int? {
        guard let id = selectedNoteID else { return nil }
        return notes.firstIndex(where: { $0.id == id })
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.10).ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                transportAndToolBar
                timelineEditorArea
                minimapScrubber
                bottomInspectorOrRecordBar
            }
            .buttonStyle(.plain)
            .padding(14)

            if let msg = statusBanner {
                VStack {
                    Text(msg)
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.purple.opacity(0.92), in: Capsule())
                        .shadow(radius: 10)
                    Spacer()
                }
                .padding(.top, 64)
                .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $showAutoChartSheet) {
            reAutoChartSheet
        }
        .onAppear {
            loadSongIntoEditor(targetDifficulty: difficulty)
            wireControllerForRecording()
        }
        .onDisappear {
            audioEngine.stop()
            unwireController()
        }
        .onReceive(timer) { _ in
            guard audioEngine.isPlaying else { return }
            let t = audioEngine.currentTime()
            playheadTime = min(songDuration, max(0, t))

            // Smoothly follow playhead across the viewport
            let visibleSeconds = max(2.0, Double(780.0 / pixelsPerSecond))
            if playheadTime > viewportStartTime + visibleSeconds * 0.78 || playheadTime < viewportStartTime {
                viewportStartTime = max(0, min(max(0, songDuration - visibleSeconds * 0.5), playheadTime - visibleSeconds * 0.22))
            }

            // Metronome click on beat crossings
            if metronomeEnabled {
                let beatDur = 60.0 / max(40.0, bpm)
                let currentBeat = Int(floor((playheadTime - beatOffset) / beatDur))
                if currentBeat != lastMetronomeBeat && playheadTime >= beatOffset {
                    lastMetronomeBeat = currentBeat
                    audioEngine.playMetronomeClick(accent: currentBeat % 4 == 0, volume: 0.70)
                }
            }

            if playheadTime >= songDuration - 0.03 {
                audioEngine.pause()
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                audioEngine.stop()
                onClose()
            } label: {
                Label("Done", systemImage: "chevron.left")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12), in: Capsule())
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(song?.title ?? "Chart Editor")
                        .font(.headline.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text("\(notes.count) notes")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .foregroundColor(.cyan)
                }
                Text("Tap lanes to add/select · Drag timeline to pan · Enable REC to live-chart with controller or touch")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
            }

            Spacer()

            // Difficulty picker
            HStack(spacing: 4) {
                ForEach(Difficulty.allCases) { diff in
                    Button(diff.shortName) {
                        saveCurrentChart(silent: true)
                        difficulty = diff
                        loadNotesForDifficulty(diff)
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(difficulty == diff ? diff.color : Color.white.opacity(0.08), in: Capsule())
                    .foregroundColor(difficulty == diff ? .black : .white)
                }
            }

            // Undo / Redo
            HStack(spacing: 6) {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(undoStack.isEmpty ? 0.05 : 0.14), in: Circle())
                        .foregroundColor(undoStack.isEmpty ? .gray : .white)
                }
                .disabled(undoStack.isEmpty)

                Button(action: redo) {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(redoStack.isEmpty ? 0.05 : 0.14), in: Circle())
                        .foregroundColor(redoStack.isEmpty ? .gray : .white)
                }
                .disabled(redoStack.isEmpty)
            }

            // Playtest from playhead
            Button {
                saveCurrentChart(silent: true)
                audioEngine.stop()
                if let currentSong = song {
                    onPlaytest(currentSong, difficulty, playheadTime)
                }
            } label: {
                Label("Playtest", systemImage: "play.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.cyan.opacity(0.25), in: Capsule())
                    .overlay(Capsule().stroke(Color.cyan, lineWidth: 1.5))
                    .foregroundColor(.cyan)
            }

            // Save button
            Button {
                saveCurrentChart(silent: false)
            } label: {
                Label(hasUnsavedChanges ? "Save*" : "Save", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(LinearGradient(colors: [.purple, .pink], startPoint: .leading, endPoint: .trailing), in: Capsule())
                    .foregroundColor(.white)
            }
        }
    }

    // MARK: - Transport & Tools Bar

    private var transportAndToolBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // Rewind & Play/Pause
                Button {
                    audioEngine.stop()
                    playheadTime = 0
                    viewportStartTime = 0
                    lastMetronomeBeat = -1
                } label: {
                    Image(systemName: "backward.end.fill")
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.12), in: Circle())
                        .foregroundColor(.white)
                }

                Button(action: togglePlayback) {
                    Image(systemName: audioEngine.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 42, height: 36)
                        .background(audioEngine.isPlaying ? Color.orange : Color.green, in: Capsule())
                        .foregroundColor(.black)
                }

                Text(formatTimestamp(playheadTime))
                    .font(.system(.subheadline, design: .monospaced).bold())
                    .foregroundColor(.white)
                    .frame(width: 68)

                // Live Record Toggle
                Button {
                    isRecording.toggle()
                    showStatus(isRecording ? "Live Record ON — Play & press controller/touch pads!" : "Live Record OFF")
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isRecording ? Color.red : Color.red.opacity(0.5))
                            .frame(width: 10, height: 10)
                        Text("REC")
                            .font(.caption.weight(.black))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(isRecording ? Color.red.opacity(0.28) : Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(isRecording ? Color.red : Color.clear, lineWidth: 1.5))
                    .foregroundColor(.white)
                }

                Divider().frame(height: 22).background(Color.white.opacity(0.2))

                // Grid Snap
                HStack(spacing: 4) {
                    Text("SNAP")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.6))
                    ForEach(GridSnapOption.allCases) { opt in
                        Button(opt.label) {
                            snapOption = opt
                        }
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(snapOption == opt ? Color.purple : Color.white.opacity(0.08), in: Capsule())
                        .foregroundColor(.white)
                    }
                }

                Divider().frame(height: 22).background(Color.white.opacity(0.2))

                // Speed
                HStack(spacing: 4) {
                    Text("SPEED")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.6))
                    ForEach([0.5, 0.75, 1.0], id: \.self) { rate in
                        Button(String(format: "%.2gx", rate)) {
                            playbackRate = rate
                            if audioEngine.isPlaying {
                                audioEngine.play(from: playheadTime, rate: playbackRate, musicVolume: 0.9, sfxVolume: 0.6)
                            }
                        }
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(abs(playbackRate - rate) < 0.01 ? Color.cyan : Color.white.opacity(0.08), in: Capsule())
                        .foregroundColor(abs(playbackRate - rate) < 0.01 ? .black : .white)
                    }
                }

                Divider().frame(height: 22).background(Color.white.opacity(0.2))

                // Metronome
                Button {
                    metronomeEnabled.toggle()
                } label: {
                    Label("Click", systemImage: "metronome.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(metronomeEnabled ? Color.yellow.opacity(0.25) : Color.white.opacity(0.08), in: Capsule())
                        .foregroundColor(metronomeEnabled ? .yellow : .white.opacity(0.75))
                }

                // Zoom
                HStack(spacing: 4) {
                    Button {
                        pixelsPerSecond = max(70, pixelsPerSecond - 35)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .padding(7)
                            .background(Color.white.opacity(0.08), in: Circle())
                            .foregroundColor(.white)
                    }
                    Button {
                        pixelsPerSecond = min(360, pixelsPerSecond + 35)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .padding(7)
                            .background(Color.white.opacity(0.08), in: Circle())
                            .foregroundColor(.white)
                    }
                }

                // BPM & Re-Auto-Chart
                Button {
                    showAutoChartSheet = true
                } label: {
                    Label("Auto-Chart / BPM", systemImage: "wand.and.stars")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.purple.opacity(0.28), in: Capsule())
                        .overlay(Capsule().stroke(Color.purple, lineWidth: 1))
                        .foregroundColor(.white)
                }

                // Clear all notes
                Button {
                    guard !notes.isEmpty else { return }
                    pushUndo()
                    notes.removeAll()
                    selectedNoteID = nil
                    hasUnsavedChanges = true
                    showStatus("Cleared all notes in \(difficulty.displayName)")
                } label: {
                    Label("Clear", systemImage: "trash")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.red.opacity(0.18), in: Capsule())
                        .foregroundColor(.red)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Viewport-Sized 5-Lane Piano Roll Timeline + Waveform

    private var timelineEditorArea: some View {
        HStack(spacing: 0) {
            // Left Lane Header Labels
            VStack(spacing: 0) {
                Text("TIME")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(height: 26)

                ForEach(0..<LanePalette.laneCount, id: \.self) { lane in
                    VStack(spacing: 2) {
                        Circle()
                            .fill(LanePalette.color(for: lane))
                            .frame(width: 14, height: 14)
                        Text(controllerManager.displayLabel(for: lane, preset: store.settings.controllerPreset))
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LanePalette.color(for: lane).opacity(0.12))
                    .overlay(Rectangle().stroke(Color.white.opacity(0.08), lineWidth: 0.5))
                }
            }
            .frame(width: 58)
            .background(Color(red: 0.08, green: 0.08, blue: 0.14))

            // Interactive Timeline Canvas
            GeometryReader { geo in
                let width = geo.size.width
                let height = geo.size.height
                let headerHeight: CGFloat = 26
                let laneAreaHeight = max(50, height - headerHeight)
                let laneHeight = laneAreaHeight / CGFloat(LanePalette.laneCount)
                let visibleSeconds = Double(width / pixelsPerSecond)

                Canvas { context, size in
                    let w = size.width
                    let h = size.height
                    let lAreaH = max(50, h - headerHeight)
                    let lH = lAreaH / CGFloat(LanePalette.laneCount)
                    let visEnd = viewportStartTime + Double(w / pixelsPerSecond)

                    func xForTime(_ t: Double) -> CGFloat {
                        CGFloat(t - viewportStartTime) * pixelsPerSecond
                    }

                    // 1. Alternating lane backgrounds
                    for lane in 0..<LanePalette.laneCount {
                        let y = headerHeight + CGFloat(lane) * lH
                        let rect = CGRect(x: 0, y: y, width: w, height: lH)
                        context.fill(
                            Path(rect),
                            with: .color(lane % 2 == 0 ? Color.white.opacity(0.03) : Color.white.opacity(0.055))
                        )
                        var sep = Path()
                        sep.move(to: CGPoint(x: 0, y: y))
                        sep.addLine(to: CGPoint(x: w, y: y))
                        context.stroke(sep, with: .color(Color.white.opacity(0.10)), lineWidth: 1)
                    }

                    // 2. Real Audio Waveform Backdrop
                    if let peaks = song?.waveformPeaks, !peaks.isEmpty {
                        let midY = headerHeight + lAreaH * 0.5
                        let maxAmp = lAreaH * 0.44
                        let totalPeaks = peaks.count

                        let startIdx = max(0, Int((viewportStartTime / songDuration) * Double(totalPeaks)))
                        let endIdx = min(totalPeaks - 1, Int((visEnd / songDuration) * Double(totalPeaks)) + 1)

                        if startIdx <= endIdx {
                            var wavePath = Path()
                            for i in startIdx...endIdx {
                                let t = (Double(i) / Double(totalPeaks)) * songDuration
                                let x = xForTime(t)
                                let amp = CGFloat(peaks[i]) * maxAmp
                                wavePath.move(to: CGPoint(x: x, y: midY - amp))
                                wavePath.addLine(to: CGPoint(x: x, y: midY + amp))
                            }
                            context.stroke(wavePath, with: .color(Color.cyan.opacity(0.16)), lineWidth: 2.0)
                        }
                    }

                    // 3. Beat & Subdivision Grid Lines
                    let beatDur = 60.0 / max(40.0, bpm)
                    let subdiv = max(1.0, snapOption.rawValue > 0 ? snapOption.rawValue : 2.0)
                    let stepDur = beatDur / subdiv

                    let firstStep = Int(floor((viewportStartTime - beatOffset) / stepDur))
                    let lastStep = Int(ceil((visEnd - beatOffset) / stepDur))
                    let subdivInt = Int(subdiv.rounded())

                    if firstStep <= lastStep && (lastStep - firstStep) < 1200 {
                        for step in firstStep...lastStep {
                            let t = beatOffset + Double(step) * stepDur
                            guard t >= 0 && t <= songDuration else { continue }
                            let x = xForTime(t)
                            let isBeat = (step % subdivInt == 0)
                            let beatIndex = step / subdivInt
                            let isMeasure = isBeat && (beatIndex % 4 == 0)

                            var line = Path()
                            line.move(to: CGPoint(x: x, y: isBeat ? 0 : headerHeight))
                            line.addLine(to: CGPoint(x: x, y: h))

                            let alpha: Double = isMeasure ? 0.42 : (isBeat ? 0.22 : 0.08)
                            context.stroke(
                                line,
                                with: .color(isMeasure ? Color.purple.opacity(0.85) : Color.white.opacity(alpha)),
                                lineWidth: isMeasure ? 1.8 : 1.0
                            )

                            if isMeasure && beatIndex >= 0 {
                                let measureNum = (beatIndex / 4) + 1
                                let label = Text("M\(measureNum)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.75))
                                context.draw(label, at: CGPoint(x: x + 4, y: 13), anchor: .leading)
                            }
                        }
                    }

                    // 4. Notes & Sustain Tails
                    for note in notes {
                        if note.endTime < viewportStartTime - 0.2 { continue }
                        if note.time > visEnd + 0.2 { break }

                        let x = xForTime(note.time)
                        let yCenter = headerHeight + (CGFloat(note.lane) + 0.5) * lH
                        let isSelected = (note.id == selectedNoteID)
                        let baseColor = note.isStarPower ? Color.cyan : LanePalette.color(for: note.lane)

                        // Sustain bar
                        if note.isSustain {
                            let endX = xForTime(note.endTime)
                            let barH = lH * 0.34
                            let barRect = CGRect(x: x, y: yCenter - barH * 0.5, width: max(4, endX - x), height: barH)
                            context.fill(
                                Path(roundedRect: barRect, cornerRadius: barH * 0.4),
                                with: .color(baseColor.opacity(0.55))
                            )
                            context.stroke(
                                Path(roundedRect: barRect, cornerRadius: barH * 0.4),
                                with: .color(isSelected ? .white : baseColor),
                                lineWidth: isSelected ? 2.0 : 1.0
                            )
                        }

                        // Note gem
                        let radius = min(15.0, lH * 0.34)
                        let gemRect = CGRect(x: x - radius, y: yCenter - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: gemRect), with: .color(baseColor))
                        context.stroke(
                            Path(ellipseIn: gemRect),
                            with: .color(isSelected ? Color.yellow : Color.white),
                            lineWidth: isSelected ? 3.5 : 1.6
                        )

                        if note.isHopo {
                            let innerR = radius * 0.42
                            let innerRect = CGRect(x: x - innerR, y: yCenter - innerR, width: innerR * 2, height: innerR * 2)
                            context.fill(Path(ellipseIn: innerRect), with: .color(.white))
                        }
                    }

                    // 5. Playhead Vertical Line
                    let px = xForTime(playheadTime)
                    if px >= -2 && px <= w + 2 {
                        var ph = Path()
                        ph.move(to: CGPoint(x: px, y: 0))
                        ph.addLine(to: CGPoint(x: px, y: h))
                        context.stroke(ph, with: .color(Color.red), lineWidth: 2.5)

                        var tri = Path()
                        tri.move(to: CGPoint(x: px - 7, y: 0))
                        tri.addLine(to: CGPoint(x: px + 7, y: 0))
                        tri.addLine(to: CGPoint(x: px, y: 12))
                        tri.closeSubpath()
                        context.fill(tri, with: .color(Color.red))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            handleTimelineTap(
                                location: value.location,
                                headerHeight: headerHeight,
                                laneHeight: laneHeight
                            )
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            if dragStartViewportTime == nil {
                                dragStartViewportTime = viewportStartTime
                            }
                            let start = dragStartViewportTime ?? viewportStartTime
                            let deltaTime = Double(-value.translation.width / pixelsPerSecond)
                            let maxStart = max(0, songDuration - visibleSeconds * 0.4)
                            viewportStartTime = min(maxStart, max(0, start + deltaTime))
                        }
                        .onEnded { _ in
                            dragStartViewportTime = nil
                        }
                )
            }
        }
        .background(Color(red: 0.07, green: 0.07, blue: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.14), lineWidth: 1.5))
    }

    // MARK: - Minimap Waveform Scrubber

    private var minimapScrubber: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(0.06))

                Canvas { context, size in
                    guard let peaks = song?.waveformPeaks, !peaks.isEmpty else { return }
                    let stepX = size.width / CGFloat(peaks.count)
                    let midY = size.height * 0.5
                    var p = Path()
                    for i in 0..<peaks.count {
                        let x = CGFloat(i) * stepX
                        let amp = CGFloat(peaks[i]) * (size.height * 0.42)
                        p.move(to: CGPoint(x: x, y: midY - amp))
                        p.addLine(to: CGPoint(x: x, y: midY + amp))
                    }
                    context.stroke(p, with: .color(Color.purple.opacity(0.6)), lineWidth: max(1, stepX * 0.7))

                    // Draw tiny note dots on minimap
                    for note in notes {
                        let nx = CGFloat(note.time / songDuration) * size.width
                        let ny = (CGFloat(note.lane) + 0.5) / CGFloat(LanePalette.laneCount) * size.height
                        context.fill(
                            Path(CGRect(x: nx - 1, y: ny - 1, width: 2, height: 2)),
                            with: .color(LanePalette.color(for: note.lane).opacity(0.85))
                        )
                    }
                }

                // Playhead indicator
                let px = CGFloat(playheadTime / songDuration) * w
                Rectangle()
                    .fill(Color.red)
                    .frame(width: 2.5, height: h)
                    .offset(x: max(0, min(w - 2.5, px)))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let frac = min(1.0, max(0.0, Double(value.location.x / max(1, w))))
                        let targetTime = frac * songDuration
                        playheadTime = targetTime
                        viewportStartTime = max(0, targetTime - 1.5)
                        audioEngine.seek(to: targetTime)
                    }
            )
        }
        .frame(height: 40)
    }

    // MARK: - Bottom Bar: Selected Note Inspector OR Live Record Touch Pads

    @ViewBuilder
    private var bottomInspectorOrRecordBar: some View {
        if isRecording {
            // 5-Lane Live Recording Touch Pads (also listens to Game Controller!)
            HStack(spacing: 10) {
                ForEach(0..<LanePalette.laneCount, id: \.self) { lane in
                    let col = LanePalette.color(for: lane)
                    Button {
                        recordNote(lane: lane)
                    } label: {
                        VStack(spacing: 3) {
                            Text("TAP / \(controllerManager.displayLabel(for: lane, preset: store.settings.controllerPreset))")
                                .font(.subheadline.weight(.black))
                            Text(LanePalette.name(for: lane).uppercased())
                                .font(.caption2.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 62)
                        .background(col.opacity(0.24), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(col, lineWidth: 2))
                        .foregroundColor(.white)
                    }
                }
            }
        } else if let idx = selectedNoteIndex, notes.indices.contains(idx) {
            // Selected Note Inspector
            let note = notes[idx]
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(LanePalette.color(for: note.lane))
                            .frame(width: 14, height: 14)
                        Text("Selected · \(LanePalette.name(for: note.lane)) @ \(formatTimestamp(note.time))")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                    }

                    // Nudge time
                    HStack(spacing: 4) {
                        Button("-10ms") { nudgeSelectedNote(by: -0.01) }
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: Capsule())
                            .foregroundColor(.white)
                        Button("+10ms") { nudgeSelectedNote(by: 0.01) }
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: Capsule())
                            .foregroundColor(.white)
                    }

                    // Sustain Duration Slider
                    HStack(spacing: 6) {
                        Text(String(format: "Sustain %.2fs", note.duration))
                            .font(.caption.bold())
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 86, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { notes[safe: idx]?.duration ?? 0 },
                                set: { newDur in
                                    guard notes.indices.contains(idx) else { return }
                                    notes[idx].duration = newDur < 0.14 ? 0.0 : newDur
                                    hasUnsavedChanges = true
                                }
                            ),
                            in: 0.0...2.5,
                            step: 0.05
                        )
                        .frame(width: 140)
                        .tint(LanePalette.color(for: note.lane))
                    }

                    // Star Power Toggle
                    Button {
                        pushUndo()
                        notes[idx].isStarPower.toggle()
                        hasUnsavedChanges = true
                    } label: {
                        Label("Star", systemImage: note.isStarPower ? "star.fill" : "star")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(note.isStarPower ? Color.cyan.opacity(0.30) : Color.white.opacity(0.10), in: Capsule())
                            .foregroundColor(note.isStarPower ? .cyan : .white)
                    }

                    // HOPO Toggle
                    Button {
                        pushUndo()
                        notes[idx].isHopo.toggle()
                        hasUnsavedChanges = true
                    } label: {
                        Text("HOPO")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(note.isHopo ? Color.white.opacity(0.9) : Color.white.opacity(0.10), in: Capsule())
                            .foregroundColor(note.isHopo ? .black : .white)
                    }

                    // Delete Note
                    Button(role: .destructive) {
                        pushUndo()
                        notes.remove(at: idx)
                        selectedNoteID = nil
                        hasUnsavedChanges = true
                    } label: {
                        Label("Delete", systemImage: "trash.fill")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.red.opacity(0.28), in: Capsule())
                            .foregroundColor(.red)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        } else {
            HStack {
                Image(systemName: "hand.tap.fill")
                    .foregroundColor(.purple)
                Text("Tap any empty lane slot to place a note. Tap an existing note to edit Sustain, Star Power, HOPO, or delete it. Tap the header ruler to move the playhead.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                Text(String(format: "BPM: %.1f · Offset: %.0fms", bpm, beatOffset * 1000.0))
                    .font(.caption.bold())
                    .foregroundColor(.cyan)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: - Re-Auto-Chart & BPM Sheet

    private var reAutoChartSheet: some View {
        NavigationStack {
            Form {
                Section("Beat Grid Calibration") {
                    HStack {
                        Text("Tempo (BPM)")
                        Spacer()
                        Text(String(format: "%.1f", bpm))
                            .monospacedDigit()
                            .bold()
                    }
                    Slider(value: $bpm, in: 60...220, step: 0.5)

                    HStack {
                        Text("First Beat Offset")
                        Spacer()
                        Text(String(format: "%.0f ms", beatOffset * 1000.0))
                            .monospacedDigit()
                            .bold()
                    }
                    Slider(value: $beatOffset, in: 0.0...4.0, step: 0.01)
                }

                Section("Re-Generate Auto-Chart (\(difficulty.displayName))") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Note Density / Sensitivity")
                            Spacer()
                            Text(String(format: "%.0f%%", autoChartSensitivity * 100))
                                .bold()
                                .foregroundColor(.purple)
                        }
                        Slider(value: $autoChartSensitivity, in: 0.45...1.65, step: 0.05)
                        Text("Lower = fewer, cleaner main beats. Higher = denser fills and faster melodies.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Button {
                        runReAutoChart()
                    } label: {
                        HStack {
                            Spacer()
                            if isRegenerating {
                                ProgressView()
                                Text("Analyzing Audio...")
                            } else {
                                Label("Re-Auto-Chart \(difficulty.displayName)", systemImage: "wand.and.stars")
                                    .bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(isRegenerating)
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("BPM & Auto-Chart")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") {
                        showAutoChartSheet = false
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
        .preferredColorScheme(.dark)
    }

    // MARK: - Editing Actions

    private func handleTimelineTap(location: CGPoint, headerHeight: CGFloat, laneHeight: CGFloat) {
        let tappedTime = viewportStartTime + Double(location.x / pixelsPerSecond)
        let clampedTime = min(songDuration, max(0, tappedTime))

        // Tap inside top time ruler -> move playhead
        if location.y < headerHeight {
            playheadTime = clampedTime
            audioEngine.seek(to: clampedTime)
            return
        }

        let lane = min(LanePalette.laneCount - 1, max(0, Int((location.y - headerHeight) / laneHeight)))
        let hitToleranceSec = Double(22.0 / pixelsPerSecond)

        // Check if tapping an existing note in this lane
        if let existing = notes.first(where: {
            $0.lane == lane && (abs($0.time - clampedTime) <= hitToleranceSec || (clampedTime >= $0.time && clampedTime <= $0.endTime))
        }) {
            if selectedNoteID == existing.id {
                selectedNoteID = nil
            } else {
                selectedNoteID = existing.id
            }
            return
        }

        // Otherwise place a new note (snapped to beat grid if snap is active)
        let finalTime = snapTime(clampedTime)
        pushUndo()
        let newNote = Note(time: finalTime, lane: lane)
        notes.append(newNote)
        sortNotes()
        selectedNoteID = newNote.id
        hasUnsavedChanges = true
        audioEngine.playHitSound()
    }

    private func recordNote(lane: Int) {
        let rawTime = audioEngine.isPlaying ? audioEngine.currentTime() : playheadTime
        let finalTime = snapTime(min(songDuration, max(0, rawTime)))

        // Avoid duplicate note in same lane within 55ms
        if notes.contains(where: { $0.lane == lane && abs($0.time - finalTime) < 0.055 }) {
            return
        }

        pushUndo()
        let note = Note(time: finalTime, lane: lane)
        notes.append(note)
        sortNotes()
        selectedNoteID = note.id
        hasUnsavedChanges = true
        audioEngine.playHitSound()
    }

    private func snapTime(_ raw: Double) -> Double {
        guard snapOption != .free else { return raw }
        let beatDur = 60.0 / max(40.0, bpm)
        let step = beatDur / snapOption.rawValue
        let index = ((raw - beatOffset) / step).rounded()
        return max(0, min(songDuration, beatOffset + index * step))
    }

    private func nudgeSelectedNote(by delta: Double) {
        guard let idx = selectedNoteIndex, notes.indices.contains(idx) else { return }
        pushUndo()
        notes[idx].time = max(0, min(songDuration, notes[idx].time + delta))
        sortNotes()
        hasUnsavedChanges = true
    }

    private func sortNotes() {
        notes.sort { lhs, rhs in
            if abs(lhs.time - rhs.time) < 0.0005 {
                return lhs.lane < rhs.lane
            }
            return lhs.time < rhs.time
        }
    }

    private func pushUndo() {
        undoStack.append(notes)
        if undoStack.count > 40 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(notes)
        notes = previous
        selectedNoteID = nil
        hasUnsavedChanges = true
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(notes)
        notes = next
        selectedNoteID = nil
        hasUnsavedChanges = true
    }

    // MARK: - Playback & Persistence

    private func loadSongIntoEditor(targetDifficulty: Difficulty) {
        guard let currentSong = song else { return }
        bpm = currentSong.bpm
        beatOffset = currentSong.beatOffset
        loadNotesForDifficulty(targetDifficulty)
        try? audioEngine.load(url: store.audioURL(for: currentSong))
    }

    private func loadNotesForDifficulty(_ diff: Difficulty) {
        guard let currentSong = song else { return }
        notes = currentSong.chart(for: diff).notes
        undoStack.removeAll()
        redoStack.removeAll()
        selectedNoteID = nil
        hasUnsavedChanges = false
    }

    private func togglePlayback() {
        if audioEngine.isPlaying {
            audioEngine.pause()
        } else {
            if playheadTime >= songDuration - 0.1 {
                playheadTime = 0
                viewportStartTime = 0
            }
            lastMetronomeBeat = -1
            audioEngine.play(from: playheadTime, rate: playbackRate, musicVolume: 0.90, sfxVolume: 0.65)
        }
    }

    private func saveCurrentChart(silent: Bool) {
        let updated = SongChart(difficulty: difficulty, notes: notes, isCustomEdited: true)
        store.updateChart(updated, for: songID, bpm: bpm, beatOffset: beatOffset)
        hasUnsavedChanges = false
        if !silent {
            showStatus("Saved \(difficulty.displayName) chart (\(notes.count) notes)")
        }
    }

    private func runReAutoChart() {
        isRegenerating = true
        Task {
            do {
                let fresh = try await store.regenerateChart(
                    for: songID,
                    difficulty: difficulty,
                    sensitivity: autoChartSensitivity,
                    bpmOverride: bpm,
                    beatOffsetOverride: beatOffset
                )
                pushUndo()
                notes = fresh.notes
                selectedNoteID = nil
                hasUnsavedChanges = false
                isRegenerating = false
                showAutoChartSheet = false
                showStatus("Generated \(fresh.notes.count) notes for \(difficulty.displayName)!")
            } catch {
                isRegenerating = false
                showStatus("Auto-chart error: \(error.localizedDescription)")
            }
        }
    }

    private func wireControllerForRecording() {
        controllerManager.preset = store.settings.controllerPreset
        controllerManager.leftyFlip = store.settings.leftyFlip
        controllerManager.onLaneDown = { lane in
            if isRecording {
                recordNote(lane: lane)
            }
        }
        controllerManager.onPause = {
            togglePlayback()
        }
    }

    private func unwireController() {
        controllerManager.onLaneDown = nil
        controllerManager.onLaneUp = nil
        controllerManager.onStrum = nil
        controllerManager.onOverdrive = nil
        controllerManager.onPause = nil
        controllerManager.clearKeyboardLanes()
    }

    private func showStatus(_ message: String) {
        statusBanner = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_100_000_000)
            if statusBanner == message {
                statusBanner = nil
            }
        }
    }

    private func formatTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = Int(clamped) % 60
        let tenths = Int((clamped - floor(clamped)) * 10)
        return String(format: "%d:%02d.%d", mins, secs, tenths)
    }
}
