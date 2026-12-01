#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ LAN Device Discovery & Open Ports
#  modules/02-netinfo/lan_scan.sh
#
#  • Ping-sweeps the local /24 subnet in parallel, then reads the neighbour
#    (ARP) table to list every device: IP, MAC, hostname, state
#  • Lists services listening on this machine (ss -tuln)
#  • Flags NEW devices never seen before (intruder hint) using a known-devices file
#
#  Only scans YOUR OWN local network.  Usage: bash lan_scan.sh [--devices|--ports]
# =============================================================================
# shellcheck source=netinfo.sh
source "$(dirname "${BASH_SOURCE[0]}")/netinfo.sh"

KNOWN_DEVICES="$WGP_STATE_DIR/known_devices.txt"

# subnet_prefix → "192.168.1" for the primary interface (/24 sweep)
subnet_prefix() {
    iface_ipv4 "$(default_iface)" | awk '{split($1,a,"/"); split(a[1],o,"."); print o[1]"."o[2]"."o[3]; exit}'
}

ping_sweep() {
    local p="$1" i
    for i in $(seq 1 254); do
        ping -n -c 1 -W 1 "$p.$i" >/dev/null 2>&1 &
        (( i % 64 == 0 )) && wait
    done
    wait
}

# lan_devices → "ip mac state hostname" lines
lan_devices() {
    local p; p=$(subnet_prefix)
    [[ -z "$p" ]] && return 1
    ping_sweep "$p"
    ip neigh show 2>/dev/null | awk -v p="$p." 'index($1,p)==1 && $0 ~ /lladdr/ {
            for (i=1;i<=NF;i++) if ($i=="lladdr") mac=$(i+1)
            print $1, mac, $NF
        }' | sort -t. -k4 -n -u | while read -r ip mac st; do
            local hn
            hn=$(getent hosts "$ip" 2>/dev/null | awk '{print $2}')
            echo "$ip $mac $st ${hn:--}"
        done
}

lan_devices_show() {
    section "LAN Devices  •  $(now_ts)"
    local p; p=$(subnet_prefix)
    if [[ -z "$p" ]]; then msg_warn "No IPv4 network to scan."; return 1; fi
    msg_info "Scanning $p.0/24 … (takes ~5 s)"
    touch "$KNOWN_DEVICES"
    local gw self n=0 new=0 ip mac st hn tag
    gw=$(default_gateway)
    self=$(iface_ipv4 "$(default_iface)" | cut -d/ -f1)
    printf '\n  %s%-16s %-19s %-11s %-24s %s%s\n' "$C_BOLD" IP MAC STATE HOSTNAME NOTE "$C_RESET"
    printf '  %-16s %-19s %-11s %-24s %s\n' "$self" "(this device)" "-" "$(hostname)" "${C_CYAN}you${C_RESET}"
    while read -r ip mac st hn; do
        ((n++)); tag=""
        [[ "$ip" == "$gw" ]] && tag="${C_MAGENTA}router${C_RESET}"
        if ! grep -qi "^$mac$" "$KNOWN_DEVICES"; then
            echo "$mac" >> "$KNOWN_DEVICES"; ((new++))
            tag+=" ${C_YELLOW}★ NEW${C_RESET}"
        fi
        printf '  %-16s %-19s %-11s %-24.24s %s\n' "$ip" "$mac" "$st" "$hn" "$tag"
    done < <(lan_devices)
    echo
    msg_ok "$n device(s) found, $new new since last scan"
    ((new > 0)) && log_warn lanscan "$new new device(s) detected on $p.0/24"
    log_info lanscan "Found $n devices on $p.0/24"
}

open_ports_show() {
    section "Listening Ports on this machine"
    if ! has_cmd ss; then msg_warn "ss not available"; return 1; fi
    printf '  %s%-6s %-28s %s%s\n' "$C_BOLD" PROTO "LOCAL ADDRESS" PROCESS "$C_RESET"
    ss -tulnH 2>/dev/null | awk '{print $1, $5}' | sort -u | while read -r proto addr; do
        local proc
        proc=$(ss -tulnpH 2>/dev/null | awk -v a="$addr" '$5==a{match($0,/"[^"]+"/); print substr($0,RSTART+1,RLENGTH-2); exit}')
        printf '  %-6s %-28s %s\n' "$proto" "$addr" "${proc:--}"
    done
    log_info lanscan "Listed listening ports"
}

if wgp_is_main; then
    case "${1:-}" in
        --ports)   open_ports_show ;;
        --devices) lan_devices_show ;;
        *)         lan_devices_show; open_ports_show ;;
    esac
fi
