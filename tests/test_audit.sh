#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the security audit (Member 2)
source "$TESTS_DIR/../modules/02-netinfo/security_audit.sh"

assert_eq "security WPA2" "PASS" "$(rate_security 'WPA1 WPA2')"
assert_eq "security WPA1" "WARN" "$(rate_security WPA1)"
assert_eq "security open" "FAIL" "$(rate_security open)"

neigh=$'192.168.1.1 dev wlan0 lladdr AA:BB:CC:00:00:01 REACHABLE\n192.168.1.9 dev wlan0 lladdr aa:bb:cc:00:00:01 STALE\nfe80::1 dev wlan0 lladdr aa:bb:cc:00:00:01 router STALE'
assert_eq "gateway mac"           "aa:bb:cc:00:00:01" "$(gateway_mac 192.168.1.1 <<<"$neigh")"
assert_eq "duplicate mac (IPv4)"  "192.168.1.9"       "$(shared_gateway_mac 192.168.1.1 aa:bb:cc:00:00:01 <<<"$neigh")"

base=$(mktemp)
assert_eq "baseline first visit" "NEW"     "$(check_baseline 'My Home|192.168.1.1' aa:01 "$base")"
assert_eq "baseline same"        "SAME"    "$(check_baseline 'My Home|192.168.1.1' aa:01 "$base")"
assert_eq "baseline changed"     "CHANGED" "$(check_baseline 'My Home|192.168.1.1' bb:02 "$base")"
rm -f "$base"; unset base neigh

assert_eq "exposed ports skip loopback" "tcp/22" \
    "$(printf 'tcp LISTEN 0 128 0.0.0.0:22 0.0.0.0:*\ntcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:*\nudp UNCONN 0 0 127.0.0.53%%lo:53 0.0.0.0:*\n' | exposed_ports)"
