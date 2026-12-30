#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="ShiftControl.app/Contents/MacOS/ShiftControl"
if [[ ! -x "$app" ]]; then
    echo "Keep this command beside ShiftControl.app in the extracted test folder."
    exit 1
fi
echo "Checking this Mac locally. No settings will be changed."
echo
"./$app" --compatibility
echo
echo "Nothing was uploaded. Review the report before sharing it."
