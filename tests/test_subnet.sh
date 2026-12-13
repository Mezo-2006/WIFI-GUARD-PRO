#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, assert_*)
# Tests for the subnet calculator (Member 2): pure bit arithmetic, no system calls
source "$TESTS_DIR/../modules/02-netinfo/subnet.sh"

# _sn_row CIDR → "netmask network broadcast first last hosts" on one line
_sn_row() {
    subnet_calc "$1" | awk -F= '{v[$1]=$2} END {print v["netmask"], v["network"], v["broadcast"], v["first_host"], v["last_host"], v["hosts"]}'
}

# --- ip <-> int ---
assert_eq "ip_to_int 0.0.0.0"         "0"          "$(ip_to_int 0.0.0.0)"
assert_eq "ip_to_int 192.168.1.1"     "3232235777" "$(ip_to_int 192.168.1.1)"
assert_eq "ip_to_int 255.255.255.255" "4294967295" "$(ip_to_int 255.255.255.255)"
assert_eq "ip_to_int leading zeros are decimal" "$(ip_to_int 10.8.9.1)" "$(ip_to_int 010.008.009.001)"
assert_eq "int_to_ip 3232235777"      "192.168.1.1"     "$(int_to_ip 3232235777)"
assert_eq "int_to_ip 0"               "0.0.0.0"         "$(int_to_ip 0)"
for _sn_ip in 0.0.0.0 10.0.0.5 172.16.254.3 192.168.81.171 255.255.255.255; do
    assert_eq "round trip $_sn_ip" "$_sn_ip" "$(int_to_ip "$(ip_to_int "$_sn_ip")")"
done

# --- prefix -> mask ---
assert_eq "mask /0"  "0.0.0.0"         "$(prefix_to_mask 0)"
assert_eq "mask /8"  "255.0.0.0"       "$(prefix_to_mask 8)"
assert_eq "mask /20" "255.255.240.0"   "$(prefix_to_mask 20)"
assert_eq "mask /24" "255.255.255.0"   "$(prefix_to_mask 24)"
assert_eq "mask /32" "255.255.255.255" "$(prefix_to_mask 32)"

# --- valid_cidr ---
for _sn_c in 192.168.1.37/24 0.0.0.0/0 255.255.255.255/32 10.0.0.1/8; do
    assert_true "valid_cidr accepts $_sn_c" "valid_cidr $_sn_c"
done
for _sn_c in 300.1.1.1/24 192.168.1.1/33 192.168.1.1 a.b.c.d/24 192.168.1.1/ 192.168.1/24 1.2.3.4.5/24 192.168.1.1/-1 192.168.1.1/ab /24 ""; do
    assert_true "valid_cidr rejects '$_sn_c'" "! valid_cidr '$_sn_c'"
done

# --- subnet_calc: "netmask network broadcast first last hosts" ---
assert_eq "calc 192.168.1.37/24"  "255.255.255.0 192.168.1.0 192.168.1.255 192.168.1.1 192.168.1.254 254"      "$(_sn_row 192.168.1.37/24)"
assert_eq "calc 192.168.81.171/20" "255.255.240.0 192.168.80.0 192.168.95.255 192.168.80.1 192.168.95.254 4094" "$(_sn_row 192.168.81.171/20)"
assert_eq "calc 10.0.0.5/22"      "255.255.252.0 10.0.0.0 10.0.3.255 10.0.0.1 10.0.3.254 1022"                "$(_sn_row 10.0.0.5/22)"
assert_eq "calc /30 (2 hosts)"    "255.255.255.252 192.168.1.4 192.168.1.7 192.168.1.5 192.168.1.6 2"         "$(_sn_row 192.168.1.5/30)"
assert_eq "calc /31 (point to point, no broadcast)" "255.255.255.254 192.168.1.4 - 192.168.1.4 192.168.1.5 2"   "$(_sn_row 192.168.1.5/31)"
assert_eq "calc /32 (single host)" "255.255.255.255 10.1.2.3 - 10.1.2.3 10.1.2.3 1"                           "$(_sn_row 10.1.2.3/32)"
assert_eq "calc 0.0.0.0/0"        "0.0.0.0 0.0.0.0 255.255.255.255 0.0.0.1 255.255.255.254 4294967294"        "$(_sn_row 0.0.0.0/0)"
assert_eq "calc echoes address and prefix" "address=192.168.1.37 prefix=24" \
    "$(subnet_calc 192.168.1.37/24 | sed -n '1,2p' | paste -sd' ' -)"
assert_true "calc rejects an invalid CIDR" "! subnet_calc 192.168.1.1/33 >/dev/null"

# --- ip_in_subnet ---
assert_true "inside: 192.168.1.200 in 192.168.1.37/24"   "ip_in_subnet 192.168.1.200 192.168.1.37/24"
assert_true "outside: 192.168.2.1 not in /24"            "! ip_in_subnet 192.168.2.1 192.168.1.37/24"
assert_true "edge: network address is inside"            "ip_in_subnet 192.168.1.0 192.168.1.37/24"
assert_true "edge: broadcast address is inside"          "ip_in_subnet 192.168.1.255 192.168.1.37/24"
assert_true "edge: one below the network is outside"     "! ip_in_subnet 192.168.0.255 192.168.1.37/24"
assert_true "edge: one above the broadcast is outside"   "! ip_in_subnet 192.168.2.0 192.168.1.37/24"
assert_true "/20 last address is inside"                 "ip_in_subnet 192.168.95.255 192.168.81.171/20"
assert_true "/20 next address is outside"                "! ip_in_subnet 192.168.96.0 192.168.81.171/20"
assert_true "/32 matches only itself"                    "ip_in_subnet 10.1.2.3 10.1.2.3/32"
assert_true "/32 rejects a neighbour"                    "! ip_in_subnet 10.1.2.4 10.1.2.3/32"
assert_true "/0 contains everything"                     "ip_in_subnet 8.8.8.8 0.0.0.0/0"
assert_true "invalid CIDR is never a match"              "! ip_in_subnet 192.168.1.1 192.168.1.0/99"

unset _sn_ip _sn_c
unset -f _sn_row

# --- regression: subnet_default_cidr keeps only a real A.B.C.D/P word ---
# (subshells: the stubs never leak into the shared test shell)
_sn_pick() ( default_iface() { echo eth9; }; iface_ipv4() { echo "$1"; }; subnet_default_cidr "$@" )
_sn_dflt() ( default_iface() { echo eth9; }; iface_ipv4() { echo "$_SN_STUB"; }; subnet_default_cidr )
_SN_STUB="10.0.0.5/24";                 assert_eq "default cidr: plain /24"                 "10.0.0.5/24" "$(_sn_dflt)"
_SN_STUB="10.8.0.6";                    assert_eq "default cidr: VPN point-to-point (no /prefix) gives nothing" "" "$(_sn_dflt)"
_SN_STUB="10.8.0.6 10.0.0.5/24";        assert_eq "default cidr: skips a bare IP, takes the first real CIDR" "10.0.0.5/24" "$(_sn_dflt)"
_SN_STUB="10.0.0.5/24 192.168.1.9/24";  assert_eq "default cidr: several addresses, first wins" "10.0.0.5/24" "$(_sn_dflt)"
_SN_STUB="";                            assert_eq "default cidr: no address gives nothing"  "" "$(_sn_dflt)"
unset _SN_STUB
unset -f _sn_pick _sn_dflt

# --- regression: -h prints only the usage text (no feature tag, no ==== rulers) ---
_sn_help=$(bash "$TESTS_DIR/../modules/02-netinfo/subnet.sh" -h 2>&1)
assert_true "subnet -h: shows Usage"           "grep -q 'Usage:' <<<\"\$_sn_help\""
assert_true "subnet -h: no WGP-FEATURE line"   "! grep -q 'WGP-FEATURE' <<<\"\$_sn_help\""
assert_true "subnet -h: no ==== ruler"         "! grep -q '====' <<<\"\$_sn_help\""
unset _sn_help
