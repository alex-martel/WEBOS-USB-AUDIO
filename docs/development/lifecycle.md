# ALSA lifecycle

The latest packaged manual checkpoint is `2e5d708`.  `4e5ca63` verified boot generations and eARC startup on the C3, and exposed the need to refresh an attached device even when eARC was preserved.  See the [hardware findings](findings.md).

## Explicit activation and startup

- The app selects stock Native LG when the endpoint advertises the full native playback tuple.  Conversion uses the reviewed firmware profile, one unambiguous playback endpoint, the isolated probe and explicit restart consent.  Preparation records ownership and stages a volatile inert link.  A verified paired restart precedes authorization and native enablement.
- Activation and startup send one targeted USB add after the gate is armed.  After the add, manual activation restores the starting Sound Out.  Startup uses the saved route when available.  A move back from an unwanted USB selection uses the existing mute and volume cap.  Startup treats LG routing changes during the restart as expected and verifies ownership separately.  When restoring saved USB, a non-USB choice made after the pre-rediscovery route is sampled takes priority.  USB selection leaves LG’s remembered level in place.  Volume protection applies to the fallback output while it is still selected.  A bounded observation window accommodates delayed USB auto-selection, subject to C3 validation.
- Startup consent is separate.  The existing pinned startup hook verifies a new private runtime generation, clean expired state, unchanged owner and app bundle, and the approved connected playback endpoint.  It can retry the service inspection up to three times before it requests any restart.  The restart itself is never replayed.  When the device is absent, the gate stays inactive.  LG's working non-USB output is retained.  If it still reports USB, the existing volume-safe handback uses the saved non-USB fallback.  Later insertion requires explicit Resume and fresh verification.
- The existing Sound Out watcher records changes for opted-in sessions and still handles natural unplug safety.  The PCM-open rule already handles armed reconnect.  Startup adds no permanent process, hook, recurring check or dependency.

## Ownership and recovery

`/var/lib/webosbrew/usb-audio-alsa` contains the pinned scripts, ownership record and optional startup consent and route.  The private `/tmp/ua-alsa` directory holds the stable lock and generation across Off and discards the per-session override and gate.  Startup requires both a different managed generation and a coherent expired session.  A missing token in a retained recovery directory, foreign link or mount, or still-enabled native switch blocks expiry.

The transaction records restart intent before requesting the job and completion after verifying both service invocations.  An uncertain restart keeps recovery state.  Explicit Off disarms, preserves deliberate non-USB output, hands back from USB safely, cleans only owned state and clears startup consent.  It requests a checked restoration restart only when the current invocation may retain the old setup and the previous restart is known.  Updates require Off.  External removal or older app files leave the pinned recovery path available.  See the [owner commands](../../alsa/README.md).

## Owner-run startup validation

After independent review, record the package commit, firmware, ALSA version, runtime generation, both invocation IDs and actual audibility.  Distinguish the system's own startup from an app-requested restart.  Use low gains.

| Scenario | Acceptance |
| --- | --- |
| Manual activation from eARC or another non-USB route | The gate arms before the targeted add.  The starting route remains selected.  USB is selectable immediately and plays when chosen.  Verify both muted and unmuted starts. |
| Startup from eARC | The one checked restart and targeted add leave working eARC selected, and USB is selectable without physical replug. |
| Startup from USB | The approved device becomes selectable and plays on the restored USB route.  If it fails, record the route, gate, boot log, both invocations and PCM state before changing the route. |
| USB absent | Non-USB fallback works, the gate stays inactive and no restart is requested.  Insert the approved device and explicitly resume.  Natural reconnect after arming needs no service restart or synthetic event. |
| Controls and recovery | Check standby and repeated same-generation calls make no restart request, two real reboots change the generation despite identical kernel IDs, unknown and native-capable endpoints trigger zero compatibility restarts, and Off restores stock audio.  Open the app during startup and verify it shows work in progress until the existing status refresh reports Armed.  Then verify an abandoned transaction reports Recovery needed.  Review any uncertain restart before attempting recovery. |
