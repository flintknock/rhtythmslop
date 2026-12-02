#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${1:-release}"
APP_DIR="$SCRIPT_DIR/FretPulse.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

echo "Building FretPulse ($CONFIG) for macOS..."
EXTRA_FLAGS=()
if [[ -n "${SWIFT_BUILD_FLAGS:-}" ]]; then
    # shellcheck disable=SC2206
    EXTRA_FLAGS=($SWIFT_BUILD_FLAGS)
fi
swift build --package-path "$SCRIPT_DIR" -c "$CONFIG" "${EXTRA_FLAGS[@]}"

BIN_PATH="$(swift build --package-path "$SCRIPT_DIR" -c "$CONFIG" "${EXTRA_FLAGS[@]}" --show-bin-path)/FretPulse"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
cp "$BIN_PATH" "$MACOS_DIR/FretPulse"
chmod +x "$MACOS_DIR/FretPulse"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>FretPulse</string>
    <key>CFBundleIdentifier</key>
    <string>com.fretpulse.rhythm</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>FretPulse</string>
    <key>CFBundleDisplayName</key>
    <string>FretPulse</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>GCSupportedGameControllers</key>
    <array>
        <dict>
            <key>ProfileName</key>
            <string>ExtendedGamepad</string>
        </dict>
    </array>
    <key>GCSupportsControllerUserInteraction</key>
    <true/>
</dict>
</plist>
EOF

echo "Built $APP_DIR"
echo "Run with: open \"$APP_DIR\""
