#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 1 — modules/01-connectivity
source "$TESTS_DIR/../modules/01-connectivity/connectivity.sh"

assert_eq "parse ping: healthy"     "4 4 0 13.900 14.800 16.000 0.812" "$(parse_ping_output < "$FIX/ping_ok.txt")"
assert_eq "parse ping: 50% loss"    "4 2 50 40.500 42.500 44.500 2.000" "$(parse_ping_output < "$FIX/ping_loss.txt")"
assert_eq "parse ping: unreachable" "4 0 100 - - - -"                   "$(parse_ping_output < "$FIX/ping_down.txt")"
assert_eq "parse ping: empty input" "0 0 100 - - - -"                   "$(parse_ping_output < /dev/null)"
assert_eq "quality score: healthy"  "99" "$(quality_score 14.8 0 0.812)"
assert_eq "quality score: lossy"    "52" "$(quality_score 42.5 50 2)"
assert_eq "quality score: offline"  "0"  "$(quality_score - 100 -)"
assert_eq "grade 99"  "A+" "$(score_grade 99)"
assert_eq "grade 72"  "B"  "$(score_grade 72)"
assert_eq "grade 52"  "D"  "$(score_grade 52)"
assert_eq "grade 10"  "F"  "$(score_grade 10)"
assert_eq "kv_get"    "CONNECTED" "$(printf 'a=1\nstatus=CONNECTED\n' | kv_get status)"

# -----------------------------------------------------------------------------
# Offline tests with mocks. Every mock lives inside a ( subshell ) or $( ... ),
# so it never leaks into the other test files (run_tests.sh sources them all
# into one shell). Results are asserted in the parent so PASS/FAIL count.
# -----------------------------------------------------------------------------

# _t1_http URL CODE → "<printed code>|<return status>" with curl mocked
_t1_http() {
    (
        # shellcheck disable=SC2329  # mock, called by http_check
        curl() { printf '%s' "$T1_CODE"; }
        T1_CODE="$2"
        out=$(http_check "$1"); rc=$?
        printf '%s|%s' "$out" "$rc"
    )
}
T1_204="http://connectivitycheck.gstatic.com/generate_204"
assert_eq "http_check: generate_204 + 204 → ok"            "204|0" "$(_t1_http "$T1_204" 204)"
assert_eq "http_check: generate_204 + 302 → captive (fail)" "302|1" "$(_t1_http "$T1_204" 302)"
assert_eq "http_check: generate_204 + 200 → captive (fail)" "200|1" "$(_t1_http "$T1_204" 200)"
assert_eq "http_check: normal URL + 200 → ok"               "200|0" "$(_t1_http "http://example.test/" 200)"
assert_eq "http_check: normal URL + 301 → ok"               "301|0" "$(_t1_http "http://example.test/" 301)"
assert_eq "http_check: normal URL + 500 → fail"             "500|1" "$(_t1_http "http://example.test/" 500)"
assert_eq "http_check: curl prints nothing → 000"           "000|1" "$(_t1_http "http://example.test/" "")"
assert_eq "http_check: curl missing → returns 2, no crash"  "|2" "$(
    (
        # shellcheck disable=SC2329
        has_cmd() { [[ "$1" != curl ]] && command -v "$1" >/dev/null 2>&1; }
        out=$(http_check "$T1_204"); printf '%s|%s' "$out" "$?"
    ))"

# --- tcp_probe / tcp_reach input validation and missing-tool handling --------
assert_eq "tcp_probe: port 'abc' rejected" "1" "$(tcp_probe 127.0.0.1 abc >/dev/null; echo $?)"
assert_eq "tcp_probe: empty host rejected" "1" "$(tcp_probe "" 443 >/dev/null; echo $?)"
assert_eq "tcp_probe/tcp_reach: no timeout cmd → 2" "2 2" "$(
    (
        # shellcheck disable=SC2329
        has_cmd() { [[ "$1" != timeout ]] && command -v "$1" >/dev/null 2>&1; }
        tcp_probe 1.1.1.1 443 >/dev/null; a=$?
        tcp_reach >/dev/null; b=$?
        echo "$a $b"
    ))"
assert_eq "tcp_reach: first open target wins, host:port split" "0|9.9.9.9 443|5.0 9.9.9.9:443" "$(
    (
        TCP_PROBE_TARGETS="1.1.1.1:443 9.9.9.9:443 8.8.8.8:443"
        # shellcheck disable=SC2329
        tcp_probe() { echo "$1 $2" >>"$T1_LOG"; [[ "$1" == 9.9.9.9 ]] && { printf '5.0'; return 0; }; return 1; }
        T1_LOG=$(mktemp)
        out=$(tcp_reach); rc=$?
        printf '%s|%s|%s' "$rc" "$(tail -n 1 "$T1_LOG")" "$out"
        rm -f "$T1_LOG"
    ))"

# --- conn_quick: ICMP first, TCP fallback ------------------------------------
# shellcheck disable=SC2329
_t1_quick() {   # _t1_quick PING_MODE TCP_MODE → "<output>|<rc>"
    (
        T1_PING="$1" T1_TCP="$2"
        ping() { [[ "$T1_PING" == ok ]] && echo "64 bytes from 8.8.8.8: icmp_seq=1 ttl=117 time=14.2 ms"; return 0; }
        tcp_reach() { [[ "$T1_TCP" == ok ]] && { printf '7.5 1.1.1.1:443'; return 0; }; return 1; }
        out=$(conn_quick); printf '%s|%s' "$out" "$?"
    )
}
assert_eq "conn_quick: ping answers → ping time"           "14.2|0" "$(_t1_quick ok ok)"
assert_eq "conn_quick: ping blocked, TCP works → TCP time" "7.5|0"  "$(_t1_quick fail ok)"
assert_eq "conn_quick: both fail → offline"                "|1"     "$(_t1_quick fail fail)"

# --- ping_all: really parallel, output in PING_TARGETS order -----------------
# Proof of parallelism without timing: each mocked ping waits (bounded) until
# ALL hosts have started. Run one after another, the first would never see the
# others and would report failure. Host "a" also finishes last on purpose.
assert_eq "ping_all: parallel and in PING_TARGETS order" \
    "a 1 1 0 1 1 1 0|b 1 1 0 2 2 2 0|c 1 1 0 3 3 3 0" "$(
    (
        PING_TARGETS="a b c"
        T1_BAR=$(mktemp -d)
        # shellcheck disable=SC2329
        ping_target() {
            local i n
            : >"$T1_BAR/$1"
            for ((i = 0; i < 100; i++)); do
                n=$(find "$T1_BAR" -type f | wc -l)
                ((n >= 3)) && break
                sleep 0.05
            done
            ((n >= 3)) || { echo "$1 0 0 100 - - - -"; return; }
            [[ "$1" == a ]] && sleep 0.3          # first target finishes last
            case "$1" in a) echo "a 1 1 0 1 1 1 0" ;; b) echo "b 1 1 0 2 2 2 0" ;; c) echo "c 1 1 0 3 3 3 0" ;; esac
        }
        ping_all | paste -sd'|' -
        rm -rf "$T1_BAR"
    ))"
assert_eq "ping_all: target with no output → 100% loss line" "4 4 0 1 1 1 0|0 0 100 - - - -" "$(
    (
        PING_TARGETS="good bad"
        # shellcheck disable=SC2329
        ping_target() { [[ "$1" == good ]] && echo "4 4 0 1 1 1 0"; return 0; }
        ping_all | paste -sd'|' -
    ))"
assert_eq "ping_all: does not wait for the caller's own background jobs" "fast" "$(
    (
        PING_TARGETS="x"
        # shellcheck disable=SC2329
        ping_target() { echo "1 1 0 1 1 1 0"; }
        sleep 30 & T1_BG=$!
        ping_all >/dev/null
        if kill -0 "$T1_BG" 2>/dev/null; then echo fast; else echo waited; fi
        kill "$T1_BG" 2>/dev/null
    ))"

# --- connectivity_kv with every probe mocked ----------------------------------
# _t1_kv PING TCP DNS HTTP_CODE → the kv lines we check, joined by spaces
#   PING: ok|fail   TCP: ok|fail   DNS: ok|fail   HTTP_CODE: what curl prints
# shellcheck disable=SC2329
_t1_kv() {
    (
        T1_PING="$1" T1_TCP="$2" T1_DNS="$3" T1_CODE="$4"
        PING_TARGETS="8.8.8.8 1.1.1.1 9.9.9.9"
        HTTP_TEST_URL="http://connectivitycheck.gstatic.com/generate_204"
        log_info() { :; }; log_warn() { :; }; log_error() { :; }
        timeout() { :; }   # so has_cmd timeout is true on every machine
        ping_target() {
            if [[ "$T1_PING" == ok ]]; then echo "4 4 0 10.000 20.000 30.000 1.000"
            else echo "4 0 100 - - - -"; fi
        }
        tcp_reach() { [[ "$T1_TCP" == ok ]] && { printf '12.3 1.1.1.1:443'; return 0; }; return 1; }
        dns_check() { [[ "$T1_DNS" == ok ]] && { printf '142.250.1.1'; return 0; }; return 1; }
        curl() { printf '%s' "$T1_CODE"; }
        # one awk picks the keys we check, in this order (fewer processes = faster)
        connectivity_kv | awk -F= -v keys="status targets_ok latency_ms icmp_ok tcp_ok tcp_target tcp_ms dns_ok http_ok http_code captive_portal score" '
            BEGIN { n = split(keys, k, " ") }
            { v[$1] = substr($0, length($1) + 2) }
            END { for (i = 1; i <= n; i++) printf "%s=%s ", k[i], v[k[i]] }'
    )
}
assert_eq "connectivity_kv: ICMP blocked, TCP works → CONNECTED" \
    "status=CONNECTED targets_ok=0/3 latency_ms=12.3 icmp_ok=0 tcp_ok=1 tcp_target=1.1.1.1:443 tcp_ms=12.3 dns_ok=1 http_ok=1 http_code=204 captive_portal=0 score=100 " \
    "$(_t1_kv fail ok ok 204)"
assert_eq "connectivity_kv: ping and TCP fail → DISCONNECTED" \
    "status=DISCONNECTED targets_ok=0/3 latency_ms=- icmp_ok=0 tcp_ok=0 tcp_target=- tcp_ms=- dns_ok=0 http_ok=0 http_code=000 captive_portal=0 score=0 " \
    "$(_t1_kv fail fail fail 000)"
assert_eq "connectivity_kv: pings ok → icmp_ok=1, TCP not tried" \
    "status=CONNECTED targets_ok=3/3 latency_ms=20.0 icmp_ok=1 tcp_ok=- tcp_target=- tcp_ms=- dns_ok=1 http_ok=1 http_code=204 captive_portal=0 score=99 " \
    "$(_t1_kv ok fail ok 204)"
assert_eq "connectivity_kv: generate_204 gets 302 → LIMITED + captive portal" \
    "status=LIMITED targets_ok=3/3 latency_ms=20.0 icmp_ok=1 tcp_ok=- tcp_target=- tcp_ms=- dns_ok=1 http_ok=0 http_code=302 captive_portal=1 score=49 " \
    "$(_t1_kv ok ok ok 302)"
assert_eq "connectivity_kv: HTTP 000 → LIMITED, not a captive portal" \
    "status=LIMITED targets_ok=3/3 latency_ms=20.0 icmp_ok=1 tcp_ok=- tcp_target=- tcp_ms=- dns_ok=1 http_ok=0 http_code=000 captive_portal=0 score=49 " \
    "$(_t1_kv ok ok ok 000)"
assert_eq "connectivity_kv: DNS fails → LIMITED" \
    "status=LIMITED targets_ok=3/3 latency_ms=20.0 icmp_ok=1 tcp_ok=- tcp_target=- tcp_ms=- dns_ok=0 http_ok=1 http_code=204 captive_portal=0 score=49 " \
    "$(_t1_kv ok ok fail 204)"
assert_eq "connectivity_kv: ICMP blocked + captive portal → LIMITED" \
    "status=LIMITED targets_ok=0/3 latency_ms=12.3 icmp_ok=0 tcp_ok=1 tcp_target=1.1.1.1:443 tcp_ms=12.3 dns_ok=1 http_ok=0 http_code=200 captive_portal=1 score=50 " \
    "$(_t1_kv fail ok ok 200)"

# --- median_of (pure helper) and the exit-code mapping -----------------------
assert_eq "median_of: odd count"       "48.0"  "$(printf '48\n42\n193\n' | median_of)"
assert_eq "median_of: even count"      "45.0"  "$(printf '40\n50\n' | median_of)"
assert_eq "median_of: single value"    "7.5"   "$(printf '7.5\n' | median_of)"
assert_eq "median_of: empty input"     "-"     "$(printf '' | median_of)"
assert_eq "median_of: only dashes"     "-"     "$(printf -- '-\n-\n' | median_of)"
assert_eq "median_of: unsorted, 4 vals" "35.0" "$(printf '100\n10\n50\n20\n' | median_of)"
assert_eq "median_of: values on one line" "20.0" "$(echo '30 10 20' | median_of)"

_t1_exit() { status_exit_code "$1"; echo $?; }
assert_eq "exit code: CONNECTED"    "0" "$(_t1_exit CONNECTED)"
assert_eq "exit code: LIMITED"      "1" "$(_t1_exit LIMITED)"
assert_eq "exit code: DISCONNECTED" "2" "$(_t1_exit DISCONNECTED)"

# median beats mean with an outlier: 42 / 48 / 193 ms targets
_t1_median_kv() {
    (
        # shellcheck disable=SC2329  # mocks, called by connectivity_kv
        ping_all() { printf '%s\n' "4 4 0 40 42 45 1.0" "4 4 0 46 48 50 2.0" "4 4 0 190 193 200 3.0"; }
        dns_check() { printf '1.2.3.4'; }
        curl() { printf '204'; }
        PING_TARGETS="8.8.8.8 1.1.1.1 9.9.9.9"
        connectivity_kv | awk -F= -v keys="latency_ms latency_avg_ms latency_best_ms best_target jitter_ms" '
            BEGIN { n = split(keys, k, " ") }
            { v[$1] = $2 }
            END { for (i = 1; i <= n; i++) printf "%s=%s ", k[i], v[k[i]] }'
    )
}
assert_eq "connectivity_kv: median latency, mean, best target" \
    "latency_ms=48.0 latency_avg_ms=94.3 latency_best_ms=42.0 best_target=8.8.8.8 jitter_ms=2.0 " \
    "$(_t1_median_kv)"
