#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — main entry point
#  Advanced Network Monitoring System in Bash (OS Project — Idea 1)
#
#  wifiguard                 Interactive Dialog menu (default)
#  wifiguard --ui            ★ Command Center: full-screen live control room
#  wifiguard --gui           ★ Graphical interface in your browser (no terminal needed)
#  wifiguard --dashboard     Live full-screen dashboard
#  wifiguard --check         Internet connection check     --quick   one-ping check
#  wifiguard --doctor        Automatic network diagnosis
#  wifiguard --info          Network information           --lan     LAN device scan
#  wifiguard --usage         Data usage statistics         --vnstat  vnStat history
#  wifiguard --bandwidth [s] Live bandwidth graph
#  wifiguard --speed         Speed test
#  wifiguard --report [sec]  Generate a TXT report          --history  trends   --log  activity log
#  wifiguard --schedule list|add|remove  Cron automation
#  wifiguard --watch start|stop|status
#  wifiguard --ai-diagnose   AI diagnosis (explains + offers fixes)
#  wifiguard --ask [question] Chat with Guard, the AI network assistant
#  wifiguard --agent-key     Save your AI provider API key
#  wifiguard --radar [--demo] Animated LAN radar     --trace [host]  Traceroute visualizer
#  wifiguard --weather       Network weather         --spectrum [--live]  Channel advisor
#  wifiguard --heatmap       Signal heatmap walk     --qr            Wi-Fi QR for guests
#  wifiguard --bloat         Bufferbloat grade       --dns-race      Fastest DNS
#  wifiguard --web start|stop|status|url   Live dashboard for your phone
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
    sed -n '6,27p' "$WGP_ROOT/wifiguard.sh" | sed 's/^#  /  /'
    local flag title _
    while IFS='|' read -r flag title _; do
        printf '  wifiguard %-15s %s\n' "$flag" "$title"
    done < <(wgp_features)
    echo
}

case "${1:---menu}" in
    --menu|-m)       exec bash "$M/04-interface/menu.sh" ;;
    --ui|-U|--command-center) exec bash "$M/04-interface/command_center.sh" "${@:2}" ;;
    --gui|-g)        run 11-gui/gui.sh "${@:2}" ;;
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
    --ai-diagnose|--ai) exec bash "$M/06-agent/diag_agent.sh" ;;
    --ask|-a)        exec bash "$M/06-agent/chat_agent.sh" "${@:2}" ;;
    --agent-key)     source "$M/06-agent/llm.sh"; echo "Provider: $AGENT_PROVIDER  (paste your key; it is shown so you can see the paste worked)"; read -rp 'API key: ' _k; clear; [[ -n "$_k" ]] && agent_save_key "$_k" && msg_ok "Saved to $(agent_key_file)" ;;
    --radar)         run 07-visuals/radar.sh "${@:2}" ;;
    --trace)         run 07-visuals/traceviz.sh "${@:2}" ;;
    --weather)       run 07-visuals/weather.sh "${@:2}" ;;
    --spectrum)      run 08-wifitools/spectrum.sh "${@:2}" ;;
    --heatmap)       run 08-wifitools/heatmap.sh "${@:2}" ;;
    --qr)            run 08-wifitools/qr_share.sh "${@:2}" ;;
    --bloat)         run 09-speedlab/bufferbloat.sh "${@:2}" ;;
    --dns-race)      run 09-speedlab/dns_race.sh "${@:2}" ;;
    --web)           run 10-webdash/webdash.sh "${2:-status}" ;;
    --version|-v)    echo "$WGP_NAME v$WGP_VERSION" ;;
    --help|-h)       usage ;;
    *)
        while IFS='|' read -r flag _ script; do
            [[ "$flag" == "$1" ]] && exec bash "$script" "${@:2}"
        done < <(wgp_features)
        msg_err "Unknown option: $1"; usage; exit 1 ;;
esac
