# FretPulse (`rhtythmslop`) — Repository Rules

## Handoff & Git Workflow
- After finishing any large change to this repository, always:
  1. Update `HANDOFF.md` so the architecture, file table, key invariants, verification status, and next steps stay accurate.
  2. Commit the changes (keeping `.build/` and `FretPulse.app/` gitignored) and push to `origin/main`.

## Cross-Platform Invariants (macOS + iPadOS/iOS)
- Keep all app Swift source files inside `FretPulse.swiftpm/` and do not place extra non-Swift files inside `FretPulse.swiftpm/` so it remains a valid Apple Swift App Playground on iPad.
- Keep macOS packaging files (`Package.swift`, `build-mac-app.sh`) and iOS `.ipa` packaging files (`ios/`, `build-ios-ipa.sh`, `.github/workflows/build-ipa.yml`) outside `FretPulse.swiftpm/` at the repository root.
- Keep `.build/`, `.build-ios/`, `FretPulse.app/`, `FretPulse.ipa`, and generated `ios/FretPulse.xcodeproj/` gitignored.
- Guard platform-specific APIs (`UIKit`, `AVAudioSession`, `.statusBarHidden`, `CADisplayLink` vs. `AppKit`, `NSEvent`, `NSView.displayLink`) with `#if os(iOS)` / `#if os(macOS)`.
- Before finishing code changes, verify both targets compile cleanly:
  - **macOS:** `swift build -c release` (and `./build-mac-app.sh` when packaging `FretPulse.app`).
  - **iOS 16:** `swiftc -parse-as-library -typecheck` against the `iphonesimulator` SDK for `arm64-apple-ios16.0-simulator`.
- Do not assume `Documents` is writable for app persistence; preserve the write-probed storage fallback (`Application Support` → `Documents` on iOS → `Caches` → `tmp`) in `SongLibraryStore.swift`.
