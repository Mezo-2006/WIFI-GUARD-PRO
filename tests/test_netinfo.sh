#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 2 — modules/02-netinfo
source "$TESTS_DIR/../modules/02-netinfo/wifi.sh"
source "$TESTS_DIR/../modules/02-netinfo/public_ip.sh"

out=$(parse_ip_link < "$FIX/ip_link.txt")
assert_eq "ip link: loopback"  "lo UP 65536 00:00:00:00:00:00"    "$(sed -n 1p <<<"$out")"
assert_eq "ip link: ethernet"  "enp0s3 UP 1500 08:00:27:ab:cd:ef" "$(sed -n 2p <<<"$out")"
assert_eq "ip link: wifi down" "wlp2s0 DOWN 1500 3c:22:fb:11:22:33" "$(sed -n 3p <<<"$out")"
assert_eq "dBm -60 → 50%"  "50"  "$(dbm_to_pct -60)"
assert_eq "dBm -20 → 100%" "100" "$(dbm_to_pct -20)"
assert_eq "dBm -95 → 0%"   "0"   "$(dbm_to_pct -95)"
assert_eq "signal label 80" "Excellent" "$(signal_label 80)"
assert_eq "signal label 20" "Weak"      "$(signal_label 20)"
assert_eq "json ip"   "41.33.10.20"    "$(json_field ip < "$FIX/ipinfo.json")"
assert_eq "json org"  "AS8452 TE Data" "$(json_field org < "$FIX/ipinfo.json")"
unset out

# --- netinfo.sh pure helpers (state label, container filter, address lifetime) ---
source "$TESTS_DIR/../modules/02-netinfo/netinfo.sh"

assert_eq "state_label UP"             "UP"      "$(state_label UP)"
assert_eq "state_label DOWN"           "DOWN"    "$(state_label DOWN)"
assert_eq "state_label LOWERLAYERDOWN" "NO-LINK" "$(state_label LOWERLAYERDOWN)"
assert_eq "state_label DORMANT"        "DORMANT" "$(state_label DORMANT)"
assert_eq "state_label weird"          "UNKNOWN" "$(state_label SOMETHING_ELSE)"
assert_eq "state_label empty"          "UNKNOWN" "$(state_label "")"
assert_eq "state_label is case sensitive" "UNKNOWN" "$(state_label up)"

for _ni in veth1a2b br-0f3a9c docker0 virbr0 vnet3; do
    assert_true "is_container_iface $_ni" "is_container_iface $_ni"
done
for _ni in eth0 wlan0 lo enp0s3 wlp2s0 bridge0 br0; do
    assert_true "not a container iface: $_ni" "! is_container_iface $_ni"
done
unset _ni

assert_eq "addr lifetime: static"  "static forever" "$(parse_addr_lifetime < "$FIX/net_ip_addr_static.txt")"
assert_eq "addr lifetime: dynamic" "dhcp 3600"      "$(parse_addr_lifetime < "$FIX/net_ip_addr_dynamic.txt")"
assert_eq "addr lifetime: empty input" ""           "$(parse_addr_lifetime < /dev/null)"
assert_eq "addr lifetime: only first inet line" "static forever" \
    "$(cat "$FIX/net_ip_addr_static.txt" "$FIX/net_ip_addr_dynamic.txt" | parse_addr_lifetime)"
assert_eq "addr lifetime: ipv6-only line ignored" "" \
    "$(echo '2: eth0    inet6 fe80::1/64 scope link \       valid_lft forever preferred_lft forever' | parse_addr_lifetime)"
