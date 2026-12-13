#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : ★ Background chatter detector
#  • Part A: how much traffic crossed the network during quiet hours (night)
#    according to logs/history.csv. Updates, sync clients or malware "phoning
#    home" show up here because nobody is using the computer.
#  • Part B: a live 10-second sample and the processes holding traffic now.
#  Usage:  bash chatter.sh [--kv | --sample SECONDS | --csv FILE]
# WGP-FEATURE: --chatter | Background traffic while idle
# =============================================================================
# shellcheck source=app_usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/app_usage.sh"

QUIET_START=0                          # quiet hours: 00:00 up to (not incl.) 06:00
QUIET_END=6
CHATTER_MIN_BYTES=$((50 * 1024 * 1024))   # 50 MiB in one night is notable
CHATTER_LIVE_BPS=10240                 # live traffic above 10 KiB/s is worth a look
MAX_GAP=10800                          # ignore intervals longer than 3 h (e.g. laptop suspended)

# in_quiet_hour HOUR [START END] → exit 0 if HOUR is quiet (supports 22→6 wrap)
in_quiet_hour() {
    local h=$((10#$1)) s="${2:-$QUIET_START}" e="${3:-$QUIET_END}"
    if ((s <= e)); then ((h >= s && h < e)); else ((h >= s || h < e)); fi
}

# quiet_usage CSV [START END] → "YYYY-MM-DD bytes" per date, in date order
# Same interval logic as history_rates; the interval belongs to the LATER row,
# whose local date and hour come straight from the timestamp column.
# Rows with rx=tx=0 (interface was down) are ignored; so are intervals over MAX_GAP.
quiet_usage() {
    awk -F, -v s="${2:-$QUIET_START}" -v e="${3:-$QUIET_END}" -v max="$MAX_GAP" '
    NR>1 {
        if ($8 == 0 && $9 == 0) next                  # sampler wrote zeros: interface was down
        if (seen && $2 > ep && $2 - ep <= max && $8 >= rx && $9 >= tx) {
            h = substr($1, 12, 2) + 0
            q = (s <= e) ? (h >= s && h < e) : (h >= s || h < e)
            if (q) sum[substr($1, 1, 10)] += ($8 - rx) + ($9 - tx)
        }
        seen = 1; ep = $2; rx = $8; tx = $9
    }
    END { for (d in sum) printf "%s %d\n", d, sum[d] }' "$1" | sort
}

# chatter_sample [SECONDS] → "rx_bytes tx_bytes bytes_per_sec" (default interface)
chatter_sample() {
    local secs="${1:-10}" ifc rx1 tx1 rx2 tx2
    ifc=$(default_iface)
    read -r rx1 tx1 <<<"$(iface_counters "$ifc")"
    sleep "$secs"
    read -r rx2 tx2 <<<"$(iface_counters "$ifc")"
    rx2=$(( ${rx2:-0} - ${rx1:-0} )); tx2=$(( ${tx2:-0} - ${tx1:-0} ))
    ((rx2 < 0)) && rx2=0; ((tx2 < 0)) && tx2=0     # counters were reset during the sample
    echo "$rx2 $tx2 $(( (rx2 + tx2) / (secs > 0 ? secs : 1) ))"
}

# chatter_kv [CSV] → key=value lines (history part only, fast)
chatter_kv() {
    local csv="${1:-$WGP_HISTORY_CSV}" nights="" worst=""
    [[ -f "$csv" ]] && nights=$(quiet_usage "$csv")
    [[ -n "$nights" ]] && worst=$(sort -k2 -nr <<<"$nights" | head -n 1)
    echo "quiet_start=$QUIET_START"
    echo "quiet_end=$QUIET_END"
    echo "nights=$(grep -c . <<<"$nights")"
    echo "notable_nights=$(awk -v m="$CHATTER_MIN_BYTES" '$2 >= m' <<<"$nights" | grep -c .)"
    echo "quiet_total_bytes=$(awk '{t += $2} END {print t + 0}' <<<"$nights")"
    echo "worst_night=${worst%% *}"
    echo "worst_bytes=${worst##* }"
}

# chatter_history [CSV] → Part A report
chatter_history() {
    local csv="${1:-$WGP_HISTORY_CSV}" nights="" usable=0 notable=0 d b max
    section "Quiet hours (${QUIET_START}:00 - ${QUIET_END}:00)"
    if [[ -f "$csv" ]]; then
        nights=$(quiet_usage "$csv")
        usable=$(awk -F, -v max="$MAX_GAP" 'NR>1 { if ($8 == 0 && $9 == 0) next
                 if (seen && $2 > e && $2 - e <= max && $8 >= r && $9 >= t) n++
                 seen=1; e=$2; r=$8; t=$9 } END {print n + 0}' "$csv")
    fi
    if ((usable < 3)); then
        msg_warn "Not enough history yet. Collect samples: wifiguard --schedule add sample 5"
        return 0
    fi
    if [[ -z "$nights" ]]; then msg_ok "No traffic recorded during quiet hours"; return 0; fi
    nights=$(tail -n 7 <<<"$nights")
    max=$(awk '$2 > m {m = $2} END {print m + 0}' <<<"$nights")
    while read -r d b; do
        printf '%s  %10s  ' "$d" "$(human_bytes "$b")"
        progress_bar $((b * 100 / (max > 0 ? max : 1))) 20
        echo
        if ((b >= CHATTER_MIN_BYTES)); then
            notable=1
            msg_warn "$d: $(human_bytes "$b") while idle. Check what runs at night"
            log_warn chatter "$d quiet-hour traffic $(human_bytes "$b")"
        fi
    done <<<"$nights"
    ((notable)) || msg_ok "No night above $(human_bytes "$CHATTER_MIN_BYTES")"
    return 0
}

# chatter_live [SECONDS] → Part B report
chatter_live() {
    local secs="${1:-10}" rx tx bps apps p arx atx c
    section "Right now"
    msg_info "Sampling for ${secs} s — leave the computer alone…"
    read -r rx tx bps <<<"$(chatter_sample "$secs")"
    kv "Rate" "$(human_rate "${bps:-0}")  (down $(human_bytes "${rx:-0}"), up $(human_bytes "${tx:-0}"))"
    log_info chatter "live sample ${secs}s rate=$(human_rate "${bps:-0}")"
    if has_cmd w; then
        kv "Idle (w)" "$(w -h -s 2>/dev/null | awk -v u="${USER:-$(id -un)}" '$1==substr(u,1,8) {print $4; exit}')"
    fi
    ((${bps:-0} > CHATTER_LIVE_BPS)) || { msg_ok "Network is quiet"; return 0; }
    msg_warn "Traffic while you are idle. Top processes:"
    if ! apps=$(app_bytes); then
        msg_info "Install iproute2 (sudo apt install iproute2) to see which process is talking"
        return 0
    fi
    while read -r p arx atx c; do
        [[ -z "$p" ]] && continue
        printf '  %-20s %12s  (%s conn)\n' "$p" "$(human_bytes $((arx + atx)))" "$c"
    done < <(head -n 5 <<<"$apps")
    grep -q '(hidden)' <<<"$apps" && msg_info "Some processes are hidden. Run with sudo to see them"
    return 0
}

chatter_show() {
    section "Background Chatter  •  $(now_ts)"
    chatter_history "${CHATTER_CSV:-$WGP_HISTORY_CSV}"
    chatter_live "${1:-10}"
}

if wgp_is_main; then
    CHATTER_CSV="" ; secs=10 ; mode=show
    while (($#)); do
        case "$1" in
            --kv)     mode=kv ;;
            --sample) secs="${2:-10}"; [[ $secs =~ ^[0-9]+$ ]] || secs=10; shift ;;
            --csv)    CHATTER_CSV="${2:-}"; shift ;;
        esac
        shift
    done
    if [[ "$mode" == kv ]]; then chatter_kv "${CHATTER_CSV:-$WGP_HISTORY_CSV}"
    else chatter_show "$secs"; fi
fi
