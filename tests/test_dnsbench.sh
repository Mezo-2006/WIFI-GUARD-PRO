#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the DNS benchmark (Member 1)
source "$TESTS_DIR/../modules/01-connectivity/dns_benchmark.sh"

assert_eq "dig time: answered" "23" "$(printf ';; status: NOERROR, id: 1\n;; Query time: 23 msec\n' | parse_dig_time)"
assert_eq "dig time: refused"  ""   "$(printf ';; status: REFUSED, id: 1\n;; Query time: 5 msec\n' | parse_dig_time)"
assert_eq "rank: reliable and fast first" "b c a" \
    "$(printf 'a 5 2 4\nb 20 4 4\nc 30 4 4\n' | rank_dns | cut -d' ' -f1 | paste -sd' ' -)"
