#!/bin/zsh

set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
BUILD_DIR="$PROJECT_DIR/.build"
APP_DIR="${INKFOLD_APP_OUTPUT_DIR:-$BUILD_DIR/Inkfold.app}"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$PROJECT_DIR"
swift build -c release --disable-sandbox

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BUILD_DIR/release/Inkfold" "$MACOS_DIR/Inkfold"
# SwiftPM with Command Line Tools stamps the deployment target as the SDK version, which makes
# macOS run the app in compatibility mode (no current toolbar styling). Record the real SDK.
MIN_OS=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PROJECT_DIR/support/Info.plist")
vtool -set-build-version macos "$MIN_OS" "$(xcrun --show-sdk-version)" -replace -output "$MACOS_DIR/Inkfold" "$MACOS_DIR/Inkfold"
cp "$PROJECT_DIR/support/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -d "$BUILD_DIR/release/Inkfold_Inkfold.bundle" ]]; then
    ditto "$BUILD_DIR/release/Inkfold_Inkfold.bundle" "$RESOURCES_DIR/Inkfold_Inkfold.bundle"
fi
cp "$PROJECT_DIR/THIRD_PARTY_NOTICES.md" "$RESOURCES_DIR/THIRD_PARTY_NOTICES.md"
cp "$PROJECT_DIR/Sources/Inkfold/Resources/Brand/Inkfold.icns" "$RESOURCES_DIR/Inkfold.icns"
xattr -cr "$APP_DIR"
codesign --force --deep --sign - "$APP_DIR"

echo "$APP_DIR"
