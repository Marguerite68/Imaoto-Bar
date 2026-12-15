#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/resource-lifecycle
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources/NowPlayingBar -name '*.swift' ! -path '*/App/*' -print0)
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" \
    -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
    "${sources[@]}" scripts/ResourceLifecycleHarness.swift -o .build/resource-lifecycle/test
output="$(.build/resource-lifecycle/test)"
printf '%s\n' "$output"
[[ "$output" == *"PASS: repeated details open/close releases hosting content and controller"* ]]
