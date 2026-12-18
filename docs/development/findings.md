# ALSA compatibility findings and decisions

## Packaged UI integration

The owner validated the package built from `2e5d708e8cc7978274cd973ecc230c5610ef1168` on the LG OLED65C3PUA.  Activation from the actual app, audible USB playback, natural reconnects, and explicit Off with eARC restoration all passed.  The restart confirmation was acceptable.  This is the packaged hardware checkpoint.  Startup authorization, routing across reboot, update and uninstall remain separate tests.

The owner-run packaged C3 activation at `560074d` stopped at player verification.  SSH and Homebrew Channel exec found the same `/usr/bin/aplay` and had matching executable and library search paths.  Homebrew inherited LG's `/usr/lib/libsystrim.so.3` preload, while SSH had an empty preload.  Both had empty audit settings.  The launchers now clear inherited library search, preload and audit variables for the dependency check and playback probe.  Both still run the verified stock loader and player in fresh child environments.  Service unit, environment and mapped-library checks remain in force.

The packaged retry at `015a4a15` passed player verification and stopped before enabling native USB.  The post-restart idle check required an absent startup hook even though activation had already installed its recovery hook.  Authorization now verifies the exact generated hook, including its owner and mode.  Initial preflight still requires an absent hook.  The lifecycle suite exercises both checks through the actual activation sequence and tests a replaced hook and a changed live flag.  Stale and incomplete sessions show a Restore stock audio action in the app.  The subsequent `2e5d708` trial passed explicit activation and Off.

The Output chooser uses shell preferences, and the app uses the reported ALSA state to select ordinary Off or consented restoration.  It requires a refreshed disabled state before continuing to a backend change or update.  The shell prefers the complete private recovery copy for Off.  The app's conversion checks still run through the existing shell eligibility logic.  No startup authorization, watcher or polling was added.

Nine offline Chromium scenarios covered the chooser, restart consent, native bypass, armed status while disconnected, stale and incomplete recovery, and restoration before switching or updating.  The existing browser smoke tests passed in English, Spanish and Russian.  These are simulated TV states.  `a2bc85bbfbcd6f34e8ee71d57124367b319126a5` remains the earlier owner-validated checkout checkpoint.

## Phase 6A offline integration

The package carries the production session and ALSA configuration scripts.  A private recovery record and four shell/helper files are staged together outside the legacy shared directory.  The record keeps the app owner and a non-USB handback fallback when legacy state disappears.  The existing startup hook uses the recovery copy for cleanup after a verified reboot.  An older incompatible shared copy blocks new activation, and a pending recovery record blocks the app's installer.  If external cleanup deletes the hook, the recovery copy still provides explicit Off.  Same-boot ambiguous restarts still need owner review.

Podman coverage includes 136 app regressions on each of BusyBox, dash and Bash, 51 lifecycle cases, and 19 configuration cases with real libasound 1.2.14.  The lifecycle cases use mocked LG and systemd transitions.  They cover mixed versions, an in-progress update, missing shared files after external removal, and reconciliation from the durable copy.  The packaged lifecycle is pending owner-run C3 validation.  The latest hardware checkpoint below still applies to the development checkout.

## TV evidence

The owner and independent reviewer ran an earlier manual ALSA feasibility experiment on an LG OLED65C3PUA, firmware 43.21.96, webOS 26 (11.2.0-3711), ALSA 1.2.11, with Hearth, an SC9S over eARC and a SteelSeries Arctis Nova 7P USB dongle.

In that earlier experiment, an independent audiooutputd restart invalidated the old invocation.  Rediscovery then auto-selected silent USB, with no hardware PCM set up.  A reboot with native USB already off left a dangling root ALSA symlink and working eARC.  The manually tested configuration predates `da7bdc2`.

The owner then tested controller commit `4f8fd8cec596deadec8777f03e074c58d859b932` on the same C3 from a temporary development checkout.  The installed interposer IPK was disabled.  Complete preflight passed.  The standalone probe exited 0 with S16_LE application PCM and S24_3LE MMAP_INTERLEAVED hardware PCM, both stereo at 48 kHz.  These parameters came from the standalone probe.

Controlled native activation produced audible USB headset playback with no visible activation flicker in Hearth.  Both service invocation IDs changed, the gate matched the new audiooutputd invocation, and both services reported `NRestarts=0`.  There were no drop-ins or pending daemon-reload.  Automatic restoration removed the owned link and runtime directory, returned the native USB flag to false and Sound Out to `external_arc`, and left no startup hook, owners or watcher.

### December 17, 2026 hardware checkpoint

All nine owner-run functional tests passed on the C3 at `d3ba47e5b4c94c869c15f1a2bc051419a3631725`.  Activation showed no Hearth flicker.  USB stayed selected while idle for 30 seconds.  The headset played audibly, LG remote volume worked in both directions, and playback resumed after a 30-second pause.  USB to eARC restored soundbar playback, and eARC to USB restored headset playback.  Ctrl+C restoration showed no visible flicker and normal eARC playback worked afterward.

```text
Experimental ALSA session authorized.  Play audio to verify it.  Press Ctrl+C to restore.
Running USB PCM verified (owner PID 29912, S24_3LE, 2 channels, 48000 Hz, access MMAP_INTERLEAVED).
^CALSA session restored.
```

This is the known-good hardware checkpoint for the manual session.  Linux records the opening task's PID, so a verified audiooutputd thread also counts as expected ownership.  [Linux PCM procfs and ownership source](https://github.com/torvalds/linux/blob/v6.12/sound/core/pcm.c)

### December 17, 2026 hotplug checkpoint

The owner tested `3d481f22c7b5bd5509ce4eb01ae4e48b9dac7743` on the same C3.  Preflight and activation passed with `/tmp/ua-alsa`.  Activation and restoration showed no visible flicker.  Native USB playback and remote volume worked, and eARC playback worked after restoration.  Disconnect disarmed the gate and LG fell back to eARC.  Same-port reconnect dynamically reauthorized the Nova 7P without a usable serial.  Audible playback returned after manually switching eARC to USB, with the same PCM owner PID as before disconnect.  Automatic playback recovery did not work at this checkpoint.

After reconnect and automatic USB selection, PCM owner PID 8689 was in `OPEN` with `no setup`, zero hardware and application pointers, and an unmuted 30% mixer.  After eARC to USB, owner 8689 was `RUNNING` at S24_3LE, stereo, 48000 Hz, MMAP_INTERLEAVED, with period size 1024 and buffer size 16384.  The mixer settings stayed the same and playback was audible.  A targeted USB add event and reapplying USB Sound Out failed to restore audio.  Both manual and Luna-driven eARC to USB switching recovered audio without another service restart.

The leading explanation is that audiooutputd opens the raw PCM while the gate is disarmed and retains that unconfigured handle after reauthorization.  The snapshots and successful route change support the explanation.  The exact order of LG's open and the gate write remains inferred.

### Invocation-scoped reconnect hardware checkpoint

All owner-run C3 regression tests passed at `b44e0f0a292ae72e3708256a3a27e1d3fdd1c753`.  Initial native playback was audible.  Three natural unplug/reconnect cycles fell back to eARC and resumed audible USB playback automatically, with no manual routing intervention or additional service restarts.  Pause and resume, manual Sound Out switching, remote volume, flicker-free activation and restoration, and normal eARC after restoration also passed.

All four PCM verification messages reported owner PID 10095, S24_3LE, stereo, 48000 Hz and MMAP_INTERLEAVED access.  The invocation-scoped rule made conversion available at PCM open and eliminated the previously observed reconnect race on this C3 setup.  Capture and broader firmware and device validation remain open.

The interposer's hardware checkpoint at `948a4b4` was separate.  Its endpoint rules, paired restart consent, scope checks, safe volume handback and targeted rediscovery informed this controller.  The old launch overrides, custom loader and binaries were specific to the interposer.  Its manager reload independently caused flicker with Hearth foreground.  The reviewed interposer head `4d4b319` has no hardware result.

### Explicit lifecycle and generic playback hardware checkpoint

The owner validated `a2bc85bbfbcd6f34e8ee71d57124367b319126a5` on the C3.  Interrupted-session recovery succeeded, followed by clean preflight after Off and reboot.  Automatic USB playback endpoint discovery, generic negotiation, audible native playback after SSH exited, natural reconnects, and explicit Off with working eARC afterward all passed.  The owner observed a running hardware PCM with owner PID 14059, S24_3LE, stereo, 48000 Hz and MMAP_INTERLEAVED access.

The reboot in this checkout trial followed Off.  Other devices, firmware, capture, automatic boot activation, update and uninstall remain unvalidated.  The fake-TV and libasound results below describe separate offline coverage.

## Explicit app lifecycle evidence

Phase 4 reuses the tested PCM-open-time rule and the experimental controller's checked activation primitives.  The app path uses on-demand status, its existing owner list and Sound Out watcher, and a durable ownership record for explicit recovery.  No ALSA-specific process observes PCM or service state after activation returns.

The lifecycle fixtures exercise real ownership files and symlinks with simulated audio service, endpoint and route behavior.  They cover an unchanged gate while disconnected or renumbered, stale invocations for either service, unreadable status, interrupted enable and restore, and removing a demonstrably owned dangling link after a modeled reboot.  Explicit Off leaves unknown replacement configs in place.  The fake-TV suite exercises real app command guards and the reused native routing, volume, mute and owner helpers.  These checks do not establish behavior after a real C3 restart or power loss.

In throwaway Podman containers, all 45 lifecycle cases and all 120 fake-TV cases passed under each of BusyBox, dash and Bash.  All 15 retained configuration tests passed with libasound 1.2.14, using real libasound evaluation with modeled successful card lookups and virtual PCM plugins.

`b44e0f0a292ae72e3708256a3a27e1d3fdd1c753` remains the hardware checkpoint for the earlier invocation-scoped diagnostic session.

Review of `92dc0e3` found that a tmpfs staged before the bind, or a bind interrupted before systemprofile accepted the change, could outlive Off.  Off had inferred mount ownership from the live flag and the ordinary native removal helper inferred that the tmpfs was absent from the absence of the bind.  The explicit ALSA path now names its mount source from the durable nonce, rejects residual or stacked mounts, and verifies the stock disabled flag after unmount and a successful rescan.  The fake-TV cases run the real app and profile helpers.  They model both interrupted mount layouts, a rejected rescan after a successful unmount, a still-enabled flag, and foreign mounts and owners.

The owner-run C3 trial at `c31b8f1` passed preflight, the generic probe and the activation restart.  Native USB enablement then stopped because ownership validation treated propagated mounts as foreign.  The owner observed 20 entries with the same nonce-tagged source, filesystem device `0:58`, root `/` and peer group `shared:46`.  There were two primary mounts, 15 propagated RAM aliases under app jails and three propagated profile aliases under LG storage paths.  Validation checks both mountpoint suffixes and their mountinfo identities without depending on the assigned device number, group number or jail names.  Off revalidates the longest-path-first cleanup as detaching a shared mount can remove peers.  The fixture covers RAM-only propagation before binding and retained same-boot recovery with a simulated checked service restart.  The owner subsequently recovered the interrupted session with `a2bc85b`.

## Generic playback negotiation

The December 16 C3 feasibility trial used an unconstrained stock plug over inline hardware.  The owner heard native Nova 7P playback, and the hardware stream was S24_3LE stereo at 48 kHz with MMAP access.  The later fixed profile provided a reproducible foreground diagnostic.  Phase 5 keeps it for that purpose and returns the explicit app backend to stock plug negotiation.  The probe verifies S16_LE stereo at 48 kHz and interleaved MMAP on the application side.  It exercises the same generated override with a temporary invocation before the app can publish a global link.

Linux lists each USB playback alternate setting with its own format mask, channel count and discrete or continuous rates.  The app checks the complete native tuple in one setting, considers only playback and takes the ordinary Native LG path when it finds an exact match.  It reuses the stock USB card listing and accepts no conversion target if several USB playback PCMs are present.  Capture-only cards do not decide selection.  PCM device 0 is the reviewed LG target.  Missing or ambiguous snapshots and failed probes stop activation before installing the override.  The existing Automatic setting still has no path to a restart-requiring backend.  [Linux USB audio proc listing](https://github.com/torvalds/linux/blob/v6.12/sound/usb/proc.c)

The plug negotiates downstream format, channels and rate against the hardware PCM.  The live card ID, USB Audio driver, device 0 and invocation remain the same dispatch conditions.  The standard lookups expose no combined playback capability check at PCM open.  A replacement with the same card ID and driver can still enter the plug.  Stock ALSA avoids adding conversion plugins when the requested tuple and access already match the slave, but that open still goes through the wrapper.  An incompatible replacement can fail at open or setup.  No reconnect authorization or routing logic was added.  [ALSA plug negotiation](https://github.com/alsa-project/alsa-lib/blob/v1.2.11/src/pcm/pcm_plug.c)

All 19 configuration and probe cases passed with libasound 1.2.11 and 1.2.14 in throwaway Podman containers.  The tests model USB descriptors for S24_3LE, S24_LE, S32_LE and FLOAT_LE, and use a virtual MU_LAW PCM to exercise actual unconstrained negotiation.  Stock `aplay` reported the expected interleaved MMAP and S16_LE application setup with that virtual slave.  The fake-TV test verifies native selection with no ALSA link, lock, owner record or service command.  These results do not verify hardware playback on additional endpoints or firmware.

The reviewed system ALSA digests and include paths, stock libasound/player identity, native systemprofile switch, and checked LG service scope remain prerequisites for conversion.  Support for a different ALSA schema or service layout needs independent evidence about config precedence, PCM arguments, service behavior and safe recovery.

## Production code and lifecycle simplification

The app can begin from a working, readable non-USB Sound Out, records it via the app's existing previous-output helper, and checks that it stays selected until the gate is ready.  The foreground diagnostic retains its eARC start and fixed conversion profile for hardware comparison.  The app loads no PCM inspection, timeout or foreground recovery code.  The existing application watcher and the explicit ownership and restart boundaries still apply.

Service validation batches each unit's layout properties into one request.  The two active-service identity checks share one parser.  Full executable, environment, namespace and mapped-library verification stays at preflight, immediately after the checked restart and at restoration.  Between those checks, one-shot transitions verify the active invocation pair and endpoint snapshot.  Neither transition nor diagnostic changes add a production process or a recurring command.

Measured against the Phase 4 recovery checkpoint by physical shell lines, the two ALSA files on the production load path went from 1,146 to 1,030 lines (`session.sh` 906 to 734, `compat.sh` 240 to 296).  Including `usb-audio.sh`, the production load path went from 3,368 to 3,260.  The separate foreground-only `trial.sh` is 227 lines, most of which previously lived in the shared session file.  Retaining the diagnostic and adding generic eligibility and probe checks grows the combined shell sources by 119 lines.  These counts exclude tests and documentation.

## C3 preflight diagnostics

The owner and reviewer examined the stock C3 read-only after `98422fa`.  The stock glibc loader could list `aplay` dependencies.  Its `/lib` libasound alias and the audio service's `/usr/lib` alias resolved to the same filesystem device and inode.  The controller now compares loader and library identities with the daemon maps and accepts the observed BSP search path.  Both service units were under `/etc/systemd/system`, with the expected restart dependency, empty drop-ins and no reload pending.

The reviewed master reads LG's system ALSA file and two stock PulseAudio include symlinks ahead of the root user's configuration.  The three files leave `pcm.hw` and `pcm.plughw` alone.  The C3 profile checks their exact digests and include targets.  The master-only path remains available for reviewed layouts with empty optional config locations.  The profile does not infer trust from read-only mounts.  The USB dongle did not enumerate during these initial diagnostics.

After `6b20fa3`, owner-run read-only diagnostics found that the C3 maps reported device `00:2d` for the stock loader, libasound and libsystrim, while their filesystem paths reported device 48.  The mapped file references under `/proc/PID/map_files` reported the same device and inode as the stock files.  Preflight compares each segment through those references when the directory is present.  It requires both conventional maps fields to match when the directory is absent, and rejects an unverified reference or a deleted mapping.

The root SSH session inherited LG's BSP library search path.  The dependency check and the service-session probe run the same stock loader and player with fresh child environments.  The probe adds its temporary ALSA settings to that environment.  The standalone probe also clears inherited library search paths for playback.  The subsequent owner trial of `4f8fd8c` passed preflight and the standalone probe.

Read-only preflight at `07c7401519d140c6a939df477331c601b86b9ac9` stopped before activation.  The C3's `/run` had changed from root-owned mode 755 to UID 6089, GID 5000, mode 555 during normal operation.  SSH, PID 1 and audiooutputd saw the same metadata.  The reason for the change is unknown.  The four reviewed ALSA hashes still matched and the owner found no custom configuration or active experimental session.

The owner confirmed that `/tmp` is a writable root-owned tmpfs with mode 1777.  The experimental controller now uses `/tmp/ua-alsa` for its private lock and session state.  This keeps it separate from the app's removable `/tmp/usb-audio` directory.  The fixture models the changed `/run` metadata and verifies that read-only preflight leaves the runtime absent, that conflicting paths are rejected and that the lock inode survives restoration.  The controller reports earlier `/run` recovery state for review.  The subsequent `3d481f2` trial validated the new runtime directory on the TV.

## Why the authorization changed

- **Earlier result, offline and source evidence.** The optional ALSA hook was consumed on first eligible lookup.  A lookup before publication stayed raw, and deleting the file after successful loading did not revoke the cached definition.  Hook-loaded paths did not give ALSA's top-level configuration cache a file to watch.  The original invocation gate still isolated a newly started service.
- **New source evidence.** In ALSA 1.2.11, `snd_pcm_open` reaches `snd_config_search_definition`.  That function expands a definition under the config lock.  `snd_func_refer` with `file` opens and merges the file during expansion.  Opening or parsing that file can fail before the inner function's default is reached.  The outer `refer` sees the failed candidate expansion and returns the raw hardware definition.  Replacing the entire `ua_alsa_gate` subtree on every successful read removes old invocation entries, while a sibling entry or merge-only update would leave them available.  See [PCM opening](https://github.com/alsa-project/alsa-lib/blob/v1.2.11/src/pcm/pcm.c), [configuration expansion and loading](https://github.com/alsa-project/alsa-lib/blob/v1.2.11/src/conf.c), and [refer and card lookup](https://github.com/alsa-project/alsa-lib/blob/v1.2.11/src/confmisc.c).
- **Offline evidence.** In one process, a disarmed candidate resolved as raw, authorization made it resolve as a playback plug, and an atomic disarm or new invocation replaced the decision at the next lookup.  Missing or malformed gate files traversed the outer fallback even after a successful authorization.  The original card, device and subdevice arguments and environment defaults were exercised.  The resolved capture branch was inline hardware.  Authorized tests modeled the kernel's card ID and card number.  No real PCM, audio daemon or capture stream was opened.
- **Lifecycle decision.** Stage inert, restart the verified pair once, then publish for the fresh invocation before native enablement and rediscovery.  An early lookup no longer consumes authorization.  Dynamic revocation changes later resolutions, not an already open PCM.  Restoration therefore includes checked handback, config removal and one service restart to clear the leading services' caches and handles.  An ambiguous restart stops automatic restart attempts.

## Startup evidence

- On December 18 the owner's C3 trial at `7d436ce` found the same kernel `boot_id` across real reboots.  The opted-in A7P and saved eARC route survived.  The hook rejected the new boot as the old one while the record was still ready, the owned link was dangling, and the volatile session was gone.  systemd reported an epoch-era userspace timestamp.  The repair uses an application-generated token in the protected tmpfs runtime with independent expired-session checks before resuming or skipping a restoration restart.
- The first candidate uses the production idle, ownership, link and gate predicates in the startup lifecycle fixtures.  The TV's service and profile operations are simulated.  Coverage includes a saved USB route, eARC, LG falling back during the restart, an absent dongle followed by explicit resume, a different device, a native-compatible device, ambiguous endpoints, a foreign shared owner or link, and an uncertain restart.  The C3 reboot trial remains open.
- The owner observed that the synthetic USB add event during manual activation selects USB on the C3.  Natural reconnects work in an already armed invocation.  Whether starting with the dongle present and enabling the native switch without that event preserves eARC and lets LG restore USB is still a C3 hardware question.
- In throwaway Podman with the stock libasound 1.2.14 master configuration, a process first loaded ALSA with `~/.asoundrc` absent or pointing to a missing target.  After publishing the target, `snd_config_update()` returned zero and a marker in the user file remained absent in both cases.  After freeing and loading its configuration again, the process saw the marker.  This models the startup link and ALSA cache, with no hardware PCM or LG service involved.  It gives a reason to keep the checked restart for boot conversion with the current volatile override.  The existing PCM-open gate tests cover a separate case where the main override is already loaded.

## Hotplug design and compatibility limits

An earlier manually configured C3 session recovered playback after unplug and replug without rediscovery.  The Nova 7P returned with the same ALSA ID and index and audiooutputd kept ownership.  That supports LG's ability to reconnect naturally.  It did not test the controller's revocation, identity checks or card renumbering.

The owner found that the C3's Nova 7P does not expose a usable USB serial under the rules at `856a29390f1ad591d087e149898b0d269f08dd2a`.  The later `3d481f2` trial verified serial-less reauthorization and manual playback recovery.

At the `3d481f2` checkpoint, the controller polled the USB connection and disarmed on a changed snapshot.  It rechecked the port, device IDs, optional serial, layout and current index before republishing.  That produced the activation-order problem observed on reconnect.

The approved first-open rule publishes once for the verified audiooutputd invocation.  The cached override dispatches device-zero requests through its invocation gate and resolves the live card ID and driver before selecting the plug.  Numeric ALSA card aliases allow renumbering without publication.  The matching plug requires a S24_3LE stereo 48 kHz hardware leg, and its capture path goes to raw hardware.  A different invocation, different ALSA card ID or driver, and other PCM device numbers use raw hardware.  A replacement that exposes the same ALSA ID and USB Audio driver can qualify if it supports the fixed format.

The foreground loop now reads both invocation IDs and observes the matching card index and PCM for evidence and running-stream checks.  The layout check, connection snapshot and sysfs path are needed for the initial probe and existing activation rediscovery.  The reconnect loop no longer starts endpoint probes, compares port or serial metadata, rewrites the gate or rescans the service mappings.  Full service and mapping checks remain around activation and restoration.  LG handles reconnect routing.  The rule affects new opens, so a retained PCM handle or a lookup before the card control device is ready remains a hardware validation question.

The main global effect is overriding the named `pcm.hw` for root clients that read the user ALSA file.  The fallback reproduces the trial defaults.  An independently reviewed master digest, conflict checks, service namespace and environment checks, and a positive probe with the matching libasound are prerequisites for exposure.  These checks cannot guarantee all custom argument forms or unrelated root clients behave the same.  The gate is operational isolation within one systemd invocation.

Before the hotplug change, configuration tests passed on ALSA 1.2.8, 1.2.11 built from upstream source, and 1.2.14.  This establishes no absolute minimum version.

The C3 webOS 26 setup is the only TV feasibility case.  Other webOS 26 firmware with the native systemprofile switch is a candidate subject to service, namespace and runtime checks.  The repository's [firmware audit](../firmware-audit.md) found native USB through configd on surveyed webOS 22 to 25 TVs.  Supporting those TVs would require a separate native-switch lifecycle review, and their service and ALSA capabilities remain unvalidated.  The surveyed webOS 4 to 6 firmware lacks LG's `usb_speaker` output, so this native backend is unavailable there.  Those systems can continue to use the copier.

The first-open revision passed 15 cases each on libasound 1.2.11 and 1.2.14.  The tests model the control-device results and use virtual PCM plugins to verify that playback negotiation succeeds with the fixed hardware format available and fails when the downstream PCM cannot accept it.  The 30 controller cases passed under BusyBox, dash and Bash with mocked service, PCM and USB events.  The 119-case fake-TV regression suite passed under the same shells.  App assembly, translation and signing checks passed offline.
