#!/bin/bash
# build tiro and wrap it in build/Tiro.app, with the command line tool inside.
#
#   scripts/bundle.sh             build for this mac
#   scripts/bundle.sh --run       build, then (re)launch it
#   scripts/bundle.sh --install   build, copy to /Applications, launch it from there
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

MODE="${1:-}"
APP="build/Tiro.app"

for product in TiroApp tiro; do
  LOG="$(swift build -c release --product "$product" 2>&1)" || { echo "$LOG" | grep -E "error:" | sort -u; echo "build failed"; exit 1; }
done
BIN="$(swift build -c release --show-bin-path)"
[ -x "$BIN/TiroApp" ] && [ -x "$BIN/tiro" ] || { echo "build failed"; exit 1; }
[ -f resources/app-icon.icns ] || scripts/make-icon.sh

command rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp "$BIN/TiroApp" "$APP/Contents/MacOS/Tiro"
cp "$BIN/tiro" "$APP/Contents/Resources/bin/tiro"
cp resources/Info.plist "$APP/Contents/Info.plist"
cp resources/app-icon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R resources/fonts "$APP/Contents/Resources/Fonts"
cp resources/js/Readability.js "$APP/Contents/Resources/Readability.js"
cp -R resources/icons "$APP/Contents/Resources/Icons"
cp LICENSE "$APP/Contents/Resources/LICENSE"
echo -n "APPL????" > "$APP/Contents/PkgInfo"

# sign with a stable identity so macos keeps the accessibility and screen recording grants across
# rebuilds (an ad-hoc signature changes every build and silently drops them).
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)
fi
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" --identifier com.swair.tiro.cli "$APP/Contents/Resources/bin/tiro"
codesign --force --options runtime --entitlements resources/entitlements.plist --sign "${SIGN_IDENTITY:--}" --identifier com.swair.tiro "$APP"
codesign --verify --strict "$APP"
echo "bundled: $APP (signed by ${SIGN_IDENTITY:-nobody})"

case "$MODE" in
  --run)
    pkill -x Tiro >/dev/null 2>&1 || true
    open "$APP"
    ;;
  --install)
    pkill -x Tiro >/dev/null 2>&1 || true
    ditto "$APP" /Applications/Tiro.app
    open /Applications/Tiro.app
    echo "installed: /Applications/Tiro.app"
    ;;
esac
