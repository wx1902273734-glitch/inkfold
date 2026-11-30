#!/bin/zsh

set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
CHECK_BINARY="$PROJECT_DIR/.build/inkfold-core-check"

mkdir -p "$PROJECT_DIR/.build"
swiftc \
    "$PROJECT_DIR/Sources/Inkfold/DocumentZoom.swift" \
    "$PROJECT_DIR/Sources/Inkfold/FontOptions.swift" \
    "$PROJECT_DIR/Sources/Inkfold/DocumentAnalysis.swift" \
    "$PROJECT_DIR/Sources/Inkfold/Paper.swift" \
    "$PROJECT_DIR/Sources/Inkfold/MarkdownRenderer.swift" \
    "$PROJECT_DIR/Sources/Inkfold/TableLayout.swift" \
    "$PROJECT_DIR/Sources/Inkfold/PreviewEditing.swift" \
    "$PROJECT_DIR/Sources/Inkfold/JSONDocument.swift" \
    "$PROJECT_DIR/Sources/Inkfold/JSONComparison.swift" \
    "$PROJECT_DIR/Checks/main.swift" \
    -o "$CHECK_BINARY"

"$CHECK_BINARY" "$@"
