#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/notch-motion
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources/ImaotoBar -name '*.swift' ! -path '*/App/*' -print0)
swiftc -O -parse-as-library -target "$(uname -m)-apple-macosx13.0" \
    -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
    "${sources[@]}" Tests/NotchMotionHarness.swift -o .build/notch-motion/test
.build/notch-motion/test "$@"
