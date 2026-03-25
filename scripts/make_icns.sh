#!/usr/bin/env bash
# scripts/make_icns.sh
# Generates Resources/AppIcon.icns from a single SVG source.
# Requires: rsvg-convert (brew install librsvg), iconutil (macOS built-in)
#
# Usage: scripts/make_icns.sh [icon.svg]
#   Defaults to Resources/dark_icon.svg

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

SVG="${1:-$REPO_ROOT/Resources/dark_icon.svg}"
OUTPUT="$REPO_ROOT/Resources/AppIcon.icns"

command -v rsvg-convert >/dev/null 2>&1 || { echo "Error: 'rsvg-convert' not found. Install via: brew install librsvg"; exit 1; }
[[ -f "$SVG" ]] || { echo "Error: SVG not found: $SVG"; exit 1; }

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

echo "Generating icon sizes from $SVG..."
for slot in "${SLOTS[@]}"; do
    name=$(echo "$slot" | awk '{print $1}')
    px=$(echo "$slot"   | awk '{print $2}')
    rsvg-convert -w "$px" -h "$px" "$SVG" -o "$ICONSET/${name}.png"
done

echo "Building $OUTPUT..."
iconutil -c icns "$ICONSET" -o "$OUTPUT"
echo "Done: $OUTPUT"
