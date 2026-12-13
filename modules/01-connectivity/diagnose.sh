#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : ★ Network Doctor (automatic diagnosis)
#  modules/01-connectivity/diagnose.sh
#
#  Walks the network stack layer by layer and pinpoints *where* a failure is:
#     1. Interface present & UP      5. Internet reachable by IP
#     2. IP address assigned         6. DNS resolution works
#     3. Default gateway configured  7. HTTP / captive-portal check
#     4. Gateway (router) reachable
#  For the first failing layer it prints a root cause and a suggested fix.
#
#  Usage:  bash diagnose.sh [--raw]
# =============================================================================
# shellcheck source=connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/connectivity.sh"

DOCTOR_STEPS=("Interface UP" "IP address" "Default gateway" "Gateway reachable" \
              "Internet (by IP)" "DNS resolution" "HTTP / portal")

# doctor_step N → prints "RESULT|detail|fix"   RESULT ∈ PASS WARN FAIL
doctor_step() {
    local ifc gw ip
    ifc=$(default_iface)
    case "$1" in
        1)
            if [[ "$ifc" == "lo" ]] || ! ip link show "$ifc" >/dev/null 2>&1; then
                echo "FAIL|No active network interface found|Plug in the cable or enable Wi-Fi: nmcli radio wifi on"
            elif ip link show "$ifc" | grep -q 'state UP\|state UNKNOWN'; then
                echo "PASS|$ifc is UP|"
            else
                echo "FAIL|$ifc is DOWN|sudo ip link set $ifc up"
            fi ;;
        2)
            ip=$(ip -4 -o addr show "$ifc" 2>/dev/null | awk '{print $4; exit}')
            if [[ -n "$ip" ]]; then
                if [[ "$ip" == 169.254.* ]]; then
                    echo "WARN|$ip (link-local — DHCP failed)|Renew lease: sudo dhclient -r $ifc && sudo dhclient $ifc"
                else
                    echo "PASS|$ip|"
                fi
            else
                echo "FAIL|No IPv4 address on $ifc|Request DHCP: sudo dhclient $ifc  (or reconnect Wi-Fi)"
            fi ;;
        3)
            gw=$(default_gateway)
            if [[ -n "$gw" ]]; then echo "PASS|$gw|"
            else echo "FAIL|No default route|Reconnect the network or: sudo ip route add default via <router-ip>"; fi ;;
        4)
            gw=$(default_gateway)
            if [[ -z "$gw" ]]; then echo "FAIL|Skipped (no gateway)|Fix the default gateway first"
            elif ping -n -c 2 -W 1 "$gw" >/dev/null 2>&1; then echo "PASS|Router $gw answers|"
            elif is_online; then echo "WARN|Router $gw ignores ping, but forwards traffic|No action needed — many routers block ping"
            else echo "FAIL|Router $gw not responding|Restart the router / move closer to the access point"; fi ;;
        5)
            local t r hp
            for t in $PING_TARGETS; do
                if ping -n -c 2 -W 2 "$t" >/dev/null 2>&1; then echo "PASS|$t reachable|"; return; fi
            done
            # No ping answered: maybe only ICMP is filtered — try a TCP connect
            if r=$(tcp_reach); then
                hp="${r#* }"
                echo "WARN|ICMP blocked; TCP ${hp##*:} to ${hp%:*} works (${r%% *} ms)|Firewall drops ping — internet works; allow ICMP echo if you need ping"
                return
            fi
            echo "FAIL|No public IP reachable|ISP outage or router WAN down — check router lights / call ISP" ;;
        6)
            if ip=$(dns_check "$DNS_TEST_HOST"); then echo "PASS|$DNS_TEST_HOST → $ip|"
            else echo "FAIL|Cannot resolve $DNS_TEST_HOST|Use public DNS: set 1.1.1.1 / 8.8.8.8 in network settings"; fi ;;
        7)
            local code
            if ! has_cmd curl; then echo "WARN|curl not installed — skipped|sudo apt install curl"; return; fi
            code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$HTTP_TEST_URL" 2>/dev/null)
            case "$code" in
                204) echo "PASS|HTTP 204 — no captive portal|" ;;
                2*|3*) echo "WARN|HTTP $code — captive portal suspected|Open a browser and log in to the hotspot page" ;;
                *) echo "FAIL|HTTP failed (code ${code:-000})|Firewall/proxy blocking web traffic? Check proxy settings" ;;
            esac ;;
    esac
}

# doctor_raw → "N|name|RESULT|detail|fix" for every step (used by Dialog UI)
doctor_raw() {
    local i res
    for i in "${!DOCTOR_STEPS[@]}"; do
        res=$(doctor_step $((i + 1)))
        echo "$((i + 1))|${DOCTOR_STEPS[i]}|$res"
    done
}

# doctor_show → colored interactive report
doctor_show() {
    section "Network Doctor  •  $(now_ts)"
    local i res result detail fix root="" rootfix="" warn=0
    for i in "${!DOCTOR_STEPS[@]}"; do
        printf '  %s[%d/7]%s %-20s ' "$C_GRAY" $((i + 1)) "$C_RESET" "${DOCTOR_STEPS[i]}"
        res=$(doctor_step $((i + 1)))
        IFS='|' read -r result detail fix <<<"$res"
        case "$result" in
            PASS) printf '%s✔ PASS%s  %s\n' "$C_GREEN" "$C_RESET" "$detail" ;;
            WARN) printf '%s⚠ WARN%s  %s\n' "$C_YELLOW" "$C_RESET" "$detail"; ((warn++))
                  [[ -z "$rootfix" ]] && rootfix="$fix" ;;
            FAIL) printf '%s✘ FAIL%s  %s\n' "$C_RED" "$C_RESET" "$detail"
                  if [[ -z "$root" ]]; then root="${DOCTOR_STEPS[i]}: $detail"; rootfix="$fix"; fi ;;
        esac
    done
    echo
    if [[ -n "$root" ]]; then
        printf '  %sDiagnosis:%s %s\n' "$C_BOLD$C_RED" "$C_RESET" "$root"
        printf '  %sSuggested fix:%s %s\n' "$C_BOLD$C_CYAN" "$C_RESET" "$rootfix"
        log_error doctor "Root cause → $root"
    elif ((warn > 0)); then
        printf '  %sDiagnosis:%s Connected with warnings. %s\n' "$C_BOLD$C_YELLOW" "$C_RESET" "$rootfix"
        log_warn doctor "Connected with $warn warning(s)"
    else
        printf '  %s%sAll layers healthy — your network is in great shape!%s\n' "$C_BOLD" "$C_GREEN" "$C_RESET"
        log_info doctor "All 7 layers PASS"
    fi
}

if wgp_is_main; then
    case "${1:-}" in
        --raw) doctor_raw ;;
        *)     doctor_show ;;
    esac
fi
