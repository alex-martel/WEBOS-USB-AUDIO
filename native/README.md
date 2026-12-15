# Native USB compatibility experiments

The [supervised trial](trial.sh) is a standalone development script under review.  The app does not ship, install or invoke it.  The [security policy](../SECURITY.md) still forbids service restarts in the app.  No live trial is authorized.

## Run the checks

From the repository root, run the detector and recovery checks with Node 20, then use Docker or Podman for the native tests.

```sh
node tests/check-compat.js
node tests/check-recovery.js
sh native/run.sh
```

For Podman use `CONTAINER_ENGINE=podman sh native/run.sh` instead of the last command.  The first run downloads the [pinned Bookworm toolchain](Containerfile).  [The runner](run.sh) uses an empty build context, copies only listed sources and runs without network access, host mounts or elevated privileges.  A temporary filesystem avoids host directory offsets and inode numbers that ARM32 may not represent.  Test binaries disappear with the container.

## Choose the output

**LG's USB output** makes the USB device the TV's Sound Out.  Experimental format conversion applies here.  **Speakers + USB** runs the audio copier.  Its **USB only** option keeps the copier running and quiets the speakers or soundbar.  On webOS 26 it can select headphone output.  Where that route is unavailable or a soundbar takes it back, it sets the TV volume to zero.  Choosing USB only does not activate native conversion.

The read-only `native-output-check` command in `usb-audio.sh` checks the active native switch and copier state.  It reports only the output mode.  Device eligibility, library loading and audible playback require their own checks.

## When to convert

LG's native path on the sampled C3 requests S16_LE.  [The offline detector](../compat.js) uses the same ES5 playback parser as `node ua.js playback` with stream0 on standard input.  This helper only classifies formats.  The detector recommends conversion only for one unambiguous USB playback endpoint on device 0.  A single playback alternate setting must offer S24_3LE or S32_LE, stereo at 48000 Hz.  Any advertised S16_LE playback excludes conversion, including a different rate or channel count.  Ignore capture.  Unknown capabilities block the trial.

Upstream device discovery aggregates formats across settings.  Never combine its separate rate, channel and format fields to infer a tuple.  Preserve the default copier choice.  A recommendation grants no permission to load a library.  The detector uses simulated runtime evidence.  Keep trial eligibility, explicit opt-in, loading and actual redirection separate.

[The interposer](interposer.c) exports only `snd_pcm_open@@ALSA_0.9`.  [Routing](endpoint.c) requires consent, a positive capability decision and a confirmed endpoint.  Only matching playback names of the form `hw:KEY,0` or `hw:CARD=KEY,DEV=0` can become `plughw:CARD=ID,DEV=0`.  ALSA handles conversion.  Forward once, including on error.  Leave capture, negotiation, samples and native volume alone.

## What the tests establish

- [Build](build.sh) and [test](test.sh) twice in separate paths with ARMv7 soft-float GCC, stack protection, fortified calls, RELRO and immediate binding.  Compare outputs byte for byte.  [ELF checks](check-elf.sh) verify ABI, hardening, exports and [versioned imports](tests/imports).  The disabled build omits the selection code.
- QEMU maps a [synthetic selection](tests/selection.h) and ALSA tree under its guest prefix.  The tested `hook.so` uses the same absolute paths as the trial.  A reused card number and ID with a different directory inode must stay direct.  The fake provider checks forwarding, errors and concurrency.  The endpoint test replaces a card during sampling while retaining its number and ID.
- [Virtual PCM tests](tests/conversion.c) compare every output byte for ordinary and memory-mapped writes with opt-in on and off.  S16_LE stays direct.  The [private ALSA configuration](tests/virtual.conf) forces target formats over file and null sinks.  Never play these full-scale samples on hardware.
- The conversion client links only the normal ALSA provider for PCM calls.  QEMU sets LD_PRELOAD for the ARM child alone.  Each build runs 12 cases with the trial hook and repeats them after preloading a copy of Debian ARM libm first.  The client checks the providers of snd_pcm_open and, in the paired case, cos.  Fresh disabled and stock processes must stay direct even with synthetic consent.
- Before creating a ticket, the [launch test](tests/recovery.sh) checks the supplied Bookworm libc, loader and ALSA libraries for ARM ABI, SONAME and required versioned exports.  For this trial we require default ALSA PCM and built-in plug entry points.  An external plug module alone does not qualify.  Missing, swapped and incomplete providers must fail before the request directory exists.
- The launch test and [recovery model](../tests/check-recovery.js) cover isolated failure cases.  They cannot establish LG service recovery.  Retire them once equivalent tests exercise the actual artifact and application paths.

The Bookworm ARM build uses a four-byte `time_t`, verified with a compiled size check.  Recheck it when changing toolchains.  The [C2 report](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4#issuecomment-7716977965) describes a time ABI mismatch in the copier's direct sound ioctls.  This hook leaves those calls to ALSA.  The reported glibc 2.35 on webOS 25 makes the C2 a candidate for a loader check.  Loading there remains unverified.

## C3 runtime evidence

Before the selection change, the fixture and disabled builds on firmware 43.21.96 passed static checks against the running audiooutputd process's mapped libc, loader and ALSA library.  Read-only inspection used /proc/PID/exe and /proc/PID/map_files, checked file identities against the process filesystem and verified the process start time was unchanged.  The executable, libumi and ALSA matched the archived samples byte for byte.  No streamed binaries were retained or executed locally.

The process uses little-endian ARM32 EABI5 soft-float.  libumi imports `snd_pcm_open@ALSA_0.9`.  LG's ALSA exports that default version and `_snd_pcm_plug_open@@ALSA_0.9`.  The [export check](check-exports.awk) confirmed indirect `memchr` and a four-byte stack guard.  The sole preload, libsystrim.so.3, exported neither snd_pcm_open nor any hook import.

The trial hook with SHA-256 `02f65a4183bdf31cfc5fb0b4e635a15536c19475416a93e793f9bed6611fd7cb` also passed the live static comparison.  The C3's systemd 255.13 reports the direct command with no semicolon after the final status.  The service ran as root and shared the visible /run mount.  BusyBox added PWD and SHLVL in a clean environment test.  Neither was in the stock process, so the wrapper removes both before exec and preflight rejects a different baseline.  Dynamic binding and the complete post-launch environment remain unverified.

The staged C3 `check` rejected USB Audio while disabled.  After enabling native USB and connecting the A7P, all 11 hashes matched and the check returned `conversionCandidate` for card 2.  audiooutputd owned PCM device 0 in `OPEN` with `no setup`.  Both checks ended with the staging directory removed.  No trial mapping, drop-in or service restart occurred.

## First supervised C3 trial, 2026-12-15

The reviewed hook mapped alongside libsystrim and the temporary override was withdrawn.  Sound Out changed from USB to eARC and the A7P endpoint was closed when sampled.  We ended the trial without testing conversion or audible USB playback.

Only audiooutputd was explicitly restarted.  We missed the reverse dependency `RequiredBy=audiod.service` during the original preflight.  Both PIDs changed on activation and again on restoration.  Both units reported zero automatic restarts.  Stock restoration took one attempt.  We verified the original command and preload, no hook mapping, no trial drop-in and no staging directory.  Sound Out initially reported TV speakers after restoration and later reported eARC.  Treat fallback volume as unverified.

The owner confirmed normal soundbar audio after restoration.  The revised controller blocks this dependency by default and checks again after manager reload.  The previous review inventory is stale.

For a separately approved manual trial only, `check --allow-audiod-restart` and `start --allow-audiod-restart` require exactly that dependency and reject additional or unknown restart relationships on either service.  Both services may restart on activation and restoration.  Keep playback paused and check low gain on speakers, eARC and headset first.  Follow the reconnect procedure below and check PCM parameters before listening.  Pause again before restoring and check the fallback output and volume.  No automatic route or volume changes are requested by the script.

## Second supervised C3 trial, 2026-12-15

With explicit approval for both service restarts, the same hook loaded and the temporary override was removed.  Sound Out returned to eARC.  The USB flag remained true and the selected A7P inode still matched, but the native menu entry was greyed out.  The app selected `usb_speaker` while PCM stayed closed across two checks.  Conversion was never reached.  Restoration returned both services to active with the original preload and no trial files.  Sound Out reported TV speakers.

### Revised reconnect procedure for the paired trial

The first reconnect attempt stopped before the prompt.  The controller saw the ticket directory, then `rmdir` reported it was already gone.  Both services returned to stock and staging was removed.  The controller now waits the existing one second before withdrawing the override because a simple service can report started before the shell claims its ticket.  Cleanup checks that the ticket is absent regardless of which process removed it.  The next C3 trial reached the prompt with this change.

The paired trial now loads with conversion disabled.  With playback paused and eARC selected, reconnect the headset once when prompted.  Type `check` after LG selects USB.  The controller requires the same ALSA ID, a new directory inode and a qualifying endpoint open without parameters under audiooutputd.  Review the displayed device.  Enter alone cancels.  With fresh approval, type `allow A7P` for this headset.  The controller rechecks eligibility and identity before writing the new selection.

Conversion applies only on the next open.  Switch Sound Out to eARC and back to USB manually without unplugging again.  Verify the PCM owner and hardware parameters before listening.  End the trial if the route change does not reopen PCM.

### Audible native playback on the C3, 2026-12-15

After reconnecting, LG selected USB and audiooutputd held the A7P endpoint open without parameters.  After fresh consent and a manual eARC to USB round trip, the same audiooutputd process owned a running stereo stream at 48000 Hz, S24_3LE, MMAP_INTERLEAVED, period 1024 and buffer 16384.  The hook and libsystrim were both mapped.  No copier was running and audiooutputd reported zero automatic restarts.

The listener confirmed clean audio with the headset wheel at maximum and TV volume around 60 or higher.  These are observations only.

One restoration attempt returned both services to active with zero automatic restarts.  We verified the original command and preload, no hook mapping or drop-in, and removal of the trial directory.  The TV reported eARC at volume 7, unmuted.  The listener confirmed normal soundbar playback.  The high USB setting did not carry over in this transition.  Speaker fallback, unplug and reconnect volume still need testing.

## Runtime loader check

The ARM build produces a small `probe` executable alongside `hook.so`.  The controller's read-only `runtime-check` command opens the running audio service's mapped ALSA library through the kernel.  It compares the device and inode of the probe's actual loader and libc mappings with the corresponding service mappings.  The probe resolves the library and hook in a separate process with immediate symbol binding.  It checks the default versioned PCM and built-in plug entry points without opening a sound device.

A successful probe establishes loader compatibility in that process.  Service environment checks, plug configuration, restart scope and restoration are separate prerequisites for activation.  The controller runs this check before activation.  The supervised trial also checks its reviewed inventory.

## Supervised trial for review

**Do not run on a TV without separate deployment and restart approval.**  The scope is one foreground session with a direct `/usr/sbin/audiooutputd` command, the original `LD_PRELOAD=/usr/lib/libsystrim.so.3`, no other drop-ins, a known restart policy and sole USB Audio ownership.  Only audiooutputd is explicitly restarted.  Account for systemd dependencies on both activation and rollback.

1. **Host review.**  In a disposable Bookworm workspace, take `first/probe` and `first/hook.so` only after `sh test.sh` succeeds.  Check the exact mapped executable, loader, libc, ALSA, libumi and libsystrim, service command, environment and ALSA configuration.  Mirror the paths listed by `inventory` privately, including the reviewed hook, probe, trial.sh and ua.js under `run/ua-trial`.  Keep `native/` alongside this tree.  From the mirror root run `sh native/trial.sh inventory > reviewed.sha256`.  Require success.  This runs the ELF checks before printing the hashes.  Review the results independently.  The manifest is a trusted operator input, not a signature.  Never generate it from unreviewed TV files or commit the mirror.
2. **Staging after approval.**  Require a fresh root-owned mode 0700 directory `/run/ua-trial` containing the four reviewed files and reviewed.sha256.  The hook must be executable.  No development tools are needed on the TV.  Keep a second recovery terminal available.  Pause playback and lower the physical headset gain.  Enable LG's native path first, then connect the device.  Reconnect if needed.  Do not use the copier.
3. **Check.**  The proposed read-only command is `/bin/sh /run/ua-trial/trial.sh check`.  Stop on any failure.  Only a single eligible playback endpoint already open without hardware parameters under audiooutputd qualifies.  The script probes the runtime, verifies mappings and waits out the supported ten-second start window.  Unsupported properties, paths or policies block the trial.
4. **Activate.**  The proposed interactive command is `/bin/sh /run/ua-trial/trial.sh start`.  It repeats preflight, checks the card, ID, inode and positive ua.js decision, and installs only `/run/systemd/system/audiooutputd.service.d/90-ua-trial.conf`.  Review the literal ExecStart in [start](trial.sh).  A single successful ticket removal within 30 seconds with a matching requester directory permits appending the hook.  Otherwise the shell executes the stock command.  The script reloads systemd, requests one audiooutputd restart, withdraws the override and checks the stock command and current mapping separately.  A mapping does not prove redirection or audible playback.
5. **Restore.**  Press Enter in the foreground session.  Normal exit, failure and caught HUP, INT or TERM use the same cleanup.  If the controller has died, the proposed recovery command is `/bin/sh /run/ua-trial/trial.sh restore`.  Never run it concurrently with the controller.  It revokes selection and the ticket, removes only a matching override, verifies stock configuration and allows one restoration restart if needed.  Stop on failure.  Verify stock command, environment, original preload, no hook mapping, service health and normal audio before removing only the five staged files and empty directory.

**Limits.**  The [ARM test](tests/recovery.sh) uses the trial's claim code.  The [fake TV](../tests/run.sh) exercises selection and cleanup with mocked preflight and service operations.  Local systemd 259 parsed the generated shell program as one argument to `/bin/sh -c`.  This does not verify the TV's manager, shell environment, service recovery or dynamic loading.  Effective UID and matching paths in the process filesystem cannot rule out mandatory access restrictions.  The requester can disappear after the claim.  Inode reuse and the final check-to-open race remain possible.  Once conversion is authorized, end the trial on disconnect.  There is no automatic USB recovery.

### Independent emergency rollback

Before activation, keep a second authenticated root terminal open on the same TV.  Record the stock MainPID, ExecStart, DropInPaths, Environment and process LD_* values there.  Confirm that the shell is usable independently of the controller.  Do not start without approval for the restoration restart as well.

If the controller dies and its own restore command is unavailable, first confirm the controller has exited.  Run the following in the recovery terminal only for this trial.  Stop on any error, unexpected ownership or conflicting service changes.  The first block revokes consent and removes only the original hard-linked drop-in.

```sh
(
    set -eu
    cd /run/ua-trial/request
    if [ -d ticket ]; then rmdir ticket; fi
    rm -f /run/ua-trial/selection
    f=/run/systemd/system/audiooutputd.service.d/90-ua-trial.conf
    if [ -e "$f" ] || [ -L "$f" ]; then
        [ ! -L "$f" ]
        [ "$f" -ef override ]
        rm "$f"
    fi
    systemctl daemon-reload
    systemctl show audiooutputd.service -p ExecStart -p DropInPaths -p Environment -p ActiveState -p MainPID
)
```

Verify the exact original command, empty drop-in list and LG preload against the baseline.  Inspect the current PID's maps and environment.  Skip the restart if stock is already running.  Only if restoration is necessary and authorized, use the same single-attempt marker as the controller.  If it already exists or the restart fails, stop.

```sh
(
    set -eu
    cd /run/ua-trial/request
    test -f attempted
    mkdir restoring
    systemctl restart audiooutputd.service
)
```

Recheck the new PID, stock command, original preload, absence of hook.so and normal audio.  Leave the recovery evidence in place until verification succeeds.  Never retry, reset start limits or restart audiod.

**Before app integration**, investigate removal notifications for the existing watcher.  Sound Out events alone cannot guarantee uninstall cleanup.  Check that refresh_copy and TiviBro ownership changes preserve cleanup.  A separately approved, supervised trial must restore stock before ending the session, independently of app removal.

## C3 native initialization observation

On the OLED65C3PUA (webOS 26, USB Audio 1.2.0), playback was paused.  No shim or copier was active.  Both audio service PIDs stayed unchanged throughout the same boot.

- With LG's output explicitly selected in the app and the A7P attached before enablement, systemprofile changed from false to true.  The app selected `usb_speaker`, but LG's menu entry stayed greyed out and PCM remained closed.  After unplugging, ALSA lost the card while Sound Out still reported USB on two checks six seconds apart.
- After manually restoring eARC, reconnecting with the flag still true automatically selected USB.  LG's menu entry became selectable.  `audiooutputd` owned card 2 device 0 in `OPEN` with `no setup`.
- On the second unplug, the card disappeared and Sound Out returned to `external_arc` without user intervention.  The USB flag stayed true.  This verifies the selected route only.  Fallback volume and the role of the app's watcher were not measured.
- Turning USB Audio off cleared the saved output preference and RAM mount.  With the dongle absent, the flag went from false to true on enablement while eARC remained selected.  Attaching the A7P then automatically selected `usb_speaker`.  Again, `audiooutputd` owned the endpoint in `OPEN` with `no setup`.
- After the final unplug and Off, Sound Out was back on `external_arc`, the USB flag was false and both the A7P and RAM mount were absent.  This last check cannot distinguish unplug fallback from Off restoring the route.

On this C3, enabling first or reconnecting afterwards was sufficient to open the endpoint without a service restart.  The underlying cause remains uncertain.  Neither run established successful format negotiation or audible playback.

## Hardware review checklist

No trial is authorized by this document.  Record model, firmware, version, device and baseline route.  Stop on unexpected gain, uncertain routing or incomplete cleanup.

- Confirm LG's USB output (`output lg`) for both runs.  Automatic selection can choose the copier, and 1.2.0's “USB only” also uses it.  Exclude the experimental library and service restarts.
- Start each run with USB Audio off and the same source and baseline route.  Attach the dongle before enabling in A and after enabling in B.  Record switch readback, attachment and manual USB Sound Out selection in order.  Compare PCM state after the same interval, distinguishing closed, open without parameters and configured.  Restore the baseline between runs and afterwards.  A missed event remains a hypothesis.
- Start with playback stopped, headphones off ears and gain at minimum.  Verify separate low volumes on USB, speakers and eARC, mute, disconnect fallback and reconnect.  Never set a high volume automatically.
- Verify ordinary Off restores safe audio even after silence.  Check the original environment, no trial mapping or files, repeated Off, uninstall and shared ownership.  Manual repairs or a required reboot fail ordinary recovery.
