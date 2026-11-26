#!/bin/bash
# regenerate resources/app-icon.icns and assets/icon.png from scripts/make-icon.swift, which draws
# the mark defined in sources/app/mascot/DropMark.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
TMP="$(mktemp -d)"
trap 'command rm -rf "$TMP"' EXIT
# top-level code must live in main.swift when compiling more than one file
cp scripts/make-icon.swift "$TMP/main.swift"
swiftc -O "$TMP/main.swift" sources/app/mascot/DropMark.swift -o "$TMP/make-icon"
"$TMP/make-icon" "$TMP/icon.png"
"$TMP/make-icon" "$TMP/mark.png" --mark-only
mkdir -p assets resources "$TMP/AppIcon.iconset"
sips -z 256 256 "$TMP/mark.png" --out assets/icon.png >/dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/AppIcon.iconset" -o resources/app-icon.icns
echo "wrote resources/app-icon.icns and assets/icon.png"
