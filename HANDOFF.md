# Session Handoff — FretPulse (`rhtythmslop`)

> Attach this file with `@HANDOFF.md` in a new Antigravity conversation on another computer to continue right where we left off.

---

## 1. Project Goal & Target Hardware

- **App Name:** **FretPulse** (Rock Band / Guitar Hero–style 5-lane rhythm game for iOS / iPadOS)
- **Primary Test Device:** **M1 iPad** (120Hz ProMotion, iPadOS)
- **GitHub Repository:** `https://github.com/flintknock/rhtythmslop` (`main` branch, Public)
- **Core Requirements (confirmed with user):**
  1. **Native Swift / SwiftUI App Playground (`.swiftpm`)** — opens and runs directly on the M1 iPad in Apple's free **Swift Playgrounds** app (no Mac required) and also opens in **Xcode 15+**.
  2. **Console Controller First + Multi-Touch:** Default **5-lane tap** layout (`L2, L1, R1, R2, A/✕`) with an optional **Classic Strum Mode** toggle (hold frets + strum via `D-Pad Up/Down` or `Right Stick`, with **HOPO** support), plus true 5-finger multi-touch on the iPad screen and iPad hardware keyboard support.
  3. **Import Custom Music + Auto-Charting:** Player imports local audio files (`MP3`, `M4A/AAC`, `WAV`, `AIFF`, `FLAC`) from the iOS Files app; app automatically analyzes the audio and generates playable Easy / Medium / Hard / Expert charts.
  4. **In-Game Chart Editor:** Player can inspect, edit, live-record, re-auto-chart, and mid-song playtest charts inside the app.

---

## 2. Current Project Structure

Everything lives inside `FretPulse.swiftpm/` (no extra non-Swift files inside `.swiftpm/` so SwiftPM stays clean):

| File | Purpose |
| --- | --- |
| `FretPulse.swiftpm/Package.swift` | `swift-tools-version: 5.9` + `AppleProductTypes` `.iOSApplication` manifest targeting `.iOS("16.0")`, `.pad` + `.phone`, `path: "."`. |
| `FretPulse.swiftpm/MyApp.swift` | `@main` SwiftUI entry point (`FretPulseApp`) & top-level `ActiveScreen` router (`.menu`, `.gameplay`, `.editor`). |
| `FretPulse.swiftpm/Models/RhythmModels.swift` | `Difficulty`, `LanePalette`, `ControllerPreset`, `Note`, `SongChart`, `SongItem`, `HighScoreRecord`, `HitJudgement`, `PlaySettings`, `GameResults`, `HitBurstEvent`. |
| `FretPulse.swiftpm/Models/SongLibraryStore.swift` | `@MainActor ObservableObject` managing JSON persistence (`Documents/FretPulse/`), built-in demo provisioning, security-scoped `.fileImporter` copy + async FFT import with progress, chart saving, regeneration, and high scores. |
| `FretPulse.swiftpm/Audio/SynthDemoGenerator.swift` | Procedurally synthesizes 3 playable synth-rock WAV tracks (*Neon Overdrive*, *Midnight Fretboard*, *Hypernova Solo*) + starter charts on first launch. |
| `FretPulse.swiftpm/Audio/AudioAnalyzer.swift` | `AVAudioFile` PCM decoding + `Accelerate` (`vDSP_fft_zrip`) STFT log spectral flux across 5 frequency bands, autocorrelation BPM & beat-offset detection, waveform peak extraction, sustain/chord/HOPO/Star Power chart generation. |
| `FretPulse.swiftpm/Audio/AudioPlaybackEngine.swift` | `AVAudioEngine` (`AVAudioPlayerNode` → `AVAudioUnitTimePitch` → `mainMixerNode`) for pitch-preserving `0.5x–1.25x` practice/editor playback, negative lead-in timing, and synthesized hit/miss/overdrive/metronome SFX buffers. |
| `FretPulse.swiftpm/Input/GameControllerManager.swift` | `GCController` + `GCKeyboard` manager with 3 presets (`classicTriggers`, `festivalSplit`, `bumpersAndFace`), analog trigger hysteresis (`>= 0.30` press / `<= 0.14` release), right-stick/D-pad strum edge detection, Overdrive, Pause, and lefty flip. |
| `FretPulse.swiftpm/Engine/GameplayEngine.swift` | Real-time rhythm engine: hit windows (`±48ms / ±92ms / ±138ms`, miss `>158ms`), Tap & Strum+HOPO rules, sustain tick scoring, `1x–4x` multiplier (`8x` in Overdrive), Rock Meter, No-Fail mode, and results grading. |
| `FretPulse.swiftpm/Views/HighwayCanvasView.swift` | 3D perspective trapezoid fretboard rendered in SwiftUI `Canvas` with beat/measure bars, sustain ribbons, beveled gems, HOPO/Star Power styling, strikeline receptors, and hit flares. |
| `FretPulse.swiftpm/Views/MultiTouchLanePadView.swift` | `UIViewRepresentable` with `isMultipleTouchEnabled = true` tracking `ObjectIdentifier(UITouch)` per lane so simultaneous 2–5 finger chords work reliably on iPad touchscreens. |
| `FretPulse.swiftpm/Views/GameplayView.swift` | Full-screen stage driven by a 120Hz `CADisplayLink` (`FrameTickerView`), HUD gauges, multi-touch bar, pause/practice overlay, and results modal. |
| `FretPulse.swiftpm/Views/ChartEditorView.swift` | Viewport-rendered 5-lane timeline (avoids Metal max-texture-width limits on long songs) with real waveform backdrop, snap-to-grid (`1/4`, `1/8`, `1/12`, `1/16`, `Free`), sustain slider, `±10ms` nudge, Star/HOPO toggles, **Live Record (`REC`)**, Re-Auto-Chart sheet, Undo/Redo, and Playtest from playhead. |
| `FretPulse.swiftpm/Views/MainMenuView.swift` | Setlist library, `.fileImporter` audio import modal, difficulty selector, controller badge, strum toggle, and stage launch card. |
| `FretPulse.swiftpm/Views/SettingsAndCalibrationView.swift` | Live 5-lane controller tester, preset picker, highway speed, lefty flip, audio volumes, and interactive **Tap-to-the-Beat Audio Offset Calibrator**. |

---

## 3. Key Implementation Notes & Invariants

- **iOS 16+ / Swift 5.9 Compatibility:** Uses `ObservableObject` / `@StateObject` / `@ObservedObject` and single-parameter `.onChange(of:) { newValue in }` so it builds cleanly across iPadOS 16, 17, 18+ and Swift Playgrounds 4.4+.
- **No Giant ScrollView Canvas:** `ChartEditorView` renders only the visible viewport window (`viewportStartTime` + drag pan + minimap scrubber) to stay well under Metal's 16,384px 2D texture limit even on 10-minute songs.
- **No SwiftUI Body Side Effects:** Gameplay frames tick from `CADisplayLink` (`preferredFrameRateRange = 60...120`) in `FrameTickerView`, rather than mutating `@Published` inside `TimelineView`.
- **Analog Trigger Debouncing:** `L2` / `R2` use threshold hysteresis in `GameControllerManager` to prevent repeated fire on analog movement.

---

## 4. Verification Status

- **macOS Native Build Verified:** Added root `Package.swift` + `build-mac-app.sh` (`FretPulse.app`), native AppKit keyboard monitor (`NSEvent`, zero system beeps, supports `A S J K L` / `A S D F G` / `1–5` chords & sustains), macOS `FrameTickerView` (`NSView.displayLink` on macOS 14+ with 120Hz timer fallback), mouse fallback for `MultiTouchLanePadView`, and `Application Support`-first writable storage fallback in `SongLibraryStore`.
- **iOS 16 Typecheck Verified:** All 14 Swift source files inside `FretPulse.swiftpm/` typecheck cleanly against the iOS 16 Simulator SDK with zero warnings or errors.
- **Note on iPad `CurrentUser.txt` Documents Error:** The `"You don't have permission to save the file 'CurrentUser.txt' in the folder 'Documents'"` error comes from Swift Playgrounds' own iPadOS container/iCloud state rather than FretPulse's code. `SongLibraryStore` now also avoids assuming `Documents` is writable by probing `Application Support` -> `Documents` (iOS) -> `Caches` -> `tmp`.

---

## 5. Suggested Next Steps

1. **First Build & Smoke Test on M1 iPad:**
   - Open `FretPulse.swiftpm` in Swift Playgrounds on the M1 iPad (or Xcode on macOS) and hit **Run**.
   - Fix any compiler/SDK nitpicks if Swift Playgrounds surfaces any.
2. **Playtest & Tune Gameplay Feel:**
   - Test with a paired PS5 DualSense / Xbox / Switch Pro controller in both **Tap Mode** and **Strum Mode**.
   - Test 2–5 finger chords on the iPad touchscreen.
   - Import 2–3 real MP3/M4A tracks (rock, pop, EDM) and tune `AudioAnalyzer.swift` onset thresholds, BPM octave weighting, or lane contour logic based on real chart feel.
3. **Nice Future Enhancements (Ideas):**
   - Custom per-button controller remapping UI (beyond the 3 presets).
   - Export/import `.chart` (Clone Hero / Moonscraper) or shareable `.fretpulse` JSON charts.
   - Haptic feedback (`CHHapticEngine` / `GCController.haptics`) on DualSense / Xbox controller rumble and iPhone Taptic Engine.
   - Whammy bar pitch-bend modulation on held sustain notes using the controller's Right/Left stick (`AVAudioUnitTimePitch.pitch`).
