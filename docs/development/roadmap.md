# Native ALSA development roadmap

Work on `feat/alsa-native-compat` in [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Start with the [app commands](../../alsa/README.md), [hardware findings](findings.md) and [lifecycle](lifecycle.md).

## Current review

Preserve `2e5d708e8cc7978274cd973ecc230c5610ef1168` as the packaged manual checkpoint and `4e5ca639ed36c08f55f66966e4f2abc91baa8723` as the partial packaged reboot checkpoint.  The owner verified preserved eARC and immediate USB availability at `7dd6ab1`.  At `5967480`, USB startup and USB volume 35 across reboot passed.  This candidate extends the same post-restart routing logic to manual activation and caps only the final unplug fallback.

## Next tests

1. Run the [owner-run startup validation](lifecycle.md#owner-run-startup-validation).  Repeat the first manual activation after reboot without startup consent.  Compare USB volume on both sides of a physical reconnect with eARC as the fallback, and verify the cap when TV Speaker is the final fallback.  Recheck saved USB startup and eARC preservation.
2. Verify mute, safe volume and recovery from interrupted startup.  Review external update and uninstall separately.
3. Keep firmware eligibility conservative until other stock ALSA configurations, service layouts, devices and capture behavior have independent validation.
