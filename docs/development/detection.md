# Read-only compatibility detection contract

[compat.js](../../compat.js) exports one ES5 function, `detect(snapshot)`.  It evaluates supplied data in memory.  It has no file, service or network access.  Neither the upstream status command nor the app calls it.  Run `node tests/check-compat.js` for [mock snapshots and expected results](../../tests/check-compat.js).

## Offline collection

[compat-snapshot.js](../../compat-snapshot.js) exports `collect(root, systemInfo)`.  Pass an explicit trusted fake TV root, such as the test harness's UA_ROOT, and a mocked getSystemInfo reply.  Use a stationary, trusted capture.  The filesystem adapter rejects aliases of / and checks canonical paths and file types for reads, listings and ELF inspection.  Concurrent path replacement is outside this guarantee.  The collector never calls Luna.  It reads webOS and firmware from the fake /var/run/nyx/os_info.json and accepts modelName only from a successful reply.  Missing identity fields stay unknown.

The collector samples /proc/asound/cards twice.  With one USB card it checks the card ID and enumerates stream files on each pass.  It reads stream0 only for a single matching device.  Changed samples or read errors discard the ALSA data.  Two equal samples cannot rule out unplug and replacement between reads.  Running status changes may also invalidate a sample.  No automatic retry occurs.

Call `detect(collect(root, systemInfo))` to inspect the device classification.  The collector supplies no ABI, LG playback request, loader, ALSA symbol, plug, preload or library verification.  Consequently the overall reason remains abiUnknown even for a conversion candidate.  Inspect the device field for specific ALSA findings.  Run `node tests/check-compat-snapshot.js` for the [collection tests](../../tests/check-compat-snapshot.js).

## Offline ELF inspection

The [development host inspector](../../scripts/firmware-audit/audio-elf.js) takes three trusted local file paths.  Use a host objdump that understands little-endian ARM ELF and GNU symbol versions.  The C3 sample check used Apple's LLVM objdump.  Run as an ordinary user with private files kept out of CI.

```sh
node scripts/firmware-audit/audio-elf.js "$AUDIOOUTPUTD" "$LIBUMI" "$LIBASOUND"
node tests/check-audio-elf.js
```

The inspector reads ELF headers and runs objdump with fixed arguments.  It never executes or loads the inspected objects.  Exit 0 means all static checks matched, 1 means a mismatch or inspection error, and 2 means incorrect arguments.  The [synthetic tests](../../tests/check-audio-elf.js) require no TV files.

- The header profile checks ELF32 little-endian ARM, EABI5 soft float, dynamic objects with executable load segments and the sampled service interpreter.  A different loader or executable layout needs review.  These checks cannot establish CPU instruction support, ELF integrity or loader availability.
- The dependency check links the service's declared libumi dependency and libumi's declared libasound dependency to the supplied SONAMEs.  The symbol check compares undefined ALSA_0.9 functions in libumi to default global definitions in libasound.  Unrecognized objdump formats may produce a negative result.
- The plug entry point is evidence of conversion code.  The tool does not evaluate ALSA configuration, check the running service's environment, establish the requested PCM tuple or verify a compatibility library.  It cannot prove that a service used those files or that playback succeeded.

The inspector is outside the TV package and grants no additional root permissions.

## Combined offline report

Run the [report tool](../../scripts/firmware-audit/compat-report.js) on a trusted private directory.  Use regular files from one capture with no symlinks to live paths.  Keep private inputs out of CI.  The tool does not contact a TV.

```sh
node scripts/firmware-audit/compat-report.js "$CAPTURE_DIRECTORY"
node tests/check-compat-report.js
```

| Relative input | Purpose |
|---|---|
| system-info.json | Successful getSystemInfo reply with modelName |
| var/run/nyx/os_info.json | Prefer core_os_release for the full build, fall back to webos_release |
| proc/asound/cards and proc/asound/cardN/{id,stream0,...} | Card identity and complete stream inventory |
| usr/sbin/audiooutputd, usr/lib/libumi.so.1.0.0, usr/lib/libasound.so.2.0.0 | Offline copies for the current ELF profile |

The filenames describe the capture layout.  They do not select a supported TV model.  Supply files from the same system.  The tool cannot authenticate or correlate their origin.  Two reads of a saved capture cannot verify live hotplug stability.

The JSON groups identity, elf and detection.  Missing files produce diagnostics.  Exit 0 means a report was produced, including when eligibility is false.  Exit 2 indicates invalid invocation or root.  The report uses the process ELF header profile for the ABI check and the versioned snd_pcm_open import and export for the symbol check.  A header mismatch blocks that ABI.  Read failures leave it unknown.  No model name or aggregate staticMatch flag can grant eligibility.

The combined tool leaves five checks unresolved even on a static match.  The dependency chain cannot establish safe service scope.  The format setter is diagnostic only.  A plug entry point cannot prove effective conversion.  Service environment preservation, runtime providers and the production library require separate verification.  The tool does not accept overrides for these checks.  See [report tests](../../tests/check-compat-report.js).

## Snapshot inputs

- `cards` contains the complete ALSA cards listing.  For a single USB card, `streams` must contain every stream for that card.  Each record has a numeric `card`, independent card `id`, numeric `device` and raw stream `text`.  Only one USB card with a single stream on device 0 is supported.  Discard incomplete or changing snapshots before evaluation.  Matching card numbers and IDs cannot prove a device stayed attached.
- `platform` has nonempty `model`, `firmware` and `webos` strings.  Each check requires literal true.  The checks are `abi` (compatible architecture and calling convention), `serviceScope` (verified audiooutputd target and isolation), `alsaSymbols` (required versioned symbols), `plug` (conversion available), `preload` (existing environment can be preserved) and `runtime` (target loader and libc satisfy the exact build’s dependencies and versioned imports).
- `library` is verified, missing, invalid or unknown.  Verified means an independent integrity and ABI check passed.  No such verifier or production library ships here.  Platform checks and library status are mocked inputs.  Future collectors must establish them independently and never trust user-provided values.

## Decision

Evaluate complete playback alternate settings individually.  Ignore capture and running-status fields.  Use S16_LE stereo at 48000 Hz as the C3 reference for recommendations.  Any S16_LE playback setting excludes conversion.  Report nativeSupported only when the full reference tuple matches.  Otherwise report s16Advertised without assuming native playback will work.  Only S24_3LE or S32_LE at the same rate and channel count qualify as candidates.  DSD cannot qualify.  Unknown formats, rate ranges, conflicting fields and incomplete settings block eligibility.  This comparison does not establish what another TV requests.  ALSA plug may convert rate or channels as well as format.  The detector never requires a hardware mixer.

A successful mock evaluation returns this object.

```json
{
  "platform": "prototypeOnly",
  "device": "conversionCandidate",
  "recommended": true,
  "eligible": true,
  "trial": "experimental",
  "reason": null,
  "blockers": [],
  "enabled": false,
  "active": null,
  "redirected": null
}
```

- `platform` is `prototypeOnly` only for the exact [C3 prototype environment](findings.md) after positive platform checks.  This label describes prior platform evidence only.  It gives no guarantee for a new device or build.  Other identified platforms passing technical checks are untested.  Both labels have identical eligibility rules.  The B6 report alone cannot supply those checks.
- `device` reports the tuple assessment even when other checks fail.  Synthetic DAC rates illustrate the algorithm and are not measurements from the B6.
- `recommended` describes the device alone.  A missing library can block an otherwise useful recommendation.  Never treat this value as consent.
- `eligible` means the snapshot passed all gates.  The trial classification is experimental for every eligible snapshot, including the C3, and null otherwise.  A fresh, explicit experimental opt-in and independent recovery evidence would still be required.  No current implementation is hardware validated.  `enabled` is the default user preference, always false here.  `active` (library loaded) and `redirected` (actual playback request converted) are unobserved, always null.  Neither Sound Out nor RUNNING proves redirection.
- `blockers` lists all failed or unknown gates in the order below.  `reason` is the first blocker or null when the list is empty.  These are internal codes for future localization.  No UI text changes in this milestone.

| Reason | Meaning |
|---|---|
| Platform check name plus Unknown or Unsupported | Missing evidence or a failed technical check, respectively |
| platformUnknown | Incomplete model, firmware or OS identity |
| snapshotChanged, snapshotUnreadable | ALSA samples differed or a required read failed |
| cardsUnknown, noUsbDevice, multipleUsbCards | Unusable card list, no USB card or ambiguous selection |
| streamsUnknown, multipleStreams | Missing or ambiguous stream inventory |
| identityMismatch, deviceUnsupported | Card number or ID changed, or device 0 cannot be established |
| noPlayback, capabilitiesUnknown | Capture only, or unusable capability data |
| nativeSupported | S16_LE stereo at 48000 Hz is advertised |
| s16Advertised | Other S16_LE playback settings exclude this device from the trial |
| noSupportedTuple | No supported conversion target |
| libraryMissing, libraryInvalid, libraryUnknown | Absent, rejected or unverified library |

## First trials on unfamiliar setups

Use technical evidence for each check, including the target service scope.  A model or firmware allowlist would prevent first trials.  A previous success also cannot override a failed check.  An eligible, untested platform should display an experimental warning and offer a voluntary manual trial only once recovery has been validated.  The platform label says nothing about prior success with a specific DAC.

A trial that produces no sound must allow recovery without relying on the compatibility library.  Before offering trials, demonstrate rollback after a failed load or service crash, preserve the original audio path and prevent repeated activation.  Keep reports optional and user-initiated.  Record model, firmware, USB device, negotiated format and outcome, including failures.  No automatic uploads.

Runtime collection, UI integration, activation, initialization recovery and volume management remain outside this contract.  See the [roadmap](roadmap.md).
