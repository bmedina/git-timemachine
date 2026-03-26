#!/usr/bin/env bash
# scripts/make_icns.sh
# Generates Resources/AppIcon.icns from a PNG or SVG source.
#
# PNG usage (no extra deps, uses macOS built-in sips):
#   scripts/make_icns.sh Resources/TimeLapse-iOS-Default-1024x1024@1x.png
#
# SVG usage (requires: brew install librsvg):
#   scripts/make_icns.sh [image file]
#   Defaults to Resources/TimeLapse-macOS-Default-1024x1024@1x.png

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

INPUT="${1:-$REPO_ROOT/Resources/TimeLapse-macOS-Default-1024x1024@1x.png}"
OUTPUT="$REPO_ROOT/Resources/AppIcon.icns"

[[ -f "$INPUT" ]] || { echo "Error: input not found: $INPUT"; exit 1; }

TMPDIR=$(mktemp -d)
ICONSET="$TMPDIR/AppIcon.iconset"
mkdir "$ICONSET"
trap 'rm -rf "$TMPDIR"' EXIT

# name px
declare -a SLOTS=(
    "icon_16x16        16"
    "icon_16x16@2x     32"
    "icon_32x32        32"
    "icon_32x32@2x     64"
    "icon_128x128      128"
    "icon_128x128@2x   256"
    "icon_256x256      256"
    "icon_256x256@2x   512"
    "icon_512x512      512"
    "icon_512x512@2x   1024"
)

EXT="${INPUT##*.}"
echo "Generating icon sizes from $INPUT..."
for slot in "${SLOTS[@]}"; do
    name=$(echo "$slot" | awk '{print $1}')
    px=$(echo "$slot"   | awk '{print $2}')
    DEST="$ICONSET/${name}.png"
    if [[ "$EXT" == "svg" || "$EXT" == "SVG" ]]; then
        command -v rsvg-convert >/dev/null 2>&1 || { echo "Error: 'rsvg-convert' not found. Install via: brew install librsvg"; exit 1; }
        rsvg-convert -w "$px" -h "$px" "$INPUT" -o "$DEST"
    else
        sips -z "$px" "$px" "$INPUT" --out "$DEST" >/dev/null
    fi
done

echo "Building $OUTPUT..."
iconutil -c icns "$ICONSET" -o "$OUTPUT"
echo "Done: $OUTPUT"
