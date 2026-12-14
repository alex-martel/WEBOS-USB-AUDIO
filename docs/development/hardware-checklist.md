# Hardware trial checklist

**Review only.  No hardware trial is authorized.**  The current build has no production activation path.  Never install a fixture library.  Use a separate record for each TV, firmware, device and build.  Mark each step pass, fail, blocked or unobserved.

## Before a trial

- [ ] Obtain independent review and explicit approval for the exact experiment.  SSH access and deployment require separate approval.
- [ ] Record model, firmware, webOS, kernel, audio process ABI, build revision and USB playback tuples.  Identify the live switch (configd or systemprofile), native output availability and copier state.  If the native path is absent or unknown, leave upstream behavior alone.
- [ ] Record the original route, shared owners, profile, service health, preload order and any existing overrides.  Confirm ordinary Off works before testing compatibility.
- [ ] Stop playback.  Keep headphones off ears and downstream gain at minimum.  Verify distinct low levels and mute state on each available output.  Follow the [volume checks](roadmap.md#volume-and-routing-checks).
- [ ] Before any native trial, resolve the [recovery questions](recovery.md#production-recovery-decision), policy, target dependencies and connection identity.  Verify a recovery path independent of the UI.  If any gate is open, skip the native trial.

## Initialization without the experimental library

Use the existing native path only.  If the copier is selected, record that and stop this comparison.  Do not force a route, change boot order or restart services.

- [ ] Compare two separately approved runs from the same baseline.  Attach the device before normal enablement in A.  In B, attach it after confirmed switch readback.  Hold source, device, content and manual Sound Out choice constant.  Record any difference in timing or mode.
- [ ] Timestamp the mount and rescan where applicable, switch readback, available audiod readiness and device events, manual selection and PCM state during quiet playback.  Record missing evidence separately from false.  Never infer callback delivery from readback.
- [ ] Distinguish closed, open without parameters and running with negotiated parameters.  Record actual sound separately.  Use the [event-order hypothesis](findings.md#c3-audiod-event-ordering) to interpret differences.  Replugging can also reset driver state.

## Future compatibility trial and Off

- [ ] Confirm native S16_LE stereo at 48000 Hz stays direct.  Missing evidence, multiple devices or active copying must leave routing unchanged.
- [ ] With one conversion candidate and fresh consent, record eligibility, opt-in, library mapping, actual redirection, negotiated format and audible output independently.  Leave unavailable observations unknown.
- [ ] Check mute, output switching, safe fallback and reconnect using the volume matrix.  Reconnection must invalidate the trial even if the card number and ID are reused.
- [ ] For success or silence, stop playback and use ordinary Off.  Verify prior sound at a safe level, original environment, no trial files or mapping, and no pending activation.  Repeat Off.  With another owner, verify its claim and route survive.
- [ ] Check that Off and uninstall request no compatibility restart before first activation or after complete removal.  Verify this in isolated tests first.  For failed activation, check that restoration runs at most once and reports failure without retry.
- [ ] Record silence as playback failure even if Off succeeds.  A restart outside the approved action, a reboot or manual cleanup fails ordinary recovery.  Never deliberately induce a hang, crash or rate limit on hardware.

**Stop immediately** on unexpected gain, uncertain routing, service instability or incomplete cleanup.  Stop playback, keep gain down and suspend further trials.  Follow the [approved rollback plan](roadmap.md#rollback-for-a-future-approved-runtime-trial).  Keep raw logs and proprietary files private.  Share only sanitized observations and the first failed checkpoint.
