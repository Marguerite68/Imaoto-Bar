#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
MUSIC_SCRIPT="$PROJECT_DIR/Sources/NowPlayingBar/Resources/Scripts/ReadMusic.applescript"
PROVIDER="$PROJECT_DIR/Sources/NowPlayingBar/Providers/Players/AppleMusicProvider.swift"

if ! rg -q '^on run argv$' "$MUSIC_SCRIPT"; then
    echo 'FAIL: Music artwork script does not accept an app-controlled cache path'
    exit 1
fi

if ! rg -q 'raw data of artwork 1 of mediaTrack' "$MUSIC_SCRIPT"; then
    echo 'FAIL: Music artwork script does not export raw artwork data'
    exit 1
fi

if ! rg -q 'write artworkData to fileReference' "$MUSIC_SCRIPT"; then
    echo 'FAIL: Music artwork script does not write artwork to the cache file'
    exit 1
fi

if ! rg -q 'destination.path, previousKey' "$PROVIDER"; then
    echo 'FAIL: provider does not supply a controlled artwork cache path to Music'
    exit 1
fi

rg -q 'if trackKey is not previousKey then' "$MUSIC_SCRIPT"
mkdir -p "$PROJECT_DIR/.build/media"
osacompile -o "$PROJECT_DIR/.build/media/ReadMusic.scpt" "$MUSIC_SCRIPT"

# Exercise the actual key comparison and export code without opening Music.
# Replace only the external player queries with a stable track and sample bytes.
work="$(mktemp -d "$PROJECT_DIR/.build/media/fixture.XXXXXX")"
trap 'rm -f "$work/fixture.applescript" "$work/artwork" "$work/repeat"; rmdir "$work"' EXIT
awk '
    /if application "Music" is not running/ {
        print "    set stateText to \"playing\""
        print "    set trackIdentifier to item 3 of argv"
        print "    set trackTitle to \"Title\""
        print "    set trackArtist to \"Artist\""
        print "    set trackAlbum to \"Album\""
        skip = 1
    }
    /set trackKey to trackIdentifier/ { skip = 0 }
    skip || /end tell/ { next }
    { sub(/raw data of artwork 1 of mediaTrack/, "\"cover\""); print }
' "$MUSIC_SCRIPT" > "$work/fixture.applescript"
osascript "$work/fixture.applescript" "$work/artwork" "" "A" >/dev/null
test -s "$work/artwork"
osascript "$work/fixture.applescript" "$work/repeat" "A" "A" >/dev/null
test ! -e "$work/repeat"
osascript "$work/fixture.applescript" "$work/repeat" "Title|Artist|Album" "" >/dev/null
test ! -e "$work/repeat"
osascript "$work/fixture.applescript" "$work/repeat" "A" "B" >/dev/null
test -s "$work/repeat"
echo 'PASS: Music script compiles and exports only on changed keys, including missing track IDs'
