#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 1 — modules/01-connectivity
source "$TESTS_DIR/../modules/01-connectivity/connectivity.sh"

assert_eq "parse ping: healthy"     "4 4 0 13.900 14.800 16.000 0.812" "$(parse_ping_output < "$FIX/ping_ok.txt")"
assert_eq "parse ping: 50% loss"    "4 2 50 40.500 42.500 44.500 2.000" "$(parse_ping_output < "$FIX/ping_loss.txt")"
assert_eq "parse ping: unreachable" "4 0 100 - - - -"                   "$(parse_ping_output < "$FIX/ping_down.txt")"
assert_eq "parse ping: empty input" "0 0 100 - - - -"                   "$(parse_ping_output < /dev/null)"
assert_eq "quality score: healthy"  "99" "$(quality_score 14.8 0 0.812)"
assert_eq "quality score: lossy"    "52" "$(quality_score 42.5 50 2)"
assert_eq "quality score: offline"  "0"  "$(quality_score - 100 -)"
assert_eq "grade 99"  "A+" "$(score_grade 99)"
assert_eq "grade 72"  "B"  "$(score_grade 72)"
assert_eq "grade 52"  "D"  "$(score_grade 52)"
assert_eq "grade 10"  "F"  "$(score_grade 10)"
assert_eq "kv_get"    "CONNECTED" "$(printf 'a=1\nstatus=CONNECTED\n' | kv_get status)"
