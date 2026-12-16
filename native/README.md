# Native USB compatibility

The optional Sound-tab control runs the packaged controller.  Activation is disabled by default.  See the [proposed root permissions](../SECURITY.md) and [user instructions](../README.md#experimental-native-usb-compatibility).

## Run the checks

From the repository root, run the native tests with Docker or Podman.

```sh
sh native/run.sh
```

For Podman use `CONTAINER_ENGINE=podman sh native/run.sh` instead of the last command.  The first run downloads the [pinned Bookworm toolchain](Containerfile).  [The runner](run.sh) uses an empty build context, copies only listed sources and runs without network access, host mounts or elevated privileges.  A temporary filesystem avoids host directory offsets and inode numbers that ARM32 may not represent.  Only the tested hook and probe are exported to `.cache/native` for packaging.  Test binaries stay in the container.

## Choose the output

**LG's USB output** makes the USB device the TV's Sound Out.  Experimental format conversion applies here.  **Speakers + USB** runs the audio copier.  Its **USB only** option keeps the copier running and quiets the speakers or soundbar.  On webOS 26 it can select headphone output.  Where that route is unavailable or a soundbar takes it back, it sets the TV volume to zero.  Choosing USB only does not activate native conversion.

The read-only `native-output-check` command in `usb-audio.sh` checks the active native switch and copier state.  It reports only the output mode.  Device eligibility, library loading and audible playback require their own checks.

## When to convert

On the C3, LG requests S16_LE.  Conversion requires a USB playback endpoint advertising stereo S24_3LE or S32_LE at 48 kHz in one alternate setting.  Devices advertising S16_LE use the normal path.

[The interposer](interposer.c) exports only `snd_pcm_open@@ALSA_0.9`.  [Routing](endpoint.c) requires consent, a positive capability decision and a confirmed endpoint.  Only matching playback names of the form `hw:KEY,0` or `hw:CARD=KEY,DEV=0` can become `plughw:CARD=ID,DEV=0`.  ALSA handles conversion.  Forward once, including on error.  Leave capture, negotiation, samples and native volume alone.

## Offline verification

The native suite checks the ARM ABI, versioned symbols, reproducible build, endpoint selection, ALSA conversion and one-use launch recovery.  The fake TV exercises app activation, Off and uninstall.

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

## Hardware acceptance

With the dongle attached and output gains low, check activation, ordinary reconnect, route switching, independent volumes and headset power cycling.  Verify Off, unsuccessful playback, shared-owner uninstall and stock restoration.  Test remembered consent with one separately authorized reboot, leaving the dongle connected.  Record any required route change or replug.
