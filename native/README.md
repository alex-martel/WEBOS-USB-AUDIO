# Native USB compatibility experiments

This is an offline ARM32 test harness.  The app does not install or load the library.  Do not deploy a fixture build.  The [security policy](../SECURITY.md) still forbids service restarts.

## Run the checks

From the repository root, run the detector and recovery checks with Node 20, then use Docker or Podman for the native tests.

```sh
node tests/check-compat.js
node tests/check-recovery.js
sh native/run.sh
```

For Podman use `CONTAINER_ENGINE=podman sh native/run.sh` instead of the last command.  The first run downloads the [pinned Bookworm toolchain](Containerfile).  [The runner](run.sh) uses an empty build context, copies only listed sources and runs without network access, host mounts or elevated privileges.  A temporary filesystem avoids host directory offsets and inode numbers that ARM32 may not represent.  Test binaries disappear with the container.

## When to convert

LG's native path on the sampled C3 requests S16_LE.  [The offline detector](../compat.js) uses the same ES5 playback parser as `node ua.js playback` with stream0 on standard input.  This helper only classifies formats.  The detector recommends conversion only for one unambiguous USB playback endpoint on device 0.  A single playback alternate setting must offer S24_3LE or S32_LE, stereo at 48000 Hz.  Any advertised S16_LE playback excludes conversion, including a different rate or channel count.  Ignore capture.  Unknown capabilities block the trial.

Upstream device discovery aggregates formats across settings.  Never combine its separate rate, channel and format fields to infer a tuple.  Preserve the default copier choice.  A recommendation grants no permission to load a library.  The detector uses simulated runtime evidence.  Keep trial eligibility, explicit opt-in, loading and actual redirection separate.

[The interposer](interposer.c) exports only `snd_pcm_open@@ALSA_0.9`.  [Routing](endpoint.c) requires consent, a positive capability decision and a confirmed endpoint.  Only matching playback names of the form `hw:KEY,0` or `hw:CARD=KEY,DEV=0` can become `plughw:CARD=ID,DEV=0`.  ALSA handles conversion.  Forward once, including on error.  Leave capture, negotiation, samples and native volume alone.

## What the tests establish

- [Build](build.sh) and [test](test.sh) twice in separate paths with ARMv7 soft-float GCC, stack protection, fortified calls, RELRO and immediate binding.  Compare outputs byte for byte.  [ELF checks](check-elf.sh) verify ABI, hardening, exports and [versioned imports](tests/imports).  The disabled build omits the fixture's getenv and open imports.
- Only the fixture build accepts [synthetic selection](tests/selection.c).  The ordinary build stays disabled.  The fake provider checks forwarding, errors and concurrency.  The endpoint test replaces a card during sampling while retaining its number and ID.
- [Virtual PCM tests](tests/conversion.c) compare every output byte for ordinary and memory-mapped writes with opt-in on and off.  S16_LE stays direct.  The [private ALSA configuration](tests/virtual.conf) forces target formats over file and null sinks.  Never play these full-scale samples on hardware.
- The conversion client links only the normal ALSA provider for PCM calls.  QEMU sets LD_PRELOAD for the ARM child alone.  Each build runs 12 cases with the fixture hook and repeats them after preloading a copy of Debian ARM libm first.  The client checks the providers of snd_pcm_open and, in the paired case, cos.  Fresh disabled and stock processes must stay direct even with synthetic consent.
- The [one-use experiment](tests/recovery.sh) and [recovery model](../tests/check-recovery.js) cover isolated failure cases.  They cannot establish LG service recovery.  Retire them once equivalent tests exercise the actual artifact and application paths.

The Bookworm ARM build uses a four-byte `time_t`, verified with a compiled size check.  Recheck it when changing toolchains.  The [C2 report](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4#issuecomment-7716977965) describes a time ABI mismatch in the copier's direct sound ioctls.  This hook leaves those calls to ALSA.  The reported glibc 2.35 on webOS 25 makes the C2 a candidate for a loader check.  Loading there remains unverified.

## Before integration

1. Verify the exact process ABI, library integrity, service scope, ALSA plug support and runtime exports.  Bookworm requires GLIBC_2.34.  An older sysroot passed Debian tests with different libdl and stat dependencies.  Static C3 evidence cannot establish dynamic binding on webOS.  Repeat the preload tests with the exact distributable artifact once selection exists.  Debian libm cannot establish compatibility with LG’s libsystrim.
2. Keep compatibility manual, temporary and off by default.  Require fresh consent after observed disconnect and revoke on lost monitoring.  Sound Out events can miss a rapid same-ID replacement.  A device can change between the final check and open, potentially redirecting the wrong USB device.  Review this before live routing.
3. Obtain upstream security agreement and separate approval for deployment and service restarts.  Only audiooutputd is in scope.  Never restart at boot, on silence or on hotplug.

## Proposed manual trial

Design only.  No service configuration is shipped.  Limit the first trial to a verified direct start command with a known environment.  Refuse conflicting overrides, an active copier or ambiguous ownership.

1. **Arm once.**  Serialize enable and cleanup in the existing app action.  Use a fresh root-only directory under /run as the working directory of the short-lived activation process.  Create an empty ticket directory inside it.  Keep endpoint consent separate so the watcher and Off can revoke future redirects.
2. **Consume before loading.**  A temporary service drop-in would use the system shell to remove that specific ticket with rmdir.  Only the successful consumer can proceed.  Check that the activation process is still in the same directory using the shell's -ef comparison with /proc/PID/cwd.  Use proc only for comparison.  Never delete through a process-controlled path.  Reject expired or unverifiable requests.  Only on success append the trial library to LG's existing preload order for the final exec.  Otherwise execute the original command unchanged.  Never put the hook in the unit environment or recreate a ticket on retry.
3. **Disarm promptly.**  After one approved activation restart, cancel unused permission, remove the owned override and verify the manager has the stock command again.  Check the running process and mapping separately.  A loaded library does not establish playback.  Report silence and allow ordinary Off.
4. **Restore once.**  Share one cleanup path across failed activation, disable, main Off, switching to the copier and uninstall.  Revoke consent before cmd_off can return for another owner.  Preserve upstream handback and shared claims.  Remove only verified trial configuration.  Never restart when unused or already restored.  If restoration requires a restart, verify stock configuration first.  Allow at most one restoration attempt after failure, then report any incomplete recovery and stop.  Removing files cannot unload a mapping.

In the [Bookworm launch test](tests/recovery.sh), two competing starts produce one trial and one stock ARM child.  The [child](tests/loader.c) checks its arguments, a retained environment value, preload order and loaded symbols.  Expired, cancelled, exited and wrong-directory requests stay stock.  A fresh launch after a timeout or missing hook retains only the companion.  The test supplies the next launch explicitly.  It does not test LG's restart policy or restore a running service.

Before integration, verify the exact LG command and environment, including any shell changes to inherited variables.  An inaccessible [requester directory](https://man7.org/linux/man-pages/man5/proc_pid_cwd.5.html) must select stock.  The requester can still exit after the check.  A failed ticket removal can leave live permission behind.  End the requesting process and verify disarm before declaring cleanup complete.  The fixture's 30-second deadline uses Linux uptime and is only a test value.

**Uninstall remains open.**  Upstream checks app_gone during cmd_apply at startup.  It cannot guarantee immediate cleanup when an app disappears during a session.  Establish an approved removal path before offering activation.  Never add a boot-time restart to compensate.

## Hardware review checklist

No trial is authorized by this document.  Record model, firmware, version, device and baseline route.  Stop on unexpected gain, uncertain routing or incomplete cleanup.

- Confirm LG's USB output (`output lg`) for both runs.  Automatic selection can choose the copier, and 1.2.0's “USB only” also uses it.  Exclude the experimental library and service restarts.
- Start each run with USB Audio off and the same source and baseline route.  Attach the dongle before enabling in A and after enabling in B.  Record switch readback, attachment and manual USB Sound Out selection in order.  Compare PCM state after the same interval, distinguishing closed, open without parameters and configured.  Restore the baseline between runs and afterwards.  A missed event remains a hypothesis.
- Start with playback stopped, headphones off ears and gain at minimum.  Verify separate low volumes on USB, speakers and eARC, mute, disconnect fallback and reconnect.  Never set a high volume automatically.
- Verify ordinary Off restores safe audio even after silence.  Check the original environment, no trial mapping or files, repeated Off, uninstall and shared ownership.  Manual repairs or a required reboot fail ordinary recovery.
