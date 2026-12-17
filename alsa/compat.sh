#!/bin/sh
# Native USB ALSA configuration and one-shot playback probe.
set -eu
export LC_ALL=C

ROOT=${UA_ROOT:-}
ASOUND=$ROOT/proc/asound
SYS=$ROOT/sys
STOCK=$ROOT/usr/share/alsa/alsa.conf

fail() { printf '%s\n' "$*" >&2; exit 1; }

card_name() {
    case "$1" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
    case "$1" in *[A-Za-z_]*) [ "${#1}" -le 15 ] ;; *) return 1 ;; esac
}

card_index() {
    case "$1" in [0-9]|[1-9][0-9]) return 0 ;; *) return 1 ;; esac
}

invocation() {
    case "$1" in *[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
    [ "${#1}" -eq 32 ]
}

config_path() {
    case "$1" in /*) ;; *) return 1 ;; esac
    case "$1" in *[!A-Za-z0-9_./-]*) return 1 ;; esac
}

# Stable dispatch for device 0. The gate chooses the current index on
# each open, even when ALSA has cached this configuration across a replug.
override() {
    if ! card_name "$1" || ! card_index "$2" || ! config_path "$3"; then
        fail "Invalid card, index or authorization path."
    fi
    printf 'ua_alsa.candidate."%s".d0 "ua_alsa.lookup"\n' "$1"
    awk 'BEGIN {for (i=0; i<100; i++) printf "ua_alsa.candidate.\"%d\".d0 \"ua_alsa.lookup\"\n", i}'
    cat <<CONFIG
ua_alsa.lookup {
    @args [ CARD SUBDEV ]
    @args.CARD { type string }
    @args.SUBDEV { type integer }
    @func refer
    file "$3"
    name {
        @func concat
        strings [
            "ua_alsa_gate.i"
            { @func getenv vars [ INVOCATION_ID ] default "none" }
            "." \$CARD ":CARD=" \$CARD ",SUBDEV=" \$SUBDEV
        ]
    }
    default {
        type hw
        card \$CARD
        device 0
        subdevice \$SUBDEV
        hint {
            show { @func refer name defaults.namehint.extended }
            description "Direct hardware device without any conversions"
        }
    }
}
CONFIG
    cat <<'CONFIG'
pcm.!hw {
    @args [ CARD DEV SUBDEV ]
    @args.CARD {
        type string
        default {
            @func getenv
            vars [ ALSA_PCM_CARD ALSA_CARD ]
            default { @func refer name defaults.pcm.card }
        }
    }
    @args.DEV {
        type integer
        default {
            @func igetenv
            vars [ ALSA_PCM_DEVICE ]
            default { @func refer name defaults.pcm.device }
        }
    }
    @args.SUBDEV {
        type integer
        default { @func refer name defaults.pcm.subdevice }
    }
    @func refer
    name {
        @func concat
        strings [
            "ua_alsa.candidate." $CARD ".d" $DEV
            ":CARD=" $CARD ",SUBDEV=" $SUBDEV
        ]
    }
    default {
        type hw
        card $CARD
        device $DEV
        subdevice $SUBDEV
        hint {
            show { @func refer name defaults.namehint.extended }
            description "Direct hardware device without any conversions"
        }
    }
}
CONFIG
}

# Replace the whole authorization subtree each time ALSA reads the file.
# The outer refer supplies stock hw when evaluation of the candidate fails.
authorize() {
    invocation "$1" || fail "Invalid invocation ID."
    if ! card_name "$2" || ! card_index "$3"; then fail "Invalid authorized card or index."; fi
    printf '!ua_alsa_gate {\n'
    for key in "$2" "$3"; do
        cat <<CONFIG
 i$1."$key" {
    @args [ CARD SUBDEV ]
    @args.CARD { type string }
    @args.SUBDEV { type integer }
    @func refer
    name {
        @func concat
        strings [
            "ua_alsa_gate.valid." { @func card_id card \$CARD }
            ".n" { @func card_inum card \$CARD } ":SUBDEV=" \$SUBDEV
        ]
    }
    default { type hw card \$CARD device 0 subdevice \$SUBDEV }
 }
CONFIG
    done
    cat <<CONFIG
 valid."$2".n$3 {
    @args [ SUBDEV ]
    @args.SUBDEV { type integer }
    type asym
    playback.pcm {
        type plug
        slave.pcm { type hw card "$2" device 0 subdevice \$SUBDEV }
    }
    capture.pcm { type hw card "$2" device 0 subdevice \$SUBDEV }
 }
}
CONFIG
}

disarm() { printf '%s\n' '!ua_alsa_gate {}'; }

# Only exercise the playback layout observed in the trial.
endpoint() (
    card=$ASOUND/card$2
    [ "$(cat "$card/id")" = "$1" ] && [ -d "$card/pcm0p/sub0" ] || return 1
    set -- "$card"/pcm*p
    [ "$#" -eq 1 ] && [ "$1" = "$card/pcm0p" ] || return 1
    link=$SYS/class/sound/${card##*/}/device
    path=$(readlink -f "$link") || return 1
    case "$path" in "$SYS"/devices/*) ;; *) return 1 ;; esac
    [ "$path/subsystem" -ef "$SYS/bus/usb" ] &&
        grep -Fxq DEVTYPE=usb_interface "$path/uevent" || return 1
    layout=$(awk '
        /^Playback:$/ { playback = 1; next }
        /^Capture:$/ { playback = 0 }
        playback && $1 == "Interface" && $2 != "=" { interfaces++; interface=$2 }
        playback && $1 == "Altset" && $2 != "=" { altsets++; altset=$2 }
        playback && $1 == "Endpoint:" {
            endpoints++
            for (i=2; i<=NF; i++) endpoint=endpoint (i==2 ? "" : " ") $i
        }
        playback && $1 == "Format:" { formats++; format = ($0 ~ /Format:[ \t]+S24_3LE[ \t]*$/) }
        playback && $1 == "Channels:" { channels++; stereo = ($2 == 2 && NF == 2) }
        playback && $1 == "Rates:" { rates++; rate = ($2 == 48000 && NF == 2) }
        END {
            if (!(interfaces == 1 && interface ~ /^[0-9]+$/ &&
                  altsets == 1 && altset ~ /^[0-9]+$/ && endpoints <= 1 &&
                  formats == 1 && format && channels == 1 && stereo && rates == 1 && rate)) exit 1
            print interface ":" altset ":" endpoint
        }
    ' "$card/stream0") || return 1
    vendor=$(cat "$path/../idVendor") || return 1
    product=$(cat "$path/../idProduct") || return 1
    [ -n "$vendor" ] && [ -n "$product" ] || return 1
    serial=''
    if [ -e "$path/../serial" ]; then serial=$(cat "$path/../serial") || return 1; fi
    # An empty serial is a compatibility match on the same port, with
    # the same device IDs and playback layout.
    case "$serial" in
        *[!A-Za-z0-9._-]*) serial='' ;;
        *[!0]*) ;;
        *) serial='' ;;
    esac
    printf '%s:%s:%s:%s\n' "$vendor" "$product" "$serial" "$layout"
    stat -c '%d:%i' "$card" "$path" || return 1
    printf '%s\n' "$vendor" "$product"
    cat "$path/../busnum" "$path/../devnum" || return 1
    printf '%s\n' "$path"
)

# Run one fresh ALSA process. The config directory is private and temporary.
# A successful probe gives no permission to change the service or its config.
probe() (
    card=$1 index=$2
    if ! card_name "$1" || ! card_index "$2"; then fail "Invalid card or index."; fi
    if ! config_path "$STOCK" || [ ! -r "$STOCK" ]; then fail "Stock ALSA config is unavailable."; fi
    [ -z "${LD_PRELOAD:-}${LD_AUDIT:-}" ] || fail "Run the probe without loader preloads or auditing."
    before=$(endpoint "$1" "$2") || fail "USB playback endpoint does not match the trial layout."
    id=$(tr -d '-' < "$ROOT/proc/sys/kernel/random/uuid")
    invocation "$id" || fail "Could not get a fresh invocation ID."
    umask 077
    dir=$(mktemp -d /tmp/ua-alsa-probe.XXXXXXXX) || exit 1
    trap 'rm -f "$dir/probe.conf" "$dir/auth.conf"; rmdir "$dir"' EXIT
    trap 'exit 1' HUP INT TERM
    {
        printf '<%s>\n' "$STOCK"
        override "$1" "$2" "$dir/auth.conf"
    } > "$dir/probe.conf"
    authorize "$id" "$1" "$2" > "$dir/auth.conf"
    [ "$(endpoint "$1" "$2")" = "$before" ] || fail "USB endpoint changed before playback."
    pcm="hw:$1,0"
    shift 2
    status=0
    timeout 5 env -i LC_ALL=C HOME="$dir" XDG_CONFIG_HOME="$dir" \
        ALSA_CONFIG_DIR="${STOCK%/*}" ALSA_CONFIG_PATH="$dir/probe.conf" INVOCATION_ID="$id" \
        "$@" -D "$pcm" -v -t raw -f S16_LE -c 2 -r 48000 -d 1 /dev/zero || status=$?
    [ "$(endpoint "$card" "$index")" = "$before" ] || fail "USB endpoint changed during playback."
    exit "$status"
)

case "$#:${1:-}" in
    4:config) override "$2" "$3" "$4" ;;
    4:authorize) authorize "$2" "$3" "$4" ;;
    1:disarm) disarm ;;
    3:endpoint)
        if ! card_name "$2" || ! card_index "$3"; then fail "Invalid card or index."; fi
        endpoint "$2" "$3"
        ;;
    3:probe)
        player=$(command -v aplay) || fail "No ALSA player found."
        config_path "$player" || fail "The ALSA player needs an absolute path."
        probe "$2" "$3" "$player"
        ;;
    5:probe-with-loader)
        if ! config_path "$4" || ! config_path "$5"; then fail "Invalid stock loader or player path."; fi
        case "${4%/*}:${4##*/}" in
            "$ROOT/lib":ld-linux*.so.*|"$ROOT/usr/lib":ld-linux*.so.*|\
            "$ROOT/lib64":ld-linux*.so.*|"$ROOT/usr/lib64":ld-linux*.so.*) ;;
            *) fail "Invalid stock loader path." ;;
        esac
        case "$5" in "$ROOT/usr/bin/aplay"|"$ROOT/bin/aplay") ;; *) fail "Invalid stock player path." ;; esac
        probe "$2" "$3" "$4" "$5"
        ;;
    *) fail "Usage: compat.sh config CARD INDEX AUTH_FILE | authorize INVOCATION_ID CARD INDEX | disarm | probe CARD INDEX" ;;
esac
