-- Run the interactive helper only after matching the digest compiled into the app.
on run argv
    set helperPath to item 1 of argv
    set expectedHash to item 2 of argv
    set operation to item 3 of argv
    if operation is "switch-upgrade" then
        set promptText to "Update ShiftControl Auto Switch? Keep existing power assignments, verify EPP now, on power changes, after wake and once a minute while awake. Correct mismatches automatically."
    else if operation is "switch-on" then
        set batteryTarget to item 5 of argv
        set adapterTarget to item 7 of argv
        if item 4 of argv is "0" then set batteryTarget to "keep current"
        if item 6 of argv is "0" then set adapterTarget to "keep current"
        set promptText to "Enable automatic EPP switching for this Mac? Battery · " & batteryTarget & "   Plugged in · " & adapterTarget & ". The background helper applies the active preset now and on power changes, even when ShiftControl is closed."
    else if operation is "switch-off" then
        set promptText to "Remove the automatic EPP switching helper and its power assignments? Your current EPP and boot restore setting will stay unchanged."
    else if operation is "startup-on" then
        set promptText to "Install ShiftControl’s one-time boot job for this Mac? It will restore the last verified EPP profile at each restart without opening the app."
    else if operation is "startup-off" then
        set promptText to "Remove ShiftControl’s startup job and saved boot profile? Your current CPU setting will stay unchanged."
    else if operation is "turbo-disable" then
        set promptText to "Disable Turbo Boost by capping CPU speed at the base frequency? This applies to battery and AC until you turn the switch off or restart. EPP and Low Power Mode stay unchanged."
    else if operation is "turbo-restore" then
        set promptText to "Allow Turbo Boost again by restoring the normal CPU speed limit? macOS will continue to manage speed and temperature."
    else if operation is "power" then
        set supply to item 4 of argv
        set setting to item 5 of argv
        if supply is "battery" then
            set supplyText to "battery power"
        else if supply is "adapter" then
            set supplyText to "AC power"
        else
            error "Unknown power source."
        end if
        if setting is "check" then
            set promptText to "ShiftControl will turn Low Power Mode off briefly on " & supplyText & ", verify it, then turn it back on."
        else if setting is "1" or setting is "0" then
            set modeText to "off"
            if setting is "1" then set modeText to "on"
            set promptText to "ShiftControl wants to turn Low Power Mode " & modeText & " for " & supplyText & ". This setting persists after restart."
        else
            error "Unknown power setting."
        end if
    else if operation is "inspect-table" then
        set promptText to "Read the underlying Intel Speed Shift table? macOS controls EPP. No settings will change."
    else if operation is "read" then
        set promptText to "ShiftControl wants to read your current Intel Speed Shift policy."
    else if operation is "check" then
        set promptText to "ShiftControl will test EPP by one step, verify it, then restore your current CPU policy."
    else if operation is "restore" then
        set promptText to "ShiftControl wants to restore Apple’s default Intel Speed Shift preferences."
    else if operation is "reapply" then
        set promptText to "Send Intel Speed Shift EPP " & (item 4 of argv) & " again and verify all eight settings? This makes a fresh request even if the current policy already matches."
    else if operation is "apply" then
        set promptText to "ShiftControl wants to set Intel Speed Shift EPP to " & (item 4 of argv) & "."
    else
        error "Unknown action."
    end if
    set args to quoted form of operation
    if operation is "switch-on" then
        repeat with i from 4 to 7
            set args to args & " " & quoted form of (item i of argv)
        end repeat
    end if
    if operation is "power" then set args to args & " " & quoted form of supply & " " & quoted form of setting
    if operation is "apply" or operation is "reapply" then set args to args & " " & quoted form of (item 4 of argv)
    set cmd to "set -eu
umask 077
d=$(/usr/bin/mktemp -d /private/tmp/ShiftControl.XXXXXXXX)
trap '/bin/unlink \"$d/tool\" 2>/dev/null || true; /bin/rmdir \"$d\"' EXIT
/bin/cat " & quoted form of helperPath & " > \"$d/tool\"
digest=$(/usr/bin/openssl dgst -sha256 -r \"$d/tool\")
if [ \"${digest%% *}\" != " & quoted form of expectedHash & " ]; then echo 'ShiftControl: Helper integrity check failed.' >&2; exit 1; fi
/bin/chmod 700 \"$d/tool\"
\"$d/tool\" " & args
    with timeout of 180 seconds
        return do shell script cmd with prompt promptText with administrator privileges
    end timeout
end run
