# Native USB Audio Compatibility via ALSA

The goal is native single-output USB playback for endpoints that need a format LG does not send.  LG keeps ownership of the PCM, routing and remote volume.  ALSA's standard `plug` PCM converts playback over inline `hw`.  Capture goes to an inline hardware PCM.  The experimental backend uses POSIX shell and stock tools.  It needs no architecture-specific binary, preload change, systemd override or daemon-reload.

The development checkout provides app commands for persistent manual enablement, a standalone probe and a foreground diagnostic session.  The installed app still offers automatic selection, stock native playback and the audio copier.  UI, packaging and boot activation are later milestones.  See the [evidence and decisions](../docs/development/findings.md) and [review and hardware plan](../docs/development/roadmap.md).

## Explicit app lifecycle

**Owner-run only after independent review.**  The current path is for the reviewed C3 environment and accepts one exclusive SSH owner.  Keep the compatible development checkout available through Off.  Start with eARC selected, gains low, the copier and native USB off, the Nova 7P attached and no other USB Audio owner or startup hook.  Check the live card ID and index in `/proc/asound/cards`.  The example uses card `A7P` at index `2`.

```sh
sh usb-audio.sh alsa-session check A7P 2 fbcae1033c90a32bbda2d88296ba104ee0527dcbe2fec4380b1cee65f895b89c
sh usb-audio.sh on --alsa --accept-audio-restarts A7P 2
sh usb-audio.sh status
sh usb-audio.sh status --json
sh usb-audio.sh use
sh usb-audio.sh off --accept-audio-restarts
```

`on` checks the reviewed C3 configuration, runs the standalone probe and returns after one verified paired service restart and the initial targeted USB discovery.  `status --json` reports `alsaCompatibility.state` and `detail`.  **Armed** means the rule is available to matching opens, even with no USB card attached.  **Stale** means a service invocation changed.  **Recovery needed** means ownership, service state or transaction completion could not be verified.  `use` refuses stale or uncertain compatibility.  The app's regular Sound Out watcher handles its usual routing tasks.  Closing the invoking shell ends no session, and there is no expiry, ALSA monitor or boot authorization.

Off and explicit recovery use the same command.  Off disarms new PCM opens, uses the last remembered non-USB output when handing back from USB and removes only the recorded link.  For the last owner, it removes its nonce-tagged profile mounts and verifies a successful rescan and the stock disabled flag.  This also covers activation interrupted before either the bind or rescan completed.  A failed rescan leaves the recovery record even if unmount succeeded.  Run Off again after the profile service is available.  A checked restoration restart remains necessary if services from the same boot could hold the old configuration.  The native handback uses the existing volume limit and preserves mute.  A later non-USB output selection is preserved.

If playback is silent, select a working Sound Out in the LG menu and review `status`.  For incomplete or uncertain restarts, review both service jobs and invocation IDs, current Sound Out, the native switch and the recorded link.  Recovery can disarm and clean up owned state, but it will never retry an uncertain restart in the same boot.  If the reviewer and owner choose a normal reboot after examining the state, run the same Off command afterward.  A changed boot ID allows cleanup of an owned dangling link without restarting fresh services.  Keep unknown user files and conflicting runtime files for review.  Do not use a legacy checkout or an installed app to manage the compatibility trial.

### C3 validation sequence

1. Record the tested commit and firmware.  Run the read-only check and standalone probe before enabling.  Record the two service invocation IDs and the starting Sound Out and mute state.
2. Enable and confirm the command returns with `armed` status and both invocation IDs changed once.  Verify native playback, remote volume and Hearth.  Close the invoking SSH shell, reconnect for read-only checks, and leave playback idle past the former 15-minute limit.
3. Observe three natural USB unplug/reconnect cycles.  Check `armed` while disconnected, audible recovery, unchanged service invocation IDs, manual Sound Out and mute behavior.  Compare PCM state, owner PID and parameters while audio is running.
4. Test Off while USB is selected and in a separate trial after selecting a non-USB output.  Verify stock playback, mute and safe volume, one restoration restart, removal of the link and record, and no compatibility startup hook.
5. Schedule interrupted operation or unexpected service restart tests separately with the reviewer.  Verify status and `use` refuse uncertain compatibility, then exercise explicit recovery.  Active-session power loss, update, uninstall and legacy shared-owner interaction require separate review.

## Standalone probe

The owner can test a single player process with eARC selected, gains low, the copier and native USB off, and the target device idle.  Use the actual card ID and index from `/proc/asound/cards`.  This probe plays one second of silence and removes its private files on exit.

```sh
sh alsa/compat.sh probe A7P 2
```

Read the verbose output for a plug PCM accepting S16_LE and a stereo S24_3LE hardware leg at 48 kHz.  A successful exit is insufficient evidence of the hardware format.  The standalone probe uses only process-local ALSA config.  The `config`, `authorize` and `disarm` commands print config fragments for tests and inspection.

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

Forced controller death can require manual recovery, and changing the gate applies to new PCM opens.  The owner verified first-open reconnect on the C3 at `b44e0f0a292ae72e3708256a3a27e1d3fdd1c753`.  The explicit app lifecycle still awaits owner validation.  Check the [hardware plan](../docs/development/roadmap.md) before testing replacement devices or service failure.

## Offline checks

```sh
python3 tests/alsa-config.py
sh tests/alsa-session.sh
```

The first test uses real libasound and models card-control lookup for successful conversion.  The second uses real files with simulated systemd, LG routing and USB events.  Neither test establishes stock TV service behavior.
