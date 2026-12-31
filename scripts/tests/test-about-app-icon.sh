#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE_FILE="$SCRIPT_DIR/../../Sources/ImaotoBar/UI/Preferences/PreferencesView.swift"
INFO_PLIST="$SCRIPT_DIR/../../Resources/Info.plist"

if rg -q 'Image\(systemName: "music\.note\.list"\)' "$SOURCE_FILE"; then
    echo 'FAIL: About preferences still show the generic music-note system icon'
    exit 1
fi

if ! rg -q 'Image\(nsImage: NSApp\.applicationIconImage\)' "$SOURCE_FILE"; then
    echo 'FAIL: About preferences do not use the application icon'
    exit 1
fi

if ! rg -q 'forInfoDictionaryKey: "CFBundleShortVersionString"' "$SOURCE_FILE"; then
    echo 'FAIL: About preferences do not read the bundled version'
    exit 1
fi

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
if ! [[ "$version" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]; then
    echo "FAIL: invalid application version $version"
    exit 1
fi

for bundle in "$@"; do
    for key in CFBundleShortVersionString CFBundleVersion; do
        if [[ "$(/usr/libexec/PlistBuddy -c "Print :$key" "$bundle/Contents/Info.plist")" != "$(/usr/libexec/PlistBuddy -c "Print :$key" "$INFO_PLIST")" ]]; then
            echo "FAIL: $bundle $key differs from source"
            exit 1
        fi
    done
done

echo "PASS: About preferences use the application icon and bundled version $version"
