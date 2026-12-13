#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 5 : Logging & History
#  modules/05-reporting/logger.sh
#
#  • Every monitoring operation is written to logs/wifiguard.log with date
#    and time (log_info/log_warn/log_error live in lib/common.sh)
#  • history_record appends a CSV sample (time, status, latency, loss, score,
#    rx, tx) → logs/history.csv, used for trend charts and reports
#  • Log rotation when the log exceeds LOG_MAX_KB
#
#  Usage:  bash logger.sh [--record | --tail [n] | --rotate | --clear]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../01-connectivity/connectivity.sh
source "$WGP_MODULES/01-connectivity/connectivity.sh"
# shellcheck source=../03-usage/usage.sh
source "$WGP_MODULES/03-usage/usage.sh"

HISTORY_HEADER="timestamp,epoch,status,latency_ms,jitter_ms,loss_pct,score,rx_bytes,tx_bytes"

log_rotate() {
    [[ -f "$WGP_LOG_FILE" ]] || return 0
    local kb; kb=$(( $(stat -c %s "$WGP_LOG_FILE" 2>/dev/null || echo 0) / 1024 ))
    if ((kb > LOG_MAX_KB)); then
        mv "$WGP_LOG_FILE" "$WGP_LOG_FILE.$(now_file)"
        gzip -q "$WGP_LOG_FILE".2* 2>/dev/null || true
        # keep only the 5 newest archives
        ls -1t "$WGP_LOG_FILE".2* 2>/dev/null | tail -n +6 | xargs -r rm -f
        log_info logger "Log rotated (was ${kb} KB)"
    fi
}

# history_record [connectivity_kv output] → appends one CSV row
history_record() {
    local kv="${1:-}"
    [[ -z "$kv" ]] && kv=$(connectivity_kv)
    [[ -f "$WGP_HISTORY_CSV" ]] || echo "$HISTORY_HEADER" > "$WGP_HISTORY_CSV"
    local rx tx
    read -r rx tx <<<"$(iface_counters "$(default_iface)")"
    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s\n' "$(now_ts)" "$(now_epoch)" \
        "$(kv_get status <<<"$kv")" "$(kv_get latency_ms <<<"$kv")" "$(kv_get jitter_ms <<<"$kv")" \
        "$(kv_get loss_pct <<<"$kv")" "$(kv_get score <<<"$kv")" "${rx:-0}" "${tx:-0}" >> "$WGP_HISTORY_CSV"
    log_rotate
}

# history_column NAME [last_n] → values of one CSV column (for sparklines)
history_column() {
    [[ -f "$WGP_HISTORY_CSV" ]] || return 0
    awk -F, -v c="$1" 'NR==1{for(i=1;i<=NF;i++) if($i==c) col=i; next} col{v=$col; if(v=="-")v=0; print v}' \
        "$WGP_HISTORY_CSV" | tail -n "${2:-40}"
}

log_tail() {
    local n="${1:-30}"
    [[ "$n" =~ ^[0-9]+$ ]] && ((n > 0)) || { msg_err "Number of lines must be a positive number, e.g. wifiguard --log 50"; return 1; }
    if [[ -s "$WGP_LOG_FILE" ]]; then tail -n "$n" "$WGP_LOG_FILE"; else echo "(log is empty)"; fi
}

if wgp_is_main; then
    case "${1:-}" in
        --record) history_record; msg_ok "Sample recorded to $WGP_HISTORY_CSV" ;;
        --rotate) log_rotate; msg_ok "Rotation check done" ;;
        --clear)  : > "$WGP_LOG_FILE"; msg_ok "Log cleared" ;;
        --tail|*) log_tail "${2:-30}" ;;
    esac
fi
