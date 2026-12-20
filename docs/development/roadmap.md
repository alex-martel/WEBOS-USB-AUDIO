# Native ALSA development roadmap

Work on `feat/alsa-native-compat` in [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2).  Start with the [app commands](../../alsa/README.md), [hardware findings](findings.md) and [lifecycle](lifecycle.md).

## Runtime freeze

The latest hardware-validated C3 checkpoint is `0bab1b6d8f76435b961073542b1d06a37dbf54da`.  All nine functional regression scenarios passed.  USB volume returned to 10 after manual reactivation on a reboot without startup consent and after explicit Resume on a boot with the dongle absent.  Normal hotplug and automatic startup preserved volume.  The owner accepted both resets as limitations.  Keep `786b192` as the earlier behavioral reference.  The runtime stays frozen while package validation and PR preparation proceed.

1. Have the independent reviewer review the [controlled package procedure](package-validation.md).  The owner runs external uninstall, external replacement and pinned recovery on the C3 and records the results.
2. Add the package evidence to draft PR #2 and prepare the [upstream PR handoff](package-validation.md#upstream-pr-preparation).  The owner decides when it is ready to open.
