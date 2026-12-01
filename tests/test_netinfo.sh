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
