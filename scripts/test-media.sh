#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
src=Sources/NowPlayingBar
mkdir -p .build/media
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" \
    -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
    "$src"/Models/{AppLanguage,AppSettings,MediaInfo,MediaSource}.swift \
    "$src"/Providers/{MediaProvider,MediaCoordinator}.swift "$src"/Providers/Players/*.swift \
    scripts/MediaHarness.swift -o .build/media/test
.build/media/test "$@"
