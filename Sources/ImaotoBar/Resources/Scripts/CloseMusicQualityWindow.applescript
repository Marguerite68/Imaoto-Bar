on run argv
    if application "Music" is not running then return
    set windowID to (item 1 of argv) as integer
    set originKind to item 2 of argv
    tell application "Music"
        if not (exists browser window id windowID) then return
        if not (collapsed of browser window id windowID) then return
        if originKind is "new" then
            close browser window id windowID
        else if originKind is "hidden" then
            set visible of browser window id windowID to false
        end if
    end tell
end run
