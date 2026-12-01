#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : vnStat integration (persistent usage history)
#  modules/03-usage/vnstat_stats.sh
#
#  vnStat keeps traffic history across reboots. This module shows today /
#  this month / all-time totals plus daily, monthly and top-days tables.
#  If vnStat is not installed every function degrades gracefully.
#
#  Usage:  bash vnstat_stats.sh [--kv | --daily | --monthly | --top | --hourly]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

vnstat_ok() {
    has_cmd vnstat || return 1
    vnstat -i "$(default_iface)" --oneline >/dev/null 2>&1
}

# parse_vnstat_oneline (stdin) → key=value
#  oneline format: ver;iface;today;rx;tx;total;rate;month;rx;tx;total;rate;all_rx;all_tx;all_total
parse_vnstat_oneline() {
    awk -F';' '{
        printf "today_rx=%s\ntoday_tx=%s\ntoday_total=%s\ntoday_rate=%s\n", $4, $5, $6, $7
        printf "month=%s\nmonth_rx=%s\nmonth_tx=%s\nmonth_total=%s\n", $8, $9, $10, $11
        printf "all_rx=%s\nall_tx=%s\nall_total=%s\n", $13, $14, $15
    }'
}

# vnstat_month_bytes → bytes used this month (for quota), vnStat 2.x "oneline b" mode
# kv_get_ KEY reads from the caller's local $kv (bash dynamic scoping)
vnstat_month_bytes() {
    vnstat_ok || return 1
    vnstat -i "$(default_iface)" --oneline b 2>/dev/null | awk -F';' '{print $11+0}'
}

vnstat_kv() {
    if ! vnstat_ok; then echo "vnstat=unavailable"; return 1; fi
    echo "vnstat=ok"
    vnstat -i "$(default_iface)" --oneline 2>/dev/null | parse_vnstat_oneline
}

vnstat_show() {
    local view="${1:-summary}" ifc; ifc=$(default_iface)
    section "vnStat Traffic History — $ifc"
    if ! has_cmd vnstat; then
        msg_warn "vnStat is not installed (optional). Install: sudo apt install vnstat"
        return 0
    fi
    if ! vnstat_ok; then
        msg_warn "vnStat has no data for $ifc yet. It collects in the background — check again in a few minutes."
        msg_info "Make sure the service runs: sudo systemctl enable --now vnstat"
        return 0
    fi
    case "$view" in
        daily)   vnstat -i "$ifc" -d 14 ;;
        monthly) vnstat -i "$ifc" -m ;;
        top)     vnstat -i "$ifc" -t 10 ;;
        hourly)  vnstat -i "$ifc" -hg 2>/dev/null || vnstat -i "$ifc" -h ;;
        *)
            local kv; kv=$(vnstat_kv)
            kv "Today"      "↓ $(kv_get_ today_rx) ↑ $(kv_get_ today_tx)  = ${C_BOLD}$(kv_get_ today_total)${C_RESET}"
            kv "This month" "↓ $(kv_get_ month_rx) ↑ $(kv_get_ month_tx)  = ${C_BOLD}$(kv_get_ month_total)${C_RESET}"
            kv "All time"   "↓ $(kv_get_ all_rx) ↑ $(kv_get_ all_tx)  = ${C_BOLD}$(kv_get_ all_total)${C_RESET}"
            kv "Avg rate today" "$(kv_get_ today_rate)"
            ;;
    esac
    log_info vnstat "Displayed vnStat $view view for $ifc"
}
kv_get_() { awk -F= -v k="$1" '$1==k{print $2; exit}' <<<"$kv"; }

if wgp_is_main; then
    case "${1:-}" in
        --kv)      vnstat_kv ;;
        --daily)   vnstat_show daily ;;
        --monthly) vnstat_show monthly ;;
        --top)     vnstat_show top ;;
        --hourly)  vnstat_show hourly ;;
        *)         vnstat_show ;;
    esac
fi
