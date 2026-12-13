#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for per-app data usage parser (Member 3)
source "$TESTS_DIR/../modules/03-usage/app_usage.sh"

assert_eq "ss parse: per process, biggest first" \
    "$(printf 'firefox 5243880 16999 2\nspotify 2097152 800 1\n(hidden) 1024 4096 1')" \
    "$(parse_ss_bytes <"$FIX/ss_tinp.txt")"
assert_eq "ss parse: empty input" "" "$(parse_ss_bytes </dev/null)"
assert_eq "ss parse: ESTAB state column" "curl 500 100 1" \
    "$(printf 'ESTAB 0 0 1.1.1.1:1 2.2.2.2:443 users:(("curl",pid=1,fd=3))\n\t cubic bytes_sent:100 bytes_received:500\n' | parse_ss_bytes)"
