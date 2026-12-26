on run argv
    set separatorCharacter to character id 30
    set artworkOutputPath to item 1 of argv

    set favoriteText to ""
    set previousKey to item 2 of argv
    if application "Music" is not running then return ""
    tell application "Music"
        set stateText to player state as text
        if stateText is "stopped" then return ""

        set mediaTrack to current track
        set trackIdentifier to ""
        try
            set trackIdentifier to persistent ID of mediaTrack as text
        end try

        set trackTitle to name of mediaTrack as text
        set trackArtist to ""
        set trackAlbum to ""
        try
            set trackArtist to artist of mediaTrack as text
        end try
        try
            set trackAlbum to album of mediaTrack as text
        end try

        try
            set favoriteText to favorited of mediaTrack as text
        end try
        set trackKey to trackIdentifier
        if trackKey is "" then set trackKey to trackTitle & "|" & trackArtist & "|" & trackAlbum
        set artworkData to missing value
        considering case
            if trackKey is not previousKey then
                try
                    set artworkData to raw data of artwork 1 of mediaTrack
                end try
            end if
        end considering
    end tell

    set artworkPathText to ""
    if artworkData is not missing value then
        try
            set artworkFile to POSIX file artworkOutputPath
            set fileReference to open for access artworkFile with write permission
            set eof of fileReference to 0
            write artworkData to fileReference
            close access fileReference
            set artworkPathText to artworkOutputPath
        on error
            try
                close access fileReference
            end try
        end try
    end if

    return "appleMusic" & separatorCharacter & stateText & separatorCharacter & trackIdentifier & separatorCharacter & trackTitle & separatorCharacter & trackArtist & separatorCharacter & trackAlbum & separatorCharacter & artworkPathText & separatorCharacter & favoriteText
end run
