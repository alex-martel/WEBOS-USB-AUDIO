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
- The loader probe, [one-use experiment](tests/recovery.sh) and [recovery model](../tests/check-recovery.js) cover isolated failure cases.  They cannot establish LG service recovery.  Retire them once equivalent tests exercise the actual artifact and application paths.

## Before integration

1. Verify the exact process ABI, library integrity, service scope, ALSA plug support and runtime exports.  Bookworm requires GLIBC_2.34.  An older sysroot passed Debian tests with different libdl and stat dependencies.  Static C3 evidence cannot establish dynamic binding on webOS.  Test the exact artifact as a real preload alongside another preload in isolated Linux.  Current clients link the hook directly.
2. Keep compatibility manual, temporary and off by default.  Require fresh consent after observed disconnect and revoke on lost monitoring.  Sound Out events can miss a rapid same-ID replacement.  A device can change between the final check and open, potentially redirecting the wrong USB device.  Review this before live routing.
3. Obtain upstream security agreement and separate approval for deployment and service restarts.  Preserve LG's environment and preload order.  Scope any trial to audiooutputd.  Prevent LG from reloading a bad library after a crash even if the UI disappears.  Consuming one-use permission before exec is a proposal.  Stale first launches and reliable stock fallback remain unresolved.  Never restart at boot, on silence or on hotplug.
4. Share restoration across failed activation, disable, Off and uninstall.  Revoke consent before the shared-owner early return.  Preserve other owners and remove only verified trial files.  Allow one restoration attempt after failure, then report and stop.  Never restart when unused or already restored.  Removing files cannot unload a mapped library.

## Hardware review checklist

No trial is authorized by this document.  Record model, firmware, version, device and baseline route.  Stop on unexpected gain, uncertain routing or incomplete cleanup.

- Compare attachment before and after native enablement with the same explicit LG mode, source and device.  Exclude the copier, experimental library and service restarts.  Record switch readback separately from device events and PCM state.  An open endpoint without parameters is distinct from a closed endpoint.  A missed device event remains a hypothesis.
- Start with playback stopped, headphones off ears and gain at minimum.  Verify separate low volumes on USB, speakers and eARC, mute, disconnect fallback and reconnect.  Never set a high volume automatically.
- Verify ordinary Off restores safe audio even after silence.  Check the original environment, no trial mapping or files, repeated Off, uninstall and shared ownership.  Manual repairs or a required reboot fail ordinary recovery.
