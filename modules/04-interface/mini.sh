#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 4 : ★ Mini status line
#  One compact line: status, latency, live ↓/↑ speed, interface.
#  Usage:  bash mini.sh [--watch] [--plain]     (--plain suits tmux status bars)
# WGP-FEATURE: --mini | Mini one-line status
# =============================================================================
MINI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../01-connectivity/connectivity.sh
source "$MINI_DIR/../01-connectivity/connectivity.sh"
# shellcheck source=../03-usage/bandwidth.sh
source "$MINI_DIR/../03-usage/bandwidth.sh"

# format_mini LATENCY RX_Bps TX_Bps IFACE → the line (empty latency = offline)
format_mini() {
    local state="○ offline"
    [[ -n "$1" ]] && state="● $1 ms"
    printf '%s │ ↓ %s ↑ %s │ %s' "$state" "$(bits_rate "$2")" "$(bits_rate "$3")" "$4"
}

mini_line() {
    local ifc lat rx tx line color="$C_GREEN"
    ifc=$(default_iface)
    lat=$(conn_quick) || { lat=""; color="$C_RED"; }
    read -r rx tx <<<"$(bw_sample "$ifc" 1)"
    line=$(format_mini "$lat" "${rx:-0}" "${tx:-0}" "$ifc")
    [[ "${MINI_PLAIN:-0}" == 1 ]] && color=""
    printf '%s%s%s' "$color" "$line" "${color:+$C_RESET}"
}

if wgp_is_main; then
    watch=0 MINI_PLAIN=0
    for a in "$@"; do
        case "$a" in --watch) watch=1 ;; --plain) MINI_PLAIN=1 ;; esac
    done
    if ((watch)); then
        trap 'echo; exit 0' INT
        while true; do printf '\r\e[K%s' "$(mini_line)"; sleep 1; done
    else
        mini_line; echo
    fi
fi
