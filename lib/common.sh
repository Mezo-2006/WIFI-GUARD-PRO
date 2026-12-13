#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — lib/common.sh
#  Shared helpers used by every module: paths, colors, config loading,
#  logging, dependency checks, formatting helpers.
#  This file is meant to be *sourced*, never executed directly.
# =============================================================================

# Guard against double-sourcing
[[ -n "${WGP_COMMON_LOADED:-}" ]] && return 0
WGP_COMMON_LOADED=1

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
WGP_ROOT="${WGP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
WGP_VERSION="1.1.0"
WGP_NAME="WiFi Guard Pro"
WGP_MODULES="$WGP_ROOT/modules"
WGP_CONFIG_DEFAULT="$WGP_ROOT/config/wifiguard.conf"
WGP_CONFIG_USER="${XDG_CONFIG_HOME:-$HOME/.config}/wifiguard/wifiguard.conf"
WGP_STATE_DIR="${WGP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/wifiguard}"

# UTF-8 is needed so ${#string} counts characters (box drawing, sparklines)
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *UTF-8*|*utf8*|*UTF8*|*utf-8*) ;;
    *) export LC_CTYPE=C.UTF-8 ;;
esac

# ---------------------------------------------------------------------------
# Colors (disabled automatically when stdout is not a terminal or NO_COLOR set)
# ---------------------------------------------------------------------------
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RESET=$'\e[0m';  C_BOLD=$'\e[1m';  C_DIM=$'\e[2m'
    C_RED=$'\e[38;5;203m';   C_GREEN=$'\e[38;5;84m';  C_YELLOW=$'\e[38;5;221m'
    C_BLUE=$'\e[38;5;75m';   C_CYAN=$'\e[38;5;87m';   C_MAGENTA=$'\e[38;5;177m'
    C_GRAY=$'\e[38;5;245m';  C_WHITE=$'\e[38;5;255m'; C_ORANGE=$'\e[38;5;215m'
else
    C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""
    C_BLUE=""; C_CYAN=""; C_MAGENTA=""; C_GRAY=""; C_WHITE=""; C_ORANGE=""
fi

# ---------------------------------------------------------------------------
# Configuration (defaults → project config → user config)
# ---------------------------------------------------------------------------
PING_TARGETS="8.8.8.8 1.1.1.1 9.9.9.9"
DNS_TEST_HOST="google.com"
HTTP_TEST_URL="http://connectivitycheck.gstatic.com/generate_204"
PING_COUNT=4
PING_TIMEOUT=2
LATENCY_WARN_MS=100
LATENCY_BAD_MS=250
LOSS_WARN_PCT=5
INTERFACE=""                 # empty = auto-detect default-route interface
DASHBOARD_REFRESH=2
DATA_CAP_GB=0                # 0 = no cap
DATA_CAP_RESET_DAY=1
WATCH_INTERVAL=10
NOTIFY=1
THEME="cyber"
REPORT_DIR="$WGP_ROOT/reports"
LOG_DIR="$WGP_ROOT/logs"
SPEEDTEST_URL="https://speed.cloudflare.com/__down?bytes=10000000"
SPEEDTEST_UP_URL="https://speed.cloudflare.com/__up"
PUBLIC_IP_URL="https://ipinfo.io/json"
LOG_MAX_KB=512
AGENT_PROVIDER="gemini"               # gemini | huggingface | groq | openrouter | ollama | anthropic
AGENT_MODEL=""                        # empty = provider default (gemini-flash-latest)
AGENT_DEEP_MODEL=""                   # empty = provider default (gemini-pro-latest), used by /deep
AGENT_EFFORT="low"                    # low = fastest; medium/high = more thorough
AGENT_MAX_TOKENS=1024
AGENT_SHARE_IDENTIFIERS=0             # 1 = send public IP / SSID / full MACs to the API

wgp_load_config() {
    # shellcheck source=/dev/null
    [[ -f "$WGP_CONFIG_DEFAULT" ]] && source "$WGP_CONFIG_DEFAULT"
    # shellcheck source=/dev/null
    [[ -f "$WGP_CONFIG_USER" ]] && source "$WGP_CONFIG_USER"
    # Relative paths in config are relative to the project root
    [[ "$REPORT_DIR" != /* ]] && REPORT_DIR="$WGP_ROOT/$REPORT_DIR"
    [[ "$LOG_DIR"    != /* ]] && LOG_DIR="$WGP_ROOT/$LOG_DIR"
    mkdir -p "$REPORT_DIR" "$LOG_DIR" "$WGP_STATE_DIR" 2>/dev/null || true
    WGP_LOG_FILE="$LOG_DIR/wifiguard.log"
    WGP_HISTORY_CSV="$LOG_DIR/history.csv"
    WGP_OUTAGE_LOG="$LOG_DIR/outages.log"
}
wgp_load_config

# ---------------------------------------------------------------------------
# Time helpers
# ---------------------------------------------------------------------------
now_ts()    { date '+%Y-%m-%d %H:%M:%S'; }
now_file()  { date '+%Y-%m-%d_%H-%M-%S'; }
now_epoch() { date '+%s'; }

# ---------------------------------------------------------------------------
# Logging — every monitoring operation is recorded with date and time
# ---------------------------------------------------------------------------
log_line() {   # log_line LEVEL MODULE MESSAGE...
    local level="$1" module="$2"; shift 2
    printf '[%s] [%-5s] [%-12s] %s\n' "$(now_ts)" "$level" "$module" "$*" \
        >> "${WGP_LOG_FILE:-/dev/null}" 2>/dev/null || true
}
log_info()  { log_line INFO  "$@"; }
log_warn()  { log_line WARN  "$@"; }
log_error() { log_line ERROR "$@"; }

# ---------------------------------------------------------------------------
# Console output helpers
# ---------------------------------------------------------------------------
msg_ok()   { printf '%s✔%s %s\n'  "$C_GREEN"  "$C_RESET" "$*"; }
msg_warn() { printf '%s⚠%s %s\n'  "$C_YELLOW" "$C_RESET" "$*"; }
msg_err()  { printf '%s✘%s %s\n'  "$C_RED"    "$C_RESET" "$*" >&2; }
msg_info() { printf '%s➜%s %s\n'  "$C_CYAN"   "$C_RESET" "$*"; }
section()  { printf '\n%s%s━━ %s ━━%s\n' "$C_BOLD" "$C_BLUE" "$*" "$C_RESET"; }
kv()       { printf '  %s%-18s%s %s\n' "$C_GRAY" "$1" "$C_RESET" "$2"; }

# ---------------------------------------------------------------------------
# Dependency helpers
# ---------------------------------------------------------------------------
has_cmd() { command -v "$1" >/dev/null 2>&1; }

require_cmds() {   # require_cmds cmd1 cmd2 ... → returns 1 and prints missing
    local missing=() c
    for c in "$@"; do has_cmd "$c" || missing+=("$c"); done
    if ((${#missing[@]})); then
        msg_err "Missing required command(s): ${missing[*]}"
        msg_info "Run: sudo ./install.sh"
        return 1
    fi
}

# ---------------------------------------------------------------------------
# Formatting helpers (pure functions — covered by tests/)
# ---------------------------------------------------------------------------
human_bytes() {    # human_bytes 123456789 → 117.74 MiB
    local b="${1:-0}"
    awk -v b="$b" 'BEGIN{
        split("B KiB MiB GiB TiB PiB", u, " "); i=1
        while (b >= 1024 && i < 6) { b /= 1024; i++ }
        if (i == 1) printf "%d %s", b, u[i]; else printf "%.2f %s", b, u[i]
    }'
}

human_rate() {     # human_rate bytes_per_sec → "1.20 MiB/s"
    printf '%s/s' "$(human_bytes "${1:-0}")"
}

bits_rate() {      # bits_rate bytes_per_sec → "9.60 Mbps"
    awk -v b="${1:-0}" 'BEGIN{
        bits=b*8
        if (bits >= 1e9) printf "%.2f Gbps", bits/1e9
        else if (bits >= 1e6) printf "%.2f Mbps", bits/1e6
        else if (bits >= 1e3) printf "%.1f Kbps", bits/1e3
        else printf "%d bps", bits
    }'
}

human_duration() { # human_duration 3725 → 1h 2m 5s
    local s="${1:-0}" out=""
    (( s >= 86400 )) && out+="$((s/86400))d "; s=$((s%86400))
    (( s >= 3600 ))  && out+="$((s/3600))h ";  s=$((s%3600))
    (( s >= 60 ))    && out+="$((s/60))m ";    s=$((s%60))
    out+="${s}s"
    printf '%s' "$out"
}

is_number() { [[ "$1" =~ ^[0-9]+([.][0-9]+)?$ ]]; }

# Detect the interface that carries the default route (or the configured one)
default_iface() {
    if [[ -n "$INTERFACE" ]]; then printf '%s' "$INTERFACE"; return; fi
    local ifc
    ifc=$(ip route show default 2>/dev/null | awk '/default/ {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
    if [[ -z "$ifc" ]]; then
        ifc=$(ip -o link show up 2>/dev/null | awk -F': ' '$2!="lo"{print $2; exit}' | cut -d@ -f1)
    fi
    printf '%s' "${ifc:-lo}"
}

default_gateway() {
    ip route show default 2>/dev/null | awk '/default/ {print $3; exit}'
}

# Run a module file as standalone script? (true when executed, not sourced)
wgp_is_main() { [[ "${BASH_SOURCE[1]}" == "${0}" ]]; }

# ---------------------------------------------------------------------------
# Optional features: any module script with a "# WGP-FEATURE: --flag | Title"
# header is picked up by the CLI and the menu → "flag|title|path"
# ---------------------------------------------------------------------------
wgp_features() {
    local f line
    for f in "$WGP_MODULES"/*/*.sh; do
        line=$(grep -m1 '^# WGP-FEATURE:' "$f") || continue
        line=${line#*: }
        printf '%s|%s|%s\n' "${line%% |*}" "${line#*| }" "$f"
    done
}
