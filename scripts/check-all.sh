#!/usr/bin/env bash
# Full regression on a Mac with a logged-in desktop session.
set -euo pipefail
cd "$(dirname "$0")/.."

for configuration in debug release; do
    bash scripts/build-app.sh "$configuration"
    app="build/$configuration/ImaotoBar.app"
    codesign --verify --deep --strict "$app"
    for source in Sources/ImaotoBar/Resources/Scripts/*.applescript; do
        cmp "$source" "$app/Contents/Resources/Scripts/${source##*/}"
    done
done

for test in scripts/test-*.sh; do
    echo "Running $test"
    case "$test" in
        scripts/test-about-app-icon.sh) bash "$test" build/{debug,release}/ImaotoBar.app ;;
        scripts/test-media.sh) bash "$test" --distributed ;;
        *) bash "$test" ;;
    esac
done
