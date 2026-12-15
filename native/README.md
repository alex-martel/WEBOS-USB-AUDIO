# Native USB compatibility experiments

The [supervised trial](trial.sh) is a standalone development script under review.  Activation still requires separate staging and consent.  The app can request restoration of a supervised session before Off, copier use, update or confirmed removal during apply.  The [security policy](../SECURITY.md) documents the proposed exception.  No live trial is authorized.

## Run the checks

From the repository root, run the detector checks with Node 20, then use Docker or Podman for the native tests.

```sh
node tests/check-compat.js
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
- The ARM recovery test runs the actual ticket claim during competing and failed launches.  The fake TV runs the controller's restoration code, including external Off, uninstall and a failed stock restart.  A service failure can trigger LG's retry before shell cleanup runs, so the launch must consume the ticket before loading the hook.

The Bookworm ARM build uses a four-byte `time_t`, verified with a compiled size check.  Recheck it when changing toolchains.  The [C2 report](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4#issuecomment-7716977965) describes a time ABI mismatch in the copier's direct sound ioctls.  This hook leaves those calls to ALSA.  The reported glibc 2.35 on webOS 25 makes the C2 a candidate for a loader check.  Loading there remains unverified.

## C3 hardware checkpoint

At `948a4b4`, an OLED65C3PUA (firmware 43.21.96, webOS 26 / 11.2.0-3711) played clean stereo audio through the SteelSeries Arctis Nova 7P.  LG's audiooutputd owned the 48 kHz S24_3LE stream with MMAP_INTERLEAVED access, a period of 1024 and a buffer of 16384.  The hook coexisted with libsystrim.  The copier was off.

On this TV, restarting audiooutputd also restarted audiod.  LG lost USB recognition after the restart.  Reconnecting the dongle restored recognition, and a manual eARC/USB switch prompted the next open after endpoint approval.  One restoration returned normal SC9S eARC playback at its previous volume of 7.  The stock command and preload were verified, both services were active, and the temporary override, mapping and files were gone.

For this paired configuration, `check` and `start` take `--allow-audiod-restart` and verify the dependency on both services.  Pause playback and check low gain on each possible output before activation and restoration.  Everyday reconnect, speaker fallback volume and the current locking implementation still need hardware validation.

## Runtime loader check

The ARM build produces a small `probe` executable alongside `hook.so`.  The controller's read-only `runtime-check` command opens the running audio service's mapped ALSA library through the kernel.  It compares the device and inode of the probe's actual loader and libc mappings with the corresponding service mappings.  The probe resolves the library and hook in a separate process with immediate symbol binding.  It checks the default versioned PCM and built-in plug entry points without opening a sound device.

A successful probe establishes loader compatibility in that process.  Service environment checks, plug configuration, restart scope and restoration are separate prerequisites for activation.  The controller runs this check before activation.  The supervised controller compares the staged app files to the reviewed build.  Firmware hashes are no longer used.

## Supervised trial for review

**Do not run on a TV without separate deployment and restart approval.**  The scope is one foreground session with a direct `/usr/sbin/audiooutputd` command, the original `LD_PRELOAD=/usr/lib/libsystrim.so.3`, no other drop-ins, a known restart policy and sole USB Audio ownership.  Only audiooutputd is explicitly restarted.  Account for systemd dependencies on both activation and rollback.

1. **Host review.**  After the ARM suite passes, put `hook.so`, `probe`, `trial.sh`, `usb-audio.sh` and `ua.js` from that build together.  From this trusted directory run `sha256sum hook.so probe trial.sh usb-audio.sh ua.js > artifacts.sha256`.  Stage that file alongside the artifacts.  The running TV supplies the loader and library evidence.
2. **Staging after approval.**  Require a fresh root-owned mode 0700 directory `/run/ua-trial` containing the five reviewed files and artifacts.sha256.  The hook must be executable.  No development tools are needed on the TV.  Keep a second recovery terminal available.  Pause playback and lower the physical headset gain.  Enable LG's native path first, then connect the device.  Reconnect if needed.  Do not use the copier.
3. **Check.**  The proposed read-only command is `/bin/sh /run/ua-trial/trial.sh check`.  Stop on any failure.  Only a single eligible playback endpoint already open without hardware parameters under audiooutputd qualifies.  The script tests lock exclusion and release on the actual session directory, probes the runtime, verifies mappings and waits out the supported ten-second start window.  Unsupported properties, paths or policies block the trial.
4. **Activate.**  The proposed interactive command is `/bin/sh /run/ua-trial/trial.sh start`.  It repeats preflight, checks the card, ID, inode and positive ua.js decision, and installs only `/run/systemd/system/audiooutputd.service.d/90-ua-trial.conf`.  Review the literal ExecStart in [start](trial.sh).  A single successful ticket removal within 30 seconds with a matching requester directory permits appending the hook.  Otherwise the shell executes the stock command.  The script reloads systemd, requests one audiooutputd restart, withdraws the override and checks the stock command and current mapping separately.  A mapping does not prove redirection or audible playback.
5. **Restore.**  Press Enter in the foreground session.  Normal exit, failure and caught HUP, INT or TERM use the same cleanup.  If the controller has died, the proposed recovery command is `/bin/sh /run/ua-trial/trial.sh restore`.  After the controller reports that the library is loaded, this command can also restore from another terminal.  Activation and restoration use a directory lock.  It revokes selection and the ticket, removes only a matching override, verifies stock configuration and allows one restoration restart if needed.  Stop on failure.  Verify stock command, environment, original preload, no hook mapping, service health and normal audio before removing only the six staged files and empty directory.

**Limits.**  The [ARM test](tests/recovery.sh) uses the trial's claim code.  The [fake TV](../tests/run.sh) exercises selection and cleanup with mocked preflight and service operations.  Local systemd 259 parsed the generated shell program as one argument to `/bin/sh -c`.  This does not verify the TV's manager, shell environment, service recovery or dynamic loading.  Effective UID and matching paths in the process filesystem cannot rule out mandatory access restrictions.  The requester can disappear after the claim.  Inode reuse and the final check-to-open race remain possible.  The current controller asks once before enabling conversion for eligible devices during the foreground session.  The hook checks the live endpoint on each eligible open.  Repeated unplug and reconnect still require a hardware test.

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

While the supervised controller waits for Enter, it also checks for app removal every five seconds.  A missing manifest triggers the staged app script's `app_gone` check.  A confirmed removal ends the session through the same stock restoration path.  This works while Sound Out stays unchanged.  The app's existing apply command handles shared owner cleanup.  A future session that runs without the foreground controller will need its own removal notification through the watcher.


## Hardware review checklist

No trial is authorized by this document.  Record model, firmware, version, device and baseline route.  Stop on unexpected gain, uncertain routing or incomplete cleanup.

- Confirm LG's USB output (`output lg`) for both runs.  Automatic selection can choose the copier, and 1.2.0's “USB only” also uses it.  Exclude the experimental library and service restarts.
- Start each run with USB Audio off and the same source and baseline route.  Attach the dongle before enabling in A and after enabling in B.  Record switch readback, attachment and manual USB Sound Out selection in order.  Compare PCM state after the same interval, distinguishing closed, open without parameters and configured.  Restore the baseline between runs and afterwards.  A missed event remains a hypothesis.
- Start with playback stopped, headphones off ears and gain at minimum.  Verify separate low volumes on USB, speakers and eARC, mute, disconnect fallback and reconnect.  Never set a high volume automatically.
- Verify ordinary Off restores safe audio even after silence.  Check the original environment, no trial mapping or files, repeated Off, uninstall and shared ownership.  Manual repairs or a required reboot fail ordinary recovery.
