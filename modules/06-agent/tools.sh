#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ AI Assistant : tools the model may call
#  modules/06-agent/tools.sh
#
#  Read-only tools run automatically (in parallel). ACTION tools always show
#  exactly what they will do and wait for a yes — the model never changes
#  anything on its own. Output is ANSI-stripped, masked and capped at 2 KB.
# =============================================================================
# shellcheck source=snapshot.sh
source "$(dirname "${BASH_SOURCE[0]}")/snapshot.sh"
# shellcheck source=/dev/null
for _f in "$WGP_MODULES"/01-connectivity/{diagnose,speedtest}.sh \
          "$WGP_MODULES"/02-netinfo/{netinfo,public_ip,lan_scan}.sh \
          "$WGP_MODULES"/03-usage/usage.sh \
          "$WGP_MODULES"/05-reporting/{logger,report}.sh; do source "$_f"; done
unset _f

AGENT_ACTION_TOOLS="flush_dns renew_dhcp restart_network_manager wifi_radio set_dns change_setting outage_watcher generate_report"
AGENT_TOOL_MAX_BYTES=2000

# ── tool catalogue ──────────────────────────────────────────────────────────
# _tool NAME "description" 'properties-json' 'required-json'
_tool() {
    jq -nc --arg n "$1" --arg d "$2" --argjson p "${3:-"{}"}" --argjson r "${4:-"[]"}" \
        '{name:$n, description:$d, strict:true,
          input_schema:{type:"object", properties:$p, required:$r, additionalProperties:false}}'
}

agent_tools_json() {
    {
    _tool get_snapshot "Fresh compact JSON snapshot of the connection (interface, IP, gateway, latency, loss, DNS, HTTP, Wi-Fi signal, score). Fast (~2 s)."
    _tool run_doctor "Run the 7-layer Network Doctor (interface, IP, gateway, router ping, internet by IP, DNS, HTTP). Returns one line per layer: N|name|PASS/WARN/FAIL|detail|fix."
    _tool ping_host "Ping a host 4 times and return loss and latency." '{"host":{"type":"string","description":"Hostname or IP"}}' '["host"]'
    _tool dns_lookup "Resolve a hostname, optionally through a specific DNS server, to compare resolvers." \
        '{"host":{"type":"string"},"server":{"type":"string","description":"DNS server IP, or empty for the system resolver"}}' '["host","server"]'
    _tool wifi_info "Current Wi-Fi link: SSID, signal %, channel, frequency, rate, security."
    _tool wifi_scan_nearby "List nearby Wi-Fi networks with signal and channel (shows channel congestion)."
    _tool list_lan_devices "Scan the local /24 network and list devices (IP, MAC, state, hostname). Slow (~6 s)."
    _tool listening_ports "Services listening on this machine."
    _tool usage_stats "Data sent and received per interface since boot."
    _tool recent_log "Last lines of the WiFi Guard Pro activity log." '{"lines":{"type":"integer","description":"1 to 60"}}' '["lines"]'
    _tool get_trends "Latency and quality-score history samples recorded by the logger (last 30)."
    _tool speed_test "Measure download speed. Slow (~10 s); use only when speed is the question."
    _tool flush_dns "ACTION: flush the local DNS cache. Asks the user first."
    _tool renew_dhcp "ACTION: renew the DHCP lease on the active interface. Asks the user first."
    _tool restart_network_manager "ACTION: restart NetworkManager (briefly drops the connection). Asks the user first."
    _tool wifi_radio "ACTION: turn the Wi-Fi radio on or off. Asks the user first." '{"state":{"type":"string","enum":["on","off"]}}' '["state"]'
    _tool set_dns "ACTION: set the DNS servers of the active connection. Asks the user first." \
        '{"servers":{"type":"string","description":"Space-separated IPv4 addresses, e.g. 1.1.1.1 8.8.8.8"}}' '["servers"]'
    _tool change_setting "ACTION: change a WiFi Guard Pro setting. Asks the user first." \
        '{"key":{"type":"string","enum":["THEME","DATA_CAP_GB","PING_TARGETS","DASHBOARD_REFRESH","NOTIFY"]},"value":{"type":"string"}}' '["key","value"]'
    _tool outage_watcher "ACTION: start or stop the background outage watcher. Asks the user first." '{"state":{"type":"string","enum":["start","stop"]}}' '["state"]'
    _tool generate_report "ACTION: generate a full TXT network report (slow). Asks the user first."
    } | jq -sc '.'
}

# ── masking & output limits ─────────────────────────────────────────────────
# agent_redact → masks MAC suffixes and public IPv4 addresses (unless sharing is on)
agent_redact() {
    if [[ "${AGENT_SHARE_IDENTIFIERS:-0}" == 1 ]]; then cat; return; fi
    sed -E 's/\b([0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2})[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}\b/\1:**:**:**/g; s/\b[23][0-9A-Fa-f]{3}(:[0-9A-Fa-f]{0,4}){2,7}\b/<public-ipv6>/g' \
    | awk '{
        line=$0; out=""
        while (match(line, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
            ip=substr(line, RSTART, RLENGTH); split(ip, o, ".")
            keep = (o[1]==10 || o[1]==127 || (o[1]==192 && o[2]==168) || (o[1]==172 && o[2]>=16 && o[2]<=31) \
                 || (o[1]==169 && o[2]==254) || o[1]==0 \
                 || ip=="8.8.8.8" || ip=="8.8.4.4" || ip=="1.1.1.1" || ip=="1.0.0.1" || ip=="9.9.9.9" || ip=="149.112.112.112")
            out = out substr(line, 1, RSTART-1) (keep ? ip : "<public-ip>")
            line = substr(line, RSTART+RLENGTH)
        }
        print out line }'
}

agent_clip() { head -c "$AGENT_TOOL_MAX_BYTES"; }

# agent_valid_host STR → hostnames / IPs only (never shell metacharacters)
agent_valid_host() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._:-]{0,252}$ ]]; }

# ── approval gate for ACTION tools ──────────────────────────────────────────
# agent_confirm "what" "exact command"  (AGENT_AUTO_CONFIRM=yes|no is for tests)
agent_confirm() {
    # "no" is always honoured; "yes" only inside the offline test harness (mock API)
    [[ "${AGENT_AUTO_CONFIRM:-}" == no ]] && return 1
    [[ "${AGENT_AUTO_CONFIRM:-}" == yes && -n "${AGENT_MOCK_DIR:-}" ]] && return 0
    {
        printf '\n  %s┌ The assistant wants to:%s %s\n' "$C_YELLOW" "$C_RESET" "$1"
        printf '  %s└ Command:%s %s\n' "$C_YELLOW" "$C_RESET" "$2"
        printf '  Allow? [y/N] '
    } > /dev/tty 2>/dev/null || return 1
    local a; read -r -n1 a < /dev/tty 2>/dev/null; echo > /dev/tty 2>/dev/null
    [[ "$a" =~ ^[Yy]$ ]]
}

agent_save_setting() {   # KEY VALUE → user config (same file the Settings menu writes)
    mkdir -p "$(dirname "$WGP_CONFIG_USER")"; touch "$WGP_CONFIG_USER"
    sed -i "/^$1=/d" "$WGP_CONFIG_USER"; echo "$1=\"$2\"" >> "$WGP_CONFIG_USER"
    log_info agent "setting $1='$2'"
}

agent_active_connection() {
    nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null | awk -F: -v i="$(default_iface)" '$2==i{print $1; exit}'
}

# agent_run_cmd DESCRIPTION CMD… → confirm, log, run
agent_run_cmd() {
    local what="$1"; shift
    if ! agent_confirm "$what" "$*"; then echo "The user declined this action. Do not retry; suggest the manual command instead."; return 0; fi
    log_info agent "ACTION approved: $what ($*)"
    if "$@" 2>&1; then echo "Done: $what"; else echo "FAILED (exit $?): $what"; return 1; fi
}

# ── dispatcher ──────────────────────────────────────────────────────────────
# agent_tool_call NAME INPUT_JSON → text result (exit 1 = error)
agent_tool_call() {
    local name="$1" in="${2:-\{\}}" a b
    case "$name" in
        get_snapshot)   snapshot_json ;;
        run_doctor)     doctor_raw ;;
        ping_host)      a=$(jq -r '.host // empty' <<<"$in")
                        agent_valid_host "$a" || { echo "invalid host"; return 1; }
                        ping_target "$a" | awk '{printf "sent=%s received=%s loss_pct=%s min=%s avg=%s max=%s jitter=%s\n",$1,$2,$3,$4,$5,$6,$7}' ;;
        dns_lookup)     a=$(jq -r '.host // empty' <<<"$in"); b=$(jq -r '.server // empty' <<<"$in")
                        agent_valid_host "$a" || { echo "invalid host"; return 1; }
                        if [[ -n "$b" ]]; then
                            agent_valid_host "$b" || { echo "invalid server"; return 1; }
                            has_cmd dig || { echo "dig not installed (sudo apt install dnsutils)"; return 1; }
                            dig +short +time=2 +tries=1 "@$b" "$a" | head -5
                        else dns_check "$a" || echo "resolution failed"; fi ;;
        wifi_info)      wifi_kv ;;
        wifi_scan_nearby) wifi_scan | strip_ansi ;;
        list_lan_devices) lan_devices ;;
        listening_ports)  open_ports_show | strip_ansi ;;
        usage_stats)    usage_show | strip_ansi ;;
        recent_log)     a=$(jq -r '.lines // 20' <<<"$in"); [[ "$a" =~ ^[0-9]+$ ]] || a=20; ((a > 60)) && a=60
                        log_tail "$a" ;;
        get_trends)     echo "latency_ms: $(history_column latency_ms 30 | paste -sd' ')"
                        echo "score: $(history_column score 30 | paste -sd' ')" ;;
        speed_test)     speedtest_show | strip_ansi ;;
        flush_dns)      if has_cmd resolvectl; then agent_run_cmd "flush the DNS cache" sudo resolvectl flush-caches
                        else agent_run_cmd "flush the DNS cache" sudo systemd-resolve --flush-caches; fi ;;
        renew_dhcp)     a=$(default_iface)
                        if has_cmd nmcli; then agent_run_cmd "renew the DHCP lease on $a" nmcli device reapply "$a"
                        else agent_run_cmd "renew the DHCP lease on $a" bash -c 'sudo dhclient -r "$1" && sudo dhclient "$1"' _ "$a" ; fi ;;
        restart_network_manager) agent_run_cmd "restart NetworkManager (connection drops for a few seconds)" sudo systemctl restart NetworkManager ;;
        wifi_radio)     a=$(jq -r '.state // empty' <<<"$in")
                        [[ "$a" == on || "$a" == off ]] || { echo "state must be on or off"; return 1; }
                        agent_run_cmd "turn the Wi-Fi radio $a" nmcli radio wifi "$a" ;;
        set_dns)        a=$(jq -r '.servers // empty' <<<"$in")
                        [[ "$a" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}( ([0-9]{1,3}\.){3}[0-9]{1,3}){0,3}$ ]] || { echo "servers must be IPv4 addresses separated by spaces"; return 1; }
                        for b in ${a//./ }; do ((b <= 255)) || { echo "servers must be IPv4 addresses separated by spaces"; return 1; }; done
                        b=$(agent_active_connection); [[ -n "$b" ]] || { echo "no active NetworkManager connection found"; return 1; }
                        agent_run_cmd "set DNS of '$b' to $a" bash -c 'nmcli connection modify "$1" ipv4.dns "$2" ipv4.ignore-auto-dns yes && nmcli connection up "$1"' _ "$b" "$a" ;;
        change_setting) a=$(jq -r '.key // empty' <<<"$in"); b=$(jq -r '.value // empty' <<<"$in")
                        case "$a" in
                            THEME) [[ "$b" =~ ^(cyber|ocean|matrix|sunset)$ ]] ;;
                            DATA_CAP_GB) [[ "$b" =~ ^[0-9]+$ ]] ;;
                            DASHBOARD_REFRESH) [[ "$b" =~ ^([1-9]|10)$ ]] ;;
                            NOTIFY) [[ "$b" =~ ^[01]$ ]] ;;
                            PING_TARGETS) [[ "$b" =~ ^[A-Za-z0-9._:\ -]{1,200}$ ]] ;;
                            *) false ;;
                        esac || { echo "rejected: invalid key or value"; return 1; }
                        if agent_confirm "change setting $a to '$b'" "write $a=\"$b\" to $WGP_CONFIG_USER"; then
                            agent_save_setting "$a" "$b"; echo "Done: $a=$b (applies on next start)"
                        else echo "The user declined this action."; fi ;;
        outage_watcher) a=$(jq -r '.state // empty' <<<"$in")
                        case "$a" in start|stop) ;; *) echo "state must be start or stop"; return 1 ;; esac
                        if agent_confirm "$a the outage watcher" "outage_watch.sh $a"; then "watch_$a" | strip_ansi
                        else echo "The user declined this action."; fi ;;
        generate_report) if agent_confirm "generate a full report" "report.sh (saves a TXT file in $REPORT_DIR)"; then echo "Saved: $(generate_report)"
                         else echo "The user declined this action."; fi ;;
        *)              echo "unknown tool: $name"; return 1 ;;
    esac
}

# agent_tool_exec NAME INPUT → masked, clipped, ANSI-free result; keeps exit status
agent_tool_exec() {
    local out rc
    out=$(agent_tool_call "$1" "$2" 2>&1); rc=$?
    log_info agent "tool $1 rc=$rc"
    printf '%s' "$out" | strip_ansi | agent_redact | agent_clip
    return "$rc"
}

# agent_run_tools CONTENT_JSON → JSON array of tool_result blocks.
# Read-only tools run in parallel; ACTION tools run one at a time (they prompt).
agent_run_tools() {
    local d i id name input rc
    d=$(mktemp -d)
    local -a ids=() names=()
    while IFS= read -r line; do
        id=$(jq -r .id <<<"$line"); name=$(jq -r .name <<<"$line"); input=$(jq -c .input <<<"$line")
        ids+=("$id"); names+=("$name")
        i=${#ids[@]}
        if [[ " $AGENT_ACTION_TOOLS " == *" $name "* ]]; then
            agent_tool_exec "$name" "$input" > "$d/$i.out"; echo $? > "$d/$i.rc"
        else
            ( agent_tool_exec "$name" "$input" > "$d/$i.out"; echo $? > "$d/$i.rc" ) &
        fi
    done < <(jq -c '.[] | select(.type=="tool_use")' <<<"$1")
    wait
    for i in "${!ids[@]}"; do
        rc=$(cat "$d/$((i + 1)).rc" 2>/dev/null || echo 1)
        jq -nc --arg id "${ids[i]}" --rawfile out "$d/$((i + 1)).out" --argjson err "$([[ $rc -ne 0 ]] && echo true || echo false)" \
            '{type:"tool_result", tool_use_id:$id, content:$out} + (if $err then {is_error:true} else {} end)'
    done | jq -sc '.'
    rm -rf "$d"
}
