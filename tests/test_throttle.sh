#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the speed limiter's pure helpers (Member 3). Never touches tc.
source "$TESTS_DIR/../modules/03-usage/throttle.sh"

assert_eq "rate 512kbit"   "64000"     "$(rate_to_bps 512kbit)"
assert_eq "rate 1mbit"     "125000"    "$(rate_to_bps 1mbit)"
assert_eq "rate 2.5mbit"   "312500"    "$(rate_to_bps 2.5mbit)"
assert_eq "rate 1gbit"     "125000000" "$(rate_to_bps 1gbit)"
assert_eq "rate 100kbps is bytes/s" "100000" "$(rate_to_bps 100kbps)"
assert_eq "rate is case-insensitive" "125000" "$(rate_to_bps 1MBIT)"
for bad in fast -1mbit ""; do
    out=$(rate_to_bps "$bad"); st=$?
    assert_eq "rate rejects '$bad' (no output)" "" "$out"
    assert_true "rate rejects '$bad' (status)" "(( $st != 0 ))"
done
unset bad out st

assert_eq "burst 1mbit"        "16384"  "$(tc_burst 125000)"
assert_eq "burst large"        "100000" "$(tc_burst 1000000)"
assert_eq "tc_burst rejects text" "" "$(tc_burst abc)"

assert_eq "tc status limited" \
    "$(printf 'upload_limit=1Mbit\ndownload_limit=1Mbit\nlimited=yes')" \
    "$(parse_tc_status <"$FIX/tc_limited.txt")"
assert_eq "tc status none" \
    "$(printf 'upload_limit=none\ndownload_limit=none\nlimited=no')" \
    "$(parse_tc_status <"$FIX/tc_none.txt")"
