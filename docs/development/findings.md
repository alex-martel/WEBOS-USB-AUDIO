# ALSA compatibility findings

## TV evidence

The review target is the owner's LG OLED65C3PUA, firmware 43.21.96, webOS 26 (11.2.0-3711), ALSA 1.2.11, with Hearth, a SteelSeries Arctis Nova 7P dongle and an SC9S soundbar over eARC.

| Checkpoint | Owner-observed result |
| --- | --- |
| `d3ba47e` | Foreground trial verified native S24_3LE stereo at 48 kHz with MMAP_INTERLEAVED, remote volume, idle and pause, switching, and flicker-free restoration. |
| `3d481f2` | Hotplug authorization could arrive after LG opened a raw PCM.  That handle stayed unconfigured.  Cycling eARC to USB worked.  A synthetic add alone did not repair the retained handle. |
| `b44e0f0a292ae72e3708256a3a27e1d3fdd1c753` | Invocation-scoped PCM-open authorization recovered automatically through three natural replug cycles. |
| `a2bc85bbfbcd6f34e8ee71d57124367b319126a5` | Development checkout recovered an interrupted activation with propagated profile mounts, then passed generic negotiation, playback after SSH exit, natural reconnects and Off. |
| `2e5d708e8cc7978274cd973ecc230c5610ef1168` | Packaged app activation, consent, audible playback, natural reconnects and explicit Off with eARC restoration passed. |
| `4e5ca639ed36c08f55f66966e4f2abc91baa8723` | Legacy recovery and two distinct app generations across reboots with a repeating kernel boot ID passed.  Boot activation kept eARC and recorded a later selection of USB.  USB was initially greyed out and physical replug restored audible playback.  Manual activation selected USB.  The next boot, with USB saved, stopped during service preflight at phase prepared. |
| `7dd6ab1f3623c9e2eabf2243f43f138ecf2444ed` | Manual activation and startup preserved eARC, and USB was immediately selectable without replug.  Boot with USB saved passed the conversion probe, then stopped at phase loaded with LG on TV Speaker.  Status showed recovery while a separate startup transaction was still running. |
| `5967480f6c4260de8bd591e03c6c270b89c27eb5` / `892ca9b86be0f09c42a66774c33fbc39d586a6e3` | Reboot without startup consent left USB off and kept eARC.  Reboot with USB selected resumed conversion and restored USB at volume 35.  The first manual activation after an unconsented reboot stopped at phase loaded as LG moved from eARC to TV Speaker.  Manual activation succeeded after recovery and retry.  Two physical reconnects returned USB volume at 10. |
| `786b192f88c9583a16fb01626200dece58e2fc9f` | Earlier owner-validated C3 checkpoint.  First manual activation after reboot without startup consent succeeded.  Physical reconnect preserved USB volume.  Boot with the dongle absent showed Waiting for USB and left working TV Speaker audio.  Explicit Resume after insertion restored USB Sound Out automatically.  Off returned to eARC. |
| `0bab1b6d8f76435b961073542b1d06a37dbf54da` | Latest owner-validated C3 checkpoint.  All nine functional regression scenarios passed.  USB volume returned to 10 on manual reactivation after reboot without startup consent and on explicit Resume after boot with the dongle absent.  Normal hotplug and automatic startup preserved USB volume.  The owner accepted both resets as current limitations. |

The earlier failed boot logged `Terminated` and `The stock audio service or restart scope could not be verified.`  The owned link was absent and only the lock and generation remained in the volatile directory.  Both audio services were active at the later check.  A timed-out query during boot is one possibility.  The exact failing query and whether its timeout caused the failure are unconfirmed.

A prior C3 trial established that a targeted USB add can select USB.  The updated design sends one targeted add after authorization, then uses the existing volume-safe route helper to restore the manual starting route or saved startup route when appropriate.  Readiness can retry the read-only service checks before any restart intent is written.  The redirect after the restart uses a fresh routing observation.  A transition from one non-USB output to another can occur during LG’s restart.  The old startup idle predicate could reject that transition even with the correct endpoint, link and owner.  The new predicate checks native ownership independently of Sound Out.  USB selection uses the same LG setting as explicit Use and leaves USB volume to LG.  Fallback handback stays volume-limited.  The owner observed USB sometimes at 10, which the old shared handback helper could set when restoring USB.  The precise cause of every reported reset is unconfirmed.

The manual failure is consistent with the old manual-only route assertion after restart.  The exact failure message was unavailable.  The updated lifecycle checks the manual starting route before restart and uses the same post-restart routing logic for manual and startup activation.

Both physical hotplug logs showed `volume-safe 35 -> 10` before `sound-restored tv_speaker -> external_arc`.  This confirms an app volume write during the intermediate route.  Whether it modified the remembered USB value through LG's audio stack remains inferred.  Handback now protects the final output, including TV Speaker when it remains the fallback.

## Startup evidence

The C3 reported an identical `boot_id` across actual reboots at `7d436ce`.  The protected tmpfs generation in `4e5ca63` resolved that case.  A missing token in a retained recovery runtime stops the transaction.  Absence of live session state and the stock native switch are verified before treating previous state as expired.  Normal Off retains the lock and generation.

In stock libasound 1.2.14, publishing a missing or dangling user configuration after its first lookup did not refresh the already loaded top-level tree.  A fresh configuration load saw it.  That supports keeping the checked restart for the current volatile override.  The dynamic authorization file is evaluated separately at PCM-open time.

## Compatibility and safety limits

- The generic probe checks the complete S16_LE stereo 48 kHz native tuple in one USB playback alternate setting.  A native match uses stock Native LG.  The isolated ALSA plug probe reports whether the expected playback parameters worked.  Its result is advisory.  Device zero is the reviewed LG target.
- The override reuses stock libasound and matches the authorized invocation, live ALSA card ID and USB Audio driver.  Capture and unrelated PCMs retain raw access.  A device presenting the same card ID and driver during an armed invocation can enter the same plug.  Boot resume verifies the approved card, vendor and product.
- The reviewed ALSA master and include fingerprints remain required.  A passing probe alone cannot establish safe global load order or that other PCM definitions are preserved.  Activation still checks the restart scope, stock service executables, mapped libasound, and the reviewed configuration in the daemon’s filesystem view.
- Service checks use the stock executables, the actual mappings and the daemon's view of the configuration paths.  The loaded units must directly start the stock services and have the reviewed restart dependency, without drop-ins, pending reloads or extra start and stop commands.  LG's optional mapped preload is accepted.  The library search path is no longer an eligibility test.  The rate-limit wait still uses the manager's reported seconds or milliseconds interval.
- Current C3 evidence applies to the listed firmware and playback device.  Saved USB startup and a working fallback with absent USB and late insertion are validated at the checkpoints above.  Preserving eARC specifically while USB is absent remains unvalidated and TV Speaker is acceptable.  Other firmware and devices, capture, mute edge cases, power loss, and packaged uninstall, replacement and recovery still need owner validation.  See the [package procedure](package-validation.md).

## Configuration eligibility experiments

The [libasound tests](../../tests/alsa-config.py) compare an isolated probe configuration with a service-style load through a system file and a linked user file.  With the matching hook and stock PCM arguments, both card-name and numeric device-zero opens reach the playback plug.  Unrelated `hw` requests, the default PCM and a separate named PCM resolve as they do without the overlay.  The test verifies the raw capture card, device and subdevice, then uses ALSA's file plugin in place of the kernel PCM to verify that capture returns the original sample bytes.  USB card-control results and hardware are modeled.

Two counterexamples passed on libasound 1.2.8 and 1.2.14.  Inline playback works even when the master ignores the user's link.  Playback also works when the override silently changes an unrelated `hw` request's default device from 7 to 3.  A capability check would need the daemon's effective config loading, PCM arguments and defaults, raw capture, and preservation of unrelated definitions.  Production still requires all four reviewed hashes.

The retired foreground controller, additional diagnostic tests and historical experiments remain available in [the preceding checkpoint](https://github.com/alex-martel/WEBOS-USB-AUDIO/tree/4e5ca639ed36c08f55f66966e4f2abc91baa8723/alsa).  The standalone probe and production lifecycle tests remain in this branch.
