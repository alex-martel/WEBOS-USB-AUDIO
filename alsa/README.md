# Native USB ALSA development

This branch implements a developer probe for ALSA format conversion.  It activates the override in one fresh player process for one second of silence.  The process exits and its temporary config is removed.  There is no TV app control or stock audio service activation in this milestone.

## C3 findings

The earlier manual trial used an LG OLED65C3PUA with firmware 43.21.96, webOS 26 (11.2.0-3711) and ALSA 1.2.11.  Its SteelSeries Arctis Nova 7P USB dongle advertised stereo S24_3LE at 48 kHz.  The SC9S soundbar used HDMI eARC.

- A fresh standalone ALSA process converted S16_LE at both the card name and numeric index when authorized.  Missing authorization or a different invocation left stock format negotiation in place.
- In a separate native playback trial, audiooutputd owned the running S24_3LE stereo 48 kHz PCM with MMAP_INTERLEAVED access.  Remote volume, eARC switching and one unplug/replug worked.  Activation and restoration used one audiooutputd restart each, with no daemon-reload, custom library or service override.  Hearth stayed visible during the audio service restarts.
- A later independent restart invalidated the invocation.  A synthetic USB add event then auto-selected silent USB.  A separate reboot with native USB already off left a dangling root ALSA symlink; eARC worked after boot.  Neither result establishes recovery from a crash or power loss during playback.
- The earlier interposer prototype demonstrated playback on this same C3 at its own hardware checkpoint.  Its endpoint validation, explicit restart consent and narrow USB rediscovery are relevant to future service integration.  The latest interposer revision and this branch have no hardware test results.

## Run the developer probe

On a test system with the trial playback layout, pause playback, keep output gains low, leave the copier and native USB off, and select a non-USB output.  Keep the same device attached throughout the probe.  Read the card ID and index from `/proc/asound/cards` and pass them in that order.

```sh
sh alsa/compat.sh probe A7P 2
```

The script checks the USB sysfs interface, the single playback device and its stereo 48 kHz S24_3LE format.  It compares the endpoint and available USB identity before and after playback.  It creates a private temporary ALSA config and a fresh invocation ID for `aplay`.  Review the verbose output for a plug PCM with S16_LE input and S24_3LE hardware output.  The exit code alone does not establish the selected PCM or audible playback.  This probe never creates a root ALSA symlink.  If an uncatchable signal leaves a temporary directory, the files have no effect on other processes.  Check the directory belongs to that run before removing it.

`config CARD INDEX ABSOLUTE_AUTH_FILE` and `authorize INVOCATION_ID` print the separate config fragments for offline tests.  The main fragment preserves the trial's stock `hw` argument defaults and hint.  Only the selected ID or index at device zero loads the optional authorization.  The authorized definition uses an inline hardware PCM for capture and a plug over an inline hardware PCM for playback.

```sh
python3 tests/alsa-config.py
```

These Linux tests use real libasound to evaluate the generated configuration, with a modeled kernel card ID for authorized requests.  They cover unauthenticated fallback, scope, arguments, malformed or missing authorization, and the effects of consuming a lazy hook.  They do not open a hardware PCM.

## Before enabling the stock service

Two observed ALSA cache behaviors block safe service-wide activation.  A device can present the same card ID and index after replacement, and a cached authorization can still be used after its file is removed.  The local probe's endpoint checks can report a change but cannot prevent a replacement between a check and the PCM open.  A watcher or a new invocation ID does not close that gap during the same invocation.  A process that checks before authorization is published can also consume the hook and stay unauthorized for the rest of that process.  Restarting or retriggering blindly can leave the TV on silent USB.

Before proposing service activation, validate a strategy for binding conversion to the actual endpoint for the lifetime of the authorized process.  Compare the stock PCM schema and lookup order, reject existing ALSA overrides including dangling links, and verify process environment, namespace and paired restart scope.  Then establish a bounded recovery path that restores the previous non-USB route, removes only owned config, and clears the affected service's cached configuration with one checked restart.  Preserve shared owners and keep boot integration separate.

Repeat the process-local probe on the C3 first.  After the service blockers are resolved, test Hearth and app foreground, remote volume, eARC handback, capture and unrelated ALSA clients, unplug and reconnect, replacement with a reused ID, unauthorized restart, and active-session reboot.  Record the service invocation, PCM owner PID, format and rate for each playback test.  Check stock native USB and the copier on the same setup before trying other TV and DAC models.
