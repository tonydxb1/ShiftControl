# ShiftControl 1.9 beta user guide

Check the [model matrix and test instructions](compatibility.md) first. The main app targets Intel MacBook Pro models running macOS 11 or later. It checks system support before enabling EPP or Low Power Mode. Temperature, frequency and load are sampled independently. Classic and Legacy have [separate instructions](../Legacy/README.md).

## Availability after login and wake

ShiftControl rechecks Speed Shift when the dashboard or menu opens, after wake, on power or policy changes and every five seconds while the controls are visible. A late-loading CPU service can enable the controls without restarting the app. When macOS reports an EPP override, the menu and dashboard show its value and pause changes. Auto Switch checks the assigned preset again once the override clears. An earlier confirmation cannot establish what macOS is using after that change. Low Power Mode is checked separately. Neither automatic service is required for these checks.

When the dashboard offers **Inspect workload table…**, you can approve a read-only check while the macOS override is active. The sheet shows the override at the top and the base EPP and seven workload values below. For example, an override of 120 can appear above a base EPP of 128. Neither value establishes a clock speed. The helper opens the CPU device read-only and checks the table twice. A changed override, table or revision during inspection invalidates the result.

The sheet closes when ShiftControl detects a wake, a different policy revision or a change in override status. It never sets a preset checkmark, changes the dial or saves a boot profile. You can skip the administrator prompt entirely by using **Check Compatibility.command** for the unprivileged report.

After sleep, ShiftControl clears an earlier EPP confirmation even if the macOS revision counter stayed unchanged. **Read EPP** obtains a fresh confirmation. An active Auto Switch assignment can also confirm the value after wake. Your pending target remains editable.

In build 15 or later, if your Mac sleeps while an administrator prompt is open, a reply from that request cannot confirm the current EPP. Use **Read EPP** after waking. If you deliberately applied a different value, Auto Switch keeps that exception for the same power source, assignment and policy revision. Seeing **Manual override** after wake is expected. Read EPP to check the current value.

When a package or die reading is unavailable, the app checks individual cores. If only the nearby TC0P sensor responds, the chart reads **CPU proximity** and the menu reads **Near CPU**. The temperature graph restarts when switching between proximity and processor readings. The frequency trace continues.

## Menu bar

Click the **speedometer** icon near the clock. The menu shows the latest verified EPP, power source, live CPU speed and temperature. A checkmark beside a preset means its value matches the verified default and all seven workload settings. **Auto** describes the preset assigned to the current power source. A manual change can leave that assignment different from the verified EPP.

- Select a preset in the menu to **apply it directly** after administrator approval. Select a checked preset to send the same EPP again. **Read EPP** requests an updated reading. **Low Power Mode** changes the setting for the current power source.
- Choose **Edit Presets** to change the three values and battery or charger assignments. Choose **Open ShiftControl** for the full dashboard.
- Click the red close button or press **⌘W** to dismiss the window and Dock icon while keeping ShiftControl in the menu bar. Live sampling pauses when the menu and dashboard are both closed. The first speed reading can take a second after opening the menu.
- Choose **Quit ShiftControl** to exit the app and remove the menu icon. Any enabled automatic switching and boot restore helpers remain independent. Open the app again for the menu icon. To start the stopped app with the dashboard hidden, use `open -a ShiftControl --args --menu-bar`. ShiftControl does not create a login item when you first open it.

## Using the dashboard

1. Open ShiftControl.app. It starts without changing your Mac. The large number is the target value.
2. Choose **Read EPP** to load the current default from macOS. Hover over the verified reading to see the individual workload values.
3. Click the large number, select it with Command-A and type a whole number from **0 to 255**. You can also drag the arc, step by one, or choose a preset. A thin white mark on the ring shows the last verified default while you adjust the target.
4. Choose **Apply EPP** or press Command-Return. Approve the macOS administrator dialog. Look for the verification message. When the current EPP matches the dial, the button changes to **Reapply**. This sends a fresh request, checks that the macOS policy counter advanced and reads back all eight settings. It works even when the previous reading already matched.
5. Choose **Apple defaults** to restore the stock preferences. Quitting the app leaves the current policy in place. If macOS reloads its profile, use Read EPP again.

## Edit presets

Click **Edit presets** above the dial, or press **⌘,**. Drag a slider or enter a whole number from **0 to 255** for each shortcut and click **Save**. You can set them independently, in any order. The three buttons show your saved numbers the next time you open ShiftControl.

| Preset | Initial EPP | What the initial value means |
| --- | ---: | --- |
| Performance | 0 | Strongest performance preference. May increase heat, fan noise and battery consumption. |
| Balanced | 128 | Midpoint of the range for all workloads. |
| Efficiency | 255 | Strongest efficiency preference. May slow interactive or time-sensitive tasks. |

For manual use, click a preset to load its value into the dial, then choose **Apply EPP** to change the CPU policy. If **Restore EPP at boot** is enabled, this also updates the profile for your next restart.

Choose **Reset values** in the editor and click **Save** to restore the three original numbers and retain any power assignments. **Cancel** discards your edits. The **Apple defaults** button on the dashboard restores Apple's CPU policy and keeps your shortcuts.

## Before upgrading or uninstalling

Use the app that installed the current Auto Switch helper to remove it before switching builds. In **Edit presets**, set both power sources to **Keep current** and save. Turn **Restore EPP at boot** off as well. If you also want to reset the active setting, click **Apple defaults**. You can then quit ShiftControl, remove the old app and install another build if desired. The Auto Switch removal check requires identical helper bytes, which can differ between local builds.

## Automatic switching

The Auto Switch helper runs as a macOS system service. One administrator approval is needed for installation or upgrade. It runs independently of the menu bar and does not store a password. Manual actions still use the standard macOS authorization prompt.

Auto Switch checks the active assignment when the service starts, when power changes and after wake, even if the charger stayed connected. A continuous timer and the kernel wake timestamp catch missed notifications. After a successful switch, a second read roughly six seconds later checks for a delayed reset. A new macOS CPU policy revision also prompts verification. While awake, the helper reads the default and seven workload values again every minute, including when the macOS counter stays the same. A matching policy requires no EPP write. If a value drifts, the helper sends the active assignment again, verifies it and refreshes the saved restart profile when enabled. If a transaction fails, the watcher can retry after 2, 5 and 15 seconds. It stops retrying after an unverified rollback. Unknown power sources and incompatible profiles prevent writes.

The dashboard shows the time of the most recent automatic check. The menu shows the configured target and verified EPP separately when they differ. A pre-wake report, a different boot, a different energy source or a changed revision invalidates automatic confirmation. If the helper stops reporting for more than 135 seconds, the app marks Auto Switch as unverified. A saved restart profile alone cannot confirm an automatic assignment. Newer manual readings take priority over older reports.

If the menu shows **Repair Auto Switch…**, the automatic check needs attention. With administrator approval, build 16 can restart the current service or update a recognized service from 1.6, 1.7, 1.8 or 1.9 beta builds 12, 14 and 15. Opening the new app alone leaves the installed helpers unchanged. Repair preserves the rules, waits for a new report and independently reads macOS to verify the result. A manual override stays in place. To send your chosen EPP directly instead, click a preset in the menu or use **Apply EPP** or **Reapply** on the dashboard.

1. Open **Edit presets** above the dial, or press **⌘,**.
2. You can also open the editor with the **Auto** button when a power assignment is enabled. Under **Automatic switching**, choose **Performance**, **Balanced**, **Efficiency** or **Keep current** independently for **On battery** and **Plugged in**. Check the EPP beside each row. You can use one preset for both power sources.
3. Click **Save**. Approve the macOS prompt to install the background helper and save the assignments for this Mac. If the current source has a preset, the helper applies it and verifies all eight EPP settings. The dashboard shows the confirmed result.
4. You can now close ShiftControl. The helper uses the power source reported by macOS, including AC power when the battery is full. It applies the matching preset at startup, at a power change and when needed after wake. Switching needs no password prompt. Low Power Mode is independent.

**Keep current** skips the EPP change on that source. EPP **0** is a valid performance setting. A manual adjustment takes priority while the source, boot session, active assignment and CPU policy revision stay the same. If macOS reloads its CPU policy, the assigned preset resumes. Editing an assigned preset requires approval to update its system setting. Editing unassigned presets only updates your shortcuts. If switching fails, use **Read EPP** to check the policy, then try **Apply EPP** or reconnect the charger.

Both sources start on **Keep current**. To disable switching, choose **Keep current** in both rows and save. Approve removal before deleting the app. This leaves your current EPP and separate boot restore setting alone. The following items belong to the optional switching helper.

- `/Library/LaunchDaemons/local.shiftcontrol.intel.switch.plist`
- `/Library/PrivilegedHelperTools/local.shiftcontrol.intel.switch`
- `/private/var/db/local.shiftcontrol.intel.switch/` containing the assignments, status and lock

Applying a number sets the default and all seven named workload classes to the same preference, including short real-time work. The **Balanced** preset and **Apple defaults** differ. The app restores defaults from the matched board profile. On the Ventura test system the base EPP was 128, 144 or 146 depending on model. Short real-time tasks used 0.

[Speed Shift EPP](https://builders.intel.com/docs/networkbuilders/empowering-mixed-criticality-industrial-real-time-computing-with-intel-s-dvfs-evolution-1712135964.pdf#page=4) is a performance preference. The CPU still responds to demand, temperature and power limits. The app verifies the XCPM policy that macOS uses. It does not sample the EPP register on each logical CPU. Low Power Mode is independent, and the displayed limit is a configured ceiling. Enhanced SpeedStep is a separate, earlier feature. ShiftControl shows [processor support](https://www.intel.com/content/www/us/en/products/sku/192987/intel-core-i99880h-processor-16m-cache-up-to-4-80-ghz/specifications.html) and leaves SpeedStep under OS control.

## Restore EPP at boot

Restore EPP at boot is **off by default**. Building or opening ShiftControl does not install anything. To use it, apply the EPP you want and turn on **Restore EPP at boot** below the dial. Approve the macOS administrator prompt once to install the system helper. ShiftControl rereads and verifies the active default and seven workload preferences. A number typed into the dial but never applied is ignored.

While enabled, each verified **Apply EPP**, **Apple defaults** or automatic switch updates the saved profile. At startup, a preset assigned to the active power source takes priority. **Keep current** lets boot restore use the last saved EPP. The two features can be enabled or removed independently.

At startup the [launchd job](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html) runs a separate restore executable once for the Mac. It waits up to about a minute for the CPU service, checks compatibility, restores only EPP, verifies the result and exits. It uses no password at boot. It never opens the app or creates a login item. It does not run on wake or continuously override macOS. After an update, the helper checks the OS, hardware, local Apple profiles and live policy again. If validation fails, it skips the write. A failed write triggers an attempt to restore the pre-write EPP values.

The build 16 boot helper retries a temporary device error or a policy reload during the initial reads. It releases the profile lock while waiting and checks for a newer verified setting on every attempt. If you applied a setting in the meantime, that setting wins. The helper stops on an incompatible profile or a wake during the wait. Once a write has been attempted, only verification and possible rollback can follow. Installing the new app alone does not update a previously installed boot helper. To use the new helper, turn **Restore EPP at boot** off in the previous version, check the desired EPP in the new version and turn it on again.

Open ShiftControl to see the saved setting. The boot record identifies the saved policy by boot session and XCPM counter. The app checks its publication time before treating it as current after wake. The separate automatic report tracks the assigned preset. If the reading is unverified, use **Read EPP** to check it. Turn **Restore EPP at boot** off and approve removal before deleting the app. This leaves the current EPP unchanged and removes the following system files.

- `/Library/LaunchDaemons/local.shiftcontrol.intel.restore.plist`
- `/Library/PrivilegedHelperTools/local.shiftcontrol.intel.restore`
- `/private/var/db/local.shiftcontrol.intel/` containing the verified profile and lock

## Disable Turbo Boost

Starting with build 17, turn on **Disable Turbo Boost** in the dashboard’s bottom row or select it in the menu bar. A checkmark means the base speed cap is active. Each change requests administrator approval. Both controls read the same live setting. The CPU limit shows the lowest active ceiling, while CPU frequency shows the measured speed. A sample spanning a change may include time at the previous speed.

The switch sets the macOS XCPM soft maximum to the processor’s base frequency. The CPU can still slow down when idle. Turning the switch off restores the normal maximum and lets macOS decide when to boost. This leaves the processor’s hardware Turbo Boost bit, EPP, power assignments, Low Power Mode and thermal protections alone.

The cap applies to battery and AC, including when you quit the app. A restart clears it. Boot restore and Auto Switch manage EPP only. If macOS resets the limit, the switch reflects the new reading the next time you open the menu or dashboard. If a change cannot be verified, check the switch again before retrying. Restart to clear a lingering cap.

ShiftControl checks the processor’s base and maximum speeds against macOS and confirms the live limits before and after each change. A temporary root-owned record under `/private/var/run` identifies the cap for this boot. ShiftControl declines to lift another tool’s cap. If the switch is unavailable, hover over it for the reason. Legacy and Classic remain read-only.

## Live monitoring and Low Power Mode

Low Power Mode requires macOS 12 or later and detectable power profiles for both sources. The **Low Power Mode** switch and menu command change the saved setting for the current power source only. The battery profile and AC adapter profile are independent. If the charger changes while the approval dialog is open, the helper checks the source again and cancels a stale request. The setting persists across restarts. Choosing **Apple defaults** restores EPP only. [Apple explains power modes for battery and AC](https://support.apple.com/en-us/101613).

Live measurements run once per second without administrator approval. CPU frequency is the active-time-weighted mean over the last interval across reporting logical processors with paired counters. ShiftControl reads Intel APERF and MPERF counters through the read-only [pmtelemetry IOReport channels](https://github.com/exelban/stats/issues/3782). The app loads the library at runtime and looks for paired counters in the MSR subgroup, then in the wider CPU group. Missing functions or unusable counters leave the frequency unavailable while the other controls remain accessible. The app multiplies the TSC reference frequency by the ratio of summed counter changes. See [Intel SDM, section 16.5.5](https://cdrdv2-public.intel.com/843857/253669-sdm-vol-3b-dec-24.pdf#page=27). CPU temperature uses the AppleSMC package sensor [TCXC](https://github.com/crystalidea/macs-fan-control/issues/259), then die sensors or the hottest available core. [Sensor keys](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCKeys.txt) vary by model. A dash indicates missing or invalid data. The separate limit row shows the configured ceiling.

For a comparison, keep the same app or workload running for 10 seconds, adjust EPP, then leave it running for another 10 seconds. Keep the power source and Low Power Mode constant. Watch the dashed marker and the before → after figures below each chart. Each comparison uses up to 10 seconds on either side of the latest change, discards the transition interval and needs at least three readings per side. Hover over a line to inspect a reading and its age. The large value stays live. Gaps indicate missing samples. The charts adapt their labeled vertical scales to the last minute of data. They also mark changes of power source and Low Power Mode. Temperature can take longer to settle. Background activity and thermal conditions can affect the comparison.

## What changes

The app requests administrator approval for a manual CPU read or change, background helper installation, removal or power rule update. It stages a temporary copy of its helper, checks a SHA-256 digest embedded in the app before the privileged copy runs, and removes the temporary files. Boot restore and automatic switching use separate optional services. The switching service reads root-owned rules, listens for power changes and checks periodically for missed events. The app leaves the sealed system volume, SIP, voltage, fan settings and thermal protections alone. Low Power Mode uses the system pmset command. macOS determines the resulting speed limit. The downloadable app uses an ad-hoc signature and lacks Apple notarization.

For EPP changes the helper validates the hardware, OS, XCPM mode, interface version, Speed Shift support and active profile. It resubmits the current frequency and workload tables with the requested EPP fields. The only named global parameter submitted is epp. Firmware and macOS can still adjust effective behavior. The app records the last verified policy locally with the boot session and XCPM profile counter to identify stale readings. The app itself leaves the policy alone at launch.

If EPP verification fails, the helper checks that the table, revision and power policy still match before restoring the original EPP set. A wake or macOS takeover during a transaction can leave the result unverified. A write might already have reached the CPU service. The helper avoids replaying the old settings over a changed policy. An unverified rollback suspends further writes by the current Auto Switch process. If the result is uncertain, use Read EPP. To reload Apple's profile on restart, turn off both **Restore EPP at boot** and **Automatic switching**. As with any private system interface, avoid simultaneous CPU tuning tools. Save work before experimenting.

## Build and verification

With Xcode installed, open Terminal in this folder and run the following commands.

```sh
./build.sh
./test.sh
```

The app is written to Build/ShiftControl.app. Build scripts use the macOS SDK, clang, swiftc and codesign. No dependencies are fetched. The included icon can be regenerated with Icon/make-icon.sh. For a menu-only launch when the app is stopped, use `open Build/ShiftControl.app --args --menu-bar`.

- The offline tests read local Apple resources for all 14 candidate boards. No Apple profile data is distributed here. The tests check all 256 values for Apply and Reapply, invalid input, field preservation, stable readback, rollback retries and failure handling.
- The preset tests use isolated preferences to validate each slot across 0–255, including duplicate values, arbitrary ordering, invalid input, saving, reset and recovery from damaged preferences. To test the editor after building the preview, run `./Build/Preview.app/Contents/MacOS/ShiftControl --preset-tests`. Keep the test window focused for about 22 seconds.
- The switching tests simulate installation, 1.6 and 1.7 upgrades with rollback, repair of a stopped helper, removal, wake with or without a changed CPU counter, delayed resets, bounded retries, both directions, changing supply during a write, failed verification, manual overrides, simultaneous operations and boot restore. The preview exercises both rows and changes to assigned values using simulated assignments. Tests/PowerObservation.c checks live power detection, the continuous timer and notification registration without changing the CPU policy. The test suite keeps live system settings unchanged.
- The startup tests use temporary files, a simulated CPU device, simulated boot sessions and a mock job manager. They cover installation and removal, profile updates, failed and partial writes, reboot, same-boot suppression, missing hardware, invalid records, file permissions and rollback.
- The optional command `./test.sh --transport` exercises the process and staging path using a test executable that refuses to run as root. The test removes the privilege prompt and sends no device commands.
- The optional command `./build.sh --snapshots` builds a separate Preview.app with administrative actions compiled out. Run `./Build/Preview.app/Contents/MacOS/ShiftControl` from this folder to capture its own window and test controls. Leave the preview focused while it runs. Add `--layout-only` for an invisible preview of both startup switch states. The hidden **--design-preview** option reads the installed preset values and active power assignments, then captures the preview dashboard, editor and menu summary in Build. Use **--design-tests** to run this capture with the dashboard visible and then verify the controls. For a shorter test, **--controls-only** exercises the dashboard with the default shortcuts.
- Run `./Build/Preview.app/Contents/MacOS/ShiftControl --compatibility-tests` to exercise login recovery, an override transition, a pending edit and post-wake verification in a hidden preview.
- Run `./Build/Preview.app/Contents/MacOS/ShiftControl --menu-tests` to test the status item, menu actions, window closing and reopening, and sensor sampling. Keep the preview focused and let it dismiss the test menu on its own. CPU and power changes are intercepted in this build.
- Tests/LiveSensors.swift is an optional read-only probe. Compile with `xcrun swiftc -O App/Frequency.swift App/CPUTemperature.swift Tests/LiveSensors.swift -o Build/LiveSensors` after building the app. Running `Build/LiveSensors` prints 10 samples and exits.

The [CPUFriend frequency-vector schema](https://github.com/acidanthera/CPUFriend/blob/master/Tools/FrequencyVectors.bt) is a useful reference for the data format. No CPUFriend or third-party driver is required. The helper accepts version 2 vectors with the expected size, frequency table, workload names and per-board scale values.
