#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the mini status line (Member 4)
source "$TESTS_DIR/../modules/04-interface/mini.sh"

assert_eq "mini: online"  "● 14.2 ms │ ↓ 8.00 Kbps ↑ 800 bps │ eth0" "$(format_mini 14.2 1000 100 eth0)"
assert_eq "mini: offline" "○ offline │ ↓ 0 bps ↑ 0 bps │ eth0"       "$(format_mini "" 0 0 eth0)"
