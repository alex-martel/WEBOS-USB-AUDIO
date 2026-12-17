# Foreground diagnostic session and recovery of its older runtime state.
# The persistent app path does not source this.
# shellcheck shell=sh

# shellcheck source=alsa/session.sh
. "$HERE/alsa/session.sh"

alsa_prop() { alsa_ctl show "$1" -p "$2" --value; }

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
    alsa_disarm_session || return 1
    if [ -f "$ALSA_SESSION/profile" ]; then alsa_handback || :; fi
    if alsa_owned_link "$alsa_ref"; then rm "$alsa_link" || return 1; fi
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
        alsa_restart_pair "$recovery_from" >/dev/null || return 1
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
        alsa_ref=$(alsa_ref_path) && alsa_owned_link "$alsa_ref" &&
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
