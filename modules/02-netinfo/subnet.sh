#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Subnet Calculator
#  modules/02-netinfo/subnet.sh
#
#  • From an address in CIDR form (192.168.1.37/24) works out the netmask,
#    network address, broadcast address, first/last usable host and host count
#  • Uses plain Bash bit arithmetic: an IPv4 address is just a 32-bit number
#  • With no argument it uses the primary interface's own address
#
#  Usage:  bash subnet.sh [CIDR] | --kv [CIDR] | -h
# WGP-FEATURE: --subnet | Subnet calculator (network, broadcast, host range)
# =============================================================================
# shellcheck source=netinfo.sh
source "$(dirname "${BASH_SOURCE[0]}")/netinfo.sh"

# ip_to_int A.B.C.D → one 32-bit number (each octet shifted into its place)
ip_to_int() {
    local a b c d
    IFS=. read -r a b c d <<< "$1"
    echo $(( (10#$a << 24) | (10#$b << 16) | (10#$c << 8) | 10#$d ))
}

# int_to_ip N → A.B.C.D (take each 8-bit slice back out)
int_to_ip() {
    local n="$1"
    echo "$(( (n >> 24) & 255 )).$(( (n >> 16) & 255 )).$(( (n >> 8) & 255 )).$(( n & 255 ))"
}

# prefix_to_mask P → dotted netmask (P ones followed by 32-P zeros)
prefix_to_mask() {
    local p="$1"
    int_to_ip $(( (0xFFFFFFFF << (32 - p)) & 0xFFFFFFFF ))
}

# valid_cidr A.B.C.D/P → returns 0 if 4 octets are 0-255 and prefix is 0-32
valid_cidr() {
    local ip="${1%%/*}" p="${1#*/}" o
    [[ "$1" == */* ]] || return 1
    [[ "$ip" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
    [[ "$p" =~ ^[0-9]{1,2}$ ]] || return 1
    for o in ${ip//./ }; do
        (( 10#$o <= 255 )) || return 1
    done
    (( 10#$p <= 32 ))
}

# ip_in_subnet IP CIDR → returns 0 if IP lies inside the network
ip_in_subnet() {
    local p="${2#*/}" mask
    valid_cidr "$2" || return 1
    mask=$(( (0xFFFFFFFF << (32 - 10#$p)) & 0xFFFFFFFF ))
    # same network bits on both sides means same subnet
    (( ($(ip_to_int "$1") & mask) == ($(ip_to_int "${2%%/*}") & mask) ))
}

# subnet_calc CIDR → key=value lines (pure: no system calls)
subnet_calc() {
    valid_cidr "$1" || return 1
    local addr="${1%%/*}" p="$((10#${1#*/}))"
    local ipn mask wild net bc first last hosts bcs
    ipn=$(ip_to_int "$addr")
    mask=$(( (0xFFFFFFFF << (32 - p)) & 0xFFFFFFFF ))
    wild=$(( ~mask & 0xFFFFFFFF ))      # host bits = inverted mask
    net=$(( ipn & mask ))               # AND with mask keeps the network part
    bc=$(( net | wild ))                # OR with host bits = all ones
    case "$p" in
        32) first=$ipn; last=$ipn; hosts=1; bcs="-" ;;             # single host
        31) first=$net; last=$bc;  hosts=2; bcs="-" ;;             # RFC 3021 link
        *)  first=$(( net + 1 )); last=$(( bc - 1 ))
            hosts=$(( (1 << (32 - p)) - 2 )); bcs=$(int_to_ip "$bc") ;;
    esac
    echo "address=$addr"
    echo "prefix=$p"
    echo "netmask=$(int_to_ip "$mask")"
    echo "network=$(int_to_ip "$net")"
    echo "broadcast=$bcs"
    echo "first_host=$(int_to_ip "$first")"
    echo "last_host=$(int_to_ip "$last")"
    echo "hosts=$hosts"
}

# ip_to_bin A.B.C.D → 11000000.10101000.00000001.00100101
ip_to_bin() {
    local n bits="" i
    n=$(ip_to_int "$1")
    for (( i = 31; i >= 0; i-- )); do
        bits+=$(( (n >> i) & 1 ))
        (( i > 0 && i % 8 == 0 )) && bits+="."
    done
    echo "$bits"
}

# subnet_default_cidr → first IPv4/prefix of the primary interface
subnet_default_cidr() {
    # keep only a real A.B.C.D/P word: a point-to-point line (VPN) has no /prefix
    iface_ipv4 "$(default_iface)" | tr ' ' '\n' | awk '$1 ~ /^[0-9.]+\/[0-9]+$/ {print $1; exit}'
}

# subnet_pick [CIDR] → the given CIDR, or the default one (empty if none)
subnet_pick() {
    if [[ -n "${1:-}" ]]; then echo "$1"; else subnet_default_cidr; fi
}

subnet_kv() {
    local cidr; cidr=$(subnet_pick "${1:-}")
    if [[ -z "$cidr" ]]; then msg_err "No IPv4 address found; give one like 192.168.1.10/24"; return 1; fi
    if ! valid_cidr "$cidr"; then msg_err "Invalid CIDR '$cidr' (use A.B.C.D/P, prefix 0-32)"; return 1; fi
    subnet_calc "$cidr"
}

subnet_show() {
    local cidr; cidr=$(subnet_pick "${1:-}")
    if [[ -z "$cidr" ]]; then msg_err "No IPv4 address found; give one like 192.168.1.10/24"; return 1; fi
    if ! valid_cidr "$cidr"; then msg_err "Invalid CIDR '$cidr' (use A.B.C.D/P, prefix 0-32)"; return 1; fi
    local k v address prefix netmask network broadcast first_host last_host hosts
    # subnet_calc prints key=value lines, so we can load them as variables
    while IFS='=' read -r k v; do printf -v "$k" '%s' "$v"; done < <(subnet_calc "$cidr")
    section "Subnet Calculator  •  $cidr"
    kv "Address"     "$address"
    kv "Netmask"     "$netmask  (/$prefix)"
    kv "Network"     "$network"
    kv "Broadcast"   "$broadcast"
    kv "First host"  "$first_host"
    kv "Last host"   "$last_host"
    kv "Usable hosts" "$hosts"
    echo
    msg_info "Binary view (the first $prefix bits are the network part, the rest identify the host)"
    kv "Address bits" "$(ip_to_bin "$address")"
    kv "Netmask bits" "$(ip_to_bin "$netmask")"
    kv "Network bits" "$(ip_to_bin "$network")"
    log_info subnet "Calculated $cidr"
}

if wgp_is_main; then
    case "${1:-}" in
        -h|--help) sed -n '3,11p' "$0" ;;
        --kv)      subnet_kv "${2:-}" ;;
        *)         subnet_show "${1:-}" ;;
    esac
fi
