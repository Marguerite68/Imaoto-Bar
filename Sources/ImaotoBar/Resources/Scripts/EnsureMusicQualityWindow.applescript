on run
    if application "Music" is not running then return ""
    tell application "Music"
        if (player state as text) is not "playing" then return ""
        set wasFrontmost to frontmost
        set originKind to "new"
        if (count of browser windows) > 0 then
            if (count of browser windows) is not 1 then return ""
            if (visible of browser window 1) or (collapsed of browser window 1) then return ""
            set originKind to "hidden"
            set windowID to id of browser window 1
            set visible of browser window id windowID to true
        else
            reopen
            repeat 20 times
                if (count of browser windows) > 0 then exit repeat
                delay 0.05
            end repeat
            if (count of browser windows) is not 1 then return ""
            set windowID to id of browser window 1
        end if
        set collapsed of browser window id windowID to true
        if not wasFrontmost then set frontmost to false
        return originKind & "|" & (windowID as text)
    end tell
end run
