#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for background chatter detection (Member 3). Never calls the live /proc functions.
source "$TESTS_DIR/../modules/03-usage/chatter.sh"

assert_true "quiet hour 3"            'in_quiet_hour 3'
assert_true "hour 6 is not quiet"     '! in_quiet_hour 6'
assert_true "wrap: 23 is quiet (22-6)" 'in_quiet_hour 23 22 6'
assert_true "wrap: 12 is not quiet"   '! in_quiet_hour 12 22 6'
assert_true "07 (leading zero) not quiet" '! in_quiet_hour "07"'

assert_eq "quiet usage per night" \
    "$(printf '2026-05-02 120000000\n2026-05-03 14000000')" \
    "$(quiet_usage "$FIX/history_chatter.csv")"
assert_eq "chatter kv" \
    "$(printf 'quiet_start=0\nquiet_end=6\nnights=2\nnotable_nights=1\nquiet_total_bytes=134000000\nworst_night=2026-05-02\nworst_bytes=120000000')" \
    "$(chatter_kv "$FIX/history_chatter.csv")"

# A 0,0 row (interface down) and a >3 h gap must not count as quiet-hour traffic
ch_tmp=$(mktemp)
printf '%s\n' 'timestamp,epoch,status,latency_ms,jitter_ms,loss_pct,score,rx_bytes,tx_bytes' \
    '2026-05-02 00:00:00,0,up,1,1,0,90,1000,1000' \
    '2026-05-02 00:10:00,600,up,1,1,0,90,0,0' \
    '2026-05-02 00:20:00,1200,up,1,1,0,90,3000,3000' \
    '2026-05-02 05:00:00,18000,up,1,1,0,90,9000,9000' > "$ch_tmp"
assert_eq "quiet usage skips 0,0 row and >3h gap" "2026-05-02 4000" "$(quiet_usage "$ch_tmp")"
rm -f "$ch_tmp"; unset ch_tmp
