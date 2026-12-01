#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — lib/ui_kit.sh
#  ANSI drawing primitives: sparklines, progress bars, badges, boxes, banner.
#  Used by the live dashboard and the colored CLI output.
# =============================================================================
[[ -n "${WGP_UIKIT_LOADED:-}" ]] && return 0
WGP_UIKIT_LOADED=1
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

SPARK_CHARS=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)

# sparkline v1 v2 v3 ...  → ▁▃▅█  (auto-scaled to the max value)
sparkline() {
    (($# == 0)) && return
    awk -v chars="▁ ▂ ▃ ▄ ▅ ▆ ▇ █" 'BEGIN{
        n=split(chars, c, " "); max=0
        for (i=1; i<ARGC; i++) if (ARGV[i]+0 > max) max=ARGV[i]+0
        out=""
        for (i=1; i<ARGC; i++) {
            v=ARGV[i]+0
            idx = (max > 0) ? int(v/max*(n-1)+0.5)+1 : 1
            if (idx > n) idx=n
            out = out c[idx]
        }
        printf "%s", out
    }' "$@"
}

# progress_bar PERCENT WIDTH [color]  → ████████░░░░ 66%
progress_bar() {
    local pct="${1:-0}" width="${2:-30}" color="${3:-}"
    pct=${pct%.*}; ((pct < 0)) && pct=0; ((pct > 100)) && pct=100
    if [[ -z "$color" ]]; then
        if   ((pct >= 90)); then color="$C_RED"
        elif ((pct >= 70)); then color="$C_YELLOW"
        else color="$C_GREEN"; fi
    fi
    local filled=$((pct * width / 100)) empty
    empty=$((width - filled))
    printf '%s' "$color"
    ((filled > 0)) && printf '█%.0s' $(seq 1 "$filled")
    printf '%s' "$C_GRAY"
    ((empty > 0)) && printf '░%.0s' $(seq 1 "$empty")
    printf '%s %3d%%' "$C_RESET" "$pct"
}

# score_bar SCORE WIDTH → bar where high is good (green)
score_bar() {
    local s="${1:-0}" w="${2:-30}" color
    if   ((s >= 80)); then color="$C_GREEN"
    elif ((s >= 50)); then color="$C_YELLOW"
    else color="$C_RED"; fi
    progress_bar "$s" "$w" "$color"
}

# badge TEXT COLOR_BG_CODE  → colored pill
badge() {
    local text="$1" bg="${2:-28}"
    if [[ -n "$C_RESET" ]]; then
        printf '\e[48;5;%sm\e[38;5;16m\e[1m %s \e[0m' "$bg" "$text"
    else
        printf '[%s]' "$text"
    fi
}
badge_ok()   { badge "$1" 84; }
badge_warn() { badge "$1" 221; }
badge_bad()  { badge "$1" 203; }

# signal_bars PERCENT → ▂▄▆█ style (4 bars)
signal_bars() {
    local p="${1:-0}" bars="" i
    local glyphs=(▂ ▄ ▆ █)
    for i in 0 1 2 3; do
        if ((p > i * 25)); then bars+="${C_GREEN}${glyphs[i]}"
        else bars+="${C_GRAY}${glyphs[i]}"; fi
    done
    printf '%s%s' "$bars" "$C_RESET"
}

# Cursor / screen control
cur_hide()  { tput civis 2>/dev/null || printf '\e[?25l'; }
cur_show()  { tput cnorm 2>/dev/null || printf '\e[?25h'; }
cur_move()  { printf '\e[%d;%dH' "$1" "$2"; }   # row col (1-based)
scr_clear() { printf '\e[2J\e[H'; }
scr_alt_on()  { tput smcup 2>/dev/null || true; }
scr_alt_off() { tput rmcup 2>/dev/null || true; }
term_cols() { tput cols 2>/dev/null || echo 80; }
term_rows() { tput lines 2>/dev/null || echo 24; }

# repeat CHAR N
repeat_char() { local i; for ((i = 0; i < $2; i++)); do printf '%s' "$1"; done; }

# Strip ANSI escapes (for width calculations)
strip_ansi() { sed -r 's/\x1B\[[0-9;?]*[a-zA-Z]//g'; }

# box_top/box_line/box_bottom WIDTH TITLE — rounded panel frames
box_top() {
    local w="$1" title="${2:-}" tlen
    tlen=${#title}
    printf '%s╭─' "$C_BLUE"
    if [[ -n "$title" ]]; then
        printf '%s%s %s %s' "$C_BOLD" "$C_CYAN" "$title" "$C_RESET$C_BLUE"
        repeat_char '─' $((w - tlen - 5))
    else
        repeat_char '─' $((w - 3))
    fi
    printf '╮%s' "$C_RESET"
}
box_line() {   # box_line WIDTH "content (may contain ANSI)"
    local w="$1" content="$2" visible pad
    visible=$(printf '%s' "$content" | strip_ansi)
    pad=$((w - 4 - ${#visible})); ((pad < 0)) && pad=0
    printf '%s│%s %s%*s %s│%s' "$C_BLUE" "$C_RESET" "$content" "$pad" "" "$C_BLUE" "$C_RESET"
}
box_bottom() {
    printf '%s╰' "$C_BLUE"; repeat_char '─' $(($1 - 2)); printf '╯%s' "$C_RESET"
}

# Big gradient ASCII banner
wgp_banner() {
    local colors=(51 45 39 33 27 63) i=0 line
    while IFS= read -r line; do
        if [[ -n "$C_RESET" ]]; then
            printf '\e[1m\e[38;5;%sm%s\e[0m\n' "${colors[i % 6]}" "$line"
        else
            printf '%s\n' "$line"
        fi
        ((i++))
    done <<'EOF'
 ██╗    ██╗██╗███████╗██╗     ██████╗ ██╗   ██╗ █████╗ ██████╗ ██████╗
 ██║    ██║██║██╔════╝██║    ██╔════╝ ██║   ██║██╔══██╗██╔══██╗██╔══██╗
 ██║ █╗ ██║██║█████╗  ██║    ██║  ███╗██║   ██║███████║██████╔╝██║  ██║
 ██║███╗██║██║██╔══╝  ██║    ██║   ██║██║   ██║██╔══██║██╔══██╗██║  ██║
 ╚███╔███╔╝██║██║     ██║    ╚██████╔╝╚██████╔╝██║  ██║██║  ██║██████╔╝
  ╚══╝╚══╝ ╚═╝╚═╝     ╚═╝     ╚═════╝  ╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝╚═════╝
EOF
    printf '%s                    ── P R O ──  v%s  •  Network Monitoring Suite%s\n' \
        "$C_MAGENTA" "$WGP_VERSION" "$C_RESET"
}

# Small one-line spinner for long operations: spin_run "message" cmd args...
spin_run() {
    local msg="$1"; shift
    local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏) i=0 out rc
    out=$(mktemp)
    "$@" >"$out" 2>&1 &
    local pid=$!
    if [[ -t 1 ]]; then
        cur_hide
        while kill -0 "$pid" 2>/dev/null; do
            printf '\r%s%s%s %s' "$C_CYAN" "${frames[i++ % 10]}" "$C_RESET" "$msg"
            sleep 0.1
        done
        printf '\r\e[K'
        cur_show
    fi
    wait "$pid"; rc=$?
    cat "$out"; rm -f "$out"
    return "$rc"
}
