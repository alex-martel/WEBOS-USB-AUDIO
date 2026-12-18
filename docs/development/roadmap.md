# Native ALSA development roadmap

Work on `feat/alsa-native-compat` in [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Start with the [app commands](../../alsa/README.md), [hardware findings](findings.md) and [lifecycle](lifecycle.md).

## Feature freeze

The latest hardware-validated C3 checkpoint is `786b192f88c9583a16fb01626200dece58e2fc9f`.  Manual activation after a reboot without consent, physical reconnect volume, and absent-device boot with explicit Resume and Off passed.  Keep earlier checkpoints and this implementation available for comparison.

The [frozen architecture review](lifecycle.md#frozen-architecture-review) evaluates the complete PR against fork `main`.  The approved simplification retains the same ALSA configuration fingerprints and the same routing and restart sequence.  [The configuration experiments](findings.md#configuration-eligibility-experiments) document what a capability check would need to verify.

After independent review, repeat the [C3 acceptance tests](lifecycle.md#owner-run-startup-validation) with the current package.  Verify the changed preflight on first manual activation, cold boot with both saved routes, explicit Resume after late insertion, and Off.  With startup consent, external uninstall followed by a real reboot should clear the owned link, hook and recovery record with zero app-requested audio restarts.  Also verify Off from the pinned copy after an external replacement, and that the in-app updater still requires Off.
