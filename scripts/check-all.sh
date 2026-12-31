#!/usr/bin/env bash
# Full regression on a Mac with a logged-in desktop session.
set -euo pipefail
cd "$(dirname "$0")/.."

for configuration in debug release; do
    bash scripts/build-app.sh "$configuration"
    app="build/$configuration/ImaotoBar.app"
    codesign --verify --deep --strict "$app"
    cmp Resources/Info.plist "$app/Contents/Info.plist"
    cmp Resources/ImaotoBar.icns "$app/Contents/Resources/ImaotoBar.icns"
    cmp Resources/Assets/github.svg "$app/Contents/Resources/Assets/github.svg"
    cmp Sources/ImaotoBar/ThirdParty/AppleLikeWaves/LICENSE "$app/Contents/Resources/AppleLikeWaves-LICENSE.txt"
    for source in Sources/ImaotoBar/Resources/Scripts/*.applescript; do
        cmp "$source" "$app/Contents/Resources/Scripts/${source##*/}"
    done
done

for test in scripts/tests/test-*.sh; do
    echo "Running $test"
    case "$test" in
        scripts/tests/test-about-app-icon.sh) bash "$test" build/{debug,release}/ImaotoBar.app ;;
        scripts/tests/test-media.sh) bash "$test" --distributed ;;
        *) bash "$test" ;;
    esac
done
