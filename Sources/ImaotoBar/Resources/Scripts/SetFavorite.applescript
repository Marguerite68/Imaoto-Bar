on run argv
    set expectedKey to item 1 of argv
    set desired to (item 2 of argv is "true")
    if application "Music" is not running then return "inactive"
    tell application "Music"
        if player state is "stopped" then return "inactive"
        set mediaTrack to current track
        set trackKey to ""
        try
            set trackKey to persistent ID of mediaTrack as text
        end try
        if trackKey is "" then
            set trackKey to (name of mediaTrack as text) & "|" & (artist of mediaTrack as text) & "|" & (album of mediaTrack as text)
        end if
        considering case
            if trackKey is not expectedKey or (name of mediaTrack as text) is not item 3 of argv then return "changed"
        end considering
        if (favorited of mediaTrack) is not desired then set favorited of mediaTrack to desired
        return favorited of mediaTrack as text
    end tell
end run
