#!/bin/zsh

set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
BRAND_DIR="$PROJECT_DIR/Sources/Inkfold/Resources/Brand"
SOURCE="${1:-$BRAND_DIR/InkfoldIconSource.png}"
OUTPUT="${2:-$BRAND_DIR/Inkfold.icns}"
STAGE_DIR=$(mktemp -d /private/tmp/inkfold-icon.XXXXXX)
trap 'rm -r -- "$STAGE_DIR"' EXIT

ICONSET="$STAGE_DIR/Inkfold.iconset"
mkdir "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$SOURCE" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" "$SOURCE" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$STAGE_DIR/Inkfold.icns"
cp "$STAGE_DIR/Inkfold.icns" "$OUTPUT"
