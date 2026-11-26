# sourced by the other scripts. the macos 27 sdk needs xcode's swiftui plugins; with only the
# command line tools, build against the 26 sdk (they ship it too).
if [ -z "${SDKROOT:-}" ] && ! xcodebuild -version >/dev/null 2>&1; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk; do [ -d "$sdk" ] && export SDKROOT="$sdk"; done
fi
