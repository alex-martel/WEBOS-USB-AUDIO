# Native USB audio on webOS 26

The original upstream audit covers `3179c07`.  The owner tested the original C3 prototype.  We later inspected the C3 read-only with the prototype absent.  The B6 evidence comes from a separate user report.  Local checks used static analysis, isolated Linux builds and fake TVs.  See the [roadmap](roadmap.md) for approval gates and rollback.

## Owner’s C3 hardware observations

The rooted OLED65C3PUA ran firmware 43.21.96, webOS 26 (11.2.0-3711), with Homebrew Channel, an LG SC9S over HDMI eARC and a SteelSeries Arctis Nova 7P wireless USB dongle.

1. **Selection and initialization.**  With `audioRenderer.enableUsbSoundOutput=true` and `soundOutput=usb_speaker`, USB playback initially stayed closed.  After the override, an audiod restart, dongle reconnection and manual USB selection together led to audiooutputd opening the endpoint.  Recorded starts were 3.052825 seconds for audiod and 3.123727 for systemprofile.  The sequence changed several variables at once.
2. **Format negotiation.**  The A7P playback endpoint, device 0, advertised only packed S24_3LE, stereo at 48000 Hz.  Before interception it stayed OPEN without negotiated hardware parameters.  A prior speaker-test using plughw, S16_LE input, stereo and 48000 Hz succeeded.  This demonstrates a working driver and conversion path for this device.
3. **Working experiment.**  A temporary drop-in at `/run/systemd/system/audiooutputd.service.d/90-usb-plug.conf` scoped the preload to audiooutputd.  It kept `/usr/lib/libsystrim.so.3` first and appended `/tmp/lg-usb-plug.so`.  After service restarts, playback reached RUNNING with MMAP_INTERLEAVED, S24_3LE, STD, two channels, 48000 Hz, period 1024 and buffer 16384 frames.  No forwarding daemon or LG binary edits were needed.  The original service uses Type=simple, OOMScoreAdjust=-500, ExecStart=/usr/sbin/audiooutputd and Restart=on-failure.
4. **Usability.**  Remote volume, mute/unmute, both directions between USB and eARC, unplug/replug and acceptable sound after adjustment were reported working.  These checks did not establish independent volume memory or safe fallback levels.

### Native volume

The hardware range is 0 to 77, corresponding to -77 to 0 dB.  Mixer attenuation alone does not determine sound pressure at the ear.

| TV | Mixer | Attenuation |
|---:|---:|---:|
| 10 | 8 | -69 dB |
| 20 | 15 | -62 dB |
| 30 | 23 | -54 dB |
| 40 | 31 | -46 dB |
| 61 | 47 | -30 dB |

These samples fit a rounded linear mapping to raw mixer values.  The owner found roughly 60 to 75 usable.  Retain LG's mapping.  Around 75 with the physical wheel turned down is a possible personal setting only after the [volume checks](roadmap.md#volume-and-routing-checks).  Never apply it as a default.

## Independent user report from the B6

According to the supplied summary of [upstream issue #4](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4), another user tested a Topping D10s USB DAC on a 2026 LG OLED65B6EUA running webOS 26 on the Mars audio platform.  The DAC advertises S32_LE and DSD_U32_BE and lacks S16_LE and a hardware volume mixer.  The user reported that audiooutputd opened the USB PCM endpoint, but hardware parameters remained at “no setup”.  Direct ALSA playback in S32_LE succeeded.

The B6 and C3 both reached an open endpoint without negotiated parameters on devices lacking S16_LE.  This supports investigating a common PCM format mismatch across LG generations.  The B6 report does not establish which format LG requested or whether plug conversion would work there.  No audiod restart was reported.  The C3's earlier closed endpoint remains a separate observation whose scope is unknown.

## Independent offline checks of the C3 artifacts

The private archives were read locally without running TV code.  These findings apply to the supplied samples.

- audiod contains TVManager names for `getSupportUsbSoundOutput`, `_setProfileAudioRenderer`, `systemProfileEvent`, `systemProfileEventWithJson` and `executeSystemProfileSettingFromQueue`, USB profile parsing messages and an audioRenderer subscription request.  Their presence cannot establish when callbacks ran.
- The libumi dynamic symbols include umiTVAudioCapture's `playbackPreCondition`, `setHWParams`, `setSWParams`, `setPlaybackDevice` and `resamplingThread`.  Thumb disassembly shows a three-byte append at 0x3310e referencing the string `hw:` at 0x6b5ec, then a playback open at 0x332c4.  At 0x327b8 the third argument is set to 2 (S16_LE) before the format call at 0x327be.  Direct hardware access with this format is incompatible with the reported endpoint.  ALSA plug conversion lets LG keep its 16-bit samples.
- The supplied audiooutputd is ARM ELF32 little-endian EABI5, flags 0x05000200 (soft-float calling convention), interpreter `/usr/lib/ld-linux.so.3`.  The 4092-byte reference library is ARM ELF32 EABI5.  Its dynamic export `snd_pcm_open@@ALSA_0.9` matches libumi's version requirement.  Imports include dlsym, open, read, write and close.  This is consistent with the source.  The owner recovered the [historical build command and linker map](historical-build.md).  Two isolated Linux builds using the Swift 6.2.1 toolchain matched the reference byte for byte.  No new playback tests were performed.
- Source review of `lg-usb-plug.c` shows next-symbol lookup per call.  Only playback on `hw:A7P,0`, `hw:CARD=A7P,DEV=0` or a numeric card with device 0 and matching proc ID redirects to `plughw:CARD=A7P,DEV=0`.  Other calls pass through.  Missing symbol resolution returns -38.  A failed redirected open returns its error directly.
- Production concerns include handwritten ABI declarations and constants, a fixed proc path, card identity changing during hotplug and an unbounded predictable log in shared /tmp that follows symlinks.  Drop that log.  Never load a replaceable library from a shared writable location.  Check symbol versions, dependencies and fallback behavior before any trial.

### Static dependency check

The [offline inspector](detection.md#offline-elf-inspection) matched all three C3 samples.  The service declares libumi.so.1, which declares libasound.so.2.  Both SONAMEs match.  The ALSA_0.9 imports for snd_pcm_open and snd_pcm_hw_params_set_format have matching exports, and libasound exports _snd_pcm_plug_open.  Separate manual inspection of the archived alsa.conf found a pcm.plughw definition using a plug over an hw slave.  These observations are specific to the supplied files.  The read-only inspection below checked the loaded paths separately.

### C3 read-only runtime baseline

The running TV identified itself as OLED65C3PUA, firmware 43.21.96.  The version file reports webos_release 11.2.0, webos_build_id 3711 and core_os_release 11.2.0-3711.  The kernel reports aarch64, while the running audiooutputd executable is ELF32 ARM.  Evaluate the process ABI independently of the kernel architecture.

The process mapped /usr/lib/ld-linux.so.3, libumi.so.1.0.0, libasound.so.2.0.0 and libsystrim.so.3.0.0.  SHA-256 matched the local samples for the running executable, both audio libraries on disk, alsa.conf and asound.conf.  The environment retained LG's libsystrim.so.3 preload and BSP and license library paths.  There were no service drop-ins and no historical temporary shim, log or override.  These checks did not execute a conversion test.

Audiooutputd was running with zero reported restarts.  The effective policy was restart on failure after 100 ms with a burst limit of five starts in ten seconds.  FailureAction and StartLimitAction were both none.  A faulty preload could still leave audio unavailable after repeated failures.  Do not rely on the rate limit for recovery.  The observed active timestamps were 3.047988 s for audiooutputd, 3.052948 s for audiod and 3.123870 s for systemprofile.  These are service activation times, not callback traces.

At the initial check Sound Out was external_arc, USB output support was false and the USB audio driver was present.  ALSA listed only internal cards.  No USB playback state could be inferred from that sample.

After the owner plugged in the Arctis dongle, two identical ALSA samples showed card 2 (A7P), stream 0.  Playback interface 2 advertised only S24_3LE stereo at 48000 Hz.  Capture interface 1 advertised S16_LE mono at 48000 Hz.  The local collector and detector classified the playback stream as a conversion candidate.  The separate static ABI report was not supplied to the detector, so overall eligibility remained false.

Sound Out stayed external_arc, the USB profile flag stayed false and audiooutputd retained its PID with zero reported restarts.  Both status and hw_params for pcm0p/sub0 were closed.  This is an idle baseline with USB output disabled.  It does not reproduce a failure after USB selection.

### Combined offline replay

The [combined report](detection.md#combined-offline-report) used the three hash-matched C3 ELF samples, reconstructed model and build metadata and a synthetic A7P fixture.  The static profile matched and the device was a conversion candidate.  The original report required evidence of the LG implementation and request tuple.  The revised report instead checks serviceScopeUnknown, plugUnknown, preloadUnknown, runtimeUnknown and libraryUnknown on the same static profile.  These are limits of automatic verification.  The earlier hardware trial remains separate evidence.

## Startup and profile propagation

The owner recalls a false configuration value after the RAM mount in the original C3 experiment.  The source of that value and its timing relative to rescan are unresolved.  The later disabled baseline cannot answer this question.

In the profile path, usb-audio.sh checks for the mount, requests debug/rescan and discards the reply.  sp_wait queries systemprofile getProfiles immediately and after up to five one-second sleeps.  A valid audioRenderer object without an explicit true flag counts as off.  If enablement never reads back true, sp_on attempts to unmount and rescan.  The upstream test p26_not_taken simulates an ignored rescan.  It does not simulate an audiod subscriber.

The private audiod sample contains an audioRenderer subscription request and a diagnostic referring to its internal mSupportUsbSoundOutput value.  Neither proves delivery or a supported way to read that value.  The boot apply path skips setting the flag if it already reads true.  A missed downstream update could therefore coexist with successful app status.  No timestamped callback trace has confirmed this hypothesis.

| Evidence during an approved test | Interpretation |
|---|---|
| Mount present, systemprofile still false or missing the key | Investigate the override, rescan and readback first.  Record explicit false separately from missing data. |
| Profile true, audiod independently observed false | Investigate subscription delivery, parsing or cached state. |
| Profile true, audiod unknown, PCM closed | Inconclusive.  Verify native selection, active content and device presence before attributing a race. |
| PCM open with no parameters | Investigate negotiation separately.  A mount retry cannot establish PCM compatibility. |

### C3 audiod event ordering

Offline Thumb disassembly of the archived C3 audiod links the profile value to a device event decision.  The following virtual addresses are review landmarks for this binary only.  They must never be used for runtime detection or patching.

| Code path | Static observation |
|---|---|
| Subscription setup | loadModuleTVManager references the audioRenderer subscription JSON at 0x1bf760.  This establishes the request text, not successful registration or delivery. |
| Profile dispatch | eventKeyInfo calls systemProfileEvent at 0x202a12.  The handler checks the readiness byte at TVManager offset 0x50c at 0x266ff2.  The ready path calls systemProfileEventWithJson at 0x26703c.  The other path can append a systemProfileTask to a deque. |
| Queue processing | eventMixerStatus calls setAudiooutputdReadyStatus at 0x201316.  The setter stores the readiness byte at 0x22d17c and has calls to process configd then systemprofile queues at 0x22d24e and 0x22d26c.  The profile queue calls the same JSON handler at 0x22d01a. |
| Cached support | The JSON handler can call _setProfileAudioRenderer at 0x260750.  Its PC-relative key reference at 0x24d90a resolves to enableUsbSoundOutput.  The Boolean conversion at 0x24d936 receives the address of TVManager byte 0x354.  getSupportUsbSoundOutput reads that same byte at 0x2272a2. |
| Device processing | getAttachedAudioDeviceListEvent calls the getter at 0x1d9f92.  A zero result branches past the getAudioDeviceCallback call at 0x1d9fd8.  The profile setter has no observed direct call to that callback.  Indirect refresh or a later device event remains possible. |

**New hypothesis.**  An attached-device list could arrive while support is still false.  Processing a queued profile later could set support true without replaying the earlier device list.  This would explain why a fresh device event might help even when the profile notification was delivered.  The earlier restart, replug and selection were combined, so they cannot identify the effective step.  Neither boot timestamps nor static control flow establish the actual order.

**Discriminating observation for later review.**  Compare the same endpoint present before enablement with first attachment after confirmed profile readback.  Keep the native route, content and profile constant where possible.  Record any available timestamped profile parsing, readiness and device diagnostics.  Distinguish missing logs from negative evidence.  A transition from closed to open after replug alone supports an event-order explanation but cannot establish that the cached flag was false.  Replug also changes driver state.  Record an open endpoint with no parameters separately from playback success.  Do not infer that a service restart is required.

## Interpretation and open questions

The evidence supports a format mismatch once the device opens.  It does not explain the earlier closed endpoint.  Startup order, a missed notification, cached state or downstream propagation are hypotheses.  Service start times alone cannot establish readiness.  A restart has not been shown necessary or sufficient.

HDMI source audio, game streaming latency, sustained playback, other devices, automatic initialization, persistence, clean reboot and rollback remain unverified.  HDMI eARC output switching alone says nothing about HDMI input audio.

## Upstream repository audit at 3179c07

- The web app uses Homebrew Channel exec for root actions.  It has no dedicated daemon.  `webos-app/build.sh` stages app sources, shell and ES5 helpers, checksum-verified dependencies and release text, then packages an IPK and generates a manifest.  `update.js` verifies signed releases.  A fork must review the upstream update destination before distributing builds.
- `usb-audio.sh` handles checks and ownership.  On webOS 22 to 25 it preserves configd's live list and cleans its saved override with `ua.js`.  On 26 it mounts a RAM profile copy, rescans and verifies the flag.  Neither check proves playback.  `hook_install` copies the script and helper under /var/lib/webosbrew/usb-audio and installs the asynchronous 50-usb-audio hook.  `cmd_apply` reapplies the shared switch.  TiviBro may refresh the copy.  Keep compatibility state separate from that contract.
- `device` selects the first USB card and checks pcm0p/sub0 for RUNNING.  Extend read-only diagnostics through `gather`, `status_json` and `report` first.  Distinguish selection, open, negotiated parameters and playback during known active content.  Silence or idle alone must never trigger a restart.
- [SECURITY.md](../../SECURITY.md) enumerates root actions and forbids service restarts.  Writing systemd drop-ins, manager reloads and injecting native code are outside that list.  [CONTRIBUTING.md](../../CONTRIBUTING.md) limits scope to enabling LG's feature.  Even a temporary service-specific preload changes this trust boundary.  Keep experiments separate until explicit policy review.  Existing Off cannot remove a preload.
- The fake TV covers profile mounts, configd cleanup, ownership, uninstall, updates, routing and watcher recovery under three shells.  It cannot validate ALSA negotiation, loader behavior or actual gain.  CI adds ShellCheck, syntax, translations, signing, packaging and browser screenshots.  Tag releases sign and publish assets.  Other workflows label reports and notify the site.  There is no native build or ABI test.
- The audited index contained 94 files, no ELF signatures, no tracked research paths and no apparent proprietary binary archives.  Local ignore rules cover research/.  This check covers that snapshot only.

### Regression baseline

A local disposable Podman container received only `git archive HEAD`, with no workspace mount.  Node 20 Alpine with Python 3, Dash and Bash passed all 70 cases per shell via `sh tests/run.sh busybox`, `sh tests/run.sh dash` and `sh tests/run.sh bash`.  This was a baseline run with a floating image tag.  Pin the image and dependencies for repeatable builds.

On macOS, ShellCheck across the CI targets, Dash parsing, translation checks and Node crypto signing tests passed.  With Node 22.21.1, TMPDIR=/private/tmp and loopback available, Dash and Bash each passed 68 of 70.  BSD stat lacks the expected `stat -c %u` behavior, so the runtime directory gets moved aside in `only_own_files`.  BSD sed rejects the fixture edit in `update_check_edited`.  Use Linux for the full suite.  The sandbox also blocks the fake release server and noncanonical temp paths affect app ownership checks.  No app packaging, TweetNaCl-specific verification or screenshot run was performed.

### Fork regression checks

Before the review, the four offline suites passed locally on macOS and in a network-disabled Linux Node 20 container.  They covered 53 detector scenarios, 18 collection scenarios, 31 ELF checks and 7 combined reports.  These results cover the host tools.  No production library or TV integration was tested.

## ARM32 toolchain probe

The [public build test](../../native/README.md) passed locally in a Linux ARM64 Podman container on Apple Silicon.  The observed versions were GCC 12.2.0, binutils 2.40, Debian armel cross libc 2.36, ALSA headers 1.2.8 and QEMU 7.2.  Two clean builds in different paths produced identical probe libraries.  The Debian ARM loader resolved the versioned test export under QEMU.  The ELF checker rejected the loader executable as a negative control.

The first dependency check expected only libc.so.6.  The protected probe also needs ld-linux.so.3 and imports __stack_chk_guard, __stack_chk_fail and __snprintf_chk at GLIBC_2.4.  The checker now verifies both dependencies and those imports.  The historical prototype disabled stack protection and cannot establish that these symbols resolve on the TV.  Neither the hosted GitHub Actions job nor a webOS runtime trial was run locally.

## Native playback decision tests

The earlier tuple-based version of the [C decision function](../../native/README.md#playback-eligibility) passed 61 checks in each of two clean ARM builds under QEMU.  The executables compared byte for byte.  Synthetic A7P and D10s profiles qualified with matching requests.  The native S16_LE fixture did not.  The tests also covered mixed alternate settings, numeric and named requests, capture, mismatched identity and malformed input.  No ALSA calls or TV tests were performed in this milestone.

The public snd_pcm_open declaration supplies a name, direction and mode alongside the output handle.  The requested PCM format, rate and channel count are absent.  The simplified design keeps the reference tuple in the offline recommendation only.  This avoids additional hooks for later negotiation.

The current C decision passed 48 routing checks twice in QEMU, including opt-in, uncertain identity, wrong device, capture and existing plughw names.  These replace the earlier native tuple tests.  The JavaScript suites retain the PCM fixtures.  The caller still has to prove endpoint identity and snapshot stability.  No actual routing or hardware trial took place.

## Simulated ALSA results

The [native harness](../../native/README.md#single-symbol-interposer-test) passed two clean ARM builds under QEMU.  Each ran 48 routing checks, 24 endpoint checks and 53 simulated PCM opens.  The hook files compared byte for byte.  The fixture hook exported only snd_pcm_open@@ALSA_0.9 and required dlsym@GLIBC_2.34.  The disabled build ignored synthetic consent.  A separate process without a next ALSA function returned -ENOSYS.

Tests covered a same-ID card replacement during sampling, concurrent calls, unchanged capture and other outputs, and provider errors after a handle was modified.  The hook called the provider exactly once per resolved request.  These are simulated open results.  The fake provider does not perform audio conversion, establish actual playback or exercise LG's preload order.  Device replacement between calls and after the last check remains a risk.

## Real ALSA conversion under QEMU

Debian ARM32 libasound 1.2.8 passed all 12 [virtual PCM cases](../../native/README.md#real-alsa-conversion-on-virtual-devices) in each of two clean builds.  Every case supplied 1024 interleaved stereo frames of S16_LE at 48000 Hz.  Both snd_pcm_writei and snd_pcm_mmap_writei produced the expected raw bytes with the fixture hook linked before libasound.

| Route | Verified output per case |
|---|---|
| Disabled, direct file PCM | 4096 bytes of unchanged S16_LE |
| Opted in, native S16_LE stays direct | 4096 bytes of unchanged S16_LE |
| Enabled, plug to S24_3LE | 6144 bytes with one low zero byte per sample |
| Enabled, plug to S32_LE | 8192 bytes with two low zero bytes per sample |

The signed test pattern included zero, both signs and the 16-bit limits.  The comparison checked channel order and exact length.  The configuration forced each target format.  The direct route was an unrestricted file sink, so the experiment did not reproduce the original hardware negotiation failure.  This test does not establish actual TV playback, D10s compatibility, latency, gain or fallback safety.

## Recovery simulation

The [offline model](recovery.md) used the observed C3 restart settings.  In the immediate-crash example a preload that remained effective for 500 ms exhausted five starts before stock recovery.  Consuming the trial before the first load prevented repeated trial starts in the model.  Four recent prior starts could still block a stock launch.  A hang or a failed PCM open could leave the process alive with the library mapped.

These are simulated outcomes.  No service was interrupted.  A one-use launch mechanism and recovery independent of the UI remain unverified.

## Upstream 1.1.1 review

The [maintainer confirmed the copier in 1.1.0](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4#issuecomment-7696898549) and [discussed a separate native contribution](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4#issuecomment-7701419864).  At upstream 750e340, cmd_on can choose Speakers + USB for devices without S16_LE.  That copier has its own playback path.  The proposed single ALSA hook concerns LG's native USB Sound Out.  Preserve the upstream default and block a native trial while copying or when copier state is unknown.

Upstream device() selects the first USB card and collects formats across playback settings.  Its channel and rate fields come from the first available entries.  DEV_S16 also defaults to true when format data is absent.  Reuse discovery and display, but never infer a complete tuple from these fields.  In the synthetic mixed fixture, S16_LE is available at 44100 Hz stereo and 48000 Hz mono.  The offline detector now excludes it even though S32_LE supports 48000 Hz stereo.  S16_LE in capture alone remains irrelevant.

The rebased upstream shell suite passed 109 cases each on BusyBox, dash and bash in isolated Linux.  After the mixed-device change the local checks passed 59 detector, 21 snapshot, 31 ELF and seven report cases plus the recovery model.  No TV trial took place.

## Target runtime review

Two clean ARM builds matched the [import inventory](../../native/tests/imports).  The fixture requires libc.so.6 and ld-linux.so.3.  The disabled build omits getenv and open.  The loader supplies the stack guard in the build environment.  The versioned weak reference is __cxa_finalize.  Three unversioned weak toolchain references may remain unresolved.

Compared all 25 versioned fixture references with imports from the private C3 ELF samples.  Twenty also appear in consumers, including dlsym@GLIBC_2.34 in the matching libasound.  Five have no matching consumer in this sample.  These are fstat and fstatat at GLIBC_2.33, plus openat, readdir and strsep at GLIBC_2.4.  Absence from a consumer says nothing about provider availability.

Neither original archive contains the actual loader or libc provider.  The later live inspection below supplied that missing evidence.

### C3 provider comparison

Read-only SSH inspection of the OLED65C3PUA on 43.21.96, webOS 11.2.0-3711, matched each provider path and inode to the running audiooutputd process's maps.  The host inspected streamed bytes with objdump -p -T and checked ELF headers without saving or executing the libraries.  The providers and existing preload were little-endian ELF32 ARM with flags 0x05000200.  Both dependency names matched their SONAMEs.  libc itself needs ld-linux.so.3.

| Provider | Comparison with the fixture inventory |
|---|---|
| libc.so.6 | 24 matching versioned exports, including dlsym at GLIBC_2.34, fstat and fstatat at GLIBC_2.33, and openat, readdir and strsep at GLIBC_2.4 |
| ld-linux.so.3 | One matching four-byte data object, __stack_chk_guard at GLIBC_2.4 |
| libsystrim.so.3 | The existing preload resolved to libsystrim.so.3.0.0.  No observed export overlapped the inventory or snd_pcm_open. |

For each versioned reference the comparison required a defined global or weak dynamic export of the expected name, version and kind.  memchr is an indirect function.  The 25 matches include the weak __cxa_finalize reference.  The three optional unversioned weak names were absent from these three providers.  The disabled build's versioned imports are a subset.

This resolves the static provider question for the current inventory on this firmware.  No hook ran.  Runtime binding order, indirect function resolution, loading and actual playback remain untested.  Keep the automatic report at runtimeUnknown until it can independently verify the current target and artifact.  Do not use the model as an allowlist.

### C3 recovery inspection

The running systemd 255.13 service was active with zero reported automatic restarts, Type=simple, Restart=on-failure, RestartMode=normal, a 100 ms delay and five starts per ten seconds.  No drop-ins, watchdog interval, OnFailure units, reload support or special failure or start-limit actions were configured.  The process environment had only /usr/lib/libsystrim.so.3 in LD_PRELOAD.  These observations describe configuration at inspection time.  No failure was induced.  See the [recovery decision](recovery.md#production-recovery-decision).

## Bounded fallback under QEMU

The [six isolated recovery cases](recovery.md#isolated-launch-experiment) passed in both clean ARM builds.  The test shell ran a single baseline probe after a loader failure, a hung child and a successful exit with no hook symbol.  It also checked cancellation, refusal with one simulated start available and a failed baseline with no retry.  The requester had exited before the trial began.  No LG service, service manager, real start limit, running UI or hardware audio was involved.  A successful probe establishes only the test process state.

## Older ARM sysroot comparison

Offline experiment on Apple Silicon using the existing Bookworm image and GCC 12.2.0-14.  The compiler, ARMv7 soft-float options, source and hardening stayed the same.  Only the target headers, libraries and temporary test expectations changed.

| Unstripped output or import | Bookworm baseline | Bullseye comparison |
|---|---|---|
| Fixture hook | 12,636 bytes | 12,640 bytes |
| Disabled build | 12,460 bytes | 12,464 bytes |
| Symbol lookup | libc.so.6, dlsym@GLIBC_2.34 | libdl.so.2, dlsym@GLIBC_2.4 |
| File metadata | fstat and fstatat at GLIBC_2.33 | __fxstat and __fxstatat at GLIBC_2.4 |

To repeat, derive a disposable image from the [pinned toolchain](../../native/Containerfile).  Use signed Debian Bullseye main from the 20250601T000000Z snapshot.  Replace the target lib and include trees under /usr/arm-linux-gnueabi with libc6-armel-cross and libc6-dev-armel-cross 2.31-9cross4, linux-libc-dev-armel-cross 5.10.13-1cross4 and libgcc-s1-armel-cross 10.2.1-6cross1.  Replace /opt/alsa with armel libasound2 and libasound2-dev 1.2.4-1.1.  In the disposable test copy only, update the three import expectations above and add libdl.so.2 before libc for the hook and disabled variants.  Keep the probe expectations unchanged.

Two clean builds passed the ELF, hardening, routing, endpoint, simulated open, recovery and virtual PCM checks under QEMU with glibc 2.31 and ALSA 1.2.4.  The fixture hooks matched byte for byte.  The same older binaries passed the disabled and simulated open tests and all 12 virtual PCM cases using the Bookworm ARM loader, glibc 2.36 and ALSA 1.2.8 via its explicit library search path.

All versioned imports of the comparison hook request GLIBC_2.4.  The oldest runtime exercised was 2.31.  The C3 static comparison covered the Bookworm inventory.  The private archives do not establish that the target provides libdl.so.2 and the older stat interfaces.  Keep the current CI baseline until those dependencies can be checked on representative targets.  No LG runtime was executed.

### Offline firmware cross-check

Compared the Bullseye inventory with dynamic imports and dependency names in 16 distinct ELF files from the two private archives, deduplicated by SHA-256.  The samples reference 19 of the 25 versioned symbols at the requested versions.  None supplies libc.so.6, ld-linux.so.3 or libdl.so.2.  None lists libdl.so.2 as a direct dependency.  This cannot establish whether that library exists elsewhere on the TV.  The [upstream survey](../firmware-audit.md) records native USB features and drivers without a runtime export inventory.

The earlier [C3 provider inspection](#c3-provider-comparison) covers the 22 unchanged versioned imports, including openat, readdir and strsep absent from the sampled consumer imports.  It also showed a compatibility export of dlsym at GLIBC_2.4 in libc.  The older build still names libdl.so.2 as a required dependency.  A libc export alone cannot satisfy the requirement to locate that library.

The offline check left a question for live inspection.  Verify that the target loader can find a compatible libdl.so.2 and resolve dlsym at GLIBC_2.4, and check libc exports for __fxstat and __fxstatat at GLIBC_2.4.  Repeat the full inventory comparison on older native-capable firmware.  These are missing observations, not confirmed incompatibilities.

### C3 static check of the Bullseye inventory

Read-only inspection on firmware 43.21.96, webOS 11.2.0-3711, used the running audiooutputd process's filesystem view and streamed files into host objdump.  No target library was executed or retained.  The loader cache listed the 32-bit /lib/libdl.so.2 separately from the AArch64 copy.  The /lib link points to usr/lib.  No competing libdl.so.2 was found in the three LD_LIBRARY_PATH directories.  The ARM32 file has EABI5 soft-float flags, SONAME libdl.so.2 and a libc.so.6 dependency.

Of 25 versioned fixture references, 23 matched their expected libc exports, including __fxstat and __fxstatat at GLIBC_2.4.  The loader supplies the stack guard.  The remaining reference, dlsym at GLIBC_2.4, has a split provider arrangement.  The C3 libdl.so.2 defines the GLIBC_2.4 version and a placeholder.  The actual compatibility export is in libc.so.6 alongside the default GLIBC_2.34 export.  A direct export check against libdl alone would miss it.

All requested names and versions were observed across these files.  The unmodified service did not have libdl.so.2 mapped.  Static inspection cannot prove the target loader will bind this hook successfully.  Keep runtimeUnknown for automatic eligibility.  Retain Bookworm as the baseline pending older firmware evidence and separately approved dynamic validation.
