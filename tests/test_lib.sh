#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for lib/common.sh and lib/ui_kit.sh (shared helpers)
source "$TESTS_DIR/../lib/ui_kit.sh"

assert_eq "human_bytes 512"          "512 B"      "$(human_bytes 512)"
assert_eq "human_bytes 1536"         "1.50 KiB"   "$(human_bytes 1536)"
assert_eq "human_bytes 1 GiB"        "1.00 GiB"   "$(human_bytes 1073741824)"
assert_eq "human_duration 0"         "0s"         "$(human_duration 0)"
assert_eq "human_duration 3725"      "1h 2m 5s"   "$(human_duration 3725)"
assert_eq "human_duration 90061"     "1d 1h 1m 1s" "$(human_duration 90061)"
assert_eq "bits_rate 1.25 MB/s"      "10.00 Mbps" "$(bits_rate 1250000)"
assert_eq "bits_rate 100 B/s"        "800 bps"    "$(bits_rate 100)"
assert_eq "sparkline scaling"        "▁▅█"        "$(sparkline 0 5 10)"
assert_eq "sparkline all zero"       "▁▁"         "$(sparkline 0 0)"
assert_true "is_number 12.5"         "is_number 12.5"
assert_true "is_number rejects abc"  "! is_number abc"
