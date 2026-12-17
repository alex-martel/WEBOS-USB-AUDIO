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

setup() {
    R="$TEST_ROOT/$1"
    ALSA_SESSION="$R/run/ua-alsa-session"
    MOUNTS="$R/mounts"
    ASOUND="$R/asound"
    mkdir -p "$R/run" "$R/home/root" "$R/proc/sys/kernel/random" "$R/usr/share/alsa" "$ASOUND"
    stock="$R/usr/share/alsa/alsa.conf"
    printf '%s\n' '# stock placeholder' > "$stock"
    printf '%s\n' 'aabb1122-aabb-1122-aabb-aabb1122aabb' > "$R/proc/sys/kernel/random/uuid"
    printf '%s\n' '10.00 10.00' > "$R/proc/uptime"
    printf 'tmpfs %s/run tmpfs rw 0 0\n' "$R" > "$MOUNTS"
    printf 'external_arc\n' > "$R/route"
    printf '1\n' > "$R/invocation"
    printf '1\n' > "$R/endpoint"
    : > "$R/trace"
    digest=$(sha256sum "$stock" | awk '{print $1}')
    # shellcheck source=alsa/session.sh
    . "$HERE/alsa/session.sh"
    alsa_dir_ok() { [ -d "$1" ] && [ ! -L "$1" ]; }
    alsa_scope() { [ ! -f "$R/bad-scope" ]; }
    alsa_quiet() { return 0; }
    alsa_player_matches() { return 0; }
    alsa_running() {
        i=$(cat "$R/invocation")
        printf '%s %032d 123 boot %032d\n' "$i" "$i" "$i"
    }
    alsa_ctl() {
        case "$1" in
            restart)
                if [ -f "$ALSA_SESSION/restoring" ]; then
                    record restore-restart
                    [ ! -e "$alsa_link" ] && [ ! -L "$alsa_link" ] || return 1
                    [ "$case_name" != restore-fails ] || return 1
                else
                    record activation-restart
                    [ "$(cat "$ALSA_SESSION/gate.conf")" = '!ua_alsa_gate {}' ] &&
                        [ -L "$alsa_link" ] && [ "$case_name" != restart-fails ] || return 1
                fi
                old=$(cat "$R/invocation")
                printf '%s\n' "$((old + 1))" > "$R/invocation"
                ;;
            is-active) return 0 ;;
            *) return 1 ;;
        esac
    }
    alsa_endpoint() { cat "$R/endpoint"; printf '%s\n' "$R/sys/devices/trial/interface"; }
    alsa_idle_native() { [ "$(sound_get)" = external_arc ]; }
    sound_get() { cat "$R/route"; }
    is_usb() { [ "$1" = usb_speaker ]; }
    sound_handback() { record "handback $1"; printf '%s\n' "$1" > "$R/route"; }
    sp_live() { LIVE=''; }
    sp_on() {
        record profile-on
        if [ "$case_name" = interrupted ]; then exit 130; fi
        grep -q '^ i00000000000000000000000000000002 {' "$ALSA_SESSION/gate.conf" &&
            [ "$case_name" != profile-fails ]
    }
    sp_off() { record profile-off; }
    owners() { if [ -f "$R/owners" ]; then cat "$R/owners"; fi; }
    sleep() { :; }
    timeout() {
        shift
        [ "$1:$2:$3:$4" = "udevadm:trigger:--action=add:$R/sys/devices/trial/interface" ] || return 1
        record rediscover
        printf 'usb_speaker\n' > "$R/route"
        case "$case_name" in
            endpoint-changes) printf '2\n' > "$R/endpoint" ;;
            unexpected-restart) printf '3\n' > "$R/invocation" ;;
            udev-fails) return 1 ;;
        esac
    }
    # Intercept the playback test while running the real configuration CLI.
    sh() {
        if [ "$2" = probe ]; then record probe; else command sh "$@"; fi
    }
}

check() {
    if ! "$@"; then die "$case_name failed.  See $R/output and $R/trace for this run."; fi
}
missing() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
expect_trace() { [ "$(cat "$R/trace")" = "$1" ]; }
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
        dangling) ln -s "$R/unrelated" "$alsa_link" ;;
        user-config) printf 'user config\n' > "$alsa_link" ;;
        scope-changed) : > "$R/bad-scope" ;;
    esac
    rc=0
    # Keep errexit active inside the child when the parent examines its result.
    set +e
    (alsa_start A7P 2 "$digest") > "$R/output" 2>&1
    rc=$?
    set -e
    case "$case_name" in
        success)
            check test "$rc" = 0
            expected=$(printf '%s\n' "$trace_recovery" | awk '{print} $0=="rediscover" {print "monitor"}')
            check expect_trace "$expected"
            ;;
        endpoint-changes|unexpected-restart|udev-fails|silent-output)
            check test "$rc" = 1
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

for test in success manual-route endpoint-changes unexpected-restart udev-fails profile-fails interrupted silent-output \
    restart-fails restore-fails dangling user-config scope-changed; do
    (run_case "$test")
    passed=$((passed + 1))
    printf 'ok   %s\n' "$test"
done
(
    case_name=stock_runtime
    setup "$case_name"
    # Restore the real inspection functions for paths and systemd responses.
    # shellcheck source=alsa/session.sh
    . "$HERE/alsa/session.sh"
    AUDIOD="$R/usr/sbin/audiod"
    mkdir -p "$R/usr/sbin" "$R/usr/lib" "$R/proc/101" "$R/proc/102"
    lib="$R/usr/lib/libasound.so.2.0.0"
    : > "$lib"
    : > "$R$alsa_preload"
    : > "$alsa_exe"
    : > "$AUDIOD"
    ln -s libasound.so.2.0.0 "$R/usr/lib/libasound.so.2"
    ln -s "$alsa_exe" "$R/proc/101/exe"
    ln -s "$AUDIOD" "$R/proc/102/exe"
    ln -s / "$R/proc/101/root"
    printf 'Uid:\t0\t0\t0\t0\n' > "$R/proc/101/status"
    printf '/usr/sbin/audiooutputd\000' > "$R/proc/101/cmdline"
    printf 'INVOCATION_ID=%032d\000HOME=/home/root\000LD_PRELOAD=%s\000' 1 "$alsa_preload" > "$R/proc/101/environ"
    printf '101 (audiooutputd) S 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 123\n' > "$R/proc/101/stat"
    printf 'boot\n' > "$R/proc/sys/kernel/random/boot_id"
    printf '100-200 r-xp 00000000 00:00 100 %s\n' "$lib" "$R$alsa_preload" > "$R/proc/101/maps"
    alsa_ctl() {
        unit=$2
        case "$3:$4:${5:-}" in
            --all:-p:FragmentPath)
                printf 'FragmentPath=/usr/lib/systemd/system/%s\n' "$unit"
                printf 'DropInPaths=\nNeedDaemonReload=no\nBoundBy=\nConsistsOf=\nPropagatesStopTo=\n'
                if [ "$unit" = audiod.service ]; then printf 'RequiredBy=\n'
                else printf 'RequiredBy=%s\n' "${required_by:-audiod.service}"; fi
                ;;
            -p:Type:--value) printf 'simple\n' ;;
            -p:Restart:--value) printf 'on-failure\n' ;;
            -p:Environment:--value) printf 'LD_PRELOAD=%s\n' "$alsa_preload" ;;
            -p:ExecStart:--value)
                printf '{ path=/usr/sbin/audiooutputd ; argv[]=/usr/sbin/audiooutputd ; ignore_errors=no ; pid=101 ; status=0/0 }\n'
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
    check test "$(alsa_running)" = "$(printf '101 %032d 123 boot %032d' 1 2)"
    if required_by='audiod.service unrelated.service' alsa_scope; then die "Unexpected restart dependency accepted."; fi
    if burst=2 alsa_quiet; then die "Unsafe systemd rate limit accepted."; fi
    printf 'ALSA_CONFIG_PATH=/unknown\000' >> "$R/proc/101/environ"
    if alsa_running; then die "Unknown process ALSA config accepted."; fi
)
passed=$((passed + 1))
printf 'ok   stock_runtime\n'
printf '%s ALSA lifecycle tests passed\n' "$passed"
