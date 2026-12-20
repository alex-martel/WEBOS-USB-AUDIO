# Upstream PR draft

**Title**  Experimental Native LG USB playback with ALSA compatibility

## What this changes

Adds an experimental option to Native LG for reviewed webOS 26 systems and a single USB playback endpoint that may need format conversion.  The app uses stock ALSA to convert playback for the verified audio service invocation.  Capture and unrelated PCM requests keep their raw behavior.  A device that advertises LG's native format uses the ordinary Native LG path.

Activation asks before restarting LG's paired audio services.  Startup resume asks separately and checks the approved device.  The pinned recovery copy can restore stock audio after an external uninstall or replacement.  The app requires Off before a signed in-app update.  The package contains the ALSA support files.

## How it was tested

- [x] BusyBox, dash and Bash each passed 142 fake-TV app tests and 53 ALSA lifecycle cases at `0bab1b6`.
- [x] The 21 configuration and probe cases passed with libasound 1.2.8 and 1.2.14.  ShellCheck, translations, the signing check, the IPK build and 12 packaged browser scenarios passed.
- [x] The owner reported all nine C3 functional scenarios passed on `0bab1b6d8f76435b961073542b1d06a37dbf54da`.  The TV was an LG OLED65C3PUA running webOS 26 (11.2.0-3711) and firmware 43.21.96, using ALSA 1.2.11 and a SteelSeries Arctis Nova 7P dongle.
- [ ] Record the owner-run package results, IPK checksums and observed restart counts after the [package validation](package-validation.md).  Report any blocked or unverified cases.
- [ ] Record verification against the exact upstream submission tree after checking the target base.

On the tested C3, USB volume returned to 10 on manual reactivation after a reboot without startup consent and on explicit Resume after an absent-dongle boot.  Normal hotplug and automatic startup preserved volume.  The owner accepted these limitations.  See the [hardware findings](findings.md).

## AI use

AI coding agents assisted with implementation, tests and documentation.  The owner ran the C3 functional tests.  Independent review of the remaining package procedure and the owner's package results are pending.
