import SwiftUI
import QuartzCore
#if os(macOS)
import AppKit
#endif

struct GameplayView: View {
    @ObservedObject var store: SongLibraryStore
    @ObservedObject var controllerManager: GameControllerManager
    @StateObject private var engine: GameplayEngine

    let onExit: () -> Void
    let onOpenEditor: () -> Void

    @State private var recordedResults: GameResults? = nil

    init(
        song: SongItem,
        difficulty: Difficulty,
        store: SongLibraryStore,
        controllerManager: GameControllerManager,
        startAtSeconds: Double? = nil,
        onExit: @escaping () -> Void,
        onOpenEditor: @escaping () -> Void
    ) {
        self.store = store
        self.controllerManager = controllerManager
        self.onExit = onExit
        self.onOpenEditor = onOpenEditor
        _engine = StateObject(wrappedValue: GameplayEngine(
            song: song,
            difficulty: difficulty,
            audioURL: store.audioURL(for: song),
            settings: store.settings,
            startAtSeconds: startAtSeconds
        ))
    }

    var body: some View {
        ZStack {
            // Deep stage background
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.03, blue: 0.09),
                    Color(red: 0.08, green: 0.05, blue: 0.16),
                    Color(red: 0.02, green: 0.02, blue: 0.05)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // 120Hz ProMotion 3D Highway driven cleanly by CADisplayLink
            HighwayCanvasView(
                songTime: engine.songTime,
                song: engine.song,
                notes: engine.notes,
                noteStates: engine.noteStates,
                settings: engine.settings,
                laneHeld: engine.laneHeld,
                activeSustainLanes: engine.activeSustainLanes,
                hitBursts: engine.hitBursts,
                isOverdriveActive: engine.isOverdriveActive,
                combo: engine.combo,
                useKeyboardHints: useKeyboardHints
            )
            .ignoresSafeArea()
            .background(
                FrameTickerView(isActive: engine.isPlaying) {
                    engine.updateFrame()
                }
            )

            // Gameplay HUD
            VStack(spacing: 0) {
                topHUD
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                ZStack {
                    // Left & Right Stage Gauges
                    HStack(alignment: .center) {
                        leftMetersPanel
                        Spacer()
                        rightScorePanel
                    }
                    .padding(.horizontal, 20)

                    // Center Countdown & Judgement Popups
                    VStack(spacing: 12) {
                        if engine.songTime < -0.05 && engine.isPlaying {
                            let count = max(1, Int(ceil(-engine.songTime)))
                            Text("\(count)")
                                .font(.system(size: 86, weight: .black, design: .rounded))
                                .foregroundColor(.white)
                                .shadow(color: .purple.opacity(0.9), radius: 20)
                        } else if engine.songTime >= -0.05 && engine.songTime < 0.35 && engine.isPlaying {
                            Text("ROCK!")
                                .font(.system(size: 54, weight: .black, design: .rounded))
                                .foregroundColor(.cyan)
                                .shadow(color: .cyan.opacity(0.9), radius: 18)
                        }

                        if let judgement = engine.lastJudgement,
                           (engine.songTime - engine.lastJudgementTimestamp) < 0.55 {
                            VStack(spacing: 2) {
                                Text(judgement.rawValue)
                                    .font(.system(size: 32, weight: .black, design: .rounded))
                                    .foregroundColor(judgement.color)
                                    .shadow(color: judgement.color.opacity(0.8), radius: 12)

                                if engine.combo >= 5 && judgement != .miss {
                                    Text("\(engine.combo) NOTE STREAK")
                                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                                        .foregroundColor(.white.opacity(0.9))
                                }
                            }
                            .transition(.scale)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .frame(maxHeight: .infinity)

                // Multi-Touch Play Pads (for touchscreen play on iPad!)
                if engine.settings.showTouchControls {
                    touchControlsBar
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
            }

            // Pause Menu Overlay
            if engine.isPaused {
                pauseOverlay
            }

            // Results Overlay
            if let finalResults = recordedResults ?? engine.results {
                resultsOverlay(finalResults)
            }

            // Load Error Overlay
            if let err = engine.loadError {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(.orange)
                    Text("Unable to Play Track")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Text(err)
                        .foregroundColor(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                    Button("Back to Library", action: onExit)
                        .buttonStyle(.borderedProminent)
                }
                .padding(32)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                .padding()
            }
        }
        #if os(iOS)
        .statusBarHidden(true)
        #endif
        .onAppear {
            wireController()
            engine.start()
        }
        .onDisappear {
            engine.stop()
            unwireController()
        }
        .onChange(of: engine.results) { newResults in
            guard let res = newResults else { return }
            let isNewBest = store.recordResult(res)
            recordedResults = GameResults(
                songID: res.songID,
                songTitle: res.songTitle,
                songArtist: res.songArtist,
                difficulty: res.difficulty,
                score: res.score,
                maxCombo: res.maxCombo,
                perfectCount: res.perfectCount,
                greatCount: res.greatCount,
                goodCount: res.goodCount,
                missCount: res.missCount,
                totalNotes: res.totalNotes,
                accuracy: res.accuracy,
                grade: res.grade,
                fullCombo: res.fullCombo,
                isNewHighScore: isNewBest,
                failed: res.failed
            )
        }
    }

    private var useKeyboardHints: Bool {
        #if os(macOS)
        return !controllerManager.isControllerConnected
        #else
        return false
        #endif
    }

    // MARK: - Top HUD

    private var topHUD: some View {
        HStack(spacing: 14) {
            // Song badge
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(engine.song.title)
                        .font(.headline.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(engine.difficulty.shortName)
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(engine.difficulty.color.opacity(0.25), in: Capsule())
                        .foregroundColor(engine.difficulty.color)
                    if engine.settings.strumMode {
                        Text("STRUM")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.25), in: Capsule())
                            .foregroundColor(.orange)
                    }
                    if abs(engine.settings.practiceSpeed - 1.0) > 0.01 {
                        Text(String(format: "%.2gx", engine.settings.practiceSpeed))
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.cyan.opacity(0.25), in: Capsule())
                            .foregroundColor(.cyan)
                    }
                }

                // Song progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule()
                            .fill(LinearGradient(colors: [.purple, .cyan], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * CGFloat(engine.progress))
                    }
                }
                .frame(width: 220, height: 5)
            }

            Spacer()

            // Controller / Input badge
            HStack(spacing: 6) {
                Image(systemName: controllerManager.isControllerConnected ? "gamecontroller.fill" : (useKeyboardHints ? "keyboard.fill" : "hand.tap.fill"))
                    .foregroundColor(controllerManager.isControllerConnected ? .green : (useKeyboardHints ? .cyan : .white.opacity(0.7)))
                Text(controllerManager.isControllerConnected ? controllerManager.controllerName : (useKeyboardHints ? "Keyboard (A S J K L)" : "Touch Mode"))
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())

            // Pause button
            Button {
                if engine.isPaused {
                    engine.resume()
                } else {
                    engine.pause()
                }
            } label: {
                Image(systemName: engine.isPaused ? "play.fill" : "pause.fill")
                    .font(.title3.bold())
                    .foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Left Gauges (Rock Meter + Overdrive)

    private var leftMetersPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Rock Meter
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("ROCK")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.white.opacity(0.75))
                    if engine.settings.noFailMode {
                        Text("NO FAIL")
                            .font(.system(size: 9, weight: .black))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.25), in: Capsule())
                            .foregroundColor(.green)
                    }
                }

                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.10))
                        .frame(width: 26, height: 140)
                    RoundedRectangle(cornerRadius: 8)
                        .fill(rockMeterColor)
                        .frame(width: 26, height: max(8, 140 * CGFloat(engine.rockMeter)))
                        .shadow(color: rockMeterColor.opacity(0.7), radius: 8)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1.5)
                )
            }

            // Overdrive / Star Power Button & Meter
            Button {
                engine.activateOverdrive()
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(engine.isOverdriveActive ? "OVERDRIVE!" : (engine.canActivateOverdrive ? (useKeyboardHints ? "SPACE · GO!" : "TAP / Y · GO!") : "OVERDRIVE"))
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .foregroundColor(engine.isOverdriveActive || engine.canActivateOverdrive ? .cyan : .white.opacity(0.65))

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 112, height: 14)
                        Capsule()
                            .fill(LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .leading, endPoint: .trailing))
                            .frame(width: 112 * CGFloat(engine.overdriveMeter), height: 14)
                            .shadow(color: .cyan.opacity(engine.canActivateOverdrive || engine.isOverdriveActive ? 0.9 : 0.2), radius: 8)
                    }
                    .overlay(
                        Capsule()
                            .stroke(engine.canActivateOverdrive ? Color.cyan : Color.white.opacity(0.22), lineWidth: engine.canActivateOverdrive ? 2 : 1)
                    )
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(engine.isOverdriveActive ? Color.cyan.opacity(0.22) : Color.black.opacity(0.35))
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var rockMeterColor: Color {
        if engine.rockMeter > 0.65 { return Color(red: 0.22, green: 0.94, blue: 0.45) }
        if engine.rockMeter > 0.32 { return Color(red: 1.0, green: 0.80, blue: 0.16) }
        return Color(red: 1.0, green: 0.25, blue: 0.30)
    }

    // MARK: - Right Score Panel

    private var rightScorePanel: some View {
        VStack(alignment: .trailing, spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text("SCORE")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.white.opacity(0.6))
                Text("\(engine.score)")
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
            }

            // Multiplier badge
            ZStack {
                Circle()
                    .fill(engine.isOverdriveActive ? Color.cyan.opacity(0.26) : Color.purple.opacity(0.25))
                    .frame(width: 68, height: 68)
                Circle()
                    .stroke(engine.isOverdriveActive ? Color.cyan : Color.purple, lineWidth: 3.5)
                    .frame(width: 68, height: 68)
                VStack(spacing: -2) {
                    Text("\(engine.activeMultiplier)x")
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .foregroundColor(engine.isOverdriveActive ? .cyan : .white)
                    Text("MULT")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .shadow(color: (engine.isOverdriveActive ? Color.cyan : Color.purple).opacity(0.6), radius: 10)

            VStack(alignment: .trailing, spacing: 2) {
                Text("STREAK \(engine.combo)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(engine.combo >= 10 ? .yellow : .white.opacity(0.85))
                Text(String(format: "%.1f%% ACC", engine.accuracy * 100.0))
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.65))
            }
        }
        .padding(14)
        .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - Multi-Touch iPad Lane Pads

    private var touchControlsBar: some View {
        HStack(spacing: 10) {
            ZStack {
                HStack(spacing: 8) {
                    ForEach(0..<LanePalette.laneCount, id: \.self) { visualIdx in
                        let logicalLane = engine.settings.leftyFlip ? (LanePalette.laneCount - 1 - visualIdx) : visualIdx
                        let isPressed = engine.laneHeld[logicalLane]
                        let col = LanePalette.color(for: logicalLane)

                        VStack(spacing: 4) {
                            Text(controllerManager.displayLabel(for: logicalLane, preset: engine.settings.controllerPreset))
                                .font(.system(size: 16, weight: .black, design: .rounded))
                                .foregroundColor(isPressed ? .black : .white)
                            Text(LanePalette.name(for: logicalLane).uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(isPressed ? .black.opacity(0.75) : col)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 76)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(isPressed ? col : col.opacity(0.20))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(isPressed ? Color.white : col.opacity(0.85), lineWidth: isPressed ? 3 : 2)
                        )
                        .scaleEffect(isPressed ? 0.96 : 1.0)
                    }
                }
                .allowsHitTesting(false)

                // Zero-latency UIKit 5-finger multi-touch layer on top
                MultiTouchLanePadView(
                    laneCount: LanePalette.laneCount,
                    onLaneTouchDown: { visualLane in
                        let logicalLane = engine.settings.leftyFlip ? (LanePalette.laneCount - 1 - visualLane) : visualLane
                        engine.handleLaneDown(logicalLane, fromTouch: true)
                    },
                    onLaneTouchUp: { visualLane in
                        let logicalLane = engine.settings.leftyFlip ? (LanePalette.laneCount - 1 - visualLane) : visualLane
                        engine.handleLaneUp(logicalLane)
                    }
                )
            }
            .frame(maxWidth: 760)
            .frame(height: 76)
        }
    }

    // MARK: - Pause Overlay

    private var pauseOverlay: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()

            VStack(spacing: 18) {
                Text("PAUSED")
                    .font(.system(size: 36, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Text("\(engine.song.title) · \(engine.difficulty.displayName)")
                    .font(.subheadline.bold())
                    .foregroundColor(.white.opacity(0.7))

                // Quick Practice Speed & Toggles
                VStack(spacing: 12) {
                    HStack {
                        Text("Practice Speed")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                        Spacer()
                        ForEach([0.5, 0.75, 1.0, 1.25], id: \.self) { speed in
                            Button(String(format: "%.2gx", speed)) {
                                store.settings.practiceSpeed = speed
                                store.saveSettings()
                                engine.applyUpdatedSettings(store.settings)
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                abs(engine.settings.practiceSpeed - speed) < 0.01
                                    ? Color.purple
                                    : Color.white.opacity(0.12),
                                in: Capsule()
                            )
                            .foregroundColor(.white)
                            .buttonStyle(.plain)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { store.settings.strumMode },
                        set: { val in
                            store.settings.strumMode = val
                            store.saveSettings()
                            engine.applyUpdatedSettings(store.settings)
                        }
                    )) {
                        Text("Strum Mode (D-Pad / Right Stick / ↑↓)")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                    }
                    .tint(.orange)

                    Toggle(isOn: Binding(
                        get: { store.settings.showTouchControls },
                        set: { val in
                            store.settings.showTouchControls = val
                            store.saveSettings()
                            engine.applyUpdatedSettings(store.settings)
                        }
                    )) {
                        Text("Show On-Screen Lane Pads")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                    }
                    .tint(.cyan)
                }
                .padding(16)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))

                VStack(spacing: 10) {
                    Button {
                        engine.resume()
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                            .font(.headline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(LinearGradient(colors: [.purple, .cyan], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 10) {
                        Button {
                            recordedResults = nil
                            engine.restart()
                        } label: {
                            Label("Restart", systemImage: "arrow.counterclockwise")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                                .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            engine.stop()
                            onOpenEditor()
                        } label: {
                            Label("Edit Chart", systemImage: "slider.horizontal.3")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                                .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                    }

                    Button(role: .destructive) {
                        engine.stop()
                        onExit()
                    } label: {
                        Label("Quit to Library", systemImage: "xmark.circle.fill")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.red.opacity(0.22), in: RoundedRectangle(cornerRadius: 14))
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(28)
            .frame(maxWidth: 440)
            .background(Color(red: 0.09, green: 0.08, blue: 0.16), in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.16), lineWidth: 1.5))
            .shadow(radius: 30)
            .padding()
        }
    }

    // MARK: - Results Screen Overlay

    private func resultsOverlay(_ res: GameResults) -> some View {
        ZStack {
            Color.black.opacity(0.80).ignoresSafeArea()

            VStack(spacing: 18) {
                Text(res.failed ? "SONG FAILED" : "STAGE COMPLETE!")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(res.failed ? .red : .white)

                Text("\(res.songTitle) · \(res.difficulty.displayName)")
                    .font(.subheadline.bold())
                    .foregroundColor(.white.opacity(0.75))

                HStack(spacing: 24) {
                    // Big Grade Badge
                    ZStack {
                        Circle()
                            .fill(res.failed ? Color.red.opacity(0.2) : Color.purple.opacity(0.28))
                            .frame(width: 112, height: 112)
                        Circle()
                            .stroke(res.failed ? Color.red : Color.cyan, lineWidth: 4)
                            .frame(width: 112, height: 112)
                        Text(res.grade)
                            .font(.system(size: 52, weight: .black, design: .rounded))
                            .foregroundColor(res.failed ? .red : .cyan)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(res.score)")
                            .font(.system(size: 38, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                        Text(String(format: "Accuracy: %.1f%%", res.accuracy * 100.0))
                            .font(.headline.bold())
                            .foregroundColor(.cyan)
                        Text("Max Streak: \(res.maxCombo)")
                            .font(.subheadline.bold())
                            .foregroundColor(.yellow)

                        HStack(spacing: 8) {
                            if res.fullCombo {
                                Text("FULL COMBO!")
                                    .font(.caption.weight(.black))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.yellow, in: Capsule())
                                    .foregroundColor(.black)
                            }
                            if res.isNewHighScore {
                                Text("NEW BEST!")
                                    .font(.caption.weight(.black))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.green, in: Capsule())
                                    .foregroundColor(.black)
                            }
                        }
                    }
                }

                // Judgement breakdown grid
                HStack(spacing: 12) {
                    statPill(title: "PERFECT", value: res.perfectCount, color: HitJudgement.perfect.color)
                    statPill(title: "GREAT", value: res.greatCount, color: HitJudgement.great.color)
                    statPill(title: "GOOD", value: res.goodCount, color: HitJudgement.good.color)
                    statPill(title: "MISS", value: res.missCount, color: HitJudgement.miss.color)
                }

                HStack(spacing: 12) {
                    Button {
                        recordedResults = nil
                        engine.restart()
                    } label: {
                        Label("Play Again", systemImage: "arrow.counterclockwise")
                            .font(.headline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(LinearGradient(colors: [.purple, .cyan], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenEditor()
                    } label: {
                        Label("Edit Chart", systemImage: "slider.horizontal.3")
                            .font(.headline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onExit()
                } label: {
                    Text("Back to Song Library")
                        .font(.subheadline.bold())
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
            .padding(28)
            .frame(maxWidth: 490)
            .background(Color(red: 0.08, green: 0.07, blue: 0.15), in: RoundedRectangle(cornerRadius: 28))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(Color.white.opacity(0.18), lineWidth: 1.5))
            .shadow(radius: 30)
            .padding()
        }
    }

    private func statPill(title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.title3.weight(.black))
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Controller Wiring

    private func wireController() {
        controllerManager.preset = store.settings.controllerPreset
        controllerManager.leftyFlip = store.settings.leftyFlip

        controllerManager.onLaneDown = { [weak engine] lane in
            engine?.handleLaneDown(lane, fromTouch: false)
        }
        controllerManager.onLaneUp = { [weak engine] lane in
            engine?.handleLaneUp(lane)
        }
        controllerManager.onStrum = { [weak engine] in
            engine?.handleStrum()
        }
        controllerManager.onOverdrive = { [weak engine] in
            engine?.activateOverdrive()
        }
        controllerManager.onPause = { [weak engine] in
            guard let engine = engine, !engine.isFinished else { return }
            if engine.isPaused {
                engine.resume()
            } else {
                engine.pause()
            }
        }
    }

    private func unwireController() {
        controllerManager.onLaneDown = nil
        controllerManager.onLaneUp = nil
        controllerManager.onStrum = nil
        controllerManager.onOverdrive = nil
        controllerManager.onPause = nil
        controllerManager.clearTouchLanes()
        controllerManager.clearKeyboardLanes()
    }
}

#if os(iOS)
/// CADisplayLink-backed 120Hz ProMotion frame ticker so gameplay updates never depend on SwiftUI body evaluation side effects.
private struct FrameTickerView: UIViewRepresentable {
    let isActive: Bool
    let onTick: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTick: onTick)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        context.coordinator.update(active: isActive, onTick: onTick)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.update(active: isActive, onTick: onTick)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject {
        private var displayLink: CADisplayLink?
        private var onTick: () -> Void

        init(onTick: @escaping () -> Void) {
            self.onTick = onTick
        }

        func update(active: Bool, onTick: @escaping () -> Void) {
            self.onTick = onTick
            if active {
                if displayLink == nil {
                    let link = CADisplayLink(target: self, selector: #selector(handleTick))
                    if #available(iOS 15.0, *) {
                        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                    }
                    link.add(to: .main, forMode: .common)
                    displayLink = link
                }
            } else {
                stop()
            }
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
        }

        @objc private func handleTick() {
            onTick()
        }

        deinit {
            displayLink?.invalidate()
        }
    }
}
#elseif os(macOS)
/// High-FPS frame ticker on macOS using hardware CADisplayLink (macOS 14+) with a 120Hz timer fallback.
private struct FrameTickerView: NSViewRepresentable {
    let isActive: Bool
    let onTick: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTick: onTick)
    }

    func makeNSView(context: Context) -> TickerHostNSView {
        let view = TickerHostNSView(frame: .zero)
        view.onAttachToWindow = { [weak coordinator = context.coordinator, weak view] in
            guard let coordinator, let view else { return }
            coordinator.attach(to: view)
        }
        context.coordinator.update(active: isActive, view: view, onTick: onTick)
        return view
    }

    func updateNSView(_ nsView: TickerHostNSView, context: Context) {
        context.coordinator.update(active: isActive, view: nsView, onTick: onTick)
    }

    static func dismantleNSView(_ nsView: TickerHostNSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class TickerHostNSView: NSView {
        var onAttachToWindow: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onAttachToWindow?()
            }
        }
    }

    final class Coordinator: NSObject {
        private var displayLinkBox: AnyObject?
        private var fallbackTimer: Timer?
        private var isActive: Bool = false
        private weak var hostView: NSView?
        private var onTick: () -> Void

        init(onTick: @escaping () -> Void) {
            self.onTick = onTick
        }

        func attach(to view: NSView) {
            hostView = view
            if isActive {
                startTicker(for: view)
            }
        }

        func update(active: Bool, view: NSView, onTick: @escaping () -> Void) {
            self.onTick = onTick
            self.hostView = view
            self.isActive = active
            if active {
                startTicker(for: view)
            } else {
                stop()
            }
        }

        private func startTicker(for view: NSView) {
            if #available(macOS 14.0, *), view.window != nil {
                if displayLinkBox == nil {
                    fallbackTimer?.invalidate()
                    fallbackTimer = nil
                    let link = view.displayLink(target: self, selector: #selector(handleTick))
                    link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                    link.add(to: .main, forMode: .common)
                    displayLinkBox = link
                }
            } else if displayLinkBox == nil && fallbackTimer == nil {
                let timer = Timer(timeInterval: 1.0 / 120.0, target: self, selector: #selector(handleTick), userInfo: nil, repeats: true)
                RunLoop.main.add(timer, forMode: .common)
                fallbackTimer = timer
            }
        }

        func stop() {
            if #available(macOS 14.0, *), let link = displayLinkBox as? CADisplayLink {
                link.invalidate()
            }
            displayLinkBox = nil
            fallbackTimer?.invalidate()
            fallbackTimer = nil
        }

        @objc private func handleTick() {
            onTick()
        }

        deinit {
            if #available(macOS 14.0, *), let link = displayLinkBox as? CADisplayLink {
                link.invalidate()
            }
            fallbackTimer?.invalidate()
        }
    }
}
#endif
