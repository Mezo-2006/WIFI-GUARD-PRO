#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 5 : Network Report Generator
#  modules/05-reporting/report.sh
#
#  Builds a complete, timestamped TXT report from every module and saves it
#  to reports/wifiguard_report_<date_time>.txt
#
#  Sections (pick any): connectivity netinfo wifi publicip usage vnstat
#                       quota outages doctor speedtest lan
#  Usage:  bash report.sh [section ...]        (default: all except speedtest, lan)
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
M="$WGP_MODULES"
# shellcheck source=/dev/null
for f in "$M"/01-connectivity/{connectivity,diagnose,outage_watch,speedtest}.sh \
         "$M"/02-netinfo/{netinfo,wifi,public_ip,lan_scan}.sh \
         "$M"/03-usage/{usage,vnstat_stats,quota}.sh \
         "$M"/05-reporting/logger.sh; do
    source "$f"
done
unset f

REPORT_DEFAULT_SECTIONS="connectivity netinfo wifi publicip usage vnstat quota outages doctor"
REPORT_ALL_SECTIONS="connectivity netinfo wifi publicip usage vnstat quota outages doctor speedtest lan"

report_section() {
    case "$1" in
        connectivity) connectivity_show ;;
        netinfo)      netinfo_show ;;
        wifi)         wifi_show ;;
        publicip)     public_ip_show ;;
        usage)        usage_show ;;
        vnstat)       vnstat_show ;;
        quota)        quota_show; top_talkers_show ;;
        outages)      section "Outage Watcher"; watch_status ;;
        doctor)       doctor_show ;;
        speedtest)    speedtest_show ;;
        lan)          lan_devices_show ;;
        *)            msg_warn "Unknown section: $1" ;;
    esac
}

# generate_report [sections...] → prints the path of the saved report
generate_report() {
    local sections="${*:-$REPORT_DEFAULT_SECTIONS}"
    local file; file="$REPORT_DIR/wifiguard_report_$(now_file).txt"
    local started; started=$(now_epoch)
    {
        echo "╔══════════════════════════════════════════════════════════════════════╗"
        printf '║  %-68s║\n' "WiFi Guard Pro — Network Monitoring Report"
        printf '║  %-68s║\n' "Generated : $(now_ts)"
        printf '║  %-68s║\n' "Host      : $(hostname) ($(uname -sr))"
        printf '║  %-68s║\n' "User      : ${USER:-$(id -un)}"
        printf '║  %-68s║\n' "Sections  : $sections"
        echo "╚══════════════════════════════════════════════════════════════════════╝"
        local s
        for s in $sections; do
            report_section "$s" 2>&1
            echo
        done
        echo "────────────────────────────────────────────────────────────────────────"
        echo "Report finished at $(now_ts)  (took $(( $(now_epoch) - started ))s)"
        echo "Recent log entries:"
        log_tail 10 | sed 's/^/  /'
    } | strip_ansi_stream > "$file"
    history_record >/dev/null 2>&1
    log_info report "Report saved → $file"
    echo "$file"
}

strip_ansi_stream() { sed -r 's/\x1B\[[0-9;?]*[a-zA-Z]//g; s/\x07//g'; }

if wgp_is_main; then
    case "${1:-}" in
        -h|--help) sed -n '2,12p' "$0" ;;
        --all)     read -ra _all <<<"$REPORT_ALL_SECTIONS"; f=$(generate_report "${_all[@]}"); msg_ok "Report saved: $f" ;;
        *)         f=$(generate_report "$@"); msg_ok "Report saved: $f" ;;
    esac
fi
