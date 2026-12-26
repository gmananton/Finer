-- Request the whole selection in one call. Keep individual failures visible
-- if a virtual item cannot be represented by an alias.
with timeout of 5 seconds
    tell application id "com.apple.finder"
        try
            return selection as alias list
        on error errMsg number errCode
            if errCode is -1743 or errCode is -1712 then error errMsg number errCode
            set paths to {}
            repeat with selectedItem in (get selection)
                try
                    set end of paths to (get URL of selectedItem)
                on error
                    set end of paths to missing value
                end try
            end repeat
            return paths
        end try
    end tell
end timeout
