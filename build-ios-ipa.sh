#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
IOS_DIR="$ROOT_DIR/ios"
BUILD_DIR="$ROOT_DIR/.build-ios"
DERIVED_DIR="$BUILD_DIR/DerivedData"
OUTPUT_IPA="${1:-$ROOT_DIR/FretPulse.ipa}"
MARKETING_VER="${MARKETING_VERSION:-0.1.0}"
BUILD_NUM="${CURRENT_PROJECT_VERSION:-1}"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen is required. Install it with: brew install xcodegen" >&2
  exit 1
fi

echo "==> Generating Xcode project from ios/project.yml..."
xcodegen generate --spec "$IOS_DIR/project.yml" --project "$IOS_DIR"

echo "==> Building unsigned Release iOS app (arm64 iphoneos, v${MARKETING_VER} build ${BUILD_NUM})..."
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

xcodebuild \
  -project "$IOS_DIR/FretPulse.xcodeproj" \
  -scheme FretPulse \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED_DIR" \
  MARKETING_VERSION="$MARKETING_VER" \
  CURRENT_PROJECT_VERSION="$BUILD_NUM" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  AD_HOC_CODE_SIGNING_ALLOWED=YES \
  build

APP_PATH="$DERIVED_DIR/Build/Products/Release-iphoneos/FretPulse.app"
if [ ! -d "$APP_PATH" ]; then
  echo "error: Expected app bundle not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Verifying arm64 device Mach-O binary..."
lipo -info "$APP_PATH/FretPulse"

echo "==> Packaging Payload/FretPulse.app into $OUTPUT_IPA..."
rm -rf "$BUILD_DIR/Payload" "$OUTPUT_IPA"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_PATH" "$BUILD_DIR/Payload/FretPulse.app"

# Remove any stale code signature so SideStore / iLoader / AltStore re-signs cleanly
rm -rf "$BUILD_DIR/Payload/FretPulse.app/_CodeSignature"

# Ensure PkgInfo exists
if [ ! -f "$BUILD_DIR/Payload/FretPulse.app/PkgInfo" ]; then
  printf 'APPL????' > "$BUILD_DIR/Payload/FretPulse.app/PkgInfo"
fi

(
  cd "$BUILD_DIR"
  zip -qry "$OUTPUT_IPA" Payload
)

echo "==> Built unsigned IPA:"
ls -lh "$OUTPUT_IPA"
