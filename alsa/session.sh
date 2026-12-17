# Sourced by usb-audio.sh for native ALSA compatibility.
# It uses the existing systemprofile and safe Sound Out handback functions.
# shellcheck shell=sh

alsa_home="$R/home/root"
alsa_link="$alsa_home/.asoundrc"
alsa_stock="$R/usr/share/alsa/alsa.conf"
alsa_exe="$R/usr/sbin/audiooutputd"
alsa_preload=/usr/lib/libsystrim.so.3
alsa_bsp_paths=/mnt/bsppart/bsp/lib:/mnt/bsppart/bsp/usr/lib:/mnt/license/usr/lib
alsa_unit=audiooutputd.service
alsa_compat="$HERE/alsa/compat.sh"

alsa_ctl() { timeout 5 systemctl "$@" < /dev/null; }
alsa_prop() { alsa_ctl show "$1" -p "$2" --value; }

alsa_library() (
    lib=$(readlink -f "$R/usr/lib/libasound.so.2") || return 1
    case "${lib%/*}:${lib##*/}" in
        "$R/lib":libasound.so.2.*|"$R/usr/lib":libasound.so.2.*) ;;
        *) return 1 ;;
    esac
    [ -f "$lib" ] || return 1
    printf '%s\n' "$lib"
)

# Overlay mounts can report a different device number in maps. Prefer
# the kernel's mapped file references for every segment of the library.
alsa_map_matches() (
    segments=$(awk -v stem="$2" '{
        name = $6
        sub(/^.*\//, "", name)
        if (index(name, stem) == 1) {
            if (NF != 6 || $6 !~ /^\// || $1 !~ /^[0-9a-f]+-[0-9a-f]+$/) bad = 1
            print $1, $4, $5
            found = 1
        }
    }
    END {exit !(found && !bad)}' "$1") || return 1
    refs="${1%/*}/map_files"
    if [ -d "$refs" ]; then
        # A missing, inaccessible or different reference must not fall back.
        while read -r range _; do
            [ "$refs/$range" -ef "$3" ] || return 1
        done <<EOF_SEGMENTS
$segments
EOF_SEGMENTS
        return 0
    fi
    # Without map_files, require both conventional maps fields to match.
    [ ! -e "$refs" ] && [ ! -L "$refs" ] || return 1
    identity=$(stat -L -c '%d %i' "$3") || return 1
    read -r device inode <<EOF_IDENTITY
$identity
EOF_IDENTITY
    awk -v dev="$device" -v inode="$inode" '
        function unpad(hex) { sub(/^0+/, "", hex); return length(hex) ? hex : "0" }
        BEGIN {
            if (dev !~ /^[0-9]+$/ || dev > 4294967295 || inode !~ /^[1-9][0-9]*$/) exit 1
            major = sprintf("%x", int(dev / 256) % 4096)
            minor = sprintf("%x", int(dev / 1048576) * 256 + dev % 256)
        }
        {
            if (split($2, pair, ":") != 2 || length(pair[1]) == 0 || length(pair[2]) == 0 ||
                unpad(pair[1]) != major || unpad(pair[2]) != minor || "i" $3 != "i" inode) bad = 1
            found = 1
        }
        END { exit !(found && !bad) }
    ' <<EOF_SEGMENTS
$segments
EOF_SEGMENTS
)

alsa_player_loader() (
    [ -z "${LD_PRELOAD:-}${LD_AUDIT:-}" ] || return 1
    lib=$(alsa_library) || return 1
    player=$1
    case "$player" in "$R/usr/bin/aplay"|"$R/bin/aplay") ;; *) return 1 ;; esac
    maps="$R/proc/${alsa_old%% *}/maps"
    # Use the daemon's glibc loader, so the architecture comes from the
    # running service and we never need to execute ldd or inspect ELF.
    loader=$(awk '{
        name = $6
        sub(/^.*\//, "", name)
        if (name ~ /^ld-linux.*\.so\.[0-9]+$/) print $6
    }' "$maps" | sort -u)
    case "${loader%/*}:${loader##*/}" in
        /lib:ld-linux*.so.*|/usr/lib:ld-linux*.so.*|/lib64:ld-linux*.so.*|/usr/lib64:ld-linux*.so.*) ;;
        *) return 1 ;;
    esac
    [ -x "$R$loader" ] && alsa_map_matches "$maps" ld-linux "$R$loader" || return 1
    loader_path="$R$loader"
    alias_path="$R/lib/${loader##*/}"
    if [ "$alias_path" -ef "$loader_path" ]; then loader_path=$alias_path; fi
    listing=$(timeout 5 env -i LC_ALL=C "$loader_path" --list "$player" < /dev/null) || return 1
    mapped=$(printf '%s\n' "$listing" |
        awk '$1 == "libasound.so.2" && $2 == "=>" {print $3}')
    case "$mapped" in /lib/*|/usr/lib/*|/lib64/*|/usr/lib64/*) ;; *) return 1 ;; esac
    [ "$R$mapped" -ef "$lib" ] || return 1
    printf '%s\n' "$loader_path"
)

# Check both sides of the one observed restart dependency.
alsa_scope() (
    for unit in "$alsa_unit" audiod.service; do
        fields=$(alsa_ctl show "$unit" --all -p FragmentPath -p DropInPaths -p NeedDaemonReload \
            -p RequiredBy -p Requires -p BoundBy -p ConsistsOf -p PropagatesStopTo \
            -p ExecStartPre -p ExecStartPost -p ExecStop -p ExecStopPost) || return 1
        case "$(printf '%s\n' "$fields" | sed -n 's/^FragmentPath=//p')" in
            "/lib/systemd/system/$unit"|"/usr/lib/systemd/system/$unit"|"/etc/systemd/system/$unit") ;;
            *) return 1 ;;
        esac
        for field in DropInPaths BoundBy ConsistsOf PropagatesStopTo; do
            printf '%s\n' "$fields" | grep -qx "$field=" || return 1
        done
        if printf '%s\n' "$fields" | grep -qE '^(ExecStartPre|ExecStartPost|ExecStop|ExecStopPost)=.+'; then
            return 1
        fi
        printf '%s\n' "$fields" | grep -qx NeedDaemonReload=no || return 1
        [ "$(alsa_prop "$unit" Type)" = simple ] &&
        [ "$(alsa_prop "$unit" Restart)" = on-failure ] || return 1
        if [ "$unit" = "$alsa_unit" ]; then
            printf '%s\n' "$fields" | grep -qx RequiredBy=audiod.service || return 1
            expected='path=/usr/sbin/audiooutputd ; argv[]=/usr/sbin/audiooutputd'
        else
            printf '%s\n' "$fields" | grep -qx RequiredBy= || return 1
            printf '%s\n' "$fields" | sed -n 's/^Requires=//p' |
                awk '{ for (i=1; i<=NF; i++) if ($i=="audiooutputd.service") found=1 } END {exit !found}' || return 1
            expected='path=/usr/sbin/audiod ; argv[]=/usr/sbin/audiod -d'
        fi
        command_line=$(alsa_prop "$unit" ExecStart) || return 1
        case "$command_line" in
            *'}'*'{ '*) return 1 ;;
            "{ $expected ; ignore_errors=no ; "*' ; status='*' }') ;;
            *) return 1 ;;
        esac
    done
    [ "$(alsa_prop "$alsa_unit" Environment)" = "LD_PRELOAD=$alsa_preload" ]
)

# Compare systemd's invocation with the actual executable and process
# environment. Include kernel start time and boot ID in the snapshot.
alsa_running() (
    fields=$(alsa_ctl show "$alsa_unit" -p MainPID -p InvocationID -p ActiveState) || return 1
    printf '%s\n' "$fields" | grep -qx ActiveState=active || return 1
    pid=$(printf '%s\n' "$fields" | sed -n 's/^MainPID=//p')
    invocation=$(printf '%s\n' "$fields" | sed -n 's/^InvocationID=//p')
    case "$pid" in ''|0|1|*[!0-9]*) return 1 ;; esac
    case "$invocation" in *[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
    [ "${#invocation}" = 32 ] || return 1
    proc="$R/proc/$pid"
    [ "$proc/exe" -ef "$alsa_exe" ] &&
    awk '$1 == "Uid:" && $2 == 0 && $3 == 0 && $4 == 0 && $5 == 0 {root=1} END {exit !root}' "$proc/status" &&
    [ "$(tr '\000' ' ' < "$proc/cmdline")" = '/usr/sbin/audiooutputd ' ] &&
    [ "$proc/root$alsa_home" -ef "$alsa_home" ] &&
    [ "$proc/root$R/tmp" -ef "$R/tmp" ] &&
    [ "$proc/root$alsa_stock" -ef "$alsa_stock" ] || return 1
    if [ -d "$ALSA_RUNTIME" ]; then
        [ "$proc/root$ALSA_RUNTIME" -ef "$ALSA_RUNTIME" ] || return 1
    fi
    lib=$(alsa_library) || return 1
    preload=$(readlink -f "$R$alsa_preload") || return 1
    case "$preload" in "$R/usr/lib"/libsystrim.so.3|"$R/usr/lib"/libsystrim.so.3.*) ;; *) return 1 ;; esac
    alsa_map_matches "$proc/maps" libasound.so "$lib" &&
    alsa_map_matches "$proc/maps" libsystrim.so "$preload" || return 1
    expected=$(printf '%s\n' HOME=/home/root "INVOCATION_ID=$invocation")
    case "$(tr '\000' '\n' < "$proc/environ" | LC_ALL=C sort |
             grep -E '^(HOME|INVOCATION_ID|LD_[A-Za-z0-9_]+|XDG_CONFIG_HOME|ALSA_[A-Za-z0-9_]+)=')" in
        "$(printf '%s\n' "$expected" "LD_PRELOAD=$alsa_preload")"|\
        "$(printf '%s\n' "$expected" "LD_LIBRARY_PATH=$alsa_bsp_paths" "LD_PRELOAD=$alsa_preload")") ;;
        *) return 1 ;;
    esac
    start=$(sed 's/.*) //' "$proc/stat" | awk '{print $20}') || return 1
    boot=$(cat "$R/proc/sys/kernel/random/boot_id") || return 1
    pair=$(alsa_ctl show audiod.service -p MainPID -p InvocationID -p ActiveState) || return 1
    printf '%s\n' "$pair" | grep -qx ActiveState=active || return 1
    audiod_pid=$(printf '%s\n' "$pair" | sed -n 's/^MainPID=//p')
    case "$audiod_pid" in ''|0|1|*[!0-9]*) return 1 ;; esac
    # shellcheck disable=SC2153 # AUDIOD is the stock path from usb-audio.sh.
    [ "$R/proc/$audiod_pid/exe" -ef "$AUDIOD" ] || return 1
    audiod=$(printf '%s\n' "$pair" | sed -n 's/^InvocationID=//p')
    case "$audiod" in *[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
    [ "${#audiod}" = 32 ] || return 1
    [ -n "$start" ] && [ -n "$boot" ] &&
    [ "$(alsa_prop "$alsa_unit" MainPID)" = "$pid" ] &&
    [ "$(alsa_prop "$alsa_unit" InvocationID)" = "$invocation" ] || return 1
    printf '%s %s %s %s %s\n' "$pid" "$invocation" "$start" "$boot" "$audiod"
)

# Use the manager's clock, and wait out its checked rate limit once.
alsa_quiet() (
    node=$(find_node) || return 1
    delay=0
    for unit in "$alsa_unit" audiod.service; do
        fields=$(alsa_ctl show "$unit" -p ActiveState -p ActiveEnterTimestampMonotonic \
            -p StartLimitIntervalUSec -p StartLimitBurst) || return 1
        current=$("$node" -e 'var t = process.hrtime(); console.log(t[0]*1000000 + Math.floor(t[1]/1000));') || return 1
        wait=$(printf '%s\n' "$fields" | awk -F= -v now="$current" '
            { field[$1] = $2 }
            END {
                since = field["ActiveEnterTimestampMonotonic"]
                if (field["ActiveState"] != "active" ||
                    field["StartLimitIntervalUSec"] != "10s" ||
                    field["StartLimitBurst"] + 0 < 3 ||
                    since !~ /^[1-9][0-9]*$/ || since > now) exit 1
                wait = 11 - int((now - since) / 1000000)
                print (wait > 0 ? wait : 0)
            }') || return 1
        if [ "$wait" -gt "$delay" ]; then delay=$wait; fi
    done
    if [ "$delay" -gt 0 ]; then sleep "$delay"; fi
)

alsa_dir_ok() {
    [ ! -L "$1" ] && [ -d "$1" ] || return 1
    case "$(stat -c '%u %a' "$1")" in
        "0 700"|"0 711"|"0 750"|"0 755") return 0 ;;
        *) return 1 ;;
    esac
}

# Check /tmp without writing to it. An existing private parent or lock
# must already have the expected ownership and mode.
alsa_runtime_ok() (
    [ ! -L "$R/tmp" ] && [ -d "$R/tmp" ] &&
    [ "$(stat -c '%u %a' "$R/tmp")" = "0 1777" ] &&
    awk -v path="$R/tmp" '$2 == path { ok=($3 == "tmpfs" && $4 ~ /(^|,)rw(,|$)/) } END {exit !ok}' "$MOUNTS" ||
        return 1
    if [ ! -e "$ALSA_RUNTIME" ] && [ ! -L "$ALSA_RUNTIME" ]; then return 0; fi
    [ ! -L "$ALSA_RUNTIME" ] && [ -d "$ALSA_RUNTIME" ] &&
    [ "$(stat -c '%u %a' "$ALSA_RUNTIME")" = "0 700" ] || return 1
    lock="$ALSA_RUNTIME/lock"
    if [ ! -e "$lock" ] && [ ! -L "$lock" ]; then return 0; fi
    [ ! -L "$lock" ] && [ -f "$lock" ] && [ "$(stat -c '%u %a' "$lock")" = "0 600" ]
)

alsa_legacy_present() {
    if [ -e "$ALSA_LEGACY_SESSION" ] || [ -L "$ALSA_LEGACY_SESSION" ]; then return 0; fi
    [ -L "$alsa_link" ] || return 1
    case "$(readlink "$alsa_link")" in
        "$ALSA_LEGACY_SESSION"/*) return 0 ;;
        *) return 1 ;;
    esac
}

# Independently reviewed C3 master, system config and PulseAudio includes.
# Another reviewed master can still use the existing master-only layout.
alsa_reviewed_c3() {
    printf '%s ' \
        fbcae1033c90a32bbda2d88296ba104ee0527dcbe2fec4380b1cee65f895b89c \
        a470cba89b214c332250fefd4c6c0a17b9d7dcb2af31d3fd5df7f40997e0736b \
        30c4fecdd487d78cb00e086b717a8fb1bee4965de30280a269aee4d6c85a5d91
    printf '%s\n' 89d452a26c518fec74ed8b9420d772424bad01051c345ce5c2fd5deb76653234
}

alsa_hash_matches() {
    [ -f "$1" ] && [ "$(sha256sum "$1" | awk '{print $1}')" = "$2" ]
}

alsa_config_clear() (
    alsa_runtime_ok && alsa_dir_ok "$R/home" && alsa_dir_ok "$alsa_home" || return 1
    if [ -e "$alsa_home/.config" ] || [ -L "$alsa_home/.config" ]; then
        alsa_dir_ok "$alsa_home/.config" || return 1
    fi
    for path in "$alsa_link" "$alsa_home/.config/alsa" "$R/usr/etc/asound.conf"; do
        [ ! -e "$path" ] && [ ! -L "$path" ] || return 1
    done
    read -r master system pulse default <<EOF_PROFILE
$(alsa_reviewed_c3)
EOF_PROFILE
    reviewed=''
    if [ "$alsa_digest" = "$master" ]; then
        reviewed=1
        [ ! -L "$R/etc/asound.conf" ] && alsa_hash_matches "$R/etc/asound.conf" "$system" || return 1
    else
        [ ! -e "$R/etc/asound.conf" ] && [ ! -L "$R/etc/asound.conf" ] || return 1
    fi
    pulse_dir='' default_dir=''
    for dir in "$R/var/lib/alsa/conf.d" "$R/usr/etc/alsa/conf.d" "$R/etc/alsa/conf.d"; do
        [ ! -L "$dir" ] || return 1
        for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
            if [ ! -e "$entry" ] && [ ! -L "$entry" ]; then continue; fi
            [ -n "$reviewed" ] && [ -L "$entry" ] || return 1
            name=${entry##*/}
            case "$name" in
                50-pulseaudio.conf)
                    [ -z "$pulse_dir" ] || return 1
                    pulse_dir=$dir hash=$pulse
                    ;;
                99-pulseaudio-default.conf)
                    [ -z "$default_dir" ] || return 1
                    default_dir=$dir hash=$default
                    ;;
                *) return 1 ;;
            esac
            target="$R/usr/share/alsa/alsa.conf.d/$name"
            [ "$(readlink -f "$entry")" = "$target" ] &&
                [ ! -L "$target" ] && alsa_hash_matches "$target" "$hash" || return 1
        done
    done
    if [ -n "$reviewed" ]; then
        [ -n "$pulse_dir" ] && [ "$pulse_dir" = "$default_dir" ] || return 1
    fi
)

alsa_idle_native() {
    [ "$MODE" = profile ] && [ -z "$(owners)" ] &&
    [ ! -e "$HOOK" ] && [ ! -L "$HOOK" ] && ! copying && ! sp_mounted &&
    ! copy_pid >/dev/null && ! watch_pid >/dev/null &&
    check_all && [ -z "$LIVE$STOCK" ] && [ "$KERNEL" = ready ] &&
    [ "$(sound_get)" = external_arc ]
}

alsa_find_index() (
    entries=$(usb_card_entries) || return 1
    found=''
    for number in $(printf '%s\n' "$entries" | awk '{print $1}'); do
        for pcm in "$ASOUND/card$number"/pcm*p; do
            if [ ! -d "$pcm" ]; then continue; fi
            [ -z "$found" ] || return 1
            found=$number
        done
    done
    case "$found" in [0-9]|[1-9][0-9]) printf '%s\n' "$found" ;; *) return 1 ;; esac
)

alsa_endpoint() {
    [ "$(alsa_find_index)" = "$alsa_index" ] &&
        sh "$alsa_compat" endpoint "$alsa_card" "$alsa_index" "${alsa_negotiation:-fixed}"
}

# Keep both the file write and rename within the private runtime directory.
alsa_gate() {
    if ! (set -C; sh "$alsa_compat" "$@" > "$ALSA_SESSION/gate.new"); then return 1; fi
    mv -f "$ALSA_SESSION/gate.new" "$ALSA_SESSION/gate.conf"
}

alsa_session_dir() {
    alsa_dir_ok "$ALSA_SESSION" && [ "$(stat -c '%a' "$ALSA_SESSION")" = 700 ] &&
        [ ! -L "$ALSA_SESSION/ref" ] && [ -f "$ALSA_SESSION/ref" ]
}

alsa_ref_path() (
    ref=$(cat "$ALSA_SESSION/ref") || return 1
    nonce=${ref#"$ALSA_SESSION/override."}
    nonce=${nonce%.conf}
    case "$nonce" in ''|*[!0-9a-f]*) return 1 ;; esac
    [ "${#nonce}" = 32 ] && [ "$ref" = "$ALSA_SESSION/override.$nonce.conf" ] || return 1
    printf '%s\n' "$ref"
)

alsa_owned_link() {
    ref=${1:-}
    if [ -z "$ref" ]; then ref=$(alsa_ref_path) || return 1; fi
    [ -L "$alsa_link" ] && [ "$(readlink "$alsa_link")" = "$ref" ]
}

# Turn Sound Out back only if LG still has USB selected. Preserve a later
# manual choice of a non-USB output, and never disable another app's flag.
alsa_handback() {
    alsa_output=$(sound_get)
    [ -n "$alsa_output" ] || return 1
    if is_usb "$alsa_output"; then sound_handback external_arc; else return 0; fi
}

alsa_wait_handback() (
    for delay in 0 1 2; do
        if [ "$delay" -gt 0 ]; then sleep "$delay"; fi
        if alsa_handback; then return 0; fi
    done
    return 1
)

alsa_restore() {
    if ! alsa_session_dir; then
        # Creation can be interrupted before any ownership record is written.
        alsa_dir_ok "$ALSA_SESSION" && rmdir "$ALSA_SESSION"
        return $?
    fi
    alsa_ref=$(alsa_ref_path) || return 1
    # Disarm even if Sound Out is temporarily unavailable.
    # An interrupted publisher can leave an uncommitted file. Unlink it
    # under the same session lock before making a fresh replacement.
    rm -f "$ALSA_SESSION/gate.new" && alsa_gate disarm || return 1
    if [ -f "$ALSA_SESSION/profile" ]; then alsa_handback || :; fi
    if alsa_owned_link; then rm "$alsa_link" || return 1; fi
    if [ -f "$ALSA_SESSION/profile" ]; then
        if [ -n "$(owners)" ] || ! sp_off || ! sp_live || [ -n "$LIVE" ]; then
            alsa_wait_handback || :
            return 1
        fi
        alsa_wait_handback || return 1
    fi
    if [ -f "$ALSA_SESSION/restart" ] && [ ! -f "$ALSA_SESSION/restored" ]; then
        # A restart that returned an error may still have been queued. Keep
        # its marker so a retry cannot queue another automatically.
        [ ! -f "$ALSA_SESSION/restoring" ] || return 1
        [ -f "$ALSA_SESSION/restarted" ] || return 1
        [ ! -e "$alsa_link" ] && [ ! -L "$alsa_link" ] || return 1
        recovery_from=$(alsa_running) && alsa_scope && alsa_quiet &&
        [ "$(alsa_running)" = "$recovery_from" ] && alsa_scope || return 1
        : > "$ALSA_SESSION/restoring" || return 1
        alsa_ctl restart "$alsa_unit" || return 1
        alsa_wait_restart "$recovery_from" >/dev/null || return 1
        : > "$ALSA_SESSION/restored" || return 1
    fi
    if [ -f "$ALSA_SESSION/profile" ]; then alsa_wait_handback || return 1; fi
    # Never recursively remove an unexpected directory.
    rm -f "$alsa_ref" "$ALSA_SESSION/gate.conf" "$ALSA_SESSION/gate.new" \
        "$ALSA_SESSION/profile" "$ALSA_SESSION/restart" "$ALSA_SESSION/restarted" "$ALSA_SESSION/restoring" \
        "$ALSA_SESSION/restored" "$ALSA_SESSION/ref" || return 1
    rmdir "$ALSA_SESSION"
}

alsa_finish() {
    alsa_result=$?
    trap - EXIT
    trap '' HUP INT TERM
    if ! alsa_restore; then
        die "ALSA restoration is incomplete.  Select HDMI eARC if needed and follow the development recovery notes."
    fi
    say "ALSA session restored."
    exit "$alsa_result"
}

# The leading service can return from restart before the dependent is ready.
# Poll for a new verified invocation and an active audiod, with one deadline.
alsa_wait_restart() (
    read -r _ old_id _ old_boot old_audiod <<EOF_OLD
$1
EOF_OLD
    n=0
    while [ "$n" -lt 5 ]; do
        if snap=$(alsa_running); then
            read -r _ new_id _ new_boot new_audiod <<EOF_NEW
$snap
EOF_NEW
            [ "$old_boot" = "$new_boot" ] || return 1
            if [ "$old_id" != "$new_id" ] && [ "$old_audiod" != "$new_audiod" ]; then
                printf '%s\n' "$snap"
                return 0
            fi
        fi
        sleep 1
        n=$((n + 1))
    done
    return 1
)

alsa_pcm_running_owner() {
    awk '
        { sub(/[ \t]*:[ \t]*/, ": ") }
        $1 == "owner_pid:" && $2 ~ /^[1-9][0-9]*$/ { owner=$2 }
        $1 == "state:" && $2 == "RUNNING" { running=1 }
        END {
            if (!running) exit 1
            print (owner ? owner : "?")
        }
    ' "$1/status" 2>/dev/null
}

alsa_check_pcm() {
    alsa_pcm="$ASOUND/card$1/pcm0p/sub0"
    pcm_owner=$(alsa_pcm_running_owner "$alsa_pcm") || return 0
    pcm_params=$(awk '
        $1 == "format:" && $2 ~ /^[A-Z0-9_]+$/ { format=$2 }
        $1 == "channels:" && $2 ~ /^[1-9][0-9]*$/ { channels=$2 }
        $1 == "rate:" && $2 ~ /^[1-9][0-9]*$/ { rate=$2 }
        $1 == "access:" && $2 ~ /^[A-Z0-9_]+$/ { access=$2 }
        END { print (format ? format : "?"), (channels ? channels : "?"),
                    (rate ? rate : "?"), (access ? access : "unknown") }
    ' "$alsa_pcm/hw_params" 2>/dev/null) || pcm_params='? ? ? unknown'
    # Ignore a stream that stopped or changed ownership during the sample.
    [ "$(alsa_pcm_running_owner "$alsa_pcm")" = "$pcm_owner" ] || return 0
    read -r pcm_format pcm_channels pcm_rate pcm_access <<EOF_PARAMS
$pcm_params
EOF_PARAMS
    expected_owner=${alsa_active%% *}
    if [ "$pcm_owner" != '?' ] && [ "$pcm_owner" != "$expected_owner" ] &&
        [ ! -d "$R/proc/$expected_owner/task/$pcm_owner" ]; then
        die "Running USB PCM has unexpected owner PID $pcm_owner (expected audiooutputd PID $expected_owner or one of its threads)."
    fi
    if { [ "$pcm_format" != '?' ] && [ "$pcm_format" != S24_3LE ]; } ||
        { [ "$pcm_channels" != '?' ] && [ "$pcm_channels" != 2 ]; } ||
        { [ "$pcm_rate" != '?' ] && [ "$pcm_rate" != 48000 ]; }; then
        die "Running USB PCM is incompatible (format $pcm_format, channels $pcm_channels, rate $pcm_rate)."
    fi
    if [ -z "$alsa_pcm_reported" ] && [ "$pcm_owner" != '?' ] &&
        [ "$pcm_format" = S24_3LE ] && [ "$pcm_channels" = 2 ] && [ "$pcm_rate" = 48000 ]; then
        say "Running USB PCM verified (owner PID $pcm_owner, $pcm_format, $pcm_channels channels, $pcm_rate Hz, access $pcm_access)."
        alsa_pcm_reported=1
    fi
}

alsa_monitor() {
    alsa_uptime=$(awk 'NR == 1 && $1 ~ /^[0-9]+[.][0-9]+$/ {print int($1)}' "$R/proc/uptime")
    [ -n "$alsa_uptime" ] || die "Could not read the session clock."
    alsa_deadline=$((alsa_uptime + 900))
    alsa_pcm_reported='' pcm_index=''
    while [ "$alsa_uptime" -lt "$alsa_deadline" ]; do
        alsa_owned_link &&
        [ "$(alsa_prop "$alsa_unit" InvocationID)" = "$alsa_invocation" ] &&
        [ "$(alsa_prop audiod.service InvocationID)" = "$alsa_pair_invocation" ] ||
            die "The audio service or ALSA link changed."
        # Discovery here only selects a PCM to inspect. The ALSA rule
        # checks the live card itself, without waiting for this loop.
        monitor_index=$(alsa_find_index) || monitor_index=''
        if [ -n "$monitor_index" ] &&
            { read -r monitor_card < "$ASOUND/card$monitor_index/id"; } 2>/dev/null &&
            [ "$monitor_card" = "$alsa_card" ]; then
            if [ "$pcm_index" != "$monitor_index" ]; then alsa_pcm_reported=''; fi
            pcm_index=$monitor_index
            route=$(sound_get) && [ -n "$route" ] || die "Sound Out is unavailable."
            if is_usb "$route"; then alsa_check_pcm "$pcm_index"; fi
        else
            pcm_index=''
        fi
        sleep 2
        alsa_uptime=$(awk 'NR == 1 && $1 ~ /^[0-9]+[.][0-9]+$/ {print int($1)}' "$R/proc/uptime")
        [ -n "$alsa_uptime" ] || die "Could not read the session clock."
    done
}

alsa_preflight() {
    alsa_card=$1 alsa_index=$2
    case "$3" in ''|*[!0-9a-f]*) die "A reviewed ALSA master config digest is required." ;; esac
    [ "${#3}" = 64 ] || die "A reviewed ALSA master config digest is required."
    if alsa_legacy_present; then die "Legacy ALSA recovery state found under /run.  Review it before starting a new session."; fi
    [ ! -e "$ALSA_SESSION" ] && [ ! -L "$ALSA_SESSION" ] || die "An ALSA session needs restoration."
    alsa_digest=$3
    alsa_stock_matches ||
        die "The ALSA master configuration does not have the independently reviewed digest."
    alsa_config_clear || die "The stock ALSA paths are unavailable or custom ALSA configuration exists."
    alsa_idle_native || die "Start with native USB and the copier off, no shared users, and HDMI eARC selected."
    if ! alsa_scope || ! alsa_old=$(alsa_running); then
        die "The stock audio service or restart scope could not be verified."
    fi
    if ! alsa_player=$(command -v aplay) || ! alsa_loader=$(alsa_player_loader "$alsa_player"); then
        die "The stock player could not be verified against the audio service's libasound."
    fi
    alsa_target=$(alsa_endpoint) || die "The USB playback endpoint does not match the trial layout."
    if [ "${alsa_negotiation:-fixed}" = auto ] && [ "${alsa_target%%'
'*}" != convert ]; then
        die "The endpoint no longer needs playback conversion."
    fi
}

alsa_stock_matches() { alsa_hash_matches "$alsa_stock" "$alsa_digest"; }

alsa_check_start() {
    alsa_preflight "$@"
    if ! sh "$alsa_compat" probe-with-loader "$alsa_card" "$alsa_index" "$alsa_loader" "$alsa_player" "${alsa_negotiation:-fixed}"; then
        die "The standalone conversion probe failed."
    fi
    if ! alsa_quiet || [ "$(alsa_running)" != "$alsa_old" ] || ! alsa_scope ||
        [ "$(alsa_endpoint)" != "$alsa_target" ] || ! alsa_idle_native ||
        ! alsa_config_clear || ! alsa_stock_matches; then
        die "The services, configuration, output or endpoint changed during preflight."
    fi
}

alsa_nonce() {
    nonce=$(tr -d '\n-' < "$R/proc/sys/kernel/random/uuid")
    case "$nonce" in ''|*[!0-9a-f]*) return 1 ;; esac
    [ "${#nonce}" = 32 ] && printf '%s\n' "$nonce"
}

alsa_publish() {
    if ! alsa_gate disarm ||
        ! sh "$alsa_compat" config "$alsa_card" "$ALSA_SESSION/gate.conf" > "$alsa_override" ||
        ! ln -sT "$alsa_override" "$alsa_link"; then
        die "Could not publish the owned ALSA link."
    fi
    if ! alsa_owned_link "$alsa_override" || [ "$(alsa_endpoint)" != "$alsa_target" ] ||
        [ "$(alsa_running)" != "$alsa_old" ] || ! alsa_scope; then
        die "The audio services or USB endpoint changed before restart."
    fi
}

alsa_restart_activation() {
    alsa_ctl restart "$alsa_unit" || die "The activation restart did not complete."
    alsa_active=$(alsa_wait_restart "$alsa_old") || die "Could not verify the new audio service invocation."
}

alsa_authorize_active() {
    read -r _ alsa_invocation _ _ alsa_pair_invocation <<EOF_ACTIVE
$alsa_active
EOF_ACTIVE
    [ "$(alsa_endpoint)" = "$alsa_target" ] && alsa_idle_native && alsa_owned_link "$alsa_override" &&
        alsa_gate authorize "$alsa_invocation" "$alsa_card" "${alsa_negotiation:-fixed}" &&
        [ "$(alsa_running)" = "$alsa_active" ] ||
        die "Activation changed before the native USB switch."
}

alsa_discover_active() {
    alsa_path=$(printf '%s\n' "$alsa_target" | awk 'END {print}')
    if ! alsa_owned_link "$alsa_override" || [ "$(alsa_endpoint)" != "$alsa_target" ] ||
        [ "$(alsa_running)" != "$alsa_active" ] ||
        ! timeout 5 udevadm trigger --action=add "$alsa_path"; then
        die "Targeted USB rediscovery did not complete."
    fi
}

alsa_start() {
    alsa_check_start "$@"
    nonce=$(alsa_nonce) || die "No session ID available."
    mkdir "$ALSA_SESSION" || die "Could not create the private ALSA session."
    alsa_override="$ALSA_SESSION/override.$nonce.conf"
    printf '%s\n' "$alsa_override" > "$ALSA_SESSION/ref" || die "Could not record ALSA ownership."
    trap alsa_finish EXIT
    trap 'exit 1' HUP INT TERM
    alsa_publish
    : > "$ALSA_SESSION/restart" || die "Could not record restart intent."
    alsa_restart_activation
    : > "$ALSA_SESSION/restarted" || die "Could not record the verified audio restart."
    alsa_authorize_active
    : > "$ALSA_SESSION/profile" || die "Could not record native switch ownership."
    sp_on || die "systemprofile did not enable native USB."
    alsa_discover_active
    say "Experimental ALSA session authorized.  Play audio to verify it.  Press Ctrl+C to restore."
    alsa_monitor
}

# Use the timeout only inside the explicit ALSA command subshell.
alsa_bound_luna() {
    # shellcheck disable=SC2329 # The app's routing and profile helpers call luna.
    luna() { timeout 5 "$LUNA" "$@" < /dev/null; }
}

alsa_lock() {
    alsa_runtime_ok || die "The private ALSA runtime under /tmp is unavailable."
    if [ ! -d "$ALSA_RUNTIME" ]; then mkdir -m 700 "$ALSA_RUNTIME" 2>/dev/null || :; fi
    alsa_runtime_ok && [ -d "$ALSA_RUNTIME" ] || die "The private ALSA runtime under /tmp is unavailable."
    lock="$ALSA_RUNTIME/lock"
    if [ ! -e "$lock" ] && [ ! -L "$lock" ]; then
        (set -C; : > "$lock") 2>/dev/null || :
    fi
    [ ! -L "$lock" ] && [ -f "$lock" ] && [ "$(stat -c '%u %a' "$lock")" = "0 600" ] ||
        die "The ALSA session lock is unavailable."
    exec 9>>"$lock"
    flock -n 9 || die "Another ALSA operation holds the lock."
}

# Persistent state owns one generated link and identifies the last restart
# boundary. The gate, invocation pair and override are per-boot.
alsa_private_file() {
    [ ! -L "$1" ] && [ -f "$1" ] && [ "$(stat -c '%u %a' "$1")" = "0 600" ]
}

alsa_app_read() {
    if ! alsa_dir_ok "$DATA" || ! alsa_private_file "$ALSA_RECORD" ||
        ! read -r app_nonce app_boot app_phase extra < "$ALSA_RECORD"; then return 1; fi
    case "$app_nonce" in *[!0-9a-f]*) return 1 ;; esac
    case "$app_boot" in *[!0-9a-f-]*) return 1 ;; esac
    [ "${#app_nonce}" = 32 ] && [ "${#app_boot}" = 36 ] && [ -z "$extra" ] &&
        [ "$(cat "$ALSA_RECORD")" = "$app_nonce $app_boot $app_phase" ] || return 1
    case "$app_phase" in prepared|activating|loaded|native|restoring|restored) ;; *) return 1 ;; esac
    alsa_override="$ALSA_SESSION/override.$app_nonce.conf"
}

alsa_app_phase() {
    tmp=$(mktemp "$DATA/.alsa-compat.XXXXXX") || return 1
    if printf '%s %s %s\n' "$app_nonce" "$app_boot" "$1" > "$tmp"; then
        if [ -z "$app_phase" ]; then
            ln -T "$tmp" "$ALSA_RECORD" && app_phase=$1
        elif alsa_private_file "$ALSA_RECORD"; then
            mv -f "$tmp" "$ALSA_RECORD" && app_phase=$1
        fi
    fi
    rm -f "$tmp" && [ "$app_phase" = "$1" ] && sync
}

alsa_boot_id() {
    read -r boot < "$R/proc/sys/kernel/random/boot_id" || return 1
    case "$boot" in *[!0-9a-f-]*) return 1 ;; esac
    [ "${#boot}" = 36 ] && printf '%s\n' "$boot"
}

alsa_c3_digest() {
    read -r alsa_digest _ <<EOF_C3
$(alsa_reviewed_c3)
EOF_C3
}

alsa_app_shared_files() {
    for file in "$OWNERS" "$ADDED" "$PREV"; do
        if [ -L "$file" ] || { [ -e "$file" ] && [ ! -f "$file" ]; } ||
            [ -e "$file.new" ] || [ -L "$file.new" ]; then return 1; fi
    done
}

alsa_app_files() {
    alsa_dir_ok "$ALSA_SESSION" && [ "$(stat -c '%a' "$ALSA_SESSION")" = 700 ] || return 1
    for file in "$ALSA_SESSION"/* "$ALSA_SESSION"/.[!.]* "$ALSA_SESSION"/..?*; do
        if [ ! -e "$file" ] && [ ! -L "$file" ]; then continue; fi
        case "$file" in
            "$alsa_override"|"$ALSA_SESSION"/gate.conf|"$ALSA_SESSION"/gate.new|"$ALSA_SESSION"/armed|"$ALSA_SESSION"/armed.new)
                alsa_private_file "$file" || return 1 ;;
            *) return 1 ;;
        esac
    done
}

alsa_app_disarm() {
    rm -f "$ALSA_SESSION/gate.new" && alsa_gate disarm
}

alsa_app_start_failed() {
    if alsa_app_files; then alsa_app_disarm || :; fi
    say "ALSA activation did not finish.  Select a working Sound Out if needed, then review status and run off --accept-audio-restarts."
}

alsa_app_select() {
    alsa_recovery_pending && die "ALSA compatibility needs Off or recovery before enabling it again."
    [ "$(sp_mount_layout "$SP_SRC")" = clear ] ||
        die "Existing systemprofile mounts could not be established as ours."
    alsa_index=$(alsa_find_index) || die "Connect exactly one USB playback endpoint for ALSA compatibility."
    alsa_card=$(cat "$ASOUND/card$alsa_index/id") || die "Could not read the USB playback card ID."
    if [ "$#" -gt 0 ] && [ "$1:$2" != "$alsa_card:$alsa_index" ]; then
        die "The requested card does not match the detected USB playback endpoint."
    fi
    alsa_negotiation=auto
    selected=$(alsa_endpoint) || die "Could not establish the USB playback capabilities."
    if [ "${selected%%'
'*}" = native ]; then
        [ "$(alsa_endpoint)" = "$selected" ] || die "The USB endpoint changed before native selection."
        cmd_on ssh lg
        return
    fi
    alsa_lock
    alsa_bound_luna
    alsa_app_on "$alsa_card" "$alsa_index"
}

alsa_app_on() {
    alsa_recovery_pending && die "ALSA compatibility needs Off or recovery before enabling it again."
    [ "$(sp_mount_layout "$SP_SRC")" = clear ] ||
        die "Existing systemprofile mounts could not be established as ours."
    alsa_c3_digest || die "The reviewed C3 configuration is unavailable."
    alsa_check_start "$1" "$2" "$alsa_digest"
    if [ -e "$DATA" ] || [ -L "$DATA" ]; then alsa_dir_ok "$DATA" || die "The shared data directory is unsafe."; fi
    alsa_app_shared_files || die "Unrecognized shared USB Audio files."
    if [ -e "$ADDED" ] || [ -L "$ADDED" ]; then die "Restore the previous USB Audio state first."; fi
    secure_data || die "Could not open shared USB Audio data."
    note_prev && [ "$(cat "$PREV")" = external_arc ] || die "Could not remember the starting Sound Out."
    app_nonce=$(alsa_nonce) || die "Could not identify this ALSA session."
    app_boot=$(alsa_boot_id) || die "Could not identify this boot."
    app_phase=''
    alsa_app_phase prepared || die "Could not save ALSA link ownership."
    alsa_override="$ALSA_SESSION/override.$app_nonce.conf"
    mkdir "$ALSA_SESSION" || die "Could not create the private ALSA session."
    trap alsa_app_start_failed EXIT
    trap 'exit 1' HUP INT TERM
    alsa_publish
    alsa_app_phase activating || die "Could not save ALSA restart intent."
    alsa_restart_activation
    alsa_app_phase loaded || die "Could not save the verified activation restart."
    alsa_authorize_active
    alsa_app_phase native || die "Could not record native USB ownership."
    if ! write_file "$ADDED" 1 || ! owner_add ssh || ! sp_on "$SP_SRC-$app_nonce"; then
        die "Could not enable native USB for the compatibility owner."
    fi
    alsa_discover_active
    if [ "$(alsa_status_invocation "$alsa_unit")" != "$alsa_invocation" ] ||
        [ "$(alsa_status_invocation audiod.service)" != "$alsa_pair_invocation" ]; then
        die "An audio service changed during USB rediscovery."
    fi
    write_file "$ALSA_SESSION/armed" "$alsa_card $alsa_invocation $alsa_pair_invocation $alsa_negotiation" ||
        die "Could not record the active ALSA gate."
    trap - EXIT HUP INT TERM
    watch_start 9>&-
    say "Native USB with ALSA compatibility is armed."
}

alsa_valid_invocation() {
    case "$1" in *[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
    [ "${#1}" = 32 ]
}

alsa_status_invocation() (
    fields=$(alsa_ctl show "$1" -p ActiveState -p InvocationID) || return 1
    printf '%s\n' "$fields" | grep -qx 'ActiveState=active' || return 1
    invocation=$(printf '%s\n' "$fields" | sed -n 's/^InvocationID=//p')
    alsa_valid_invocation "$invocation" && printf '%s\n' "$invocation"
)

alsa_app_status() {
    if ! alsa_recovery_pending; then say disabled; return; fi
    if ! alsa_app_read; then say "recovery-needed Invalid ownership record."; return; fi
    if [ "$(alsa_boot_id 2>/dev/null)" != "$app_boot" ]; then say "recovery-needed Boot changed or could not be verified."; return; fi
    if [ "$app_phase" != native ] || ! alsa_runtime_ok || ! alsa_app_files ||
        ! alsa_owned_link "$alsa_override" ||
        [ ! -f "$alsa_override" ] || [ ! -f "$ALSA_SESSION/armed" ] || [ "$(owners)" != ssh ] ||
        ! read -r card expected_output expected_pair negotiation extra < "$ALSA_SESSION/armed" ||
        [ -n "$extra" ] || ! alsa_valid_invocation "$expected_pair" ||
        ! gate=$(sh "$alsa_compat" authorize "$expected_output" "$card" "${negotiation:-fixed}" 2>/dev/null) ||
        [ "$(cat "$ALSA_SESSION/gate.conf" 2>/dev/null)" != "$gate" ]; then
        say "recovery-needed Activation or restoration is incomplete."
        return
    fi
    if ! output=$(alsa_status_invocation "$alsa_unit") || ! pair=$(alsa_status_invocation audiod.service); then
        say "recovery-needed Could not verify both audio services."
    elif [ "$output" != "$expected_output" ]; then say "stale audiooutputd invocation changed."
    elif [ "$pair" != "$expected_pair" ]; then say "stale audiod invocation changed."
    else say armed
    fi
}

alsa_app_off() {
    alsa_app_read || die "Invalid ALSA ownership record.  Leave it in place for review."
    boot=$(alsa_boot_id) || die "Could not establish whether the TV rebooted."
    restart=''
    if [ "$boot" = "$app_boot" ]; then
        case "$app_phase" in
            activating|restoring) restart=uncertain ;;
            loaded|native) restart=needed ;;
            prepared) if [ -L "$alsa_link" ]; then restart=needed; fi ;;
        esac
    fi
    live_session=''
    if [ -e "$ALSA_SESSION" ] || [ -L "$ALSA_SESSION" ]; then
        alsa_app_files || die "Unexpected ALSA runtime files.  Leave them in place for review."
        alsa_app_disarm || die "Could not disarm ALSA compatibility."
        live_session=1
    fi
    if [ -e "$alsa_link" ] || [ -L "$alsa_link" ]; then
        alsa_owned_link "$alsa_override" ||
            die "The ALSA config is no longer ours.  Leave it in place for review."
        if [ "$app_phase:$restart" = prepared:needed ]; then
            alsa_app_phase loaded || die "Could not record the pending ALSA cache cleanup."
        fi
        rm "$alsa_link" || die "Could not remove the owned ALSA link."
    fi
    alsa_app_shared_files || die "Unrecognized shared USB Audio files.  Leave them in place for review."
    other_owners=$(owners | awk '$0 != "ssh"')
    profile_src="$SP_SRC-$app_nonce"
    if [ -n "$other_owners" ]; then
        awk -v s="$profile_src" '$1 == s {found=1} END {exit found}' "$MOUNTS" ||
            die "Another USB Audio owner is present and profile mount cleanup could not be verified."
    else
        layout=$(sp_mount_layout "$profile_src") || die "Unexpected systemprofile mounts.  Leave them in place for review."
        if [ -f "$ADDED" ]; then
            [ "$MODE" = profile ] || die "Could not verify the native USB switch for restoration."
            watch_stop
            if ! lg_handback require-output || ! sp_off "$profile_src"; then die "Native USB restoration is incomplete."; fi
        elif [ "$layout" != clear ]; then
            die "Native USB mount ownership could not be verified."
        fi
    fi
    case "$restart" in
        uncertain) die "An audio restart was interrupted or uncertain.  No retry was sent.  See the recovery notes." ;;
        needed)
            if ! alsa_c3_digest || ! alsa_stock_matches || ! alsa_config_clear ||
                ! recovery_from=$(alsa_running) || ! alsa_scope || ! alsa_quiet ||
                [ "$(alsa_running)" != "$recovery_from" ] || ! alsa_scope ||
                ! alsa_stock_matches || ! alsa_config_clear; then
                die "The stock ALSA configuration or restart scope could not be verified."
            fi
            alsa_app_phase restoring || die "Could not save restoration restart intent."
            if ! alsa_ctl restart "$alsa_unit" || ! alsa_wait_restart "$recovery_from" >/dev/null; then
                die "The restoration restart was not verified.  No retry will be sent."
            fi
            alsa_app_phase restored || die "Could not save the verified restoration restart."
            ;;
    esac
    if [ -z "$other_owners" ] && [ -f "$ADDED" ]; then
        lg_handback require-output || die "Could not verify stock Sound Out after restoration."
    fi
    if [ -z "$other_owners" ]; then
        if [ "$(sp_mount_layout "$profile_src")" != clear ] || ! sp_live || [ -n "$LIVE" ]; then
            die "The stock disabled USB flag and absence of profile mounts could not be verified."
        fi
    fi
    if [ -n "$live_session" ]; then
        if ! rm -f "$alsa_override" "$ALSA_SESSION/gate.conf" "$ALSA_SESSION/armed" "$ALSA_SESSION/armed.new" ||
            ! rmdir "$ALSA_SESSION"; then
            die "Could not finish removing owned ALSA runtime files."
        fi
    fi
    owner_del ssh || die "Could not release the ALSA compatibility owner."
    if [ -z "$other_owners" ]; then rm -f "$ADDED" || die "Could not clear native USB ownership."; fi
    if ! sync || ! rm "$ALSA_RECORD"; then die "Could not clear ALSA recovery state."; fi
    say "Native USB with ALSA compatibility is off."
}

cmd_alsa_app() (
    is_root || die "ALSA compatibility needs root."
    umask 077
    if alsa_legacy_present; then die "Restore the legacy experimental session first."; fi
    case "$1" in
        on) shift; alsa_app_select "$@" ;;
        off)
            alsa_lock
            alsa_bound_luna
            alsa_recovery_pending || die "There is no app-owned ALSA compatibility state."
            alsa_app_off
            ;;
    esac
)

cmd_alsa_session() (
    is_root || die "The ALSA session needs root."
    alsa_negotiation=fixed
    alsa_recovery_pending && die "Turn off ALSA compatibility before starting an experimental session."
    umask 077
    [ "$#" -gt 0 ] || die "Choose alsa-session status, start, or restore."
    case "$#:$1" in
        1:status)
            if alsa_legacy_present; then say "Legacy ALSA recovery state found under /run.  Review it before starting a new session."
            elif [ -e "$ALSA_SESSION" ] || [ -L "$ALSA_SESSION" ]; then say "ALSA session recovery state exists."
            elif [ -L "$alsa_link" ]; then say "An ALSA link exists.  Check its ownership before changing it."
            else say "No ALSA session."; fi
            return 0
            ;;
        4:check)
            alsa_bound_luna
            alsa_preflight "$2" "$3" "$4"
            say "The read-only ALSA service preflight passed.  The playback probe and restart checks still run at activation."
            return 0
            ;;
        5:start|2:restore)
            [ "$2" = --accept-audio-restarts ] ||
                die "Explicit consent for audiooutputd and audiod restarts is required."
            ;;
        *) die "Usage: alsa-session check CARD INDEX REVIEWED_SHA256 | start --accept-audio-restarts CARD INDEX REVIEWED_SHA256 | restore --accept-audio-restarts | status" ;;
    esac
    if alsa_legacy_present; then die "Legacy ALSA recovery state found under /run.  Review it before starting a new session."; fi
    alsa_runtime_ok || die "The private ALSA runtime under /tmp is unavailable."
    if [ "$1" = restore ] && [ ! -d "$ALSA_RUNTIME" ]; then
        say "No live ALSA session."
        return 0
    fi
    alsa_lock
    alsa_recovery_pending && die "Turn off ALSA compatibility before starting an experimental session."
    alsa_bound_luna
    if [ "$1" = restore ]; then
        if [ ! -e "$ALSA_SESSION" ] && [ ! -L "$ALSA_SESSION" ]; then say "No live ALSA session."; return 0; fi
        alsa_restore || die "ALSA restoration is incomplete.  Follow the development recovery notes."
        say "ALSA session restored."
    else
        alsa_start "$3" "$4" "$5"
    fi
)
