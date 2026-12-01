#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : ★ Data Cap Tracker & Top Talkers
#  modules/03-usage/quota.sh
#
#  • Tracks monthly data usage against DATA_CAP_GB (config) and warns at
#    80 % and 100 %. Uses vnStat when present, otherwise its own counter that
#    survives reboots (state file).
#  • Shows which processes hold the most network connections (ss -tunp).
#
#  Usage:  bash quota.sh [--kv | --top | --reset]
# =============================================================================
# shellcheck source=usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/usage.sh"
# shellcheck source=vnstat_stats.sh
source "$(dirname "${BASH_SOURCE[0]}")/vnstat_stats.sh"

QUOTA_STATE="$WGP_STATE_DIR/quota.state"   # cycle_key accumulated last_total boot_id

# quota_pct USED_BYTES CAP_GB → integer percent (pure)
quota_pct() {
    awk -v u="${1:-0}" -v c="${2:-0}" 'BEGIN{ if (c<=0) {print 0; exit} printf "%d", u*100/(c*1024*1024*1024) }'
}

cycle_key() {   # billing cycle identifier, e.g. 2026-12 (respects reset day)
    local d; d=$(date +%-d)
    if ((d >= DATA_CAP_RESET_DAY)); then date +%Y-%m
    else date -d "$(date +%Y-%m-01) -1 day" +%Y-%m 2>/dev/null || date +%Y-%m; fi
}

boot_id() { cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo none; }

# quota_used_bytes → bytes used in the current cycle
quota_used_bytes() {
    local b
    if b=$(vnstat_month_bytes) && [[ -n "$b" && "$b" != 0 ]]; then echo "$b"; return; fi
    local rx tx cur key acc=0 last=0 bid sk sbid
    read -r rx tx <<<"$(iface_counters "$(default_iface)")"
    cur=$(( ${rx:-0} + ${tx:-0} )); key=$(cycle_key); bid=$(boot_id)
    if [[ -f "$QUOTA_STATE" ]]; then read -r sk acc last sbid < "$QUOTA_STATE"; fi
    if [[ "$sk" != "$key" ]]; then acc=0; last=$cur          # new billing cycle
    elif [[ "$sbid" != "$bid" || $cur -lt $last ]]; then last=0  # reboot → kernel counters restarted
    fi
    acc=$((acc + cur - last))
    echo "$key $acc $cur $bid" > "$QUOTA_STATE"
    echo "$acc"
}

quota_kv() {
    local used pct
    used=$(quota_used_bytes)
    pct=$(quota_pct "$used" "$DATA_CAP_GB")
    echo "cycle=$(cycle_key)"
    echo "used_bytes=$used"
    echo "used_human=$(human_bytes "$used")"
    echo "cap_gb=$DATA_CAP_GB"
    echo "used_pct=$pct"
    local level=ok
    if ((DATA_CAP_GB > 0)); then ((pct >= 100)) && level=exceeded || { ((pct >= 80)) && level=warning; }; fi
    echo "level=$level"
}

quota_show() {
    section "Data Cap  •  cycle $(cycle_key) (resets day $DATA_CAP_RESET_DAY)"
    local kv used pct level
    kv=$(quota_kv)
    used=$(awk -F= '$1=="used_bytes"{print $2}' <<<"$kv")
    pct=$(awk -F= '$1=="used_pct"{print $2}' <<<"$kv")
    level=$(awk -F= '$1=="level"{print $2}' <<<"$kv")
    kv "Used this cycle" "${C_BOLD}$(human_bytes "$used")${C_RESET}  $(vnstat_ok && echo '(vnStat)' || echo '(built-in counter)')"
    if ((DATA_CAP_GB > 0)); then
        kv "Cap" "$DATA_CAP_GB GB"
        printf '  %s%-18s%s %s\n' "$C_GRAY" "Usage" "$C_RESET" "$(progress_bar "$pct" 30)"
        case "$level" in
            exceeded) msg_err  "Data cap EXCEEDED!";        log_error quota "Data cap exceeded ($pct%)" ;;
            warning)  msg_warn "Over 80 % of your data cap"; log_warn quota "Data cap at $pct%" ;;
            *)        msg_ok   "Within your data cap" ;;
        esac
    else
        msg_info "No data cap set. Set DATA_CAP_GB in config/wifiguard.conf to enable alerts."
    fi
}

# top_talkers → "count process" sorted by connection count
top_talkers() {
    ss -tunpH state established 2>/dev/null \
        | grep -o 'users:(("[^"]*"' | cut -d'"' -f2 | sort | uniq -c | sort -nr | head -10
}

top_talkers_show() {
    section "Top Processes by Network Connections"
    local out; out=$(top_talkers)
    if [[ -z "$out" ]]; then
        msg_warn "No established connections visible (run with sudo to see all processes)."
        return 0
    fi
    local max; max=$(head -1 <<<"$out" | awk '{print $1}')
    printf '  %s%-22s %6s  %s%s\n' "$C_BOLD" PROCESS CONNS BAR "$C_RESET"
    local c p
    while read -r c p; do
        printf '  %-22s %6s  %s\n' "$p" "$c" "$(progress_bar $((c * 100 / max)) 20 "$C_MAGENTA" | sed 's/ *[0-9]*%$//')"
    done <<<"$out"
    log_info quota "Displayed top talkers"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)    quota_kv ;;
        --top)   top_talkers_show ;;
        --reset) rm -f "$QUOTA_STATE"; msg_ok "Built-in quota counter reset" ;;
        *)       quota_show; top_talkers_show ;;
    esac
fi
