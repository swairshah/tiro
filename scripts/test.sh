#!/bin/bash
# run the tests (extra arguments go to `swift test`).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
FLAGS=()
# the command line tools keep swift-testing's macros where the compiler doesn't look by itself
PLUGINS=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if ! xcodebuild -version >/dev/null 2>&1 && [ -d "$PLUGINS" ]; then FLAGS=(-Xswiftc -plugin-path -Xswiftc "$PLUGINS"); fi
swift test ${FLAGS[@]+"${FLAGS[@]}"} "$@"
