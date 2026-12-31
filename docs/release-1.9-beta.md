**New in build 17** — You can now turn **Disable Turbo Boost** on or off from the dashboard or the ShiftControl menu bar icon. On eligible Intel MacBook Pros, it limits CPU speed to the processor’s base frequency without changing your Speed Shift EPP presets or Low Power Mode.

## Which version should I download?

Check **Apple menu → About This Mac**. If your MacBook Pro has an Intel processor, choose by **macOS version**, even if you have an older model. Apple silicon and Mac OS X 10.4 are outside this beta.

| macOS on your Intel MacBook Pro | Download one ZIP | First test |
| --- | --- | --- |
| **11 Big Sur or newer** | [**ShiftControl 1.9 beta · build 17**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-17-Intel.zip) | Run **Check Compatibility.command**. Check the **Turbo Boost** line in the report. |
| **10.5 Leopard through 10.15 Catalina** | [**Legacy · build 6**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-6-Intel.zip) | Open the native monitor and click the CPU percentage. The same app covers 32-bit Core Duo and 64-bit Intel. |
| **10.5 or 10.6 only, if Legacy won’t start** | [**Classic · build 5**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip) | Try the fallback monitor. It needs Apple’s system Python 2 and PyObjC. |

**Only build 17 offers Turbo Boost and Speed Shift EPP controls.** ShiftControl checks support for each separately. Legacy and Classic are read-only monitors. Choose an app ZIP above if you want to test ShiftControl. The source archives are for developers.

[**Report your result on GitHub**](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml) · [Model compatibility and test evidence](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/compatibility.md) · [Stable 1.8](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.8)

> [!IMPORTANT]
> You can complete all the basic tests without an administrator password or changing any power settings. The main app and Legacy are ad-hoc signed. Classic is unsigned. None are notarized by Apple. If macOS blocks a launch, leave security protections enabled and report the message.

## How to use Disable Turbo Boost

Find the switch at the **bottom right of the dashboard**, below CPU temperature. You can also click the ShiftControl icon in the menu bar and choose **Disable Turbo Boost** with the window closed. Both controls show the same live setting.

| Switch or menu item | What happens |
| --- | --- |
| **On / checked** | ShiftControl caps the CPU at its base frequency. The CPU can still slow down when idle. |
| **Off / unchecked** | ShiftControl removes its cap and restores the normal ceiling. macOS decides when the CPU boosts. |
| **Unavailable** | Hover over the control for the reason. Please include that message in your report. |

Each change needs **administrator approval**. The cap applies on battery and AC and stays active after you quit ShiftControl. **Restarting clears it.** Auto Switch and Restore EPP at boot only manage EPP.

ShiftControl uses a private macOS CPU power interface (XCPM) to set a soft speed limit. It leaves the processor’s hardware Turbo Boost bit and thermal protections alone. It verifies the limits before and after each change and checks that the cap belongs to ShiftControl before removing it. If macOS resets the limit, reopen the menu to check the current state.

<details>
<summary>See the switch on the build 17 dashboard</summary>

![Build 17 dashboard with Disable Turbo Boost at bottom right. The switch is off in this example.](https://raw.githubusercontent.com/tonydxb1/ShiftControl/refs/tags/v1.9-beta/docs/dashboard.png?build=17)

</details>

### What we measured

On a **MacBookPro16,1 with a Core i9-9880H** running Ventura 13.7.8 (22H730), we used a short single-threaded workload to test the cap and restore it.

| Test phase | Configured CPU limit | Measured active speed |
| --- | --- | --- |
| Before the cap | 4.80 GHz | Above 4 GHz |
| Cap active | 2.30 GHz | 2.304 GHz for nine consecutive half-second samples |
| After removing the cap | 4.80 GHz | Above 4 GHz again |

The 800 MHz minimum, EPP profile revision and Low Power Mode stayed unchanged. **These results are from one Mac.** Other CPUs have different base speeds. Reports from other Intel MacBook Pros are welcome even if a control is unavailable.

## Already using ShiftControl?

Quit the previous copy first and keep it as a backup. **You don’t need to reinstall Auto Switch or boot restore to use the new switch.** Opening build 17 leaves existing background helpers in place. If you also want to upgrade an older EPP helper, follow the [upgrade guide](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md#before-upgrading-or-uninstalling).

## How to test and report a result

- **Build 17** — Extract the whole ZIP. Open **Check Compatibility.command** beside **ShiftControl.app**. The report should start with **ShiftControl 1.9 (17)**. It samples locally and uploads nothing. If the Terminal window closes, open Terminal in the extracted folder and run `./ShiftControl.app/Contents/MacOS/ShiftControl --compatibility`. The report alone is useful.
- **Legacy 6 or Classic 5** — Open the app, wait a few seconds and click the CPU percentage. Check CPU load, power source and temperature. Legacy needs a 64-bit process and compatible counters for GHz. Classic has no GHz display.

**Optional Turbo Boost test** — If the switch starts off, keep the same workload, power source, EPP and Low Power Mode. Turn the switch on in the dashboard, check for the menu checkmark and then turn it off in the menu. Record **CPU limit** and **CPU frequency** separately before, during and after the test. Wait a few seconds after each change so a reading doesn’t span two settings. If the limit cannot be confirmed, stop and check the switch again. Restart to clear a lingering cap.

[**Submit a GitHub test report**](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml). Include your Mac identifier, CPU, macOS version and build, the ZIP you used and what worked or failed. A disabled control or a blocked launch is useful too. GitHub issues are public. Remove serial numbers, account names, personal paths and passwords. Please skip full system reports.

Reports are especially helpful from **2016–2017 Macs running Monterey**, **MacBookPro15,4 and 16,3**, and **32-bit Core Duo Macs running Leopard or Snow Leopard**.

<details>
<summary>Earlier EPP fixes and Legacy 6 changes</summary>

### EPP fixes carried over from build 16

- **Restore EPP at boot.** The helper can now recover if the CPU service appears before its settings are ready or macOS reloads its policy during the first reads. It retries within the existing startup window, before any write. A newer verified setting takes priority. A wake during the wait cancels the startup attempt.
- **Sleep and wake.** A reading from before sleep can no longer be marked verified just because an administrator prompt finished after wake. The dashboard keeps your pending dial value. Use **Read EPP** to confirm the current policy.
- **Auto Switch.** A deliberate manual override no longer triggers a false repair warning after wake. If the charger changes during the final check, the previous power source’s preset is no longer saved for the next boot.
- **When macOS takes control.** The helper rechecks the policy before writing, confirming or restoring EPP. If macOS takes over during a change, ShiftControl withholds confirmation and avoids replaying the old settings over the new policy.
- **MacBookPro15,4 and MacBookPro16,3.** The helper accepts consistent readings of 13% or 12% for three matching workload entries. Mixed readings block writes because the helper cannot reliably restore that table.

### Legacy 6 · 32-bit and 64-bit Intel

- **Faster temperature recovery.** If a known CPU sensor initially gives an invalid reading, Legacy checks it again on the next sample. Previously a recovered, hotter core could be missed for up to 30 seconds. When only a nearby sensor is available, the menu labels it **CPU proximity**.
- **CPU speed limit.** When macOS supplies a limit, the menu and terminal sample show it as a percentage. A 100% limit can appear while the CPU is idle. **Active speed** is the separate GHz reading. Systems without a usable limit hide that row.

**Classic 5 is unchanged.** It remains the fallback for Leopard and Snow Leopard if Legacy won’t launch.

</details>

<details>
<summary>Optional EPP checks and verification limits</summary>

**Candidate** means the initial hardware and macOS checks passed. The Apple profile line shows factory values. The dial shows your target. **Read EPP** requests administrator approval to verify the live macOS table. If it fails, stop and report the reason.

When macOS reports a nonzero override, EPP writes are paused. If offered, **Inspect workload table…** is an optional read-only check that also requests administrator approval. Report the override separately from the eight underlying values. They can differ. GHz alone cannot verify EPP.

On eligible systems, a lower EPP favors performance and a higher EPP favors efficiency. Applying a value from 0 to 255 changes all eight macOS workload settings through a private interface. This can affect responsiveness, heat and battery life. Auto Switch and boot restore install optional privileged services. None of these changes are needed for a report.

**Hardware testing** — Build 17 passed read-only checks on a MacBookPro16,1 with an i9-9880H running Ventura 13.7.8 (22H730). Only build 12 has passed a live EPP write and restore on that configuration. Legacy 6’s 64-bit menu and CPU speed limit were tested on Ventura.

**Simulated testing** — Build 17 covered all 256 EPP values across 41 Apple profiles for 14 candidate model identifiers. Boot restore, charger transitions, wake and rollback were simulated. The Legacy 6 i386 monitor methods ran in a Core Duo emulator with simulated system calls. A real Core Duo launch, Leopard and Snow Leopard menus, and the other Intel models still need hardware testing.

</details>

[Source for all three builds](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-17-source.zip) · [SHA-256 checksums](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/SHA256SUMS.txt) · [User guide](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md)

Legacy includes the unmodified Apple Csu-88 startup sources and their licenses in the **Apple-Csu-88** folder. ShiftControl’s own code is MIT licensed.
