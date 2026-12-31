#!/usr/bin/env bash
# Build a standalone harness against the application without its @main entry.
set -euo pipefail
cd "$(dirname "$0")/../.."
output="$1"
shift
mkdir -p "$(dirname "$output")" .build/module-cache-vfs
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources/ImaotoBar -name '*.swift' ! -path '*/App/*' -print0)
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" \
    -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
    "${sources[@]}" "$@" -o "$output"
