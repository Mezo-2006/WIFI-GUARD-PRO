#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — VISUALS : ★ Network Weather
#  modules/07-visuals/weather.sh
#
#  • Turns the connection-quality score (0-100) into a weather report:
#      ☀ Clear (>=85)  ⛅ Partly cloudy (70-84)  ☁ Cloudy (55-69)
#      🌧 Rain (40-54)  ⛈ Storm (<40 or offline)
#  • Uses the newest score from logs/history.csv, or a quick live ping
#  • "Forecast": sparkline of the last 24 history scores + a trend sentence
#    (improving / stable / getting worse: mean of 1st half vs 2nd half)
#  • weather_line SCORE → compact "☀ Clear 92" for the dashboard header
#
#  Usage (standalone):  bash weather.sh [--line SCORE | SCORE | --help]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"
# shellcheck source=../01-connectivity/connectivity.sh
source "$WGP_MODULES/01-connectivity/connectivity.sh"
# shellcheck source=../05-reporting/logger.sh
source "$WGP_MODULES/05-reporting/logger.sh"

WEATHER_HISTORY_POINTS=24
WEATHER_TREND_DELTA=5     # mean change (score points) that counts as a trend

# weather_band SCORE → clear | partly | cloudy | rain | storm   (non-numeric = storm)
weather_band() {
    local s="${1:-}"
    s=${s%.*}
    if ! [[ "$s" =~ ^[0-9]+$ ]]; then echo storm; return 0; fi
    if   ((s >= 85)); then echo clear
    elif ((s >= 70)); then echo partly
    elif ((s >= 55)); then echo cloudy
    elif ((s >= 40)); then echo rain
    else echo storm; fi
}

# weather_label SCORE → "Clear" | "Partly cloudy" | "Cloudy" | "Rain" | "Storm"
weather_label() {
    case "$(weather_band "$1")" in
        clear)  echo "Clear" ;;
        partly) echo "Partly cloudy" ;;
        cloudy) echo "Cloudy" ;;
        rain)   echo "Rain" ;;
        *)      echo "Storm" ;;
    esac
}

# weather_glyph SCORE → ☀ | ⛅ | ☁ | 🌧 | ⛈
weather_glyph() {
    case "$(weather_band "$1")" in
        clear)  echo "☀" ;;
        partly) echo "⛅" ;;
        cloudy) echo "☁" ;;
        rain)   echo "🌧" ;;
        *)      echo "⛈" ;;
    esac
}

# weather_color SCORE → ANSI colour for the band
weather_color() {
    case "$(weather_band "$1")" in
        clear)  printf '%s' "$C_YELLOW" ;;
        partly) printf '%s' "$C_ORANGE" ;;
        cloudy) printf '%s' "$C_GRAY" ;;
        rain)   printf '%s' "$C_BLUE" ;;
        *)      printf '%s' "$C_MAGENTA" ;;
    esac
}

# weather_icon_lines SCORE → 5 plain ASCII lines (each padded to 16 columns)
weather_icon_lines() {
    case "$(weather_band "$1")" in
        clear)  printf '%-16s\n' '   \  |  /' "    .-'-." ' -- (   ) --' "    '-.-'" '   /  |  \' ;;
        partly) printf '%-16s\n' '    \  /' '  _ /"".-.' '    \_(   ).' '    /(___(__)' '' ;;
        cloudy) printf '%-16s\n' '' '     .--.' '  .-(    ).' ' (___.__)__)' '' ;;
        rain)   printf '%-16s\n' '     .-.' '    (   ).' '   (___(__)' "    ' ' ' '" "   ' ' ' '" ;;
        *)      printf '%-16s\n' '     .-.' '    (   ).' '   (___(__)' '    /_ /_' '     /  /' ;;
    esac
}

# weather_icon SCORE → coloured 5-line ASCII icon followed by "☀ Clear" label line
weather_icon() {
    local line col
    col=$(weather_color "$1")
    while IFS= read -r line; do printf '%s%s%s\n' "$col" "$line" "$C_RESET"; done < <(weather_icon_lines "$1")
    printf '%s%s%s %s%s\n' "$C_BOLD" "$col" "$(weather_glyph "$1")" "$(weather_label "$1")" "$C_RESET"
}

# weather_line SCORE → "☀ Clear 92" (one line, coloured)
weather_line() {
    local s="${1:-}" col num=""
    col=$(weather_color "$s")
    s=${s%.*}
    [[ "$s" =~ ^[0-9]+$ ]] && num=" $s"
    printf '%s%s %s%s%s' "$col" "$(weather_glyph "$1")" "$(weather_label "$1")" "$num" "$C_RESET"
}

# weather_trend v1 v2 … → improving | stable | worse | unknown (fewer than 4 values)
#   mean of the first half vs mean of the second half (middle value ignored if odd)
weather_trend() {
    awk -v d="$WEATHER_TREND_DELTA" 'BEGIN {
        n = ARGC - 1
        if (n < 4) { print "unknown"; exit }
        h = int(n / 2)
        for (i = 1; i <= h; i++)       a += ARGV[i]
        for (i = n - h + 1; i <= n; i++) b += ARGV[i]
        delta = b / h - a / h
        if (delta >= d) print "improving"
        else if (delta <= -d) print "worse"
        else print "stable"
    }' "$@"
}

# weather_trend_text CODE → one sentence
weather_trend_text() {
    case "$1" in
        improving) echo "Improving — conditions have been getting better over the recent samples." ;;
        stable)    echo "Stable — no meaningful change over the recent samples." ;;
        worse)     echo "Getting worse — quality has been dropping over the recent samples." ;;
        *)         echo "Not enough history yet for a forecast (need at least 4 samples; run: bash modules/05-reporting/logger.sh --record)." ;;
    esac
}

# weather_live_score → quality score from a quick ping of the first target ("" if no ping)
weather_live_score() {
    has_cmd ping || return 1
    local sent recv loss mn avg mx mdev
    read -r sent recv loss mn avg mx mdev <<<"$(ping_target "${PING_TARGETS%% *}")"
    quality_score "${avg:--}" "${loss:-100}" "${mdev:-0}"
}

weather_show() {
    local -a hist=(); local score src="latest history sample" line i
    mapfile -t hist < <(history_column score "$WEATHER_HISTORY_POINTS")
    if ((${#hist[@]} > 0)); then
        score=${hist[${#hist[@]} - 1]}
    else
        src="live ping"
        if ! score=$(weather_live_score); then
            msg_warn "ping is not installed — install it with: sudo apt install iputils-ping"
            score=0
        fi
    fi
    section "Network Weather  •  $(now_ts)"
    echo
    local -a icon=() right=()
    mapfile -t icon < <(weather_icon "$score")
    right[1]="${C_GRAY}Score     ${C_RESET}${score}/100  ${C_GRAY}($src)${C_RESET}"
    if ((${#hist[@]} > 0)); then
        right[2]="${C_GRAY}Forecast  ${C_RESET}$(sparkline "${hist[@]}")  ${C_GRAY}(last ${#hist[@]} samples)${C_RESET}"
    fi
    right[3]="${C_GRAY}Trend     ${C_RESET}$(weather_trend_text "$(weather_trend "${hist[@]}")")"
    for i in "${!icon[@]}"; do
        printf '  %s   %s\n' "${icon[i]}" "${right[i]:-}"
    done
    echo
    log_info weather "score=$score $(weather_label "$score")"
}

if wgp_is_main; then
    case "${1:-}" in
        -h|--help) echo "Usage: bash weather.sh [--line SCORE | SCORE]" ;;
        --line)    weather_line "${2:-}"; echo ;;
        "")        weather_show ;;
        *)         weather_icon "$1" ;;
    esac
fi
