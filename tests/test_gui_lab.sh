#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the Lab instruments (Member 4)
_lb="$TESTS_DIR/../modules/11-gui/lab.sh"

assert_eq "lab: handshake time leaves out the name lookup" "142" "$(bash -c "source '$_lb'; handshake_ms 0.035 0.177")"
assert_eq "lab: no connection has no time"                 "-"   "$(bash -c "source '$_lb'; handshake_ms 0.035 0.000000")"

_lb_out=$(bash -c "source '$_lb'; parse_doors '127.0.0.1 10.255.255.254'" < "$TESTS_DIR/fixtures/gui_ss_listen.txt")
assert_true "lab: a LAN address is open to the network"     'grep -qx "tcp|8088|network|python3" <<<"$_lb_out"'
assert_true "lab: an address on loopback is private"        'grep -qx "tcp|53|local|" <<<"$_lb_out"'
assert_true "lab: open on any address wins over localhost"  'grep -qx "tcp|22|network|sshd" <<<"$_lb_out"'
assert_eq   "lab: one door per protocol and port"           "4" "$(wc -l <<<"$_lb_out")"

if command -v python3 >/dev/null && command -v curl >/dev/null && command -v ss >/dev/null; then
    _lb_dir=$(mktemp -d); _lb_port=$((20000 + RANDOM % 20000))
    GUI_PORT=$_lb_port GUI_TOKEN=tok WGP_ROOT="$TESTS_DIR/.." WGP_STATE_DIR="$_lb_dir" \
        python3 "$TESTS_DIR/../modules/11-gui/server.py" >/dev/null 2>&1 & _lb_p=$!
    _lb_u="http://127.0.0.1:$_lb_port/tok"
    for _ in {1..40}; do curl -sf "$_lb_u/lab.js" >/dev/null 2>&1 && break; sleep 0.15; done
    assert_true "lab: the server lists its own port" 'curl -s "$_lb_u/api/doors" | grep -q "\"port\": $_lb_port"'
    assert_eq   "lab: serves lab.js" "200" "$(curl -s -o /dev/null -w '%{http_code}' "$_lb_u/lab.js")"
    kill "$_lb_p" 2>/dev/null; wait "$_lb_p" 2>/dev/null; rm -rf "$_lb_dir"
else
    echo "  (python3/curl/ss not installed: lab server tests skipped)"
fi
