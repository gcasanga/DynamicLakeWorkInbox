#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_DIR="$ROOT_DIR/WorkInbox.dynamiclakeplugin"
OUT_BIN="$PLUGIN_DIR/work-inbox"
DIST_DIR="$ROOT_DIR/dist"
BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

VERSION=$(python3 -c "import json; print(json.load(open('$PLUGIN_DIR/plugin.json'))['version'])")
ARCHIVE="$DIST_DIR/WorkInbox-${VERSION}.zip"

mkdir -p "$PLUGIN_DIR" "$DIST_DIR"

FRAMEWORKS=(
  -framework Foundation
  -framework AppKit
  -framework CoreGraphics
  -framework ApplicationServices
)

echo "Compiling arm64..."
swiftc -O -target arm64-apple-macosx13.0 "${FRAMEWORKS[@]}" \
  "$ROOT_DIR/Sources/main.swift" -o "$BUILD_TMP/work-inbox-arm64"

echo "Compiling x86_64..."
swiftc -O -target x86_64-apple-macosx13.0 "${FRAMEWORKS[@]}" \
  "$ROOT_DIR/Sources/main.swift" -o "$BUILD_TMP/work-inbox-x86_64"

echo "Creating universal binary..."
lipo -create -output "$OUT_BIN" \
  "$BUILD_TMP/work-inbox-arm64" \
  "$BUILD_TMP/work-inbox-x86_64"
chmod +x "$OUT_BIN"

find "$PLUGIN_DIR" -name '.DS_Store' -delete

echo "Creating archive: $ARCHIVE"
rm -f "$ARCHIVE"
ditto -c -k --keepParent "$PLUGIN_DIR" "$ARCHIVE"

echo ""
echo "Universal binary architectures:"
lipo -info "$OUT_BIN"
echo ""
echo "Archive SHA-256:"
shasum -a 256 "$ARCHIVE"
