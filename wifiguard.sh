#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — main entry point
#  Advanced Network Monitoring System in Bash (OS Project — Idea 1)
#
#  wifiguard                 Interactive Dialog menu (default)
#  wifiguard --dashboard     Live full-screen dashboard
#  wifiguard --check         Internet connection check
#  wifiguard --doctor        Automatic network diagnosis
#  wifiguard --info          Network information
#  wifiguard --usage         Data usage statistics
#  wifiguard --bandwidth [s] Live bandwidth graph
#  wifiguard --speed         Speed test
#  wifiguard --report [sec]  Generate a TXT report
#  wifiguard --watch start|stop|status
#  wifiguard --version | --help
# =============================================================================
set -o pipefail

# Resolve the real project directory even when called through a symlink
SOURCE="${BASH_SOURCE[0]}"
while [[ -L "$SOURCE" ]]; do
    DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
    SOURCE="$(readlink "$SOURCE")"
    [[ "$SOURCE" != /* ]] && SOURCE="$DIR/$SOURCE"
done
WGP_ROOT="$(cd -P "$(dirname "$SOURCE")" && pwd)"; export WGP_ROOT
# shellcheck source=lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

M="$WGP_MODULES"
run() { bash "$M/$1" "${@:2}"; }

usage() {
    wgp_banner
    sed -n '5,16p' "$WGP_ROOT/wifiguard.sh" | sed 's/^#  /  /'
    local flag title _
    while IFS='|' read -r flag title _; do
        printf '  wifiguard %-15s %s\n' "$flag" "$title"
    done < <(wgp_features)
    echo
}

case "${1:---menu}" in
    --menu|-m)       exec bash "$M/04-interface/menu.sh" ;;
    --dashboard|-D)  exec bash "$M/04-interface/dashboard.sh" ;;
    --check|-c)      run 01-connectivity/connectivity.sh ;;
    --quick|-q)      run 01-connectivity/connectivity.sh --quick ;;
    --doctor|-d)     run 01-connectivity/diagnose.sh ;;
    --speed|-s)      run 01-connectivity/speedtest.sh ;;
    --watch|-w)      run 01-connectivity/outage_watch.sh "${2:-status}" ;;
    --info|-i)       run 02-netinfo/netinfo.sh; run 02-netinfo/wifi.sh; run 02-netinfo/public_ip.sh ;;
    --lan)           run 02-netinfo/lan_scan.sh ;;
    --usage|-u)      run 03-usage/usage.sh; run 03-usage/quota.sh ;;
    --bandwidth|-b)  run 03-usage/bandwidth.sh --live "${2:-30}" ;;
    --vnstat)        run 03-usage/vnstat_stats.sh "${@:2}" ;;
    --report|-r)     run 05-reporting/report.sh "${@:2}" ;;
    --history)       run 05-reporting/history.sh; run 05-reporting/history.sh --trends ;;
    --schedule)      run 05-reporting/scheduler.sh "${@:2}" ;;
    --log)           run 05-reporting/logger.sh --tail "${2:-30}" ;;
    --version|-v)    echo "$WGP_NAME v$WGP_VERSION" ;;
    --help|-h)       usage ;;
    *)
        while IFS='|' read -r flag _ script; do
            [[ "$flag" == "$1" ]] && exec bash "$script" "${@:2}"
        done < <(wgp_features)
        msg_err "Unknown option: $1"; usage; exit 1 ;;
esac
