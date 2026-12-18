# Native ALSA development roadmap

Work on `feat/alsa-native-compat` in [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Start with the [app commands](../../alsa/README.md), [hardware findings](findings.md) and [lifecycle](lifecycle.md).

## Current review

Preserve `2e5d708e8cc7978274cd973ecc230c5610ef1168` as the packaged manual checkpoint and `4e5ca639ed36c08f55f66966e4f2abc91baa8723` as the partial packaged reboot checkpoint.  The owner verified preserved eARC and immediate USB availability at `7dd6ab1`.  The current candidate distinguishes active startup from recovery, permits LG’s fallback route during the checked restart and leaves USB volume to LG.

## Next tests

1. Review the two commits separately, then run the [owner-run startup validation](lifecycle.md#owner-run-startup-validation).  Retest startup with USB saved, status while the hook runs, and USB volume across reboot and reconnect.  Confirm the eARC and immediate USB availability results still hold.
2. Verify mute, safe volume and recovery from interrupted startup.  Review external update and uninstall separately.
3. Keep firmware eligibility conservative until other stock ALSA configurations, service layouts, devices and capture behavior have independent validation.
