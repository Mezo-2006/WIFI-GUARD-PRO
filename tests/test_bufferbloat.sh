#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the bufferbloat test (Member 1) — pure functions only, no network
source "$TESTS_DIR/../modules/01-connectivity/bufferbloat.sh"

PING_TXT=$(printf '%s\n' \
    'PING 8.8.8.8 (8.8.8.8) 56(84) bytes of data.' \
    '64 bytes from 8.8.8.8: icmp_seq=1 ttl=117 time=12.4 ms' \
    '64 bytes from 8.8.8.8: icmp_seq=2 ttl=117 time=11.9 ms' \
    '64 bytes from 8.8.8.8: icmp_seq=3 ttl=117 time=100 ms' \
    '--- 8.8.8.8 ping statistics ---' \
    '3 packets transmitted, 3 received, 0% packet loss, time 401ms' \
    'rtt min/avg/max/mdev = 11.900/41.433/100.000/40.9 ms')

assert_eq "parse_rtts: one value per reply" "12.4 11.9 100" "$(parse_rtts <<<"$PING_TXT" | paste -sd' ' -)"
assert_eq "parse_rtts: no replies" "" "$(printf 'PING x\n1 packets transmitted, 0 received\n' | parse_rtts)"
assert_eq "rtt_stats: odd count"  "5 30.0 50.0 50.0" "$(printf '10\n50\n30\n20\n40\n' | rtt_stats)"
assert_eq "rtt_stats: even count median" "4 25.0 40.0 40.0" "$(printf '40\n10\n30\n20\n' | rtt_stats)"
assert_eq "rtt_stats: p95 of 20 = 19th value" "20 10.5 19.0 20.0" "$(seq 1 20 | rtt_stats)"
assert_eq "rtt_stats: empty" "0 0 0 0" "$(printf '' | rtt_stats)"

assert_eq "grade: +4.9 -> A+"  "A+" "$(bloat_grade 10 14.9)"
assert_eq "grade: +5 -> A"     "A"  "$(bloat_grade 10 15)"
assert_eq "grade: +30 -> B"    "B"  "$(bloat_grade 10 40)"
assert_eq "grade: +60 -> C"    "C"  "$(bloat_grade 10 70)"
assert_eq "grade: +200 -> D"   "D"  "$(bloat_grade 10 210)"
assert_eq "grade: +400 -> F"   "F"  "$(bloat_grade 10 410)"
assert_eq "grade: faster under load -> A+" "A+" "$(bloat_grade 20 10)"
assert_eq "added: never negative" "0.0" "$(bloat_added 20 10)"

# load proof: /proc/net/dev parsing, throughput, validity
DEV=$(printf '%s\n' 'Inter-|   Receive                                                |  Transmit' \
    ' face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed' \
    '    lo: 1000 10 0 0 0 0 0 0 1000 10 0 0 0 0 0 0' \
    '  eth0:123456 100 0 0 0 0 0 0 7890 50 0 0 0 0 0 0')
assert_eq "iface_bytes: rx and tx (no space after colon)" "123456 7890" "$(bloat_iface_bytes eth0 <<<"$DEV")"
assert_eq "iface_bytes: unknown iface" "" "$(bloat_iface_bytes wlan9 <<<"$DEV")"
assert_eq "mbps: 2.5 MB in 2 s = 10 Mbps" "10.00" "$(bloat_mbps 1000000 3500000 10 12)"
assert_eq "mbps: counter went backwards -> 0" "0.00" "$(bloat_mbps 500 100 1 2)"
assert_eq "mbps: zero elapsed -> 0" "0.00" "$(bloat_mbps 0 100 5 5)"
assert_true "load_ok: 8 Mbps is real load" "bloat_load_ok 8.00"
assert_true "load_ok: 0.2 Mbps is failed load" "! bloat_load_ok 0.20"
assert_true "load_ok: empty is failed load" "! bloat_load_ok ''"
BLOAT_DOWN="20 50.0 60.0 70.0"; BLOAT_DOWN_MBPS=0.00; BLOAT_UP="20 90.0 99.0 99.0"; BLOAT_UP_MBPS=0.00
assert_eq "worst_median: no real load -> nothing to grade" "" "$(bloat_worst_median)"
BLOAT_DOWN_MBPS=50.00
assert_eq "worst_median: only the loaded phase counts" "50.0" "$(bloat_worst_median)"
BLOAT_UP_MBPS=9.00
assert_eq "worst_median: highest of the valid phases" "90.0" "$(bloat_worst_median)"
BLOAT_DOWN="0 0 0 0"; BLOAT_DOWN_MBPS=50.00; BLOAT_UP=""; BLOAT_UP_MBPS=""
assert_eq "worst_median: real load but 0 replies -> NOREPLY" "$BLOAT_NOREPLY" "$(bloat_worst_median)"
assert_eq "grade: 0 replies under real load -> F" "F" "$(bloat_grade 10 "$(bloat_worst_median)")"
BLOAT_DOWN="0 0 0 0"; BLOAT_DOWN_MBPS=0.00
assert_eq "worst_median: 0 replies but load failed -> not graded" "" "$(bloat_worst_median)"
assert_true "row: 0 replies under load says no replies" "bloat_row download '0 0 0 0' 10 50.00 20 | grep -q 'no replies'"
assert_true "row: shows replies/sent" "bloat_row download '15 40.0 50.0 60.0' 10 50.00 5 | grep -q '15/20'"
assert_eq "parse_rtts: duplicate replies are skipped" "12.4" "$(printf "64 bytes from x: icmp_seq=1 ttl=60 time=12.4 ms\n64 bytes from x: icmp_seq=1 ttl=60 time=13.0 ms (DUP!)\n" | parse_rtts)"
