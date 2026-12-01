#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 5 — modules/05-reporting
source "$TESTS_DIR/../modules/05-reporting/history.sh"

assert_eq "stats_of"        "10.0 20.0 30.0 3" "$(printf '10\n20\n30\n' | stats_of)"
assert_eq "stats_of empty"  "- - - 0"          "$(stats_of < /dev/null)"
csv=$(mktemp)
printf '%s\n' "$HISTORY_HEADER" "t1,1,CONNECTED,12.5,1,0,98,1,1" "t2,2,DISCONNECTED,-,-,100,0,1,1" > "$csv"
assert_eq "history_column latency" "$(printf '12.5\n0')" "$(WGP_HISTORY_CSV="$csv" history_column latency_ms)"
assert_eq "history_column score"   "$(printf '98\n0')"   "$(WGP_HISTORY_CSV="$csv" history_column score)"
rm -f "$csv"; unset csv
