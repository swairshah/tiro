# Releasing Tiro

1. Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `resources/Info.plist`.
2. `scripts/release.sh` builds `dist/Tiro-VERSION.dmg`: signed with the Developer ID, notarized, stapled.
   It needs `APPLE_APP_PASSWORD` (an app-specific password) in `~/.env`, and the team's agreements
   accepted at developer.apple.com, or Apple answers notarizing with HTTP 403.
3. Tag and publish:

   ```sh
   git tag -a vVERSION -m "Tiro VERSION" && git push origin main vVERSION
   gh release create vVERSION dist/Tiro-VERSION.dmg --title "Tiro VERSION" --notes "…"
   ```

4. Update the cask in `~/work/projects/homebrew-tap/Casks/tiro.rb` with the version and
   `shasum -a 256 dist/Tiro-VERSION.dmg`, then commit and push the tap.

`scripts/release.sh --skip-notarize` makes a signed DMG without notarizing, to try it out.
