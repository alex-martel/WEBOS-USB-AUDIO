# Native ALSA development roadmap

Work on `feat/alsa-native-compat` in [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Start with the [app commands](../../alsa/README.md), [hardware findings](findings.md) and [lifecycle](lifecycle.md).

## Feature freeze

The latest hardware-validated C3 checkpoint is `786b192f88c9583a16fb01626200dece58e2fc9f`.  Manual activation after a reboot without consent, physical reconnect volume, and absent-device boot with explicit Resume and Off passed.  Keep earlier checkpoints and this implementation available for comparison.

The [frozen architecture review](lifecycle.md#frozen-architecture-review) evaluates the complete PR against fork `main`.  Runtime changes are frozen.  If a later simplification is approved, keep the same C3 acceptance tests and validate service/configuration portability, interruption recovery, and packaged update/uninstall before broadening eligibility.
