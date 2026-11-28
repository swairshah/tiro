#!/bin/bash
# build tiro for everyone: signed with the developer id, notarized, in a dmg for the github release
# and the homebrew cask.
#
#   scripts/release.sh                  dist/Tiro-<version>.dmg, notarized
#   scripts/release.sh --skip-notarize  signed only, for trying the dmg
#
# notarizing needs an app-specific password as APPLE_APP_PASSWORD in ~/.env, and the team's
# agreements accepted at developer.apple.com. the dmg is made with create-dmg (brew install create-dmg).
# before strict mode: ~/.env is the user's, not written for it.
source ~/.env >/dev/null 2>&1 || true
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="Developer ID Application: Swair Rajesh Shah (8B9YURJS4G)"
TEAM_ID="8B9YURJS4G"
APPLE_ID="swairshah@gmail.com"
NOTARIZE=true
[ "${1:-}" = "--skip-notarize" ] && NOTARIZE=false

VERSION=$(defaults read "$PWD/resources/Info.plist" CFBundleShortVersionString)
# its own folder: build/Tiro.app is signed for development, and macOS keeps permissions by signature.
APP="build/release/Tiro.app"
DMG="dist/Tiro-$VERSION.dmg"

mkdir -p build/release
APP="$APP" SIGN_IDENTITY="$IDENTITY" scripts/bundle.sh
# again, with secure timestamps, which notarizing wants.
codesign --force --options runtime --timestamp --sign "$IDENTITY" --identifier com.swair.tiro.cli "$APP/Contents/Resources/bin/tiro"
codesign --force --options runtime --timestamp --entitlements resources/entitlements.plist --sign "$IDENTITY" --identifier com.swair.tiro "$APP"
codesign --verify --strict --verbose=2 "$APP"

notarize() {
  xcrun notarytool submit "$1" --apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id "$TEAM_ID" --wait | tee /dev/stderr | grep "status: Accepted" >/dev/null
}

if $NOTARIZE; then
  ditto -c -k --keepParent "$APP" build/release/Tiro.zip
  notarize build/release/Tiro.zip
  xcrun stapler staple "$APP"
fi

mkdir -p dist
command rm -f "$DMG"
create-dmg \
  --volname "Tiro" \
  --volicon "$APP/Contents/Resources/AppIcon.icns" \
  --window-pos 200 120 \
  --window-size 600 380 \
  --icon-size 100 \
  --icon "Tiro.app" 150 180 \
  --app-drop-link 450 180 \
  --hide-extension "Tiro.app" \
  "$DMG" "$APP" >/dev/null
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
if $NOTARIZE; then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
fi

echo "released: $DMG"
shasum -a 256 "$DMG"
