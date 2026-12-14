# Manual activation and recovery review

**Decision: keep TV activation disabled.**  The existing [root policy](../../SECURITY.md) does not authorize service changes.  There is no proven mechanism to confine an experimental preload to one launch or restore audio independently.  The [offline model](../../tests/check-recovery.js) describes requirements for reviewing a future design.  It cannot operate a TV.

## Why a temporary drop-in is insufficient

On the [sampled C3](findings.md#c3-read-only-runtime-baseline), audiooutputd had a 100 ms restart delay and a five-start limit in ten seconds.  An override in RAM can affect every start while it remains effective.  A cleanup tool that runs after a crash has to race the next launch.

Assume instant failure, a fresh start budget and cleanup taking effect at 500 ms.  The modeled service manager starts the experimental process at 0, 100, 200, 300 and 400 ms.  At 500 ms it refuses another start.  The same problem can occur if the app disappears.  These are illustrative times.  Real launch latency, service state and policy vary.

## Requirements for a future trial

1. **Before changing anything**, require explicit manual consent, eligibility, policy approval, a healthy baseline, a stable selected endpoint, preserved environment, independent recovery, one-use launch capability and adequate service start budget.  Refuse unknown evidence.  Do not use a restart count alone as proof of available starts.
2. **Limit exposure to one process.**  The experimental choice must be consumed before the first fallible library load.  Any later launch must inherit the complete original environment and preload order, even if the first process fails before initialization or the UI exits.  A timer, library constructor or success callback is too late.  Do not introduce a boot dependency, change LG's restart policy or overwrite its units.
3. **Observe independently.**  A running service may have skipped a library.  A mapped library may never redirect a request.  A successful open may still be silent.  Keep these observations distinct.  Never change Sound Out or volume to probe health.
4. **Revoke consent** on Off, device change or uncertain identity.  A running process can retain the mapping after files disappear.  Report incomplete cleanup.  Leave silence to the user's Off action.
5. **Confirm recovery** through a healthy stock process, original environment, absence of trial files and mappings, and a user check of normal audio at safe levels.  Missing evidence means recovery is unverified.  Do not start another trial or reset LG's limits.  See the [rollback checklist](roadmap.md#rollback-for-a-future-approved-runtime-trial).

## What the simulation covers

Run `node tests/check-recovery.js`.  The model uses an in-memory list of starts, synthetic preload names and explicit observations.  Only synthetic cases supply positive approval and recovery evidence.  No systemd calls, clock waits, network access, file changes or process launches occur.

| Scenario | Model result |
|---|---|
| False, absent or non-boolean approval or safety check | No launch |
| Historical override still effective across rapid crashes | Repeated preload and rate limit |
| One-use launch followed by immediate or delayed failure | Next allowed start uses the original preload |
| Four prior starts still count despite a stale preflight result | Stock start can be denied |
| Library skipped, service loaded but idle, redirection observed | Separate outcomes |
| Hang, failed open, Off, app loss, device change or timeout | Recovery required, no app retry |
| Stock start with any missing recovery evidence | Recovery unverified |

The one-use guarantee and observations are inputs to the model.  No launcher, supervisor, timeout enforcement or verified recovery path exists yet.  The model stops at the first stock attempt and does not reproduce the complete systemd state machine.

## Isolated launch experiment

The [Linux fixture](../../native/tests/recovery.sh) runs as an unprivileged test inside a disposable container.  A short-lived requester leaves an empty directory as a ticket.  A separate shell consumes it with rmdir before launching any experimental program.  Only fixed QEMU test programs are available.  No library is preloaded.

| Condition | Expected observation |
|---|---|
| Required hook.so absent | Loader exits 127 before main |
| ARM program announces readiness and hangs | Test timeout ends the child after two seconds |
| ARM program sees no hook symbol | Reports absence despite exiting zero |
| One simulated start left | Ticket cancelled and neither program launched |
| Off cancels the unused ticket | Only the scheduled baseline probe runs |
| Baseline probe missing after a trial failure | Recovery pending after one attempt, no retry |

For each completed trial the shell runs the baseline probe once, even after exit zero.  The probe checks that the hook symbol is absent and the expected versioned probe works.  The test verifies the fault and exact launch sequence afterwards.  This exercises bounded fallback after a child ends.  It cannot detect a silent or unhealthy running audio service.  The absent symbol case simulates a skipped load.  The two-second timeout is for a synthetic process only.

## Production recovery decision

The [maintainer welcomed a clearly labelled experimental option](https://github.com/ohmybahgosh/WEBOS-USB-AUDIO/issues/4#issuecomment-7686144708) involving an audiooutputd restart.  The current security policy still forbids service changes.

**Approved for fork architecture only.**  Upstream must still accept a security policy change before integration.  Deployment and actual TV service restarts each require separate explicit approval.  The current root policy remains in force.

Use one manual option and one shared restoration path in the existing app.  Warn about a brief audio interruption before activation or deactivation.  Only audiooutputd is in scope.  Never restart audiod or trigger a restart from boot, silence, hotplug or an automatic retry.

| Action | Minimum necessary work |
|---|---|
| Enable explicitly | Check eligibility and the healthy stock baseline first.  If checks fail, leave everything untouched.  If already active for this connection, do nothing.  Otherwise apply the temporary change once, preserving LG's preload order, and verify activation after one controlled restart. |
| Activation fails after a change | Permit **one controlled restoration attempt**.  Undo only this attempt's changes.  If restoration fails or cannot be verified, report what remains and stop.  No retry, including through a second cleanup handler. |
| Disable, main Off or uninstall | Use the same restoration path.  If never activated or already fully removed, skip compatibility work and continue ordinary upstream cleanup.  No restart. |
| Silence with a healthy service | Let the user choose Off.  Silence alone never starts recovery. |

Restoration revokes consent and removes verified trial configuration before any restart.  If the stock process is already healthy and free of the trial mapping, clean remaining owned files without restarting.  Otherwise allow at most one controlled restart when evidence shows it is necessary and the stock launch configuration is verified.  On ambiguous ownership or configuration, report incomplete recovery and stop.  Verify stock audio, route and safe levels before claiming success.

The [C3 inspection](findings.md#c3-recovery-inspection) found no configured one-use launcher or independent hang recovery in the unit.  The systemd 255 [service manual](https://www.freedesktop.org/software/systemd/man/255/systemd.service.html) and [unit limits](https://www.freedesktop.org/software/systemd/man/255/systemd.unit.html) explain the distinction.

| Failure | What the current unit can do |
|---|---|
| Process exits with a qualifying failure | Attempt a restart subject to rate limits.  Any still-effective preload configuration can apply again. |
| Process stays alive but hangs or produces silence | No configured service watchdog detects this.  Running status alone cannot confirm playback. |
| Starts are refused | No configured recovery action.  A zero restart count does not reserve a future start. |
| User selects Off with a library still mapped | The unit has no reload operation.  Removing files cannot prove that the mapping disappeared. |

Keep activation blocked.  The fixture owns its children and can end a hung child.  The app does not own audiooutputd.  Upstream forbids killing processes and restarting services.  A reload of configuration cannot remove an already mapped library.  Restarting audiod would also target a different process.  Do not port the fixture supervisor to the TV.

The remaining design question is how to prevent LG's own failure policy from reloading a bad library before restoration, even if the UI disappears.  Limiting app attempts alone cannot guarantee this.  Keep activation blocked until a concrete solution covers this risk.  Do not add a supervisor, daemon, watchdog, state machine or further simulation by default.

## Consent and hotplug

A future trial needs a fresh connection identifier from a trusted source that observes attachment and removal.  Bind explicit experimental consent and the detector's positive conversion decision to that connection and exact playback endpoint.  Invalidate both on Off, detach, changed evidence, lost events or observer loss.  Never reuse consent after replug, even with identical card number, ID and capabilities.  No continuous source has been established.  The fixture's environment variables cannot provide one.

Recheck eligibility before selection and reject unknown or active copier state.  Keep tuple parsing in compat.js.  The native decision requires a separate positive result and a confirmed endpoint.  A missing result or native support keeps the original name.

The final directory check and ALSA's name lookup are separate operations.  Each already authorized call could open a replacement device once, including concurrent calls.  There is no guaranteed time bound, and missed removal could affect later calls too.  The hook never retries.  Leave live selection disabled until continuity and the remaining race have been addressed.  Test same-ID replacement between calls and during the final lookup before integration.

## Off and shared ownership

Future integration must use the existing USB Audio Off action.  Today the fork installs nothing.  No extra switch or cleanup daemon is needed.

1. Before cmd_off can return for another owner, revoke this app's trial and cancel any unused launch.  Prevent new redirections.  Release only this app's resources, even after interrupted setup.
2. Remove only verified trial-owned temporary files and configuration.  Preserve LG's original environment, other drop-ins, TiviBro ownership and upstream copier handling.  Leave ordinary output restoration and shared switch cleanup to upstream.  Never delete an unknown file to make a check pass.
3. Verify the baseline and absence of trial files, processes and mappings.  Report recovery pending if anything remains or cannot be checked.  Deleting a library cannot unload it.  Follow the single restoration limit above.

Require repeatable Off tests with zero, one and multiple owners, partial setup, a still-loaded library, a path collision and a second Off.  Apply the same cleanup contract to upgrade and uninstall.  Do not ship integration until these cases pass.
