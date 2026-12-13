#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : ★ Link Health Score
#  modules/03-usage/link_health.sh
#
#  • Turns the raw error/drop counters of /proc/net/dev into a loss
#    percentage, a 0-100 score, an A-F grade and a likely cause
#  • Reads extra detail (CRC, frame, fifo, carrier, collisions) from
#    /sys/class/net/IFACE/statistics/ when the driver provides it
#  • Also measures a short live window, because counters count since boot
#
#  Usage:  bash link_health.sh [--kv | --window SECONDS]
# WGP-FEATURE: --health | Link health (errors, drops, likely cause)
# =============================================================================
# shellcheck source=usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/usage.sh"

SYS_NET="${SYS_NET:-/sys/class/net}"

# health_score PKTS ERRS DROPS → "pct score grade"  (pure)
# pct = bad packets as % of all packets; score = 100 - 20 per 1 % (min 0)
health_score() {
    awk -v p="${1:-0}" -v e="${2:-0}" -v d="${3:-0}" 'BEGIN {
        pct = (p > 0) ? (e + d) * 100 / p : 0
        s = 100 - pct * 20
        if (s < 0) s = 0
        if (s > 100) s = 100
        s = int(s + 0.5)
        g = (s >= 95) ? "A" : (s >= 85) ? "B" : (s >= 70) ? "C" : (s >= 50) ? "D" : "F"
        printf "%.3f %d %s\n", pct, s, g
    }'
}

# health_cause RX_CRC RX_FRAME RX_FIFO RX_MISSED TX_CARRIER COLLISIONS DROPS [ERRS]
# ERRS (optional) = total error count, used when /sys has no detail counters
# → one sentence about the most likely problem (pure, first match wins)
health_cause() {
    local crc="${1:-0}" frame="${2:-0}" fifo="${3:-0}" missed="${4:-0}"
    local carrier="${5:-0}" coll="${6:-0}" drops="${7:-0}" errs="${8:-0}"
    if   ((crc + frame > 0));    then echo "Corrupted frames: bad cable, loose connector or Wi-Fi interference"
    elif ((fifo + missed > 0));  then echo "The card's receive buffer overflowed: CPU too busy or traffic bursts"
    elif ((carrier > 0));        then echo "Link lost carrier: cable unplugged or port/driver problem"
    elif ((coll > 0));           then echo "Collisions: duplex mismatch or old hub"
    elif ((errs > 0));           then echo "Interface errors reported by the driver (details: ip -s link)"
    elif ((drops > 0));          then echo "Packets dropped by the kernel: queue full or filtered/unsupported protocol"
    else echo "No errors — the link is clean"; fi
}

# sys_stat IFACE NAME → one /sys statistics counter (0 when the file is missing)
sys_stat() {
    local f="$SYS_NET/$1/statistics/$2"
    if [[ -r "$f" ]]; then cat "$f"; else echo 0; fi
}

# iface_totals IFACE → "pkts errs drops" (rx + tx, since boot)
iface_totals() {
    parse_proc_net_dev | awk -v i="$1" '$1==i { print $3+$7, $4+$8, $5+$9; found=1; exit }
        END { if (!found) print "0 0 0" }'
}

# link_health_window IFACE [SECONDS] → "pkts errs drops" seen during the window
link_health_window() {
    local before after p0 e0 d0 p1 e1 d1
    before=$(iface_totals "$1"); sleep "${2:-5}"; after=$(iface_totals "$1")
    read -r p0 e0 d0 <<<"$before"; read -r p1 e1 d1 <<<"$after"
    if ((p1 < p0 || e1 < e0 || d1 < d0)); then echo "0 0 0"   # counters were reset
    else echo "$((p1 - p0)) $((e1 - e0)) $((d1 - d0))"; fi
}

# cause_for IFACE PKTS ERRS DROPS → likely-cause sentence using /sys details
cause_for() {
    local i="$1" s=""
    for s in rx_crc_errors rx_frame_errors rx_fifo_errors rx_missed_errors tx_carrier_errors collisions; do
        printf '%s ' "$(sys_stat "$i" "$s")"
    done | { read -r c f o m t k; health_cause "$c" "$f" "$o" "$m" "$t" "$k" "$4" "$3"; }
}

link_health_kv() {
    local ifc p e d pct score grade
    ifc=$(default_iface)
    read -r p e d <<<"$(iface_totals "$ifc")"
    read -r pct score grade <<<"$(health_score "$p" "$e" "$d")"
    echo "interface=$ifc"
    echo "packets=$p"
    echo "errors=$e"
    echo "drops=$d"
    echo "pct=$pct"
    echo "score=$score"
    echo "grade=$grade"
    echo "cause=$(cause_for "$ifc" "$p" "$e" "$d")"
}

link_health_show() {
    local window="${1:-5}"
    section "Link Health  •  $(now_ts)"
    printf '  %s%-12s %12s %8s %8s %8s %6s %6s%s\n' "$C_BOLD" \
        IFACE PACKETS ERRORS DROPS "LOSS%" SCORE GRADE "$C_RESET"
    local i p e d pct score grade badge
    while read -r i _; do
        [[ "$i" == "lo" ]] && continue
        read -r p e d <<<"$(iface_totals "$i")"
        read -r pct score grade <<<"$(health_score "$p" "$e" "$d")"
        case "$grade" in A|B) badge=$(badge_ok "$grade") ;; C|D) badge=$(badge_warn "$grade") ;; *) badge=$(badge_bad "$grade") ;; esac
        printf '  %-12s %12s %8s %8s %8s %6s  %s\n' "$i" "$p" "$e" "$d" "$pct" "$score" "$badge"
    done < <(parse_proc_net_dev)

    local ifc
    ifc=$(default_iface)
    if [[ -z "$ifc" ]]; then msg_warn "No default interface found"; return 0; fi
    read -r p e d <<<"$(iface_totals "$ifc")"
    read -r pct score grade <<<"$(health_score "$p" "$e" "$d")"
    echo
    kv "Interface" "$ifc  (grade $grade)"
    kv "Health" "$(score_bar "$score" 30)"
    kv "Likely cause" "$(cause_for "$ifc" "$p" "$e" "$d")"
    msg_info "Measuring live for ${window} s..."
    read -r p e d <<<"$(link_health_window "$ifc" "$window")"
    kv "Live window" "During the last ${window} s: $p packets, $e errors, $d drops"
    msg_info "Counters are totals since boot; they reset when the computer reboots."
    log_info link_health "$ifc score=$score grade=$grade loss=${pct}%"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)     link_health_kv ;;
        --window) w="${2:-5}"; [[ $w =~ ^[0-9]+$ ]] || w=5; link_health_show "$w" ;;
        *)        link_health_show ;;
    esac
fi
