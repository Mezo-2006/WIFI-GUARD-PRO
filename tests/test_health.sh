#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for link health score and cause (Member 3)
source "$TESTS_DIR/../modules/03-usage/link_health.sh"

assert_eq "health: no packets"   "0.000 100 A" "$(health_score 0 0 0)"
assert_eq "health: clean"        "0.000 100 A" "$(health_score 1000 0 0)"
assert_eq "health: 1% bad"       "1.000 80 C"  "$(health_score 1000 5 5)"
assert_eq "health: terrible"     "6.000 0 F"   "$(health_score 1000 50 10)"
assert_eq "health: 0.3% bad"     "0.300 94 B"  "$(health_score 1000 3 0)"

assert_eq "cause: crc"      "Corrupted frames: bad cable, loose connector or Wi-Fi interference" "$(health_cause 3 0 0 0 0 0 0)"
assert_eq "cause: frame"    "Corrupted frames: bad cable, loose connector or Wi-Fi interference" "$(health_cause 0 1 0 0 0 0 0)"
assert_eq "cause: fifo"     "The card's receive buffer overflowed: CPU too busy or traffic bursts" "$(health_cause 0 0 1 0 0 0 0)"
assert_eq "cause: missed"   "The card's receive buffer overflowed: CPU too busy or traffic bursts" "$(health_cause 0 0 0 1 0 0 0)"
assert_eq "cause: carrier"  "Link lost carrier: cable unplugged or port/driver problem" "$(health_cause 0 0 0 0 1 0 0)"
assert_eq "cause: collisions" "Collisions: duplex mismatch or old hub" "$(health_cause 0 0 0 0 0 1 0)"
assert_eq "cause: drops"    "Packets dropped by the kernel: queue full or filtered/unsupported protocol" "$(health_cause 0 0 0 0 0 0 4)"
assert_eq "cause: clean"    "No errors — the link is clean" "$(health_cause 0 0 0 0 0 0 0)"
assert_eq "cause: crc wins over drops" "Corrupted frames: bad cable, loose connector or Wi-Fi interference" "$(health_cause 1 0 0 0 0 0 9)"

hl_proc="$PROC_NET_DEV"; hl_sys="$SYS_NET"
PROC_NET_DEV="$FIX/proc_net_dev.txt"; SYS_NET="$FIX/sys_net"; INTERFACE=enp0s3
hl_kv=$(link_health_kv)
INTERFACE=""; PROC_NET_DEV="$hl_proc"; SYS_NET="$hl_sys"
assert_eq "kv interface" "interface=enp0s3" "$(grep '^interface=' <<<"$hl_kv")"
assert_eq "kv packets"   "packets=1214656"  "$(grep '^packets=' <<<"$hl_kv")"
assert_eq "kv errors"    "errors=3"         "$(grep '^errors=' <<<"$hl_kv")"
assert_eq "kv drops"     "drops=5"          "$(grep '^drops=' <<<"$hl_kv")"
assert_eq "kv grade"     "grade=A"          "$(grep '^grade=' <<<"$hl_kv")"
assert_eq "kv cause (crc from /sys)" "cause=Corrupted frames: bad cable, loose connector or Wi-Fi interference" "$(grep '^cause=' <<<"$hl_kv")"
unset hl_proc hl_sys hl_kv

assert_eq "cause: errors only (no /sys detail)" "Interface errors reported by the driver (details: ip -s link)" "$(health_cause 0 0 0 0 0 0 0 4)"
assert_eq "cause: errs=0 is clean" "No errors — the link is clean" "$(health_cause 0 0 0 0 0 0 0 0)"
