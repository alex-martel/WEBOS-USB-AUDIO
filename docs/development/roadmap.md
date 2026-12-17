# Native ALSA development roadmap

Continue on `feat/alsa-native-compat` in [draft PR #2](https://github.com/alex-martel/WEBOS-USB-AUDIO/pull/2), based on the fork's `main`.  The preceding offline probe is `da7bdc2`.  Use the [findings](findings.md) to recover the evidence and the [ALSA overview](../../alsa/README.md) for the commands under review.

## Current review

The manual service controller is experimental and available from a development checkout.  Read-only C3 diagnostics established the stock config and include digests, loader, library identities, process environment and paired restart properties.  The next owner-run preflight needs the dongle to enumerate so the endpoint can be reviewed.  Then review ownership of the link, atomic gate replacement, the native flag's RAM lifetime, single restart limits and safe routing before the first service-changing trial.  The owner runs all hardware-changing commands after independent review.

## C3 validation order

1. Record the tested commit and versions, select eARC, keep both output gains low and compare the standalone probe with the earlier TV result.  Verify PCM parameters from its verbose output.  Do not proceed if the probe, service preflight or existing root ALSA configuration is uncertain.
2. Start and observe the foreground session with eARC selected and the original Nova 7P connected.  Verify both invocation IDs change once, the native flag is enabled only after authorization, and the targeted rediscovery touches the intended interface.  With audio playing, record PCM state, owner PID, access mode, rate and format.  Check audible playback, remote volume, Hearth and LG app foreground, eARC-to-USB switching and normal restoration.
3. Confirm stock eARC audio, accepted remote input, absence of the owned link, the native flag off and no new compatibility hook after restoration.  Check stock native USB and copier independently.  Confirm unrelated playback and capture before any larger trial.
4. After basic recovery passes, review separate tests for intermittent or idle USB, reconnect, card renumbering, a replacement with a reused ID, interrupted activation and an unexpected service restart.  Expect disconnect or replacement to end the experimental session.  Confirm no automatic reauthorization and effective handback if USB was selected.
5. Leave active-session power loss, uninstall/update during a trial and other TV models for later review.  The earlier reboot observation applies only with native USB already off.  There is no automatic boot activation.

## After hardware acceptance

Investigate other stock ALSA schemas and LG lifecycle layouts through capability checks, then integrate the session with the app and its owner model.  Keep Automatic behavior, stock Native LG, experimental Native LG with ALSA compatibility, and the Audio copier distinct.  Native modes use a single output.  The copier can play primary and USB outputs together.  Automatic selection should only choose a backend that needs a restart with prior explicit consent.  Keep session supervision and reboot recovery separate from future boot activation.

For eventual boot support, reuse the app's asynchronous `50-usb-audio` startup hook and `apply` lifecycle where practical.  Avoid adding startup delays, parallel hooks, daemon-reloads or disruption to Hearth.
