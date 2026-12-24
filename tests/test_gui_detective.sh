#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the Detective (Member 4): probe parsers, then the whole loop against a fake Groq.
_dt_probe="$TESTS_DIR/../modules/11-gui/probe.sh"

# ping_summary and grade_ping are pure: feed them saved ping output
_dt_sum() { bash -c "source '$_dt_probe'; ping_summary" < "$TESTS_DIR/fixtures/$1"; }
assert_eq "detective: healthy ping has no loss" "0" "$(_dt_sum ping_ok.txt | awk '{print $1}')"
assert_eq "detective: dead ping is 100% and no average" "100 -" "$(_dt_sum ping_down.txt)"
assert_eq "detective: grades" "ok warn warn bad" \
    "$(bash -c "source '$_dt_probe'; echo \$(grade_ping 0 12 100) \$(grade_ping 25 12 100) \$(grade_ping 0 180 100) \$(grade_ping 100 - 100)")"
assert_true "detective: unknown probe is refused" '! bash "$_dt_probe" "rm" >/dev/null 2>&1'

if command -v python3 >/dev/null; then
    _dt_obj() { python3 -c "import sys; sys.path.insert(0, '$TESTS_DIR/../modules/11-gui'); import detective as d; print(d.objection($1))"; }
    assert_true "detective: slow line must check traffic" \
        '_dt_obj "{\"adapter\": \"OK\", \"router\": \"OK\", \"internet\": \"WARN: slow\"}, \"none\"" | grep -q check_traffic'
    assert_true "detective: cannot say fine after a failure" \
        '_dt_obj "{\"adapter\": \"OK\", \"router\": \"OK\", \"dns\": \"BAD: x\"}, \"none\"" | grep -q culprit'
    assert_eq "detective: clean results may be closed" "" "$(_dt_obj '{"adapter": "OK", "router": "OK", "dns": "OK"}, "none"')"
fi

if command -v python3 >/dev/null && command -v curl >/dev/null; then
    _dt_dir=$(mktemp -d); _dt_port=$((20000 + RANDOM % 20000)); _dt_fake=$((_dt_port + 1))
    python3 "$TESTS_DIR/helpers/fake_groq.py" "$_dt_fake" "$_dt_dir/request.json" >/dev/null 2>&1 & _dt_p1=$!
    XDG_CONFIG_HOME="$_dt_dir/cfg" GROQ_API_KEY="gsk_goodgoodgoodgoodgood1234" WGP_GROQ_BASE="http://127.0.0.1:$_dt_fake" \
        GUI_PORT=$_dt_port GUI_TOKEN=tok WGP_ROOT="$TESTS_DIR/.." WGP_STATE_DIR="$_dt_dir/state" \
        python3 "$TESTS_DIR/../modules/11-gui/server.py" >/dev/null 2>&1 & _dt_p2=$!
    _dt_u="http://127.0.0.1:$_dt_port/tok"
    for _ in {1..40}; do curl -sf "$_dt_u/api/chat/status" >/dev/null 2>&1 && break; sleep 0.15; done
    _dt_r=$(curl -s -X POST -H 'Content-Type: application/json' \
        -d '{"model":"llama-3.3-70b-versatile","case":"nothing loads","drill":"dns"}' "$_dt_u/api/detective")

    assert_true "detective: tests are streamed to the page"  'grep -q "\"type\": \"result\", \"hop\": \"dns\", \"status\": \"bad\"" <<<"$_dt_r"'
    assert_true "detective: refuses an early verdict"        '(( $(grep -c "\"type\": \"probe\"" <<<"$_dt_r") == 3 ))'
    assert_true "detective: drill is marked solved"          'grep -q "\"solved\": true" <<<"$_dt_r"'
    assert_true "detective: AI is not told about the drill"  '! grep -qi "drill" "$_dt_dir/request.json"'
    assert_true "detective: host name is NOT sent"           '! grep -qi "$(hostname)" "$_dt_dir/request.json" || [ -z "$(hostname)" ]'
    for _dt_f in fx.css fx.js detective.js; do
        assert_eq "detective: serves $_dt_f" "200" "$(curl -s -o /dev/null -w '%{http_code}' "$_dt_u/$_dt_f")"
    done
    assert_eq "detective: other files stay private" "404" "$(curl -s -o /dev/null -w '%{http_code}' "$_dt_u/../server.py")"

    kill "$_dt_p1" "$_dt_p2" 2>/dev/null; wait "$_dt_p1" "$_dt_p2" 2>/dev/null; rm -rf "$_dt_dir"
else
    echo "  (python3/curl not installed: detective server tests skipped)"
fi
