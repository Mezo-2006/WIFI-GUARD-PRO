#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : ★ Outage Watcher (background daemon)
#  modules/01-connectivity/outage_watch.sh
#
#  Runs in the background, probes the internet every WATCH_INTERVAL seconds,
#  and records every disconnection: when it started, when it ended and how
#  long it lasted. Sends a desktop notification on DOWN / UP (notify-send).
#
#  Usage:  bash outage_watch.sh start | stop | status | stats | run
# =============================================================================
# shellcheck source=connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/connectivity.sh"

WATCH_PID_FILE="$WGP_STATE_DIR/watcher.pid"
WATCH_SINCE_FILE="$WGP_STATE_DIR/watcher.since"
# Outage CSV: start_epoch,end_epoch,duration_s,start_human
OUTAGE_CSV="$LOG_DIR/outages.csv"

notify() {   # notify "title" "body" [urgency]
    [[ "$NOTIFY" == 1 ]] || return 0
    has_cmd notify-send && notify-send -u "${3:-normal}" -a "WiFi Guard Pro" "$1" "$2" 2>/dev/null
    printf '\a' 2>/dev/null   # terminal bell as fallback
    return 0
}

watch_running() {
    [[ -f "$WATCH_PID_FILE" ]] && kill -0 "$(cat "$WATCH_PID_FILE")" 2>/dev/null
}

# The actual loop (foreground). `start` runs this detached.
watch_loop() {
    local state="UNKNOWN" down_since=0 now dur
    [[ -f "$OUTAGE_CSV" ]] || echo "start_epoch,end_epoch,duration_s,start_time" > "$OUTAGE_CSV"
    log_info watcher "Outage watcher started (interval ${WATCH_INTERVAL}s, pid $$)"
    trap 'log_info watcher "Outage watcher stopped"; rm -f "$WATCH_PID_FILE"; exit 0' TERM INT
    while true; do
        now=$(now_epoch)
        if is_online; then
            if [[ "$state" == "DOWN" ]]; then
                dur=$((now - down_since))
                echo "$down_since,$now,$dur,$(date -d "@$down_since" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" >> "$OUTAGE_CSV"
                log_warn watcher "Connection RESTORED after $(human_duration "$dur")"
                notify "✔ Internet restored" "Back online after $(human_duration "$dur")"
            fi
            state="UP"
        else
            if [[ "$state" != "DOWN" ]]; then
                down_since=$now
                log_error watcher "Connection LOST"
                notify "✘ Internet connection lost" "WiFi Guard Pro detected an outage at $(now_ts)" critical
            fi
            state="DOWN"
        fi
        sleep "$WATCH_INTERVAL"
    done
}

watch_start() {
    if watch_running; then msg_warn "Watcher already running (pid $(cat "$WATCH_PID_FILE"))"; return 0; fi
    nohup bash "${BASH_SOURCE[0]}" run >/dev/null 2>&1 &
    echo $! > "$WATCH_PID_FILE"
    now_epoch > "$WATCH_SINCE_FILE"
    msg_ok "Outage watcher started (pid $!) — checking every ${WATCH_INTERVAL}s"
}

watch_stop() {
    if watch_running; then
        kill "$(cat "$WATCH_PID_FILE")" 2>/dev/null
        rm -f "$WATCH_PID_FILE"
        msg_ok "Outage watcher stopped"
    else
        msg_warn "Watcher is not running"
    fi
}

# outage_stats → key=value summary of recorded outages
outage_stats() {
    local since total_time
    since=$(cat "$WATCH_SINCE_FILE" 2>/dev/null || now_epoch)
    total_time=$(( $(now_epoch) - since ))
    ((total_time <= 0)) && total_time=1
    if [[ ! -f "$OUTAGE_CSV" ]]; then
        printf 'outages=0\ndowntime_s=0\nlongest_s=0\nuptime_pct=100.00\nlast=-\n'; return
    fi
    awk -F, -v T="$total_time" 'NR>1 && $3!="" {
            n++; d+=$3; if ($3>m) m=$3; last=$4
        }
        END {
            up = 100 - (d / T * 100); if (up < 0) up = 0
            printf "outages=%d\ndowntime_s=%d\nlongest_s=%d\nuptime_pct=%.2f\nlast=%s\n", n, d, m, up, (last==""?"-":last)
        }' "$OUTAGE_CSV"
}

watch_status() {
    if watch_running; then
        printf '  Watcher: %s  pid %s, since %s\n' "$(badge_ok 'RUNNING')" "$(cat "$WATCH_PID_FILE")" \
            "$(date -d "@$(cat "$WATCH_SINCE_FILE" 2>/dev/null || now_epoch)" '+%F %T' 2>/dev/null)"
    else
        printf '  Watcher: %s\n' "$(badge_bad 'STOPPED')"
    fi
    local s; s=$(outage_stats)
    kv "Outages recorded" "$(kv_get outages <<<"$s")"
    kv "Total downtime"   "$(human_duration "$(kv_get downtime_s <<<"$s")")"
    kv "Longest outage"   "$(human_duration "$(kv_get longest_s <<<"$s")")"
    kv "Uptime"           "$(kv_get uptime_pct <<<"$s") %"
    kv "Last outage"      "$(kv_get last <<<"$s")"
}

if wgp_is_main; then
    case "${1:-status}" in
        start)  watch_start ;;
        stop)   watch_stop ;;
        run)    watch_loop ;;
        stats)  outage_stats ;;
        status) section "Outage Watcher"; watch_status ;;
        *)      echo "Usage: wifiguard --watch start|stop|status"; exit 1 ;;
    esac
fi
