#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for usage spikes and forecast (Member 3)
source "$TESTS_DIR/../modules/03-usage/anomaly.sh"

csv=$(mktemp)
printf '%s\n' "h" "t1,0,C,1,1,0,9,0,0" "t2,10,C,1,1,0,9,1000,0" "t3,20,C,1,1,0,9,2000,0" \
    "t4,30,C,1,1,0,9,5002000,0" "t5,40,C,1,1,0,9,10,0" > "$csv"
assert_eq "rates skip counter reset" "$(printf '100 t2\n100 t3\n500000 t4')" "$(history_rates "$csv")"
assert_eq "spike found"       "500000 t4" "$(history_rates "$csv" | find_spikes)"
assert_eq "no data, no spike" ""          "$(find_spikes </dev/null)"
assert_eq "forecast"          "300"       "$(forecast_bytes 100 10 30)"
assert_eq "forecast day zero" "3000"      "$(forecast_bytes 100 0 30)"
rm -f "$csv"; unset csv
assert_true "cycle days are sane" 'read -r e t <<<"$(cycle_days)"; (( e >= 1 && e <= t && t >= 28 && t <= 31 ))'
