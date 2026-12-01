#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : Network Usage Monitoring
#  modules/03-usage/usage.sh
#
#  • Displays the amount of data SENT (TX) and RECEIVED (RX) per interface
#  • Shows packets, errors and drops (basic usage statistics)
#  • Shows usage share of each interface and data since boot
#  Source: the kernel counters in /proc/net/dev
#
#  Usage:  bash usage.sh [--kv | --raw]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

PROC_NET_DEV="${PROC_NET_DEV:-/proc/net/dev}"

# parse_proc_net_dev [file] →
#   "iface rx_bytes rx_pkts rx_errs rx_drop tx_bytes tx_pkts tx_errs tx_drop"
parse_proc_net_dev() {
    awk 'NR > 2 {
        gsub(/:/, " ")
        printf "%s %s %s %s %s %s %s %s %s\n", $1, $2, $3, $4, $5, $10, $11, $12, $13
    }' "${1:-$PROC_NET_DEV}"
}

# iface_counters IFACE → "rx_bytes tx_bytes"
iface_counters() {
    parse_proc_net_dev | awk -v i="$1" '$1==i{print $2, $6; exit}'
}

uptime_seconds() { awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0; }

usage_kv() {
    local ifc rx tx
    ifc=$(default_iface)
    read -r rx tx <<<"$(iface_counters "$ifc")"
    echo "interface=$ifc"
    echo "rx_bytes=${rx:-0}"
    echo "tx_bytes=${tx:-0}"
    echo "total_bytes=$(( ${rx:-0} + ${tx:-0} ))"
    echo "rx_human=$(human_bytes "${rx:-0}")"
    echo "tx_human=$(human_bytes "${tx:-0}")"
    echo "uptime_s=$(uptime_seconds)"
    log_info usage "iface=$ifc rx=$(human_bytes "${rx:-0}") tx=$(human_bytes "${tx:-0}")"
}

usage_show() {
    section "Network Usage (since boot, up $(human_duration "$(uptime_seconds)"))  •  $(now_ts)"
    local grand
    grand=$(parse_proc_net_dev | awk '$1!="lo"{s+=$2+$6} END{print s+0}')
    printf '  %s%-12s %14s %14s %10s %10s %7s %7s  %-22s%s\n' "$C_BOLD" \
        IFACE "↓ RECEIVED" "↑ SENT" "RX PKTS" "TX PKTS" ERRS DROPS "SHARE" "$C_RESET"
    local i rb rp re rd tb tp te td share
    while read -r i rb rp re rd tb tp te td; do
        if [[ "$i" == "lo" ]]; then share="${C_GRAY}(loopback)${C_RESET}"
        elif ((grand > 0)); then share=$(progress_bar $(( (rb + tb) * 100 / grand )) 14 "$C_CYAN")
        else share="-"; fi
        printf '  %-12s %s%14s%s %s%14s%s %10s %10s %7s %7s  %s\n' "$i" \
            "$C_GREEN" "$(human_bytes "$rb")" "$C_RESET" "$C_BLUE" "$(human_bytes "$tb")" "$C_RESET" \
            "$rp" "$tp" "$((re + te))" "$((rd + td))" "$share"
    done < <(parse_proc_net_dev)
    echo
    kv "Total traffic" "${C_BOLD}$(human_bytes "$grand")${C_RESET} (all interfaces except lo)"
    local up; up=$(uptime_seconds)
    ((up > 0)) && kv "Average rate" "$(human_rate $((grand / up)))"
    log_info usage "Displayed usage statistics (total=$(human_bytes "$grand"))"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)  usage_kv ;;
        --raw) parse_proc_net_dev ;;
        *)     usage_show ;;
    esac
fi
