#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : Live Bandwidth Monitor
#  modules/03-usage/bandwidth.sh
#
#  Samples /proc/net/dev twice and computes the current download / upload
#  rate. The live mode draws scrolling sparkline graphs with peak & average.
#
#  Usage:  bash bandwidth.sh [--sample | --live [seconds]]
# =============================================================================
# shellcheck source=usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/usage.sh"

# bw_sample [iface] [interval] → "rx_Bps tx_Bps"
bw_sample() {
    local ifc="${1:-$(default_iface)}" t="${2:-1}" r1 t1 r2 t2
    read -r r1 t1 <<<"$(iface_counters "$ifc")"
    sleep "$t"
    read -r r2 t2 <<<"$(iface_counters "$ifc")"
    echo "$(( (${r2:-0} - ${r1:-0}) / t )) $(( (${t2:-0} - ${t1:-0}) / t ))"
}

# bw_from_counters PREV_RX PREV_TX CUR_RX CUR_TX SECONDS → "rx_Bps tx_Bps" (pure)
bw_from_counters() {
    local s="${5:-1}"; ((s <= 0)) && s=1
    echo "$(( ($3 - $1) / s )) $(( ($4 - $2) / s ))"
}

bandwidth_live() {
    local duration="${1:-30}" ifc; ifc=$(default_iface)
    if ! [[ "$duration" =~ ^[0-9]+$ ]] || ((duration < 1)); then
        msg_err "Duration must be a whole number of seconds (1 or more), e.g. wifiguard --bandwidth 30"; return 1
    fi
    local -a RX=() TX=()
    local peak_rx=0 peak_tx=0 sum_rx=0 sum_tx=0 n=0 rx tx width=50
    trap 'cur_show; echo; return 0' INT
    cur_hide
    section "Live Bandwidth — $ifc  (Ctrl+C to stop)"
    echo; echo; echo; echo
    while ((n < duration)); do
        read -r rx tx <<<"$(bw_sample "$ifc" 1)"
        RX+=("$rx"); TX+=("$tx")
        ((${#RX[@]} > width)) && RX=("${RX[@]:1}") && TX=("${TX[@]:1}")
        ((rx > peak_rx)) && peak_rx=$rx; ((tx > peak_tx)) && peak_tx=$tx
        sum_rx=$((sum_rx + rx)); sum_tx=$((sum_tx + tx)); ((n++))
        printf '\e[4A'
        printf '\r\e[K  %s↓ Download%s %-12s %s%s%s\n' "$C_GREEN" "$C_RESET" "$(bits_rate "$rx")" "$C_GREEN" "$(sparkline "${RX[@]}")" "$C_RESET"
        printf '\r\e[K  %s↑ Upload  %s %-12s %s%s%s\n' "$C_BLUE" "$C_RESET" "$(bits_rate "$tx")" "$C_BLUE" "$(sparkline "${TX[@]}")" "$C_RESET"
        printf '\r\e[K  %sPeak ↓ %s  ↑ %s%s\n' "$C_GRAY" "$(bits_rate "$peak_rx")" "$(bits_rate "$peak_tx")" "$C_RESET"
        printf '\r\e[K  %sAvg  ↓ %s  ↑ %s   [%ds/%ds]%s\n' "$C_GRAY" "$(bits_rate $((sum_rx / n)))" "$(bits_rate $((sum_tx / n)))" "$n" "$duration" "$C_RESET"
    done
    cur_show
    trap - INT
    log_info bandwidth "Live monitor ${n}s: avg_down=$(bits_rate $((sum_rx / n))) peak_down=$(bits_rate "$peak_rx")"
}

if wgp_is_main; then
    case "${1:-}" in
        --sample) bw_sample ;;
        --live)   bandwidth_live "${2:-30}" ;;
        *)        bandwidth_live "${1:-30}" ;;
    esac
fi
