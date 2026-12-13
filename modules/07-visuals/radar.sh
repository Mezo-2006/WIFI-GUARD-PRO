#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — VISUALS : ★ Animated LAN Radar
#  modules/07-visuals/radar.sh
#
#  • A rotating sweep beam over a polar plot (alternate screen, aspect-corrected)
#  • Every LAN device (lan_devices) is a blip: angle = hash of its MAC (stable),
#    radius = last IPv4 octet (the router sits near the centre)
#  • Blips flash when the beam passes, then fade; side legend shows
#    IP / hostname / vendor (modules/07-visuals/oui.txt) and ★ NEW devices
#    (MAC missing from $WGP_STATE_DIR/known_devices.txt)
#  • Rescans the LAN in the background every 30 s; q quits, Ctrl-C restores
#    the terminal
#
#  Only scans YOUR OWN local network.
#  Usage (standalone):  bash radar.sh [--demo] [--frames N] [--help]
#     --demo      fake devices, no network access at all
#     --frames N  draw N frames then exit (non-interactive smoke test)
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"
# shellcheck source=../02-netinfo/lan_scan.sh
source "$WGP_MODULES/02-netinfo/lan_scan.sh"

RADAR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUI_FILE="${OUI_FILE:-$RADAR_DIR/oui.txt}"
RADAR_STEPS=72            # beam positions per revolution (5 degrees each)
RADAR_RESCAN_SEC=30
RADAR_FRAME=0.07          # seconds per frame (≈ 5 s per revolution)
RADAR_DEMO=0

# ---------------------------------------------------------------------------
# Pure helpers (covered by tests/test_visuals.sh)
# ---------------------------------------------------------------------------

# oui_lookup MAC → vendor name | "Random MAC" | "Unknown"
oui_lookup() {
    local mac="${1^^}" key first v
    mac=${mac//[^0-9A-F]/}
    if ((${#mac} < 6)); then printf 'Unknown'; return 0; fi
    key=${mac:0:6}
    v=$(awk -v k="$key" '$1 == k { sub(/^[^ \t]+[ \t]+/, ""); print; exit }' "$OUI_FILE" 2>/dev/null)
    if [[ -n "$v" ]]; then printf '%s' "$v"; return 0; fi
    first=$((16#${mac:0:2}))
    if ((first & 2)); then printf 'Random MAC'; else printf 'Unknown'; fi
}

# mac_angle MAC → 0..359 (stable hash: same MAC → same angle, any separator/case)
mac_angle() {
    local m="${1,,}" h=7 i c
    m=${m//[^0-9a-f]/}
    for ((i = 0; i < ${#m}; i++)); do
        printf -v c '%d' "'${m:i:1}"
        h=$(((h * 31 + c) % 1000003))
    done
    printf '%d' $((h % 360))
}

# blip_radius_pct IP [GATEWAY] → 12..95 (percent of the radar radius)
#   gateway → 12 (near centre); others scale with the last IPv4 octet
blip_radius_pct() {
    local ip="$1" gw="${2:-}" last
    if [[ -n "$gw" && "$ip" == "$gw" ]]; then printf '12'; return 0; fi
    last=${ip##*.}
    [[ "$last" =~ ^[0-9]+$ ]] || last=128
    ((last > 254)) && last=254
    printf '%d' $((25 + last * 70 / 254))
}

# Shared awk helpers: angle 0° = up, clockwise; columns are stretched by RX/RY
# to compensate for terminal cells being about twice as tall as wide.
_RADAR_AWK='
function rnd(x) { return x < 0 ? -int(-x + 0.5) : int(x + 0.5) }
function prow(cy, ry, a, r) { return cy - rnd(ry * r * cos(a * 3.14159265358979 / 180) / 100) }
function pcol(cx, rx, a, r) { return cx + rnd(rx * r * sin(a * 3.14159265358979 / 180) / 100) }'

# polar_to_cell ANGLE_DEG RADIUS_PCT CY CX RY RX → "row col"
polar_to_cell() {
    awk -v a="$1" -v r="$2" -v cy="$3" -v cx="$4" -v ry="$5" -v rx="$6" \
        "$_RADAR_AWK"'
        BEGIN { printf "%d %d\n", prow(cy, ry, a, r), pcol(cx, rx, a, r) }'
}

# radar_beam_table CY CX RY RX → one line per beam step: "idx row col row col …"
radar_beam_table() {
    awk -v cy="$1" -v cx="$2" -v ry="$3" -v rx="$4" -v n="$RADAR_STEPS" \
        "$_RADAR_AWK"'
        BEGIN {
            for (i = 0; i < n; i++) {
                a = i * 360 / n; line = ""; delete seen
                for (s = 1; s <= rx; s++) {
                    r = s * 100 / rx; row = prow(cy, ry, a, r); col = pcol(cx, rx, a, r)
                    k = row "," col
                    if (!(k in seen)) { seen[k] = 1; line = line row " " col " " }
                }
                print i, line
            }
        }'
}

# radar_ring_cells CY CX RY RX → "row col" cells of the 3 range rings
radar_ring_cells() {
    awk -v cy="$1" -v cx="$2" -v ry="$3" -v rx="$4" "$_RADAR_AWK"'
        BEGIN {
            for (q = 1; q <= 3; q++)
                for (a = 0; a < 360; a += 2)
                    print prow(cy, ry, a, q * 100 / 3), pcol(cx, rx, a, q * 100 / 3)
        }'
}

# ---------------------------------------------------------------------------
# Device table
# ---------------------------------------------------------------------------
DEV_IP=(); DEV_MAC=(); DEV_HN=(); DEV_VENDOR=(); DEV_NEW=()
DEV_ROW=(); DEV_COL=(); DEV_STEP=()
RADAR_LABELS="123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

radar_demo_devices() {
    cat <<'EOF'
192.168.1.1 50:c7:bf:aa:01:01 REACHABLE router.lan
192.168.1.12 3c:22:fb:12:34:56 REACHABLE macbook-air
192.168.1.23 8c:77:12:9a:bc:de REACHABLE galaxy-s23
192.168.1.34 b8:27:eb:11:22:33 REACHABLE pi-hole
192.168.1.45 24:0a:c4:55:66:77 STALE esp-sensor
192.168.1.58 64:09:80:de:ad:01 REACHABLE redmi-note
192.168.1.77 44:65:0d:ab:cd:ef REACHABLE echo-dot
192.168.1.101 d2:5e:99:01:02:03 REACHABLE -
192.168.1.130 a0:f3:c1:77:88:99 DELAY -
192.168.1.201 00:1b:21:3c:4d:5e REACHABLE desktop-pc
EOF
}

# radar_is_new MAC → 0 when the MAC is not in known_devices.txt
radar_is_new() {
    if ((RADAR_DEMO)); then [[ "${1,,}" == d2:5e:99:* ]]; return; fi
    ! grep -qixF -- "$1" "${KNOWN_DEVICES:-$WGP_STATE_DIR/known_devices.txt}" 2>/dev/null
}

# radar_load_devices < "ip mac state hostname" lines  → fills DEV_* arrays
radar_load_devices() {
    local gw ip mac st hn pct
    gw=$(if ((RADAR_DEMO)); then echo 192.168.1.1; else default_gateway; fi)
    DEV_IP=(); DEV_MAC=(); DEV_HN=(); DEV_VENDOR=(); DEV_NEW=()
    DEV_ROW=(); DEV_COL=(); DEV_STEP=()
    local ang
    while read -r ip mac st hn; do
        [[ -z "$ip" || -z "$mac" ]] && continue
        ang=$(mac_angle "$mac")
        pct=$(blip_radius_pct "$ip" "$gw")
        DEV_IP+=("$ip"); DEV_MAC+=("$mac"); DEV_HN+=("${hn:--}")
        DEV_VENDOR+=("$(oui_lookup "$mac")")
        if radar_is_new "$mac"; then DEV_NEW+=(1); else DEV_NEW+=(0); fi
        read -r r c <<<"$(polar_to_cell "$ang" "$pct" "$CY" "$CX" "$RY" "$RX")"
        DEV_ROW+=("$r"); DEV_COL+=("$c")
        DEV_STEP+=($((ang * RADAR_STEPS / 360)))
    done
}

# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------
BUF=""
declare -A RING=()
BEAM=()
CY=0; CX=0; RY=0; RX=0; LEG_COL=0; LEG_W=0; FOOT_ROW=0

radar_put() { BUF+=$'\e['"$1;$2"'H'"$3"; }          # row col text → BUF

# Pick geometry for the current terminal and rebuild the static tables
radar_setup_geometry() {
    local cols rows group margin r c idx rest
    cols=$(term_cols); rows=$(term_rows)
    RY=$(((rows - 6) / 2)); ((RY > 10)) && RY=10; ((RY < 4)) && RY=4
    RX=$((RY * 2))
    LEG_W=$((cols - (2 * RX + 1) - 6)); ((LEG_W > 60)) && LEG_W=60
    ((LEG_W < 24)) && LEG_W=0
    group=$((2 * RX + 1)); ((LEG_W > 0)) && group=$((group + 4 + LEG_W))
    margin=$(((cols - group) / 2)); ((margin < 1)) && margin=1
    CX=$((margin + RX + 1)); CY=$((3 + RY))
    LEG_COL=$((margin + 2 * RX + 1 + 4 + 1))
    FOOT_ROW=$((CY + RY + 3))

    RING=()
    while read -r r c; do RING["$r,$c"]="·"; done < <(radar_ring_cells "$CY" "$CX" "$RY" "$RX")
    RING["$CY,$CX"]="+"
    BEAM=()
    while read -r idx rest; do BEAM[idx]="$rest"; done < <(radar_beam_table "$CY" "$CX" "$RY" "$RX")
}

radar_draw_static() {
    local k r c
    BUF=""
    for k in "${!RING[@]}"; do
        r=${k%,*}; c=${k#*,}
        radar_put "$r" "$c" "$C_GRAY${RING[$k]}$C_RESET"
    done
    radar_put 1 2 "${C_BOLD}${C_CYAN}WiFi Guard Pro${C_RESET}${C_GRAY} — LAN radar$( ((RADAR_DEMO)) && printf '  [demo]')${C_RESET}"
    radar_put $((CY - RY - 1)) "$CX" "${C_GRAY}N${C_RESET}"
    radar_put $((CY + RY + 1)) "$CX" "${C_GRAY}S${C_RESET}"
    radar_put "$CY" $((CX - RX - 2)) "${C_GRAY}W${C_RESET}"
    radar_put "$CY" $((CX + RX + 2)) "${C_GRAY}E${C_RESET}"
    printf '%s' "$BUF"
}

radar_beam_line() {   # radar_beam_line STEP COLOR GLYPH  (empty glyph = erase)
    local -a p; local i key ch
    read -ra p <<<"${BEAM[$1]}"
    for ((i = 0; i + 1 < ${#p[@]}; i += 2)); do
        if [[ -n "$3" ]]; then
            radar_put "${p[i]}" "${p[i+1]}" "$2$3$C_RESET"
        else
            key="${p[i]},${p[i+1]}"; ch="${RING[$key]:-}"
            if [[ -n "$ch" ]]; then radar_put "${p[i]}" "${p[i+1]}" "$C_GRAY$ch$C_RESET"
            else radar_put "${p[i]}" "${p[i+1]}" " "; fi
        fi
    done
}

# radar_blip_style AGE IS_NEW → ANSI colour for a blip that the beam passed AGE steps ago
radar_blip_style() {
    local age=$1 new=$2
    [[ -z "$C_RESET" ]] && return 0
    if ((new)); then
        if   ((age < 3));  then printf '\e[1;38;5;231m'
        elif ((age < 21)); then printf '\e[1;38;5;214m'
        elif ((age < 46)); then printf '\e[38;5;178m'
        else printf '\e[38;5;136m'; fi
    else
        if   ((age < 3));  then printf '\e[1;38;5;231m'
        elif ((age < 21)); then printf '\e[38;5;46m'
        elif ((age < 46)); then printf '\e[38;5;34m'
        else printf '\e[38;5;34m'; fi
    fi
}

radar_draw_blips() {   # radar_draw_blips CURRENT_STEP → appends to BUF
    local i age lab
    for i in "${!DEV_IP[@]}"; do
        ((i >= ${#RADAR_LABELS})) && break
        age=$(((($1 - DEV_STEP[i]) % RADAR_STEPS + RADAR_STEPS) % RADAR_STEPS))
        lab=${RADAR_LABELS:i:1}
        radar_put "${DEV_ROW[i]}" "${DEV_COL[i]}" "$(radar_blip_style "$age" "${DEV_NEW[i]}")$lab$C_RESET"
    done
}

radar_draw_legend() {
    local r=4 i n=${#DEV_IP[@]} new hw tag
    ((LEG_W > 0)) || return 0
    BUF=""
    hw=$((LEG_W - 42)); ((hw < 0)) && hw=0; ((hw > 18)) && hw=18
    radar_put 2 "$LEG_COL" "$C_BOLD$(printf '%-2s %-15s %-*.*s %-16s' '#' IP "$hw" "$hw" HOST VENDOR)$C_RESET$(printf '\e[K')"
    for ((i = 0; i < n && i < ${#RADAR_LABELS}; i++)); do
        new=""; ((DEV_NEW[i])) && new="${C_ORANGE}★ NEW${C_RESET}"
        tag=$(printf '%-2s %-15s %-*.*s %-16.16s' "${RADAR_LABELS:i:1}" "${DEV_IP[i]}" "$hw" "$hw" "${DEV_HN[i]}" "${DEV_VENDOR[i]}")
        radar_put $((r + i)) "$LEG_COL" "$tag $new$(printf '\e[K')"
    done
    # blank the rows left over from a previous, longer list
    for ((i = n; i < ${#RADAR_LABELS} && r + i < FOOT_ROW - 1; i++)); do
        radar_put $((r + i)) "$LEG_COL" "$(printf '\e[K')"
    done
    ((n > ${#RADAR_LABELS})) && radar_put $((r + ${#RADAR_LABELS})) "$LEG_COL" "$C_GRAY+$((n - ${#RADAR_LABELS})) more$C_RESET"
    printf '%s' "$BUF"
}

radar_draw_footer() {   # radar_draw_footer SCAN_STATE_TEXT
    local nnew=0 n
    for n in "${DEV_NEW[@]}"; do ((nnew += n)); done
    BUF=""
    radar_put "$FOOT_ROW" 2 "${C_GRAY}q quit  │  ${#DEV_IP[@]} devices  │  ${C_ORANGE}★ $nnew new${C_GRAY}  │  $1${C_RESET}$(printf '\e[K')"
    printf '%s' "$BUF"
}

# ---------------------------------------------------------------------------
# Background scanning
# ---------------------------------------------------------------------------
SCAN_FILE=""; SCAN_PID=""; SCAN_LAST=0

radar_scan_start() {
    if ((RADAR_DEMO)); then
        radar_demo_devices > "$SCAN_FILE"; SCAN_PID=""; return 0
    fi
    ( lan_devices > "$SCAN_FILE.tmp" 2>/dev/null; mv -f "$SCAN_FILE.tmp" "$SCAN_FILE" ) &
    SCAN_PID=$!
}

radar_cleanup() {
    trap - EXIT INT TERM WINCH
    [[ -n "$SCAN_PID" ]] && kill "$SCAN_PID" 2>/dev/null
    rm -f "$SCAN_FILE" "$SCAN_FILE.tmp"
    cur_show; [[ -t 0 ]] && stty echo 2>/dev/null
    scr_alt_off
}

# radar_run [max_frames]   (0 = until q)
radar_run() {
    local max_frames="${1:-0}" frame=0 step=0 key scanning=1 status resized=0
    SCAN_FILE=$(mktemp "${TMPDIR:-/tmp}/wgp-radar.XXXXXX") || return 1
    SCAN_LAST=$SECONDS
    trap radar_cleanup EXIT
    trap 'exit 130' INT TERM
    trap 'resized=1' WINCH
    scr_alt_on; cur_hide; [[ -t 0 ]] && stty -echo 2>/dev/null
    scr_clear
    radar_setup_geometry
    radar_draw_static
    : > "$SCAN_FILE"
    radar_scan_start
    ((RADAR_DEMO)) && { radar_load_devices < "$SCAN_FILE"; scanning=0; SCAN_LAST=$SECONDS; radar_draw_legend; }

    while :; do
        if ((resized)); then
            resized=0; scr_clear; radar_setup_geometry
            radar_load_devices < "$SCAN_FILE"; radar_draw_static; radar_draw_legend
        fi
        # finished background scan?
        if [[ -n "$SCAN_PID" ]] && ! kill -0 "$SCAN_PID" 2>/dev/null; then
            wait "$SCAN_PID" 2>/dev/null; SCAN_PID=""
            radar_load_devices < "$SCAN_FILE"; radar_draw_legend
            scanning=0; SCAN_LAST=$SECONDS
            log_info radar "Radar scan: ${#DEV_IP[@]} devices"
        elif [[ -z "$SCAN_PID" ]] && ((!RADAR_DEMO && SECONDS - SCAN_LAST >= RADAR_RESCAN_SEC)); then
            radar_scan_start; scanning=1
        fi

        # beam: bright head + two fading trail lines, erase the oldest
        BUF=""
        radar_beam_line $(((step + RADAR_STEPS - 3) % RADAR_STEPS)) "" ""
        local c1="" c2="" c3=""
        [[ -n "$C_RESET" ]] && { c1=$'\e[38;5;22m'; c2=$'\e[38;5;34m'; c3=$'\e[1;38;5;46m'; }
        radar_beam_line $(((step + RADAR_STEPS - 2) % RADAR_STEPS)) "$c1" "░"
        radar_beam_line $(((step + RADAR_STEPS - 1) % RADAR_STEPS)) "$c2" "▒"
        radar_beam_line "$step" "$c3" "▓"
        [[ -z "$C_RESET" ]] && radar_beam_line "$step" "" "#"
        radar_draw_blips "$step"
        printf '%s' "$BUF"

        if ((scanning)); then status="scanning…"
        elif ((RADAR_DEMO)); then status="demo data"
        else status="next scan in $((RADAR_RESCAN_SEC - (SECONDS - SCAN_LAST)))s"; fi
        ((frame % 8 == 0)) && radar_draw_footer "$status"

        step=$(((step + 1) % RADAR_STEPS)); ((frame++))
        ((max_frames > 0 && frame >= max_frames)) && break
        if [[ -t 0 ]]; then
            if read -rsn1 -t "$RADAR_FRAME" key; then
                case "$key" in q|Q) break ;; esac
            fi
        else
            sleep "$RADAR_FRAME"
        fi
    done
    radar_cleanup
}

radar_usage() {
    echo "Usage: bash radar.sh [--demo] [--frames N] [--help]"
    echo "  --demo      fake devices, no network"
    echo "  --frames N  draw N frames then exit"
    echo "  q           quit (Ctrl-C also restores the terminal)"
}

if wgp_is_main; then
    frames=0
    while (($#)); do
        case "$1" in
            --demo)   RADAR_DEMO=1 ;;
            --frames) shift; frames="${1:-}"; [[ "$frames" =~ ^[0-9]+$ ]] || { msg_err "--frames needs a number, e.g. --frames 50"; exit 2; } ;;
            -h|--help) radar_usage; exit 0 ;;
            *) msg_warn "Unknown option: $1"; radar_usage; exit 2 ;;
        esac
        shift
    done
    if (($(term_rows) < 14 || $(term_cols) < 50)); then
        msg_warn "Terminal too small for the radar (need at least 50x14)."
        exit 1
    fi
    if ((!RADAR_DEMO)) && [[ -z "$(subnet_prefix)" ]]; then
        msg_warn "No IPv4 network to scan. Try: bash radar.sh --demo"
        exit 1
    fi
    log_info radar "Radar started (demo=$RADAR_DEMO)"
    radar_run "$frames"
fi
