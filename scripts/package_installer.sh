#!/bin/zsh

set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/support/Info.plist")
OUTPUT="${1:-$PROJECT_DIR/../Inkfold-$VERSION-macOS.dmg}"
# Keep the signed payload outside File Provider folders, which may add Finder attributes.
STAGE_DIR=$(mktemp -d /private/tmp/inkfold-installer.XXXXXX)
mkdir -p "$STAGE_DIR/volume"
INKFOLD_APP_OUTPUT_DIR="$STAGE_DIR/volume/Inkfold.app" /bin/zsh "$PROJECT_DIR/scripts/package_app.sh"
codesign --verify --deep --strict "$STAGE_DIR/volume/Inkfold.app"
ln -s /Applications "$STAGE_DIR/volume/Applications"
hdiutil create -volname "Inkfold $VERSION" -srcfolder "$STAGE_DIR/volume" -ov -format UDZO "$OUTPUT"
echo "Installer: $OUTPUT"
echo "Staged payload: $STAGE_DIR/volume/Inkfold.app"
echo "After verifying installation, the staging directory can be moved to Trash: $STAGE_DIR"
