# Session Handoff — FretPulse (`rhtythmslop`)

> Attach this file with `@HANDOFF.md` in a new Antigravity conversation on another computer to continue right where we left off.
>
> **Repo Workflow Rule:** Always update this `HANDOFF.md` and commit + push to `origin/main` after finishing every large change to the repository.

---

## 1. Project Goal & Target Hardware

- **App Name:** **FretPulse** (Rock Band / Guitar Hero–style 5-lane rhythm game for **macOS** and **iOS / iPadOS**)
- **Primary Test Devices:**
  - **macOS (Apple Silicon / Intel, macOS 13+)** — native SwiftUI app (`FretPulse.app` / `swift run`) playable with **Mac keyboard** or **console controller**
  - **M1 iPad** (120Hz ProMotion, iPadOS 16+) — Swift App Playground (`FretPulse.swiftpm`) in **Swift Playgrounds** or **Xcode 15+**
- **GitHub Repository:** `https://github.com/flintknock/rhtythmslop` (`main` branch, Public)
- **Core Requirements (confirmed with user):**
  1. **Cross-Platform Native Swift / SwiftUI (macOS + iPadOS/iOS):**
     - Runs natively on **macOS 13+** via root `Package.swift` (`./build-mac-app.sh` → `FretPulse.app`, or `swift run`).
     - Keeps `FretPulse.swiftpm/` intact as a clean Apple **Swift App Playground** for M1 iPad / Xcode 15+.
  2. **Console Controller First + Keyboard + Multi-Touch:**
     - Default **5-lane tap** layout (`L2, L1, R1, R2, A/✕`) with 2 extra presets (`Festival Split`, `Bumpers + Face`) and an optional **Classic Strum Mode** toggle (hold frets + strum via `D-Pad Up/Down`, `Right Stick`, or `↑/↓/Enter`, with **HOPO** support).
     - Native **macOS keyboard** (`A S J K L`, `A S D F G`, or `1–5`; `Space` Overdrive; `↑/↓/Enter` Strum; `Esc` Pause) with zero system beeps and full chord/sustain support.
     - True 5-finger multi-touch on iPad (`UIKit`) + mouse/trackpad fallback on macOS (`AppKit`).
  3. **Import Custom Music + Auto-Charting:** Player imports local audio files (`MP3`, `M4A/AAC`, `WAV`, `AIFF`, `FLAC`); app analyzes the audio with `Accelerate` (`vDSP`) FFT and generates playable Easy / Medium / Hard / Expert charts.
  4. **In-Game Chart Editor:** Player can inspect, edit, live-record (controller, keyboard, or touch), re-auto-chart, and mid-song playtest charts inside the app.

---

## 2. Current Project Structure

All app Swift source files live inside `FretPulse.swiftpm/` (no extra non-Swift files inside `.swiftpm/` so Swift Playgrounds stays clean). Root-level files handle native macOS building and packaging:

| File | Purpose |
| --- | --- |
| `AGENTS.md` | Persistent repository rules (mandatory `HANDOFF.md` + `git push` workflow and macOS/iOS cross-platform invariants). |
| `Package.swift` | Root SwiftPM manifest (`swift-tools-version: 5.9`) targeting `.macOS(.v13)` that compiles the shared sources in `FretPulse.swiftpm/` (excluding `FretPulse.swiftpm/Package.swift`) into the native `FretPulse` macOS executable. |
| `build-mac-app.sh` | Builds `FretPulse` (`release` by default) and packages `FretPulse.app` with `Info.plist` (`NSHighResolutionCapable`, `GCSupportedGameControllers`, `com.fretpulse.rhythm`). |
| `ios/project.yml` | XcodeGen iOS 16+ app project spec referencing `../FretPulse.swiftpm` (excluding `Package.swift`) + `ios/Info.plist` + `ios/Assets.xcassets` to produce unsigned `arm64` `iphoneos` builds without duplicating Swift sources or polluting `FretPulse.swiftpm/`. |
| `ios/Info.plist` | iOS/iPadOS bundle configuration (`CFBundleShortVersionString`, `CADisableMinimumFrameDurationOnPhone=true` for 120Hz ProMotion, `GCSupportedGameControllers`, `UIFileSharingEnabled`, full-screen `UILaunchScreen`, all iPad orientations). |
| `ios/Assets.xcassets/` | Universal 1024×1024 opaque neon highway `AppIcon.png` asset catalog for iPad/iPhone Home Screen & SideStore/iLoader display. |
| `build-ios-ipa.sh` | Local/CI macOS script that runs `xcodegen` + `xcodebuild` (`iphoneos`, unsigned `CODE_SIGNING_ALLOWED=NO`), strips `_CodeSignature`, verifies `arm64` Mach-O, and zips `Payload/FretPulse.app` into `FretPulse.ipa`. |
| `.github/workflows/build-ipa.yml` | GitHub Actions workflow (`macos-15`, triggered on `push` to `main` and `workflow_dispatch`): builds unsigned `FretPulse.ipa` (skipping the macOS `swift build` step so CI focuses on iOS `.ipa` builds), uploads workflow artifact, and tags/publishes an Alpha **Pre-Release** (`v0.1.0-alpha.<run_number>`) with `FretPulse.ipa` attached for SideStore/iLoader. |
| `.gitattributes` | Enforces Unix `LF` line endings for `*.sh` build scripts across Windows and macOS. |
| `FretPulse.swiftpm/Package.swift` | `swift-tools-version: 5.9` + `AppleProductTypes` `.iOSApplication` manifest targeting `.iOS("16.0")`, `.pad` + `.phone`, `path: "."`. |
| `FretPulse.swiftpm/MyApp.swift` | `@main` SwiftUI entry point (`FretPulseApp`), `MacAppDelegate` (`#if os(macOS)` window activation & `.defaultSize(1200x800)`), and top-level `ActiveScreen` router (`.menu`, `.gameplay`, `.editor`). |
| `FretPulse.swiftpm/Models/RhythmModels.swift` | `Difficulty`, `LanePalette`, `ControllerPreset`, `Note`, `SongChart`, `SongItem`, `HighScoreRecord`, `HitJudgement`, `PlaySettings` (`showTouchControls` defaults `false` on macOS, `true` on iOS), `GameResults`, `HitBurstEvent`. |
| `FretPulse.swiftpm/Models/SongLibraryStore.swift` | `@MainActor ObservableObject` managing JSON persistence via a write-probed storage root (`Application Support/FretPulse` → `Documents` on iOS → `Caches` → `tmp`), built-in demo provisioning, security-scoped `.fileImporter` copy + async FFT import, chart saving, regeneration, and high scores. |
| `FretPulse.swiftpm/Audio/SynthDemoGenerator.swift` | Procedurally synthesizes 3 playable synth-rock WAV tracks (*Neon Overdrive*, *Midnight Fretboard*, *Hypernova Solo*) + starter charts on first launch. |
| `FretPulse.swiftpm/Audio/AudioAnalyzer.swift` | `AVAudioFile` PCM decoding + `Accelerate` (`vDSP_fft_zrip`) STFT log spectral flux across 5 frequency bands, autocorrelation BPM & beat-offset detection, waveform peak extraction, sustain/chord/HOPO/Star Power chart generation. |
| `FretPulse.swiftpm/Audio/AudioPlaybackEngine.swift` | `AVAudioEngine` (`AVAudioPlayerNode` → `AVAudioUnitTimePitch` → `mainMixerNode`) for pitch-preserving `0.5x–1.25x` practice/editor playback, negative lead-in timing, synthesized hit/miss/overdrive/metronome SFX buffers, and `#if os(iOS)`-guarded `AVAudioSession`. |
| `FretPulse.swiftpm/Input/GameControllerManager.swift` | Cross-platform `GCController` + keyboard manager: 3 presets, analog trigger hysteresis (`>= 0.30` / `<= 0.14`, plus trigger Overdrive hysteresis), right-stick/D-pad strum edge detection, lefty flip, native AppKit `NSEvent` local keyboard monitor on macOS (swallows game keys so there are no system beeps, tracks multi-key chords per lane, clears held keys on focus loss), and `GCKeyboard` on iPadOS. |
| `FretPulse.swiftpm/Engine/GameplayEngine.swift` | Real-time rhythm engine: hit windows (`±48ms / ±92ms / ±138ms`, miss `>158ms`), Tap & Strum+HOPO rules, sustain tick scoring, `1x–4x` multiplier (`8x` in Overdrive), Rock Meter, No-Fail mode, and results grading. |
| `FretPulse.swiftpm/Views/HighwayCanvasView.swift` | Shared `HighwayLayout` perspective math + 3D perspective trapezoid fretboard rendered in SwiftUI `Canvas` with beat/measure bars, sustain ribbons, beveled gems, HOPO/Star Power styling, enlarged directly tappable strikeline target circles (hiding controller/keyboard hints in pure iPad touch mode), and hit flares. |
| `FretPulse.swiftpm/Views/MultiTouchLanePadView.swift` | Full-screen `#if os(iOS)` `UIViewRepresentable` (tracking `ObjectIdentifier(UITouch)` per lane for 2–5 finger chords) and `#if os(macOS)` `NSViewRepresentable` aligned pixel-for-pixel via `HighwayLayout` directly onto the 5 strikeline target circles (no separate bottom button bar). |
| `FretPulse.swiftpm/Views/GameplayView.swift` | Full-screen stage driven by cross-platform `FrameTickerView` (`CADisplayLink` on iOS; `NSView.displayLink` on macOS 14+ with 120Hz `Timer` fallback on macOS 13), direct-tap circle overlay, HUD gauges, pause/practice overlay, and results modal. |
| `FretPulse.swiftpm/Views/ChartEditorView.swift` | Viewport-rendered 5-lane timeline (avoids Metal max-texture-width limits on long songs) with real waveform backdrop, snap-to-grid (`1/4`, `1/8`, `1/12`, `1/16`, `Free`), sustain slider, `±10ms` nudge, Star/HOPO toggles, **Live Record (`REC`)** via controller/keyboard/touch, Re-Auto-Chart sheet, Undo/Redo, and Playtest from playhead. |
| `FretPulse.swiftpm/Views/MainMenuView.swift` | Setlist library, `.fileImporter` audio import modal, difficulty selector, keyboard/controller badge, strum toggle, and stage launch card with `.buttonStyle(.plain)` macOS styling. |
| `FretPulse.swiftpm/Views/SettingsAndCalibrationView.swift` | Live 5-lane controller & keyboard tester, preset picker, highway speed, lefty flip, audio volumes, and interactive **Tap-to-the-Beat Audio Offset Calibrator** (grouped macOS sheet sizing). |

---

## 3. Key Implementation Notes & Invariants

- **Dual-Platform Compatibility (macOS 13+ & iOS 16+ / Swift 5.9):** Uses `ObservableObject` / `@StateObject` / `@ObservedObject`, single-parameter `.onChange(of:) { newValue in }`, and `#if os(macOS)` / `#if os(iOS)` guards so both the macOS SwiftPM package and the iPad Swift App Playground compile cleanly with zero warnings.
- **Writable Storage Probing:** `SongLibraryStore` probes write access in `Application Support/FretPulse` first (avoiding macOS Documents TCC dialogs and iPadOS Documents sandbox failures), falling back through `Documents` (iOS), `Caches`, and `tmp`.
- **No Giant ScrollView Canvas:** `ChartEditorView` renders only the visible viewport window (`viewportStartTime` + drag pan + minimap scrubber) to stay well under Metal's 16,384px 2D texture limit even on 10-minute songs.
- **No SwiftUI Body Side Effects:** Gameplay frames tick from `FrameTickerView` (`CADisplayLink` / `NSView.displayLink` at 60–120Hz), rather than mutating `@Published` inside `TimelineView`.
- **Zero-Beep macOS Keyboard Input:** `GameControllerManager` uses an `NSEvent` local monitor on macOS that consumes lane/gameplay keys (while passing through `Cmd`/`Ctrl` shortcuts and text-input focus) and tracks pressed keycodes per lane so chords and sustains never stutter or trigger AppKit alert sounds.
- **Analog Trigger Debouncing:** `L2` / `R2` use threshold hysteresis in `GameControllerManager` to prevent repeated fire on analog movement.

---

## 4. Verification Status

- **macOS Native Release Build Verified (`d548dbe`):**
  - `swift build -c release` and `./build-mac-app.sh release` build `FretPulse.app` (`arm64` Mach-O + valid `Info.plist`) with zero errors and zero warnings.
- **iOS 16 Typecheck Verified:**
  - All 14 Swift source files inside `FretPulse.swiftpm/` pass `swiftc -parse-as-library -typecheck -target arm64-apple-ios16.0-simulator` with zero errors and zero warnings.
- **iOS `.ipa` GitHub Actions Pipeline Added:**
  - `.github/workflows/build-ipa.yml` runs on `macos-15` on every push to `main` (and manual `workflow_dispatch`), generating an unsigned `arm64` `FretPulse.ipa` via `xcodegen` + `xcodebuild` (pinned to `macos-15` because `macos-latest`/`macos-26` failed both `swift build` and `xcodebuild`, while `macos-15` succeeded cleanly) and publishing it as a tagged `v0.1.0-alpha.<run_number>` GitHub **Pre-Release** for SideStore / iLoader.
- **Note on iPad `CurrentUser.txt` Documents Error:**
  - The `"You don't have permission to save the file 'CurrentUser.txt' in the folder 'Documents'"` error comes from Swift Playgrounds' own iPadOS container/iCloud state rather than FretPulse's code. Resetting Swift Playgrounds iCloud sync or reinstalling Swift Playgrounds on iPad clears it. `SongLibraryStore` also no longer assumes `Documents` is writable.

---

## 5. Suggested Next Steps

1. **Playtest on macOS (`open FretPulse.app`):**
   - Test keyboard play (`A S J K L` / `A S D F G` / `1–5`, `Space` Overdrive, `Esc` Pause) and Strum Mode (`↑`/`↓`/`Enter`).
   - Pair a PS5 DualSense / Xbox / Switch Pro controller over Bluetooth or USB and test Tap Mode, Strum Mode, Live Record in the Chart Editor, and the Tap-to-the-Beat Calibrator.
   - Import 2–3 real MP3/M4A/WAV/FLAC tracks and tune `AudioAnalyzer.swift` onset thresholds, BPM octave weighting, or lane contour logic based on real chart feel.
2. **Smoke Test on M1 iPad (once Swift Playgrounds container is reset or via Xcode):**
   - Run `FretPulse.swiftpm` via Xcode on iPad or Swift Playgrounds after clearing the `CurrentUser.txt` Swift Playgrounds container error, and verify 2–5 finger multi-touch chords.
3. **Nice Future Enhancements (Ideas):**
   - Custom per-button controller & keyboard remapping UI (beyond the 3 presets and built-in key layouts).
   - Export/import `.chart` (Clone Hero / Moonscraper) or shareable `.fretpulse` JSON charts.
   - Haptic feedback (`CHHapticEngine` / `GCController.haptics`) on DualSense / Xbox controller rumble and iPhone Taptic Engine.
   - Whammy bar pitch-bend modulation on held sustain notes using the controller's Right/Left stick (`AVAudioUnitTimePitch.pitch`).
