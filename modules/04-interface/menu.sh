#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 4 : Interactive Dialog Interface
#  modules/04-interface/menu.sh
#
#  Themed Dialog menus that connect every monitoring module:
#    Live dashboard · Connection · Network info · Usage · Reports · Settings
#  Widgets used: menu, textbox, tailbox, gauge, mixedgauge, checklist,
#                radiolist, inputbox, yesno, msgbox, infobox
#  Falls back to a plain text menu when `dialog` is not installed.
#
#  Usage:  bash menu.sh
# =============================================================================
MENU_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/ui_kit.sh
source "$MENU_DIR/../../lib/ui_kit.sh"
# shellcheck source=/dev/null
for f in "$WGP_MODULES"/01-connectivity/{connectivity,diagnose,outage_watch,speedtest}.sh \
         "$WGP_MODULES"/02-netinfo/{netinfo,wifi,public_ip,lan_scan}.sh \
         "$WGP_MODULES"/03-usage/{usage,bandwidth,vnstat_stats,quota}.sh \
         "$WGP_MODULES"/05-reporting/{logger,report,history,scheduler}.sh \
         "$WGP_MODULES"/06-agent/diag_agent.sh; do source "$f"; done
unset f

TMP_OUT=$(mktemp -t wifiguard.XXXXXX)
trap 'rm -f "$TMP_OUT"; clear' EXIT

apply_theme() {
    local t="$MENU_DIR/themes/${THEME:-cyber}.dialogrc"
    [[ -f "$t" ]] || t="$MENU_DIR/themes/cyber.dialogrc"
    export DIALOGRC="$t"
}

backtitle() {
    local ifc ip lat st
    ifc=$(default_iface); ip=$(iface_ipv4 "$ifc" | cut -d' ' -f1)
    if lat=$(LC_ALL=C ping -n -c1 -W1 "${PING_TARGETS%% *}" 2>/dev/null | awk -F'time=' '/time=/{split($2,a," ");print a[1]}') && [[ -n "$lat" ]]; then
        st="● ONLINE ${lat} ms"
    else st="○ OFFLINE"; fi
    printf '%s v%s   │   %s %s   │   %s   │   %s' "$WGP_NAME" "$WGP_VERSION" "$ifc" "${ip:-no-ip}" "$st" "$(date '+%a %d %b %H:%M')"
}

# D … → run dialog with branding, returns its exit code, selection on stdout
D() { dialog --colors --backtitle "$BT" --stdout "$@"; }

# show_cmd "Title" function args… → runs a module function, shows output in a textbox
show_cmd() {
    local title="$1"; shift
    D --infobox "\n  ◌ Working on: $title …" 5 60 >/dev/null
    "$@" 2>&1 | strip_ansi > "$TMP_OUT"
    D --title " $title " --exit-label "Back" --textbox "$TMP_OUT" 0 0 >/dev/null
}

# run_tty "Title" function args… → runs outside dialog (for live/animated output)
run_tty() {
    local title="$1"; shift
    clear; printf '%s%s── %s ──%s\n' "$C_BOLD" "$C_CYAN" "$title" "$C_RESET"
    "$@"
    printf '\n%sPress any key to return to the menu…%s' "$C_GRAY" "$C_RESET"; read -rsn1
}

# ── Member 1 ────────────────────────────────────────────────────────────────
doctor_dialog() {
    local -a status=() args=()
    local i j res result pct
    for i in "${!DOCTOR_STEPS[@]}"; do status[i]=8; done   # 8 = pending (blank)
    for i in "${!DOCTOR_STEPS[@]}"; do
        status[i]=7                                        # 7 = In Progress
        args=(); for j in "${!DOCTOR_STEPS[@]}"; do args+=("${DOCTOR_STEPS[j]}" "${status[j]}"); done
        pct=$(( i * 100 / ${#DOCTOR_STEPS[@]} ))
        D --title " ✚ Network Doctor " --mixedgauge "\nDiagnosing your network layer by layer…" 18 70 "$pct" "${args[@]}" >/dev/null
        res=$(doctor_step $((i + 1))); result=${res%%|*}
        case "$result" in PASS) status[i]=0 ;; WARN) status[i]=4 ;; *) status[i]=1 ;; esac
    done
    args=(); for j in "${!DOCTOR_STEPS[@]}"; do args+=("${DOCTOR_STEPS[j]}" "${status[j]}"); done
    D --title " ✚ Network Doctor " --mixedgauge "\nDiagnosis complete." 18 70 100 "${args[@]}" >/dev/null
    sleep 1
    show_cmd "Network Doctor — Diagnosis" doctor_show
}

watcher_menu() {
    local c
    while true; do
        c=$(D --title " Outage Watcher " --menu "\nBackground daemon that logs every disconnection." 15 64 5 \
            1 "▶ Start watcher" 2 "■ Stop watcher" 3 "▤ Status & statistics" 4 "≡ Outage history (CSV)") || return
        case "$c" in
            1) D --msgbox "\n$(watch_start | strip_ansi)" 7 64 ;;
            2) D --msgbox "\n$(watch_stop | strip_ansi)" 7 64 ;;
            3) show_cmd "Outage Watcher" watch_status ;;
            4) if [[ -s "$OUTAGE_CSV" ]]; then D --title " outages.csv " --textbox "$OUTAGE_CSV" 0 0
               else D --msgbox "\nNo outages recorded yet." 7 50; fi ;;
        esac
    done
}

connection_menu() {
    local c
    while true; do
        c=$(D --title " ◎ Internet Connection  [Member 1] " --menu "\nChoose a check:" 17 66 7 \
            1 "Full connection check  (ping · DNS · HTTP · score)" \
            2 "Quick check" \
            3 "✚ Network Doctor  (auto-diagnosis)" \
            4 "↯ Speed test" \
            5 "◉ Outage watcher") || return
        case "$c" in
            1) show_cmd "Internet Connection Check" connectivity_show ;;
            2) if lat=$(conn_quick); then D --title " Quick check " --msgbox "\n  \Z2\Zb● CONNECTED\Zn   latency ${lat} ms" 7 50
               else D --title " Quick check " --msgbox "\n  \Z1\Zb○ DISCONNECTED\Zn   — run the Network Doctor" 7 56; fi ;;
            3) doctor_dialog ;;
            4) run_tty "Speed Test" speedtest_show ;;
            5) watcher_menu ;;
        esac
    done
}

# ── Member 2 ────────────────────────────────────────────────────────────────
netinfo_menu() {
    local c
    while true; do
        c=$(D --title " ⇄ Network Information  [Member 2] " --menu "\nWhat would you like to see?" 17 66 7 \
            1 "Overview: IP addresses, interfaces, status" \
            2 "≋ Wi-Fi connection details" \
            3 "≈ Nearby Wi-Fi networks" \
            4 "◍ Public IP & ISP" \
            5 "⌕ LAN device discovery" \
            6 "⊙ Listening ports") || return
        case "$c" in
            1) show_cmd "Network Information" netinfo_show ;;
            2) show_cmd "Wi-Fi" wifi_show ;;
            3) show_cmd "Nearby Wi-Fi Networks" wifi_scan ;;
            4) show_cmd "Public IP" public_ip_show --refresh ;;
            5) show_cmd "LAN Devices" lan_devices_show ;;
            6) show_cmd "Listening Ports" open_ports_show ;;
        esac
    done
}

# ── Member 3 ────────────────────────────────────────────────────────────────
quota_full() { quota_show; top_talkers_show; }

usage_menu() {
    local c
    while true; do
        c=$(D --title " ▤ Network Usage  [Member 3] " --menu "\nData sent & received:" 18 66 8 \
            1 "Usage statistics per interface" \
            2 "↗ Live bandwidth graph (30 s)" \
            3 "vnStat summary" \
            4 "vnStat daily (14 days)" \
            5 "vnStat monthly" \
            6 "vnStat top days" \
            7 "▥ Data cap & top processes") || return
        case "$c" in
            1) show_cmd "Network Usage" usage_show ;;
            2) run_tty "Live Bandwidth" bandwidth_live 30 ;;
            3) show_cmd "vnStat" vnstat_show ;;
            4) show_cmd "vnStat daily" vnstat_show daily ;;
            5) show_cmd "vnStat monthly" vnstat_show monthly ;;
            6) show_cmd "vnStat top" vnstat_show top ;;
            7) show_cmd "Data Cap" quota_full ;;
        esac
    done
}

# ── Member 5 ────────────────────────────────────────────────────────────────
report_generate_dialog() {
    local sel
    sel=$(D --title " ✎ Generate Report " --separate-output --checklist \
        "\nSelect the sections to include:" 20 66 11 \
        connectivity "Internet connection check" on \
        netinfo      "Network information"       on \
        wifi         "Wi-Fi details"             on \
        publicip     "Public IP & ISP"           on \
        usage        "Data usage"                on \
        vnstat       "vnStat history"            on \
        quota        "Data cap & top processes"  on \
        outages      "Outage statistics"         on \
        doctor       "Network Doctor diagnosis"  on \
        speedtest    "Speed test (slow)"         off \
        lan          "LAN devices (slow)"        off) || return
    [[ -z "$sel" ]] && return
    local -a secs; mapfile -t secs <<<"$sel"
    local file="$TMP_OUT.path"
    (
        generate_report "${secs[@]}" > "$file" 2>/dev/null &
        local pid=$! p=0
        while kill -0 "$pid" 2>/dev/null; do
            echo "$p"; echo "XXX"; echo "$p"; echo "\nCollecting network data… (${#secs[@]} sections)"; echo "XXX"
            ((p < 95)) && p=$((p + 3)); sleep 0.4
        done
        echo 100
    ) | D --title " Generating report " --gauge "\nStarting…" 9 64 0 >/dev/null
    local path; path=$(tail -1 "$file" 2>/dev/null); rm -f "$file"
    if [[ -f "$path" ]]; then
        D --title " ✔ Report saved " --yesno "\nSaved to:\n\Zb$path\Zn\n\nOpen it now?" 11 72 && \
            D --title " ${path##*/} " --textbox "$path" 0 0
    else
        D --msgbox "\nReport generation failed. See logs/wifiguard.log" 7 60
    fi
}

report_browse_dialog() {
    local -a items=() paths=(); local path d s n=0
    while IFS='|' read -r path d s; do
        ((n++)); items+=("$n" "$d   ${s}   ${path##*/}"); paths[n]="$path"
    done < <(reports_list)
    ((n == 0)) && { D --msgbox "\nNo reports yet — generate one first." 7 50; return; }
    local c; c=$(D --title " ▦ Saved Reports " --menu "\nSelect a report to open:" 20 90 12 "${items[@]}") || return
    D --title " ${paths[c]##*/} " --textbox "${paths[c]}" 0 0
}

scheduler_dialog() {
    local c
    c=$(D --title " ◷ Scheduler (cron) " --menu "\nAutomate monitoring:" 17 66 7 \
        1 "Record a history sample every 15 min" \
        2 "Record a history sample every 5 min" \
        3 "Generate a full report every hour" \
        4 "Generate a full report every day (09:00)" \
        5 "Start outage watcher at boot" \
        6 "Show scheduled jobs" \
        7 "Remove all scheduled jobs") || return
    case "$c" in
        1) show_cmd "Scheduler" cron_add sample 15 ;;
        2) show_cmd "Scheduler" cron_add sample 5 ;;
        3) show_cmd "Scheduler" cron_add report hourly ;;
        4) show_cmd "Scheduler" cron_add report daily ;;
        5) show_cmd "Scheduler" cron_add watcher ;;
        6) show_cmd "Scheduler" cron_list ;;
        7) D --yesno "\nRemove ALL WiFi Guard Pro cron jobs?" 7 50 && show_cmd "Scheduler" cron_remove all ;;
    esac
}

reports_menu() {
    local c
    while true; do
        c=$(D --title " ✎ Reports & Logs  [Member 5] " --menu "\nReporting tools:" 18 66 8 \
            1 "Generate a new report" \
            2 "Open latest report" \
            3 "Browse saved reports" \
            4 "↗ Trends (latency & quality history)" \
            5 "≡ Live activity log" \
            6 "◷ Scheduler (cron)" \
            7 "✗ Delete reports older than 30 days") || return
        case "$c" in
            1) report_generate_dialog ;;
            2) local l; l=$(report_latest)
               if [[ -n "$l" ]]; then D --title " ${l##*/} " --textbox "$l" 0 0
               else D --msgbox "\nNo reports yet." 7 40; fi ;;
            3) report_browse_dialog ;;
            4) run_tty "Trends" trends_show ;;
            5) touch "$WGP_LOG_FILE"; D --title " wifiguard.log (live — Exit to close) " --tailbox "$WGP_LOG_FILE" 22 100 ;;
            6) scheduler_dialog ;;
            7) D --yesno "\nDelete reports older than 30 days?" 7 50 && show_cmd "Cleanup" reports_purge 30 ;;
        esac
    done
}

# ── ★ AI assistant ───────────────────────────────────────────────────────────
ai_menu() {
    local c v
    while true; do
        c=$(D --title " ✦ AI Assistant " --menu "\nGuard explains problems and fixes them — you approve every change." 17 72 6 \
            1 "✚ AI Diagnose   (find the root cause + propose fixes)" \
            2 "◈ Ask Guard     (chat: explain, discuss, fix)" \
            3 "⚿ Set API key  [$AGENT_PROVIDER]" \
            6 "◎ Provider (gemini · huggingface · groq · ollama)" \
            4 "◷ Speed vs depth  [$AGENT_EFFORT]" \
            5 "⊙ Share identifiers [$( ((AGENT_SHARE_IDENTIFIERS)) && echo on || echo off)]") || return
        case "$c" in
            1) run_tty "AI Diagnose" ai_diagnose ;;
            2) run_tty "Ask Guard" agent_chat ;;
            3) v=$(D --inputbox "\nPaste your API key (Gemini free key works).\nSaved to ~/.config/wifiguard/agent.$AGENT_PROVIDER.key (mode 600):" 11 72) && [[ -n "$v" ]] \
                   && agent_save_key "$v" && D --msgbox "\nSaved." 6 30 ;;
            4) v=$(D --radiolist "\nlow = fastest answers, high = most thorough:" 12 56 3 \
                    low "Fast (default)" "$([[ $AGENT_EFFORT == low ]] && echo on || echo off)" \
                    medium "Balanced" "$([[ $AGENT_EFFORT == medium ]] && echo on || echo off)" \
                    high "Thorough" "$([[ $AGENT_EFFORT == high ]] && echo on || echo off)") && save_setting AGENT_EFFORT "$v" ;;
            6) v=$(D --radiolist "\nFree providers (each needs its own free key; ollama needs none):" 15 66 5 \
                    gemini "Google Gemini free tier" "$([[ $AGENT_PROVIDER == gemini ]] && echo on || echo off)" \
                    huggingface "Hugging Face (free credits)" "$([[ $AGENT_PROVIDER == huggingface ]] && echo on || echo off)" \
                    groq "Groq free tier (very fast)" "$([[ $AGENT_PROVIDER == groq ]] && echo on || echo off)" \
                    openrouter "OpenRouter :free models" "$([[ $AGENT_PROVIDER == openrouter ]] && echo on || echo off)" \
                    ollama "Ollama (local, no key)" "$([[ $AGENT_PROVIDER == ollama ]] && echo on || echo off)") \
                   && save_setting AGENT_PROVIDER "$v" && AGENT_MODEL="" && AGENT_DEEP_MODEL="" ;;
            5) if ((AGENT_SHARE_IDENTIFIERS)); then save_setting AGENT_SHARE_IDENTIFIERS 0; else save_setting AGENT_SHARE_IDENTIFIERS 1; fi ;;
        esac
    done
}

# ── ★ Showcase & labs (modules 07-10 run as their own processes) ────────────
xrun() { bash "$WGP_MODULES/$1" "${@:2}"; }

web_menu() {
    local c
    while true; do
        c=$(D --title " ⌂ Phone Dashboard " --menu "\nA live page on your home network — scan the QR code with your phone." 14 72 4 \
            1 "▶ Start (shows link + QR code)" 2 "■ Stop (link stops working)" 3 "▤ Status") || return
        case "$c" in
            1) run_tty "Phone Dashboard" xrun 10-webdash/webdash.sh start ;;
            2) show_cmd "Phone Dashboard" xrun 10-webdash/webdash.sh stop ;;
            3) show_cmd "Phone Dashboard" xrun 10-webdash/webdash.sh status ;;
        esac
    done
}

labs_menu() {
    local c h
    while true; do
        c=$(D --title " ✧ Showcase & Labs " --menu "\nVisual tools, Wi-Fi power tools and speed labs:" 22 74 12 \
            1  "◉ LAN radar           (live devices as blips — q to quit)" \
            2  "◉ LAN radar demo      (fake devices, for presentations)" \
            3  "⇢ Traceroute visualizer (where does it get slow?)" \
            4  "☀ Network weather     (quality forecast)" \
            5  "▥ Wi-Fi spectrum      (best channel for your router)" \
            6  "▦ Signal heatmap walk (find dead zones)" \
            7  "▣ Share Wi-Fi QR code (for guests)" \
            8  "⧗ Bufferbloat grade   (lag under load + what you can do)" \
            9  "⚑ DNS race            (fastest DNS server)" \
            10 "⌂ Phone dashboard     (live page on your phone)") || return
        case "$c" in
            1)  run_tty "LAN Radar" xrun 07-visuals/radar.sh ;;
            2)  run_tty "LAN Radar (demo)" xrun 07-visuals/radar.sh --demo ;;
            3)  h=$(D --inputbox "\nHost to trace:" 9 50 "${PING_TARGETS%% *}") && run_tty "Traceroute" xrun 07-visuals/traceviz.sh "$h" ;;
            4)  run_tty "Network Weather" xrun 07-visuals/weather.sh ;;
            5)  run_tty "Wi-Fi Spectrum" xrun 08-wifitools/spectrum.sh ;;
            6)  run_tty "Signal Heatmap" xrun 08-wifitools/heatmap.sh ;;
            7)  run_tty "Share Wi-Fi" xrun 08-wifitools/qr_share.sh ;;
            8)  run_tty "Bufferbloat" xrun 09-speedlab/bufferbloat.sh ;;
            9)  run_tty "DNS Race" xrun 09-speedlab/dns_race.sh ;;
            10) web_menu ;;
        esac
    done
}

# ── Settings ────────────────────────────────────────────────────────────────
save_setting() {   # save_setting KEY VALUE → user config file
    mkdir -p "$(dirname "$WGP_CONFIG_USER")"
    touch "$WGP_CONFIG_USER"
    sed -i "/^$1=/d" "$WGP_CONFIG_USER"
    echo "$1=\"$2\"" >> "$WGP_CONFIG_USER"
    printf -v "$1" '%s' "$2"
    log_info settings "$1 set to '$2'"
}

settings_menu() {
    local c v
    while true; do
        c=$(D --title " ☰ Settings " --menu "\nSaved to $WGP_CONFIG_USER" 17 70 6 \
            1 "◐ Theme              [$THEME]" \
            2 "▥ Monthly data cap   [${DATA_CAP_GB} GB]" \
            3 "◎ Ping targets       [$PING_TARGETS]" \
            4 "◷ Dashboard refresh  [${DASHBOARD_REFRESH}s]" \
            5 "♪ Notifications      [$( ((NOTIFY)) && echo on || echo off)]") || return
        case "$c" in
            1) v=$(D --title " Theme " --radiolist "\nPick a color theme:" 14 50 4 \
                    cyber  "Cyber — cyan & magenta" "$([[ $THEME == cyber ]] && echo on || echo off)" \
                    ocean  "Ocean — calm blues"     "$([[ $THEME == ocean ]] && echo on || echo off)" \
                    matrix "Matrix — green on black" "$([[ $THEME == matrix ]] && echo on || echo off)" \
                    sunset "Sunset — warm red/yellow" "$([[ $THEME == sunset ]] && echo on || echo off)") \
                    && save_setting THEME "$v" && apply_theme ;;
            2) v=$(D --inputbox "\nMonthly data cap in GB (0 = disabled):" 9 50 "$DATA_CAP_GB") && \
                    { is_number "$v" && save_setting DATA_CAP_GB "${v%.*}" || D --msgbox "\nPlease enter a number." 7 40; } ;;
            3) v=$(D --inputbox "\nSpace-separated hosts to ping:" 9 60 "$PING_TARGETS") && [[ -n "$v" ]] && save_setting PING_TARGETS "$v" ;;
            4) v=$(D --inputbox "\nRefresh interval in seconds (1-10):" 9 50 "$DASHBOARD_REFRESH") && \
                    { [[ "$v" =~ ^([1-9]|10)$ ]] && save_setting DASHBOARD_REFRESH "$v" || D --msgbox "\nUse 1 to 10." 7 40; } ;;
            5) if ((NOTIFY)); then save_setting NOTIFY 0; else save_setting NOTIFY 1; fi ;;
        esac
    done
}

about_box() {
    D --title " About $WGP_NAME " --msgbox "\n\
\Zb\Z6WiFi Guard Pro v$WGP_VERSION\Zn — advanced network monitoring in pure Bash\n\n\
AASTMT • College of Engineering & Technology • Computer Engineering\n\
Operating Systems course project — Idea 1\n\n\
\ZbTeam modules\Zn\n\
  Member 1  Internet connection monitoring  (01-connectivity)\n\
  Member 2  Network information             (02-netinfo)\n\
  Member 3  Network usage monitoring        (03-usage)\n\
  Member 4  Interface development           (04-interface)\n\
  Member 5  Reporting & documentation       (05-reporting)\n\n\
Built with: bash · ping · ip · ss · vnStat · dialog · curl · cron" 21 76
}

splash() {
    local i
    {
        for i in 0 15 30 45 60 75 90 100; do
            echo "$i"; echo XXX; echo "$i"
            case $i in
                0) echo "\nLoading modules…" ;; 30) echo "\nDetecting interfaces…" ;;
                60) echo "\nProbing the internet…" ;; 90) echo "\nAlmost ready…" ;; *) echo "\nInitialising…" ;;
            esac
            echo XXX; sleep 0.12
        done
    } | dialog --colors --backtitle "$WGP_NAME v$WGP_VERSION" --title " ◉ WiFi Guard Pro " --gauge "" 8 60 0
}

# ── Plain-text fallback (no dialog installed) ──────────────────────────────
text_menu() {
    msg_warn "dialog is not installed — using the text menu (sudo apt install dialog for the full UI)"
    local opts=("Live dashboard" "Connection check" "Network Doctor" "Network info" "Usage" "Generate report" "Quit")
    PS3=$'\n'"${C_CYAN}wifiguard>${C_RESET} "
    while true; do
        wgp_banner
        select o in "${opts[@]}"; do
            case "$REPLY" in
                1) bash "$MENU_DIR/dashboard.sh" ;;
                2) connectivity_show ;;
                3) doctor_show ;;
                4) netinfo_show ;;
                5) usage_show ;;
                6) msg_ok "Saved: $(generate_report)" ;;
                7) exit 0 ;;
                *) msg_err "Invalid choice" ;;
            esac
            break
        done
        read -rsn1 -p "Press any key…"; clear
    done
}

# ── Advanced tools (discovered from WGP-FEATURE headers) ───────────────────
features_menu() {
    local -a items=() scripts=(); local title path n=0 c
    while IFS='|' read -r _ title path; do
        ((n++)); items+=("$n" "$title"); scripts[n]="$path"
    done < <(wgp_features)
    ((n == 0)) && { D --msgbox "\nNo advanced tools installed yet." 7 46; return; }
    while true; do
        c=$(D --title " ★ Advanced Tools " --menu "\nChoose a tool:" 17 66 8 "${items[@]}") || return
        run_tty "Advanced tool" bash "${scripts[c]}"
    done
}

main_menu() {
    has_cmd dialog || { text_menu; return; }
    apply_theme
    splash
    log_info menu "Interactive menu opened"
    local c
    while true; do
        BT=$(backtitle)
        c=$(D --title " ◉ WiFi Guard Pro — Main Menu " --cancel-label "Exit" \
            --item-help --menu "\n\Zb\Z6Welcome!\Zn Monitor, diagnose and report on your network.\n" 25 70 14 \
            G "◈ Graphical Interface (browser)"      "★ Opens a modern dashboard with diagnosis in your web browser — no terminal" \
            0 "◈ Command Center (new)"              "★ Full-screen live control room for every tool — press q to return" \
            1 "▣ Live Dashboard (real-time)"        "Full-screen live graphs — press q to return" \
            2 "◎ Internet Connection"                "Member 1: ping, DNS, HTTP, doctor, speed test, outages" \
            3 "⇄ Network Information"                "Member 2: IP, interfaces, Wi-Fi, public IP, LAN scan" \
            4 "▤ Network Usage"                      "Member 3: data sent/received, live bandwidth, vnStat, data cap" \
            5 "✎ Reports & Logs"                     "Member 5: TXT reports, history, trends, scheduler" \
            6 "✦ AI Assistant"                       "★ Diagnose with AI, chat with Guard, fix with your approval" \
            7 "✧ Showcase & Labs"                    "★ Radar, traceroute, spectrum, heatmap, QR, bufferbloat, DNS race, phone dashboard" \
            8 "★ Advanced Tools"                     "Extra features added by each team member" \
            9 "☰ Settings"                           "Theme, data cap, ping targets, refresh rate" \
           10 "◆ About"                              "Project & team information") || {
                D --yesno "\nExit WiFi Guard Pro?" 7 40 && break || continue; }
        case "$c" in
            G) clear; bash "$MENU_DIR/../11-gui/gui.sh"; read -rsn1 -p "Press any key to return…" ;;
            0) clear; bash "$MENU_DIR/command_center.sh" ;;
            1) clear; bash "$MENU_DIR/dashboard.sh" ;;
            2) connection_menu ;;
            3) netinfo_menu ;;
            4) usage_menu ;;
            5) reports_menu ;;
            6) ai_menu ;;
            7) labs_menu ;;
            8) features_menu ;;
            9) settings_menu ;;
            10) about_box ;;
        esac
    done
    log_info menu "Interactive menu closed"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main_menu; fi
