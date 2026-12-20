# Package validation and upstream handoff

The owner passed nine C3 functional cases at `0bab1b6`.  The runtime is frozen at that checkpoint while the remaining package cases undergo independent review and owner validation.  See the [hardware scope and accepted volume limits](findings.md#scope-and-checkpoints).

## Owner-run package validation

1. Use the exact `0bab1b6` IPK and a verified stock replacement for the same app ID (`org.ohmybahgosh.usbaudio`).  Record source, SHA-256 and bundled script checksum for both.  The packages can display the same version.  Confirm the candidate carries both ALSA scripts.  Use the normal installer and record a refusal as blocked.
2. Start each case with the candidate installed, low gain, working eARC or TV Speaker, one approved dongle, and no competing owner, copier, update or unfinished recovery.  Enable from the app so it owns the session.  Confirm Armed, audible USB and a working fallback.  Start the restart count after arming.
3. Record Sound Out, audibility, volume and mute, native USB flag, owner, generation, link, profile mounts, hook and recovery record before and after.  Check for a dangling `/home/root/.asoundrc` too.  Use `systemctl show audiooutputd.service audiod.service -p Id -p ActiveState -p InvocationID` within a boot.  Across boots compare generations and the service timeline so LG's own startup is excluded.  The pinned boot log can disappear on successful cleanup.  Record the restart count as unverified if the remaining evidence is insufficient.

| Case | Action | Acceptance |
| --- | --- | --- |
| Signed in-app updater | With compatibility armed, open the update flow if the normal updater offers a newer signed version. | The app requires Off before installation.  Package, session and invocations stay intact.  Record unavailable if there is no eligible update. |
| External uninstall, then reboot | Grant startup consent.  Remove the app through the normal uninstall control, verify the Homebrew Channel and pinned copy are present, and reboot fully with the approved dongle still connected. | Working non-USB audio.  The hook clears expired owned state with zero app-requested audio restarts. |
| External uninstall, then Off in the same boot | Start a fresh armed session with USB selected.  Remove the app, stay on the same boot and run pinned Off once. | The selected fallback is audible at a safe volume and owned state clears after one verified restoration restart. |
| External replacement, then reboot | Grant startup consent and replace the app with the approved stock IPK.  Verify the installed assets changed and the pinned copy survived.  Reboot with the dongle connected and inspect pinned status before using the replacement app. | No resume or app-requested restart.  The expired link is removed while the recovery record stays.  Pinned Off clears the remaining owned state without a cache-clearing restart. |
| External replacement, then Off in the same boot | Start fresh, choose a working non-USB output and replace the app again.  Run pinned Off before reboot. | The pinned copy clears owned state and keeps the selected output and replacement package.  One verified restoration restart. |

Use the [pinned status and Off commands](../../alsa/README.md#use-and-recovery) in the Off cases.  After cleanup, expect the owned link, profile mounts, session directory, hook, consent and recovery record gone, the app's owner removed and the stock native flag restored.  Shared preferences and the volatile lock and generation can remain.  On unexpected state, select a working non-USB output if needed, retain the record and relevant diagnostics, and stop for review.  Never replay an uncertain restart or manually remove foreign state.  After the final cleanup, reinstall the exact candidate and check disabled status, one activation and one Off.  Record pass, fail or blocked per case.

## Upstream handoff and proposed history

After package validation, put the actual results and package hashes in [fork draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Use the [upstream template](../../.github/PULL_REQUEST_TEMPLATE.md), disclose AI assistance, and include the checkpoint, TV setup, known volume limitations and blocked cases.  Recheck the exact proposed tree and offline suites against the intended upstream base.  Bring any runtime conflict back for review.  The owner decides when to open the upstream PR.

Before any squash or cleanup, have the maintainer create and verify an `archive/alsa-native-compat-development` branch at the reviewed draft tip.  Proposed annotated tags are `archive-c3-786b192` and `archive-c3-0bab1b6`, outside the `v*` release namespace.  Verify both exact commit IDs are reachable from the archive and record the C3 setup and scope in the annotations.  Keep the existing development branch and PR as the review record.  Historical commands and experiments remain in their original commits.  Create any clean submission on a separate branch from the approved upstream base.

Proposed upstream commits, each with its relevant tests:

1. **Harden shared native routing and systemprofile ownership.**  Cover propagated and partial mounts, playback endpoint discovery, and the final fallback volume cap in the stock path.
2. **Add opt-in ALSA compatibility and recoverable startup.**  Keep the generated ALSA config, service transaction, pinned recovery, consent, CLI entry points and package assets together.  Include the real-libasound, fake-TV lifecycle, and package checks.
3. **Expose compatibility in the TV app and document its scope.**  Include translations, packaged UI tests, the owner-facing docs and the evidence needed to review future changes.
