#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : Network Information Collection
#  modules/02-netinfo/netinfo.sh
#
#  • Displays the device's IP address (IPv4 + IPv6)
#  • Identifies every network interface (name, type, MAC, MTU, speed)
#  • Checks each interface status (UP / DOWN)
#  • Shows gateway, DNS servers, hostname
#
#  Usage:  bash netinfo.sh [--kv | --list | --help]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

# parse_ip_link (stdin: `ip -o link show`) → "name state mtu mac" per line
parse_ip_link() {
    awk '{
        name=$2; sub(/:$/, "", name); sub(/@.*/, "", name)
        state="UNKNOWN"; mtu="-"; mac="-"
        for (i=1; i<=NF; i++) {
            if ($i == "state") state=$(i+1)
            if ($i == "mtu")   mtu=$(i+1)
            if ($i ~ /^link\//) mac=$(i+1)
        }
        if (state == "UNKNOWN" && $3 ~ /UP/) state="UP"
        print name, state, mtu, mac
    }'
}

list_interfaces() { ip -o link show 2>/dev/null | parse_ip_link; }

iface_type() {
    local i="$1"
    if [[ "$i" == "lo" ]]; then echo "loopback"
    elif [[ -d "/sys/class/net/$i/wireless" || -L "/sys/class/net/$i/phy80211" ]]; then echo "wifi"
    elif [[ -d "/sys/class/net/$i/bridge" ]]; then echo "bridge"
    elif [[ -e "/sys/class/net/$i/device" ]]; then echo "ethernet"
    elif [[ "$i" =~ ^(tun|tap|wg) ]]; then echo "vpn"
    else echo "virtual"; fi
}

iface_ipv4() { ip -4 -o addr show "$1" 2>/dev/null | awk '{print $4}' | paste -sd' ' -; }
iface_ipv6() { ip -6 -o addr show "$1" scope global 2>/dev/null | awk '{print $4}' | paste -sd' ' -; }

iface_speed() {
    local s
    s=$(cat "/sys/class/net/$1/speed" 2>/dev/null)
    [[ -n "$s" && "$s" -gt 0 ]] 2>/dev/null && echo "${s} Mb/s" || echo "-"
}

dns_servers() {
    local out=""
    if has_cmd resolvectl; then
        out=$(resolvectl dns 2>/dev/null | awk -F': ' 'NF>1 && $2!=""{print $2}' | tr ' ' '\n' | sort -u | paste -sd' ' -)
    fi
    [[ -z "$out" ]] && out=$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | paste -sd' ' -)
    echo "${out:--}"
}

netinfo_kv() {
    local ifc; ifc=$(default_iface)
    echo "hostname=$(hostname 2>/dev/null)"
    echo "interface=$ifc"
    echo "type=$(iface_type "$ifc")"
    echo "state=$(list_interfaces | awk -v i="$ifc" '$1==i{print $2}')"
    echo "ipv4=$(iface_ipv4 "$ifc")"
    echo "ipv6=$(iface_ipv6 "$ifc")"
    echo "mac=$(list_interfaces | awk -v i="$ifc" '$1==i{print $4}')"
    echo "mtu=$(list_interfaces | awk -v i="$ifc" '$1==i{print $3}')"
    echo "speed=$(iface_speed "$ifc")"
    echo "gateway=$(default_gateway)"
    echo "dns=$(dns_servers)"
    log_info netinfo "iface=$ifc ip=$(iface_ipv4 "$ifc")"
}

netinfo_show() {
    require_cmds ip awk || return 1
    local main; main=$(default_iface)
    section "Network Information  •  $(now_ts)"
    kv "Hostname"        "$(hostname 2>/dev/null)"
    kv "Primary iface"   "${C_BOLD}$main${C_RESET} ($(iface_type "$main"))"
    kv "IPv4 address"    "${C_GREEN}$(iface_ipv4 "$main")${C_RESET}"
    kv "IPv6 address"    "$(iface_ipv6 "$main" | sed 's/^$/-/')"
    kv "Default gateway" "$(default_gateway | sed 's/^$/-/')"
    kv "DNS servers"     "$(dns_servers)"

    section "Interfaces"
    printf '  %s%-14s %-9s %-10s %-19s %-6s %-11s %s%s\n' "$C_BOLD" \
        IFACE TYPE STATE MAC MTU SPEED IPv4 "$C_RESET"
    local name state mtu mac st
    while read -r name state mtu mac; do
        case "$state" in
            UP)      st="${C_GREEN}● UP     ${C_RESET}" ;;
            DOWN)    st="${C_RED}○ DOWN   ${C_RESET}" ;;
            *)       st="${C_YELLOW}◐ $state${C_RESET}" ;;
        esac
        [[ "$name" == "lo" ]] && st="${C_GRAY}◌ LOOP   ${C_RESET}"
        printf '  %-14s %-9s %s  %-19s %-6s %-11s %s\n' "$name" "$(iface_type "$name")" \
            "$st" "$mac" "$mtu" "$(iface_speed "$name")" "$(iface_ipv4 "$name" | sed 's/^$/-/')"
    done < <(list_interfaces)
    log_info netinfo "Displayed network information (primary=$main)"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)   netinfo_kv ;;
        --list) list_interfaces ;;
        -h|--help) sed -n '2,13p' "$0" ;;
        *)      netinfo_show ;;
    esac
fi
