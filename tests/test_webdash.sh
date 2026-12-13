#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for the phone web dashboard — modules/10-webdash
source "$TESTS_DIR/../modules/10-webdash/webdash.sh"

assert_eq "json_escape quote"     'a\"b'   "$(json_escape 'a"b')"
assert_eq "json_escape backslash" 'a\\b'   "$(json_escape 'a\b')"
assert_eq "json_escape newline"   'a\nb'   "$(json_escape $'a\nb')"
assert_eq "json_escape tab"       'a\tb'   "$(json_escape $'a\tb')"

wd_out=$(webdash_json < "$FIX/webdash_kv.txt")
assert_true "webdash_json status"   '[[ "$wd_out" == *"\"status\":\"CONNECTED\""* ]]'
assert_true "webdash_json latency"  '[[ "$wd_out" == *"\"latency_ms\":23.4,"* ]]'
assert_true "webdash_json counters" '[[ "$wd_out" == *"\"rx_bytes\":123456789,\"tx_bytes\":987654"* ]]'
assert_true "webdash_json history drops junk" '[[ "$wd_out" == *"\"latency_history\":[20.1,22.5,23.4,25]"* ]]'
assert_true "webdash_json escapes hostname"   '[[ "$wd_out" == *"\"hostname\":\"my \\\"laptop\\\"\""* ]]'
assert_eq "webdash_json empty input is null-safe" '"latency_ms":null' \
    "$(webdash_json </dev/null | grep -o '"latency_ms":null')"
if has_cmd jq; then
    assert_eq "webdash_json valid JSON (jq)" "my \"laptop\"" "$(jq -r .hostname <<<"$wd_out")"
    assert_eq "webdash_json empty valid (jq)" "DISCONNECTED" "$(webdash_json </dev/null | jq -r .status)"
fi

wd_t1=$(webdash_token); wd_t2=$(webdash_token)
assert_true "token is 16 hex chars" '[[ "$wd_t1" =~ ^[0-9a-f]{16}$ ]]'
assert_true "token differs between calls" '[[ "$wd_t1" != "$wd_t2" ]]'
assert_eq "webdash_url" "http://192.168.1.20:8088/abc123/" "$(webdash_url 192.168.1.20 8088 abc123)"
unset wd_out wd_t1 wd_t2
