#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ Graphical interface (runs in your web browser)
#  modules/11-gui/gui.sh
#
#  A polished local web app: live connection health, one-click diagnosis with
#  plain-language fixes, every tool as a button with live output, and your
#  saved reports. No terminal skills needed.
#  • Listens on 127.0.0.1 only (this computer), secret link, tools are whitelisted
#  • Needs python3 (standard library only)
#
#  Usage:  bash gui.sh [start|stop|status|url] [--no-open]
# =============================================================================
GUI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/ui_kit.sh
source "$GUI_DIR/../../lib/ui_kit.sh"

GUI_PORT="${GUI_PORT:-47653}"
GUI_PID_FILE="$WGP_STATE_DIR/gui.pid"
GUI_URL_FILE="$WGP_STATE_DIR/gui.url"

gui_running() {
    local pid; pid=$(cat "$GUI_PID_FILE" 2>/dev/null)
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null || return 1
    [[ ! -r "/proc/$pid/cmdline" ]] || tr '\0' ' ' < "/proc/$pid/cmdline" | grep -q 'server\.py'
}

gui_open() {   # gui_open URL → open it in the default browser (Linux, WSL or macOS)
    local url=$1
    if   grep -qi microsoft /proc/version 2>/dev/null && has_cmd explorer.exe; then explorer.exe "$url" >/dev/null 2>&1 || true
    elif has_cmd wslview;  then wslview "$url" >/dev/null 2>&1
    elif has_cmd xdg-open; then xdg-open "$url" >/dev/null 2>&1 &
    elif has_cmd open;     then open "$url" >/dev/null 2>&1
    else return 1; fi
}

gui_start() {
    local open=1 a
    for a in "$@"; do [[ $a == --no-open ]] && open=0; done
    has_cmd python3 || { msg_err "python3 is needed for the graphical interface:  sudo apt install python3"; return 1; }
    if ! gui_running; then
        local token url
        token=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
        rm -f "$GUI_URL_FILE"
        WGP_ROOT="$WGP_ROOT" WGP_STATE_DIR="$WGP_STATE_DIR" GUI_PORT="$GUI_PORT" GUI_TOKEN="$token" \
        WGP_PING_TARGET="${PING_TARGETS%% *}" WGP_WARN_MS="$LATENCY_WARN_MS" WGP_BAD_MS="$LATENCY_BAD_MS" \
        WGP_REPORT_DIR="$REPORT_DIR" WGP_VERSION="$WGP_VERSION" \
            nohup python3 "$GUI_DIR/server.py" >"$WGP_STATE_DIR/gui.log" 2>&1 &
        echo $! > "$GUI_PID_FILE"
        local i
        for i in {1..40}; do [[ -s "$GUI_URL_FILE" ]] && break; sleep 0.15; done
        if ! gui_running || [[ ! -s "$GUI_URL_FILE" ]]; then
            msg_err "The interface did not start. Port $GUI_PORT busy? (set GUI_PORT)  Log: $WGP_STATE_DIR/gui.log"
            tail -3 "$WGP_STATE_DIR/gui.log" 2>/dev/null; rm -f "$GUI_PID_FILE"; return 1
        fi
        url=$(cat "$GUI_URL_FILE"); log_info gui "Started: port $GUI_PORT"
    fi
    url=$(cat "$GUI_URL_FILE")
    msg_ok "WiFi Guard Pro interface is running"
    kv "Open" "${C_CYAN}${url}${C_RESET}"
    if ((open)); then gui_open "$url" || msg_info "Open the link above in your browser."; fi
    msg_info "Stop it with:  wifiguard --gui stop"
}

gui_stop() {
    if gui_running; then
        kill "$(cat "$GUI_PID_FILE")" 2>/dev/null
        rm -f "$GUI_PID_FILE" "$GUI_URL_FILE"; log_info gui "Stopped"; msg_ok "Interface stopped (the link no longer works)"
    else rm -f "$GUI_PID_FILE" "$GUI_URL_FILE"; msg_warn "The interface is not running"; fi
}

gui_status() {
    if gui_running; then msg_ok "Running"; kv "Open" "$(cat "$GUI_URL_FILE" 2>/dev/null)"
    else msg_warn "Not running (start it with: wifiguard --gui)"; return 1; fi
}

if wgp_is_main; then
    case "${1:-start}" in
        start|--no-open) gui_start "$@" ;;
        stop)   gui_stop ;;
        status) gui_status ;;
        url)    gui_running && cat "$GUI_URL_FILE" || exit 1 ;;
        *)      echo "Usage: $0 start|stop|status|url [--no-open]"; exit 1 ;;
    esac
fi
