#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the health digest (Member 5)
source "$TESTS_DIR/../modules/05-reporting/digest.sh"

csv=$(mktemp)
printf '%s\n' "h" "t,50,CONNECTED,999,1,0,1,0,0" "t,100,CONNECTED,10,1,0,100,0,0" \
    "t,200,DISCONNECTED,-,-,100,0,0,0" "t,300,CONNECTED,30,1,0,80,0,0" > "$csv"
assert_eq "digest history window" "3 66.7 20.0 30.0 60" "$(digest_history 100 "$csv")"
assert_eq "digest history empty"  "0 - - - -"           "$(digest_history 1000 "$csv")"
printf '%s\n' "h" "50,60,10,x" "100,130,30,x" "200,290,90,x" > "$csv"
assert_eq "digest outages"        "2 120 90"            "$(digest_outages 100 "$csv")"
assert_eq "digest outages no file" "0 0 0"              "$(digest_outages 0 /nonexistent)"
rm -f "$csv"; unset csv
