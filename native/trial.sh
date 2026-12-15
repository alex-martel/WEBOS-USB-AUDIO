#!/bin/sh
# Standalone supervised experiment. Never invoked by the app or at boot.
set -eu
umask 077
PATH=/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/bin
export PATH
asound=/proc/asound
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

prop() { systemctl show "$unit" -p "$1" --value; }

stock_unit() {
    paths=$(prop DropInPaths) || return 1
    [ -z "$paths" ] && [ "$(prop NeedDaemonReload)" = no ] &&
    [ "$(prop Type)" = simple ] && [ "$(prop Restart)" = on-failure ] &&
    [ "$(prop Environment)" = "LD_PRELOAD=$stock" ] || return 1
    command_line=$(prop ExecStart) || return 1
    case $command_line in
        *"} ; {"*) return 1 ;;
        "{ path=$exe ; argv[]=$exe ; "*"; }") ;;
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
    awk -v file="$hook" -v want="$2" '
        $6 == "/usr/lib/libsystrim.so.3.0.0" && NF == 6 {stock=1}
        $6 == file {seen=1; if (NF != 6) invalid=1}
        END {exit !(stock && !invalid && seen+0 == want)}
    ' "/proc/$pid/maps" && [ "$pid" = "$(prop MainPID)" ]
}

# Run from the root of a private reviewed mirror on the build host.
inventory() {
    sha256sum usr/sbin/audiooutputd usr/lib/libc.so.6 usr/lib/ld-linux.so.3 \
        usr/lib/libasound.so.2.0.0 usr/lib/libsystrim.so.3.0.0 usr/lib/libumi.so.1.0.0 \
        usr/share/alsa/alsa.conf etc/asound.conf run/ua-trial/hook.so \
        run/ua-trial/ua.js run/ua-trial/trial.sh
}

# Compare a host-reviewed set of hashes. Never learn a baseline on the TV.
preflight() {
    [ -f "$hook" ] && [ ! -L "$hook" ] && [ -x "$hook" ] || exit 1
    [ ! -e request ]
    stock_unit
    running "$stock" 0
    [ "$(prop NRestarts)" = 0 ]
    [ "$(prop RestartMode)" = normal ]
    [ "$(prop StartLimitAction)" = none ]
    [ "$(prop FailureAction)" = none ]
    [ "$(prop StartLimitBurst)" -ge 3 ]
    onfailure=$(prop OnFailure)
    [ -z "$onfailure" ]
    [ "$(prop StartLimitIntervalUSec)" = 10s ]
    # Leave a full quiet start-limit window before arming.
    sleep 11
    [ "$pid" = "$(prop MainPID)" ]
    [ ! -e selection ]
    [ ! -L selection ]
    [ ! -L "$drop" ]
    [ ! -e "$conf" ] && [ ! -L "$conf" ] || exit 1
    [ ! -e /var/lib/webosbrew/usb-audio/copying ]
    [ "$(cat /var/lib/webosbrew/usb-audio/owners)" = org.ohmybahgosh.usbaudio ]
    [ "$(readlink -f "$stock")" = /usr/lib/libsystrim.so.3.0.0 ]
    for lib in libc.so.6 ld-linux.so.3 libasound.so.2.0.0 libsystrim.so.3.0.0 libumi.so.1.0.0; do
        file=/usr/lib/$lib
        range=$(awk -v f="$file" '$6==f && NF==6 && !seen++ {print $1}' "/proc/$pid/maps")
        [ -n "$range" ]
        [ "$file" -ef "/proc/$pid/map_files/$range" ]
    done
    [ "$exe" -ef "/proc/$pid/exe" ]
    cd /
    sums=$(inventory)
    approved=$(cat "$base/reviewed.sha256")
    [ -n "$approved" ] && [ "$sums" = "$approved" ] || exit 1
    cd "$base"
}

select_endpoint() {
    set -- "$asound"/card*/stream*
    [ "$#" = 1 ] && [ "${1##*/}" = stream0 ] || return 1
    dir=${1%/*}
    set -- "$dir"/pcm*p
    [ "$#" = 1 ] && [ "$1" = "$dir/pcm0p" ] && [ -d "$1" ] || return 1
    card=${dir##*card}
    inode=$(stat -c %i "$dir") || return 1
    id=$(cat "$dir/id") || return 1
    case $id in ''|*[!a-zA-Z0-9_-]*) return 1 ;; esac
    [ "${#id}" -le 15 ] || return 1
    case $id in *[!0-9]*) ;; *) return 1 ;; esac
    case $card in ''|*[!0-9]*|????*) return 1 ;; esac
    status=$dir/pcm0p/sub0
    awk -v p="$pid" '$1=="state:" && $2=="OPEN" {open=1}
        $1=="owner_pid" && $3==p {owner=1}
        END {exit !(open && owner)}' "$status/status" || return 1
    [ "$(cat "$status/hw_params")" = 'no setup' ] || return 1
    awk -v c="$card" '/\]: USB-Audio - / {n++; card=$1} END {exit !(n==1 && c==card)}' "$asound/cards" || return 1
    classification=$(node "$base/ua.js" playback < "$dir/stream0") || return 1
    [ "$classification" = conversionCandidate ] || return 1
    [ "$inode" = "$(stat -c %i "$dir")" ] || return 1
    printf '%s %s %s conversionCandidate\n' "$card" "$id" "$inode"
}

disarm() {
    if [ -d ticket ]; then rmdir ticket || return 1; fi
    if [ -e "$conf" ] || [ -L "$conf" ]; then
        [ ! -L "$conf" ] && [ "$conf" -ef override ] || return 1
        rm "$conf" || return 1
    fi
    if ! stock_unit; then systemctl daemon-reload || return 1; fi
    stock_unit
}

restore() {
    rm -f "$base/selection" || return 1
    disarm || return 1
    if [ -e attempted ] && ! running "$stock" 0; then
        mkdir restoring || return 1
        systemctl restart "$unit" || return 1
        sleep 1
        running "$stock" 0 || return 1
    fi
    if [ -e created-drop ]; then
        rmdir "$drop" || return 1
        rm created-drop || return 1
    fi
    rm -f attempted override || return 1
    if [ -d restoring ]; then rmdir restoring || return 1; fi
    cd "$base" && rmdir request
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

start() {
    echo 'Checking stock service and reviewed files before activation.'
    preflight
    echo 'Checking the USB playback endpoint.'
    decision=$(select_endpoint)
    mkdir request
    cd request
    trap finish EXIT
    trap 'exit 1' INT TERM HUP
    read -r now _ < /proc/uptime
    deadline=$((${now%%.*} + 30))
    cat > override <<UNIT
[Service]
ExecStart=
ExecStart=/bin/sh -c 'if (cd $base/request && /bin/sh $base/trial.sh claim $$ $deadline); then export LD_PRELOAD=$stock:$hook; fi; exec $exe'
UNIT
    if [ ! -d "$drop" ]; then
        mkdir -m 755 "$drop"
        : > created-drop
    fi
    ln override "$conf"
    systemctl daemon-reload
    [ "$(prop DropInPaths)" = "$conf" ]
    [ "$(prop MainPID)" = "$pid" ]
    current=$(select_endpoint)
    [ "$current" = "$decision" ]
    printf '%s\n' "$decision" > "$base/selection"
    : > attempted
    mkdir ticket
    systemctl restart "$unit"
    disarm
    sleep 1
    running "$stock:$hook" 1
    echo 'Trial mapped. Press Enter to restore stock audio.'
    read -r _
}

# Manual entry point
case ${1:-} in
    inventory)
        # Host only. Run from a disposable mirror with the native sources.
        (cd native && sh check-elf.sh ../run/ua-trial/hook.so hook \
            ../usr/lib/libc.so.6 ../usr/lib/ld-linux.so.3 ../usr/lib/libasound.so.2.0.0) >&2
        inventory
        exit ;;
    check|start|restore) ;;
    *) echo 'Usage: trial.sh check|start|restore' >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ]
[ ! -L "$base" ]
[ "$(stat -c '%u:%a' "$base")" = 0:700 ]
cd "$base"
if [ "$1" = check ]; then
    preflight
    select_endpoint
    exit
fi
if [ "$1" = restore ]; then
    [ -d request ] || exit 0
    cd request
    restore
    exit
fi

[ -t 0 ]
start
