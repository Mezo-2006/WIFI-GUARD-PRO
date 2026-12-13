#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 5 : ★ Automatic Monitoring Scheduler (cron)
#  modules/05-reporting/scheduler.sh
#
#  Installs / removes cron jobs for the current user (tagged "# wifiguard"):
#     sample  → record a history sample every N minutes
#     report  → generate a full report hourly or daily
#     watcher → start the outage watcher at boot (@reboot)
#
#  Usage:  bash scheduler.sh list
#          bash scheduler.sh add sample 5|15|30
#          bash scheduler.sh add report hourly|daily
#          bash scheduler.sh add watcher
#          bash scheduler.sh remove [sample|report|watcher|all]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

CRON_TAG="# wifiguard"

cron_current() { crontab -l 2>/dev/null; }

cron_list() {
    section "Scheduled jobs (crontab)"
    local jobs; jobs=$(cron_current | grep -F "$CRON_TAG")
    if [[ -z "$jobs" ]]; then msg_info "No WiFi Guard Pro jobs scheduled."; return 0; fi
    sed "s/^/  /" <<<"$jobs"
}

cron_remove() {   # cron_remove KIND|all
    has_cmd crontab || { msg_err "cron is not installed (sudo apt install cron)"; return 1; }
    local kind="${1:-all}" pat="$CRON_TAG"
    [[ "$kind" != all ]] && pat="$CRON_TAG:$kind"
    cron_current | grep -vF "$pat" | crontab -
    msg_ok "Removed scheduled job(s): $kind"
    log_info scheduler "Removed cron job(s): $kind"
}

cron_add() {      # cron_add KIND [arg]
    has_cmd crontab || { msg_err "cron is not installed (sudo apt install cron)"; return 1; }
    local kind="$1" arg="${2:-}" line
    case "$kind" in
        sample)
            arg=${arg:-15}
            [[ "$arg" =~ ^(5|10|15|30)$ ]] || { msg_err "Interval must be 5, 10, 15 or 30"; return 1; }
            line="*/$arg * * * * bash '$WGP_MODULES/05-reporting/logger.sh' --record >/dev/null 2>&1 $CRON_TAG:sample" ;;
        report)
            arg=${arg:-daily}
            case "$arg" in
                hourly) line="0 * * * *" ;;
                daily)  line="0 9 * * *" ;;
                *) msg_err "Use hourly or daily"; return 1 ;;
            esac
            line+=" bash '$WGP_MODULES/05-reporting/report.sh' >/dev/null 2>&1 $CRON_TAG:report" ;;
        watcher)
            line="@reboot sleep 30 && bash '$WGP_MODULES/01-connectivity/outage_watch.sh' start >/dev/null 2>&1 $CRON_TAG:watcher" ;;
        *) msg_err "Unknown job type: $kind"; return 1 ;;
    esac
    { cron_current | grep -vF "$CRON_TAG:$kind"; echo "$line"; } | crontab -
    msg_ok "Scheduled $kind ${arg:+($arg)}"
    log_info scheduler "Added cron job: $kind $arg"
}

if wgp_is_main; then
    case "${1:-list}" in
        list)   cron_list ;;
        add)    cron_add "${2:-}" "${3:-}" ;;
        remove) cron_remove "${2:-all}" ;;
        *)      echo "Usage: wifiguard --schedule list | add sample 5|15|30 | add report hourly|daily | add watcher | remove [kind|all]"; exit 1 ;;
    esac
fi
