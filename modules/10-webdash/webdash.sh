#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ Phone Web Dashboard
#  modules/10-webdash/webdash.sh
#
#  Serves a small live status page on the home network. Scan the QR code
#  printed in the terminal with your phone to watch the connection live.
#  • Random secret path (token) – rotates on every start, folder deleted on stop
#  • Static files only (python3 http.server / busybox httpd), no CGI, read-only
#  • A background updater rewrites status.json every WEB_REFRESH seconds
#
#  Usage:  bash webdash.sh start | stop | status | url
# =============================================================================
# shellcheck source=../06-agent/snapshot.sh
source "$(dirname "${BASH_SOURCE[0]}")/../06-agent/snapshot.sh"
# shellcheck source=../02-netinfo/netinfo.sh
source "$(dirname "${BASH_SOURCE[0]}")/../02-netinfo/netinfo.sh"
# shellcheck source=../03-usage/usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/../03-usage/usage.sh"
# shellcheck source=../05-reporting/logger.sh
source "$(dirname "${BASH_SOURCE[0]}")/../05-reporting/logger.sh"

WEB_PORT="${WEB_PORT:-8088}"
WEB_REFRESH="${WEB_REFRESH:-3}"
[[ "$WEB_REFRESH" =~ ^[0-9]+$ ]] && ((WEB_REFRESH >= 1)) || WEB_REFRESH=3
WEBDASH_DIR="$WGP_STATE_DIR/webdash"
WEBDASH_ROOT="$WEBDASH_DIR/www"
WEBDASH_SRC="$(dirname "${BASH_SOURCE[0]}")/www/index.html"
WEBDASH_SERVER_PID="$WGP_STATE_DIR/webdash_server.pid"
WEBDASH_UPDATER_PID="$WGP_STATE_DIR/webdash_updater.pid"
WEBDASH_TOKEN_FILE="$WGP_STATE_DIR/webdash.token"
WEBDASH_PORT_FILE="$WGP_STATE_DIR/webdash.port"

# json_escape STRING → JSON-safe string content (no surrounding quotes)
json_escape() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/\\r}
    s=${s//$'\t'/\\t}
    s=${s//$'\b'/\\b}
    s=${s//$'\f'/\\f}
    printf '%s' "$s"
}

# _wd_num VALUE → the number itself, or null
_wd_num() { if is_number "$1"; then printf '%s' "$1"; else printf 'null'; fi; }

# _wd_arr "1,2,3" → [1,2,3]  (non-numeric items are dropped)
_wd_arr() {
    local item out="" IFS=','
    for item in $1; do
        is_number "$item" && out+="${out:+,}$item"
    done
    printf '[%s]' "$out"
}

# webdash_json  (stdin: key=value lines) → one-line JSON document. No jq needed.
webdash_json() {
    local kv; kv=$(cat)
    local k_status k_grade k_host k_time k_ver k_iface
    k_status=$(kv_get status <<<"$kv"); k_grade=$(kv_get grade <<<"$kv")
    k_host=$(kv_get hostname <<<"$kv"); k_time=$(kv_get time <<<"$kv")
    k_ver=$(kv_get version <<<"$kv");   k_iface=$(kv_get iface <<<"$kv")
    printf '{"status":"%s","latency_ms":%s,"jitter_ms":%s,"loss_pct":%s,"score":%s,"grade":"%s",' \
        "$(json_escape "${k_status:-DISCONNECTED}")" \
        "$(_wd_num "$(kv_get latency_ms <<<"$kv")")" "$(_wd_num "$(kv_get jitter_ms <<<"$kv")")" \
        "$(_wd_num "$(kv_get loss_pct <<<"$kv")")" "$(_wd_num "$(kv_get score <<<"$kv")")" \
        "$(json_escape "${k_grade:--}")"
    printf '"rx_bytes":%s,"tx_bytes":%s,"signal_pct":%s,"outages":%s,' \
        "$(_wd_num "$(kv_get rx_bytes <<<"$kv")")" "$(_wd_num "$(kv_get tx_bytes <<<"$kv")")" \
        "$(_wd_num "$(kv_get signal <<<"$kv")")" "$(_wd_num "$(kv_get outages <<<"$kv")")"
    printf '"latency_history":%s,"score_history":%s,' \
        "$(_wd_arr "$(kv_get lat_hist <<<"$kv")")" "$(_wd_arr "$(kv_get score_hist <<<"$kv")")"
    printf '"hostname":"%s","iface":"%s","time":"%s","epoch":%s,"version":"%s"}\n' \
        "$(json_escape "${k_host:--}")" "$(json_escape "${k_iface:--}")" "$(json_escape "${k_time:--}")" \
        "$(_wd_num "$(kv_get epoch <<<"$kv")")" "$(json_escape "${k_ver:--}")"
}

# webdash_token → 16 random hex characters
webdash_token() {
    local t=""
    if has_cmd xxd; then t=$(head -c 8 /dev/urandom 2>/dev/null | xxd -p)
    else t=$(head -c 8 /dev/urandom 2>/dev/null | od -An -tx1 | tr -d ' \n'); fi
    [[ "$t" =~ ^[0-9a-f]{16}$ ]] || t=$(printf '%08x%08x' "$RANDOM$RANDOM" "$RANDOM$RANDOM" | cut -c1-16)
    printf '%s' "$t"
}

# webdash_url IP PORT TOKEN → http://IP:PORT/TOKEN/
webdash_url() { printf 'http://%s:%s/%s/' "$1" "$2" "$3"; }

# _wd_lan_ip → first IPv4 of the default interface (no prefix length)
_wd_lan_ip() { iface_ipv4 "$(default_iface)" | awk '{print $1}' | cut -d/ -f1; }

# webdash_collect → key=value lines for webdash_json (jq present → snapshot_json)
webdash_collect() {
    local ifc rx tx lat="" jit="" loss="" score=0 status="DISCONNECTED" sig="" outs jq_path=0
    ifc=$(default_iface)
    if has_cmd jq; then
        local snap dns http; jq_path=1
        snap=$(snapshot_json 2>/dev/null)
        lat=$(jq -r '.internet_ping.avg_ms // ""' <<<"$snap" 2>/dev/null)
        jit=$(jq -r '.internet_ping.jitter_ms // ""' <<<"$snap" 2>/dev/null)
        loss=$(jq -r '.internet_ping.loss_pct // ""' <<<"$snap" 2>/dev/null)
        score=$(jq -r '.quality_score // 0' <<<"$snap" 2>/dev/null)
        dns=$(jq -r '.dns_resolves // false' <<<"$snap" 2>/dev/null)
        http=$(jq -r '.http_code // "000"' <<<"$snap" 2>/dev/null)
        sig=$(jq -r '.wifi.signal_pct // ""' <<<"$snap" 2>/dev/null)
        if is_number "$lat"; then
            if [[ "$dns" == true && "$http" =~ ^[23] ]]; then status="CONNECTED"; else status="LIMITED"; fi
        fi
    else
        lat=$(conn_quick) || lat=""
        if [[ -n "$lat" ]]; then
            loss=0; jit=0; status="CONNECTED"
            dns_check >/dev/null || status="LIMITED"
            score=$(quality_score "$lat" 0 0)
            [[ "$status" == "LIMITED" ]] && score=$((score / 2))
        fi
        sig=$(kv_get signal <<<"$(wifi_kv 2>/dev/null)")
    fi
    [[ "$status" == "LIMITED" && "$jq_path" == 1 ]] && score=$((score / 2))
    read -r rx tx <<<"$(iface_counters "$ifc")"
    outs=$(kv_get outages <<<"$(outage_stats)")
    echo "status=$status"
    echo "latency_ms=$lat"
    echo "jitter_ms=$jit"
    echo "loss_pct=$loss"
    echo "score=$score"
    echo "grade=$(score_grade "$score")"
    echo "rx_bytes=${rx:-0}"
    echo "tx_bytes=${tx:-0}"
    echo "signal=$sig"
    echo "outages=${outs:-0}"
    echo "lat_hist=$(history_column latency_ms 30 | paste -sd, -)"
    echo "score_hist=$(history_column score 30 | paste -sd, -)"
    echo "hostname=$(hostname 2>/dev/null)"
    echo "iface=$ifc"
    echo "time=$(now_ts)"
    echo "epoch=$(now_epoch)"
    echo "version=$WGP_VERSION"
}

# webdash_write_status TOKEN → atomically refresh status.json
webdash_write_status() {
    local dir="$WEBDASH_ROOT/$1" tmp
    [[ -d "$dir" ]] || return 1
    tmp="$dir/.status.json.tmp"
    webdash_collect | webdash_json > "$tmp" && mv -f "$tmp" "$dir/status.json"
}

# The updater loop (foreground). `start` runs it detached.
webdash_updater() {
    local token; token=$(cat "$WEBDASH_TOKEN_FILE" 2>/dev/null)
    [[ -n "$token" ]] || return 1
    # Remove the pid file only if it is still ours (a newer instance may own it)
    trap '[[ "$(cat "$WEBDASH_UPDATER_PID" 2>/dev/null)" == "$$" ]] && rm -f "$WEBDASH_UPDATER_PID"; exit 0' TERM INT
    log_info webdash "Updater started (every ${WEB_REFRESH}s, pid $$)"
    # Stop by itself once the dashboard is stopped or restarted with a new token
    while [[ "$(cat "$WEBDASH_TOKEN_FILE" 2>/dev/null)" == "$token" ]]; do
        webdash_write_status "$token"
        sleep "$WEB_REFRESH" & wait $!      # wait is interruptible: TERM is handled at once
    done
}

_wd_running() {   # _wd_running PIDFILE [cmdline-pattern] — alive AND really ours (no PID reuse)
    local pid; pid=$(cat "$1" 2>/dev/null)
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null || return 1
    [[ -z "${2:-}" || ! -r "/proc/$pid/cmdline" ]] && return 0
    tr '\0' ' ' < "/proc/$pid/cmdline" | grep -Eq "$2"
}
webdash_running() { _wd_running "$WEBDASH_SERVER_PID" 'http\.server|httpd'; }
_wd_updater_running() { _wd_running "$WEBDASH_UPDATER_PID" 'webdash\.sh run'; }

# _wd_wsl_hint → under WSL in NAT mode, phones cannot reach the advertised IP: explain the fix
_wd_wsl_hint() {
    grep -qi microsoft /proc/version 2>/dev/null || return 0
    local mode; mode=$(wslinfo --networking-mode 2>/dev/null || echo nat)
    [[ "$mode" == mirrored ]] && return 0
    local winip
    winip=$(timeout 5 powershell.exe -NoProfile -Command \
        "(Get-NetIPConfiguration | Where-Object IPv4DefaultGateway | Select-Object -First 1).IPv4Address.IPAddress" 2>/dev/null | tr -d '\r')
    echo
    msg_warn "You are inside WSL ($mode networking): phones cannot reach $1."
    msg_info "One-time fix — in an ADMIN PowerShell on Windows, then reopen Ubuntu:"
    printf '    Set-Content $env:USERPROFILE\\.wslconfig "[wsl2]`nnetworkingMode=mirrored"\n'
    printf '    wsl --shutdown\n'
    printf '    New-NetFirewallHyperVRule -Name WGP-Dash -DisplayName "WiFi Guard dashboard" -Direction Inbound -VMCreatorId "{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}" -Protocol TCP -LocalPorts %s -Action Allow\n' "$WEB_PORT"
    [[ -n "$winip" ]] && msg_info "After that the link will use your laptop's Wi-Fi address (${winip})."
    msg_info "Meanwhile it works in a browser on this laptop: http://localhost:$WEB_PORT/$2/"
}

# _wd_serve_cmd → prints the server command name, or returns 1
_wd_serve_cmd() {
    if has_cmd python3; then echo python3
    elif has_cmd busybox && busybox httpd --help >/dev/null 2>&1; then echo busybox
    else return 1; fi
}

webdash_start() {
    if webdash_running; then msg_warn "Web dashboard already running"; webdash_url_show; return 0; fi
    local engine port="$WEB_PORT" token ip url
    if ! [[ "$port" =~ ^[0-9]+$ ]] || ((port < 1 || port > 65535)); then
        msg_err "WEB_PORT must be a number from 1 to 65535 (got '$port')"; return 1
    fi
    # Clean up leftovers from a crashed run before starting fresh
    if _wd_updater_running; then kill "$(cat "$WEBDASH_UPDATER_PID")" 2>/dev/null; fi
    rm -f "$WEBDASH_SERVER_PID" "$WEBDASH_UPDATER_PID"
    if ! engine=$(_wd_serve_cmd); then
        msg_err "python3 is needed to serve the dashboard:  sudo apt install python3"; return 1
    fi
    ip=$(_wd_lan_ip)
    [[ -n "$ip" ]] || { msg_warn "No LAN IP detected - using 127.0.0.1 (phones cannot reach it)"; ip="127.0.0.1"; }
    token=$(webdash_token)
    rm -rf "$WEBDASH_DIR"
    mkdir -p "$WEBDASH_ROOT/$token" || { msg_err "Cannot create $WEBDASH_ROOT"; return 1; }
    : > "$WEBDASH_ROOT/index.html"
    cp "$WEBDASH_SRC" "$WEBDASH_ROOT/$token/index.html" || { msg_err "Missing template $WEBDASH_SRC"; return 1; }
    echo "$token" > "$WEBDASH_TOKEN_FILE"; echo "$port" > "$WEBDASH_PORT_FILE"
    webdash_write_status "$token"          # first data before the page loads
    if [[ "$engine" == python3 ]]; then
        nohup python3 -m http.server "$port" --bind "$ip" --directory "$WEBDASH_ROOT" >/dev/null 2>&1 &
    else
        nohup busybox httpd -f -p "$ip:$port" -h "$WEBDASH_ROOT" >/dev/null 2>&1 &
    fi
    echo $! > "$WEBDASH_SERVER_PID"
    sleep 0.5
    if ! webdash_running; then
        msg_err "Server failed to start (is port $port already in use? set WEB_PORT)"
        rm -rf "$WEBDASH_DIR"; rm -f "$WEBDASH_SERVER_PID" "$WEBDASH_TOKEN_FILE" "$WEBDASH_PORT_FILE"; return 1
    fi
    nohup bash "${BASH_SOURCE[0]}" run >/dev/null 2>&1 &
    echo $! > "$WEBDASH_UPDATER_PID"
    url=$(webdash_url "$ip" "$port" "$token")
    log_info webdash "Started on port $port"
    msg_ok "Web dashboard started (port $port, refresh ${WEB_REFRESH}s)"
    msg_warn "Plain HTTP: anyone on this network who has the link can view this page. It stops working when you stop the dashboard."
    kv "URL" "${C_CYAN}${url}${C_RESET}"
    if has_cmd qrencode; then qrencode -t ANSIUTF8 "$url"
    else msg_info "Show a QR code for your phone:  sudo apt install qrencode"; fi
    _wd_wsl_hint "$ip" "$token"
}

webdash_stop() {
    local was=0
    _wd_updater_running && { kill "$(cat "$WEBDASH_UPDATER_PID")" 2>/dev/null; was=1; }
    webdash_running && { kill "$(cat "$WEBDASH_SERVER_PID")" 2>/dev/null; was=1; }
    rm -rf "$WEBDASH_DIR"
    rm -f "$WEBDASH_SERVER_PID" "$WEBDASH_UPDATER_PID" "$WEBDASH_TOKEN_FILE" "$WEBDASH_PORT_FILE"
    if ((was)); then log_info webdash "Stopped"; msg_ok "Web dashboard stopped (link is now invalid)"
    else msg_warn "Web dashboard is not running"; fi
}

# webdash_url_show → prints only the URL (empty + status 1 when stopped)
webdash_url_show() {
    webdash_running || return 1
    webdash_url "$(_wd_lan_ip)" "$(cat "$WEBDASH_PORT_FILE" 2>/dev/null || echo "$WEB_PORT")" "$(cat "$WEBDASH_TOKEN_FILE")"
    echo
}

webdash_status() {
    if webdash_running; then
        printf '  Web dashboard: %s  pid %s\n' "$(badge_ok 'RUNNING')" "$(cat "$WEBDASH_SERVER_PID")"
        kv "URL"  "$(webdash_url_show)"
        kv "Port" "$(cat "$WEBDASH_PORT_FILE" 2>/dev/null || echo "$WEB_PORT")"
        kv "Updater" "$(_wd_updater_running && echo running || echo "NOT running")"
    else
        printf '  Web dashboard: %s\n' "$(badge_bad 'STOPPED')"
        kv "Port" "$WEB_PORT"
    fi
}

if wgp_is_main; then
    case "${1:-status}" in
        start)  webdash_start ;;
        stop)   webdash_stop ;;
        run)    webdash_updater ;;
        url)    webdash_url_show || { msg_err "Web dashboard is not running" ; exit 1; } ;;
        status) section "Phone Web Dashboard"; webdash_status ;;
        *)      echo "Usage: wifiguard --web start|stop|status|url"; exit 1 ;;
    esac
fi
