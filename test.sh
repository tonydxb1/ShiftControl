#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh
python3 Tests/fixtures.py
flags=(-IBuild -std=gnu11 -Wall -Wextra -Werror -O2)
xcrun clang "${flags[@]}" Tests/StartupTests.c -o Build/StartupTests
Build/StartupTests
xcrun clang "${flags[@]}" Tests/SwitchInstallTests.c -o Build/SwitchInstallTests
Build/SwitchInstallTests
xcrun clang "${flags[@]}" -DSTARTUP_FIXTURE -DSHIFT_STARTUP -DSHIFT_SWITCH_ONLY Tests/TransactionTests.c -o Build/SwitchTests
for fixture in Build/fixture{0,1,2}; do Build/SwitchTests "$fixture"; done
xcrun clang "${flags[@]}" -DSTARTUP_FIXTURE -DSHIFT_STARTUP -DSHIFT_BOOT_ONLY Tests/TransactionTests.c -o Build/BootTests
xcrun clang "${flags[@]}" -DSTARTUP_FIXTURE -DSHIFT_STARTUP Tests/TransactionTests.c -o Build/SaveTests
for fixture in Build/fixture{0,1,2}; do Build/BootTests "$fixture"; Build/SaveTests "$fixture"; done
xcrun clang -std=gnu11 -Wall -Wextra -Werror -O2 Tests/PowerTests.c -o Build/PowerTests
Build/PowerTests
xcrun swiftc -module-cache-path Build/modules -lIOReport App/History.swift App/Frequency.swift App/CPUTemperature.swift Tests/HistoryTests.swift -o Build/HistoryTests
Build/HistoryTests
engine=(App/Presets.swift App/PowerPresets.swift App/Engine.swift)
xcrun swiftc -module-cache-path Build/modules Tests/PresetTests.swift "${engine[@]}" Build/Embedded.swift -o Build/PresetTests
Build/PresetTests
xcrun swiftc -module-cache-path Build/modules Tests/PowerPresetTests.swift "${engine[@]}" Build/Embedded.swift -o Build/PowerPresetTests
Build/PowerPresetTests
xcrun clang -Wall -Wextra -Werror -O2 Tests/PolicyTests.c -o Build/PolicyTests
xcrun clang -std=gnu11 -Wall -Wextra -Werror -O2 Tests/TransactionTests.c -o Build/TransactionTests
Build/PolicyTests Build/fixture{0,1,2}
for fixture in Build/fixture{0,1,2}; do Build/TransactionTests "$fixture"; done
if [[ "${1:-}" = "--transport" ]]; then
    # This test removes elevation entirely and runs a fake helper as the current user.
    mkdir -p Build/Transport/{MacOS,Helpers}
    fake=Build/Transport/Helpers/ShiftHelper
    xcrun clang Tests/FakeHelper.c -o "$fake"
    hash="$(/usr/bin/openssl dgst -sha256 -r "$fake" | cut -d' ' -f1)"
    sed -e "1c\\
let helperDigest = \"$hash\"" -e 's/ with prompt promptText with administrator privileges//' Build/Embedded.swift > Build/Transport.swift
    if grep -q 'administrator privileges' Build/Transport.swift; then exit 1; fi
    xcrun swiftc -D TEST_TRANSPORT -module-cache-path Build/modules Tests/EngineTests.swift "${engine[@]}" Build/Transport.swift -o Build/Transport/MacOS/Tests
    Build/Transport/MacOS/Tests
else
    xcrun swiftc -module-cache-path Build/modules Tests/EngineTests.swift "${engine[@]}" Build/Embedded.swift -o Build/EngineTests
    Build/EngineTests
fi
