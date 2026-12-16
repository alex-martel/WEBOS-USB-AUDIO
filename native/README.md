# Native USB compatibility

The optional Sound-tab control runs the packaged controller.  Activation is disabled by default.  See the [proposed root permissions](../SECURITY.md) and [user instructions](../README.md#experimental-native-usb-compatibility).

## Run the checks

From the repository root, run the detector checks with Node 20, then use Docker or Podman for the native tests.

```sh
node tests/check-compat.js
sh native/run.sh
```

For Podman use `CONTAINER_ENGINE=podman sh native/run.sh` instead of the last command.  The first run downloads the [pinned Bookworm toolchain](Containerfile).  [The runner](run.sh) uses an empty build context, copies only listed sources and runs without network access, host mounts or elevated privileges.  A temporary filesystem avoids host directory offsets and inode numbers that ARM32 may not represent.  Only the tested hook and probe are exported to `.cache/native` for packaging.  Test binaries stay in the container.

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

For this paired configuration, preflight reports both services to the app.  Activation requires paired restart consent and checks the dependency again.  Pause playback and check low gain on each possible output before activation and restoration.  Everyday reconnect, speaker fallback volume and the current locking implementation still need hardware validation.

## Runtime loader check

The ARM build produces a small `probe` executable alongside `hook.so`.  The controller's read-only `runtime-check` command opens the running audio service's mapped ALSA library through the kernel.  It compares the device and inode of the probe's actual loader and libc mappings with the corresponding service mappings.  The probe resolves the library and hook in a separate process with immediate symbol binding.  It checks the default versioned PCM and built-in plug entry points without opening a sound device.

A successful probe establishes loader compatibility in that process.  Service environment checks, plug configuration, restart scope and restoration are separate prerequisites for activation.  The controller runs this check before activation.  The controller compares the staged app files to the reviewed build.  Firmware hashes are no longer used.

## Activation and restoration

The app stages its packaged files under `/run/ua-trial`.  This path is part of the tested controller and interposer interface.  The app checks the native output, endpoint, loader, lock semantics and systemd configuration.  It asks for explicit consent to either the single or paired restart and rechecks the authorized scope before activation.  Unknown restart relationships block activation.

The existing Sound Out watcher acknowledges the session before any service override is installed.  A successful start leaves the library mapped and the stock launch command restored.  Off or confirmed uninstall revokes selection, verifies the stock configuration and permits one restoration restart.  If the app is unavailable, the staged controller's `restore` command uses the same path.  Successful restoration removes the app-staged payload.  Reboot clears the session.

For service supervision, the original hardware checkpoint and manual recovery notes remain in Git history at `948a4b4`.  Access to a TV, deployment and service restarts each require the owner's approval.

## Hardware review checklist

No trial is authorized by this document.  Record model, firmware, version, device and baseline route.  Stop on unexpected gain, uncertain routing or incomplete cleanup.

- Confirm LG's USB output (`output lg`) for both runs.  Automatic selection can choose the copier, and 1.2.0's “USB only” also uses it.  Exclude the experimental library and service restarts.
- Start each run with USB Audio off and the same source and baseline route.  Attach the dongle before enabling in A and after enabling in B.  Record switch readback, attachment and manual USB Sound Out selection in order.  Compare PCM state after the same interval, distinguishing closed, open without parameters and configured.  Restore the baseline between runs and afterwards.  A missed event remains a hypothesis.
- Start with playback stopped, headphones off ears and gain at minimum.  Verify separate low volumes on USB, speakers and eARC, mute, disconnect fallback and reconnect.  Never set a high volume automatically.
- Verify ordinary Off restores safe audio even after silence.  Check the original environment, no trial mapping or files, repeated Off, uninstall and shared ownership.  Manual repairs or a required reboot fail ordinary recovery.
