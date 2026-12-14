#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Integration test of the GUI chat: real server.py talking to a fake Groq server.
if command -v python3 >/dev/null && command -v curl >/dev/null; then
    _gc_dir=$(mktemp -d); _gc_port=$((20000 + RANDOM % 20000)); _gc_fake=$((_gc_port + 1)); _gc_tok=testtoken1234
    python3 "$TESTS_DIR/helpers/fake_groq.py" "$_gc_fake" "$_gc_dir/request.json" >/dev/null 2>&1 & _gc_p1=$!
    XDG_CONFIG_HOME="$_gc_dir/cfg" GROQ_API_KEY="" WGP_GROQ_BASE="http://127.0.0.1:$_gc_fake" GUI_PORT=$_gc_port GUI_TOKEN=$_gc_tok \
        WGP_ROOT="$TESTS_DIR/.." WGP_STATE_DIR="$_gc_dir/state" python3 "$TESTS_DIR/../modules/11-gui/server.py" >/dev/null 2>&1 & _gc_p2=$!
    _gc_u="http://127.0.0.1:$_gc_port/$_gc_tok/api"
    for _ in {1..40}; do curl -sf "$_gc_u/chat/status" >/dev/null 2>&1 && break; sleep 0.15; done
    _gc_post() { curl -s -X POST -H 'Content-Type: application/json' -d "$2" "$_gc_u/$1"; }

    assert_true "chat: starts with no key"            'curl -s "$_gc_u/chat/status" | grep -q "\"configured\": false"'
    assert_true "chat: a wrong key is refused kindly" '_gc_post chat/key "{\"key\":\"gsk_wrongwrongwrongwrong9999\"}" | grep -q "did not accept"'
    assert_true "chat: nonsense key is refused"       '_gc_post chat/key "{\"key\":\"rm -rf /\"}" | grep -q "does not look like"'
    assert_true "chat: chat without a key is refused" '_gc_post chat "{\"model\":\"m\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}" | grep -q "Groq API key"'
    _gc_r=$(_gc_post chat/key '{"key":"gsk_goodgoodgoodgoodgood1234"}')
    assert_true "chat: a good key is accepted"        'grep -q "\"ok\": true" <<<"$_gc_r"'
    assert_true "chat: speech models are not offered" '! grep -q whisper <<<"$_gc_r"'
    assert_eq   "chat: key file is private (600)"     "600" "$(stat -c %a "$_gc_dir/cfg/wifiguard/agent.groq.key")"
    assert_true "chat: the key is never sent back"    '! curl -s "$_gc_u/chat/status" | grep -q goodgood'
    _gc_r=$(_gc_post chat '{"model":"llama-3.1-8b-instant","messages":[{"role":"user","content":"Is my internet ok?"}]}')
    assert_eq   "chat: reply is streamed token by token" "Your connection is fine." \
        "$(grep -o '"t": *"[^"]*"' <<<"$_gc_r" | sed 's/.*: *"//; s/"$//' | tr -d '\n')"
    assert_true "chat: stream ends with done"         'grep -q "\"done\": *true" <<<"$_gc_r"'
    assert_true "chat: chosen model is forwarded"     'grep -q "llama-3.1-8b-instant" "$_gc_dir/request.json"'
    assert_true "chat: live numbers are given to the model" 'grep -q "LIVE MEASUREMENTS" "$_gc_dir/request.json"'
    assert_true "chat: host name is NOT sent"         '! grep -qi "$(hostname)" "$_gc_dir/request.json" || [ -z "$(hostname)" ]'
    assert_true "chat: only user/assistant roles accepted" '_gc_post chat "{\"model\":\"m\",\"messages\":[{\"role\":\"system\",\"content\":\"x\"}]}" | grep -q "Write a message"'
    _gc_post chat/forget '{}' >/dev/null
    assert_true "chat: key can be removed"            '[ ! -e "$_gc_dir/cfg/wifiguard/agent.groq.key" ]'

    kill "$_gc_p1" "$_gc_p2" 2>/dev/null; wait "$_gc_p1" "$_gc_p2" 2>/dev/null; rm -rf "$_gc_dir"
else
    echo "  (python3/curl not installed: chat tests skipped)"
fi
