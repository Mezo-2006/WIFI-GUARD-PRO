#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : Bufferbloat test (latency under load)
#  modules/01-connectivity/bufferbloat.sh
#
#  Pings a host while the line is idle, then while a download and an upload
#  saturate it. If latency jumps, the router queues packets too long
#  ("bufferbloat"). The added latency gives the connection a grade.
#
#  Usage:  bash bufferbloat.sh [--kv] [--no-upload] [-h|--help]
#  The load is proven: bytes moved are read from /proc/net/dev around the pings.
# =============================================================================
# WGP-FEATURE: --bufferbloat | Bufferbloat test (latency under load)
# shellcheck source=connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/connectivity.sh"

BLOAT_IDLE_COUNT=10                    # idle pings (0.2 s apart)
BLOAT_LOAD_COUNT=20                    # pings taken while the line is loaded
BLOAT_RAMP=2                           # seconds to let the load fill the queue
BLOAT_LOAD_MAX=15                      # safety curl -m per single request
BLOAT_UP_BYTES=$((5 * 1024 * 1024))     # per upload request (__up rejects >~10 MB)
BLOAT_STREAMS=3                        # parallel load streams per phase
BLOAT_MIN_MBPS=1                       # below this the load "failed" (not graded)
BLOAT_PIDS=()                          # our own child pids (for the trap)
BLOAT_RESULT=""                        # "count median p95 max" of last phase
BLOAT_NOREPLY=999999                   # "median" used when a loaded phase got no replies (grades F)

# parse_rtts: stdin = ping output → one RTT (ms) per line, from "time=" fields.
# Duplicate replies ("(DUP!)", common on VM/WSL networks) are not extra answers: skipped.
parse_rtts() {
    LC_ALL=C grep -v 'DUP!' | LC_ALL=C sed -n 's/.*time[=<]\([0-9.]*\) *ms.*/\1/p'
}

# rtt_stats: stdin = numbers → "count median p95 max".
#   median = middle value (mean of the two middle values when count is even)
#   p95    = nearest rank: the value at position ceil(0.95 * count)
rtt_stats() {
    LC_ALL=C sort -n | LC_ALL=C awk '
        { v[NR] = $1 }
        END {
            if (NR == 0) { print "0 0 0 0"; exit }
            med = (NR % 2) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2
            r = 0.95 * NR; k = int(r); if (k < r) k++
            printf "%d %.1f %.1f %.1f\n", NR, med, v[k], v[NR]
        }'
}

# bloat_grade IDLE_MEDIAN LOADED_MEDIAN → grade from the added latency (ms):
#   < 5 A+   < 30 A   < 60 B   < 200 C   < 400 D   otherwise F
bloat_grade() {
    awk -v i="${1:-0}" -v l="${2:-0}" 'BEGIN{
        d = l - i
        if (d < 5) g = "A+"; else if (d < 30) g = "A"; else if (d < 60) g = "B"
        else if (d < 200) g = "C"; else if (d < 400) g = "D"; else g = "F"
        print g
    }'
}

# bloat_added IDLE LOADED → added ms (never negative)
bloat_added() {
    awk -v i="${1:-0}" -v l="${2:-0}" 'BEGIN{d = l - i; if (d < 0) d = 0; printf "%.1f", d}'
}

# bloat_iface_bytes IFACE: stdin = /proc/net/dev text → "rx_bytes tx_bytes"
bloat_iface_bytes() {
    sed 's/:/ /' | awk -v i="$1" '$1==i{print $2, $10; exit}'
}

# bloat_mbps BYTES_BEFORE BYTES_AFTER SEC_BEFORE SEC_AFTER → achieved Mbit/s
bloat_mbps() {
    awk -v a="${1:-0}" -v b="${2:-0}" -v t0="${3:-0}" -v t1="${4:-0}" \
        'BEGIN{dt = t1 - t0; if (dt <= 0 || b < a) print "0.00"; else printf "%.2f", (b - a) * 8 / 1e6 / dt}'
}

# bloat_load_ok MBPS → exit 0 when the load was real (>= BLOAT_MIN_MBPS)
bloat_load_ok() {
    awk -v m="${1:-0}" -v min="$BLOAT_MIN_MBPS" 'BEGIN{exit !(m + 0 >= min + 0)}'
}

# --- process handling -------------------------------------------------------
# Each load stream is a subshell running curl in a loop; we track its pid ($!).
# Only ever kills pids we started: the loop subshells and their direct children.
bloat_cleanup() {
    local p kids
    for p in "${BLOAT_PIDS[@]}"; do
        kids=$(pgrep -P "$p" 2>/dev/null)      # current curl/head of that loop
        kill "$p" 2>/dev/null                  # stop the loop first, so it can't respawn
        # shellcheck disable=SC2086
        [[ -n $kids ]] && kill $kids 2>/dev/null
        wait "$p" 2>/dev/null
    done
    BLOAT_PIDS=()
}

# bloat_stream KIND → background loop that keeps the line busy until killed
bloat_stream() {
    if [[ $1 == down ]]; then
        ( while :; do curl -sf -o /dev/null -m "$BLOAT_LOAD_MAX" "$SPEEDTEST_URL" || sleep 0.2; done ) >/dev/null 2>&1 &
    else
        ( while :; do head -c "$BLOAT_UP_BYTES" /dev/zero \
              | curl -sf -o /dev/null -m "$BLOAT_LOAD_MAX" --data-binary @- "$SPEEDTEST_UP_URL" || sleep 0.2; done ) >/dev/null 2>&1 &
    fi
    BLOAT_PIDS+=("$!")
}

# bloat_ping COUNT → ping output of the first target
bloat_ping() {
    local target; target=${PING_TARGETS%% *}
    LC_ALL=C ping -n -c "$1" -i 0.2 -W 1 "$target" 2>/dev/null
}

bloat_now() { date +%s.%N; }

# bloat_phase NAME → sets BLOAT_RESULT ("count median p95 max") and BLOAT_MBPS
# NAME is idle | down | up. For down/up the bytes moved on the default
# interface are read from /proc/net/dev just before and after the pings.
bloat_phase() {
    local name=$1 count=$BLOAT_LOAD_COUNT i ifc b0="" b1="" t0="" t1="" col=1
    BLOAT_MBPS=""
    ifc=$(default_iface)
    if [[ $name == idle ]]; then
        count=$BLOAT_IDLE_COUNT
    else
        [[ $name == up ]] && col=2
        for ((i = 0; i < BLOAT_STREAMS; i++)); do bloat_stream "$name"; done
        sleep "$BLOAT_RAMP"
        b0=$(bloat_iface_bytes "$ifc" </proc/net/dev | cut -d' ' -f"$col"); t0=$(bloat_now)
    fi
    BLOAT_RESULT=$(bloat_ping "$count" | parse_rtts | rtt_stats)
    BLOAT_LOST=$((count - $(bloat_f "$BLOAT_RESULT" 1)))
    if [[ $name != idle ]]; then
        b1=$(bloat_iface_bytes "$ifc" </proc/net/dev | cut -d' ' -f"$col"); t1=$(bloat_now)
        BLOAT_MBPS=$(bloat_mbps "$b0" "$b1" "$t0" "$t1")
    fi
    bloat_cleanup
}

# bloat_run [--no-upload] [--quiet] → fills BLOAT_IDLE/DOWN/UP (stats), BLOAT_DOWN_MBPS/UP_MBPS
bloat_run() {
    local upload=1 quiet=0 a
    for a in "$@"; do
        [[ $a == --no-upload ]] && upload=0
        [[ $a == --quiet ]] && quiet=1
    done
    trap 'bloat_cleanup; exit 130' INT TERM
    trap bloat_cleanup EXIT
    BLOAT_IDLE=""; BLOAT_DOWN=""; BLOAT_UP=""; BLOAT_DOWN_MBPS=""; BLOAT_UP_MBPS=""
    BLOAT_IDLE_LOST=0; BLOAT_DOWN_LOST=0; BLOAT_UP_LOST=0

    ((quiet)) || msg_info "Idle latency to ${PING_TARGETS%% *} ..."
    bloat_phase idle; BLOAT_IDLE=$BLOAT_RESULT; BLOAT_IDLE_LOST=$BLOAT_LOST
    if [[ ${BLOAT_IDLE%% *} -eq 0 ]]; then
        trap - INT TERM EXIT
        msg_err "No ping replies while idle. Run: wifiguard --doctor"
        return 1
    fi
    ((quiet)) || msg_info "Latency while downloading (${BLOAT_STREAMS} streams) ..."
    bloat_phase down; BLOAT_DOWN=$BLOAT_RESULT; BLOAT_DOWN_MBPS=$BLOAT_MBPS; BLOAT_DOWN_LOST=$BLOAT_LOST
    if ((upload)); then
        ((quiet)) || msg_info "Latency while uploading (${BLOAT_STREAMS} streams) ..."
        bloat_phase up; BLOAT_UP=$BLOAT_RESULT; BLOAT_UP_MBPS=$BLOAT_MBPS; BLOAT_UP_LOST=$BLOAT_LOST
    fi
    trap - INT TERM EXIT
}

# field N of a stats string
bloat_f() { awk -v n="$2" '{print $n}' <<<"$1"; }

# bloat_loaded_median STATS → median, or BLOAT_NOREPLY when the phase got 0 replies
bloat_loaded_median() {
    if [[ $(bloat_f "$1" 1) -eq 0 ]]; then echo "$BLOAT_NOREPLY"; else bloat_f "$1" 2; fi
}

# bloat_worst_median → highest loaded median among phases whose load was real;
# prints nothing when no phase had real load (then nothing can be graded).
# A real-load phase with 0 replies counts as BLOAT_NOREPLY (grade F).
bloat_worst_median() {
    local best="" m
    if [[ -n $BLOAT_DOWN ]] && bloat_load_ok "$BLOAT_DOWN_MBPS"; then best=$(bloat_loaded_median "$BLOAT_DOWN"); fi
    if [[ -n $BLOAT_UP ]] && bloat_load_ok "$BLOAT_UP_MBPS"; then
        m=$(bloat_loaded_median "$BLOAT_UP")
        [[ -z $best ]] || awk -v a="$m" -v b="$best" 'BEGIN{exit !(a > b)}' && best=$m
    fi
    echo "$best"
}

bloat_nograde_msg() {
    msg_err "No real load was generated (download/upload under ${BLOAT_MIN_MBPS} Mbps), so latency under load can't be graded. Check the connection or the speed-test URLs; if no bytes moved on $(default_iface), that may be the wrong interface (VPN/tun?)."
}

bloat_kv() {
    require_cmds curl || return 1
    bloat_run --quiet "$@" || return 1
    local im dm um worst grade
    im=$(bloat_f "$BLOAT_IDLE" 2); dm=$(bloat_f "$BLOAT_DOWN" 2)
    worst=$(bloat_worst_median)
    echo "idle_median_ms=$im"
    echo "down_median_ms=$dm"
    echo "down_added_ms=$(bloat_added "$im" "$dm")"
    echo "down_load_mbps=$BLOAT_DOWN_MBPS"
    echo "down_lost=$BLOAT_DOWN_LOST"
    if [[ -n $BLOAT_UP ]]; then
        um=$(bloat_f "$BLOAT_UP" 2)
        echo "up_median_ms=$um"
        echo "up_added_ms=$(bloat_added "$im" "$um")"
        echo "up_load_mbps=$BLOAT_UP_MBPS"
        echo "up_lost=$BLOAT_UP_LOST"
    fi
    if [[ -z $worst ]]; then
        echo "grade=n/a"
        bloat_nograde_msg
        return 1
    fi
    grade=$(bloat_grade "$im" "$worst")
    echo "grade=$grade"
    log_info bufferbloat "idle=${im}ms down=${dm}ms(${BLOAT_DOWN_MBPS}Mbps) up=${um:--}ms(${BLOAT_UP_MBPS:--}Mbps) grade=$grade"
}

bloat_row() {   # name stats idle_median load_mbps lost
    local n c m p x note
    n=$1; c=$(bloat_f "$2" 1); m=$(bloat_f "$2" 2); p=$(bloat_f "$2" 3); x=$(bloat_f "$2" 4)
    if [[ -z $4 ]]; then note="-"
    elif ! bloat_load_ok "$4"; then note="load failed"
    elif ((c == 0)); then note="no replies"
    else note="+$(bloat_added "$3" "$m")"; fi
    printf '  %-10s %7s %9s %9s %9s %10s %9s\n' "$n" "$c/$((c + ${5:-0}))" "$m" "$p" "$x" "$note" "${4:+$4 Mbps}"
}

bloat_show() {
    require_cmds curl || return 1
    section "Bufferbloat test  •  $(now_ts)"
    bloat_run "$@" || return 1
    local im; im=$(bloat_f "$BLOAT_IDLE" 2)
    printf '  %s%-10s %7s %9s %9s %9s %10s %9s%s\n' "$C_GRAY" phase replies "median" "p95" "max" "+added ms" "load" "$C_RESET"
    bloat_row idle "$BLOAT_IDLE" "$im" "" "$BLOAT_IDLE_LOST"
    bloat_row download "$BLOAT_DOWN" "$im" "$BLOAT_DOWN_MBPS" "$BLOAT_DOWN_LOST"
    [[ -n $BLOAT_UP ]] && bloat_row upload "$BLOAT_UP" "$im" "$BLOAT_UP_MBPS" "$BLOAT_UP_LOST"
    local worst grade
    worst=$(bloat_worst_median)
    echo
    if [[ -z $worst ]]; then bloat_nograde_msg; return 1; fi
    grade=$(bloat_grade "$im" "$worst")
    if [[ $worst == "$BLOAT_NOREPLY" ]]; then
        kv "Grade" "${C_BOLD}${grade}${C_RESET}  (no ping replies under load)"
    else
        kv "Grade" "${C_BOLD}${grade}${C_RESET}  (+$(bloat_added "$im" "$worst") ms under load)"
    fi
    msg_info "Bufferbloat = the router queues too many packets when the line is full, so pings wait in line."
    case "$grade" in
        "A+"|A) msg_ok "Latency stays low under load. Nothing to fix." ;;
        *)      msg_warn "Tip: enable SQM / fq_codel (smart queue management) on the router, or cap speed to ~90% of the line rate." ;;
    esac
    log_info bufferbloat "idle=${im}ms loaded=${worst}ms grade=$grade"
}

bloat_help() {
    cat <<'HELP'
Usage: bufferbloat.sh [--kv] [--no-upload] [-h|--help]
  Measures latency while idle, while downloading and while uploading.
  Phases whose real load stays under 1 Mbps are marked "load failed" and not graded.
  --kv          machine-readable key=value output
  --no-upload   skip the upload phase
HELP
}

if wgp_is_main; then
    mode=show; args=()
    for a in "$@"; do
        case "$a" in
            -h|--help) bloat_help; exit 0 ;;
            --kv)      mode=kv ;;
            --no-upload) args+=("$a") ;;
            *) msg_err "Unknown option: $a"; bloat_help; exit 2 ;;
        esac
    done
    "bloat_$mode" "${args[@]}"
fi
