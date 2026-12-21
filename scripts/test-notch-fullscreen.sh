#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/notch-fullscreen-test
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources/ImaotoBar -name '*.swift' ! -path '*/App/*' -print0)
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" \
    -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
    "${sources[@]}" Tests/NotchFullScreenHarness.swift -o .build/notch-fullscreen-test/test
.build/notch-fullscreen-test/test
