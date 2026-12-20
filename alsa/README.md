# Native USB Audio Compatibility via ALSA

The experimental backend uses stock ALSA `plug` for native single-output USB playback.  LG owns the PCM and handles routing, hotplug and remote volume.  The rule matches the authorized service invocation, live card ID and USB Audio driver.  Capture and unrelated endpoints retain raw access.

## App controls and commands

ALSA compatibility comes with the app package.  The standalone release script supports the stock backends.

Turn USB sound off before choosing **Native LG with ALSA compatibility**.  Start from a working non-USB Sound Out with low gains, one USB playback endpoint and no other USB Audio owner.  The app discovers the endpoint.  A device that accepts LG's complete S16_LE stereo 48 kHz playback tuple uses ordinary Native LG and ordinary Off.  An isolated playback probe may report that conversion could not be confirmed.  The app can still try the reviewed configuration with explicit paired audio restart consent.

Use the app's controls for the installed app owner.  For owner-run development tests after independent review, the checkout uses the SSH owner:

```sh
sh usb-audio.sh on --alsa --accept-audio-restarts
sh usb-audio.sh status --json
sh usb-audio.sh use
sh usb-audio.sh off --accept-audio-restarts
```

Activation refreshes the selected USB endpoint after arming and preserves the starting Sound Out.  **Armed** means a matching PCM can use conversion, including after reconnect.  **Stale** means a service invocation changed.  **Recovery needed** means the app could not verify or complete the transaction.  **Restore stock audio** is available in either recovery state, and `use` refuses inactive compatibility.

**More → Resume ALSA compatibility at startup** grants separate restart consent (`alsa-startup --accept-audio-restarts`).  Startup checks the approved endpoint and restores the saved Sound Out when available.  Startup gives the device a short window to appear.  If it stays absent, the app waits with conversion inactive and retains or restores the non-USB fallback.  Reconnect the approved device and choose **Resume ALSA compatibility** (`alsa-resume --accept-audio-restarts`).

## Recovery

If sound is silent, select a working Sound Out in LG's menu and review status.  Off disarms the rule, restores stock audio and clears startup consent.  It can recover after a playback check fails or the USB device disappears.  It preserves a deliberate non-USB selection and uses the existing mute and volume protection when handing back from USB.  An uncertain restart keeps the recovery record and blocks replay in the same generation.  Record both invocation IDs and the boot log for review.

Complete Off before updating.  After a confirmed external uninstall, the pinned copy clears expired compatibility state at the next TV start without restarting audio.  For manual recovery after external removal or replacement with an older app, use the pinned copy:

```sh
sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh status
sh /var/lib/webosbrew/usb-audio-alsa/usb-audio.sh off --accept-audio-restarts
```

Development builds that used kernel boot IDs or a record inside the shared data directory can use the [`786b192` checkout](https://github.com/alex-martel/WEBOS-USB-AUDIO/tree/786b192f88c9583a16fb01626200dece58e2fc9f) after review.  Use its `off --accept-audio-restarts` for shared-directory records and `alsa-recover-legacy` for kernel-ID records after verifying expired state.  Current managed-generation installations can use their own recovery copy.  If a development build already removed its record and left a lock without a generation, a full TV restart clears that old temporary directory.  Keep unknown configurations and old development state under `/run` for review.

## Packaged C3 validation

The C3 passed all nine functional scenarios at `0bab1b6`.  USB volume can return to 10 on manual reactivation after a reboot without startup consent or on explicit Resume after a boot with the dongle absent.  See the [hardware checkpoints](../docs/development/findings.md) and [remaining package procedure](../docs/development/package-validation.md).  An optional checkout probe uses an ALSA configuration scoped to the player process.  Supply the live ALSA card ID and index.

```sh
sh alsa/compat.sh probe A7P 2
python3 tests/alsa-config.py
sh tests/alsa-session.sh
```
