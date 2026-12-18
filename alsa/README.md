# Native USB Audio Compatibility via ALSA

The goal is native single-output USB playback for endpoints that need a format LG does not send.  LG keeps ownership of the PCM, routing and remote volume.  ALSA's standard `plug` PCM converts playback over inline `hw`.  Capture goes to an inline hardware PCM.  The experimental backend uses POSIX shell and stock tools.  It needs no architecture-specific binary, preload change, systemd override or daemon-reload.

The package carries the app controls and commands for persistent manual enablement.  The development checkout also provides a standalone probe and foreground diagnostic session.  See the [evidence and decisions](../docs/development/findings.md) and [review and hardware plan](../docs/development/roadmap.md).

## Explicit app lifecycle

**Owner-run only after independent review.**  The conversion path is for the reviewed C3 environment and accepts one exclusive owner.  From the installed app's `assets` directory, activation uses the app's owner ID.  From a development checkout it uses the SSH owner.  Start with a working non-USB Sound Out selected, gains low, the copier and native USB off, one USB playback endpoint attached and no other USB Audio owner or startup hook.  The app discovers the card ID and index.  A capture-only USB card can coexist with it.  Selection stops if several USB playback endpoints are present or the chosen endpoint cannot be established as device 0.  Run the `alsa-session check` command only from the checkout.  The foreground trial check still requires eARC.

```sh
sh usb-audio.sh alsa-session check A7P 2 fbcae1033c90a32bbda2d88296ba104ee0527dcbe2fec4380b1cee65f895b89c
sh usb-audio.sh on --alsa --accept-audio-restarts
sh usb-audio.sh status
sh usb-audio.sh status --json
sh usb-audio.sh use
sh usb-audio.sh off --accept-audio-restarts
```

While armed, **More → Resume ALSA compatibility at startup** records permission for one checked restart on future boots.  When startup reports **Waiting for USB**, reconnect the approved device and choose **Resume ALSA compatibility**.  CLI equivalents are `alsa-startup --accept-audio-restarts` and `alsa-resume --accept-audio-restarts` on the same script.  Off clears the permission.  The [startup validation plan](../docs/development/lifecycle.md#owner-run-startup-validation) covers this candidate.

`on` uses ordinary Native LG if one advertised playback alternate setting supports S16_LE stereo at 48 kHz.  That path installs no ALSA override and sends no audio service restart.  Use ordinary `off` for it.  If conversion is needed, `on` checks the reviewed C3 configuration and runs the process-local probe with the same generated plug and native application parameters.  It returns after one verified paired service restart and the initial targeted USB discovery.  `status --json` reports `alsaCompatibility.state`, `detail`, and startup consent.  **Armed** means the rule is available to matching opens, even with no USB card attached.  **Stale** means a service invocation changed.  **Recovery needed** means ownership, service state or transaction completion could not be verified.  `use` refuses stale or uncertain compatibility.  The app's regular Sound Out watcher handles its usual routing tasks.  Closing the invoking shell leaves the session armed until Off or a service invocation change.

Off and explicit recovery use the same command.  Off disarms new PCM opens, uses the last remembered non-USB output when handing back from USB and removes only the recorded link.  For the last owner, it removes its nonce-tagged profile mounts and verifies a successful rescan and the stock disabled flag.  This also covers activation interrupted before either the bind or rescan completed.  A failed rescan leaves the recovery record even if unmount succeeded.  Run Off again after the profile service is available.  A checked restoration restart remains necessary if services from the same boot could hold the old configuration.  The native handback uses the existing volume limit and preserves mute.  A later non-USB output selection is preserved.

If playback is silent, select a working Sound Out in the LG menu and review `status`.  For incomplete or uncertain restarts, review both service jobs and invocation IDs, current Sound Out, the native switch and the recorded link.  Recovery can disarm and clean up owned state while refusing an uncertain restart in the same runtime generation.  The app keeps its generation in root-owned `/tmp/ua-alsa` across Off.  A fresh generation and an expired session allow cleanup without a service restart.  A missing generation file in an existing recovery runtime or any live session, link target, native switch or profile mount blocks that inference.  Keep unknown user files and conflicting runtime files for review.

For the stranded `7d436ce` record, run `sh usb-audio.sh alsa-recover-legacy` from the updated app assets or compatible checkout after review.  This removes the expired owned link, record, consent and hook with no audio service restart.  It refuses live or unknown state.  Use the corrected build for a fresh activation and grant startup consent again.  The updated app's Off uses the same recovery path for that legacy record.

Complete Off before updating from the app.  After external uninstall or replacement by an older script, review status and run explicit Off using the durable copy if the startup hook or shared files are missing.

```sh
sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh status
sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh off --accept-audio-restarts
```

For the interrupted C3 activation at `c31b8f1`, the next owner-run step after review is `sh usb-audio.sh off --accept-audio-restarts` from a fresh checkout containing the propagation fix.  The durable record already identifies the retained mounts and ALSA link.  Leave it and the runtime files in place until Off can reconcile them.  In the same boot, Off includes the checked restoration restart.  Confirm successful Off, the stock disabled flag, working eARC, and removal of the tagged mounts, owned link and recovery record before trying another activation.

### C3 validation sequence

1. Record the tested commit, firmware and ALSA version.  With a native-compatible device, verify explicit selection uses Native LG and leaves invocation IDs and the root ALSA configuration untouched.  Turn it off using ordinary Off.
2. With a conversion candidate, record the playback alternate settings, starting Sound Out and mute, and both invocation IDs.  Run the generic standalone probe below and record both the application and hardware PCM setups.  Compare the Nova 7P with a second compatible USB device if available.  Review any failed or ambiguous selection before proceeding.
3. Enable and verify `armed`, both invocation IDs changing once, audible playback, volume and Hearth.  Close the invoking SSH shell and verify continued operation, including idle and pause/resume.  Observe three natural unplug/reconnect cycles, checking `armed` while disconnected, audible recovery, unchanged invocation IDs, manual Sound Out and mute.  Record the running PCM parameters and owner PID.  Verify unrelated playback and capture independently.
4. Test Off while USB is selected and after a deliberate switch to another output.  Include a trial started from TV Speaker and verify the app restores it when handing back from USB.  Verify stock playback, mute and safe volume, one restoration restart, removal of the owned link, profile mounts and record, and stock disabled native USB afterward.
5. Review separately before inducing an interruption or service change.  Verify status and `use` refuse inactive compatibility and explicit recovery preserves unknown files.  Active-session power loss, update, uninstall and legacy shared-owner interaction require separate review.
6. For the Phase 6A package, verify the app owner, the durable recovery copy and the existing hook.  Confirm the app updater refuses while armed.  After separate review, test external uninstall or older shared-copy replacement, explicit Off through the durable copy, and reconciliation after a verified reboot.  Confirm stock eARC playback and no owned ALSA link or native profile mounts remain.  Startup routing and automatic boot authorization are later tests.

### Packaged C3 validation

**Owner-run after independent review.**  Record the package commit, firmware and ALSA version.  Begin with working eARC or another non-USB Sound Out, low gains, no pending ALSA recovery, and the native and copier backends off.

1. Open **Output** with the remote and check all four choices.  Verify Automatic, Native LG and Speakers + USB still enable and turn off as before.  Use a stock-compatible USB device for Native LG and check that the copier can still play to both outputs.
2. With that stock-compatible device, select **Native LG with ALSA compatibility** while USB sound is off.  Cancel the On prompt, then repeat and accept it.  Verify stock playback, compatibility **Disabled**, unchanged audio service invocation IDs, and no owned ALSA link or recovery record.  Verify ordinary Off appears and works.
3. Repeat with the Nova 7P.  Verify the prompt explains the interruption, status becomes **Armed**, the app owner is recorded and the invocation IDs change once.  Verify audible playback after closing the app, remote volume, pause/resume, and no visible Hearth flicker.  Check at least three natural reconnects, including **Armed** while unplugged, fallback, audible USB recovery, and unchanged invocation IDs.  Try deliberate LG Sound Out switching or muting before Off and verify the choice is respected.
4. Reopen the app while armed and choose another backend.  Cancel restoration once to verify the active session stays intact.  Accept it, verify recovery clears and eARC works, then turn on the newly selected backend.  Repeat by opening an available signed update while armed.  Check restoration precedes the separate install confirmation.  Cancel installation unless the package and update scenario have been reviewed.
5. With the reviewer, choose one stale or interrupted-operation trial.  Check **Stale** after invocation loss or **Recovery needed** for incomplete state, including if the native switch reads Off.  Verify **Restore stock audio** replaces the ordinary toggle, and the toggle returns after successful restoration.  A failed restoration should block changing the backend and installing an update.  For separately reviewed external removal or mixed-version trials, use the pinned recovery commands above if the app is absent.  Review ambiguous restarts before proceeding.  Finish with stock audio, the native switch off as applicable, working eARC, and the owned link, mounts and recovery state removed.

Keep the boot volume and Sound Out restoration trials for the startup phase.  If testing the existing reboot reconciliation separately, check that it only cleans up owned state and sends no audio service restart.

## Standalone probe

The owner can test a single player process with eARC selected, gains low, the copier and native USB off, and the target device idle.  Use the actual card ID and index from `/proc/asound/cards`.  This probe plays one second of silence and removes its private files on exit.

```sh
sh alsa/compat.sh probe A7P 2
sh alsa/compat.sh probe A7P 2 auto
```

The first command uses the original fixed trial settings.  The second uses the app's unconstrained hardware leg and checks the plug's S16_LE, stereo, 48 kHz MMAP application setup.  Read the verbose output separately for the negotiated hardware format, channel count and rate.  The standalone probe uses only process-local ALSA config and does not verify native audible playback.  The `config`, `authorize` and `disarm` commands print config fragments for tests and inspection.

## Experimental service session

**Owner-run only after independent review.**  The examples are a proposed validation procedure for the development checkout.  Review the intended stock ALSA master and its included configuration before supplying its SHA-256 to the controller.  An arbitrary live digest alone tells the controller nothing about the schema or load order.  Keep the USB device and eARC soundbar attached.  Close other USB Audio clients and keep both outputs at low gain.

```sh
sh usb-audio.sh alsa-session status
sh usb-audio.sh alsa-session check A7P 2 REVIEWED_SHA256
sh usb-audio.sh alsa-session start --accept-audio-restarts A7P 2 REVIEWED_SHA256
```

The controller requires native USB and the copier to be off, eARC selected, no shared owners or startup hook, and the reviewed stock ALSA configuration.  The C3 profile verifies the master, the system config and both stock PulseAudio include targets by digest.  The master-only layout also accepts an independently reviewed master digest when the system and user config locations are clear.  Preflight and the session's playback probe use the same stock glibc loader and player with a fresh child environment, so the SSH library search path can stay in place.  Preflight checks the audio service's mappings through the kernel's mapped file references when available.  It also requires a sole USB endpoint with the trial layout, a writable root home, a root-owned writable tmpfs at `/tmp` with mode 1777, and the checked audiooutputd/audiod environment and restart dependency.  The controller checks that the daemon sees the same `/tmp`.

The experimental controller uses its own root-only `/tmp/ua-alsa` directory, separate from the app's `/tmp/usb-audio`.  Read-only `check` leaves both directories alone.  When a session runs, `/tmp/ua-alsa/lock` stays in place while `/tmp/ua-alsa/session` is created and removed.  A remaining lock file by itself is normal after restoration.

The controller records link ownership, publishes an inert gate and starts one checked restart of the stock service pair.  It authorizes the verified new audiooutputd invocation before enabling the existing RAM systemprofile switch and sending one initial add event to the selected USB interface.  USB may stay selected while playback is idle.  The controller observes both service invocation IDs and reports when the matching running PCM first verifies.  It restores when that PCM reports the wrong owner PID, format, channel count or rate.  Audible output still requires listening.

Press Ctrl+C for restoration.  The session also expires after 15 minutes of monitored use.  Restoration disarms new PCM opens, hands sound back to eARC if LG still has USB selected, removes the owned config link, disables its temporary switch and permits one checked restoration restart.  A different non-USB output selected manually is preserved.  From another terminal, `status` can tell whether recovery state exists.  If the foreground process is gone, the owner can request recovery after reviewing the state.

```sh
sh usb-audio.sh alsa-session restore --accept-audio-restarts
```

If the controller reports incomplete restoration, select HDMI eARC in the LG menu if necessary and retain the recovery state for review.  An uncertain activation or restoration restart is never retried automatically.  The owner and reviewer should inspect both unit jobs, invocation IDs, current Sound Out, the native switch and the link target before a separate recovery decision.  A dangling link after reboot must be checked against the recorded session target before removal.  Leave unknown links or files alone.

Older experimental checkouts used `/run/ua-alsa-session`.  If `status` reports legacy state, retain the old directory and any matching `.asoundrc` link for owner and reviewer inspection.  Agree on a recovery plan before starting a new session.  The old lock file alone can remain from an earlier clean restoration.

LG handles Sound Out on disconnect and reconnect.  For the authorized audiooutputd invocation, ALSA checks the live card ID and USB Audio driver at PCM open.  Playback device zero uses a plug with an S24_3LE stereo 48 kHz hardware leg.  Capture goes to raw hardware.  The numeric card index can change.  A device presenting the same ALSA card ID and driver can qualify if it supports the fixed hardware parameters.  The controller reports the first verified running PCM again after observing the card disappear or change index.

Forced controller death can require manual recovery, and changing the gate applies to new PCM opens.  The owner verified first-open reconnect on the C3 at `b44e0f0a292ae72e3708256a3a27e1d3fdd1c753`.  The owner also validated the explicit app lifecycle and generic playback on the C3 at `a2bc85b`.  Check the [hardware plan](../docs/development/roadmap.md) before testing replacement devices or service failure.

## Offline checks

```sh
python3 tests/alsa-config.py
sh tests/alsa-session.sh
```

The first test uses real libasound and models card-control lookup for successful conversion.  The second uses real files with simulated systemd, LG routing and USB events.  Neither test establishes stock TV service behavior.
