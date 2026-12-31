# ShiftControl 1.9 beta · Build 17 user guide

Want one setup for working away from a charger and another for your desk? Start with [Save power on battery](#save-power-on-battery). For a temporary change, use [the menu bar](#use-the-menu-bar).

[Download build 17](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.9-beta) · [Compatibility](#check-your-mac) · [Controls](#what-each-control-changes) · [Check battery use](#check-battery-use) · [Troubleshooting](#troubleshooting) · [Undo changes](#undo-changes)

This guide covers the full macOS app. The screenshots come from the build 17 preview on an Intel MacBook Pro. They show the dashboard on battery and the menu on AC. The preset values are examples. For other downloads, see the [stable 1.8 guide](guide.md) or [Legacy and Classic instructions](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/Legacy/README.md).

## Check your Mac

1. Open **Apple menu → About This Mac**. Look for an Intel processor, a MacBook Pro model and macOS 11 Big Sur or later. Compare your [MacBook Pro model](https://support.apple.com/en-us/108052) with the [14 candidate model identifiers](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/compatibility.md). The CPU controls target 2016–2020 Intel models. Earlier models can try monitoring and any available Low Power Mode controls.
2. Download [ShiftControl-1.9-beta-17-Intel.zip](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-17-Intel.zip). To check the download, run `shasum -a 256 ShiftControl-1.9-beta-17-Intel.zip` in its folder and compare the result with the matching line in [SHA256SUMS.txt](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/SHA256SUMS.txt).
3. Extract the whole ZIP. Open **Check Compatibility.command** beside **ShiftControl.app**. The report starts with **ShiftControl 1.9 (17)** and runs locally without a password. It leaves settings unchanged and uploads nothing. If the Terminal window closes too quickly, open Terminal in the extracted folder and run the command below.
4. Quit any other running copy. If you have existing helpers, read [Upgrade or uninstall](#upgrade-or-uninstall) first. Move **ShiftControl.app** to Applications and open it. You can monitor CPU load, speed and temperature without installing a helper.

```sh
./ShiftControl.app/Contents/MacOS/ShiftControl --compatibility
```

| Report line | What to do |
| --- | --- |
| **Speed Shift · Candidate** | Click **Read EPP** and approve the read. Wait for a verified value. Stop if the read fails. |
| **Turbo Boost · Cap available** | The preliminary checks passed. The helper checks the live limits again before changing them. |
| **Low Power · supported** | The switch changes the profile for the current power source. ShiftControl needs macOS 12 or later and detectable battery and AC profiles. |
| **Unavailable** or a specific reason | Check the message for that feature. Other controls and sensors can still work independently. |

> [!IMPORTANT]
> Build 17 is ad-hoc signed and has no Apple notarization. If macOS blocks launch, keep security protections enabled and [report the exact message](#report-a-result). Only approve code you trust. Manual EPP reads and writes, Turbo Boost and Low Power Mode changes, and helper installation or removal request administrator approval. CPU policy changes use private macOS interfaces. A macOS update can affect compatibility.

## What each control changes

| Control | What it does | When it changes again |
| --- | --- | --- |
| **Apply EPP** | Sets a performance preference for the default and seven macOS workload classes. | Stays in effect after quitting. Another policy, a new assignment or a restart can replace it. |
| **Automatic switching** | Applies your EPP preset for the current power source. | Its system helper checks at startup, after power changes and wake, and about once a minute while awake. It continues after you quit. |
| **Low Power Mode** | Changes the macOS energy setting for the current power source. | Battery and AC settings persist separately across restarts. |
| **Disable Turbo Boost** | Caps the CPU at its base frequency on both power sources. | Survives quitting and plugging in. Turn it off to restore the normal ceiling. Restarting clears the cap. |
| **Restore EPP at boot** | Saves the verified EPP profile for a one-time restore at startup. | Subsequent verified EPP changes update the saved profile. An assigned Auto Switch preset takes priority for its power source. |

### Read the dashboard

![Build 17 on battery. The target and verified EPP both read 180. Disable Turbo Boost is off and the configured CPU limit is 4.8 GHz.](build-17/dashboard.png)

**Target EPP** is the number on the dial. **Energy Performance Preference** ranges from **0** for the strongest performance preference to **255** for the strongest efficiency preference. Higher values can make demanding apps slower. The number sets a preference. It does not specify a clock speed or a percentage of power saved.

**Last verified EPP** or **Auto verified** below the presets shows the policy ShiftControl read from macOS. Hover over the verified reading to inspect the workloads. **Read EPP** refreshes the dial, so apply or write down a pending edit first. A successful read verifies the macOS table. Individual CPU cores can run at different speeds.

**CPU limit** is the configured ceiling. **CPU frequency** is an average over active time across reporting logical processors. A 4.8 GHz limit and a 2.4 GHz reading can both be correct. macOS still manages SpeedStep. The indicator next to the CPU specifications shows processor support. **CPU temperature** uses a processor sensor when available. **CPU proximity** or **Near CPU** means the available sensor is near the processor and can read cooler.

## Save power on battery

### 1. Start with one change

Unplug the charger and check that ShiftControl says **Battery**. If available, turn on **Low Power Mode** and approve the change. Plug in and check the AC profile separately. If you want Low Power Mode only on battery, leave it off on AC. The [macOS power mode](https://support.apple.com/en-us/101613) works independently of your Speed Shift settings.

Try your usual workload. If the response feels right and you only want a battery-specific energy setting, you can stop here.

### 2. Pick your CPU presets

For automatic EPP changes, click **Edit presets** above the dial, press **⌘,** or choose **Edit Presets…** in the menu bar. Enter whole numbers in the fields or drag the sliders.

| Preset | Initial EPP | Example EPP | When to try it |
| --- | ---: | ---: | --- |
| Performance | 0 | **128** | Plugged in, compiling code or exporting media |
| Balanced | 128 | **160** | A manual middle ground for calls and multitasking |
| Efficiency | 255 | **180** | Unplugged, writing, email and light browsing |

Each preset has a fixed name and an editable EPP value. **Performance 128** favors performance relative to **Efficiency 180** in this example. If 180 feels sluggish, try 160 on the same task before changing anything else.

<p><img src="build-17/presets.png" width="492" alt="The Edit EPP presets window. The On battery row selects Efficiency at 180. Plugged in selects Performance at 128."></p>

### 3. Switch automatically when the charger changes

1. Under **Automatic switching**, choose **Efficiency** for **On battery**. Check **EPP 180** beside the row.
2. Choose **Performance** for **Plugged in**. Check **EPP 128** beside that row.
3. Click **Save** and approve installation of the Auto Switch helper. It applies the assignment for the current source. Later automatic changes run without a password prompt. Changing an assigned value requires approval again.
4. Check **Last EPP** on battery, plug in for about 15 seconds and open the menu again. Look for **Auto · Performance · EPP 128** and a checkmark beside **Performance**. Unplug, wait a few seconds and check for **180**.

**Keep current** skips the change on that power source. For example, choosing it for AC can carry the battery value of 180 over when you plug in. Choose a specific AC preset if you want the value to change.

Auto Switch changes EPP only. It leaves Low Power Mode and the Turbo Boost cap alone. The two automatic services can run independently. You can leave **Restore EPP at boot** off when Auto Switch already handles both sources. The dashboard screenshot shows a Mac with both services enabled.

## Use the menu bar

Click the **speedometer** near the macOS clock. The menu below shows the same assignments on AC power.

<p><img src="build-17/menu.png" width="306" alt="The open menu shows AC power, Last EPP 128 and a checkmark on Performance. Low Power Mode and Disable Turbo Boost are unchecked."></p>

- **Apply EPP preset** sends the selected preset after approval. Selecting a checked preset sends it again. A checkmark beside a preset means its value matches all eight verified settings.
- **Last EPP** shows the last confirmed value. **Auto** describes the assignment. A manual choice can temporarily make them differ.
- **Low Power Mode** and **Disable Turbo Boost** use the same live controls as the dashboard. A checkmark beside **Disable Turbo Boost** means the cap is active.
- **Read EPP…** requests a fresh policy check. **Edit Presets…** opens the editor. **Open ShiftControl** brings back the dashboard.

Press **⌘W** to close the dashboard and leave the icon available. Live sampling pauses when both the dashboard and menu are closed. Give the first speed reading a moment to appear after reopening. **Quit ShiftControl** removes the icon. It leaves installed helpers and active power settings in place.

To start a stopped copy with only the menu bar visible, run the following command. Opening the app for the first time does not create a login item.

```sh
open -a ShiftControl --args --menu-bar
```

## More everyday setups

### Take a call with fewer speed spikes

Turn on **Disable Turbo Boost** in the menu or at the bottom right of the dashboard. After approval, check the **CPU limit**. The app asks macOS to cap the CPU at its own base frequency. The CPU can still slow down when idle. If a call starts dropping frames or an app feels slow, turn the switch off and compare.

On the test MacBookPro16,1 with an i9-9880H and Ventura 13.7.8 (22H730), a short single-threaded workload exceeded 4 GHz before and after the test. With the cap active, nine consecutive half-second readings measured 2.304 GHz. Removing the cap restored the original 4.80 GHz ceiling. The [test measured CPU speed](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/compatibility.md#evidence-for-this-beta). Battery runtime and fan noise still depend on your workload.

### Get ready for a long export on AC

Confirm **AC power** at the top of the menu. If **Disable Turbo Boost** is checked, turn it off. Check the AC **Low Power Mode** setting and turn it off if you want to prioritize speed. Select **Performance** if necessary and verify **Last EPP**. Compare the time to finish the same export. A higher peak GHz alone tells you little about completion time.

### Try a single value without a background service

On a fresh install, leave both power assignments on **Keep current** and boot restore off. Choose a preset on the dashboard or click the large number, press **⌘A** and type a value from 0 to 255. Click **Apply EPP** or press **⌘Return**. Approve the change and check the verified reading. **Reapply** sends the same value again.

If Auto Switch is already running, a manual selection takes priority until a power source, assignment, boot session or CPU policy change. Sleep alone can leave a manual exception active. Use **Read EPP** after wake if the value is unverified.

### Restore one EPP profile on restart

Apply your preferred EPP and check the verified reading. Turn on **Restore EPP at boot** and approve the separate startup helper. It saves the active policy and ignores unsent dial edits. It restores EPP at boot without opening the app. It does not restore the Turbo Boost cap.

## Check battery use

1. Start unplugged. Note the battery percentage, brightness, apps, power settings and the task you want to repeat.
2. Run the same task for the same period, for example 30 minutes of video playback at the same brightness and volume. Record the drop in battery percentage points.
3. Change **one** control and repeat under similar conditions. Try Low Power Mode first, then compare EPP presets with that mode held constant. Repeat if the difference is small.
4. Keep the setup that gives you acceptable responsiveness and lower drain. For a fixed job such as an export, compare battery used to **finish the job** and the time it took.

The dashboard’s dashed marker compares short windows around a change. Keep the task steady for about 10 seconds on either side. Use these charts for clock speed and temperature. For background activity, [Activity Monitor → Energy](https://support.apple.com/guide/activity-monitor/view-energy-consumption-actmntr43697/mac) shows relative energy use by app. Neither the charts nor the EPP number predicts hours of battery life.

## Troubleshooting

| What you see | What to check |
| --- | --- |
| The dial shows 180 but the CPU still boosts | Compare the dial with the verified EPP. Speed Shift can still boost under load. Use **Disable Turbo Boost** if you need a base-frequency ceiling. |
| **Unverified** after wake | Give Auto Switch a few seconds to check the current source, or use **Read EPP**. The app discards old confirmations after sleep. |
| The battery value remains after plugging in | Check for **AC power** and an explicit assignment under **Plugged in**. Check **Last EPP**. If **Repair Auto Switch…** appears, use it to restart or update a recognized helper and verify the assignment. |
| **macOS controls EPP** | A system override pauses EPP writes. **Inspect workload table…**, when offered, is a read-only check that needs approval. The underlying values can differ from the override. |
| **Disable Turbo Boost** is unavailable | Hover over it for the reason. A different limit may be active, or ShiftControl may be unable to confirm the CPU’s base and maximum speeds. The app only lifts a cap it recognizes from this boot. |
| Missing GHz or temperature | Leave the menu open for several seconds. Missing counters or sensors produce gaps. Available readings and controls continue independently. |
| A change failed verification | Stop making changes. Check the live reading again. Avoid running multiple CPU tuning tools. If a cap remains, restart. For EPP recovery, disable both automatic services before restarting. |

## Undo changes

Use only the steps for features you enabled. Quitting the app leaves active settings and background helpers in place.

1. **Stop Auto Switch.** In **Edit presets**, set both sources to **Keep current**, click **Save** and approve removal. If the editor is unavailable and you see **Remove Auto Switch…**, use that instead. The last EPP remains active.
2. **Stop boot restore.** Turn off **Restore EPP at boot** and approve removal. This removes the saved boot profile.
3. **Restore the CPU policy.** Click **Apple defaults** and approve. This restores the factory EPP table, including differences between workloads. **Balanced 128** applies one value to all workloads. **Reset values** in the editor restores the three shortcut numbers and retains your assignments when you save.
4. **Allow boosting.** Turn **Disable Turbo Boost** off if it’s on. Check the CPU limit again. A restart also clears the cap.
5. **Restore your power profiles.** Check **Low Power Mode** once unplugged and once on AC. Return each to its previous setting.

## Upgrade or uninstall

Opening build 17 leaves existing background helpers in place. The Turbo Boost switch works independently of those helpers. You can run **Check Compatibility.command** without removing anything.

Before replacing or deleting the copy that installed a helper, note your three preset values and both assignments. Use that copy to remove Auto Switch and boot restore as described [above](#undo-changes). The removal check can require the exact copy that installed Auto Switch. If removal fails, keep the old app and record the error.

For a full uninstall, undo the other settings you changed, choose **Quit ShiftControl** and remove the app. For an upgrade, quit the previous version, open the new one, verify the live settings and re-enable only the services you want. Installing these services runs system helpers as root and does not create an app login item.

[Helper source](https://github.com/tonydxb1/ShiftControl/tree/v1.9-beta/Helper) · [Automatic switching files](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md#automatic-switching) · [Boot restore files](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md#restore-epp-at-boot)

## Report a result

[Open an Intel MacBook Pro test report](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml). Select **ShiftControl 1.9 beta (build 17)**. Include the model identifier, processor, macOS version and build, the feature you tried and the exact message or result. A read-only report is enough.

For a switching issue, include the power source, assigned preset and verified EPP before and after the change. For Turbo Boost, include the **CPU limit** and **CPU frequency** separately. GitHub issues are public. Remove serial numbers, account names, personal paths and passwords. Skip full system reports.

[Back to the project](../README.md) · [Build 17 release notes](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.9-beta) · [Technical reference](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md)
