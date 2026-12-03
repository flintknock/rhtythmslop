# NOTE
this repo is a vibecoded clone hero wannabe. i do not know swift or anything really, so dont expect this to be playable, im just testing Gemini 4 Neon (High). 
---
# FretPulse — macOS & iOS / iPadOS Rhythm Game & Auto-Charter

**FretPulse** is a native Swift / SwiftUI 5-lane Rock Band / Guitar Hero–style rhythm game that runs natively on **macOS (Apple Silicon & Intel, keyboard or console controller)** and as an Apple **Swift App Playground (`FretPulse.swiftpm`)** for **120Hz ProMotion iPads (M1+)** with **console controller support**, **true 5-finger multi-touch**, **automatic FFT chart generation for your own music**, and a full **in-game Chart Editor**.

---

## Features

- **Console Controller First (DualSense, Xbox, Switch Pro, MFi) + Touch & Keyboard**
  - **Default 5-Lane Tap Preset (`GH Triggers`)**: `L2`, `L1`, `R1`, `R2`, `A / ✕` with analog trigger hysteresis (zero double-triggers).
  - **2 Additional Controller Presets**:
    - `Festival Split`: `◀`, `▶`, `X / □`, `Y / △`, `B / ○`
    - `Bumpers + Face`: `L1`, `X / □`, `Y / △`, `B / ○`, `R1`
  - **Optional Classic Strum Mode**: Hold fret buttons + strum with `D-Pad Up/Down` or `Right Stick Up/Down`, complete with glowing white **HOPO** (Hammer-On / Pull-Off) notes.
  - **True 5-Finger Multi-Touch**: Custom UIKit multi-touch lane pad overlay so simultaneous 2–5 finger chords work reliably on the iPad touchscreen.
  - **Overdrive / Star Power**: Charge via glowing cyan Star Power phrases and trigger for `2x` multiplier (up to `8x`) with `Y/△`, `View/Share`, `L3/R3`, `Space`, or tapping the Overdrive bar.
  - **Keyboard Support (macOS & iPad Hardware Keyboard)**: `A S J K L`, `A S D F G`, or `1–5` for the 5 lanes, `Up/Down/Enter` to strum, `Space` for Overdrive, `Esc` to pause.
- **Import Your Own Music + Automatic FFT Charting**
  - Import any local audio file from the iOS **Files** app (**MP3, M4A/AAC, WAV, AIFF, FLAC**).
  - Native **Accelerate (`vDSP` FFT)** spectral-flux onset detector, autocorrelation BPM & beat-grid estimator, 5-band frequency-to-lane mapper, sustain detector, power-chord accent detector, and Star Power phrase generator.
  - Generates **Easy, Medium, Hard, and Expert** charts automatically.
- **Built-In Playable Demo Tracks**
  - Includes 3 procedurally synthesized synth-rock WAV tracks (*Neon Overdrive*, *Midnight Fretboard*, *Hypernova Solo*) generated automatically on first launch so you can play right away.
- **In-Game Chart Editor**
  - Interactive 5-lane timeline with **real audio waveform backdrop**, beat/measure grid, and zoomable minimap scrubber.
  - Tap to add/select notes, adjust sustain lengths, nudge timing (`±10ms`), toggle **Star Power** & **HOPO**, Undo/Redo, adjust BPM & Beat Offset.
  - **Live Record Mode (`REC`)**: Play the song and press your console controller buttons or touch pads to chart live onto the beat grid.
  - **Re-Auto-Chart**: Tune the sensitivity slider and regenerate any difficulty chart on demand.
  - **Mid-Song Playtest**: Jump straight into gameplay from the current playhead position.
- **Audio / Bluetooth Latency Calibrator**
  - Interactive **Tap-to-the-Beat Calibrator** (works with touch or controller) to dial in AirPods/Bluetooth speaker offset in milliseconds, plus Practice Mode speed (`0.5x`, `0.75x`, `1.0x`, `1.25x`), Highway Speed, Lefty Flip, and No-Fail Mode.

---

## How to Run on macOS (Keyboard or Console Controller)

1. Build and bundle the native macOS `.app`:
   ```bash
   ./build-mac-app.sh
   open FretPulse.app
   ```
   Or launch directly via SwiftPM:
   ```bash
   swift run
   ```
2. **Keyboard controls** work immediately:
   - **5 Lanes**: `A S J K L` (or `A S D F G`, or `1 2 3 4 5`)
   - **Strum (in Strum Mode)**: `↑`, `↓`, or `Enter`
   - **Overdrive**: `Space`
   - **Pause**: `Esc`
3. **Console controllers**: Connect a **PS5 DualSense**, **Xbox Wireless**, or **Nintendo Switch Pro** controller via Bluetooth or USB — FretPulse detects it automatically and switches the lane labels to your chosen controller preset.

---

## How to Install on iPad / iPhone with SideStore or iLoader (`.ipa`)

Every push to `main` automatically builds an unsigned **`FretPulse.ipa`** (`arm64` `iphoneos`, iOS 16+) via GitHub Actions and publishes it as an **Alpha Pre-Release**:

1. Open the repository's **Releases** page on GitHub (`https://github.com/flintknock/rhtythmslop/releases`) and download **`FretPulse.ipa`** from the latest `v0.1.0-alpha.*` pre-release.
2. Install it via **SideStore** (directly on your iPad/iPhone) or **iLoader** / **AltStore** / **Sideloadly** — your sideloader automatically re-signs the unsigned `.ipa` with your Apple ID.
3. *(Optional, on macOS)* You can also build `FretPulse.ipa` locally with Xcode + XcodeGen (`brew install xcodegen`):
   ```bash
   ./build-ios-ipa.sh
   ```

---

## How to Run on Your M1 iPad via Swift Playgrounds (No Mac Required!)

1. Install Apple's free **Swift Playgrounds** app from the iPad App Store.
2. Copy the **`FretPulse.swiftpm`** folder to your iPad using any method:
   - **iCloud Drive**: Upload/copy `FretPulse.swiftpm` into `iCloud Drive/Playgrounds/` (or any folder in iCloud Drive) from your Windows PC via [iCloud.com](https://www.icloud.com) or iCloud for Windows.
   - **USB-C Drive**: Copy `FretPulse.swiftpm` onto a USB-C thumb drive and plug it directly into your M1 iPad, then copy it into **On My iPad → Playgrounds** in the Files app.
   - **Git / Zip**: Zip `FretPulse.swiftpm`, transfer it (Google Drive / OneDrive / GitHub), unzip in the iPad **Files** app, and move `FretPulse.swiftpm` into **Swift Playgrounds**.
3. Tap **`FretPulse.swiftpm`** in the iPad Files app (or open it inside **Swift Playgrounds**).
4. Press the **Run (▶)** button in Swift Playgrounds to build and launch full-screen on your M1 iPad!
5. *(Optional)* Pair a **PS5 DualSense**, **Xbox Wireless**, or **Nintendo Switch Pro** controller in **iPad Settings → Bluetooth** — FretPulse detects it automatically.

> You can also open `FretPulse.swiftpm` directly in **Xcode 15+** on macOS to build and deploy to any iPhone or iPad.

---

## Project Structure

```text
FretPulse.swiftpm/
├── Package.swift                          # Swift Playgrounds / Xcode iOS App manifest
├── MyApp.swift                            # App entry point & screen router
├── Models/
│   ├── RhythmModels.swift                 # Songs, charts, notes, difficulties, settings
│   └── SongLibraryStore.swift             # Persistence, file import, high scores
├── Audio/
│   ├── SynthDemoGenerator.swift           # Built-in synthesized rock demo WAVs
│   ├── AudioAnalyzer.swift                # Accelerate vDSP FFT onset/BPM/auto-charter
│   └── AudioPlaybackEngine.swift          # AVAudioEngine playback, time-pitch, SFX
├── Input/
│   └── GameControllerManager.swift        # GCController + hardware keyboard input
├── Engine/
│   └── GameplayEngine.swift               # 120Hz hit windows, sustains, strum/HOPO, overdrive
└── Views/
    ├── MainMenuView.swift                 # Setlist library, audio importer, stage launcher
    ├── HighwayCanvasView.swift            # 3D perspective note highway Canvas renderer
    ├── MultiTouchLanePadView.swift        # UIKit 5-finger multi-touch hit pads
    ├── GameplayView.swift                 # 120Hz CADisplayLink gameplay HUD, pause & results
    ├── ChartEditorView.swift              # Waveform timeline editor, live REC & re-auto-chart
    └── SettingsAndCalibrationView.swift   # Controller tester, presets & tap latency calibrator
```
