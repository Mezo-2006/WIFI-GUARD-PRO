#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 3 — modules/03-usage
source "$TESTS_DIR/../modules/03-usage/bandwidth.sh"
source "$TESTS_DIR/../modules/03-usage/quota.sh"

out=$(parse_proc_net_dev "$FIX/proc_net_dev.txt")
assert_eq "/proc/net/dev lines"   "3" "$(wc -l <<<"$out" | tr -d ' ')"
assert_eq "/proc/net/dev enp0s3"  "enp0s3 1073741824 812345 2 5 268435456 402311 1 0" "$(sed -n 2p <<<"$out")"
assert_eq "/proc/net/dev no-space" "wlp2s0 12345 67 0 0 6789 45 0 0" "$(sed -n 3p <<<"$out")"
assert_eq "iface_counters"  "1073741824 268435456" "$(PROC_NET_DEV="$FIX/proc_net_dev.txt" iface_counters enp0s3)"
assert_eq "bandwidth from counters" "1000 500" "$(bw_from_counters 1000 500 3000 1500 2)"
assert_eq "quota 5 GiB of 10 GB"    "50" "$(quota_pct 5368709120 10)"
assert_eq "quota disabled"          "0"  "$(quota_pct 5368709120 0)"
assert_eq "vnstat month total" "month_total=24.00 GiB" "$(parse_vnstat_oneline < "$FIX/vnstat_oneline.txt" | grep '^month_total=')"
unset out
