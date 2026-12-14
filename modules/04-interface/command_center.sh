#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 4 : ★ Command Center
#  modules/04-interface/command_center.sh
#
#  A full-screen, keyboard-driven control room for every WiFi Guard feature:
#    • animated gradient logo, big clock and a boot sequence that checks the
#      real dependencies (ping, ip, dialog, vnstat, curl, nmcli, jq)
#    • live overview: EKG "pulse" of the connection, big quality score,
#      mirrored braille traffic graph (↓ up / ↑ down), latency graph colored
#      by your own warn/bad thresholds, network and health cards
#    • sidebar with every tool grouped by category; any script with a
#      "# WGP-FEATURE:" header appears automatically
#    • command palette with live search (/), toasts, 4 color themes (t)
#    • truecolor when the terminal supports it, 256-color fallback otherwise
#  Keys: ↑↓ move  ←→ Tab focus  ⏎ run  / search  1-8 jump  t theme  ? help  q quit
#
#  Usage:  bash command_center.sh [--no-intro]
# =============================================================================
CC_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/ui_kit.sh
source "$CC_SELF_DIR/../../lib/ui_kit.sh"
# shellcheck source=/dev/null
for f in "$WGP_MODULES"/01-connectivity/{connectivity,outage_watch}.sh \
         "$WGP_MODULES"/02-netinfo/{netinfo,wifi,public_ip}.sh \
         "$WGP_MODULES"/03-usage/{usage,quota}.sh \
         "$WGP_MODULES"/07-visuals/weather.sh; do source "$f"; done
unset f

# =============================================================================
#  Pure helpers (no terminal needed — covered by tests/test_command_center.sh)
# =============================================================================
printf -v CC_SP '%*s' 400 ''
CC_BL=(1 2 4 64)        # braille bits, left dot column, rows top→bottom
CC_BRB=(8 16 32 128)    # braille bits, right dot column
CC_BR=()
cc_init_braille() {
    local i hex
    for ((i = 0; i < 256; i++)); do
        printf -v hex '%04x' $((0x2800 + i))
        printf -v "CC_BR[$i]" "\\u$hex"
    done
}
cc_init_braille

# cc_hsv H S V → REPLY="r g b"   (H 0-359, S and V 0-100, integer math only)
cc_hsv() {
    local h=$((($1 % 360 + 360) % 360)) s=$2 v=$3 c x m r g b d
    c=$((v * s * 255 / 10000))
    d=$((h * 1000 / 60 % 2000 - 1000)); ((d < 0)) && d=$((-d))
    x=$((c * (1000 - d) / 1000))
    m=$((v * 255 / 100 - c))
    case $((h / 60)) in
        0) r=$c g=$x b=0 ;;  1) r=$x g=$c b=0 ;;  2) r=0 g=$c b=$x ;;
        3) r=0 g=$x b=$c ;;  4) r=$x g=0 b=$c ;;  *) r=$c g=0 b=$x ;;
    esac
    REPLY="$((r + m)) $((g + m)) $((b + m))"
}

# cc_rgb256 R G B → REPLY = nearest xterm-256 cube index
cc_rgb256() { REPLY=$((16 + 36 * (($1 * 5 + 127) / 255) + 6 * (($2 * 5 + 127) / 255) + ($3 * 5 + 127) / 255)); }

CC_TRUECOLOR=0
[[ "${COLORTERM:-}" == *truecolor* || "${COLORTERM:-}" == *24bit* || -n "${WT_SESSION:-}" ]] && CC_TRUECOLOR=1

# cc_fg R G B / cc_bg R G B → REPLY = escape sequence
cc_fg() { if ((CC_TRUECOLOR)); then REPLY=$'\e[38;2;'"$1;$2;$3m"; else cc_rgb256 "$1" "$2" "$3"; REPLY=$'\e[38;5;'"${REPLY}m"; fi; }
cc_bg() { if ((CC_TRUECOLOR)); then REPLY=$'\e[48;2;'"$1;$2;$3m"; else cc_rgb256 "$1" "$2" "$3"; REPLY=$'\e[48;5;'"${REPLY}m"; fi; }

# cc_graph_area OUT W H MAX DIR v1 v2 …
#   Braille area chart: W cells wide, H rows high (2×4 dots per cell → 2W
#   samples, 4H levels). DIR=up grows from the bottom, DIR=down from the top.
#   Fewer than 2W values are right-aligned (newest sample on the right).
cc_graph_area() {
    local -n _ga=$1
    local W=$2 H=$3 max=$4 dir=$5; shift 5
    local -a v=("$@") hts=()
    local n=${#v[@]} total=$((W * 2)) dots=$((H * 4)) i j x h off
    off=$((total - n)); ((max <= 0)) && max=1
    for ((i = 0; i < total; i++)); do
        j=$((i - off)); h=0
        if ((j >= 0 && j < n)); then
            x=${v[j]%.*}; [[ "$x" =~ ^[0-9]+$ ]] || x=0
            h=$(((x * dots + max / 2) / max)); ((x > 0 && h == 0)) && h=1; ((h > dots)) && h=$dots
        fi
        hts[i]=$h
    done
    _ga=()
    local r c k bits lvl hl hr line
    for ((r = 0; r < H; r++)); do
        line=""
        for ((c = 0; c < W; c++)); do
            hl=${hts[2 * c]} hr=${hts[2 * c + 1]} bits=0
            if ((hl || hr)); then
                for ((k = 0; k < 4; k++)); do
                    if [[ $dir == up ]]; then lvl=$(((H - 1 - r) * 4 + 3 - k)); else lvl=$((r * 4 + k)); fi
                    ((lvl < hl)) && bits=$((bits | CC_BL[k]))
                    ((lvl < hr)) && bits=$((bits | CC_BRB[k]))
                done
            fi
            line+=${CC_BR[bits]}
        done
        _ga+=("$line")
    done
}

# cc_graph_line OUT W H y1 y2 …   (each y = dot level from the bottom, 0..4H-1)
#   Continuous braille line: vertical gaps between neighbours are filled in.
cc_graph_line() {
    local -n _gl=$1
    local W=$2 H=$3; shift 3
    local -a v=("$@") lo=() hi=()
    local n=${#v[@]} total=$((W * 2)) top=$((H * 4 - 1)) i j y p off
    off=$((total - n))
    for ((i = 0; i < total; i++)); do
        j=$((i - off))
        if ((j < 0)); then lo[i]=-1; hi[i]=-1; continue; fi
        y=${v[j]}; ((y < 0)) && y=0; ((y > top)) && y=$top
        p=$y; ((j > 0)) && p=${v[j - 1]}; ((p < 0)) && p=0; ((p > top)) && p=$top
        if ((p < y)); then lo[i]=$((p + 1)) hi[i]=$y; ((lo[i] > hi[i])) && lo[i]=$y
        elif ((p > y)); then lo[i]=$y hi[i]=$((p - 1)); ((hi[i] < lo[i])) && hi[i]=$y
        else lo[i]=$y hi[i]=$y; fi
    done
    _gl=()
    local r c k bits lvl a b line
    for ((r = 0; r < H; r++)); do
        line=""
        for ((c = 0; c < W; c++)); do
            a=$((2 * c)) b=$((2 * c + 1)) bits=0
            for ((k = 0; k < 4; k++)); do
                lvl=$(((H - 1 - r) * 4 + 3 - k))
                ((lvl >= lo[a] && lvl <= hi[a] && lo[a] >= 0)) && bits=$((bits | CC_BL[k]))
                ((lvl >= lo[b] && lvl <= hi[b] && lo[b] >= 0)) && bits=$((bits | CC_BRB[k]))
            done
            line+=${CC_BR[bits]}
        done
        _gl+=("$line")
    done
}

# 3-row block font for big numbers and the clock
declare -A CC_FONT=(
    [0]="█▀█|█ █|▀▀▀" [1]="▀█ | █ |▀▀▀" [2]="▀▀█|█▀▀|▀▀▀" [3]="▀▀█| ▀█|▀▀▀"
    [4]="█ █|▀▀█|  ▀" [5]="█▀▀|▀▀█|▀▀▀" [6]="█▀▀|█▀█|▀▀▀" [7]="▀▀█|  █|  ▀"
    [8]="█▀█|█▀█|▀▀▀" [9]="█▀█|▀▀█|▀▀▀" [-]="   |▀▀▀|   " [:]=" |▀|▀" [" "]=" | | "
)
# cc_bigtext OUT TEXT [double]  → 3 lines; double=1 doubles every column
cc_bigtext() {
    local -n _bt=$1
    local text=$2 dbl=${3:-0} i ch g r row piece k
    _bt=("" "" "")
    for ((i = 0; i < ${#text}; i++)); do
        ch=${text:i:1}; g=${CC_FONT[$ch]:-${CC_FONT[" "]}}
        IFS='|' read -r -a row <<<"$g"
        for r in 0 1 2; do
            piece=${row[r]}
            if ((dbl)); then
                local out=""
                for ((k = 0; k < ${#piece}; k++)); do out+="${piece:k:1}${piece:k:1}"; done
                piece=$out
            fi
            ((i > 0)) && _bt[r]+=" "
            _bt[r]+=$piece
        done
    done
}

# cc_rate BYTES_PER_SEC → REPLY = short bit rate, pure bash ("9.6M", "253K", "80")
cc_rate() {
    local b=$(( ${1:-0} * 8 ))
    if   ((b >= 1000000000)); then REPLY="$((b / 1000000000)).$((b % 1000000000 / 100000000))G"
    elif ((b >= 1000000));    then REPLY="$((b / 1000000)).$((b % 1000000 / 100000))M"
    elif ((b >= 1000));       then REPLY="$((b / 1000))K"
    else REPLY="$b"; fi
}

# cc_ell TEXT WIDTH → REPLY = TEXT, cut with "…" when longer than WIDTH
cc_ell() { if ((${#1} > $2)); then REPLY="${1:0:$2-1}…"; else REPLY=$1; fi; }

# cc_wrap TEXT WIDTH → word-wrapped lines in CC_WRAP
cc_wrap() {
    local text=$1 w=$2 word line=""
    CC_WRAP=()
    for word in $text; do
        if ((${#line} + ${#word} + 1 > w)) && [[ -n "$line" ]]; then CC_WRAP+=("$line"); line=""; fi
        line+="${line:+ }$word"
    done
    [[ -n "$line" ]] && CC_WRAP+=("$line")
    return 0
}

# ---------------------------------------------------------------------------
#  Tool catalog:  category|wifiguard args|title|description|script
#  "{?Label}" in the args asks the user for a value before launching.
# ---------------------------------------------------------------------------
CC_CATS=(overview conn net usage reports ai labs classic)
declare -A CC_CAT_NAME=([overview]="Overview" [conn]="Connection" [net]="Network" [usage]="Usage"
    [reports]="Reports" [ai]="AI Assistant" [labs]="Showcase Labs" [classic]="Classic UI")
declare -A CC_CAT_ICON=([overview]="◉" [conn]="◎" [net]="◈" [usage]="▤" [reports]="▦" [ai]="✦" [labs]="✧" [classic]="☰")

cc_builtin_catalog() {
    cat <<'EOF'
conn|--check|Full connection check|Pings several targets, then checks DNS, HTTP and captive portals and grades the link 0-100 (A+ to F).|01-connectivity/connectivity.sh
conn|--quick|Quick online check|One ping: are we connected right now, and how fast is the reply?|01-connectivity/connectivity.sh
conn|--doctor|Network Doctor|Walks the whole chain (cable/Wi-Fi, IP, gateway, DNS, internet) and tells you what is wrong and how to fix it.|01-connectivity/diagnose.sh
conn|--speed|Speed test|Measures real download and upload throughput against Cloudflare's speed servers.|01-connectivity/speedtest.sh
conn|--watch status|Outage watcher: status|Shows whether the background watcher runs, how many outages it caught and your uptime.|01-connectivity/outage_watch.sh
conn|--watch start|Outage watcher: start|Starts the background daemon that detects drops and sends desktop alerts.|01-connectivity/outage_watch.sh
conn|--watch stop|Outage watcher: stop|Stops the background outage watcher.|01-connectivity/outage_watch.sh
conn|--watch live|Outage watcher: live view|Follows the watcher live as it probes your connection.|01-connectivity/outage_watch.sh
net|--info|Network information|IP addresses, interfaces and their state, MAC, MTU, gateway, DNS, Wi-Fi details and your public IP.|02-netinfo/netinfo.sh
net|--lan|LAN device scan|Discovers every device on your local network and flags new ones you have not seen before.|02-netinfo/lan_scan.sh
usage|--usage|Data usage|Data sent and received per interface since boot, plus your monthly data-cap progress.|03-usage/usage.sh
usage|--bandwidth 30|Live bandwidth (30 s)|Live download/upload rates with scrolling sparklines.|03-usage/bandwidth.sh
usage|--vnstat|vnStat history|Daily and monthly traffic history collected by vnStat.|03-usage/vnstat_stats.sh
reports|--report|Generate TXT report|Runs every check and saves a timestamped TXT report in the reports folder.|05-reporting/report.sh
reports|--history|History & trends|Every recorded sample as a table, with trend sparklines.|05-reporting/history.sh
reports|--log 40|Activity log|The last 40 lines of the activity log (every operation with its date and time).|05-reporting/logger.sh
reports|--schedule list|Scheduled jobs|Lists the cron jobs WiFi Guard created (samples, reports, watcher).|05-reporting/scheduler.sh
ai|--ai-diagnose|AI diagnosis|Guard collects a network snapshot, explains the problem in plain words and proposes fixes you approve.|06-agent/diag_agent.sh
ai|--ask|Chat with Guard|Ask the AI network assistant anything about your connection.|06-agent/chat_agent.sh
ai|--agent-key|Set AI API key|Saves the API key for the configured AI provider.|06-agent/llm.sh
labs|--radar|LAN radar|Animated radar sweep that plots every device on your network.|07-visuals/radar.sh
labs|--radar --demo|LAN radar (demo)|The radar with simulated devices, for presentations.|07-visuals/radar.sh
labs|--trace {?Host (empty = default)}|Traceroute visualizer|Draws every hop to a host with its latency and where the big jumps happen.|07-visuals/traceviz.sh
labs|--weather|Network weather|Your connection quality as a weather forecast, with trend.|07-visuals/weather.sh
labs|--spectrum|Wi-Fi channel advisor|Scores every channel by congestion and recommends the best one.|08-wifitools/spectrum.sh
labs|--spectrum --live|Wi-Fi spectrum (live)|The channel spectrum, refreshed live.|08-wifitools/spectrum.sh
labs|--heatmap|Wi-Fi signal heatmap|Walk around, name each spot, get a ranked signal map with dead zones.|08-wifitools/heatmap.sh
labs|--qr|Wi-Fi QR for guests|Prints a QR code guests can scan to join your Wi-Fi.|08-wifitools/qr_share.sh
labs|--bloat|Bufferbloat grade|Measures how much latency grows while the link is busy, graded A to F.|09-speedlab/bufferbloat.sh
labs|--dns-race|DNS race|Races public DNS resolvers and crowns the fastest for you.|09-speedlab/dns_race.sh
labs|--web start|Phone dashboard: start|Serves a live status page on your LAN; scan the QR code with your phone.|10-webdash/webdash.sh
labs|--web status|Phone dashboard: status|Shows the phone dashboard URL and whether it runs.|10-webdash/webdash.sh
labs|--web stop|Phone dashboard: stop|Stops the phone dashboard server.|10-webdash/webdash.sh
classic|--gui|Graphical interface (browser)|Opens the modern web interface: live health, one-click diagnosis with plain-language fixes, every tool as a button, saved reports.|11-gui/gui.sh
classic|--menu|Dialog menu|The classic themed Dialog interface.|04-interface/menu.sh
classic|--dashboard|Classic live dashboard|The original htop-style live dashboard.|04-interface/dashboard.sh
EOF
}

# cc_tool_needs ARGS → the external commands a tool needs ("jq", "arping dig", …)
cc_tool_needs() {
    case "${1%% *}" in
        --ai-diagnose|--ai|--ask|-a) echo jq ;;
        --ipconflict|--arpguard)     echo arping ;;
        --vnstat)                    echo vnstat ;;
        --trace)                     echo traceroute ;;
        --qr)                        echo qrencode ;;
        --dns-race|--dnsbench)       echo dig ;;
        --speed|--bloat|--bufferbloat) echo curl ;;
        --web)                       echo python3 ;;
        --apps)                      echo ss ;;
        --menu)                      echo dialog ;;
    esac
}
# cc_missing ARGS → the needed commands that are NOT installed (empty = all fine)
cc_missing() {
    local c out=""
    for c in $(cc_tool_needs "$1"); do has_cmd "$c" || out+="${out:+ }$c"; done
    printf '%s' "$out"
}
# cc_install_hint CMDS → "sudo apt install jq iputils-arping"
cc_install_hint() {
    local c pk=""
    for c in $1; do
        case "$c" in arping) c=iputils-arping ;; dig) c=dnsutils ;; ss) c=iproute2 ;; esac
        pk+="${pk:+ }$c"
    done
    printf 'sudo apt install %s' "$pk"
}

# cc_feature_category MODULE_DIR → category for a WGP-FEATURE script
cc_feature_category() {
    case "$1" in
        01-*) echo conn ;; 02-*) echo net ;; 03-*) echo usage ;; 04-*) echo classic ;;
        05-*) echo reports ;; 06-*) echo ai ;; *) echo labs ;;
    esac
}

# cc_catalog → builtin entries + every WGP-FEATURE script (flags not already listed)
cc_catalog() {
    local cat args title desc script flag rel seen=" "
    while IFS='|' read -r cat args title desc script; do
        seen+="${args%% *} "
        printf '%s|%s|%s|%s|%s|%s\n' "$cat" "$args" "$title" "$desc" "$script" "$(cc_tool_needs "$args")"
    done < <(cc_builtin_catalog)
    while IFS='|' read -r flag title script; do
        [[ "$seen" == *" $flag "* ]] && continue
        rel=${script#"$WGP_MODULES"/}
        printf '%s|%s|%s|%s|%s|%s\n' "$(cc_feature_category "${rel%%/*}")" "$flag" "$title" "★ Extra feature: $title." "$rel" "$(cc_tool_needs "$flag")"
    done < <(wgp_features)
}

# cc_match QUERY TEXT → 0 when every word of QUERY occurs in TEXT (case-insensitive)
cc_match() {
    local q=${1,,} t=${2,,} w
    for w in $q; do [[ "$t" == *"$w"* ]] || return 1; done
    return 0
}

# cc_script_doc SCRIPT → first comment block of a module (skips shebang/rules)
cc_script_doc() {
    local line n=0
    [[ -r "$1" ]] || return 0
    while IFS= read -r line; do
        [[ "$line" == '#!'* || "$line" == *'===='* ]] && continue
        [[ "$line" != '#'* ]] && break
        [[ "$line" == *WGP-FEATURE* || "$line" == *shellcheck* ]] && continue
        line=${line#\#}; line=${line# }; line=${line# }
        [[ -z "${line// /}" ]] && { ((n)) && echo; continue; }
        printf '%s\n' "$line"; ((++n >= 12)) && break
    done < "$1"
}

# Nothing below runs when the file is sourced by the tests
if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then return 0 2>/dev/null; fi

# =============================================================================
#  Palette & themes
# =============================================================================
cc_fg 205 214 244; CC_TXT=$REPLY
cc_fg 120 130 165; CC_DIM=$REPLY
cc_fg 58 66 96;    CC_FAINT=$REPLY
cc_fg 80 250 150;  CC_OK=$REPLY
cc_fg 255 200 90;  CC_WARN=$REPLY
cc_fg 255 85 115;  CC_BAD=$REPLY
cc_fg 255 255 255; CC_WHITE=$REPLY
cc_fg 12 14 22;    CC_INK=$REPLY
CC_BGRGB="11 13 22"
# shellcheck disable=SC2086
cc_bg $CC_BGRGB;   CC_BG=$REPLY
cc_bg 80 250 150;  CC_BG_OK=$REPLY
cc_bg 255 200 90;  CC_BG_WARN=$REPLY
cc_bg 255 85 115;  CC_BG_BAD=$REPLY
cc_bg 30 35 54;    CC_BG_PANEL=$REPLY
[[ -n "${WGP_CC_TRANSPARENT:-}" ]] && CC_BG=$'\e[49m' && CC_BG_PANEL=$'\e[49m'
CC_R=$'\e[0m'"$CC_BG$CC_TXT"
CC_HOST=$(hostname 2>/dev/null || uname -n)
CC_B=$'\e[1m'

CC_THEMES=(neon matrix sunset ocean)
declare -A CC_THEME_HUE=([neon]="185 120" [matrix]="80 75" [sunset]="335 75" [ocean]="160 75")
CC_THEME_I=0
cc_theme_apply() {
    local name=${CC_THEMES[CC_THEME_I]} h0 span i
    read -r h0 span <<<"${CC_THEME_HUE[$name]}"
    CC_GRAD=(); CC_GRADBG=()
    for ((i = 0; i < 32; i++)); do
        # shellcheck disable=SC2086
        cc_hsv $((h0 + span * i / 31)) 75 100; local rgb=$REPLY
        # shellcheck disable=SC2086
        cc_fg $rgb; CC_GRAD[i]=$REPLY
        # shellcheck disable=SC2086
        cc_bg $rgb; CC_GRADBG[i]=$REPLY
    done
    CC_ACC=${CC_GRAD[0]} CC_ACC2=${CC_GRAD[31]} CC_ACCBG=${CC_GRADBG[0]}
    CC_THEME=$name; CC_DIRTY=1; CC_GRAPH_STALE=1
}

# =============================================================================
#  Frame-buffer drawing primitives
# =============================================================================
F=""
at() { F+=$'\e['"$1;$2H"; }
# Line builder: lstart MAXW; lseg COLOR TEXT…; lend  → $L exactly MAXW wide
lstart() { L=""; LL=0; LMAX=$1; }
lseg() {
    local t=$2 room=$((LMAX - LL))
    ((room <= 0)) && return 0
    ((${#t} > room)) && t=${t:0:room}
    L+="$1$t"; LL=$((LL + ${#t}))
}
lend() { ((LL < LMAX)) && L+="$CC_R${CC_SP:0:LMAX-LL}"; L+=$CC_R; }
lright() {   # lright COLOR TEXT → right-align TEXT in what is left of the line
    local t=$2 room=$((LMAX - LL))
    ((${#t} >= room)) && { lseg "$1" "$t"; return; }
    L+="${CC_SP:0:room-${#t}}$1$t"; LL=$LMAX
}

# box ROW COL W H TITLE FOCUSED [RIGHT_TEXT]
box() {
    local r=$1 c=$2 w=$3 h=$4 title=$5 foc=$6 right=${7:-} bc i line
    bc=$CC_FAINT; ((foc)) && bc=$CC_ACC
    local fill=$((w - 2 - ${#title} - 4)) rt=""
    [[ -n "$right" ]] && { rt=" $right "; fill=$((fill - ${#rt})); }
    ((fill < 0)) && [[ -n "$rt" ]] && { fill=$((fill + ${#rt})); rt=""; }
    ((fill < 0)) && { title=${title:0:w-8}; fill=0; }
    printf -v line '%*s' "$fill" ''; line=${line// /─}
    at "$r" "$c"
    if ((foc)); then F+="$bc╭─$CC_ACCBG$CC_INK$CC_B $title $CC_R$bc$line$CC_DIM$rt$bc─╮"
    else F+="$bc╭─$CC_B$CC_TXT $title $CC_R$bc$line$CC_DIM$rt$bc─╮"; fi
    for ((i = 1; i < h - 1; i++)); do
        at $((r + i)) "$c"; F+="$bc│"; at $((r + i)) $((c + w - 1)); F+="$bc│"
    done
    printf -v line '%*s' $((w - 2)) ''; line=${line// /─}
    at $((r + h - 1)) "$c"; F+="$bc╰$line╯$CC_R"
}
# put ROW COL → writes the current $L there
put() { at "$1" "$2"; F+=$L; }
blank() { lstart "$3"; lend; put "$1" "$2"; }

pill() {   # pill BG TEXT  → appended to line builder (dark ink on color)
    local t=$2 room=$((LMAX - LL - 2))
    ((room <= 0)) && return 0
    ((${#t} > room)) && t=${t:0:room}
    L+="$1$CC_INK$CC_B $t $CC_R"; LL=$((LL + ${#t} + 2))
}

# Color for a 0-100 score (red → yellow → green)
score_color() {
    local s=${1:-0}
    if ((s >= 80)); then REPLY=$CC_OK; elif ((s >= 50)); then REPLY=$CC_WARN; else REPLY=$CC_BAD; fi
}

# =============================================================================
#  Background sampler (keeps the UI smooth: pings never block a frame)
# =============================================================================
CC_RUN=$(mktemp -d -t wgp-cc.XXXXXX)
cc_static_kv() {
    local ifc w
    ifc=$(default_iface)
    echo "ifc=$ifc"
    echo "ipv4=$(iface_ipv4 "$ifc" | awk '{print $1}')"
    echo "gw=$(default_gateway)"
    echo "state=$(list_interfaces | awk -v i="$ifc" '$1==i{print $2}')"
    echo "type=$(iface_type "$ifc")"
    w=$(wifi_kv 2>/dev/null)
    echo "ssid=$(awk -F= '$1=="ssid"{print $2}' <<<"$w")"
    echo "signal=$(awk -F= '$1=="signal"{print $2}' <<<"$w")"
    [[ -s "$PUBIP_CACHE" ]] && echo "pubip=$(json_field ip < "$PUBIP_CACHE")"
    quota_kv 2>/dev/null | sed 's/^/q_/'
    outage_stats 2>/dev/null | sed 's/^/o_/'
    if watch_running; then echo "watch=1"; else echo "watch=0"; fi
    echo "reports=$(find "$REPORT_DIR" -maxdepth 1 -name '*.txt' 2>/dev/null | wc -l)"
}
cc_sampler() {
    local parent=$1 seq=0 ifc rx tx out lat t
    trap 'exit 0' TERM INT
    while kill -0 "$parent" 2>/dev/null; do
        if ((seq % 10 == 0)); then
            { echo "seq=$seq"; cc_static_kv; } > "$CC_RUN/static.tmp" 2>/dev/null && mv -f "$CC_RUN/static.tmp" "$CC_RUN/static"
            ((seq % 60 == 0)) && ( public_ip_fetch >/dev/null 2>&1 & )
        fi
        ifc=$(default_iface)
        read -r rx tx <<<"$(iface_counters "$ifc")"
        t=$EPOCHREALTIME
        out=$(LC_ALL=C ping -n -c 1 -W 1 "${PING_TARGETS%% *}" 2>/dev/null)
        lat=-; [[ "$out" =~ time=([0-9.]+) ]] && lat=${BASH_REMATCH[1]}
        printf '%s %s %s %s %s\n' "$seq" "${t/[.,]/}" "${rx:-0}" "${tx:-0}" "$lat" > "$CC_RUN/fast.tmp" &&
            mv -f "$CC_RUN/fast.tmp" "$CC_RUN/fast"
        ((seq++))
        sleep 0.9
    done
}

# =============================================================================
#  Live state
# =============================================================================
HIST=120
declare -a H_RX=() H_TX=() H_LAT=() H_OK=() H_SCORE=() PULSE=() BEAT_Q=()
declare -A S=()
LAST_SEQ=-1 LAST_STATIC=-1 PREV_US=0 PREV_RX=0 PREV_TX=0 SES_RX=0 SES_TX=0
CUR_RX=0 CUR_TX=0 LAT="-" LOSS=0 JIT=0 SCORE=0 LMIN="-" LAVG="-" LMAX="-" ONLINE=-1 BEAT_FLASH=0
FRAME=0 CC_DIRTY=1 CC_GRAPH_STALE=1 TOAST="" TOAST_UNTIL=0 TOAST_COLOR=""

# tailv ARRAY N → TAILV = last N items (all of them when the array is shorter)
tailv() { local -n _t=$1; local n=${#_t[@]} k=$2; ((k > n)) && k=$n; ((k < 0)) && k=0; TAILV=("${_t[@]:n-k}"); }
push() { local -n _a=$1; _a+=("$2"); ((${#_a[@]} > HIST)) && _a=("${_a[@]:1}"); return 0; }

toast() { TOAST=$1; TOAST_COLOR=${2:-$CC_ACCBG}; TOAST_UNTIL=$((${EPOCHREALTIME%[.,]*} + ${3:-4})); }

cc_poll() {
    local seq us rx tx lat k v
    if [[ -r "$CC_RUN/static" ]]; then
        read -r k < "$CC_RUN/static"
        if [[ "$k" != "seq=$LAST_STATIC" ]]; then
            S=()
            while IFS='=' read -r k v; do [[ -n "$k" ]] && S[$k]=$v; done < "$CC_RUN/static"
            LAST_STATIC=${S[seq]}
        fi
    fi
    [[ -r "$CC_RUN/fast" ]] || return 0
    read -r seq us rx tx lat < "$CC_RUN/fast" || return 0
    [[ -z "$seq" || "$seq" == "$LAST_SEQ" ]] && return 0
    LAST_SEQ=$seq
    if ((PREV_US > 0)); then
        local dt=$(((us - PREV_US) / 1000)) drx=$((rx - PREV_RX)) dtx=$((tx - PREV_TX))
        ((dt <= 0)) && dt=1; ((drx < 0)) && drx=0; ((dtx < 0)) && dtx=0
        SES_RX=$((SES_RX + drx)) SES_TX=$((SES_TX + dtx))
        CUR_RX=$((drx * 1000 / dt)) CUR_TX=$((dtx * 1000 / dt))
        push H_RX "$CUR_RX"; push H_TX "$CUR_TX"
    fi
    PREV_US=$us PREV_RX=$rx PREV_TX=$tx
    LAT=$lat
    if [[ "$lat" == - ]]; then push H_LAT 0; push H_OK 0
    else
        local tenth=${lat%.*}; local frac=${lat#*.}; [[ "$lat" == *.* ]] || frac=0
        push H_LAT $((tenth * 10 + ${frac:0:1})); push H_OK 1
    fi
    cc_metrics
    push H_SCORE "$SCORE"
    GRADE=$(score_grade "$SCORE"); WLABEL=$(weather_label "$SCORE"); WTREND=""
    ((${#H_SCORE[@]} >= 4)) && { tailv H_SCORE 24; WTREND=$(weather_trend "${TAILV[@]}" 2>/dev/null); }
    tailv H_SCORE 22; SB_SPARK=$(sparkline "${TAILV[@]}")
    # queue a heartbeat on the EKG for every successful probe
    if [[ "$lat" != - ]]; then
        local a=$((SCORE * 9 / 100 + 3))
        BEAT_Q=(1 2 -2 "$a" $((-a * 6 / 10)) 0 1 2 1); BEAT_FLASH=4
    fi
    CC_GRAPH_STALE=1
}

cc_metrics() {
    local n=${#H_OK[@]} ok=0 v c=0 s=0 mn=0 mx=0 j=0 p=-1 d
    tailv H_OK 60; for v in "${TAILV[@]}"; do ((ok += v)); done
    ((n > 60)) && n=60
    LOSS=$((n ? (n - ok) * 100 / n : 0))
    tailv H_LAT 60; for v in "${TAILV[@]}"; do
        ((v <= 0)) && continue
        ((c == 0 || v < mn)) && mn=$v; ((v > mx)) && mx=$v
        s=$((s + v)); if ((p >= 0)); then d=$((v - p)); ((d < 0)) && d=$((-d)); j=$((j + d)); fi
        p=$v; c=$((c + 1))
    done
    if ((c)); then
        LMIN="$((mn / 10)).$((mn % 10))" LMAX="$((mx / 10)).$((mx % 10))"
        local avg=$((s / c)); LAVG="$((avg / 10)).$((avg % 10))"
        local jt=$((c > 1 ? j / (c - 1) : 0)); JIT="$((jt / 10)).$((jt % 10))"
        SCORE=$(quality_score "$LAVG" "$LOSS" "$JIT")
    else LMIN=- LAVG=- LMAX=- JIT=0 SCORE=0; fi
    if [[ "$LAT" == - ]]; then ONLINE=0; elif ((LOSS >= 50)); then ONLINE=2; else ONLINE=1; fi
}

# The EKG scrolls by wall-clock time (≈16 dots/s) so its speed does not depend
# on how fast frames render; each probe adds one heartbeat.
PULSE_MS=0
cc_tick_pulse() {
    local base=$1 v now=$((${EPOCHREALTIME/[.,]/} / 1000)) steps
    ((PULSE_MS == 0)) && PULSE_MS=$now
    steps=$(((now - PULSE_MS) / 60)); ((steps > 6)) && steps=6
    ((steps <= 0)) && return 0
    PULSE_MS=$now
    while ((steps-- > 0)); do
        v=$base
        if ((${#BEAT_Q[@]})); then v=$((base + BEAT_Q[0])); BEAT_Q=("${BEAT_Q[@]:1}"); fi
        PULSE+=("$v")
    done
    ((${#PULSE[@]} > 400)) && PULSE=("${PULSE[@]: -400}")
    ((BEAT_FLASH > 0)) && BEAT_FLASH=$((BEAT_FLASH - 1))
    return 0
}

# =============================================================================
#  Catalog / navigation state
# =============================================================================
declare -a T_CAT=() T_ARGS=() T_TITLE=() T_DESC=() T_SCRIPT=() T_MISS=()
declare -A CAT_COUNT=()
while IFS='|' read -r _c _a _t _d _s _n; do
    T_CAT+=("$_c"); T_ARGS+=("$_a"); T_TITLE+=("$_t"); T_DESC+=("$_d"); T_SCRIPT+=("$_s"); T_MISS+=("$(cc_missing "$_a")")
    CAT_COUNT[$_c]=$((${CAT_COUNT[$_c]:-0} + 1))
done < <(cc_catalog)
unset _c _a _t _d _s _n
CAT_I=0 FOCUS=side TOOL_I=0 TOOL_TOP=0 MODE=main PAL_Q="" PAL_I=0
declare -a CUR_TOOLS=() PAL_RES=()
DOC_FOR=-1; declare -a DOC_LINES=()

cc_cat_tools() {
    local cat=${CC_CATS[CAT_I]} i
    CUR_TOOLS=()
    for i in "${!T_CAT[@]}"; do [[ "${T_CAT[i]}" == "$cat" ]] && CUR_TOOLS+=("$i"); done
    return 0
}
cc_pal_filter() {
    local i
    PAL_RES=()
    for i in "${!T_CAT[@]}"; do
        cc_match "$PAL_Q" "${T_TITLE[i]} ${T_ARGS[i]} ${CC_CAT_NAME[${T_CAT[i]}]} ${T_DESC[i]}" && PAL_RES+=("$i")
    done
    ((PAL_I >= ${#PAL_RES[@]})) && PAL_I=0
    return 0
}

# =============================================================================
#  Rendering
# =============================================================================
mapfile -t CC_LOGO < <(NO_COLOR=1 C_RESET="" wgp_banner | head -6)
ROWS=24 COLS=80
cc_size() { local s; s=$(stty size 2>/dev/null) && read -r ROWS COLS <<<"$s"; CC_DIRTY=1; CC_GRAPH_STALE=1; }

draw_logo() {   # draw_logo ROW COL  — 6 lines, animated gradient + shine sweep
    local r=$1 c=$2 i j line ch col shine=$(((FRAME * 2) % 260 - 60)) out
    for ((i = 0; i < 6; i++)); do
        line=${CC_LOGO[i]}; out=""
        for ((j = 0; j < ${#line}; j += 2)); do
            ch=${line:j:2}
            if [[ "$ch" == "  " ]]; then out+="$ch"; continue; fi
            if ((j - i * 2 >= shine && j - i * 2 < shine + 6)); then out+="$CC_WHITE$CC_B$ch$CC_R"; continue; fi
            col=$(((j + i * 3 + FRAME) % 64)); ((col >= 32)) && col=$((63 - col))
            out+="${CC_GRAD[col]}$ch"
        done
        at $((r + i)) "$c"; F+="$out$CC_R"
    done
}

draw_header() {
    local now hh
    printf -v now '%(%H:%M:%S)T' -1
    if ((HDR_BIG)); then
        draw_logo 2 3
        lstart $((COLS - 4)); lseg "$CC_ACC2$CC_B" "                    ── P R O ──  "
        lseg "$CC_DIM" "v$WGP_VERSION • Command Center • ${#T_CAT[@]} tools • theme ${CC_THEME}"
        lend; put 8 3
        if ((COLS >= 110)); then
            local -a bt; cc_bigtext bt "$now"
            local cx=$((COLS - 32)) i
            for i in 0 1 2; do lstart 30; lright "${CC_GRAD[$((10 + i * 6))]}" "${bt[i]}"; lend; put $((3 + i)) "$cx"; done
            printf -v hh '%(%a %d %b %Y)T' -1
            lstart 30; lright "$CC_DIM" "$hh • $CC_HOST"; lend; put 7 "$cx"
        fi
    else
        lstart $((COLS - 2)); lseg "$CC_ACCBG$CC_INK$CC_B" " ◈ WIFI GUARD PRO "; lseg "$CC_R" " "
        lseg "$CC_DIM" "v$WGP_VERSION command center • ${#T_CAT[@]} tools"
        lright "$CC_ACC" "$now"; lend; put 1 2
    fi
}

draw_sidebar() {
    local r=$BODY_TOP c=1 w=$SW h=$BODY_H i cat name y foc=0
    [[ "$FOCUS" == side ]] && foc=1
    box "$r" "$c" "$w" "$h" "NAVIGATE" "$foc"
    y=$((r + 1))
    for i in "${!CC_CATS[@]}"; do
        cat=${CC_CATS[i]}; name=${CC_CAT_NAME[$cat]}
        lstart $((w - 2))
        if ((i == CAT_I)); then
            if ((foc)); then L+="$CC_ACCBG$CC_INK$CC_B"; else L+="$CC_BG_PANEL$CC_WHITE$CC_B"; fi
            L+="▌${CC_CAT_ICON[$cat]} $((i + 1)) $name"; LL=$((5 + ${#name}))
            local cnt=""; [[ $cat != overview ]] && cnt="${CAT_COUNT[$cat]:-0} "
            L+="${CC_SP:0:w-2-LL-${#cnt}}$cnt"; LL=$((w - 2)); L+=$CC_R
        else
            lseg "$CC_ACC" " ${CC_CAT_ICON[$cat]}"; lseg "$CC_FAINT" " $((i + 1)) "; lseg "$CC_TXT" "$name"
            [[ $cat != overview ]] && lright "$CC_DIM" "${CAT_COUNT[$cat]:-0} "
        fi
        lend; put "$y" $((c + 1)); ((y++))
    done
    # live mini-status under the navigation
    blank "$y" $((c + 1)) $((w - 2)); ((y++))
    lstart $((w - 2)); lseg "$CC_FAINT" " ${CC_SP:0:0}── live ─────────────────────"; lend; put "$y" $((c + 1)); ((y++))
    lstart $((w - 2)); lseg "" " "
    case $ONLINE in 1) pill "$CC_BG_OK" "● ONLINE" ;; 2) pill "$CC_BG_WARN" "◐ UNSTABLE" ;; 0) pill "$CC_BG_BAD" "○ OFFLINE" ;; *) pill "$CC_BG_PANEL" "… probing" ;; esac
    lend; put "$y" $((c + 1)); ((y++))
    cc_rate "$CUR_RX"; local rxs=$REPLY; cc_rate "$CUR_TX"
    lstart $((w - 2)); lseg "$CC_OK" " ↓ ${rxs}bps "; lseg "$CC_ACC2" " ↑ ${REPLY}bps"; lend; put "$y" $((c + 1)); ((y++))
    score_color "$SCORE"
    lstart $((w - 2)); lseg "$CC_DIM" " quality "; lseg "$REPLY$CC_B" "$SCORE"; lseg "$CC_DIM" " ${GRADE:-–} · ${LAT} ms"; lend; put "$y" $((c + 1)); ((y++))
    lstart $((w - 2)); lseg "$CC_ACC" " ${SB_SPARK:-}"; lend; put "$y" $((c + 1)); ((y++))
    # fill + key hints at the bottom
    local hint_y=$((r + h - 5))
    while ((y < hint_y)); do blank "$y" $((c + 1)) $((w - 2)); ((y++)); done
    local -a hints=("/ search    t theme" "⏎ run      ? help" "r report   d doctor" "s speed    q quit")
    for i in 0 1 2 3; do
        ((y >= r + h - 1)) && break
        lstart $((w - 2)); lseg "$CC_DIM" " ${hints[i]}"; lend; put "$y" $((c + 1)); ((y++))
    done
}

# ---- overview widgets -------------------------------------------------------
draw_pulse() {   # ROW COL W H
    local r=$1 c=$2 w=$3 h=$4 gh=$(($4 - 3)) gw=$(($3 - 4)) i col heart
    local st="flatline"; ((ONLINE == 1)) && st="steady"; ((ONLINE == 2)) && st="irregular"
    box "$r" "$c" "$w" "$h" "PULSE" 0 "$st · ${PING_TARGETS%% *}"
    local -a g; tailv PULSE $((gw * 2)); cc_graph_line g "$gw" "$gh" "${TAILV[@]}"
    for ((i = 0; i < gh; i++)); do
        if ((ONLINE == 0)); then col=$CC_BAD; elif ((ONLINE == 2)); then col=$CC_WARN
        else col=${CC_GRAD[$((i * 31 / (gh > 1 ? gh - 1 : 1)))]}; fi
        lstart $((w - 2)); lseg "" " "; lseg "$col" "${g[i]}"; lend; put $((r + 1 + i)) $((c + 1))
    done
    heart="♡"; ((BEAT_FLASH)) && heart="♥"
    lstart $((w - 2))
    if ((ONLINE == 0)); then
        lseg "$CC_BAD$CC_B" " ✗ NO SIGNAL"; ((FRAME / 5 % 2)) && lseg "$CC_BAD" "  ▌" ; lseg "$CC_DIM" "  waiting for a reply from ${PING_TARGETS%% *}…"
    else
        lseg "$CC_BAD$CC_B" " $heart "; lseg "$CC_WHITE$CC_B" "${LAT} ms"
        lseg "$CC_DIM" "   jitter "; lseg "$CC_TXT" "${JIT} ms"; lseg "$CC_DIM" "   loss "
        if ((LOSS > LOSS_WARN_PCT)); then lseg "$CC_BAD" "${LOSS}%"; else lseg "$CC_OK" "${LOSS}%"; fi
        lseg "$CC_DIM" "   probes "; lseg "$CC_TXT" "${#H_OK[@]}"
    fi
    lend; put $((r + h - 2)) $((c + 1))
}

draw_quality() {
    local r=$1 c=$2 w=$3 h=$4 iw=$(($3 - 2)) i
    box "$r" "$c" "$w" "$h" "QUALITY" 0
    local -a big; cc_bigtext big "$SCORE" 1
    score_color "$SCORE"; local sc=$REPLY grade=${GRADE:-F}
    local gpill=$CC_BG_OK; ((SCORE < 80)) && gpill=$CC_BG_WARN; ((SCORE < 50)) && gpill=$CC_BG_BAD
    for i in 0 1 2; do
        lstart "$iw"; lseg "" "  "; lseg "$sc$CC_B" "${big[i]}"
        if ((i == 0)); then lseg "" "  "; pill "$gpill" "$grade"
        elif ((i == 2)); then lseg "$CC_DIM" "  /100"; fi
        lend; put $((r + 1 + i)) $((c + 1))
    done
    # gradient meter
    local bw=$((iw - 4)) fill=$((SCORE * (iw - 4) / 100)) k idx out=""
    for ((k = 0; k < bw; k++)); do
        if ((k < fill)); then
            idx=$((k * 100 / (bw > 1 ? bw - 1 : 1)))
            if ((idx >= 80)); then out+="$CC_OK━"; elif ((idx >= 50)); then out+="$CC_WARN━"; else out+="$CC_BAD━"; fi
        else out+="$CC_FAINT─"; fi
    done
    lstart "$iw"; L+="  $out"; LL=$((2 + bw)); lend; put $((r + 4)) $((c + 1))
    lstart "$iw"; lseg "$CC_DIM" "  forecast "; lseg "$CC_TXT$CC_B" "${WLABEL:-…}"
    [[ -n "${WTREND:-}" && "$WTREND" != unknown ]] && lseg "$CC_DIM" " · $WTREND"
    lend; put $((r + 5)) $((c + 1))
    for ((i = 6; i < h - 1; i++)); do blank $((r + i)) $((c + 1)) "$iw"; done
}

declare -a G_RX=() G_TX=() G_LAT=()
draw_traffic() {
    local r=$1 c=$2 w=$3 h=$4 gw=$(($3 - 4)) gh=$(($4 - 3)) i max=1 v up dn
    cc_rate "$CUR_RX"; local rx=$REPLY; cc_rate "$CUR_TX"
    box "$r" "$c" "$w" "$h" "TRAFFIC · ${S[ifc]:-?}" 0 "↓ ${rx}bps  ↑ ${REPLY}bps"
    up=$(((gh + 1) / 2)); dn=$((gh - up))
    local -a trx ttx; tailv H_RX $((gw * 2)); trx=("${TAILV[@]}"); tailv H_TX $((gw * 2)); ttx=("${TAILV[@]}")
    for v in "${trx[@]}" "${ttx[@]}"; do ((v > max)) && max=$v; done
    if ((CC_GRAPH_STALE)); then
        cc_graph_area G_RX "$gw" "$up" "$max" up "${trx[@]}"
        cc_graph_area G_TX "$gw" "$dn" "$max" down "${ttx[@]}"
    fi
    for ((i = 0; i < up; i++)); do
        lstart $((w - 2)); lseg "" " "; lseg "${CC_GRAD[$((i * 12 / (up > 0 ? up : 1)))]}" "${G_RX[i]}"; lend; put $((r + 1 + i)) $((c + 1))
    done
    for ((i = 0; i < dn; i++)); do
        lstart $((w - 2)); lseg "" " "; lseg "${CC_GRAD[$((31 - i * 10 / (dn > 0 ? dn : 1)))]}" "${G_TX[i]}"; lend; put $((r + 1 + up + i)) $((c + 1))
    done
    cc_rate "$max"
    lstart $((w - 2))
    lseg "${CC_GRAD[0]}" " ▀ download"; lseg "$CC_ACC2" "  ▄ upload"; lseg "$CC_DIM" "   peak ${REPLY}bps   session ↓ $(human_bytes "$SES_RX")  ↑ $(human_bytes "$SES_TX")"
    lend; put $((r + h - 2)) $((c + 1))
}

draw_latency() {
    local r=$1 c=$2 w=$3 h=$4 gw=$(($3 - 4)) gh=$(($4 - 3)) i max=0 v top col
    box "$r" "$c" "$w" "$h" "LATENCY" 0 "min ${LMIN} · avg ${LAVG} · max ${LMAX} ms"
    tailv H_LAT $((gw * 2)); local -a tl=("${TAILV[@]}")
    for v in "${tl[@]}"; do ((v > max)) && max=$v; done
    max=$((max * 12 / 10)); ((max < LATENCY_WARN_MS * 10)) && max=$((LATENCY_WARN_MS * 10))
    ((CC_GRAPH_STALE)) && cc_graph_area G_LAT "$gw" "$gh" "$max" up "${tl[@]}"
    for ((i = 0; i < gh; i++)); do
        top=$((max * (gh - i) / gh / 10))     # ms value at the top of this row
        if ((top > LATENCY_BAD_MS)); then col=$CC_BAD; elif ((top > LATENCY_WARN_MS)); then col=$CC_WARN; else col=$CC_OK; fi
        lstart $((w - 2)); lseg "" " "; lseg "$col" "${G_LAT[i]}"; lend; put $((r + 1 + i)) $((c + 1))
    done
    lstart $((w - 2)); lseg "$CC_DIM" " scale 0–$((max / 10)) ms · "
    lseg "$CC_OK" "■"; lseg "$CC_DIM" " <${LATENCY_WARN_MS}  "; lseg "$CC_WARN" "■"; lseg "$CC_DIM" " <${LATENCY_BAD_MS}  "; lseg "$CC_BAD" "■"; lseg "$CC_DIM" " slow"
    lend; put $((r + h - 2)) $((c + 1))
}

kvline() {   # kvline ROW COL W LABEL COLOR VALUE
    local lab; printf -v lab ' %-10s' "$4"; lstart "$3"; lseg "$CC_DIM" "$lab"; lseg "$5" "$6"; lend; put "$1" "$2"
}
draw_network() {
    local r=$1 c=$2 w=$3 h=$4 iw=$(($3 - 2)) y st
    box "$r" "$c" "$w" "$h" "NETWORK" 0
    y=$((r + 1))
    st="▼ DOWN"; [[ "${S[state]}" == UP || "${S[state]}" == UNKNOWN ]] && st="▲ UP"
    lstart "$iw"; lseg "$CC_DIM" " Interface "; lseg "$CC_WHITE$CC_B" "${S[ifc]:-…}"; lseg "$CC_DIM" " (${S[type]:-?}) "
    if [[ $st == ▲* ]]; then lseg "$CC_OK" "$st"; else lseg "$CC_BAD" "$st"; fi; lend; put "$y" $((c + 1)); ((y++))
    kvline "$y" $((c + 1)) "$iw" "Local IP" "$CC_OK" "${S[ipv4]:--}"; ((y++))
    kvline "$y" $((c + 1)) "$iw" "Gateway" "$CC_TXT" "${S[gw]:--}"; ((y++))
    kvline "$y" $((c + 1)) "$iw" "Public IP" "$CC_ACC" "${S[pubip]:-…}"; ((y++))
    if ((y < r + h - 1)); then
        lstart "$iw"; lseg "$CC_DIM" " Wi-Fi     "
        if [[ -n "${S[ssid]}" ]]; then
            local p=${S[signal]:-0} k g=(▂ ▄ ▆ █)
            for k in 0 1 2 3; do if ((p > k * 25)); then lseg "$CC_OK" "${g[k]}"; else lseg "$CC_FAINT" "${g[k]}"; fi; done
            lseg "$CC_TXT" " ${S[ssid]}"; lseg "$CC_DIM" " ${p}%"
        else lseg "$CC_DIM" "not in use"; fi
        lend; put "$y" $((c + 1)); ((y++))
    fi
    while ((y < r + h - 1)); do blank "$y" $((c + 1)) "$iw"; ((y++)); done
}

draw_health() {
    local r=$1 c=$2 w=$3 h=$4 iw=$(($3 - 2)) pct=${S[q_used_pct]:-0} bw k out=""
    box "$r" "$c" "$w" "$h" "HEALTH" 0
    lstart "$iw"
    if ((DATA_CAP_GB > 0)); then
        bw=$((iw / 3)); local fill=$((pct * bw / 100)); ((fill > bw)) && fill=$bw
        lseg "$CC_DIM" " Data cap  "
        local bc=$CC_OK; ((pct >= 70)) && bc=$CC_WARN; ((pct >= 90)) && bc=$CC_BAD
        for ((k = 0; k < bw; k++)); do if ((k < fill)); then out+="█"; else out+="░"; fi; done
        lseg "$bc" "${out:0:fill}"; lseg "$CC_FAINT" "${out:fill}"
        lseg "$CC_TXT" " ${pct}%"; lseg "$CC_DIM" "  ${S[q_used_human]:-0 B} of ${DATA_CAP_GB} GB"
    else
        lseg "$CC_DIM" " Data used "; lseg "$CC_WHITE$CC_B" "${S[q_used_human]:-0 B}"; lseg "$CC_DIM" " this cycle (no cap set — Settings → data cap)"
    fi
    lend; put $((r + 1)) $((c + 1))
    lstart "$iw"; lseg "$CC_DIM" " Watcher   "
    if [[ "${S[watch]}" == 1 ]]; then pill "$CC_BG_OK" "WATCHING"; else pill "$CC_BG_PANEL" "OFF"; fi
    lseg "$CC_DIM" "  outages "; lseg "$CC_TXT" "${S[o_outages]:-0}"; lseg "$CC_DIM" "  uptime "; lseg "$CC_TXT" "${S[o_uptime_pct]:-100} %"
    lseg "$CC_DIM" "  reports saved "; lseg "$CC_TXT" "${S[reports]:-0}"
    lend; put $((r + 2)) $((c + 1))
}

draw_overview() {
    local x=$MX y=$BODY_TOP w=$MW avail=$BODY_H qw=34
    local ha=9 hc=8 hd=4 hb
    ((w < 96)) && qw=30
    hb=$((avail - ha - hc - hd))
    if ((hb < 6)); then hd=0; hb=$((avail - ha - hc)); fi
    if ((hb < 6)); then hc=0; hb=$((avail - ha)); fi
    draw_pulse "$y" "$x" $((w - qw - 1)) "$ha"
    draw_quality "$y" $((x + w - qw)) "$qw" "$ha"
    y=$((y + ha))
    draw_traffic "$y" "$x" "$w" "$hb"; y=$((y + hb))
    if ((hc)); then
        local nw=44; ((w < 100)) && nw=38
        draw_latency "$y" "$x" $((w - nw - 1)) "$hc"
        draw_network "$y" $((x + w - nw)) "$nw" "$hc"; y=$((y + hc))
    fi
    ((hd)) && draw_health "$y" "$x" "$w" "$hd"
}

# ---- tool pages -------------------------------------------------------------
draw_tools() {
    local x=$MX y=$BODY_TOP w=$MW h=$BODY_H lw=$((MW * 44 / 100)) foc=0 i n idx row cat=${CC_CATS[CAT_I]}
    ((lw > 52)) && lw=52
    [[ "$FOCUS" == list ]] && foc=1
    n=${#CUR_TOOLS[@]}
    box "$y" "$x" "$lw" "$h" "${CC_CAT_ICON[$cat]} ${CC_CAT_NAME[$cat]^^}" "$foc" "$n tools"
    local vis=$((h - 2))
    ((TOOL_I < TOOL_TOP)) && TOOL_TOP=$TOOL_I
    ((TOOL_I >= TOOL_TOP + vis)) && TOOL_TOP=$((TOOL_I - vis + 1))
    for ((row = 0; row < vis; row++)); do
        i=$((TOOL_TOP + row)); lstart $((lw - 2))
        if ((i < n)); then
            idx=${CUR_TOOLS[i]}
            local flag=${T_ARGS[idx]%% \{*}
            if ((i == TOOL_I)); then
                local bg=$CC_BG_PANEL fg=$CC_WHITE; ((foc)) && { bg=$CC_ACCBG; fg=$CC_INK; }
                L+="$bg$fg$CC_B ▸ ${T_TITLE[idx]}"; LL=$((3 + ${#T_TITLE[idx]}))
                if ((LL > lw - 3)); then cc_ell "${T_TITLE[idx]}" $((lw - 6)); L="$bg$fg$CC_B ▸ $REPLY"; LL=$((3 + ${#REPLY})); fi
                local room=$((lw - 2 - LL)) f=$flag; [[ -n "${T_MISS[idx]}" ]] && f="⚠ needs ${T_MISS[idx]}"; ((${#f} > room - 1)) && f="⚠"
                L+="${CC_SP:0:room-${#f}-1}$f "; LL=$((lw - 2)); L+=$CC_R
            else
                cc_ell "${T_TITLE[idx]}" $((lw - 6)); lseg "$CC_FAINT" "   "; lseg "$CC_TXT" "$REPLY"
                if [[ -n "${T_MISS[idx]}" ]]; then lright "$CC_WARN" "⚠ "
                elif ((${#T_TITLE[idx]} + ${#flag} + 6 < lw)); then lright "$CC_FAINT" "$flag "; fi
            fi
        fi
        lend; put $((y + 1 + row)) $((x + 1))
    done
    ((n > vis)) && { at $((y + 1 + TOOL_TOP * vis / n)) $((x + lw - 1)); F+="$CC_ACC┃$CC_R"; }
    # detail card
    local dx=$((x + lw + 1)) dw=$((w - lw - 1)) iw=$((w - lw - 3)) dy
    idx=${CUR_TOOLS[TOOL_I]:-}
    box "$y" "$dx" "$dw" "$h" "DETAILS" 0
    dy=$((y + 1))
    if [[ -n "$idx" ]]; then
        blank "$dy" $((dx + 1)) "$iw"; ((dy++))
        lstart "$iw"; lseg "" "  "; lseg "$CC_ACC$CC_B" "${T_TITLE[idx]}"; lend; put "$dy" $((dx + 1)); ((dy++))
        cc_ell "${CC_CAT_NAME[${T_CAT[idx]}]} · modules/${T_SCRIPT[idx]}" $((iw - 3))
        lstart "$iw"; lseg "$CC_DIM" "  $REPLY"; lend; put "$dy" $((dx + 1)); ((dy++))
        blank "$dy" $((dx + 1)) "$iw"; ((dy++))
        local ln; cc_wrap "${T_DESC[idx]}" $((iw - 4))
        for ln in "${CC_WRAP[@]}"; do lstart "$iw"; lseg "$CC_TXT" "  $ln"; lend; put "$dy" $((dx + 1)); ((dy++)); done
        blank "$dy" $((dx + 1)) "$iw"; ((dy++))
        # command box
        local cmd="wifiguard ${T_ARGS[idx]%% \{*}" ph
        if [[ "${T_ARGS[idx]}" == *"{?"* ]]; then ph=${T_ARGS[idx]#*\{\?}; ph=${ph%%[ \}]*}; cmd+=" [${ph,,}]"; fi
        lstart "$iw"; lseg "" "  "; L+="$CC_BG_PANEL"; lseg "$CC_ACC2$CC_B$CC_BG_PANEL" " \$ "; lseg "$CC_WHITE$CC_BG_PANEL" "$cmd "; lend; put "$dy" $((dx + 1)); ((dy++))
        if [[ -n "${T_MISS[idx]}" ]]; then
            cc_ell "⚠ needs ${T_MISS[idx]}: $(cc_install_hint "${T_MISS[idx]}")" $((iw - 3))
            lstart "$iw"; lseg "$CC_WARN$CC_B" "  $REPLY"; lend; put "$dy" $((dx + 1)); ((dy++))
        fi
        blank "$dy" $((dx + 1)) "$iw"; ((dy++))
        if ((DOC_FOR != idx)); then mapfile -t DOC_LINES < <(cc_script_doc "$WGP_MODULES/${T_SCRIPT[idx]}"); DOC_FOR=$idx; fi
        local stop=$((y + h - 4))
        if ((${#DOC_LINES[@]} && dy < stop - 1)); then
            lstart "$iw"; lseg "$CC_FAINT" "  ┄┄ from the script header ┄┄"; lend; put "$dy" $((dx + 1)); ((dy++))
            local dl ind wl
            for dl in "${DOC_LINES[@]}"; do
                ind=${dl%%[! ]*}; cc_wrap "$dl" $((iw - 4 - ${#ind}))
                ((${#CC_WRAP[@]})) || CC_WRAP=("")
                for wl in "${CC_WRAP[@]}"; do
                    ((dy >= stop)) && break 2
                    lstart "$iw"; lseg "$CC_DIM" "  $ind$wl"; lend; put "$dy" $((dx + 1)); ((dy++))
                    [[ "$ind" == "${dl%%[! ]*}" ]] && ind="${ind}  "
                done
            done
        fi
        while ((dy < y + h - 2)); do blank "$dy" $((dx + 1)) "$iw"; ((dy++)); done
        lstart "$iw"; lseg "" "  "; pill "$CC_ACCBG" "⏎ ENTER"; lseg "$CC_DIM" " launch   "; pill "$CC_BG_PANEL" "← ESC"; lseg "$CC_DIM" " back"
        lend; put "$dy" $((dx + 1))
    else
        while ((dy < y + h - 1)); do blank "$dy" $((dx + 1)) "$iw"; ((dy++)); done
    fi
}

draw_statusbar() {
    local r=$ROWS
    lstart $((COLS - 1))
    case $ONLINE in 1) pill "$CC_BG_OK" "● ONLINE" ;; 2) pill "$CC_BG_WARN" "◐ UNSTABLE" ;; 0) pill "$CC_BG_BAD" "○ OFFLINE" ;; *) pill "$CC_BG_PANEL" "… PROBING" ;; esac
    cc_rate "$CUR_RX"; local rx=$REPLY; cc_rate "$CUR_TX"
    lseg "$CC_TXT" " ${LAT} ms "; lseg "$CC_FAINT" "│"; lseg "$CC_OK" " ↓${rx} "; lseg "$CC_ACC2" "↑${REPLY} "; lseg "$CC_FAINT" "│"
    lseg "$CC_DIM" " ${S[ifc]:-?} ${S[ipv4]:-} "
    local now=${EPOCHREALTIME%[.,]*}
    if [[ -n "$TOAST" ]] && ((now < TOAST_UNTIL)); then
        lseg "" " "; pill "$TOAST_COLOR" "$TOAST"
    fi
    lright "$CC_DIM" "theme ${CC_THEME} · ? help "
    lend; put "$r" 1
}

draw_palette() {
    local w=$((COLS * 6 / 10)) h=$((ROWS * 6 / 10)) x y i row n vis
    ((w < 60)) && w=60; ((w > 92)) && w=92; ((h < 12)) && h=12
    x=$(((COLS - w) / 2 + 1)); y=$(((ROWS - h) / 2))
    box "$y" "$x" "$w" "$h" "COMMAND PALETTE" 1 "${#PAL_RES[@]} matches"
    local cur=" "; ((FRAME / 4 % 2)) && cur="▌"
    lstart $((w - 2)); lseg "$CC_ACC$CC_B" " › "; lseg "$CC_WHITE$CC_B" "$PAL_Q"; lseg "$CC_ACC" "$cur"
    [[ -z "$PAL_Q" ]] && lseg "$CC_FAINT" "type to search all ${#T_CAT[@]} tools…"
    lend; put $((y + 1)) $((x + 1))
    local dash=${CC_SP:0:w-2}; lstart $((w - 2)); lseg "$CC_FAINT" "${dash// /─}"; lend; put $((y + 2)) $((x + 1))
    vis=$((h - 5)); n=${#PAL_RES[@]}
    local top=0; ((PAL_I >= vis)) && top=$((PAL_I - vis + 1))
    for ((row = 0; row < vis; row++)); do
        i=$((top + row)); lstart $((w - 2))
        if ((i < n)); then
            local idx=${PAL_RES[i]} tag=${CC_CAT_NAME[${T_CAT[${PAL_RES[i]}]}]}
            if ((i == PAL_I)); then
                L+="$CC_ACCBG$CC_INK$CC_B ▸ ${T_TITLE[idx]}"; LL=$((3 + ${#T_TITLE[idx]}))
                L+="${CC_SP:0:w-2-LL-${#tag}-2}$tag  $CC_R"; LL=$((w - 2))
            else
                lseg "$CC_TXT" "   ${T_TITLE[idx]}"; lseg "$CC_FAINT" "  ${T_ARGS[idx]%% \{*}"; lright "$CC_DIM" "$tag  "
            fi
        elif ((n == 0 && row == 0)); then lseg "$CC_DIM" "   no tool matches '$PAL_Q'"
        fi
        lend; put $((y + 3 + row)) $((x + 1))
    done
    lstart $((w - 2)); lseg "$CC_DIM" " ↑↓ select   ⏎ launch   esc close"; lend; put $((y + h - 2)) $((x + 1))
}

draw_help() {
    local w=62 h=20 x y i
    x=$(((COLS - w) / 2 + 1)); y=$(((ROWS - h) / 2))
    box "$y" "$x" "$w" "$h" "KEYBOARD" 1 "any key closes"
    local -a lines=(
        "↑ ↓ / k j|move inside the focused panel"
        "← → / Tab|switch between sidebar and tool list"
        "1 … 8|jump to a category"
        "Enter|open category / launch the selected tool"
        "/  or  :|command palette — search every tool"
        "r|save a TXT report in the background"
        "d|Network Doctor          s  speed test"
        "w|start / stop the outage watcher"
        "t|cycle color theme (neon, matrix, sunset, ocean)"
        "p|pause / resume the live graphs"
        "Esc|back / close            q  quit"
        "|"
        "|Tools open full screen; when they finish you return"
        "|here. Ctrl+C stops a tool, not the Command Center."
    )
    for ((i = 0; i < h - 2; i++)); do
        lstart $((w - 2))
        if ((i < ${#lines[@]})); then
            local k=${lines[i]%%|*} d=${lines[i]#*|}
            local kk; printf -v kk '  %-11s' "$k"; lseg "$CC_ACC$CC_B" "$kk"; lseg "$CC_TXT" "$d"
        fi
        lend; put $((y + 1 + i)) $((x + 1))
    done
}

draw_small() {
    F+="$CC_R"$'\e[2J'
    at $((ROWS / 2)) 2
    F+="$CC_WARN${CC_B}Terminal too small ($COLS×$ROWS).$CC_R$CC_DIM Need at least 90×28 — enlarge the window or press q.$CC_R"
}

cc_render() {
    F=$'\e[?2026h'
    if ((CC_DIRTY)); then F+="$CC_R"$'\e[2J'; CC_DIRTY=0; fi
    if ((COLS < 90 || ROWS < 28)); then draw_small; F+=$'\e[?2026l'; printf '%s' "$F"; return; fi
    HDR_BIG=0; ((ROWS >= 40 && COLS >= 80)) && HDR_BIG=1
    if ((HDR_BIG)); then BODY_TOP=10; else BODY_TOP=3; fi
    BODY_H=$((ROWS - BODY_TOP)); SW=26; MX=$((SW + 2)); MW=$((COLS - SW - 1))
    draw_header
    draw_sidebar
    if [[ ${CC_CATS[CAT_I]} == overview ]]; then draw_overview; else draw_tools; fi
    CC_GRAPH_STALE=0
    draw_statusbar
    [[ $MODE == palette ]] && draw_palette
    [[ $MODE == help ]] && draw_help
    F+=$'\e[?2026l'
    printf '%s' "$F"
}

# =============================================================================
#  Intro: logo reveal + real dependency checks
# =============================================================================
cc_intro() {
    local i cmds=(ping ip dialog vnstat curl nmcli jq) c k
    ((COLS < 80 || ROWS < 24)) && return 0
    local cx=$(((COLS - 72) / 2)) cy=$(((ROWS - 16) / 2))
    ((cx < 1)) && cx=1; ((cy < 1)) && cy=1
    for ((i = 0; i < 24; i++)); do
        F=$'\e[?2026h'"$CC_R"; ((i == 0)) && F+=$'\e[2J'
        FRAME=$((i * 3)); draw_logo "$cy" "$cx"
        # wipe-reveal: cover the not-yet-revealed part
        local rev=$((i * 4)) j
        for ((j = 0; j < 6; j++)); do ((rev < 74)) && { at $((cy + j)) $((cx + rev)); F+="$CC_R${CC_SP:0:74-rev}"; }; done
        F+=$'\e[?2026l'; printf '%s' "$F"
        read -rsn1 -t 0.03 k && return 0
    done
    local y=$((cy + 8)) line
    F="$CC_R"; at "$y" "$cx"; F+="$CC_ACC2$CC_B── P R O ──$CC_R$CC_DIM   command center v$WGP_VERSION$CC_R"; printf '%s' "$F"
    local -a steps=("loading modules|${#T_CAT[@]} tools in ${#CC_CATS[@]} categories")
    line=""; for c in "${cmds[@]}"; do if has_cmd "$c"; then line+="$c ✓  "; else line+="$c ✗  "; fi; done
    steps+=("checking tools|$line")
    steps+=("default interface|$(default_iface)")
    steps+=("starting live sampler|every 1 s → ${PING_TARGETS%% *}")
    for i in "${!steps[@]}"; do
        F=""; at $((y + 2 + i)) "$cx"
        F+="$CC_ACC◆ $CC_TXT$(printf '%-22s' "${steps[i]%%|*}")$CC_DIM${steps[i]#*|}$CC_R"
        printf '%s' "$F"
        read -rsn1 -t 0.18 k && return 0
    done
    read -rsn1 -t 0.5 k
    return 0
}

# =============================================================================
#  Running tools outside the UI
# =============================================================================
cc_leave() { printf '%s' $'\e[0m\e[2J\e[H'; cur_show; stty "$CC_STTY" 2>/dev/null; scr_alt_off; }
cc_enter() { scr_alt_on; stty -echo -icanon 2>/dev/null; cur_hide; CC_DIRTY=1; }

cc_launch() {   # cc_launch TOOL_INDEX
    local idx=$1 args=${T_ARGS[$1]} word val
    local -a argv=()
    if [[ -n "${T_MISS[idx]}" ]]; then
        toast "⚠ ${T_TITLE[idx]} needs ${T_MISS[idx]} — $(cc_install_hint "${T_MISS[idx]}")" "$CC_BG_WARN" 8
        return 0
    fi
    cc_leave
    printf '\n %s▶ %s%s  %s$ wifiguard %s%s\n\n' "$CC_ACC$CC_B" "${T_TITLE[idx]}" $'\e[0m' "$CC_DIM" "${args%% \{*}" $'\e[0m'
    # split args, prompting for {?Label} placeholders
    while [[ -n "$args" ]]; do
        if [[ "$args" == \{\?* ]]; then
            word=${args%%\}*}; word=${word#\{\?}; args=${args#*\}}; args=${args# }
            read -r -e -p "  $word: " val; [[ -n "$val" ]] && argv+=("$val")
        else
            word=${args%% *}; argv+=("$word"); [[ "$args" == *" "* ]] && args=${args#* } || args=""
        fi
    done
    log_info cc "Launching wifiguard ${argv[*]}"
    trap ':' INT                       # Ctrl+C stops the tool, not us
    bash "$WGP_ROOT/wifiguard.sh" "${argv[@]}"
    local rc=$?
    trap cc_quit INT
    printf '\n %s── finished (exit %s) · press any key to return to the Command Center ──%s' "$CC_DIM" "$rc" $'\e[0m'
    read -rsn1
    cc_enter
    if ((rc == 0)); then toast "✓ ${T_TITLE[idx]} finished" "$CC_BG_OK"; else toast "✗ ${T_TITLE[idx]} exited with $rc" "$CC_BG_BAD"; fi
}

cc_bg_report() {
    toast "⧗ generating report…" "$CC_BG_PANEL" 30
    ( bash "$WGP_MODULES/05-reporting/report.sh" > "$CC_RUN/report.out" 2>&1; touch "$CC_RUN/report.done" ) &
}
cc_check_jobs() {
    if [[ -e "$CC_RUN/report.done" ]]; then
        local f; f=$(strip_ansi < "$CC_RUN/report.out" | grep -o '[^/ ]*\.txt' | tail -1)
        rm -f "$CC_RUN/report.done"; toast "✓ report saved → ${f:-reports/}" "$CC_BG_OK" 6
    fi
}

# =============================================================================
#  Input
# =============================================================================
cc_read_key() {   # cc_read_key TIMEOUT → KEY (empty on timeout)
    local k rest
    KEY=""
    IFS= read -rsn1 -t "$1" k || return 1
    case "$k" in
        $'\e')
            IFS= read -rsn2 -t 0.02 rest
            case "$rest" in
                '[A'|'OA') KEY=UP ;; '[B'|'OB') KEY=DOWN ;; '[C'|'OC') KEY=RIGHT ;; '[D'|'OD') KEY=LEFT ;;
                '[H') KEY=HOME ;; '[F') KEY=END ;;
                '[5') read -rsn1 -t 0.02; KEY=PGUP ;; '[6') read -rsn1 -t 0.02; KEY=PGDN ;;
                '') KEY=ESC ;;
                *) KEY=IGNORE; while read -rsn1 -t 0.005; do :; done ;;
            esac ;;
        '') KEY=ENTER ;;
        $'\t') KEY=TAB ;;
        $'\x7f'|$'\b') KEY=BS ;;
        *) KEY=$k ;;
    esac
    return 0
}

cc_set_cat() { CAT_I=$1; TOOL_I=0; TOOL_TOP=0; cc_cat_tools; CC_DIRTY=1; }

cc_handle_key() {
    if [[ $MODE == help ]]; then MODE=main; CC_DIRTY=1; return; fi
    if [[ $MODE == palette ]]; then
        case "$KEY" in
            ESC) MODE=main; CC_DIRTY=1 ;;
            UP) ((PAL_I > 0)) && ((PAL_I--)) ;;
            DOWN) ((PAL_I < ${#PAL_RES[@]} - 1)) && ((PAL_I++)) ;;
            ENTER) MODE=main; CC_DIRTY=1; ((${#PAL_RES[@]})) && cc_launch "${PAL_RES[PAL_I]}" ;;
            BS) PAL_Q=${PAL_Q%?}; PAL_I=0; cc_pal_filter ;;
            TAB|LEFT|RIGHT|HOME|END|PGUP|PGDN|IGNORE) ;;
            *) PAL_Q+=$KEY; PAL_I=0; cc_pal_filter ;;
        esac
        return
    fi
    local n=${#CUR_TOOLS[@]}
    case "$KEY" in
        q|Q) CC_QUIT=1 ;;
        '?') MODE=help ;;
        /|:) MODE=palette; PAL_Q=""; PAL_I=0; cc_pal_filter ;;
        t|T) CC_THEME_I=$(((CC_THEME_I + 1) % ${#CC_THEMES[@]})); cc_theme_apply; toast "theme → ${CC_THEME}" "$CC_ACCBG" 2 ;;
        p|P) CC_PAUSED=$((1 - ${CC_PAUSED:-0})); ((CC_PAUSED)) && toast "⏸ paused" "$CC_BG_WARN" 2 || toast "▶ live" "$CC_BG_OK" 2 ;;
        r|R) cc_bg_report ;;
        d|D) local i; for i in "${!T_ARGS[@]}"; do [[ ${T_ARGS[i]} == --doctor ]] && cc_launch "$i"; done ;;
        s|S) local i; for i in "${!T_ARGS[@]}"; do [[ ${T_ARGS[i]} == --speed ]] && cc_launch "$i"; done ;;
        w|W) if watch_running; then watch_stop >/dev/null 2>&1; toast "outage watcher stopped" "$CC_BG_WARN"
             else watch_start >/dev/null 2>&1; toast "outage watcher started" "$CC_BG_OK"; fi ;;
        [1-8]) cc_set_cat $((KEY - 1)); [[ ${CC_CATS[CAT_I]} != overview ]] && FOCUS=list || FOCUS=side ;;
        ESC|LEFT|h) [[ $FOCUS == list ]] && { FOCUS=side; CC_DIRTY=1; } ;;
        TAB) if [[ $FOCUS == side && ${CC_CATS[CAT_I]} != overview ]]; then FOCUS=list; else FOCUS=side; fi; CC_DIRTY=1 ;;
        RIGHT|l) [[ $FOCUS == side && ${CC_CATS[CAT_I]} != overview ]] && { FOCUS=list; CC_DIRTY=1; } ;;
        UP|k)
            if [[ $FOCUS == side ]]; then cc_set_cat $(((CAT_I + ${#CC_CATS[@]} - 1) % ${#CC_CATS[@]}))
            elif ((TOOL_I > 0)); then ((TOOL_I--)); fi ;;
        DOWN|j)
            if [[ $FOCUS == side ]]; then cc_set_cat $(((CAT_I + 1) % ${#CC_CATS[@]}))
            elif ((TOOL_I < n - 1)); then ((TOOL_I++)); fi ;;
        HOME) [[ $FOCUS == list ]] && TOOL_I=0 ;;
        END) [[ $FOCUS == list ]] && TOOL_I=$((n - 1)) ;;
        PGUP) [[ $FOCUS == list ]] && { TOOL_I=$((TOOL_I - 8)); ((TOOL_I < 0)) && TOOL_I=0; } ;;
        PGDN) [[ $FOCUS == list ]] && { TOOL_I=$((TOOL_I + 8)); ((TOOL_I >= n)) && TOOL_I=$((n - 1)); } ;;
        ENTER)
            if [[ $FOCUS == side ]]; then [[ ${CC_CATS[CAT_I]} != overview ]] && { FOCUS=list; CC_DIRTY=1; }
            elif ((n)); then cc_launch "${CUR_TOOLS[TOOL_I]}"; fi ;;
    esac
}

# =============================================================================
#  Main loop
# =============================================================================
cc_quit() { CC_QUIT=1; }
cc_cleanup() {
    trap - EXIT INT TERM WINCH
    [[ -n "${CC_SAMPLER:-}" ]] && kill "$CC_SAMPLER" 2>/dev/null
    printf '%s' $'\e[0m'; scr_clear; cc_leave
    rm -rf "$CC_RUN"
    log_info cc "Command Center closed"
}

cc_main() {
    [[ -t 0 && -t 1 ]] || { msg_err "The Command Center needs an interactive terminal."; exit 1; }
    require_cmds ping ip awk || exit 1
    CC_STTY=$(stty -g 2>/dev/null)
    trap cc_cleanup EXIT
    trap cc_quit INT TERM
    trap cc_size WINCH
    cc_theme_apply
    cc_sampler $$ >/dev/null 2>&1 &
    CC_SAMPLER=$!
    cc_cat_tools
    cc_enter; cc_size
    log_info cc "Command Center opened"
    [[ "${1:-}" != --no-intro && "${CC_INTRO:-1}" != 0 ]] && cc_intro
    CC_DIRTY=1
    local base
    while ((!${CC_QUIT:-0})); do
        if ((!${CC_PAUSED:-0})); then cc_poll; fi
        cc_check_jobs
        base=9; ((ONLINE == 0)) && base=2
        ((!${CC_PAUSED:-0})) && cc_tick_pulse "$base"
        cc_render
        FRAME=$((FRAME + 1))
        if cc_read_key 0.08; then cc_handle_key; while ((!${CC_QUIT:-0})) && cc_read_key 0.001; do cc_handle_key; done; fi
    done
}

cc_main "$@"
