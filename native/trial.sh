#!/bin/sh
# Per-boot native compatibility session.  Activation requires explicit consent.
set -eu
umask 077
PATH=/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/bin
export PATH
asound=/proc/asound
sysfs=/sys
shared=/var/lib/webosbrew/usb-audio
watch_run=/tmp/usb-audio
base=/run/ua-trial
unit=audiooutputd.service
drop=/run/systemd/system/$unit.d
stock=/usr/lib/libsystrim.so.3
exe=/usr/sbin/audiooutputd
hook=$base/hook.so
conf=$drop/90-ua-trial.conf

# Called inside the request directory. Consume even an expired request.
if [ "${1:-}" = claim ]; then
    rmdir ticket || exit 1
    [ . -ef "/proc/$2/cwd" ] || exit 1
    read -r now _ < /proc/uptime
    [ "${now%%.*}" -lt "$3" ]
    exit
fi

blocked() {
    printf 'Compatibility unavailable.  %s\n' "$*" >&2
    exit 1
}

trace() {
    [ -f "$watch_run/compat-trace" ] || return 0
    [ "$(wc -c < "$watch_run/compat-trace")" -lt 16384 ] || return 0
    read -r trace_time _ < /proc/uptime || return 0
    printf '%s %s\n' "$trace_time" "$*" >> "$watch_run/compat-trace" || :
}

prop() { systemctl show "$unit" -p "$1" --value; }

# A paired restart requires consent for the observed audiod dependency.
# Require named properties because --value hides missing data.
check_restart_scope() {
    scope=$unit
    if [ "$allow_audiod" = yes ]; then scope="$unit audiod.service"; fi
    for service in $scope; do
        for relation in RequiredBy BoundBy ConsistsOf PropagatesStopTo; do
            links=$(systemctl show "$service" --all -p "$relation") ||
                blocked "Cannot inspect $service $relation."
            expected="$relation="
            if [ "$service" = "$unit" ] && [ "$relation" = RequiredBy ] && [ "$allow_audiod" = yes ]; then
                expected=RequiredBy=audiod.service
            fi
            [ "$links" = "$expected" ] ||
                blocked "Unexpected restart scope for $service. $relation returned ${links:-no data}."
        done
    done
}

stock_unit() {
    paths=$(prop DropInPaths) || return 1
    [ -z "$paths" ] && [ "$(prop NeedDaemonReload)" = no ] &&
    [ "$(prop Type)" = simple ] && [ "$(prop Restart)" = on-failure ] &&
    [ "$(prop Environment)" = "LD_PRELOAD=$stock" ] || return 1
    command_line=$(prop ExecStart) || return 1
    case $command_line in
        *"}"*"{"*) return 1 ;;
        "{ path=$exe ; argv[]=$exe ; ignore_errors=no ; "*" ; status="*" }") ;;
        *) return 1 ;;
    esac
}

# Verify the actual process separately from the manager's next command.
running() {
    pid=$(prop MainPID) || return 1
    [ "$pid" -gt 1 ] && [ "$(prop ActiveState)" = active ] &&
    [ "$(readlink "/proc/$pid/exe")" = "$exe" ] &&
    [ "$(tr '\000' ' ' < "/proc/$pid/cmdline")" = "$exe " ] &&
    [ "$(tr '\000' '\n' < "/proc/$pid/environ" | grep '^LD_PRELOAD=')" = "LD_PRELOAD=$1" ] &&
    awk -v file="$hook" -v want="$2" -v preload="$(readlink -f "$stock")" '
        $6 == preload && NF == 6 {stock=1}
        $6 == file {seen=1; if (NF != 6) invalid=1}
        END {exit !(stock && !invalid && seen+0 == want)}
    ' "/proc/$pid/maps" && [ "$pid" = "$(prop MainPID)" ]
}

# Return a kernel reference to the mapped object, even if the installation
# has since replaced its pathname.  Reject multiple matching objects.
mapped_file() {
    range=$(UA_MAP_PATTERN=$1 awk '
        $6 ~ ENVIRON["UA_MAP_PATTERN"] {
            if (NF != 6 || (range && (dev != $4 || inode != $5))) invalid=1
            if (!range) {range=$1; dev=$4; inode=$5}
        }
        END {if (!range || invalid) exit 1; print range}
    ' "/proc/$pid/maps") || return 1
    entry=/proc/$pid/map_files/$range
    installed=$(readlink "$entry") || return 1
    [ -f "$entry" ] && [ "$installed" -ef "$entry" ] || return 1
    printf '%s\n' "$entry"
}

# Compare the service's NUL-delimited environment with the manager's next
# launch.  Keep the caller's library path out of the probe in either case.
library_path() {
    awk '/^LD_LIBRARY_PATH=/ {
        if (++n > 1 || $0 !~ /^LD_LIBRARY_PATH=\/[A-Za-z0-9_.\/+-]*(:\/[A-Za-z0-9_.\/+-]*)*$/) invalid=1
        print
    } END { exit invalid+0 }'
}

probe_runtime() (
    # Escape embedded newlines before splitting records so another value
    # cannot masquerade as a loader variable.
    entries=$(tr '\n\000' '\001\n' < "$1") || return 1
    service_path=$(printf '%s\n' "$entries" | library_path) || return 1
    manager=$(systemctl show-environment) || return 1
    manager_path=$(printf '%s\n' "$manager" | library_path) || return 1
    [ "$manager_path" = "$service_path" ] || return 1
    unset LD_LIBRARY_PATH
    if [ -n "$service_path" ]; then
        export LD_LIBRARY_PATH="${service_path#LD_LIBRARY_PATH=}"
    fi
    shift
    exec "$base/probe" "$@"
)

# Read-only loader check.  Use the ALSA object backing the running service,
# including when its filename differs from the build image.
runtime_check() {
    pid=$(prop MainPID) || blocked 'Cannot identify audiooutputd.'
    case $pid in ''|0|1|*[!0-9]*) blocked 'audiooutputd is not running.' ;; esac
    [ / -ef "/proc/$pid/root" ] && [ /proc/self/ns/mnt -ef "/proc/$pid/ns/mnt" ] ||
        blocked 'Cannot reproduce the audio service filesystem.'
    alsa=$(mapped_file '/libasound\.so\.2(\.[0-9]+)*$') || blocked 'Cannot verify the mapped ALSA library.'
    loader=$(mapped_file '/(ld-linux\.so\.3|ld-[0-9.]+\.so)$') || blocked 'Cannot verify the mapped ARM loader.'
    libc=$(mapped_file '/(libc\.so\.6|libc-[0-9.]+\.so)$') || blocked 'Cannot verify the mapped C library.'
    trace "probe begin"
    probe_runtime "/proc/$pid/environ" "$hook" "$alsa" "$loader" "$libc" || blocked 'The loader or ALSA runtime check failed.'
    trace "probe end"
    [ "$pid" = "$(prop MainPID)" ] || blocked 'audiooutputd changed during the check.'
}

# Verify the fixed set of files staged from the app build.
# Firmware and LG libraries are checked against the running process instead.
verify_artifacts() {
    sums=$(sha256sum hook.so probe trial.sh ua.js) || blocked 'Cannot hash the staged application files.'
    approved=$(cat artifacts.sha256) || blocked 'Missing application build checksums.'
    [ -n "$approved" ] && [ "$sums" = "$approved" ] || blocked 'Staged files differ from the reviewed build.'
}

# Verify the running service and packaged library before arming a launch.
check_owner() {
    [ ! -e "$shared/copying" ] || blocked 'Copier active.'
    grep -Fxq org.ohmybahgosh.usbaudio "$shared/owners" ||
        blocked 'USB Audio must own the native switch.'
}

preflight() {
    trace "preflight begin"
    verify_artifacts
    check_restart_scope
    [ -f "$hook" ] && [ ! -L "$hook" ] && [ -x "$hook" ] ||
        blocked 'The trial library is missing, linked or not executable.'
    [ ! -e request ] || blocked 'An earlier request still exists.'
    stock_unit || blocked 'Unexpected service command, environment or overrides.'
    running "$stock" 0 || blocked 'Cannot confirm the stock audiooutputd process and preload.'
    # BusyBox adds these when entering sh. Only unset them for a matching baseline.
    env_lines=$(tr '\000' '\n' < "/proc/$pid/environ") || blocked 'Cannot read stock environment.'
    if printf '%s\n' "$env_lines" | grep -E '^(PWD|SHLVL|LD_AUDIT|ALSA_CONFIG_PATH|ALSA_PLUGIN_DIR)=' >/dev/null; then
        blocked 'Cannot reproduce the service loader, ALSA or shell environment.'
    fi
    unset env_lines
    awk '$1=="Uid:" && $3=="0" {ok=1} END {exit !ok}' "/proc/$pid/status" ||
        blocked 'audiooutputd must run as root for this private trial.'
    for path in trial.sh hook.so probe; do
        [ "$base/$path" -ef "/proc/$pid/root$base/$path" ] ||
            blocked "The service filesystem does not expose $path."
    done
    [ "$(prop NRestarts)" = 0 ] || blocked 'Automatic restarts recorded or unknown.'
    [ "$(prop RestartMode)" = normal ] || blocked 'Unexpected RestartMode.'
    [ "$(prop StartLimitAction)" = none ] || blocked 'Unexpected StartLimitAction.'
    [ "$(prop FailureAction)" = none ] || blocked 'Unexpected FailureAction.'
    [ "$(prop StartLimitBurst)" -ge 3 ] || blocked 'Insufficient start limit.'
    onfailure=$(prop OnFailure) || blocked 'Cannot read OnFailure.'
    [ -z "$onfailure" ] || blocked 'Unexpected OnFailure handler.'
    [ "$(prop StartLimitIntervalUSec)" = 10s ] || blocked 'Unexpected start-limit interval.'
    [ ! -e selection ] && [ ! -L selection ] || blocked 'Existing endpoint selection.'
    [ ! -L "$drop" ] && [ ! -e "$conf" ] && [ ! -L "$conf" ] ||
        blocked 'Conflicting service override or linked directory.'
    check_owner
    stock_map=$(mapped_file '/libsystrim\.so\.3(\.[0-9]+)*$') || blocked 'Cannot verify the stock preload mapping.'
    [ "$stock" -ef "$stock_map" ] || blocked 'The installed stock preload differs from the running service.'
    [ "$exe" -ef "/proc/$pid/exe" ] || blocked 'Executable identity changed.'
    checked_pid=$pid
    runtime_check
    [ "$pid" = "$checked_pid" ] || blocked 'Service changed during preflight.'
    trace "preflight end"
}

select_endpoint() {
    set -- "$asound"/card*/stream*
    [ "$#" = 1 ] && [ "${1##*/}" = stream0 ] || blocked "Expected exactly one USB stream0."
    dir=${1%/*}
    set -- "$dir"/pcm*p
    [ "$#" = 1 ] && [ "$1" = "$dir/pcm0p" ] && [ -d "$1" ] || blocked "Expected exactly one playback device at pcm0p."
    card=${dir##*card}
    inode=$(stat -c %i "$dir") || blocked "Cannot read the card inode."
    id=$(cat "$dir/id") || blocked "Cannot read the card ID."
    case $id in ''|*[!a-zA-Z0-9_-]*) blocked "Invalid ALSA card identity." ;; esac
    [ "${#id}" -le 15 ] || blocked "Invalid card ID length."
    case $id in *[!0-9]*) ;; *) blocked "Invalid ALSA card identity." ;; esac
    case $card in ''|*[!0-9]*|????*) blocked "Invalid ALSA card identity." ;; esac
    awk -v c="$card" '/\]: USB-Audio - / {n++; card=$1} END {exit !(n==1 && c==card)}' "$asound/cards" || blocked "USB card identity is ambiguous."
    classification=$(node "$base/ua.js" playback < "$dir/stream0") || blocked "Playback parser failed."
    [ "$classification" = conversionCandidate ] || blocked "Playback classification is $classification."
    [ "$inode" = "$(stat -c %i "$dir")" ] || blocked "USB card changed during inspection."
    printf '%s %s %s conversionCandidate\n' "$card" "$id" "$inode"
}

disarm() {
    trace "disarm begin"
    # The launcher can consume the ticket between the test and rmdir.
    if [ -d ticket ]; then rmdir ticket 2>/dev/null || :; fi
    [ ! -e ticket ] && [ ! -L ticket ] || return 1
    if [ -e "$conf" ] || [ -L "$conf" ]; then
        [ ! -L "$conf" ] && [ "$conf" -ef override ] || return 1
        rm "$conf" || return 1
    fi
    if ! stock_unit; then
        trace "disarm daemon-reload begin"
        systemctl daemon-reload || return 1
        trace "disarm daemon-reload end"
    fi
    stock_unit || return 1
    trace "disarm end"
}

restore() {
    rm -f "$base/selection" || return 1
    # A cancelled preflight has no service configuration to withdraw.
    if [ -e override ] || [ -e attempted ]; then disarm || return 1; fi
    if [ -e attempted ] && ! running "$stock" 0; then
        # Recovery can run in a fresh shell.  Use the original consent and
        # recheck the manager before issuing a second restart job.
        allow_audiod=no
        if [ -f paired ]; then allow_audiod=yes; fi
        (check_restart_scope) || return 1
        mkdir restoring || return 1
        systemctl restart "$unit" || return 1
        sleep 1
        running "$stock" 0 || return 1
    fi
    if [ -f paired ] && [ -e attempted ]; then
        systemctl is-active --quiet audiod.service || return 1
    fi
    if [ -e created-drop ]; then
        rmdir "$drop" || return 1
        rm created-drop || return 1
    fi
    rm -f attempted override paired app-restore-v1 watch-ready watch-failed live || return 1
    if [ -d restoring ]; then rmdir restoring || return 1; fi
    cd "$base" || return 1
    rmdir request || return 1
    if [ -f app-staged ]; then rm -f hook.so probe trial.sh ua.js artifacts.sha256; fi
}

finish() {
    result=$?
    trap - EXIT
    trap '' INT TERM HUP
    if ! restore; then
        echo 'Stock restoration unverified. Stop and inspect the service.' >&2
        exit 1
    fi
    echo 'Trial withdrawn.'
    exit "$result"
}

# Wake the existing Sound Out watcher before touching systemd.  An older
# watcher ignores the empty line and cannot acknowledge this request.
watch_attached() {
    watcher=$(cat watch-ready) || return 1
    [ "$watcher" = "$(cat "$watch_run/watch.pid")" ] && kill -0 "$watcher" 2>/dev/null
}

watch_ready() {
    "$base/probe" wake-watch "$watch_run/watch.fifo" || return 1
    count=0
    while [ "$count" -lt 3 ]; do
        if [ -s watch-ready ]; then
            watch_attached
            return $?
        fi
        sleep 1
        count=$((count + 1))
    done
    return 1
}

# Compare systemd timestamps with CLOCK_MONOTONIC.  /proc/uptime also
# counts suspend time and could make a recently started service look old.
monotonic_usec() {
    node -e 'var t = process.hrtime(); console.log(t[0] * 1000000 + Math.floor(t[1] / 1000))'
}

quiet_snapshot() (
    for service in $scope; do
        fields=$(systemctl show "$service" -p ActiveState -p MainPID -p InvocationID \
            -p ActiveEnterTimestampMonotonic -p StartLimitIntervalUSec -p StartLimitBurst) || return 1
        printf '%s\n' "$fields" | awk -F= '
            { p[$1]=$2 }
            END {
                if (p["ActiveState"] != "active" || p["MainPID"] !~ /^[1-9][0-9]*$/ ||
                    p["StartLimitIntervalUSec"] != "10s" || p["StartLimitBurst"]+0 < 3) exit 1
                print p["MainPID"], p["InvocationID"], ":" p["ActiveEnterTimestampMonotonic"]
            }' || return 1
    done
)

quiet_window() {
    trace "quiet-window calculation"
    baseline=$(quiet_snapshot) || blocked 'Cannot verify the active services and their start limits.'
    clock_us=$(monotonic_usec 2>/dev/null) || clock_us=''
    wait_s=$(printf '%s\n' "$baseline" | awk -v now="$clock_us" '
        { sub(/^:/, "", $NF); t=$NF
          if (NF != 3 || length($2) != 32 || $2 !~ /^[0-9a-f]+$/ ||
              now !~ /^[1-9][0-9]*$/ || t !~ /^[1-9][0-9]*$/ || t+0 > now+0) unknown=1
          else if (t+0 > latest) latest=t+0 }
        END { left=11-int((now-latest)/1000000); print unknown ? 11 : (left>0 ? left : 0) }')
    trace "quiet-window wait=$wait_s begin"
    if [ "$wait_s" -gt 0 ]; then sleep "$wait_s"; fi
    trace "quiet-window wait end"
    verify_quiet_scope
}

verify_quiet_scope() {
    observed=$(quiet_snapshot) && [ "$observed" = "$baseline" ] ||
        blocked 'An audio service changed during activation.'
}

# Only send an add event to the USB interface backing this ALSA card.
usb_interface() (
    link="$sysfs/class/sound/card${1%% *}/device"
    path=$(readlink -f "$link") || return 1
    case "$path" in "$sysfs"/devices/*) ;; *) return 1 ;; esac
    cd -P "$path" && [ . -ef "$link" ] && [ subsystem -ef "$sysfs/bus/usb" ] &&
        grep -Fxq DEVTYPE=usb_interface uevent || return 1
    stat -c '%d:%i' .
)

rediscover() (
    [ -n "$interface_id" ] && [ "$(select_endpoint)" = "$decision" ] || return 1
    link="$sysfs/class/sound/card${decision%% *}/device"
    cd -P "$link" || return 1
    [ "$(usb_interface "$decision")" = "$interface_id" ] &&
        [ "$(stat -c '%d:%i' .)" = "$interface_id" ] && [ . -ef "$link" ] || return 1
    udevadm trigger --action=add "$PWD"
)

start() {
    echo 'Checking the stock service and runtime libraries before activation.'
    preflight
    echo 'Checking the USB playback endpoint.'
    decision=$(select_endpoint)
    interface_id=$(usb_interface "$decision") || interface_id=
    quiet_window
    [ "$pid" = "$(prop MainPID)" ] || blocked 'Service PID changed.'
    mkdir request
    cd request
    trap finish EXIT
    trap 'exit 1' INT TERM HUP
    : > app-restore-v1
    trace "watcher readiness begin"
    watch_ready || blocked 'The installed USB Audio watcher cannot supervise this session.'
    trace "watcher ready"
    check_owner
    stock_unit || blocked 'The stock service changed during confirmation.'
    read -r now _ < /proc/uptime
    deadline=$((${now%%.*} + 30))
    cat > override <<UNIT
[Service]
ExecStart=
ExecStart=/bin/sh -c 'if (cd $base/request && /bin/sh $base/trial.sh claim $$ $deadline); then export LD_PRELOAD=$stock:$hook; fi; unset PWD SHLVL; exec $exe'
UNIT
    if [ ! -d "$drop" ]; then
        mkdir -m 755 "$drop"
        : > created-drop
    fi
    rm -f "$watch_run/compat-track"
    ln override "$conf"
    trace "activation daemon-reload begin"
    systemctl daemon-reload
    trace "activation daemon-reload end"
    [ "$(prop DropInPaths)" = "$conf" ]
    check_restart_scope
    [ "$(prop MainPID)" = "$pid" ]
    verify_quiet_scope
    current=$(select_endpoint)
    [ "$current" = "$decision" ]
    # Consent lasts for this session.  The hook checks the current device
    # on the first open, including after LG rediscovers a reconnected dongle.
    printf 'session\n' > "$base/selection"
    if [ "$allow_audiod" = yes ]; then : > paired; fi
    : > attempted
    mkdir ticket
    trace "controlled restart begin"
    if [ -f "$watch_run/compat-routing" ]; then : > "$watch_run/compat-restarted"; fi
    systemctl restart "$unit"
    trace "controlled restart end"
    # Type=simple can return before the shell has claimed its ticket.
    sleep 1
    disarm
    trace "loaded-hook verification begin"
    running "$stock:$hook" 1
    trace "loaded-hook verified"
    if [ "$allow_audiod" = yes ]; then
        systemctl is-active --quiet audiod.service
    fi
    watch_attached || blocked 'The USB Audio watcher exited during activation.'
    : > live
    trap - EXIT HUP INT TERM
    trace "udev rediscovery begin"
    if rediscover; then
        if [ -f "$watch_run/compat-routing" ]; then : > "$watch_run/compat-rediscovered"; fi
        trace "udev rediscovery sent"
    else
        trace "udev rediscovery skipped or failed"
        echo 'If LG does not show the USB output, reconnect the headset once.'
    fi
    echo 'Library loaded.  Use the Sound tab to turn compatibility off.'
}

lock_session() {
    command -v flock >/dev/null 2>&1 || blocked 'This TV lacks flock for safe activation and restoration.'
    exec 9<.
    if [ "$1" = restore ] && [ -f request/live ]; then
        # The watcher may request Off as the successful activation exits.
        flock -x 9 || blocked 'Cannot acquire the restoration lock.'
        return 0
    fi
    flock -n -x 9 || blocked 'Cannot acquire the session lock.  Another action may be running.'
    if [ "$1" != restore ]; then
        # A second open of the same directory must contend with the first.
        # After release it must succeed.  Test before writing any service state.
        exec 8<.
        if flock -n -x 8; then blocked 'The session lock does not exclude other callers.'; fi
        if ! flock -u 9 || ! flock -n -x 8 || ! flock -u 8 || ! flock -n -x 9; then
            blocked 'Cannot release and reacquire the session lock.'
        fi
        exec 8<&-
    fi
}

allow_audiod=no
case "${1:-}:${2:-}" in
    check:--allow-audiod-restart|enable:--allow-audiod-restart)
        allow_audiod=yes
        echo 'Both audio services may restart twice.  Pause playback and expect Sound Out to change.' >&2 ;;
    enable:--restart-audiooutputd) ;;
    enable:) blocked 'Confirm the audio interruption before activation.' ;;
    *:) ;;
    *) blocked 'Unknown compatibility option.' ;;
esac
[ "$#" -le 2 ] || blocked 'Too many arguments.'

# Manual entry point
case ${1:-} in
    runtime-check|check|enable|loaded|restore) ;;
    *) echo 'Usage: trial.sh runtime-check|check|enable|loaded|restore' >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || blocked 'Root required.'
[ ! -L "$base" ] && [ "$(stat -c '%u:%a' "$base")" = 0:700 ] ||
    blocked 'Expected a private root-owned mode 0700 trial directory.'
cd "$base"
if [ "$1" = loaded ]; then
    running "$stock:$hook" 1
    exit
fi
if [ "$1" = runtime-check ]; then
    verify_artifacts
    runtime_check
    exit
fi
# Keep activation and restoration mutually exclusive, including when the
# app and the watcher both request Off.  The kernel releases the
# lock if the controller exits unexpectedly.
lock_session "$1"
if [ "$1" = check ]; then
    case $(prop RequiredBy) in
        audiod.service) allow_audiod=yes ;;
    esac
    preflight
    select_endpoint >/dev/null
    if [ "$allow_audiod" = yes ]; then echo paired; else echo single; fi
    exit
fi
if [ "$1" = restore ]; then
    [ -d request ] || exit 0
    cd request
    restore
    exit
fi

start
