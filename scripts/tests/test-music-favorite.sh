#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build/media
source_file=Sources/ImaotoBar/Resources/Scripts/SetFavorite.applescript
osacompile -o .build/media/SetFavorite.scpt "$source_file"

# Exercise the guard and write with an in-memory track. Never send Apple events to Music.
fixture=.build/media/FavoriteFixture.applescript
awk '
    /if application "Music" is not running/ {
        print "    script mediaTrack"
        print "        property trackName : \"Sample\""
        print "        property trackArtist : \"Artist\""
        print "        property trackAlbum : \"Album\""
        print "        property liked : false"
        print "    end script"
        print "    set liked of mediaTrack to (item 4 of argv is \"true\")"
        skip = 1
    }
    /set trackKey to ""/ { skip = 0 }
    skip || /end tell/ { next }
    {
        sub(/persistent ID of mediaTrack/, "item 5 of argv")
        gsub(/name of mediaTrack/, "trackName of mediaTrack")
        gsub(/artist of mediaTrack/, "trackArtist of mediaTrack")
        gsub(/album of mediaTrack/, "trackAlbum of mediaTrack")
        gsub(/favorited of mediaTrack/, "liked of mediaTrack")
        print
    }
' "$source_file" > "$fixture"
if grep -q 'application "Music"' "$fixture"; then exit 1; fi
test "$(osascript "$fixture" A true Sample false A)" = true
test "$(osascript "$fixture" A false Sample true A)" = false
test "$(osascript "$fixture" A true Sample false B)" = changed
test "$(osascript "$fixture" A true Different false A)" = changed
test "$(osascript "$fixture" 'Sample|Artist|Album' true Sample false '')" = true
echo 'PASS: Music favorite script, add, remove, track guards and fallback identity'
