# C3 package validation

The owner reported nine functional passes at `0bab1b6d8f76435b961073542b1d06a37dbf54da` on the LG OLED65C3PUA with webOS 26 (11.2.0-3711), firmware 43.21.96 and the SteelSeries Arctis Nova 7P.  The remaining package cases below are pending.  The runtime is frozen at that commit.  See the [hardware findings](findings.md).

## Setup

- Have the independent reviewer review this sequence and the exact packages before the owner runs the TV steps.  Use the `0bab1b6` IPK, a separate verified stock replacement IPK for the same app ID (`org.ohmybahgosh.usbaudio`), and an owner-approved reinstall path.  Record each IPK's source, SHA-256, app ID, version and bundled script checksum.  The two packages can display the same version.  Check the bundled script and the presence of `assets/alsa/session.sh` and `assets/alsa/compat.sh` in the candidate.  Use the normal installer.  An installer refusal leaves the case blocked.
- Start each case independently with the candidate installed, working eARC or TV Speaker, low gains, one approved dongle and no other USB Audio owner, copier, update or recovery in progress.  Leave other apps and any foreign mounts or ALSA files alone.  Confirm the Homebrew Channel is present and the app storage is available.
- Enable compatibility from the installed app so the record belongs to the app.  Grant startup consent where specified.  Confirm **Armed**, audible USB, and a working fallback.  Record the baseline after arming so its activation restart is excluded from the case's restart count.  If a case starts with USB selected, use the app or LG's Sound Out menu.

## Evidence and stop conditions

Record the package, scenario, Sound Out, actual audio, USB and fallback volume, mute, live native USB flag, the app owner, the runtime generation, and both audio service invocation IDs.  Compare the state before and after each operation.  While the pinned copy exists, the owner can inspect it with `sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh status --json`.  Check `/home/root/.asoundrc` for a dangling link as well as a live link, the recovery record and consent in `/var/lib/webosbrew/usb-audio-alsa`, `/tmp/ua-alsa/session`, the pinned hook at `/var/lib/webosbrew/init.d/50-usb-audio`, and the session's primary and propagated profile mounts.  The lock and generation under `/tmp/ua-alsa` can remain after Off.  Shared preferences can remain.

Within one boot, compare the invocation IDs reported by `systemctl show audiooutputd.service audiod.service -p Id -p ActiveState -p InvocationID`.  Across boots, use a changed runtime generation and the current boot's audio-service timeline to distinguish LG's normal startup from an app-requested restart.  Use the scoped service journal and the pinned hook's `boot.log` when available.  Successful cleanup removes that log and the pinned copy.  If the available evidence cannot establish the restart count, record it as unverified.

Stop at the first unexpected state.  Select a working non-USB output in LG's menu if needed, keep the record and relevant diagnostics, and review before proceeding.  Leave uncertain restarts for review.  Use the pinned Off command only at the steps below.  Leave firmware, security settings, foreign state and service management to their normal paths.  Share only the relevant, redacted evidence.

## Owner-run sequence

| Case | Action | Acceptance |
| --- | --- | --- |
| In-app update guard | While armed, open the update flow if the normal signed updater offers a newer release.  Stop at the restore-stock-audio requirement.  If there is no eligible update, record the TV step as unavailable and report the offline guard result separately. | The updater asks for Off before installing.  The installed assets, owned state and both invocations stay the same. |
| External uninstall and automatic recovery | Arm with startup consent.  Remove USB Audio through the normal external uninstall control.  Before a full reboot, check that the app is absent, Homebrew Channel storage is available and the pinned recovery copy remains.  Leave the approved dongle connected through the reboot.  Let the startup hook finish. | The known uninstall is confirmed.  Audio works on a non-USB output.  The expired owned link, session, profile mounts, app owner, native flag, hook, consent and recovery record are cleared.  Zero app-requested restarts after boot.  USB compatibility stays off even with the approved dongle present. |
| Same-boot recovery after external uninstall | In a fresh armed session, select USB at low volume, remove the app externally and stay on the same boot.  Inspect the pinned status, then run the explicit pinned Off command below once. | Off can run without the installed app.  If USB is selected, handback uses the fallback and volume cap.  A deliberate non-USB selection is preserved.  The owned state clears after one verified restoration restart. |
| External replacement and startup guard | Arm with startup consent and replace the installed app using the approved stock package for the same app ID.  Verify the changed installed assets and surviving pinned copy.  Leave the dongle connected and reboot fully.  Inspect the pinned status before using any controls in the replacement app. | The replacement's presence blocks automatic resume without being treated as uninstall.  The expired link is removed and the owned recovery record and consent remain available.  There is working fallback audio and zero app-requested restarts.  Explicit pinned Off then clears the remaining owned state without a cache-clearing restart. |
| Same-boot recovery after external replacement | In a fresh armed session, deliberately select a working non-USB output, then replace the candidate again.  Verify the changed installed assets and run pinned Off once before rebooting. | Off uses the pinned package, preserves the selected non-USB output, clears the owned state and requests one verified restoration restart.  The replacement package stays installed. |

The owner runs explicit recovery from the pinned copy after review and with restart consent.

```sh
sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh status --json
sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh off --accept-audio-restarts
```

After each successful cleanup, confirm working fallback audio, absence of the owned link and mounts, and removal of the app's claim, consent, hook and record.  Record pass, fail or blocked and the restart count for that case.  After the final cleanup, reinstall the exact candidate, check it starts disabled, and verify one normal activation and Off before calling package validation complete.

## Upstream PR preparation

After independent review and the owner-run package cases, add the actual evidence to [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Recheck the diff against the intended upstream base and rerun the offline suites for the exact submission tree if that base or tree moved.  If a conflict requires a runtime change, bring it back for review against the frozen checkpoint.  Fill in the pending results in the [upstream PR draft](upstream-pr.md), which follows the project [template](../../.github/PULL_REQUEST_TEMPLATE.md).  The owner decides when to open it.

The submission should describe experimental native USB playback with scoped ALSA conversion, the reviewed configuration and restart requirements, and the package recovery results.  Include the C3 model, webOS and firmware, dongle, tested commit and package checksums.  Report that USB volume returned to 10 on manual reactivation after a reboot without startup consent and on explicit Resume after an absent-dongle boot.  Normal hotplug and automatic startup preserved volume.  List any blocked or unverified cases and disclose AI assistance.  Keep the release version, signing and publication with the maintainer.
