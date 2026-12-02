import SwiftUI
import QuartzCore

/// Settings, Controller Layout Picker, Live Controller Tester, and Interactive Audio/Visual Offset Calibrator.
struct SettingsAndCalibrationView: View {
    @ObservedObject var store: SongLibraryStore
    @ObservedObject var controllerManager: GameControllerManager
    @Environment(\.dismiss) private var dismiss

    @StateObject private var calibAudio = AudioPlaybackEngine()
    @State private var isCalibrating: Bool = false
    @State private var calibBeatStartWall: Double = 0.0
    @State private var calibOffsetsMs: [Double] = []
    @State private var calibFlash: Bool = false
    @State private var calibTickCount: Int = 0
    @State private var calibTimer: Timer? = nil

    private let calibBeatInterval: Double = 0.5 // 120 BPM

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Controller Status & Live Tester
                Section("Console Controller & Live Tester") {
                    HStack(spacing: 12) {
                        Image(systemName: controllerManager.isControllerConnected ? "gamecontroller.fill" : "gamecontroller")
                            .font(.title2)
                            .foregroundColor(controllerManager.isControllerConnected ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(controllerManager.isControllerConnected ? controllerManager.controllerName : "No Controller Paired")
                                .font(.headline)
                            #if os(macOS)
                            Text(controllerManager.isControllerConnected
                                 ? "Press buttons on your controller or keyboard (A S J K L / 1–5) to test lanes below."
                                 : "Play with keyboard (A S J K L, A S D F G, or 1–5 · Space = Overdrive · ↑/↓/Enter = Strum · Esc = Pause) or connect a DualSense / Xbox / Switch Pro controller via Bluetooth or USB.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            #else
                            Text(controllerManager.isControllerConnected
                                 ? "Press buttons on your controller to test lanes below."
                                 : "Pair a PS5 DualSense, Xbox, or Switch Pro controller in iPad Bluetooth Settings.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            #endif
                        }
                    }

                    // Live 5-lane visual test strip
                    HStack(spacing: 8) {
                        ForEach(0..<LanePalette.laneCount, id: \.self) { lane in
                            let pressed = controllerManager.pressedLanes[lane]
                            let col = LanePalette.color(for: lane)
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(pressed ? col : col.opacity(0.22))
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().stroke(pressed ? .white : col, lineWidth: 2))
                                Text(controllerManager.displayLabel(for: lane, preset: store.settings.controllerPreset))
                                    .font(.caption2.bold())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(pressed ? col.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    if !controllerManager.lastInputLabel.isEmpty {
                        HStack {
                            Text("Last Input:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(controllerManager.lastInputLabel)
                                .font(.caption.bold())
                                .foregroundColor(.cyan)
                        }
                    }
                }

                // MARK: - Controller Preset & Strum Mode
                Section("Controller Mapping & Play Style") {
                    Picker("Button Preset", selection: $store.settings.controllerPreset) {
                        ForEach(ControllerPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .onChange(of: store.settings.controllerPreset) { newPreset in
                        controllerManager.preset = newPreset
                        store.saveSettings()
                    }

                    Text(store.settings.controllerPreset.subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Toggle(isOn: $store.settings.strumMode) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Classic Strum Mode")
                            Text("Hold fret buttons + strum with D-Pad Up/Down or Right Stick. Glowing white HOPO notes hit without strumming during a combo!")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .tint(.orange)
                    .onChange(of: store.settings.strumMode) { _ in store.saveSettings() }

                    Toggle(isOn: $store.settings.leftyFlip) {
                        Text("Left-Handed Mirror Flip")
                    }
                    .onChange(of: store.settings.leftyFlip) { val in
                        controllerManager.leftyFlip = val
                        store.saveSettings()
                    }
                }

                // MARK: - Highway & Gameplay Feel
                Section("Highway & Gameplay") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Note Highway Speed")
                            Spacer()
                            Text(String(format: "%.2fx", store.settings.highwaySpeed))
                                .monospacedDigit()
                                .bold()
                                .foregroundColor(.purple)
                        }
                        Slider(value: $store.settings.highwaySpeed, in: 0.6...2.0, step: 0.05)
                            .onChange(of: store.settings.highwaySpeed) { _ in store.saveSettings() }
                    }

                    Toggle("No-Fail Mode", isOn: $store.settings.noFailMode)
                        .tint(.green)
                        .onChange(of: store.settings.noFailMode) { _ in store.saveSettings() }

                    Toggle("Show On-Screen Lane Pads", isOn: $store.settings.showTouchControls)
                        .tint(.cyan)
                        .onChange(of: store.settings.showTouchControls) { _ in store.saveSettings() }
                }

                // MARK: - Audio & Bluetooth Latency Calibration
                Section("Audio & Bluetooth Calibration") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Audio Offset")
                            Spacer()
                            Text(String(format: "%+.0f ms", store.settings.audioOffsetMs))
                                .monospacedDigit()
                                .bold()
                                .foregroundColor(.cyan)
                        }
                        Slider(value: $store.settings.audioOffsetMs, in: -200...200, step: 5)
                            .onChange(of: store.settings.audioOffsetMs) { _ in store.saveSettings() }
                        Text("Increase (+ms) if notes feel like they arrive before the beat (common on Bluetooth headphones).")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    // Interactive Tap-to-Beat Calibrator
                    VStack(spacing: 12) {
                        HStack {
                            Button(isCalibrating ? "Stop Calibrator" : "Start Tap Calibrator") {
                                if isCalibrating {
                                    stopCalibrator()
                                } else {
                                    startCalibrator()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(isCalibrating ? .red : .purple)

                            Spacer()

                            if !calibOffsetsMs.isEmpty {
                                Text("\(calibOffsetsMs.count)/8 taps")
                                    .font(.caption.bold())
                                    .foregroundColor(.cyan)
                            }
                        }

                        if isCalibrating {
                            Button {
                                recordCalibrationTap()
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(calibFlash ? Color.cyan.opacity(0.45) : Color.purple.opacity(0.22))
                                        .frame(height: 76)
                                    Text("TAP HERE (OR PRESS ANY CONTROLLER BUTTON) ON THE CLICK")
                                        .font(.caption.weight(.black))
                                        .foregroundColor(.white)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    Toggle("Hit & Miss Sound Effects", isOn: $store.settings.hitSoundsEnabled)
                        .onChange(of: store.settings.hitSoundsEnabled) { _ in store.saveSettings() }

                    VStack(alignment: .leading) {
                        Text("Music Volume: \(Int(store.settings.musicVolume * 100))%")
                            .font(.caption)
                        Slider(value: $store.settings.musicVolume, in: 0.1...1.0, step: 0.05)
                            .onChange(of: store.settings.musicVolume) { _ in store.saveSettings() }
                    }

                    VStack(alignment: .leading) {
                        Text("SFX Volume: \(Int(store.settings.sfxVolume * 100))%")
                            .font(.caption)
                        Slider(value: $store.settings.sfxVolume, in: 0.0...1.0, step: 0.05)
                            .onChange(of: store.settings.sfxVolume) { _ in store.saveSettings() }
                    }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("Controller & Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        stopCalibrator()
                        store.saveSettings()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                stopCalibrator()
                controllerManager.onLaneDown = nil
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
        .preferredColorScheme(.dark)
    }

    // MARK: - Calibration Logic

    private func startCalibrator() {
        calibOffsetsMs = []
        isCalibrating = true
        calibBeatStartWall = CACurrentMediaTime()

        controllerManager.onLaneDown = { _ in
            if isCalibrating {
                recordCalibrationTap()
            }
        }

        calibTimer?.invalidate()
        calibTickCount = 0
        calibTimer = Timer.scheduledTimer(withTimeInterval: calibBeatInterval, repeats: true) { _ in
            Task { @MainActor in
                guard isCalibrating else { return }
                calibBeatStartWall = CACurrentMediaTime()
                calibAudio.playMetronomeClick(accent: calibTickCount % 4 == 0, volume: 0.85)
                calibTickCount += 1
                calibFlash = true
                try? await Task.sleep(nanoseconds: 110_000_000)
                calibFlash = false
            }
        }
    }

    private func stopCalibrator() {
        calibTimer?.invalidate()
        calibTimer = nil
        isCalibrating = false
        controllerManager.onLaneDown = nil
    }

    private func recordCalibrationTap() {
        let now = CACurrentMediaTime()
        var deltaSec = now - calibBeatStartWall
        if deltaSec > calibBeatInterval * 0.5 {
            deltaSec -= calibBeatInterval
        }
        let deltaMs = max(-200.0, min(200.0, deltaSec * 1000.0))
        calibOffsetsMs.append(deltaMs)

        if calibOffsetsMs.count >= 8 {
            let avg = calibOffsetsMs.reduce(0, +) / Double(calibOffsetsMs.count)
            let rounded = (avg / 5.0).rounded() * 5.0
            store.settings.audioOffsetMs = max(-200, min(200, rounded))
            store.saveSettings()
            stopCalibrator()
        }
    }
}
