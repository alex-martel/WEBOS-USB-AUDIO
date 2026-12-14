# ARM32 build checks

This directory tests the Linux cross-toolchain, endpoint selection and a single PCM open hook under QEMU.  The probe exports only `ua_probe@@UA_TEST_1`.  It never opens an audio device.  Nothing here is installed on a TV or bundled in the app.  The source uses the repository's [MIT license](../LICENSE).

## Run locally

From the repository root, use Docker on Linux or a running Podman machine on Apple Silicon.  Choose one command.

```sh
sh native/run.sh
CONTAINER_ENGINE=podman sh native/run.sh
```

The first run downloads the build image and packages.  [run.sh](run.sh) builds the toolchain with an empty context and streams only the listed public files into a disposable container.  Compilation and testing run without networking, host mounts or elevated privileges.  The toolchain image stays cached locally as `localhost/ua-arm32:bookworm`.  The test binaries disappear with the container.

## What the checks establish

1. [Containerfile](Containerfile) pins the Debian Bookworm multi-architecture image by digest and uses the signed December 1, 2026 Debian snapshot.  Only snapshot expiry checking is disabled.  Package signatures are checked through the signed repository metadata.  The ARM soft-float cross compiler supplies target libc headers and libraries.  The armel ALSA development package is unpacked separately for its public headers.
2. [build.sh](build.sh) compiles for ARMv7-A EABI soft float.  The target follows the C3 audio process ABI even though its kernel is 64-bit.  The compiler checks the PCM open declaration against the ALSA headers.  The probe uses normal libc linkage, hidden visibility, stack protection, fortified formatting and a versioned export.  It has no dependency on a real PCM implementation.
3. [check-elf.sh](check-elf.sh) inspects the architecture, stack permissions, RELRO, immediate binding, stack guard, fortified call, dependencies and exported symbol.  It rejects unexpected loader paths and text relocations.  It checks separate export policies for the probe and the fixture hook.
4. [test.sh](test.sh) builds in two separate paths, loads each probe with the Debian ARM loader under QEMU and compares the binaries byte for byte.  It also verifies that the checker rejects the loader executable.  Reproducibility here means identical outputs with the same inputs and host architecture.

## Before shipping native code

A deployable library still needs a reviewed activation design, target symbol checks and independent recovery tests.  In particular, confirm the target exports the required stack guard and fortified libc symbols.  The Debian loader test cannot prove LG loader compatibility or safe recovery.  See the [roadmap](../docs/development/roadmap.md) and [historical build](../docs/development/historical-build.md).

## Playback eligibility

[eligibility.c](eligibility.c) exports a pure decision function for a separate test executable.  It has no filesystem, device, mixer or service access.  The [ARM tests](tests/eligibility.c) run twice under QEMU and compare both executables.

`ua_should_use_plughw` accepts the original ALSA name, direction and a [caller-supplied endpoint](eligibility.h).  All three flags default to false.  A positive conversion recommendation for this connection is required.  The caller must verify the sole stable USB playback endpoint and confirm the user enabled compatibility for that endpoint.  A global preference or a remembered card number alone is insufficient.  Clear the selection on identity changes or uncertainty.

Only playback on device 0 with an exact `hw:KEY,0` or `hw:CARD=KEY,DEV=0` name can qualify.  KEY must match the current card index or ID.  Capture, existing plughw names, ambiguous IDs and other endpoints pass through.  A positive result only recommends routing.  The function never opens a PCM or loads a library.

The [offline detector](../compat.js) owns format recommendations.  The native function needs no knowledge of LG's subsequent parameter requests.  ALSA would negotiate any required conversion.  This does not guarantee successful playback, bit transparency, latency or safe levels.

## Read-only endpoint confirmation

[endpoint.c](endpoint.c) receives a directory descriptor for a trusted ALSA tree.  It checks the selected card against the USB driver entry in cards, the independent card ID, stream0 and pcm0p.  Multiple USB cards, additional streams or playback devices, incomplete reads, unexpected IDs and lookup errors prevent routing.  Capture on the same card is allowed.  The cards and ID reads have fixed limits and require a final newline.

The reader checks the directory identity before and after sampling.  The [endpoint test](tests/endpoint.c) replaces a directory with another using the same number and ID midway through a read.  This catches a specific race.  Neither an ID nor a directory inode is a permanent physical device identifier.  A replacement between calls or after the final check is still possible.  A future activation design must invalidate stale consent.

## Single-symbol interposer test

[interposer.c](interposer.c) exports only `snd_pcm_open@@ALSA_0.9`.  It resolves the next function and forwards each call once.  A confirmed match uses the card ID in `plughw:CARD=ID,DEV=0`.  Uncertain matches keep the original name.  The handle pointer, stream and mode pass through.  The hook restores incoming errno before calling the provider and returns its result unchanged.  A failed redirected open is never retried against a possibly modified handle.  Missing symbol resolution returns -ENOSYS because no forwarding target exists.

The test executable links the hook before a fake ALSA provider.  There is no preload or service change.  Only the build with `UA_FIXTURE_ONLY` links [synthetic selection](tests/selection.c).  Its test variables supply a fixed fake device and a separate synthetic capability decision in the disposable container.  The ordinary build has no selection provider and stays disabled.  The harness checks that the test variables cannot enable it.  Neither binary is a deployment artifact.

## Real ALSA conversion on virtual devices

The [conversion test](tests/conversion.c) links the fixture hook before Debian's ARM32 libasound.  The container checks that the library and development package versions match.  Only the test executable links to libasound.  The hook still exports just snd_pcm_open.

[virtual.conf](tests/virtual.conf) defines a private ALSA configuration for each process.  The direct hw name writes raw data to a file over a null sink.  The plughw name uses the real ALSA plug plugin with an explicit target format and a separate file sink.  The test refuses to run with a visible /dev/snd, requires its local configuration and checks the PCM type before writing.  Use the container runner only.  The synthetic samples include full-scale values and must never be played on a physical output.

The S16_LE control stays direct even with consent.  Each build runs three target formats with opt-in off and on, using both ordinary and memory-mapped interleaved writes.  Each case compares every byte of 1024 stereo frames, checks for extra data and verifies that the other output file was never created.  The test fixes rate and channels at 48000 Hz stereo.  It measures format conversion only.  It cannot establish how a hardware driver selects formats or handles timing, unplug or volume.

## Loader checks

[check-elf.sh](check-elf.sh) compares the two ARM builds against [tests/imports](tests/imports).  Each row records the supplying SONAME and exact symbol version.  WEAK marks optional references.  The disabled variant lacks the two fixture imports getenv and open.  Review any change against target exports before updating this list.  [C3 evidence](../docs/development/findings.md#target-runtime-review) covers the current static imports only.  Live loading remains unverified.

[The one-use test](tests/recovery.sh) checks bounded fallback after a missing dependency, a timeout and an absent symbol.  It also checks cancellation, a simulated start limit and failure of the baseline probe.  Test logs stay in the disposable container.  See [recovery limits](../docs/development/recovery.md).

### Fixture filesystem

The runner uses a disposable 64 MiB tmpfs for builds and synthetic ALSA entries.  ARM32 stat and readdir can fail on large inode numbers or directory offsets on host overlay filesystems.  The first complete endpoint failed on a GitHub runner without tmpfs.  The exact failing syscall was not captured.  The reader still rejects any metadata error.  The fixture does not establish that a target kernel exposes compatible proc entries.
