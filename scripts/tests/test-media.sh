#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
src=Sources/ImaotoBar
mkdir -p .build/media
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" \
    -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
    "$src"/Core/*.swift "$src"/Settings/*.swift "$src"/Infrastructure/AppleScriptRunner.swift \
    "$src"/Media/*.swift "$src"/Media/Players/*.swift \
    Tests/Media/MediaHarness.swift -o .build/media/test
.build/media/test "$@"
