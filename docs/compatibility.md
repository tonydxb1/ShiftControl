# Intel MacBook Pro test builds • ShiftControl 1.9

**Start with the read-only check.** Extract the whole 1.9 beta folder and open **Check Compatibility.command** beside ShiftControl.app. The command samples the CPU for one second without requesting administrator access. It prints a report in Terminal. It does not collect a serial number, open a network connection or change a power setting. If Terminal closes automatically, run the following command from the extracted folder.

```sh
./ShiftControl.app/Contents/MacOS/ShiftControl --compatibility
```

[Public beta • build 17](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.9-beta) · [Report a result on GitHub](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml)

The current downloads are **1.9 (17)**, **Legacy 6** and **Classic 5**.

**Build 17** adds the [Disable Turbo Boost switch](guide.md#disable-turbo-boost). Its availability is checked independently of EPP. Look for the **Turbo Boost** line in the report. If the switch is unavailable, hover over it to see why.

Select the build you tried in the report form and include its number in the title. Please include successful results, too. A read-only report is enough. If the check cannot run, share your model, CPU, macOS version and the exact message you saw. GitHub issues are public.

| Mac and system | Choose this build | What to expect |
| --- | --- | --- |
| 2016–2020 Intel MacBook Pro on macOS 11 or later | ShiftControl 1.9 beta | Speed Shift on eligible configurations, monitoring and independent Low Power Mode detection |
| Earlier Intel MacBook Pro on macOS 11 or later | ShiftControl 1.9 beta | Monitoring and any available Low Power Mode controls |
| Intel MacBook Pro running Mac OS X 10.5 through macOS 10.15, including 32-bit Core Duo | ShiftControl Legacy build 6, combined Intel ZIP | Read-only native menu bar monitor. Temperature depends on exposed sensors. GHz requires a 64-bit process with compatible counters |
| Alternative for Mac OS X 10.5–10.6 | ShiftControl Classic build 5 | Experimental menu bar monitor using the system Python and PyObjC. No GHz display |

On older systems, try [Legacy 6](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-6-Intel.zip) first, including on a 32-bit Core Duo. If it fails to open on Leopard or Snow Leopard, try [Classic 5](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip) and report both results.

Find your [Mac model identifier](https://support.apple.com/en-au/108052) with `sysctl -n hw.model`. Mac OS X Tiger and Apple silicon are outside these builds. Legacy and Classic cannot set EPP. Earlier CPUs without [Intel hardware-controlled performance states and the EPP feature](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=462) cannot use the 0–255 control. Enhanced SpeedStep is a separate capability managed by macOS.

The main app and Legacy have local ad-hoc signatures. Classic is unsigned. None are notarized. macOS may block them. Use a trusted build or review and compile the source. Keep security protections enabled.

## Reading the report

- **CPU flags** shows whether the processor advertises hardware-managed performance states and EPP.
- **Profiles** counts the Mac’s Apple frequency tables, lists the format and number of steps, and flags the first problem if a profile fails validation. One incompatible table can disable writes for the whole board.
- **Apple profile** gives factory values stored on disk. A stored override describes the profile, even when macOS has left it inactive.
- **XCPM** reports the device, live profile revision, CPU power mode and live override. A live override of 0 means macOS reports no override. The CPU’s preference can still be higher than 0. A live override of 1–255 pauses EPP writes. The dashboard and menu show the override separately from a verified policy reading.
- **CPU proximity** means the only temperature available was near the CPU. It can be cooler than the processor. A switch between proximity and processor sensors starts a fresh temperature trace and keeps frequency history intact.

If the CPU service is still loading at login, ShiftControl checks again in the dashboard and menu. After sleep, the app discards pre-wake readings until it receives new confirmation. Keep any earlier version with active background services installed until you are ready to migrate.

## What a candidate result means

The app checks the Intel CPU, hardware model and board pairing, Darwin kernel 20–25, XCPM state, device and Apple's local X86PlatformPlugin profiles. The separate **Read EPP** button requests administrator approval to read the live XCPM v2 policy and compare it with the matching Apple profile. A successful read verifies the table at that moment. It does not measure a hardware EPP register or guarantee a particular CPU speed. Incompatible tables, unknown formats, active overrides and undetected hardware prevent EPP changes.

The table uses resources from Ventura 13.7.8 build 22H730. On 2016 MacBook Pros, [Apple lists Monterey as the newest compatible system](https://support.apple.com/en-us/108052). We especially need reports from those Macs running Monterey. The local Ventura files cannot verify their live settings. The app reads the local resources on each Mac. It never writes the table from another model. The [model and board list](../Helper/Models.def) uses [published board identifiers](https://github.com/dortania/OpenCore-Legacy-Patcher/blob/main/opencore_legacy_patcher/datasets/smbios_data.py).

| Model | Local profiles tested | Frequency steps | Apple base EPP | Physical verification |
| --- | ---: | ---: | ---: | --- |
| MacBookPro13,1 | 2 | 5 | 128 | Pending, check override |
| MacBookPro13,2 | 3 | 5 | 146 | Pending |
| MacBookPro13,3 | 3 | 6 | 128 | Pending |
| MacBookPro14,1 | 2 | 5 | 128 | Pending, check override |
| MacBookPro14,2 | 3 | 5 | 146 | Pending |
| MacBookPro14,3 | 3 | 6 | 128 | Pending |
| MacBookPro15,1 | 5 | 7 | 128 | Pending |
| MacBookPro15,2 | 3 | 7 | 144 | Pending |
| MacBookPro15,3 | 5 | 7 | 128 | Pending |
| MacBookPro15,4 | 2 | 7 | 144 | Pending, check scale conversion |
| MacBookPro16,1 | 3 | 7 | 128 | i9-9880H, Ventura 13.7.8 only |
| MacBookPro16,2 | 2 | 11 | 128 | Pending |
| MacBookPro16,3 | 2 | 7 | 144 | Pending, check scale conversion |
| MacBookPro16,4 | 3 | 7 | 128 | Pending |

Apple's Ventura resources for MacBookPro13,1 and 14,1 specify an EPP override of 120. If macOS activates it, the app leaves EPP under system control. The 15,4 and 16,3 resources use a 13% workload scale in three places. Build 16 accepts either three 13% readings or three matching truncated 12% readings for those positions. A mixture cannot be reliably reproduced and blocks writes. Physical verification is still needed.

The 41 frequency vectors also matched the corresponding files in this [July 2022 OpenCore Legacy Patcher archive](https://github.com/dortania/OpenCore-Legacy-Patcher/commit/c96dac7cd4c3c166dd32716965856590d1172d4e) byte for byte. The archive does not identify the original macOS build. Matching files cannot confirm how Big Sur or Monterey handles the live policy.

## How to test on another Mac

1. **Check compatibility.** Review the local report before sharing. A useful report includes the Mac identifier, CPU, OS build, displayed reason or candidate result, and whether frequency and temperature appeared.
2. **Check the app.** Quit any other running copy first. Open the dashboard and menu. Verify that CPU load updates and missing sensors show as unavailable. Record any reason shown for disabled EPP controls.
3. **Optionally inspect the live table.** Both checks below require administrator approval. Leave Disable Turbo Boost, Apply, Auto Switch, boot restore and Low Power Mode alone for a read-only evaluation.
   - If macOS controls EPP, build 14 or later may offer **Inspect workload table…**. Record the override separately from the eight underlying settings or share the exact error. The override can mask those settings. Stop here while controls are unavailable.
   - If **Read EPP** is available, use it once and record the result or complete error. Stop if the read failed.
4. **For an optional write test**, save work first. The helper uses a private macOS interface. On a Mac with no automatic power utility active, run the helper's `check` command below. It changes only the global EPP by one step, verifies the other fields, restores the initial policy and checks it again. A successful line includes `TESTED` and `RESTORED`. Read EPP again. If recovery cannot be verified, stop testing, disable any automatic EPP services and restart to reload Apple's policy.

```sh
sudo ./ShiftControl.app/Contents/Helpers/ShiftHelper check
```

Only run an administrator command for code you trust. No administrator command is needed to generate the report. Do not send passwords, account names, full system reports or serial numbers. A change in GHz alone cannot establish that an EPP value took effect.

## Optional Turbo Boost test for build 17

The read-only report is enough. If you choose to test the cap, keep your workload, power source, EPP and Low Power Mode steady. Record **CPU limit** and **CPU frequency** separately. If the switch starts off, turn it on in the dashboard and check for the menu checkmark. Allow a few seconds for the readings to settle. Turn it off in the menu and verify that the original limit returns. Each change requires administrator approval. If the app cannot confirm the result, stop and check the switch again. Restart to clear a lingering cap.

## Evidence for this beta

- **Build 17 hardware test.** On a MacBookPro16,1 with an i9-9880H running Ventura 13.7.8 (22H730), a short single-threaded workload exceeded 4 GHz before and after the test. Nine consecutive half-second samples settled at 2.304 GHz with the 2300 MHz cap. The helper restored the 4800 MHz maximum, preserved the 800 MHz minimum and left the EPP profile revision and Low Power Mode unchanged. Other processors and macOS builds still need hardware testing. The preview passed both Turbo Boost actions and menu checks. Some unrelated dial and button tests were inconclusive when the preview lost focus.
- **Build 17 simulated checks.** Tests covered both directions, conflicting limits, unknown interface versions, stale records, failed writes and readback retries. The EPP suite used all 256 values across 41 Apple profiles.

- **Build 16 on the physical MacBookPro16,1.** The extracted read-only report found three valid Apple vectors and returned active speed across 16 threads and a TCXC temperature. The preview passed its menu, wake and override tests. The unprivileged AppleScript tests passed with a fake helper. No build 16 CPU write, physical restart or helper installation was attempted.
- **Build 16 startup and profile checks.** In the simulated MacBookPro13,1 startup test, one failed read or a table reload during the first two reads left the earlier helper at the factory value of 128. Build 16 opened the device again and restored 185 with one write. Separate tests check that a newer same-boot setting wins, that a wake stops the retry and that a failed write cannot restart the boot attempt. Tests on the four MacBookPro15,4 and 16,3 fixtures accepted all eight consistent workload scale combinations and rejected all 24 mixed combinations before writing. These tests use a simulated CPU.
- **Development build 15** on MacBookPro16,1 with an i9-9880H and Ventura 13.7.8 (22H730). The extracted app's read-only report found three valid Apple profiles, 16 reporting threads, active GHz and TCXC temperature. The preview tested manual exceptions, stale confirmations and wake handling. The AppleScript transport test used a fake helper without elevation. All EPP writes, wake events, charger changes, service installations and upgrades were simulated.
- **Build 15 timing tests.** On the simulated MacBookPro13,1 profile, the build 14 helper confirmed 185 even when a macOS override appeared during its final pre-write read. Under the same conditions build 15 skipped the write. When the override appeared after the write, the helper withheld confirmation and avoided replaying an old profile during rollback. Across 41 Apple profiles, tests also covered wake during a transaction, takeover during startup registration, charger changes during verification and recovery when macOS returns control. The upgrade tests used the released Auto Switch binaries from builds 12 and 14.
- **Earlier build 12** on the physical MacBookPro16,1. The earlier helper changed the base EPP from 185 to 186 and returned all eight readings to 185. The live report returned active frequency across 16 threads and CPU temperature. A second build with the optional frequency library deliberately unavailable still showed CPU load, temperature and EPP eligibility. No beta job was installed.
- **Local build 13** on the same Mac. The read-only check found all three Apple vectors, a seven-step table and a live override of zero. Five consecutive samples returned active speed across 16 threads and temperature. The two older monitors also returned CPU load, power source and temperature on Ventura. The build 13 helper was tested with simulated writes only.
- **Published build 14** on the same Mac. The packaged report found all three vectors and a live override of zero. Five consecutive sensor samples returned GHz across 16 threads and TCXC temperature. A live override was unavailable for testing. Override inspection and all writes were simulated. The simulated helper opened the device read-only, checked the table twice and left the saved startup profile unchanged. It rejected a changed override or revision during inspection. The preview verified that a wake or a new override clears the sheet without changing the pending EPP.
- **Simulated override transitions** covered a macOS override that restores the factory table without changing the revision counter. Auto Switch retired its earlier confirmation, made no request to the CPU device during the override, restored the assignment once the override cleared, and preserved a separate manual adjustment.
- Offline tests exercised 41 Apple vector entries on a simulated XCPM device. Those 41 entries contain 26 distinct byte sequences. Tests covered every EPP value from 0 to 255, forced reapplication, restore, helper failures, power transitions, simulated wake, startup, overrides and rollback. Tests for the four entries on MacBookPro15,4 and 16,3 also covered apply, reapply, check and restore with the truncated scale in all three affected positions. The model tests include all 27 earlier Intel identifiers. No Apple resource data is packaged.
- The other 13 Speed Shift model identifiers, other OS builds, actual reboots, sleep/wake and charger transitions with this beta have not been verified on hardware.
- **Legacy and Classic build 5** are experimental. The extracted native monitor passed signature and Leopard import checks for both Intel architectures. The 64-bit sample and a native menu test ran on Ventura. The 32-bit executable needs an older Mac. The Classic sample ran under Python 2.5.6 and 2.7.18 on Intel Ventura. The Classic menu entry point was exercised with simulated 32-bit and 64-bit system calls. See the [Legacy notes](../Legacy/README.md).
- **Legacy 6** passed both Intel signature and import checks. On Ventura the optional CPU speed limit matched the reading from macOS. A Core Duo emulator ran the extracted 32-bit monitor's sampling, refresh and wake methods with simulated system calls. It reproduced a missed temperature recovery in build 5 and verified that build 6 picked up the hotter core on the next refresh. Leopard startup, real 32-bit sensors and a physical wake still need hardware tests.
