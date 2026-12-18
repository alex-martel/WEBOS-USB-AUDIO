# ALSA lifecycle

The latest hardware-validated C3 implementation is `786b192`.  It follows the packaged manual checkpoint `2e5d708` and the boot-generation checkpoint `4e5ca63`.  See the [hardware findings](findings.md).

## Explicit activation and startup

- The app selects stock Native LG when the endpoint advertises the full native playback tuple.  Conversion uses the reviewed firmware profile, one unambiguous playback endpoint, the isolated probe and explicit restart consent.  Preparation records ownership and stages a volatile inert link.  A verified paired restart precedes authorization and native enablement.
- Activation and startup send one targeted USB add after the gate is armed.  After the add, manual activation restores the starting Sound Out.  Startup uses the saved route when available.  A move back from an unwanted USB selection uses the existing mute and volume cap.  Manual activation and startup allow LG's routing changes during restart and verify ownership separately.  A different non-USB choice observed after the pre-rediscovery route is sampled takes priority.  USB selection leaves LG’s remembered level in place.  Volume protection applies to the fallback output while it is still selected.  A bounded observation window accommodates delayed USB auto-selection, subject to C3 validation.
- Startup consent is separate.  The existing pinned startup hook verifies a new private runtime generation, clean expired state, unchanged owner and app bundle, and the approved connected playback endpoint.  It can retry the service inspection up to three times before it requests any restart.  The restart itself is never replayed.  When the device is absent, the gate stays inactive.  LG's working non-USB output is retained.  If it still reports USB, the existing volume-safe handback uses the saved non-USB fallback.  Later insertion requires explicit Resume and fresh verification.
- The existing Sound Out watcher records changes for opted-in sessions and still handles natural unplug safety.  The PCM-open rule already handles armed reconnect.  Startup adds no permanent process, hook, recurring check or dependency.

## Ownership and recovery

`/var/lib/webosbrew/usb-audio-alsa` contains the pinned scripts, ownership record and optional startup consent and route.  The private `/tmp/ua-alsa` directory holds the stable lock and generation across Off and discards the per-session override and gate.  Startup requires both a different managed generation and a coherent expired session.  A missing token in a retained recovery directory, foreign link or mount, or still-enabled native switch blocks expiry.

The transaction records restart intent before requesting the job and completion after verifying both service invocations.  An uncertain restart keeps recovery state.  Explicit Off disarms, preserves deliberate non-USB output, hands back from USB safely, cleans only owned state and clears startup consent.  It requests a checked restoration restart only when the current invocation may retain the old setup and the previous restart is known.  Updates require Off.  External removal or older app files leave the pinned recovery path available.  On a new verified generation, the hook clears expired owned state after a confirmed uninstall even when startup consent is present.  A missing or changed package prevents conversion from resuming.  See the [owner commands](../../alsa/README.md).

## Owner-run startup validation

After independent review, record the package commit, firmware, ALSA version, runtime generation, both invocation IDs and actual audibility.  Distinguish the system's own startup from an app-requested restart.  Use low gains.

| Scenario | Acceptance |
| --- | --- |
| Manual activation from eARC or another non-USB route | The gate arms before the targeted add.  The starting route remains selected.  USB is selectable immediately and plays when chosen.  Verify both muted and unmuted starts. |
| Startup from eARC | The one checked restart and targeted add leave working eARC selected, and USB is selectable without physical replug. |
| Startup from USB | The approved device becomes selectable and plays on the restored USB route.  If it fails, record the route, gate, boot log, both invocations and PCM state before changing the route. |
| USB absent | Non-USB fallback works, the gate stays inactive and no restart is requested.  Insert the approved device and explicitly resume.  Natural reconnect after arming needs no service restart or synthetic event. |
| Controls and recovery | Check standby and repeated same-generation calls make no restart request, two real reboots change the generation despite identical kernel IDs, unknown and native-capable endpoints trigger zero compatibility restarts, and Off restores stock audio.  Open the app during startup and verify it shows work in progress until the existing status refresh reports Armed.  Then verify an abandoned transaction reports Recovery needed.  Review any uncertain restart before attempting recovery. |

## Frozen architecture review

Scope is the complete draft against fork `main` at `7031eb264f551ac27ec0c897230387013f1cf430`, using the hardware checkpoint `786b192f88c9583a16fb01626200dece58e2fc9f`.  Recommendations below are proposals.  This review changes no runtime, package or tests.

### Safeguards to retain

- **Narrow ALSA dispatch.** Keep device-zero playback conversion at PCM-open time, raw capture and unrelated PCM behavior, and live card/driver and invocation matching.  Preserve the native-format bypass and a process-local probe of the actual generated plug.  They protect against rewriting already-working Native LG and claiming conversion based on descriptors alone.  The card/vendor/product used for startup consent identifies a compatibility class.  Another device with the same runtime card ID and driver can match within the authorized invocation.
- **Configuration and native ownership.** Keep no-clobber link publication, atomic gate replacement, private runtime, an exact ownership record and a lock shared by the transactions.  Keep safe identification and verification of partial and propagated profile mounts, and leave foreign configs, mounts and owners alone.  Preserve stock fallback routing and cap the final fallback rather than the intermediate output or USB.
- **Consent and recovery.** Keep separate startup consent, audiod/audiooutputd invocation verification, durable restart intent before asking systemd, and fail-closed treatment of uncertain restarts.  Disarming protects subsequent opens.  A restart is still needed where the current process may have cached the overlay or retained an open PCM.  Keep the managed tmpfs generation plus independent expired-state checks.  The stock kernel boot ID repeated across actual C3 reboots.
- **Recovery after removal.** Keep a self-contained recovery path outside the shared state that older scripts may delete.  Resume needs a compatible, present app and an approved live endpoint.  Cleanup of an owned expired session should not need either.  Keep Off before app-initiated update.

### Simplifications and portability

| Area | Assessment and proposed change |
| --- | --- |
| ALSA fingerprints | The four hashes are the only production-supported profile.  They cover the master, stock system config and PulseAudio includes, including merge order.  The private probe injects the rule in a different top-level context, so success cannot establish daemon load order or equivalent raw/capture behavior in an unknown tree.  Keep the reviewed profile until a read-only check of the effective config verifies the exact injection point and PCM argument/default semantics with the daemon's libasound.  Then accept reviewed compatible schemas, using hashes as a profile shortcut.  Avoid a shell parser for arbitrary ALSA config.  Delete the unused production master-only profile branch if there is no supported caller. |
| Services and loader environment | Verify the running executables, actual mapped libasound matching the isolated probe, config visibility from the daemon, HOME/XDG and ALSA overrides, invocation identity, and the allowed effective restart scope.  Exact cmdline duplication, systemd's rendered ExecStart text format, fixed fragment directories and a byte-for-byte BSP search path are implementation assumptions.  A verified trusted library search path can vary.  Derive loader and libasound identity from the running process.  Allow a different stock preload only once its role is reviewed.  Continue rejecting unknown loader injection, service overrides or an unverified restart scope.  A fragment directory alone says little about the effects of restarting the unit. |
| Restart readiness | Activation checks full service state before and after the probe and repeats scope/config before publishing.  Off repeats full checks around the rate-limit sleep.  Share one read-only readiness step and one final pre-restart validation per transaction, with short invocation/ownership checks at publication, authorization and discovery.  Try inexpensive service identities while waiting, then verify the successful live runtime once.  Keep bounded readiness and a single restart request.  The current Node clock and systemd interval parsing estimate a wait from active age.  They cannot prove start-limit budget.  Replace that gate only when tests show a simpler bounded readiness check covers cold-boot and rate-limit behavior. |
| Recovery package and peer sharing | Keep a versioned recovery payload tied to its record.  Full-file equality for the shared script, TiviBro and package copies excludes safe edits too, and does not cover the whole payload consistently.  Use an explicit recovery protocol version across peers only once both sides honor it.  Keep rejecting unknown older peers during activation until then.  With boot consent, current resume can stop at the missing-app check before clearing an expired owned link after external uninstall.  Use the existing confirmed-uninstall predicate and separate cleanup from permission to resume.  Keep the normal standalone release script usable for stock backends and document ALSA as package-only, or release a signed complete ALSA bundle.  Current standalone release assets omit both ALSA scripts. |
| State and diagnostics | Keep one durable owned transaction and a separate optional startup intent carrying the device class and last route.  Keep the volatile gate and enough identity to distinguish a live session from one expired after reboot.  Derive Armed from successful completion and both live invocations.  Consolidate overlapping legacy dispatch, pinned-copy verification and preflight, but retain the distinction between restart requested, verified, and ambiguous, plus a same-boot waiting state that has sent no restart.  Retire historical record formats and fixed-format trial flags from the packaged path after deciding recovery support for earlier builds.  Move developer convenience flags to checkout tooling.  Preserve real libasound, restart interruption, alias cleanup, old-package recovery, and packaged UI coverage.  Share duplicate shell fixtures where the test boundary is the same. |

Currently, conversion still depends on the reviewed C3 stock config and loader environment, a systemprofile-based native switch, the expected glibc tools and process visibility, a root-service config location under `/home/root`, private tmpfs, the known paired systemd services, and an unambiguous USB playback device zero.  The native request assumed by the probe is MMAP_INTERLEAVED S16_LE stereo at 48 kHz.  A different webOS release, service pair, or native PCM request needs evidence for the affected capabilities.  Hardware validation applies to the owner's C3 and A7P.  No product-name whitelist is needed.

### Remaining timing and transaction risks

- The hook is asynchronous.  Startup retries read-only service inspection three times.  Each systemd command has a five-second timeout, and restart verification can make five attempts.  These are per-command and per-loop bounds rather than a single transaction deadline.  Boot storage, USB enumeration, systemprofile and route readiness can still arrive late.  Keep explicit Resume for an absent device and avoid automatic restart replay.
- One initial targeted USB add after arming was needed to make the attached endpoint selectable on this C3.  Keep it for that activation path.  The four route observations can miss a late LG auto-selection and cannot distinguish a user choice made before the route snapshot.  Use the existing Sound Out subscription for a bounded one-shot transition only if it can provide a reliable completion signal.  Keep physical reconnect native and avoid a new watcher or repeating rediscovery.
- Endpoint or output selection can change between verification and use.  The app lock cannot serialize LG, systemd, physical hotplug, or older packages.  A master-volume call can race another LG route change even after the final-route check.  An invocation change makes later opens fall back to raw while an existing PCM may remain open.  Preserve recovery and avoid claiming atomic behavior across those interfaces.

### Minimal final design

Use a single app lifecycle around the existing native owner, profile, routing, updater and watcher helpers.  Manual On and consented boot/Resume share one activation and working-status path.  A reviewed capability profile and isolated playback probe authorize one owned, initially inert ALSA overlay.  Publish it, request one checked restart, then verify the new invocations before arming and enabling native USB.  Refresh the attached endpoint once where required.  LG handles normal playback, volume and physical hotplug.

Use one inverse restoration transaction and a self-contained pinned recovery copy.  Reconcile expired state separately from resuming.  Keep one durable journal, startup intent, and a volatile generation, lock and gate.  On-demand status distinguishes working, armed, waiting, stale and recovery needed.  Add no long-running process, recurring check or new startup hook.

### Size at the validated implementation

Physical source lines in the files changed against `main`.  Packaged production includes both ALSA scripts, the entry point, build changes and app assets including translations.  Tests include fixtures and fakes.  This review's documentation is excluded.

| Category | Main | `786b192` | Added | Removed | Net |
| --- | ---: | ---: | ---: | ---: | ---: |
| Packaged production | 4,188 | 6,091 | 2,003 | 100 | +1,903 |
| Tests and fixtures | 1,864 | 4,014 | 2,159 | 9 | +2,150 |
| Documentation | 854 | 1,024 | 175 | 5 | +170 |
| CI and tooling | 115 | 137 | 23 | 1 | +22 |

The two new ALSA scripts account for 1,355 production lines.  The overall implementation adds 4,360 lines and removes 115.  Review the two shell modules and shared guards before trimming the user interface or deleting safety coverage.
