# Native USB Audio Compatibility via ALSA

The goal is native single-output USB playback for endpoints that need a format LG does not send.  LG keeps ownership of the PCM, routing and remote volume.  ALSA's standard `plug` PCM converts playback over inline `hw`.  Capture goes to an inline hardware PCM.  The experimental backend uses POSIX shell and stock tools.  It needs no architecture-specific binary, preload change, systemd override or daemon-reload.

The development checkout provides a standalone probe and a foreground manual service session.  The ordinary app still offers automatic selection, stock native playback and the audio copier.  App integration and boot activation are later milestones.  See the [evidence and decisions](../docs/development/findings.md) and [review and hardware plan](../docs/development/roadmap.md).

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

The controller records link ownership, publishes an inert gate and starts one checked restart of the stock service pair.  It authorizes the verified new audiooutputd invocation before enabling the existing RAM systemprofile switch and sending one add event to the selected USB interface.  Early lookups remain raw and can be authorized later.  USB may stay selected while playback is idle.  The controller checks the service invocation and USB connection throughout the session.  It restores when a running PCM reports the wrong owner PID, format, channel count or rate.  The first validated running PCM produces one line with its owner PID and parameters.  Audible output still requires listening.

Press Ctrl+C for restoration.  The session also expires after 15 minutes of monitored use.  Restoration disarms new PCM opens, hands sound back to eARC if LG still has USB selected, removes the owned config link, disables its temporary switch and permits one checked restoration restart.  A different non-USB output selected manually is preserved.  From another terminal, `status` can tell whether recovery state exists.  If the foreground process is gone, the owner can request recovery after reviewing the state.

```sh
sh usb-audio.sh alsa-session restore --accept-audio-restarts
```

If the controller reports incomplete restoration, select HDMI eARC in the LG menu if necessary and retain the recovery state for review.  An uncertain activation or restoration restart is never retried automatically.  The owner and reviewer should inspect both unit jobs, invocation IDs, current Sound Out, the native switch and the link target before a separate recovery decision.  A dangling link after reboot must be checked against the recorded session target before removal.  Leave unknown links or files alone.

Older experimental checkouts used `/run/ua-alsa-session`.  If `status` reports legacy state, retain the old directory and any matching `.asoundrc` link for owner and reviewer inspection.  Agree on a recovery plan before starting a new session.  The old lock file alone can remain from an earlier clean restoration.

Disconnecting disarms compatibility while the session stays open and LG handles Sound Out.  Reconnect the dongle to the same port.  The controller requires one compatible USB endpoint with matching vendor and product IDs, ALSA card name, port and interface, playback layout and audio service invocation.  The numeric card index can change.  A usable serial must match.  If neither connection has a usable serial, an indistinguishable replacement can qualify for the same format conversion.  The first verified running PCM is reported again after reauthorization.  If LG opened USB before reauthorization, try reselecting it to reopen playback.

The checks are periodic, so a replacement can reuse the ALSA identifiers before the controller detects the change.  Forced controller death can require manual recovery, and changing the gate applies to new PCM opens.  The hotplug path is pending owner validation.  Check the [hardware plan](../docs/development/roadmap.md) before testing replacement devices or service failure.

## Offline checks

```sh
python3 tests/alsa-config.py
sh tests/alsa-session.sh
```

The first test uses real libasound and models card-control lookup for successful conversion.  The second uses real files with simulated systemd, LG routing and USB events.  Neither test establishes stock TV service behavior.
