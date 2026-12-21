#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
output="$PWD/build/distribution"
staging="$PWD/.build/distribution"
app="$staging/ImaotoBar.app"
mkdir -p "$output" "$staging" .build/module-cache-vfs
bash scripts/build-app.sh release
ditto build/release/ImaotoBar.app "$app"
cp LICENSE "$app/Contents/Resources/ImaotoBar-LICENSE.txt"
sources=()
while IFS= read -r -d '' source; do sources+=("$source"); done < <(find Sources/ImaotoBar -name '*.swift' -print0)
for architecture in arm64 x86_64; do
    swiftc -O -parse-as-library -target "$architecture-apple-macosx14.2" \
        -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs \
        "${sources[@]}" -o "$staging/ImaotoBar-$architecture"
done
lipo -create "$staging/ImaotoBar-arm64" "$staging/ImaotoBar-x86_64" -output "$app/Contents/MacOS/ImaotoBar"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
lipo "$app/Contents/MacOS/ImaotoBar" -verify_arch arm64 x86_64
cmp Resources/Info.plist "$app/Contents/Info.plist"
cmp Sources/ImaotoBar/ThirdParty/AppleLikeWaves/LICENSE "$app/Contents/Resources/AppleLikeWaves-LICENSE.txt"
archive="$output/ImaotoBar-$version-universal.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
cd "$output"
LC_ALL=C shasum -a 256 "${archive##*/}" > SHA256SUMS.txt
echo "$archive"
