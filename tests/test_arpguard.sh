#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the gateway guard (Member 1)
source "$TESTS_DIR/../modules/01-connectivity/arp_guard.sh"

assert_eq "mac: reachable gateway" "aa:bb:cc:dd:ee:01" "$(grep '^192.168.1.1 ' "$FIX/arp_normal.txt" | parse_neigh_mac)"
assert_eq "mac: stale entry"       "11:22:33:44:55:66" "$(grep '^192.168.1.20 ' "$FIX/arp_normal.txt" | parse_neigh_mac)"
assert_eq "mac: delay entry"       "11:22:33:44:55:77" "$(grep '^192.168.1.31 ' "$FIX/arp_normal.txt" | parse_neigh_mac)"
assert_eq "mac: FAILED is empty"   "" "$(grep '^192.168.1.40 ' "$FIX/arp_normal.txt" | parse_neigh_mac)"
assert_eq "mac: only-failed file"  "" "$(parse_neigh_mac < "$FIX/arp_failed.txt")"
assert_eq "mac: uppercase lowered" "de:ad:be:ef:00:99" "$(grep '^192.168.1.77 ' "$FIX/arp_spoofed.txt" | parse_neigh_mac)"
assert_eq "state: reachable" "REACHABLE" "$(grep '^192.168.1.1 ' "$FIX/arp_normal.txt" | parse_neigh_state)"

assert_eq "dupes: normal table has none" "" "$(find_mac_dupes aa:bb:cc:dd:ee:01 192.168.1.1 < "$FIX/arp_normal.txt")"
assert_eq "dupes: spoofed table (case-insensitive)" "192.168.1.66 192.168.1.77" \
    "$(find_mac_dupes DE:AD:BE:EF:00:99 192.168.1.1 < "$FIX/arp_spoofed.txt" | paste -sd' ' -)"
assert_eq "dupes: gateway itself listed without exclude" "192.168.1.1 192.168.1.66 192.168.1.77" \
    "$(find_mac_dupes de:ad:be:ef:00:99 < "$FIX/arp_spoofed.txt" | paste -sd' ' -)"

assert_eq "verdict: first run"   LEARN   "$(arp_verdict "" aa:bb:cc:dd:ee:01)"
assert_eq "verdict: same MAC"    OK      "$(arp_verdict aa:bb:cc:dd:ee:01 AA:BB:CC:DD:EE:01)"
assert_eq "verdict: changed MAC" ALERT   "$(arp_verdict aa:bb:cc:dd:ee:01 de:ad:be:ef:00:99)"
assert_eq "verdict: no current"  UNKNOWN "$(arp_verdict aa:bb:cc:dd:ee:01 "")"

# baseline file round trip (state dir is a temp dir made by run_tests.sh)
ARP_BASELINE_FILE="$WGP_STATE_DIR/arp_baseline_test"
baseline_save 10.0.0.1 aa:aa:aa:aa:aa:aa eth0 -
baseline_save 10.0.0.2 bb:bb:bb:bb:bb:bb eth0 -
baseline_save 10.0.0.1 cc:cc:cc:cc:cc:cc eth0 -
assert_eq "baseline: re-save replaces" "cc:cc:cc:cc:cc:cc" "$(baseline_get 10.0.0.1 eth0 - | cut -d' ' -f1)"
assert_eq "baseline: other gateway kept" "bb:bb:bb:bb:bb:bb" "$(baseline_get 10.0.0.2 eth0 - | cut -d' ' -f1)"
assert_eq "baseline: unknown gateway empty" "" "$(baseline_get 10.9.9.9 eth0 -)"
assert_eq "baseline: other interface is a different network" "" "$(baseline_get 10.0.0.1 wlan0 -)"
baseline_save 192.168.1.1 11:11:11:11:11:11 wlan0 HomeWiFi
baseline_save 192.168.1.1 22:22:22:22:22:22 wlan0 Cafe
assert_eq "baseline: same gateway IP, other SSID kept apart" "11:11:11:11:11:11 wlan0 HomeWiFi" "$(baseline_get 192.168.1.1 wlan0 HomeWiFi | cut -d' ' -f1,3,4)"
assert_eq "baseline: second SSID" "22:22:22:22:22:22" "$(baseline_get 192.168.1.1 wlan0 Cafe | cut -d' ' -f1)"
assert_eq "baseline: unseen SSID is empty (LEARN, not ALERT)" "" "$(baseline_get 192.168.1.1 wlan0 Hotel)"
printf '172.16.0.1 dd:dd:dd:dd:dd:dd eth1 1700000000\n' >> "$ARP_BASELINE_FILE"
assert_eq "baseline: old 4-field line matches any SSID" "dd:dd:dd:dd:dd:dd 1700000000 eth1 -" "$(baseline_get 172.16.0.1 eth1 AnySsid)"
assert_eq "baseline: no temp files left behind" "0" "$(find "$WGP_STATE_DIR" -name 'arp_baseline_test.*' | wc -l | tr -d ' ')"
