# AGENTS.md

Instructions for AI coding agents (Claude Code, Codex, Cursor, Copilot and others) working in this repository.  Read [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md) too: SECURITY.md lists everything the app is allowed to do as root.  The full guide, with where things go and how to test without a TV, is [docs/ai/GUIDE.md](docs/ai/GUIDE.md); `sh scripts/ai-context.sh` builds it into one file with every function in the script.

- `usb-audio.sh` is plain POSIX `sh` that runs as root under busybox on the TV.  No bashisms (`[[ ]]`, arrays, `local`, `echo -e`), no `A && B || C` (use `if`), and don't let a pipe close early (`head`, or `awk` with `exit`): GitHub's runners ignore SIGPIPE, and the writer's error lands in the output.  Use `awk 'NR == 1'`.
- `ua.js` is the script's helper for configd's answers and LG's saved settings file.  It's ES5 for the TV's old Node.js: no `let`, `const`, arrow functions or template literals.
- Everything the script reads goes through the paths at the top, so the tests can move them under `UA_ROOT`.  `luna-send`, `modprobe`, `paplay`, `nyx-cmd` and `uname` go through `UA_LUNA`, `UA_MODPROBE`, `UA_PAPLAY`, `UA_NYX` and `UA_UNAME`.  Every `luna-send` reads `< /dev/null`: on the TV it otherwise eats the script's input.
- On webOS 26 (`MODE=profile`) the switch is systemprofile's `audioRenderer.enableUsbSoundOutput`, turned on only through the RAM copy in `sp_on`/`sp_off`.  Never write the real `/var/webos-profile`.
- `profile.list` is read by about a dozen LG services.  Always write the live list plus or minus `usbSoundOutput`, every other entry kept in order (`with_flag`, `without_flag`), never a list made up.  Never add `gaming`.  Never take the name out of a list where LG ships it (`stock_get`).
- LG's saved settings file (`/var/preferences/configd_factory_db.json`) is only ever changed through `clean_override`: backed up, checked, only USB Audio's own entry removed, moved into place in one step.  Don't write it any other way.
- Never switch Sound Out by itself, except the cases SECURITY.md lists: `use`, `off` (back to the previous output first), the unplug watcher putting the previous output back, and USB only (headphone output where LG has it without a jack, and back, never loud, only if it is still headphone).
- The shared switch with TiviBro is a contract ([docs/shared-switch.md](docs/shared-switch.md)): `off` removes only its own owner line, and never treat a missing app folder as an uninstall unless `app_gone` agrees.
- The only network request is the update check (`update.js`), and it must only accept a manifest signed with a key in `update.js` (the release key or its backup).  Don't add keys, loosen that check, or add any other request.  Never commit a private key: `node tests/check-signing.js` fails if one is in the repository.
- The TV app (`webos-app/src/`) is plain ES5.  App text goes through `T()`, with its translation in every language of `webos-app/src/i18n.js` (`node tests/check-i18n.js` checks).  A message the script prints after an action needs a pattern in each `*Script` list there.
- Text people read: plain words, two spaces between sentences, no em dashes.
- Before you finish: `sh tests/run.sh busybox` (and `dash`, `bash`), `shellcheck -s sh` and `node tests/check-signing.js` pass, a test covers the change, and `CHANGELOG.md` and `README.md` cover anything a user would notice.
- Don't bump `VERSION`, tag, or publish releases.  The maintainer does that.
- Say in the pull request that AI was used, and test on a real TV (model and webOS version).

## Development fork safeguards

Read [the evidence](docs/development/findings.md) and [the plan](docs/development/roadmap.md) before compatibility work.  Work incrementally, explain design decisions and report findings before implementation.  Prefer small, reviewable changes and reproducible builds.  These rules grant no additional root privileges and never replace sandbox or execution approvals.

- Stay offline from the TV by default.  Obtain explicit approval for SSH and separately for deployment.  Get approval before committing or pushing.
- Never modify firmware partitions, bootloader, kernel, original LG binaries or original units.  Never preload globally, change critical boot ordering, make startup depend on our code or introduce unbounded restart loops.  The [controlled restart policy](docs/development/recovery.md#production-recovery-decision) is approved for architecture only.  Upstream security acceptance is pending.  Deployment and TV restarts need separate explicit approval.  Allow at most one restoration attempt after failed activation, then report failure and stop.  No compatibility restart on Off or uninstall if never activated or already removed.
- For approved experiments use only temporary files in /run and /tmp, with root-controlled paths.  Preserve LG's environment and every existing preload in order.  Limit any future preload to audiooutputd.  Prefer delayed work after normal startup.  Leave normal audio available on failure and document explicit rollback before testing.
- Keep research/ private and ignored.  Never stage, force-add, commit, upload, package or publish its contents or proprietary LG binaries.  Review the original prototype before reproducing or modifying it.  Keep distributable work outside research/ with complete source, reproducible build instructions and automated tests.
- Preserve native Sound Out, remote volume, mute, hotplug and HDMI eARC.  Keep native volume scaling and do not intercept mixer functions.  Verify independent volume retention and safe fallback before accepting high USB settings.  Never set a high volume automatically.

## Keeping the fork understandable

- Treat simplicity, maintainability and safety as requirements.  Reuse upstream discovery, controls and cleanup.  Keep the initial feature manual and temporary.  Preserve useful tests but pause new recovery models until there is a concrete production design to test.

- Record confirmed observations and their source in [findings.md](docs/development/findings.md).  Label reports, hypotheses and synthetic results separately.  Update [roadmap.md](docs/development/roadmap.md) with decisions, progress and outstanding work when a milestone changes.
- Keep the [detection contract](docs/development/detection.md) aligned with the tests.  Keep the [historical build](docs/development/historical-build.md) separate from production choices.  The offline tools stay out of the TV package.
- Keep compatibility optional, off by default and independent of native USB Audio.  Check the process ABI and service scope.  Use complete playback tuples for recommendations only.  Require explicit opt-in and a confirmed USB playback endpoint for native routing.  Prior testing is informational.  Missing technical evidence blocks activation.  Keep user preference, loading, redirection and initialization recovery separate.
- Minimize interception across TV models and firmware.  For the initial design, hook at most `snd_pcm_open` in audiooutputd.  Leave LG internals, PCM negotiation, sample processing and mixer calls alone.  If the required evidence is unavailable, pass through unchanged and discuss the limitation before expanding scope.
- Run the five Node checks listed in the roadmap alongside the upstream checks.  For native changes run the [isolated ARM32 checks](native/README.md) too.  Use synthetic inputs in CI.  Never infer hardware success from a fixture.
- When commits are authorized, keep each focused on one change with its tests.  Use short descriptive subjects, stage explicit paths and inspect the staged diff.  Leave unrelated edits alone.  Local commits do not authorize a push.
