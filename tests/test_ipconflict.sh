#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for the duplicate IP check (Member 2): parsers only, never runs arping
source "$TESTS_DIR/../modules/02-netinfo/ip_conflict.sh"

assert_eq "dad: unique (0 responses)"        "UNIQUE" "$(parse_arping_dad < "$FIX/net_arping_unique.txt")"
assert_eq "dad: conflict, MAC lower-cased"   "CONFLICT aa:bb:cc:dd:ee:ff" "$(parse_arping_dad < "$FIX/net_arping_conflict.txt")"
assert_eq "dad: conflict with two MACs"      "CONFLICT aa:bb:cc:dd:ee:ff 11:22:33:44:55:66" "$(parse_arping_dad < "$FIX/net_arping_two.txt")"
assert_eq "dad: empty output is UNKNOWN"     "UNKNOWN" "$(parse_arping_dad < /dev/null)"
assert_eq "dad: garbage is UNKNOWN"          "UNKNOWN" "$(echo 'arping: socket: nope' | parse_arping_dad)"
assert_eq "dad: same MAC twice is listed once" "CONFLICT aa:bb:cc:dd:ee:ff" \
    "$(printf 'Unicast reply from 1.2.3.4 [AA:BB:CC:DD:EE:FF]  1ms\nUnicast reply from 1.2.3.4 [aa:bb:cc:dd:ee:ff]  2ms\nReceived 2 response(s)\n' | parse_arping_dad)"
assert_eq "dad: responses but no MAC is still a CONFLICT" "CONFLICT" "$(printf 'Received 1 response(s)\n' | parse_arping_dad)"

assert_eq "flavor: iputils"      "iputils" "$(echo 'arping from iputils 20221126' | arping_flavor)"
assert_eq "flavor: iputils caps" "iputils" "$(echo 'arping from IPUTILS s20190709' | arping_flavor)"
assert_eq "flavor: Habets arping" "other"  "$(echo 'arping 2.21' | arping_flavor)"
assert_eq "flavor: empty"        "other"   "$(arping_flavor < /dev/null)"

assert_eq "neigh: other MAC claims my IP"   "aa:bb:cc:dd:ee:ff" "$(neigh_claims_ip 192.168.1.5 11:22:33:44:55:66 < "$FIX/net_neigh_conflict.txt")"
assert_eq "neigh: own MAC (upper case) is clear" "" "$(neigh_claims_ip 192.168.1.5 AA:BB:CC:DD:EE:FF < "$FIX/net_neigh_conflict.txt")"
assert_eq "neigh: IP with no entry is clear" ""      "$(neigh_claims_ip 192.168.1.77 11:22:33:44:55:66 < "$FIX/net_neigh_conflict.txt")"
assert_eq "neigh: FAILED entry (no MAC) is clear" "" "$(neigh_claims_ip 192.168.1.9 11:22:33:44:55:66 < "$FIX/net_neigh_conflict.txt")"
assert_eq "neigh: .1 does not match .10 or .100" ""  "$(printf '192.168.1.10 dev e lladdr aa:aa:aa:aa:aa:aa STALE\n192.168.1.100 dev e lladdr bb:bb:bb:bb:bb:bb STALE\n' | neigh_claims_ip 192.168.1.1 11:22:33:44:55:66)"
assert_eq "neigh: two foreign MACs both listed" "aa:aa:aa:aa:aa:aa bb:bb:bb:bb:bb:bb" \
    "$(printf '10.0.0.2 dev e lladdr AA:AA:AA:AA:AA:AA STALE\n10.0.0.2 dev e lladdr bb:bb:bb:bb:bb:bb REACHABLE\n' | neigh_claims_ip 10.0.0.2 11:22:33:44:55:66)"
assert_eq "neigh: empty table is clear" "" "$(neigh_claims_ip 10.0.0.2 11:22:33:44:55:66 < /dev/null)"

# --- regression: our own MAC answering the arping probe is not a conflict ---
# Runs the real ip_conflict_check in a subshell. ic_is_root, arping, cat (our
# MAC), ip and the interface helpers are stubbed as functions, so no root,
# network or real interface is needed.
_ic_run() {   # _ic_run "arping output"  → "active|macs" for the stubbed host
    (
        ic_is_root() { true; }
        _IC_ARPING_OUT="$1"
        default_iface() { echo eth9; }
        iface_ipv4()    { echo "10.0.0.5/24"; }
        cat()           { echo "AA:BB:CC:00:00:99"; }        # /sys/class/net/eth9/address
        ip()            { :; }                                # empty neighbour table
        has_cmd()       { [[ "$1" == arping ]]; }
        arping() { if [[ "$1" == -V ]]; then echo "arping from iputils 20221126"; else printf '%s\n' "$_IC_ARPING_OUT"; fi; }
        ip_conflict_check
        echo "$IC_ACTIVE|$IC_ACTIVE_MACS|$IC_REASON"
    )
}
_ic_own=$'Unicast reply from 10.0.0.5 [AA:BB:CC:00:00:99]  1ms\nReceived 1 response(s)'
_ic_other=$'Unicast reply from 10.0.0.5 [11:22:33:44:55:66]  1ms\nReceived 1 response(s)'
_ic_both=$'Unicast reply from 10.0.0.5 [aa:bb:cc:00:00:99]  1ms\nUnicast reply from 10.0.0.5 [11:22:33:44:55:66]  2ms\nReceived 2 response(s)'
assert_eq "active check ran (stubbed arping, fake root)" "unique||" "$(_ic_run $'Received 0 response(s)')"
assert_eq "own MAC reply is not a conflict"              "unique||" "$(_ic_run "$_ic_own")"
assert_eq "other MAC reply is a conflict with only that MAC" "conflict|11:22:33:44:55:66|" "$(_ic_run "$_ic_other")"
assert_eq "own MAC + other MAC: only the other is reported"  "conflict|11:22:33:44:55:66|" "$(_ic_run "$_ic_both")"
assert_eq "garbage output is unknown, not a conflict"        "unknown||" "$(_ic_run 'something odd')"
unset _ic_own _ic_other _ic_both
unset -f _ic_run
