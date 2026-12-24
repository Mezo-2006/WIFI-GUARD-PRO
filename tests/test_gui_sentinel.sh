#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the Sentinel (Member 4): the rule checker, then the server against a fake Groq.
if command -v python3 >/dev/null && command -v curl >/dev/null; then
    _sn_dir=$(mktemp -d); _sn_port=$((20000 + RANDOM % 20000)); _sn_fake=$((_sn_port + 1))
    # download above 5 for 2 s: quiet, then one alarm, silent while it lasts, a second one after recovering
    _sn_r=$(python3 - "$TESTS_DIR/../modules/11-gui" "$_sn_dir/pure" <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import sentinel as s
w = s.Sentinel(sys.argv[2])
w.rules = s.clean_rules([{"metric": "download", "when": "above", "value": 5, "seconds": 2, "message": "busy"}])
counts = []
for v in (9, 1, 9, 9, 9, 1, 9, 9, None):
    w.tick({"download": v}); counts.append(len(w.alarms))
print(*counts)
print(len(s.clean_rules([{"metric": "cpu", "when": "above", "value": 1}, {"metric": "loss"}, "x"] * 3)), len(s.clean_rules(None)))
PY
)
    assert_eq "sentinel: alarms once per spike, after it holds" "0 0 0 1 1 1 1 2 2" "$(sed -n 1p <<<"$_sn_r")"
    assert_eq "sentinel: malformed rules are thrown away"      "0 0" "$(sed -n 2p <<<"$_sn_r")"
    assert_true "sentinel: alarm is saved to a TXT report with its time" \
        'grep -qE "^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8}  ALARM  busy" "$_sn_dir"/pure/sentinel_*.txt'

    python3 "$TESTS_DIR/helpers/fake_groq.py" "$_sn_fake" "$_sn_dir/request.json" >/dev/null 2>&1 & _sn_p1=$!
    XDG_CONFIG_HOME="$_sn_dir/cfg" GROQ_API_KEY="gsk_goodgoodgoodgoodgood1234" WGP_GROQ_BASE="http://127.0.0.1:$_sn_fake" \
        GUI_PORT=$_sn_port GUI_TOKEN=tok WGP_ROOT="$TESTS_DIR/.." WGP_STATE_DIR="$_sn_dir/state" WGP_REPORT_DIR="$_sn_dir/reports" \
        python3 "$TESTS_DIR/../modules/11-gui/server.py" >/dev/null 2>&1 & _sn_p2=$!
    _sn_u="http://127.0.0.1:$_sn_port/tok"
    for _ in {1..40}; do curl -sf "$_sn_u/api/sentinel" >/dev/null 2>&1 && break; sleep 0.15; done
    _sn_post() { curl -s -X POST -H 'Content-Type: application/json' -d "$1" "$_sn_u/api/sentinel"; }

    _sn_r=$(_sn_post '{"order":"watch my connection","model":"llama-3.3-70b-versatile"}')
    assert_eq   "sentinel: only the valid rule is kept" "1" "$(grep -o '"metric"' <<<"$_sn_r" | wc -l)"
    for _ in {1..30}; do _sn_r=$(curl -s "$_sn_u/api/sentinel"); grep -q 'Score alarm", "what"' <<<"$_sn_r" && break; sleep 0.3; done
    assert_true "sentinel: live samples raise the alarm" 'grep -q "\"what\": \"score" <<<"$_sn_r"'
    assert_true "sentinel: an empty order stands down"   '_sn_post "{\"order\":\"\"}" | grep -q "\"rules\": \[\]"'
    assert_eq   "sentinel: serves sentinel.js" "200" "$(curl -s -o /dev/null -w '%{http_code}' "$_sn_u/sentinel.js")"

    kill "$_sn_p1" "$_sn_p2" 2>/dev/null; wait "$_sn_p1" "$_sn_p2" 2>/dev/null; rm -rf "$_sn_dir"
else
    echo "  (python3/curl not installed: sentinel tests skipped)"
fi
