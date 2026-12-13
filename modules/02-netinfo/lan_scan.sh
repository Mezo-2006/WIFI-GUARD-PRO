#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ LAN Device Discovery & Open Ports
#  modules/02-netinfo/lan_scan.sh
#
#  • Ping-sweeps the real local subnet (from the interface's CIDR) in parallel,
#    then reads the neighbour (ARP) table: IP, MAC, hostname, state
#  • Subnets bigger than 1024 hosts: only the /24 around this device is scanned
#  • Lists services listening on this machine (ss -tuln)
#  • Flags NEW devices never seen before (intruder hint) using a known-devices
#    file; the very first scan only saves the baseline
#
#  Only scans YOUR OWN local network.  Usage: bash lan_scan.sh [--devices|--ports]
# =============================================================================
# shellcheck source=subnet.sh
source "$(dirname "${BASH_SOURCE[0]}")/subnet.sh"

KNOWN_DEVICES="$WGP_STATE_DIR/known_devices.txt"
MAX_SWEEP_HOSTS=1024     # above this we only scan one /24 (big sweeps are slow and noisy)

# scan_target → CIDR to sweep: the interface's own network, or the /24 around
# this device when that network is too big
scan_target() {
    local cidr hosts
    cidr=$(subnet_default_cidr)
    [[ -z "$cidr" ]] && return 1
    hosts=$(subnet_calc "$cidr" | awk -F= '$1=="hosts" {print $2}')
    if (( hosts > MAX_SWEEP_HOSTS )); then
        cidr="${cidr%%/*}/24"
    fi
    echo "$cidr"
}

# ping_sweep FIRST_INT LAST_INT → ping every address in the range, 64 at a time
ping_sweep() {
    local n count=0
    for (( n = $1; n <= $2; n++ )); do
        ping -n -c 1 -W 1 "$(int_to_ip "$n")" >/dev/null 2>&1 &
        (( ++count % 64 == 0 )) && wait
    done
    wait
}

# parse_neigh CIDR (stdin: `ip neigh show`) → "ip mac state" lines, IPv4 only,
# with a MAC, inside CIDR, sorted by IP, one line per IP
parse_neigh() {
    local cidr="$1" ip rest mac st
    while read -r ip rest; do
        [[ "$ip" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || continue     # skip IPv6 lines
        [[ "$rest" == *lladdr* ]] || continue                # skip FAILED/INCOMPLETE
        ip_in_subnet "$ip" "$cidr" || continue
        mac=$(awk '{for (i=1;i<NF;i++) if ($i=="lladdr") {print $(i+1); exit}}' <<< "$rest")
        [[ "${mac,,}" == ff:ff:ff:ff:ff:ff ]] && continue    # broadcast is not a device
        st=${rest##* }
        echo "$ip $mac $st"
    done | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n -u
}

# lan_devices → "ip mac state hostname" lines
lan_devices() {
    local cidr first last ip mac st hn
    cidr=$(scan_target) || return 1
    first=$(subnet_calc "$cidr" | awk -F= '$1=="first_host" {print $2}')
    last=$(subnet_calc "$cidr" | awk -F= '$1=="last_host" {print $2}')
    if has_cmd ping; then
        ping_sweep "$(ip_to_int "$first")" "$(ip_to_int "$last")"
    else
        # stderr: stdout of this function is read as device rows
        msg_warn "ping not found: showing only devices already in the ARP table" >&2
    fi
    ip neigh show 2>/dev/null | parse_neigh "$cidr" | while read -r ip mac st; do
        hn=$(getent hosts "$ip" 2>/dev/null | awk '{print $2}')
        echo "$ip $mac $st ${hn:--}"
    done
}

lan_devices_show() {
    section "LAN Devices  •  $(now_ts)"
    local cidr full net
    full=$(subnet_default_cidr)
    cidr=$(scan_target)
    if [[ -z "$cidr" ]]; then msg_warn "No IPv4 network to scan."; return 1; fi
    net=$(subnet_calc "$cidr" | awk -F= '$1=="network" {print $2}')
    if [[ "$cidr" != "$full" ]]; then
        msg_info "Network $full is large (more than $MAX_SWEEP_HOSTS hosts): scanning only $net/24, a big sweep would be slow and noisy."
    fi
    msg_info "Scanning $net/${cidr#*/} … (a /24 takes about 4 s, up to ~20 s for large networks)"
    local baseline=0
    [[ -s "$KNOWN_DEVICES" ]] || baseline=1      # no (or empty) file = no baseline yet
    touch "$KNOWN_DEVICES"
    local gw self n=0 new=0 ip mac st hn tag
    gw=$(default_gateway)
    self=${full%%/*}
    printf '\n  %s%-16s %-19s %-11s %-24s %s%s\n' "$C_BOLD" IP MAC STATE HOSTNAME NOTE "$C_RESET"
    printf '  %-16s %-19s %-11s %-24s %s\n' "$self" "(this device)" "-" "$(hostname)" "${C_CYAN}you${C_RESET}"
    while read -r ip mac st hn; do
        ((n++)); tag=""
        [[ "$ip" == "$gw" ]] && tag="${C_MAGENTA}router${C_RESET}"
        if ! grep -qFxi "$mac" "$KNOWN_DEVICES"; then
            echo "$mac" >> "$KNOWN_DEVICES"
            # on the first scan everything is unknown, so we do not call it NEW
            if ((baseline == 0)); then
                ((new++))
                tag+=" ${C_YELLOW}★ NEW${C_RESET}"
            fi
        fi
        printf '  %-16s %-19s %-11s %-24.24s %s\n' "$ip" "$mac" "$st" "$hn" "$tag"
    done < <(lan_devices)
    echo
    if ((baseline == 1)); then
        msg_ok "First scan: saved $n device(s) as the baseline; later scans flag new ones."
    else
        msg_ok "$n device(s) found, $new new since last scan"
    fi
    ((new > 0)) && log_warn lanscan "$new new device(s) detected on $net/${cidr#*/}"
    log_info lanscan "Found $n devices on $net/${cidr#*/}"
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
