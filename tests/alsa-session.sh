#!/bin/sh
# Exercise the controller with real files and fake LG, systemd and USB state.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TEST_ROOT=$(mktemp -d)
trap 'rm -rf "$TEST_ROOT"' EXIT
umask 077
passed=0

die() { printf '%s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }
record() { printf '%s\n' "$*" >> "$R/trace"; }
alsa_recovery_pending() { [ -e "$ALSA_RECORD" ] || [ -L "$ALSA_RECORD" ]; }

load_controller() {
    # shellcheck source=alsa/trial.sh
    . "$HERE/alsa/trial.sh"
}

# Exercise the production hook and route helpers without starting the app CLI.
sed -n '/^hook_write() {/,/^hook_remove() {/p; /^alsa_recovery_copy() (/,/^)/p; /^alsa_save_sound_out() (/,/^)/p' \
    "$HERE/usb-audio.sh" > "$TEST_ROOT/hook-helpers"
# shellcheck source=/dev/null
. "$TEST_ROOT/hook-helpers"

setup() {
    R="$TEST_ROOT/$1"
    ALSA_RUNTIME="$R/tmp/ua-alsa"
    ALSA_SESSION="$ALSA_RUNTIME/session"
    ALSA_LEGACY_SESSION="$R/run/ua-alsa-session"
    DATA="$R/data"
    ALSA_RECORD="$DATA/alsa-compat"
    SP_SRC='usb-audio-profile'
    OWNERS="$R/owners"
    ADDED="$DATA/added"
    PREV="$DATA/prev-output"
    HOOK="$R/50-usb-audio"
    MODE=profile
    MOUNTS="$R/mounts"
    ASOUND="$R/asound"
    mkdir -p "$R/run" "$R/tmp" "$R/home/root" "$R/proc/sys/kernel/random" "$R/usr/share/alsa" "$R/usr/bin" "$ASOUND"
    chmod 555 "$R/run"
    chmod 1777 "$R/tmp"
    printf '#!/bin/sh\nexit 1\n' > "$R/usr/bin/aplay"
    chmod +x "$R/usr/bin/aplay"
    PATH="$R/usr/bin:$PATH"
    stock="$R/usr/share/alsa/alsa.conf"
    printf '%s\n' '# stock placeholder' > "$stock"
    printf '%s\n' 'aabb1122-aabb-1122-aabb-aabb1122aabb' > "$R/proc/sys/kernel/random/uuid"
    printf '%s\n' '00000000-0000-0000-0000-000000000001' > "$R/proc/sys/kernel/random/boot_id"
    printf '%s\n' '10.00 10.00' > "$R/proc/uptime"
    printf 'tmpfs %s/tmp tmpfs rw,relatime 0 0\n' "$R" > "$MOUNTS"
    printf 'external_arc\n' > "$R/route"
    printf '1\n' > "$R/invocation"
    printf '1\n' > "$R/pair-invocation"
    printf '1\n' > "$R/endpoint"
    printf '2\n' > "$R/index"
    mkdir "$ASOUND/card2"
    printf 'A7P\n' > "$ASOUND/card2/id"
    printf '%s\n' "$R/sys/devices/trial/interface" > "$R/interface"
    : > "$R/trace"
    digest=$(sha256sum "$stock" | awk '{print $1}')
    load_controller
    fixture_uid=$(id -u)
    # The fake TV runs without root. Preserve real modes and inode checks.
    stat() {
        if [ "$1" = -c ] && [ "$2" = '%u %a' ]; then
            case "$3" in
                "$R/run"|"${foreign_path:-/not-a-fixture}") printf '6089 %s\n' "$(command stat -c %a "$3")"; return ;;
                "$R"/*)
                    metadata=$(command stat "$@") || return 1
                    case "$metadata" in
                        "$fixture_uid "*) printf '0 %s\n' "${metadata#* }"; return ;;
                    esac
                    ;;
            esac
        fi
        command stat "$@"
    }
    is_root() { return 0; }
    LUNA=false
    alsa_dir_ok() { [ -d "$1" ] && [ ! -L "$1" ]; }
    alsa_scope() { [ ! -f "$R/bad-scope" ] && [ ! -f "$R/service-starting" ]; }
    alsa_quiet() { return 0; }
    alsa_player_loader() { printf '%s\n' "$R/lib/ld-linux.so.3"; }
    alsa_running() {
        i=$(cat "$R/invocation")
        pid=$i
        if [ "$pid" = 1 ]; then pid=101; fi
        printf '%s %032d 123 %s %032d\n' "$pid" "$i" "$(alsa_boot_generation || say none)" "$(cat "$R/pair-invocation")"
    }
    alsa_ctl() {
        case "$1" in
            restart)
                if [ -f "$ALSA_SESSION/restoring" ] || grep -Eq ' restoring( |$)' "$ALSA_RECORD" 2>/dev/null; then
                    record restore-restart
                    [ ! -e "$alsa_link" ] && [ ! -L "$alsa_link" ] || return 1
                    [ "$case_name" != restore-fails ] && [ ! -f "$R/fail-restore" ] || return 1
                else
                    record activation-restart
                    [ "$(cat "$ALSA_SESSION/gate.conf")" = '!ua_alsa_gate {}' ] &&
                        [ -L "$alsa_link" ] && [ "$case_name" != restart-fails ] &&
                        [ ! -f "$R/fail-activation" ] || return 1
                    if [ -f "$R/app-test" ]; then grep -Eq ' activating( |$)' "$ALSA_RECORD" || return 1; fi
                    case "$case_name" in
                        app-hook-replaced) printf 'S=%s\nexit 99\n' "$ALSA_SCRIPT" > "$HOOK" ;;
                        app-native-changed) : > "$R/native-live" ;;
                        startup-fallback) if [ -f "$R/rebooted" ]; then printf 'external_arc\n' > "$R/route"; fi ;;
                        app-generation-changed) printf 'g33333333333333333333333333333333\n' > "$ALSA_RUNTIME/generation" ;;
                    esac
                fi
                old=$(cat "$R/invocation")
                printf '%s\n' "$((old + 1))" > "$R/invocation"
                old=$(cat "$R/pair-invocation")
                printf '%s\n' "$((old + 1))" > "$R/pair-invocation"
                ;;
            show)
                [ ! -f "$R/unreadable-service" ] || return 1
                case "$3:$4:$5:${6:-}" in
                    -p:MainPID:-p:InvocationID)
                        pid=$(cat "$R/invocation")
                        if [ "$pid" = 1 ]; then pid=101; fi
                        printf 'MainPID=%s\nActiveState=active\nInvocationID=' "$pid"
                        ;;
                    -p:InvocationID:--value:) ;;
                    *) return 1 ;;
                esac
                case "$2" in
                    audiooutputd.service) printf '%032d\n' "$(cat "$R/invocation")" ;;
                    audiod.service) printf '%032d\n' "$(cat "$R/pair-invocation")" ;;
                    *) return 1 ;;
                esac
                ;;
            is-active) return 0 ;;
            *) return 1 ;;
        esac
    }
    alsa_find_index() {
        found=$(cat "$R/index")
        case "$found" in [0-9]|[1-9][0-9]) printf '%s\n' "$found" ;; *) return 1 ;; esac
    }
    alsa_endpoint() {
        [ "$(alsa_find_index)" = "$alsa_index" ] || return 1
        if [ -f "$R/app-test" ]; then
            if [ -f "$R/native-tuple" ]; then printf 'native\n'; else printf 'convert\n'; fi
        fi
        cat "$R/endpoint" "$R/interface"
    }
    sound_get() { cat "$R/route"; }
    is_usb() { [ "$1" = usb_speaker ]; }
    sound_handback() { record "handback $1"; printf '%s\n' "$1" > "$R/route"; }
    sp_live() {
        LIVE=''
        if [ -f "$R/native-live" ] || [ -f "$R/mounted" ]; then LIVE=usbSoundOutput; fi
    }
    check_all() { STOCK='' KERNEL=ready; sp_live; }
    sp_mounted() { return 1; }
    watch_pid() { return 1; }
    sp_on() {
        record profile-on
        case "$case_name" in interrupted|app-interrupted-native) exit 130 ;; esac
        if [ -f "$R/app-test" ]; then
            grep -Eq ' native( |$)' "$ALSA_RECORD" && [ -f "$ADDED" ] && [ "$(owners)" = "$APP_ID" ] || return 1
        fi
        grep -Fq "i$(printf '%032d' "$(cat "$R/invocation")") {" "$ALSA_SESSION/gate.conf" &&
            [ "$case_name" != profile-fails ] || return 1
        : > "$R/mounted"
    }
    sp_off() { rm -f "$R/mounted"; record profile-off; }
    owners() { if [ -f "$OWNERS" ]; then cat "$OWNERS"; fi; }
    copying() { return 1; }
    copy_pid() { return 1; }
    sleep() {
        if [ -f "$R/service-starting" ]; then rm "$R/service-starting"; record wait-ready; fi
        if [ "$1" = 2 ]; then printf '910.00 0.00\n' > "$R/proc/uptime"; fi
    }
    timeout() {
        shift
        [ "$1:$2:$3:$4" = "udevadm:trigger:--action=add:$R/sys/devices/trial/interface" ] || return 1
        record rediscover
        if [ -f "$R/app-test" ]; then
            grep -Fq "i$(printf '%032d' "$(cat "$R/invocation")") {" "$ALSA_SESSION/gate.conf" || return 1
        fi
        if [ "$case_name" != startup-fallback ] || [ ! -f "$R/rebooted" ]; then printf 'usb_speaker\n' > "$R/route"; fi
        case "$case_name" in
            endpoint-changes) printf '2\n' > "$R/endpoint" ;;
            unexpected-restart) printf '3\n' > "$R/invocation" ;;
            udev-fails) return 1 ;;
        esac
    }
    # Intercept the playback test while running the real configuration CLI.
    sh() {
        if [ "$2" = probe-with-loader ]; then
            [ "$5" = "$R/lib/ld-linux.so.3" ] && [ "$6" = "$R/usr/bin/aplay" ] || return 1
            if [ -f "$R/app-test" ] && [ "$7" != auto ]; then return 1; fi
            record probe
            [ ! -f "$R/fail-probe" ]
        else command sh "$@"; fi
    }
}

check() {
    if ! "$@"; then die "$case_name failed.  See $R/output and $R/trace for this run."; fi
}
missing() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
expect_trace() { [ "$(cat "$R/trace")" = "$1" ]; }

pcm_fixture() {
    pcm="$ASOUND/card${5:-2}/pcm0p/sub0"
    mkdir -p "$pcm"
    printf 'state: RUNNING\nowner_pid   : %s\n' "$1" > "$pcm/status"
    printf 'access: MMAP_INTERLEAVED\nformat: %s\nchannels: %s\nrate: %s (%s/1)\n' \
        "$2" "$3" "$4" "$4" > "$pcm/hw_params"
}

trace_recovery='probe
activation-restart
profile-on
rediscover
handback external_arc
profile-off
restore-restart'

run_case() {
    case_name=$1
    setup "$case_name"
    case "$case_name" in
        success|restore-fails) alsa_monitor() { record monitor; } ;;
        manual-route)
            alsa_monitor() { printf 'tv_speaker\n' > "$R/route"; }
            ;;
        disconnect|reconnect|renumber|replacement|ambiguous|restart-detached|pair-restart-detached)
            pcm_fixture 2 S24_3LE 2 48000
            samples=0
            sleep() {
                samples=$((samples + 1))
                gate="$ALSA_SESSION/gate.conf"
                case "$samples" in
                    1)
                        cp "$gate" "$R/starting-gate"
                        starting_inode=$(stat -c %i "$gate")
                        : > "$R/index"
                        printf 'external_arc\n' > "$R/route"
                        ;;
                    2)
                        case "$case_name" in
                            reconnect) printf '2\n' > "$R/index" ;;
                            renumber)
                                printf '7\n' > "$R/index"
                                pcm_fixture 2 S24_3LE 2 48000 7
                                printf 'A7P\n' > "$ASOUND/card7/id"
                                ;;
                            replacement)
                                printf '2\n' > "$R/index"
                                printf 'OtherUSB\n' > "$ASOUND/card2/id"
                                pcm_fixture 99 S16_LE 2 48000
                                ;;
                            ambiguous) printf '2\n3\n' > "$R/index" ;;
                            restart-detached) printf '3\n' > "$R/invocation" ;;
                            pair-restart-detached) printf '3\n' > "$R/pair-invocation" ;;
                        esac
                        case "$case_name" in reconnect|renumber|replacement|ambiguous)
                            # LG selects USB naturally after enumeration.
                            printf 'usb_speaker\n' > "$R/route"
                        esac
                        ;;
                    3)
                        case "$case_name" in reconnect|renumber|replacement|ambiguous)
                            check test "$(sound_get)" = usb_speaker ;;
                            *) check test "$(sound_get)" = external_arc ;;
                        esac
                        ;;
                esac
                check cmp -s "$gate" "$R/starting-gate"
                check test "$(stat -c %i "$gate")" = "$starting_inode"
                if [ "$samples" -lt 5 ]; then printf '909.00 0.00\n'
                else printf '910.00 0.00\n'; fi > "$R/proc/uptime"
            }
            ;;
        pcm-idle)
            samples=0
            sleep() {
                samples=$((samples + 1))
                case "$samples" in
                    1) pcm_fixture 99 S16_LE 1 44100; printf 'closed\n' > "$pcm/status" ;;
                    2) printf 'state: SETUP\nowner_pid: 99\n' > "$pcm/status" ;;
                    3) printf 'state: PREPARED\nowner_pid: 99\n' > "$pcm/status" ;;
                    4) printf 'state: RUNNING\n' > "$pcm/status"; printf 'closed\n' > "$pcm/hw_params" ;;
                    5) printf 'state: XRUN\nowner_pid: 99\n' > "$pcm/status" ;;
                esac
                printf '%s\n' "$samples" > "$R/samples"
                if [ "$samples" -lt 9 ]; then printf '909.00 0.00\n'
                else printf '910.00 0.00\n'; fi > "$R/proc/uptime"
            }
            ;;
        pcm-valid|pcm-thread-owner|pcm-bad-rate)
            owner=2
            if [ "$case_name" = pcm-thread-owner ]; then
                owner=42
                mkdir -p "$R/proc/2/task/$owner"
            fi
            pcm_fixture "$owner" S24_3LE 2 48000
            samples=0
            sleep() {
                samples=$((samples + 1))
                if [ "$case_name" = pcm-bad-rate ]; then pcm_fixture 2 S24_3LE 2 44100; fi
                if [ "$samples" -lt 2 ]; then printf '909.00 0.00\n'
                else printf '910.00 0.00\n'; fi > "$R/proc/uptime"
            }
            ;;
        pcm-wrong-owner) pcm_fixture 99 S24_3LE 2 48000 ;;
        pcm-bad-format) pcm_fixture 2 S16_LE 2 48000 ;;
        pcm-bad-channels) pcm_fixture 2 S24_3LE 1 48000 ;;
        dangling) ln -s "$R/unrelated" "$alsa_link" ;;
        user-config) printf 'user config\n' > "$alsa_link" ;;
        scope-changed) : > "$R/bad-scope" ;;
    esac
    rc=0
    # Keep errexit active inside the child when the parent examines its result.
    set +e
    (alsa_lock && alsa_start A7P 2 "$digest") > "$R/output" 2>&1
    rc=$?
    set -e
    case "$case_name" in
        success)
            check test "$rc" = 0
            expected=$(printf '%s\n' "$trace_recovery" | awk '{print} $0=="rediscover" {print "monitor"}')
            check expect_trace "$expected"
            ;;
        unexpected-restart|udev-fails)
            check test "$rc" = 1
            check expect_trace "$trace_recovery"
            ;;
        endpoint-changes)
            check test "$rc" = 0
            check expect_trace "$trace_recovery"
            ;;
        disconnect|reconnect|renumber|replacement|ambiguous|restart-detached|pair-restart-detached)
            case "$case_name" in
                *restart-detached) check test "$rc" = 1 ;;
                *) check test "$rc" = 0 ;;
            esac
            case "$case_name" in
                reconnect|renumber) check test "$(grep -c '^Running USB PCM verified' "$R/output")" = 2 ;;
                *) check test "$(grep -c '^Running USB PCM verified' "$R/output")" = 1 ;;
            esac
            case "$case_name" in
                reconnect|renumber|replacement|ambiguous) check expect_trace "$trace_recovery" ;;
                *) check expect_trace "$(printf '%s\n' "$trace_recovery" | awk '$1!="handback"')" ;;
            esac
            ;;
        pcm-idle)
            check test "$rc" = 0
            check test "$(cat "$R/samples")" = 9
            if grep -q 'Running USB PCM' "$R/output"; then die "Idle PCM produced a diagnostic."; fi
            check expect_trace "$trace_recovery"
            ;;
        pcm-valid|pcm-thread-owner|pcm-bad-rate)
            if [ "$case_name" = pcm-bad-rate ]; then
                check test "$rc" = 1
                check grep -q '^Running USB PCM is incompatible .*rate 44100' "$R/output"
            else check test "$rc" = 0; fi
            check test "$(grep -c '^Running USB PCM verified' "$R/output")" = 1
            check grep -Fxq "Running USB PCM verified (owner PID $owner, S24_3LE, 2 channels, 48000 Hz, access MMAP_INTERLEAVED)." "$R/output"
            check expect_trace "$trace_recovery"
            ;;
        pcm-wrong-owner|pcm-bad-format|pcm-bad-channels)
            check test "$rc" = 1
            if [ "$case_name" = pcm-wrong-owner ]; then
                check grep -q '^Running USB PCM has unexpected owner PID 99' "$R/output"
            else
                check grep -q '^Running USB PCM is incompatible' "$R/output"
            fi
            check expect_trace "$trace_recovery"
            ;;
        manual-route)
            check test "$rc" = 0
            expected=$(printf '%s\n' "$trace_recovery" | awk '$1!="handback"')
            check expect_trace "$expected"
            check test "$(sound_get)" = tv_speaker
            check missing "$ALSA_SESSION"
            check missing "$alsa_link"
            return
            ;;
        profile-fails|interrupted)
            if [ "$case_name" = interrupted ]; then check test "$rc" = 130
            else check test "$rc" = 1; fi
            check expect_trace 'probe
activation-restart
profile-on
profile-off
restore-restart'
            ;;
        restart-fails)
            check test "$rc" = 1
            check expect_trace 'probe
activation-restart'
            check test -f "$ALSA_SESSION/restart"
            check grep -Fxq '!ua_alsa_gate {}' "$ALSA_SESSION/gate.conf"
            check missing "$alsa_link"
            return
            ;;
        restore-fails)
            check test "$rc" = 1
            check test -f "$ALSA_SESSION/restoring"
            check missing "$alsa_link"
            check grep -Fxq '!ua_alsa_gate {}' "$ALSA_SESSION/gate.conf"
            if alsa_restore; then die "A failed restart was retried."; fi
            check test "$(grep -cx restore-restart "$R/trace")" = 1
            return
            ;;
        dangling|user-config|scope-changed)
            check test "$rc" = 1
            check test ! -s "$R/trace"
            check missing "$ALSA_SESSION"
            case "$case_name" in
                dangling) check test "$(readlink "$alsa_link")" = "$R/unrelated" ;;
                user-config) check grep -Fxq 'user config' "$alsa_link" ;;
            esac
            return
            ;;
    esac
    check missing "$ALSA_SESSION"
    check missing "$alsa_link"
    check test "$(sound_get)" = external_arc
}

for test in success manual-route endpoint-changes unexpected-restart udev-fails profile-fails interrupted \
    disconnect reconnect renumber replacement ambiguous restart-detached pair-restart-detached \
    pcm-idle pcm-valid pcm-thread-owner pcm-wrong-owner pcm-bad-format pcm-bad-channels pcm-bad-rate \
    restart-fails restore-fails dangling user-config scope-changed; do
    (run_case "$test")
    passed=$((passed + 1))
    printf 'ok   %s\n' "$test"
done
(
    case_name=runtime_storage
    setup "$case_name"
    mkdir -m 700 "$R/tmp/usb-audio"
    check cmd_alsa_session check A7P 2 "$digest"
    check missing "$ALSA_RUNTIME"
    chmod 777 "$R/tmp"
    if alsa_runtime_ok; then die "A non-sticky /tmp was accepted."; fi
    chmod 1777 "$R/tmp"
    printf 'tmpfs %s/tmp tmpfs ro 0 0\n' "$R" > "$MOUNTS"
    if alsa_runtime_ok; then die "A read-only /tmp was accepted."; fi
    printf 'tmpfs %s/tmp tmpfs rw 0 0\n' "$R" > "$MOUNTS"
    ln -s "$R/tmp/usb-audio" "$ALSA_RUNTIME"
    if alsa_runtime_ok; then die "A symlinked private parent was accepted."; fi
    rm "$ALSA_RUNTIME"
    mkdir -m 700 "$ALSA_RUNTIME"
    if foreign_path=$ALSA_RUNTIME alsa_runtime_ok; then die "A foreign-owned private parent was accepted."; fi
    ln -s "$R/unrelated" "$ALSA_RUNTIME/lock"
    if alsa_runtime_ok; then die "A dangling lock was accepted."; fi
    rm "$ALSA_RUNTIME/lock"
    mkdir "$ALSA_RUNTIME/lock"
    if alsa_runtime_ok; then die "A directory in place of the lock was accepted."; fi
    rmdir "$ALSA_RUNTIME/lock"

    # shellcheck disable=SC2329 # Called by the sourced session controller.
    alsa_monitor() {
        command stat -c '%d:%i' "$ALSA_RUNTIME/lock" > "$R/lock-during-session"
        if cmd_alsa_session restore --accept-audio-restarts > "$R/concurrent" 2>&1; then
            die "A second controller obtained the live session lock."
        fi
        check grep -q 'holds the lock' "$R/concurrent"
    }
    check cmd_alsa_session start --accept-audio-restarts A7P 2 "$digest"
    check missing "$ALSA_SESSION"
    check test "$(command stat -c '%d:%i' "$ALSA_RUNTIME/lock")" = "$(cat "$R/lock-during-session")"
    check cmd_alsa_session restore --accept-audio-restarts
    check test "$(command stat -c '%d:%i' "$ALSA_RUNTIME/lock")" = "$(cat "$R/lock-during-session")"
    check test -d "$R/tmp/usb-audio"
)
passed=$((passed + 1))
printf 'ok   runtime_storage\n'
(
    case_name=legacy_storage
    setup "$case_name"
    chmod 755 "$R/run"
    : > "$ALSA_LEGACY_SESSION.lock"
    check cmd_alsa_session check A7P 2 "$digest"
    check missing "$ALSA_RUNTIME"
    mkdir "$ALSA_LEGACY_SESSION"
    printf 'recovery\n' > "$ALSA_LEGACY_SESSION/ref"
    if cmd_alsa_session check A7P 2 "$digest"; then die "Legacy session passed preflight."; fi
    if cmd_alsa_session restore --accept-audio-restarts; then die "Legacy session was restored by the new controller."; fi
    check grep -Fxq recovery "$ALSA_LEGACY_SESSION/ref"
    check missing "$ALSA_RUNTIME"
    rm "$ALSA_LEGACY_SESSION/ref"
    rmdir "$ALSA_LEGACY_SESSION"
    ln -s "$ALSA_LEGACY_SESSION/override.dangling.conf" "$alsa_link"
    if cmd_alsa_session start --accept-audio-restarts A7P 2 "$digest"; then die "A legacy link passed preflight."; fi
    check test -L "$alsa_link"
    check missing "$ALSA_RUNTIME"
)
passed=$((passed + 1))
printf 'ok   legacy_storage\n'
(
    case_name=c3_config
    setup "$case_name"
    mkdir -p "$R/etc/alsa/conf.d" "$R/usr/share/alsa/alsa.conf.d"
    includes="$R/etc/alsa/conf.d"
    targets="$R/usr/share/alsa/alsa.conf.d"
    printf '# fixture for system PCM names\n' > "$R/etc/asound.conf"
    printf '# fixture for PulseAudio PCM names\n' > "$targets/50-pulseaudio.conf"
    printf '# fixture for the default PCM\n' > "$targets/99-pulseaudio-default.conf"
    ln -s ../../../usr/share/alsa/alsa.conf.d/50-pulseaudio.conf "$includes/50-pulseaudio.conf"
    ln -s ../../../usr/share/alsa/alsa.conf.d/99-pulseaudio-default.conf "$includes/99-pulseaudio-default.conf"
    # Use made-up config contents while keeping the production profile matcher.
    reviewed=$(sha256sum "$stock" "$R/etc/asound.conf" "$targets/50-pulseaudio.conf" \
        "$targets/99-pulseaudio-default.conf" | awk '{printf "%s ", $1}')
    alsa_reviewed_c3() { printf '%s\n' "$reviewed"; }
    # The profile checks below consume the digest inside this test subshell.
    # shellcheck disable=SC2030
    alsa_digest=$digest
    check alsa_stock_matches
    check alsa_config_clear
    mkdir -p "$R/home/root/.config/alsa"
    if alsa_config_clear; then die "XDG ALSA config accepted."; fi
    rmdir "$R/home/root/.config/alsa"
    ln -s nowhere "$includes/.unknown"
    if alsa_config_clear; then die "Unknown dangling include accepted."; fi
    rm "$includes/.unknown"
    ln -s ../../../usr/share/alsa/alsa.conf.d/50-pulseaudio.conf "$includes/51-unknown.conf"
    if alsa_config_clear; then die "Unreviewed include name accepted."; fi
    rm "$includes/51-unknown.conf"
    mkdir -p "$R/usr/etc/alsa/conf.d"
    ln -s "$targets/50-pulseaudio.conf" "$R/usr/etc/alsa/conf.d/50-pulseaudio.conf"
    if alsa_config_clear; then die "Duplicate reviewed include accepted."; fi
    rm "$R/usr/etc/alsa/conf.d/50-pulseaudio.conf"
    rm "$includes/50-pulseaudio.conf"
    if alsa_config_clear; then die "Incomplete reviewed include set accepted."; fi
    cp "$targets/50-pulseaudio.conf" "$R/alternate.conf"
    ln -s "$R/alternate.conf" "$includes/50-pulseaudio.conf"
    if alsa_config_clear; then die "Unexpected include target accepted."; fi
    rm "$includes/50-pulseaudio.conf"
    ln -s "$targets/50-pulseaudio.conf" "$includes/50-pulseaudio.conf"
    check alsa_config_clear
    printf '# modified fixture\n' >> "$targets/50-pulseaudio.conf"
    if alsa_config_clear; then die "Modified PulseAudio include accepted."; fi
    cp "$R/alternate.conf" "$targets/50-pulseaudio.conf"
    printf '# modified fixture\n' >> "$R/etc/asound.conf"
    if alsa_config_clear; then die "Modified system config accepted."; fi
)
passed=$((passed + 1))
printf 'ok   c3_config\n'
(
    case_name=stock_runtime
    setup "$case_name"
    # Restore the real inspection functions for paths and systemd responses.
    load_controller
    AUDIOD="$R/usr/sbin/audiod"
    mkdir -p "$R/usr/sbin" "$R/usr/bin" "$R/lib" "$R/usr/lib" "$R/proc/101" "$R/proc/102"
    lib="$R/usr/lib/libasound.so.2.0.0"
    : > "$lib"
    : > "$R/usr/lib/libsystrim.so.3.0.0"
    : > "$alsa_exe"
    : > "$AUDIOD"
    : > "$R/usr/bin/aplay"
    chmod +x "$R/usr/bin/aplay"
    ln -s libsystrim.so.3.0.0 "$R$alsa_preload"
    ln -s libasound.so.2.0.0 "$R/usr/lib/libasound.so.2"
    ln "$lib" "$R/lib/libasound.so.2.0.0"
    ln -s libasound.so.2.0.0 "$R/lib/libasound.so.2"
    cat > "$R/usr/lib/ld-linux.so.3" <<'EOF_LOADER'
#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = --list ] || exit 1
[ -z "${LD_LIBRARY_PATH:-}${LD_PRELOAD:-}${LD_AUDIT:-}" ] || exit 1
printf 'libasound.so.2 => /lib/libasound.so.2 (0x123)\n'
EOF_LOADER
    chmod +x "$R/usr/lib/ld-linux.so.3"
    ln -s ../usr/lib/ld-linux.so.3 "$R/lib/ld-linux.so.3"
    ln -s "$alsa_exe" "$R/proc/101/exe"
    ln -s "$AUDIOD" "$R/proc/102/exe"
    ln -s / "$R/proc/101/root"
    printf 'Uid:\t0\t0\t0\t0\n' > "$R/proc/101/status"
    printf '/usr/sbin/audiooutputd\000' > "$R/proc/101/cmdline"
    printf 'INVOCATION_ID=%032d\000HOME=/home/root\000LD_PRELOAD=%s\000LD_LIBRARY_PATH=%s\000' \
        1 /usr/lib/libsystrim.so.3 /mnt/bsppart/bsp/lib:/mnt/bsppart/bsp/usr/lib:/mnt/license/usr/lib > "$R/proc/101/environ"
    printf '101 (audiooutputd) S 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 123\n' > "$R/proc/101/stat"
    printf 'boot\n' > "$R/proc/sys/kernel/random/boot_id"
    map_line() {
        python3 -c 'import os, sys
s = os.stat(sys.argv[1])
print("%s r-xp 00000000 %02x:%02x %d %s" %
      (sys.argv[3], os.major(s.st_dev), os.minor(s.st_dev), s.st_ino, sys.argv[2]))' "$R$1" "$1" "$2"
    }
    {
        map_line /usr/lib/libasound.so.2.0.0 100-200
        map_line /usr/lib/libsystrim.so.3.0.0 200-300
        map_line /usr/lib/ld-linux.so.3 300-400
        map_line /usr/lib/libasound.so.2.0.0 400-500
    } > "$R/proc/101/maps"
    alsa_ctl() {
        unit=$2
        case "$3:$4:${5:-}" in
            --all:-p:FragmentPath)
                printf 'FragmentPath=%s/%s\n' "${unit_dir:-/etc/systemd/system}" "$unit"
                printf 'DropInPaths=%s\nNeedDaemonReload=no\nBoundBy=\nConsistsOf=\nPropagatesStopTo=\n' "${drop_in:-}"
                printf 'ExecStartPre=%s\n' "${start_pre:-}"
                printf 'Type=%s\nRestart=%s\n' "${service_type:-simple}" "${restart_policy:-on-failure}"
                if [ "$unit" = audiod.service ]; then
                    printf 'RequiredBy=\nRequires=%s\n' "${requires:-audiooutputd.service}"
                    printf 'ExecStart={ path=/usr/sbin/audiod ; argv[]=/usr/sbin/audiod %s ; ignore_errors=no ; pid=102 ; status=0/0 }\n' "${audiod_args:--d}"
                else
                    printf 'RequiredBy=%s\nEnvironment=LD_PRELOAD=%s\n' "${required_by:-audiod.service}" "${unit_preload:-$alsa_preload}"
                    printf 'ExecStart={ path=/usr/sbin/audiooutputd ; argv[]=/usr/sbin/audiooutputd ; ignore_errors=no ; pid=101 ; status=0/0 }\n'
                fi
                ;;
            -p:MainPID:--value) printf '101\n' ;;
            -p:InvocationID:--value) printf '%032d\n' 1 ;;
            -p:MainPID:-p)
                if [ "$unit" = audiod.service ]; then printf 'MainPID=102\nInvocationID=%032d\n' 2
                else printf 'MainPID=101\nInvocationID=%032d\n' 1; fi
                printf 'ActiveState=active\n'
                ;;
            -p:ActiveState:-p)
                printf 'ActiveState=active\nActiveEnterTimestampMonotonic=1000000\n'
                printf 'StartLimitIntervalUSec=10s\nStartLimitBurst=%s\n' "${burst:-5}"
                ;;
            *) return 1 ;;
        esac
    }
    find_node() { printf 'clock\n'; }
    # shellcheck disable=SC2329 # alsa_quiet calls the program named by find_node.
    clock() { printf '13000000\n'; }
    check alsa_scope
    check alsa_quiet
    alsa_old=$(alsa_running)
    check test "$alsa_old" = "$(printf '101 %032d 123 none %032d' 1 2)"
    PATH="$R/usr/bin:$PATH"
    timeout() {
        [ -z "${LD_LIBRARY_PATH:-}${LD_PRELOAD:-}${LD_AUDIT:-}" ] || return 1
        shift
        "$@"
    }
    check test "$(LD_LIBRARY_PATH="$alsa_bsp_paths" LD_PRELOAD="$alsa_preload" LD_AUDIT='' \
        alsa_player_loader "$R/usr/bin/aplay")" = "$R/lib/ld-linux.so.3"
    rm "$R/lib/libasound.so.2.0.0"
    : > "$R/lib/libasound.so.2.0.0"
    if alsa_player_loader "$R/usr/bin/aplay"; then die "Player with a different libasound inode accepted."; fi
    rm "$R/lib/libasound.so.2.0.0"
    ln "$lib" "$R/lib/libasound.so.2.0.0"
    cp "$R/proc/101/maps" "$R/original"
    awk 'NR == 1 {$4="ff:ff"} {print}' "$R/original" > "$R/proc/101/maps"
    if alsa_running; then die "Different mapped library device accepted."; fi
    awk 'NR == 1 {$5="1"} {print}' "$R/original" > "$R/proc/101/maps"
    if alsa_running; then die "Different mapped library inode accepted."; fi
    awk 'NR == 3 {$5="1"} {print}' "$R/original" > "$R/proc/101/maps"
    if alsa_player_loader "$R/usr/bin/aplay"; then die "Different mapped loader inode accepted."; fi
    refs="$R/proc/101/map_files"
    mkdir "$refs"
    ln -s "$lib" "$refs/100-200"
    ln -s "$R/usr/lib/libsystrim.so.3.0.0" "$refs/200-300"
    ln -s "$R/usr/lib/ld-linux.so.3" "$refs/300-400"
    ln -s "$lib" "$refs/400-500"
    awk '{$4="00:2d"; print}' "$R/original" > "$R/proc/101/maps"
    check test "$(alsa_running)" = "$alsa_old"
    check test "$(alsa_player_loader "$R/usr/bin/aplay")" = "$R/lib/ld-linux.so.3"
    awk 'NR == 4 {$0=$0 " (deleted)"} {print}' "$R/original" > "$R/proc/101/maps"
    if alsa_running; then die "Deleted segment accepted."; fi
    cp "$R/original" "$R/proc/101/maps"
    rm "$refs/400-500"
    if alsa_running; then die "Missing mapped reference fell back to maps."; fi
    ln -s "$AUDIOD" "$refs/400-500"
    if alsa_running; then die "Substituted mapped segment fell back to maps."; fi
    rm "$refs/400-500"
    ln -s "$lib" "$refs/400-500"
    if unit_dir=/run/systemd/system alsa_scope; then die "Unexpected unit directory accepted."; fi
    if drop_in=override.conf alsa_scope; then die "Unit drop-in accepted."; fi
    if start_pre=unexpected alsa_scope; then die "Unexpected unit startup command accepted."; fi
    if service_type=notify alsa_scope; then die "Unexpected service type accepted."; fi
    if restart_policy=always alsa_scope; then die "Unexpected restart policy accepted."; fi
    if unit_preload=/tmp/replacement.so alsa_scope; then die "Unexpected preload accepted."; fi
    if audiod_args=--unknown alsa_scope; then die "Modified audiod command accepted."; fi
    if requires=unrelated.service alsa_scope; then die "Missing audiod dependency accepted."; fi
    if required_by='audiod.service unrelated.service' alsa_scope; then die "Unexpected restart dependency accepted."; fi
    if burst=2 alsa_quiet; then die "Unsafe systemd rate limit accepted."; fi
    cp "$R/proc/101/environ" "$R/env"
    printf 'LD_LIBRARY_PATH=/unexpected\000' >> "$R/proc/101/environ"
    if alsa_running; then die "Unexpected library path accepted."; fi
    tr '\000' '\n' < "$R/env" | sed 's|^LD_PRELOAD=.*|LD_PRELOAD=/tmp/replacement.so|' |
        tr '\n' '\000' > "$R/proc/101/environ"
    if alsa_running; then die "Unexpected audiooutputd preload accepted."; fi
    cp "$R/env" "$R/proc/101/environ"
    printf 'LD_AUDIT=/tmp/audit.so\000' >> "$R/proc/101/environ"
    if alsa_running; then die "Unexpected audiooutputd audit library accepted."; fi
    cp "$R/env" "$R/proc/101/environ"
    printf 'ALSA_CONFIG_PATH=/unknown\000' >> "$R/proc/101/environ"
    if alsa_running; then die "Unknown process ALSA config accepted."; fi
    cp "$R/env" "$R/proc/101/environ"
    view="$R/process-root"
    mkdir -p "$view$R/tmp"
    ln -s "$R/home" "$view$R/home"
    ln -s "$R/usr" "$view$R/usr"
    rm "$R/proc/101/root"
    ln -s "$view" "$R/proc/101/root"
    if alsa_running; then die "A different /tmp in the audio service namespace was accepted."; fi
)
passed=$((passed + 1))
printf 'ok   stock_runtime\n'

setup_app() {
    setup "$1"
    : > "$R/app-test"
    ALSA_STORE="$R/alsa-recovery"
    ALSA_SCRIPT="/alsa-recovery/usb-audio.sh"
    ALSA_OLD_RECORD=$ALSA_RECORD
    ALSA_RECORD="$ALSA_STORE/record"
    APP_ID=org.ohmybahgosh.usbaudio
    APPS="$R/apps"
    mkdir -p "$APPS/$APP_ID" "$R/sys/devices/trial"
    : > "$APPS/$APP_ID/appinfo.json"
    : > "$ASOUND/cards"
    printf '1234\n' > "$R/sys/devices/trial/idVendor"
    printf '5678\n' > "$R/sys/devices/trial/idProduct"
    usb_playback_entries() { cat "$R/index"; }
    SELF="$HERE/usb-audio.sh"
    HELPER="$HERE/ua.js"
    mkdir -p "$APPS/$APP_ID/assets/alsa"
    cp "$SELF" "$APPS/$APP_ID/assets/"
    cp "$HERE/alsa/session.sh" "$HERE/alsa/compat.sh" "$APPS/$APP_ID/assets/alsa/"
    default_owner() { say "$APP_ID"; }
    # shellcheck disable=SC2329 # The extracted route helper calls this mock.
    alsa_load() { return 0; }
    alsa_update_busy() { [ -f "$R/updating" ]; }
    configd_up() { return 0; }
    alsa_c3_digest() { alsa_digest=$digest; }
    secure_data() { mkdir -p "$DATA"; }
    note_prev() { write_file "$PREV" "$(sound_get)"; }
    write_file() { printf '%s\n' "$2" > "$1.new" && mv "$1.new" "$1"; }
    owner_add() { printf '%s\n' "$1" > "$OWNERS"; }
    owner_del() {
        check test -f "$ALSA_RECORD"
        check missing "$ALSA_SESSION"
        check missing "$alsa_link"
        owners | awk -v owner="$1" '$0 != owner' > "$OWNERS.new" && mv "$OWNERS.new" "$OWNERS"
    }
    watch_start() { [ ! -e /proc/self/fd/9 ] && [ "$1" = "$R$ALSA_SCRIPT" ] && record watch-start; }
    watch_stop() { record watch-stop; }
    sync() { :; }
    sp_mount_layout() { if [ -f "$R/mounted" ]; then say bound; else say clear; fi; }
    lg_handback() {
        [ "$1" = require-output ] || return 1
        route=$(sound_get)
        [ -n "$route" ] || return 1
        if is_usb "$route"; then
            previous=$(cat "$PREV" 2>/dev/null || :)
            sound_handback "${previous:-$2}" || return 1
        fi
    }
    sp_off() {
        [ "$(cat "$ALSA_SESSION/gate.conf" 2>/dev/null || :)" != "$(command sh "$alsa_compat" authorize 00000000000000000000000000000002 A7P)" ] ||
            return 1
        [ "$1" = "$SP_SRC-aabb1122aabb1122aabbaabb1122aabb" ] || return 1
        rm -f "$R/mounted"
        record profile-off
    }
    # shellcheck disable=SC2329 # Fail if this production path calls the experimental monitor.
    alsa_monitor() { die "The app lifecycle must not enter foreground monitoring."; }
}

app_case() (
    case_name=$1
    setup_app "$case_name"
    check test "$(alsa_app_status)" = disabled
    if [ "$case_name" = app-mixed ] || [ "$case_name" = app-updating ]; then
        if [ "$case_name" = app-mixed ]; then
            mkdir -p "$APPS/app.tivibro.tv/assets"
            printf 'VERSION="1.3.0"\n' > "$APPS/app.tivibro.tv/assets/usb-audio.sh"
        else
            : > "$R/updating"
        fi
        if cmd_alsa_app on; then die "Accepted incompatible installed code or an ongoing update."; fi
        check missing "$ALSA_STORE"
        check missing "$alsa_link"
        if grep -q restart "$R/trace"; then die "Restarted before rejecting activation."; fi
        return 0
    fi
    if [ "$case_name" = app-conflict ]; then
        ln -s "$R/unrelated" "$alsa_link"
        if cmd_alsa_app on A7P 2; then die "Accepted an unknown dangling link."; fi
        check test "$(readlink "$alsa_link")" = "$R/unrelated"
        check missing "$ALSA_RECORD"
        return 0
    fi
    if [ "$case_name" = app-foreign-hook ]; then
        # Even the exact owned template is foreign if present at preflight.
        check hook_write "$ALSA_SCRIPT" "${ALSA_SCRIPT%/*}/boot.log"
        if cmd_alsa_app on; then die "Accepted a preexisting startup hook."; fi
        check test -f "$HOOK"
        check missing "$ALSA_RECORD"
        check test ! -s "$R/trace"
        return 0
    fi
    case "$case_name" in
        app-hook-replaced|app-native-changed)
            if cmd_alsa_app on; then die "Accepted a precondition change during restart."; fi
            check grep -Fxq '!ua_alsa_gate {}' "$ALSA_SESSION/gate.conf"
            check grep -Eq ' loaded( |$)' "$ALSA_RECORD"
            check expect_trace 'probe
activation-restart'
            if [ "$case_name" = app-hook-replaced ]; then
                check cmd_alsa_app off
                check grep -Fxq 'exit 99' "$HOOK"
                check missing "$ALSA_RECORD"
            fi
            return 0
            ;;
    esac
    if [ "$case_name" = app-probe-fails ]; then
        : > "$R/fail-probe"
        if cmd_alsa_app on; then die "Accepted a failed conversion probe."; fi
        check expect_trace probe
        check missing "$alsa_link"
        check missing "$ALSA_RECORD"
        check missing "$ALSA_SESSION"
        return 0
    fi
    if [ "$case_name" = app-usb-start ]; then
        printf 'usb_speaker\n' > "$R/route"
        if cmd_alsa_app on; then die "Accepted USB as the starting Sound Out."; fi
        check test ! -s "$R/trace"
        check missing "$ALSA_RECORD"
        return 0
    fi
    if [ "$case_name" = app-activation-uncertain ]; then
        : > "$R/fail-activation"
        if cmd_alsa_app on A7P 2; then die "Accepted a failed activation restart."; fi
        check test "$(alsa_app_status)" = 'recovery-needed Activation or restoration is incomplete.'
        if cmd_alsa_app off; then die "Accepted an uncertain activation after recovery."; fi
        check test "$(grep -c restart "$R/trace")" = 1
        check missing "$alsa_link"
        check test -f "$ALSA_RECORD"
        rm -r "$ALSA_RUNTIME"
        printf '%s\n' 'cdde1122-cdde-1122-cdde-cdde1122cdde' > "$R/proc/sys/kernel/random/uuid"
        check cmd_alsa_app reconcile
        check missing "$ALSA_RECORD"
        check test "$(grep -c restart "$R/trace")" = 1
        return 0
    fi
    if [ "$case_name" = app-generation-changed ]; then
        if cmd_alsa_app on; then die "A restart across different generations was accepted."; fi
        check grep -q ' activating ' "$ALSA_RECORD"
        if cmd_alsa_app off; then die "Accepted live state with a different runtime generation."; fi
        check expect_trace 'probe
activation-restart'
        return 0
    fi
    if [ "$case_name" = app-generation-missing ]; then
        check cmd_alsa_app on
        rm "$ALSA_RUNTIME/generation"
        if cmd_alsa_app reconcile || cmd_alsa_app off; then die "Treated a missing token as a reboot."; fi
        check missing "$ALSA_RUNTIME/generation"
        check test -L "$alsa_link"
        check test "$(grep -c restart "$R/trace")" = 1
        return 0
    fi
    if [ "$case_name" = app-prepared ]; then
        secure_data
        app_nonce=$(alsa_nonce)
        (alsa_lock)
        app_boot=$(alsa_boot_generation)
        app_owner=$APP_ID app_output=external_arc
        check alsa_stage_recovery
        check cmd_alsa_app off
        check missing "$ALSA_RECORD"
        check test ! -s "$R/trace"
        return 0
    fi
    if [ "$case_name" = app-prepared-link ]; then
        secure_data
        app_nonce=$(alsa_nonce)
        (alsa_lock)
        app_boot=$(alsa_boot_generation)
        app_owner=$APP_ID app_output=external_arc
        check alsa_stage_recovery
        check mkdir -m 700 -p "$ALSA_SESSION"
        ln -s "$ALSA_SESSION/override.$app_nonce.conf" "$alsa_link"
        : > "$R/bad-scope"
        if cmd_alsa_app off; then die "Accepted an unverified restoration scope."; fi
        check missing "$alsa_link"
        check grep -Eq ' loaded( |$)' "$ALSA_RECORD"
        rm "$R/bad-scope"
        check cmd_alsa_app off
        check test "$(grep -c restore-restart "$R/trace")" = 1
        return 0
    fi
    if [ "$case_name" = app-interrupted-native ]; then
        if cmd_alsa_app on A7P 2; then die "Accepted interrupted native enable."; fi
        check test "$(alsa_app_status)" = 'recovery-needed Activation or restoration is incomplete.'
        check grep -Fxq '!ua_alsa_gate {}' "$ALSA_SESSION/gate.conf"
        check cmd_alsa_app off
        check missing "$ALSA_RECORD"
        check test "$(grep -c restart "$R/trace")" = 2
        return 0
    fi
    app_expected_route=external_arc
    if [ "$case_name" = app-speaker-start ]; then app_expected_route=tv_speaker; fi
    printf '%s\n' "$app_expected_route" > "$R/route"
    check cmd_alsa_app on A7P 2
    check test "$(alsa_app_status)" = armed
    check test "$(owners)" = "$APP_ID"
    check cmp -s "$SELF" "$R$ALSA_SCRIPT"
    check cmp -s "$HELPER" "$ALSA_STORE/ua.js"
    check cmp -s "$HERE/alsa/session.sh" "$ALSA_STORE/alsa/session.sh"
    check test ! -e "$ALSA_STORE/alsa/trial.sh"
    check grep -Fxq "S=$ALSA_SCRIPT" "$HOOK"
    check expect_trace "probe
activation-restart
profile-on
rediscover
handback $app_expected_route
watch-start"
    check test "$(sound_get)" = "$app_expected_route"
    case "$case_name" in
        app-hotplug)
            gate=$(stat -c '%i' "$ALSA_SESSION/gate.conf")
            printf '%s\n' unplugged > "$R/index"
            check test "$(alsa_app_status)" = armed
            printf '3\n' > "$R/index"
            check test "$(alsa_app_status)" = armed
            check test "$(stat -c '%i' "$ALSA_SESSION/gate.conf")" = "$gate"
            check test "$(grep -c restart "$R/trace")" = 1
            ;;
        app-output-restart)
            printf '3\n' > "$R/invocation"
            check test "$(alsa_app_status)" = 'stale audiooutputd invocation changed.'
            check test "$(grep -c restart "$R/trace")" = 1
            ;;
        app-pair-restart)
            printf '3\n' > "$R/pair-invocation"
            check test "$(alsa_app_status)" = 'stale audiod invocation changed.'
            ;;
        app-unreadable)
            : > "$R/unreadable-service"
            check test "$(alsa_app_status)" = 'recovery-needed Could not verify both audio services.'
            rm "$R/unreadable-service"
            ;;
        app-deliberate-route)
            printf 'tv_speaker\n' > "$R/route"
            : > "$R/trace"
            ;;
        app-remembered-route)
            printf 'usb_speaker\n' > "$R/route"
            printf 'tv_speaker_external_arc\n' > "$PREV"
            ;;
        app-shared-deleted)
            rm -r "$DATA"
            rm "$OWNERS" "$HOOK"
            check test -f "$ALSA_RECORD"
            check test -f "$R$ALSA_SCRIPT"
            check test "$(alsa_app_status)" = 'recovery-needed Activation or restoration is incomplete.'
            # The legacy cleanup can remove DATA. The record still owns the native switch.
            mkdir "$DATA"
            ;;
        app-reboot)
            rm -r "$ALSA_RUNTIME"
            rm "$R/mounted"
            printf '%s\n' 'cdde1122-cdde-1122-cdde-cdde1122cdde' > "$R/proc/sys/kernel/random/uuid"
            printf 'external_arc\n' > "$R/route"
            check test -L "$alsa_link"
            check test "$(alsa_app_status)" = 'recovery-needed Boot changed or could not be verified.'
            check cmd_alsa_app reconcile
            check missing "$ALSA_RECORD"
            check missing "$ALSA_STORE"
            check missing "$alsa_link"
            check test "$(grep -c restart "$R/trace")" = 1
            return 0
            ;;
        app-replaced-link)
            rm "$alsa_link"
            printf 'user config\n' > "$alsa_link"
            if cmd_alsa_app off; then die "Removed someone else's configuration."; fi
            check grep -Fxq 'user config' "$alsa_link"
            check grep -Fxq '!ua_alsa_gate {}' "$ALSA_SESSION/gate.conf"
            check test -f "$ALSA_RECORD"
            return 0
            ;;
        app-other-owner)
            printf 'usb_speaker\n' > "$R/route"
            : > "$R/trace"
            printf 'app.tivibro.tv\n' >> "$OWNERS"
            ;;
        app-restore-uncertain)
            : > "$R/fail-restore"
            if cmd_alsa_app off; then die "Accepted a failed restoration restart."; fi
            if cmd_alsa_app off; then die "Retried an uncertain restoration."; fi
            check test "$(grep -c restore-restart "$R/trace")" = 1
            check test -f "$ALSA_RECORD"
            return 0
            ;;
    esac
    check cmd_alsa_app off
    case "$case_name" in
        app-other-owner)
            check test "$(owners)" = app.tivibro.tv
            check test -f "$ADDED"
            check test "$(sound_get)" = usb_speaker
            if grep -Eq 'handback|profile-off|watch-stop' "$R/trace"; then
                die "Off touched the other owner's output or native switch."
            fi
            ;;
        app-deliberate-route)
            check test "$(sound_get)" = tv_speaker
            if grep -q handback "$R/trace"; then die "Off replaced the manually selected Sound Out."; fi
            ;;
        app-remembered-route) check test "$(sound_get)" = tv_speaker_external_arc ;;
        app-speaker-start) check test "$(sound_get)" = tv_speaker ;;
        app-reboot) check test "$(grep -c restart "$R/trace")" = 1 ;;
        *) check test "$(sound_get)" = external_arc ;;
    esac
    check test "$(alsa_app_status)" = disabled
    check missing "$alsa_link"
    check missing "$ALSA_RECORD"
    check missing "$ALSA_STORE"
    check test -f "$ALSA_RUNTIME/lock"
)

for app_test in app-hotplug app-output-restart app-pair-restart app-unreadable app-deliberate-route app-generation-changed app-generation-missing \
    app-remembered-route app-prepared app-prepared-link app-interrupted-native app-activation-uncertain \
    app-reboot app-shared-deleted app-mixed app-updating app-conflict app-foreign-hook app-hook-replaced \
    app-native-changed app-probe-fails app-usb-start app-speaker-start app-replaced-link app-other-owner app-restore-uncertain; do
    app_case "$app_test"
    passed=$((passed + 1))
    printf 'ok   %s\n' "$app_test"
done
printf '%s ALSA lifecycle tests passed\n' "$passed"

for situation in earc usb fallback absent different native ambiguous foreign-link foreign-owner failed-restart readiness; do
    (
        case_name="startup-$situation"
        setup_app "$case_name"
        check cmd_alsa_app on
        printf 'external_arc\n' > "$R/route"
        check cmd_alsa_app startup
        case "$situation" in
            usb|fallback|absent|readiness)
                printf 'usb_speaker\n' > "$R/route"
                check alsa_save_sound_out
                check grep -Fxq 'A7P 1234:5678 usb_speaker' "$ALSA_STORE/startup"
                ;;
        esac
        # A same-boot hook call cannot replay activation, even with consent.
        check cmd_alsa_app reconcile
        check test "$(grep -c activation-restart "$R/trace")" = 1
        saved_startup=$(cat "$ALSA_STORE/startup")
        rm -r "$ALSA_RUNTIME"
        rm "$R/mounted"
        printf 'cdde1122-cdde-1122-cdde-cdde1122cdde\n' > "$R/proc/sys/kernel/random/uuid"
        : > "$R/rebooted"
        : > "$R/trace"
        case "$situation" in
            absent) : > "$R/index" ;;
            readiness) : > "$R/service-starting" ;;
            different) printf '5679\n' > "$R/sys/devices/trial/idProduct" ;;
            native) : > "$R/native-tuple" ;;
            ambiguous) printf '2\n3\n' > "$R/index" ;;
            foreign-link) rm "$alsa_link"; ln -s "$R/foreign" "$alsa_link" ;;
            foreign-owner) printf 'app.tivibro.tv\n' >> "$OWNERS" ;;
            failed-restart) : > "$R/fail-activation" ;;
        esac
        case "$situation" in
            different|native|ambiguous|foreign-link|foreign-owner|failed-restart)
                if cmd_alsa_app reconcile; then die "Unsafe startup accepted."; fi
                if [ "$situation" = failed-restart ]; then
                    check cmd_alsa_app reconcile
                    check expect_trace 'probe
activation-restart'
                    if cmd_alsa_app off; then die "Retried an uncertain activation."; fi
                    check test "$(grep -c restart "$R/trace")" = 1
                elif [ "$situation" = foreign-link ]; then
                    check test "$(readlink "$alsa_link")" = "$R/foreign"
                    check test ! -s "$R/trace"
                elif [ "$situation" = foreign-owner ]; then
                    check grep -Fxq app.tivibro.tv "$OWNERS"
                    check test -L "$alsa_link"
                    check test ! -s "$R/trace"
                else
                    check missing "$alsa_link"
                    check test ! -s "$R/trace"
                fi
                exit 0
                ;;
        esac
        check cmd_alsa_app reconcile
        if [ "$situation" = absent ]; then
            check test "$(alsa_app_status)" = waiting
            check missing "$alsa_link"
            check expect_trace 'handback external_arc'
            printf '2\n' > "$R/index"
            check cmd_alsa_app reconcile
            check expect_trace 'handback external_arc'
            : > "$R/trace"
            check cmd_alsa_app resume
        fi
        check test "$(alsa_app_status)" = armed
        check cmd_alsa_app reconcile
        case "$situation" in
            earc) route_trace='handback external_arc' ;;
            fallback) route_trace='handback usb_speaker' ;;
            *) route_trace='' ;;
        esac
        startup_trace="probe
activation-restart
profile-on
rediscover"
        if [ -n "$route_trace" ]; then startup_trace="$startup_trace
$route_trace"; fi
        if [ "$situation" = readiness ]; then startup_trace="wait-ready
$startup_trace"; fi
        check expect_trace "$startup_trace
watch-start"
        check test "$(cat "$ALSA_STORE/startup")" = "$saved_startup"
        check test "$(cat "$PREV")" = external_arc
        case "$situation" in
            usb|fallback|readiness|absent) check test "$(sound_get)" = usb_speaker ;;
            *) check test "$(sound_get)" = external_arc ;;
        esac
        if [ "$situation" = earc ]; then
            # A second actual boot can still report the same kernel ID.
            check test "$(cat "$R/proc/sys/kernel/random/boot_id")" = 00000000-0000-0000-0000-000000000001
            rm -r "$ALSA_RUNTIME"
            rm "$R/mounted"
            printf 'eeff1122-eeff-1122-eeff-eeff1122eeff\n' > "$R/proc/sys/kernel/random/uuid"
            : > "$R/trace"
            check cmd_alsa_app reconcile
            check cmd_alsa_app reconcile
            check test "$(alsa_app_status)" = armed
            check expect_trace 'probe
activation-restart
profile-on
rediscover
handback external_arc
watch-start'
        fi
        check cmd_alsa_app off
        check missing "$ALSA_STORE/startup"
    ) || exit 1
    printf 'ok   startup-%s\n' "$situation"
done
