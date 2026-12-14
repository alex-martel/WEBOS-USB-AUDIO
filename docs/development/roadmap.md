# Native USB compatibility plan

Start with the [C3 findings, B6 report and audit](findings.md).  This plan does not authorize TV access, root actions or deployment.

Use the [hardware trial checklist](hardware-checklist.md) for independent review before any hardware experiment.

## Current position

**Completed through bounded ARM fallback tests.  TV activation remains blocked.**  The original TV app and startup hook are unchanged.  There is no production activation path, TV integration or compatibility UI.

| Completed | Evidence |
|---|---|
| Upstream audit, C3 baseline and independent B6 report | [Findings and limitations](findings.md) |
| Two byte-identical Linux reproductions of the C3 prototype | [Historical recipe and ABI review](historical-build.md) |
| Device detector, fake TV collector, ELF inspector and combined report | [Detection contract and usage](detection.md) |
| Automated offline checks added to the CI workflow | [Local regression results](findings.md#fork-regression-checks) |
| ARM32 build, ELF checks and emulated loader test | [Native toolchain instructions](../../native/README.md) |
| C endpoint matching and opt-in checks | [Native decision tests](findings.md#native-playback-decision-tests) |
| Read-only endpoint checks and single-symbol hook under QEMU | [Simulated ALSA results](findings.md#simulated-alsa-results) |
| Byte-verified S16_LE, S24_3LE and S32_LE output | [Real ALSA conversion](findings.md#real-alsa-conversion-under-qemu) |
| C3 mapped loader, libc and preload export comparison | [25 versioned matches](findings.md#c3-provider-comparison) |
| Import inventory, trial requirements and bounded fallback tests | [Recovery review](recovery.md) |

Run the five offline checks from the repository root with Node 20.  For native changes also run `sh native/run.sh` with Docker or `CONTAINER_ENGINE=podman sh native/run.sh` with Podman.

```sh
node tests/check-compat.js
node tests/check-compat-snapshot.js
node tests/check-audio-elf.js
node tests/check-compat-report.js
node tests/check-recovery.js
```

## Decisions to preserve

- Keep native USB Audio independent.  Compatibility starts off and requires a deliberate choice.  Track eligibility, preference, library activation and actual redirection separately.
- Check the service ABI and scope.  Use complete advertised playback tuples for device recommendations.  Model and firmware history inform users.  A new setup can qualify for a voluntary trial once technical checks and recovery requirements pass.  Unknown technical evidence blocks changes.  Reports are optional.
- Recommend conversion for S24_3LE or S32_LE stereo at 48000 Hz when no playback setting advertises S16_LE.  Preserve other paths, including capture.  Keep LG's native volume and handle initialization as a separate investigation.
- Keep build and test inputs public and reproducible on Linux.  The private proof of concept is historical evidence.  Its output size and hardening flags do not constrain production.

## Portability and acceptable failure

A silent USB trial is an acceptable negative result if the ordinary Off action reliably restores the prior working route and safe levels.  Verify this with the app still usable, playback stopped and no manual service work.  With another owner, release this app's changes and respect the shared route.  A hung audio service, inherited high volume or a required reboot fails this acceptance test.  A silent endpoint alone must never trigger automatic recovery.

Use observed facilities instead of a model, release or kernel cutoff.  Upstream documents native output from webOS 22 and the separate copier from webOS 4 where supported.  Treat webOS 3 as unknown.  Check for native routing before investigating a hook.  Keep configd and systemprofile paths distinct.  A missing native path leaves upstream behavior untouched.  The current fixture's GLIBC_2.34 dependency is a build constraint.  Compare older provider sets before choosing a production sysroot.  Do not assume systemd 255 features or the C3's restart settings.

## Interception boundary

The C3 experiment used one public ALSA entry point.  Each additional hook adds a dependency on call order or implementation details that can vary across firmware.  Keep the initial design to at most `snd_pcm_open` in audiooutputd.  Let ALSA handle conversion.  Leave LG functions, parameter negotiation, sample I/O, volume and mute untouched.

Device capabilities describe what the endpoint accepts.  They cannot establish what LG will request after opening it.  Require a current conversion recommendation and explicit experimental opt-in for the same connection.  Match the exact confirmed USB playback endpoint and leave negotiation to plughw.  Forward unchanged if endpoint identity or consent is uncertain.  Do not add hooks to discover later parameters.  Test the eventual library's export table and pass-through behavior before any hardware trial.

## Scope after review of 5b1ae12

Keep the research baseline in the fork.  The upstream proposal should add one experimental option to LG native output.  Reuse existing controls, status, translations and ownership.  Preserve the default copier choice.  Keep the snapshot collector, firmware inspection, combined reports and recovery simulations outside the TV package.  Retain the build and regression tests.  Pause new recovery models until a concrete design needs testing.

## Outstanding work

1. **Keep activation minimal.**  The fork approved [controlled activation and restoration](recovery.md#production-recovery-decision) for design only.  Reuse one cleanup path for disable, Off, uninstall and failed activation.  Resolve LG's repeated loading risk and obtain upstream security acceptance before integration.  No deployment or restart is authorized.
2. **Separate initialization from conversion.**  After separate approval, compare attachment before and after confirmed native enablement without a shim or service restart.  If the first run stays closed, observe replug alone.  Use the [profile checkpoints](findings.md#startup-and-profile-propagation) and [hardware checklist](hardware-checklist.md).  Do not build a workaround from the C3 hypothesis alone.
3. **Check portability offline.**  The [Bullseye comparison](findings.md#older-arm-sysroot-comparison) passed on two Debian runtimes with hardening intact.  The [C3 static check](findings.md#c3-static-check-of-the-bullseye-inventory) found both stat exports and the split libdl/libc compatibility symbols.  Keep Bookworm as the baseline pending older firmware evidence and separately approved dynamic verification.  Recheck the exact artifact and LG preload on each target.  Static matches do not establish dynamic loading.
4. **Reuse upstream detection.**  Use check_all and device for prerequisites and discovery.  Reject ambiguous cards.  Use one parser for complete playback tuples because upstream aggregates formats separately from rates and channels.  For the initial trial exclude any advertised playback S16_LE, including mixed devices.  The offline detector now enforces this exclusion.  Keep the upstream default and its copier fallback unchanged.
5. **Bound consent.**  Reuse Sound Out events where useful.  The watcher cannot establish physical continuity.  Address [replacement and stale consent](recovery.md#consent-and-hotplug) before enabling live routing.
6. **Review manual integration.**  Require a verified signed package, no runtime downloads and [complete cleanup](recovery.md#off-and-shared-ownership) on Off, upgrade and uninstall, including shared ownership.  Leave boot, native volume and mixer behavior alone.
7. **Validate before contribution.**  After approval test ordinary silence and rollback, independent volume, HDMI input, latency, hotplug and stability.  Record model, firmware, build and outcomes.  Update security disclosures, translations, changelog and user documentation.  Disclose AI assistance and exclude private material.

## Build environments

Use the pinned Linux container for public builds on Apple Silicon and GitHub Actions.  Reserve the separate Lima guest for private historical comparisons.  The cross compiler targets `arm-linux-gnueabi` (Debian armel).  Verify the ARM attributes, floating-point calling convention, loader, libc symbol versions and ALSA version requirements against the actual target before locking the toolchain.  Do not infer hard-float from CPU capabilities.

- Keep the container digest and Debian snapshot pinned when updating GCC, binutils, the libc sysroot and public ALSA headers.  Prefer a matching redistributable SDK when available.  A newer libc may introduce unavailable symbols.
- Disable broad host mounts.  Copy an allowlist of public sources into a clean guest.  Record package versions and hashes, compiler flags, version script, fixed source date, path mappings, locale and timezone.  Build without network after provisioning.
- Inspect ELF headers, attributes, imports, version tables, relocations, dependencies and stack permissions with target readelf and objdump.  Check the ALSA_0.9 export and how dlsym resolves on the target.  Compare SHA-256 from two clean builds in different paths.  Matching the historical prototype build byte for byte is a separate question.
- Run host tests and ARM user-mode emulation with synthetic libraries before requesting hardware time.  Add CI checks for reproducibility and ABI drift.  The local webos-audio guest has a working historical cross-compiler.  Debian armel supplies the initial sysroot.  Both the mock provider and Debian libasound run under QEMU.  Target runtime verification remains open.

## Production acceptance on Linux

Run public builds on Linux GitHub Actions runners using a pinned toolchain for the runner architecture.  Lima is a local convenience.  Use only distributable sources and synthetic fixtures.  Check the ARM ABI, symbol visibility and versions, dependencies, hardening and behavior.  Verify repeatability between clean builds with the same inputs.  Different toolchains and production hardening may change the bytes.  Never require the private C3 binary or its digest in CI.  Actual playback and volume safety still require separate approved hardware trials.

## Volume and routing checks

All rows remain pending on hardware.  Start with playback stopped, headset off the ears, wheel at minimum and each output at a distinct low verified level.  Record the displayed level, mute state and actual destination before and after each transition, including any temporary TV speaker fallback.  Check the soundbar's own indicator.  Use quiet content only after verifying settings.  Stop on any unexpected increase or uncertain route.

| Trial | Required result |
|---|---|
| Change only USB, then visit speakers and SC9S separately | Each retains its own prior level.  Neither inherits USB gain. |
| Change speakers and eARC separately, then return to USB | Only the selected output changed.  USB recalls its previous setting. |
| Unplug USB after starting from each fallback output | No transient or final level increase, including during watcher restoration. |
| Reconnect and manually reselect USB if needed | Prior USB level returns without changing either fallback level. |
| Mute and unmute before and after switches and hotplug | Native controls work with no surprise sound or gain jump. |

Repeat with progressively wider differences only after low-level checks pass.  Test the intended higher USB setting only with playback stopped and other outputs safely isolated.  Never use 75 as an initial test level.  If isolation cannot be verified, leave the high-level trial pending.  Accept native volume management only once all checks pass.

## Rollback for a future approved runtime trial

This contingency checklist cannot make a trial safe on its own.  The [activation requirements](recovery.md) remain unmet.

1. Before setup, record baseline Sound Out, safe levels, service state, environment, preload order and existing drop-ins.  Abort on any path collision or unknown configuration.  Verify a recovery route independent of audiooutputd.  Stage files only in root-controlled locations under /run or /tmp.
2. Stop playback and manually select the known-safe previous output.  If the experiment fails, stop attempts immediately.  Never let an on-failure policy repeatedly load a bad library.
3. Remove only the experiment's own runtime drop-in after verifying ownership and contents.  For the historical trial this was `/run/systemd/system/audiooutputd.service.d/90-usb-plug.conf`.  Removing a file does not unload a running library.  Prefer an approved normal reboot to clear runtime state.  No service restart is authorized by upstream policy.
4. If this trial alone enabled USB Audio, use its normal Off action before reboot to release its claim.  Respect other owners and stock settings.  Never delete shared hook files by hand.
5. Verify the temporary files and preload are gone, LG's environment matches baseline, services remain healthy and speaker and eARC audio, mute and levels work.  Check any remaining profile against stock and shared ownership.  Record failures and suspend further trials on any mismatch.
