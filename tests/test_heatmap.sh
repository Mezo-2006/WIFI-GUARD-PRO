#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the usage heatmap (Member 3)
source "$TESTS_DIR/../modules/03-usage/heatmap.sh"

assert_eq "tz +0200"  "7200"   "$(tz_offset_seconds +0200)"
assert_eq "tz -0530"  "-19800" "$(tz_offset_seconds -0530)"
assert_eq "tz +0000"  "0"      "$(tz_offset_seconds +0000)"

hm_zero="0"; for _ in {1..23}; do hm_zero+=" 0"; done
hm_fri="0 1200000 2000000"; for _ in {1..21}; do hm_fri+=" 0"; done
hm_matrix=$(heatmap_matrix "$FIX/history_heatmap.csv" 0)
assert_eq "matrix has 7 lines" "7" "$(wc -l <<<"$hm_matrix" | tr -d ' ')"
assert_eq "matrix Fri row" "$hm_fri" "$(sed -n 5p <<<"$hm_matrix")"
assert_eq "matrix Mon row empty" "$hm_zero" "$(sed -n 1p <<<"$hm_matrix")"
assert_eq "matrix Thu row empty" "$hm_zero" "$(sed -n 4p <<<"$hm_matrix")"
assert_eq "matrix Sun row empty" "$hm_zero" "$(sed -n 7p <<<"$hm_matrix")"
assert_eq "samples (reset skipped)" "2" "$(heatmap_samples "$FIX/history_heatmap.csv")"
assert_eq "kv summary (UTC)" \
    "$(printf 'samples=2\ntotal_bytes=3200000\npeak_day=Fri\npeak_hour=2\npeak_bytes=2000000\nbusiest_day=Fri\nquietest_hour=0')" \
    "$(TZ=UTC heatmap_kv "$FIX/history_heatmap.csv")"

hm_render=$(heatmap_render <<<"$hm_matrix")
assert_eq "render: header + 7 rows + legend" "9" "$(wc -l <<<"$hm_render" | tr -d ' ')"
assert_eq "render: rows start Mon..Sun" "Mon Tue Wed Thu Fri Sat Sun" \
    "$(sed -n '2,8p' <<<"$hm_render" | cut -c1-3 | paste -sd' ' -)"
unset hm_zero hm_fri hm_matrix hm_render

# A 0,0 row (interface down) and a >3 h gap must not create intervals
hm_tmp=$(mktemp)
printf '%s\n' 'timestamp,epoch,status,latency_ms,jitter_ms,loss_pct,score,rx_bytes,tx_bytes' \
    '2026-05-01 00:00:00,0,up,1,1,0,90,1000,1000' \
    '2026-05-01 00:10:00,600,up,1,1,0,90,0,0' \
    '2026-05-01 00:20:00,1200,up,1,1,0,90,3000,3000' \
    '2026-05-01 05:00:00,18000,up,1,1,0,90,9000,9000' > "$hm_tmp"
assert_eq "samples (0,0 row and >3h gap skipped)" "1" "$(heatmap_samples "$hm_tmp")"
rm -f "$hm_tmp"; unset hm_tmp
