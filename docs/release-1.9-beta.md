## Which version should I download?

Check **Apple menu → About This Mac**. If your MacBook Pro has an Intel processor, choose by **macOS version**, even if you have an older model. Apple silicon and Mac OS X 10.4 are outside this beta.

| macOS on your Intel MacBook Pro | Download one ZIP | First test |
| --- | --- | --- |
| **11 Big Sur or newer** | [**ShiftControl 1.9 beta · build 14**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-14-Intel.zip) | Run **Check Compatibility.command**. Then try the dashboard and menu bar. |
| **10.5 Leopard through 10.15 Catalina** | [**Legacy · build 5**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-5-Intel.zip) | Open the native monitor and click the CPU percentage. The same app covers 32-bit Core Duo and 64-bit Intel. |
| **10.5 or 10.6 only, if Legacy won’t start** | [**Classic · build 5**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip) | Try the fallback monitor. It needs Apple’s system Python 2 and PyObjC. |

Only **build 14** offers Speed Shift controls, and only on eligible hardware. **Legacy and Classic are read-only monitors.** The source archives are for developers.

[**Report your result on GitHub**](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml) · [Model compatibility and test evidence](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/compatibility.md) · [Stable 1.8](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.8)

> [!IMPORTANT]
> You can complete all the basic tests without an administrator password or changing any power settings. The main app and Legacy are ad-hoc signed. Classic is unsigned. None are notarized by Apple. If macOS blocks a launch, leave security protections enabled and report the message.

## How to test

### macOS 11 or later · ShiftControl 1.9 beta, build 14

1. Extract the **whole ZIP**. Keep **Check Compatibility.command** next to **ShiftControl.app**. You can leave your existing installation in place.
2. Open **Check Compatibility.command**. It samples for about a second, prints a report in Terminal and uploads nothing. Look for **ShiftControl 1.9 (14)** on the first report line. If the Terminal window closes, open Terminal in the extracted folder and run `./ShiftControl.app/Contents/MacOS/ShiftControl --compatibility`.
3. Review the report and [paste it into the test form](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml). **You can stop here.** A disabled control, missing sensor or blocked launch is useful evidence.
4. To check the interface, quit any other running copy first. Open the dashboard and menu. Do CPU load, active GHz and temperature update? If convenient, check again after a normal wake or a charger change. Record what you saw and which power source was active.

**Already using 1.8 or an earlier beta?** Keep the app that installed your helpers. Versions share preferences and services. Leave Auto Switch, boot restore and Low Power Mode alone for a read-only test. [Review the upgrade guide](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md#before-upgrading-or-uninstalling) before replacing an installation.

### Mac OS X 10.5 through macOS 10.15 · Legacy or Classic, build 5

1. Try **ShiftControl Legacy.app** first. No Python or compiler is required. Allow a few seconds for the menu bar percentage to update.
2. Click the percentage. Check CPU load, battery or adapter status and any temperature reading. A **CPU proximity** reading measures near the processor. GHz needs a 64-bit process and compatible counters.
3. On Leopard or Snow Leopard, if Legacy fails to open, try **ShiftControl Classic.app**. Classic has no GHz display. If you tried both, include the result for each. The included **Read Me** also explains how to print a sample in Terminal.

## What changed since build 12?

- **ShiftControl 1.9 beta, build 14** shows when macOS overrides Energy Performance Preference (EPP) and pauses writes. Eligible Macs can inspect all eight underlying values separately. The app clears stale confirmations after wake, checks again when the CPU service becomes available and tries additional temperature sensors and frequency counters.
- **Legacy 5** combines native 32-bit and 64-bit Intel code in one app. It targets Leopard and later and backs off after repeated temperature sensor failures.
- **Classic 5** reads power directly through IOKit, refreshes after wake and retries unavailable temperature sensors. CPU and power readings continue during sensor outages.

## What to report

[**Open an Intel MacBook Pro test report**](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml). Include your model identifier, CPU, macOS version and build, which ZIP you used, and what worked or failed. Successes count. A useful title might be **MacBookPro13,1 · Monterey · build 14 · EPP override 120**. GitHub issues are public. Remove serial numbers, account names, personal paths and passwords. Please skip full system reports.

Reports are especially helpful from **2016–2017 Macs running Monterey**, **MacBookPro15,4 and 16,3**, and **32-bit Core Duo Macs running Leopard or Snow Leopard**.

<details>
<summary>Optional EPP checks and verification limits</summary>

**Candidate** means the initial hardware and macOS checks passed. The Apple profile line shows factory values. The dial shows your target. **Read EPP** requests administrator approval to verify the live macOS table. If it fails, stop and report the reason.

When macOS reports a nonzero override, EPP writes are paused. If offered, **Inspect workload table…** is an optional read-only check that also requests administrator approval. Report the override separately from the eight underlying values. They can differ. GHz alone cannot verify EPP.

On eligible systems, a lower EPP favors performance and a higher EPP favors efficiency. Applying a value from 0 to 255 changes all eight macOS workload settings through a private interface. This can affect responsiveness, heat and battery life. Auto Switch and boot restore install optional privileged services. None of these changes are needed for a report.

Build 14 passed read-only checks on a MacBookPro16,1 with an i9-9880H running Ventura 13.7.8 (22H730). Writes were simulated across 41 Apple profile entries for 14 candidate model identifiers. Only the earlier build 12 has passed a live write and restore on that one configuration. The 64-bit Legacy monitor and Classic sampler ran on Intel Ventura. A real Core Duo launch, original Leopard and Snow Leopard menus, and the other candidate models still need hardware testing.

</details>

[Source for all three builds](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-14-source.zip) · [SHA-256 checksums](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/SHA256SUMS.txt) · [User guide](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md)

Legacy includes the unmodified Apple Csu-88 startup sources and their licenses in the **Apple-Csu-88** folder. ShiftControl’s own code is MIT licensed.
