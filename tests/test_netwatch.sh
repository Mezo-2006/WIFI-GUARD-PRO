#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for the network change watcher (Member 2): parse_monitor_line on a real
# `ip monitor link address route` capture. Never runs ip monitor.
source "$TESTS_DIR/../modules/02-netinfo/netwatch.sh"

# _nw_line N → raw line N of the capture (keeps trailing spaces)
_nw_line() { sed -n "${1}p" "$FIX/net_ip_monitor.txt"; }
# _nw N → parsed result for line N
_nw() { parse_monitor_line "$(_nw_line "$1")"; }

assert_eq "capture has 30 lines" "30" "$(wc -l < "$FIX/net_ip_monitor.txt" | tr -d ' ')"

assert_eq "link down (switched off)" "down|d0 went DOWN (switched off)"        "$(_nw 1)"
assert_eq "link up"                  "up|d0 is UP"                             "$(_nw 3)"
assert_eq "addr add IPv4"            "addr_add|d0 got IPv4 10.9.9.2/24"        "$(_nw 10)"
assert_eq "default route add"        "route_add|Default route via 10.9.9.1 on d0 — internet path added" "$(_nw 15)"
assert_eq "default route del"        "route_del|Default route via 10.9.9.1 on d0 removed — no path to the internet!" "$(_nw 16)"
assert_eq "addr del IPv4"            "addr_del|d0 lost IPv4 10.9.9.2/24"       "$(_nw 17)"
assert_eq "link down again (after addr removed)" "down|d0 went DOWN (switched off)" "$(_nw 22)"
assert_eq "interface deleted"        "gone|d0 was removed"                     "$(_nw 29)"

# noise: continuation lines, fe80, local/broadcast/multicast and non-default routes
for _nw_n in 2 4 8 11 18 23 28 30; do
    assert_eq "noise: continuation line $_nw_n" "" "$(_nw "$_nw_n")"
done
for _nw_n in 5 6 7 9 12 13 14 19 20 21 24 25 26 27; do
    assert_eq "noise: line $_nw_n ($(_nw_line "$_nw_n" | cut -c1-30))" "" "$(_nw "$_nw_n")"
done
assert_eq "exactly 8 of 30 lines are events" "8" \
    "$(n=0; while IFS= read -r l; do [[ -n "$(parse_monitor_line "$l")" ]] && n=$((n+1)); done < "$FIX/net_ip_monitor.txt"; echo "$n")"

# extra edge cases built inline
assert_eq "link up with @peer name" "up|veth0 is UP" \
    "$(parse_monitor_line '5: veth0@if4: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc noqueue state UP group default')"
assert_eq "link UP but no carrier" "down|wlan0 went DOWN (no carrier, e.g. cable or Wi-Fi lost)" \
    "$(parse_monitor_line '3: wlan0: <NO-CARRIER,BROADCAST,MULTICAST,UP> mtu 1500 qdisc noqueue state DOWN group default')"
assert_eq "global IPv6 address is reported" "addr_add|eth0 got IPv6 2001:db8::5/64" \
    "$(parse_monitor_line '2: eth0    inet6 2001:db8::5/64 scope global')"
assert_eq "default route without via" "route_add|Default route on tun0 — internet path added" \
    "$(parse_monitor_line 'default dev tun0 scope link ')"
assert_eq "default route in another table ignored" "" \
    "$(parse_monitor_line 'default via 10.0.0.1 dev eth1 table 100 ')"
assert_eq "empty line is noise" "" "$(parse_monitor_line '')"
assert_eq "tab-indented line is noise" "" "$(parse_monitor_line $'\tvalid_lft forever preferred_lft forever')"

unset _nw_n
unset -f _nw_line _nw

# --- regression: style of a DOWN event ---
assert_true "style down has the red-down marker"  "[[ \"\$(netwatch_style down)\" == *▼* ]]"
assert_true "style new has the up marker"         "[[ \"\$(netwatch_style new)\" == *▲* ]]"

# --- regression: early stop, octal seconds, new-interface-DOWN style ---
# A fake `ip` first on PATH: `ip monitor` exits 1 at once (optionally after one
# event line); every other ip sub-command prints nothing. Each run ends in <1 s.
_nw_dir=$(mktemp -d)
cat > "$_nw_dir/ip" <<'FAKE'
#!/usr/bin/env bash
if [[ "$1" == monitor ]]; then
    [[ "${FAKE_IP_MODE:-}" == newdown ]] && echo '9: newif: <BROADCAST,NOARP> mtu 1500 qdisc noop state DOWN group default'
    exit 1
fi
exit 0
FAKE
chmod +x "$_nw_dir/ip"
_nw_run() { ( PATH="$_nw_dir:$PATH"; netwatch_show "$@" 2>"$_nw_dir/err" ); }

_nw_out=$(_nw_run 1)
assert_true "early stop: warns that ip monitor stopped early" "grep -q 'ip monitor stopped early' <<<\"\$_nw_out\""
assert_true "early stop: still prints the summary"            "grep -q '0 event(s)' <<<\"\$_nw_out\""

_nw_out=$(_nw_run 08)
assert_true "octal: --for 08 accepted as 8 seconds"  "grep -q 'for 8s' <<<\"\$_nw_out\""
assert_true "octal: no 'value too great' on stderr"  "! grep -q 'too great' '$_nw_dir/err'"
assert_true "octal: no 'value too great' on stdout"  "! grep -q 'too great' <<<\"\$_nw_out\""
_nw_out=$(_nw_run 09)
assert_true "octal: --for 09 accepted as 9 seconds"  "grep -q 'for 9s' <<<\"\$_nw_out\""

_nw_out=$(FAKE_IP_MODE=newdown _nw_run 1)
assert_true "new DOWN interface is announced"         "grep -q 'New interface newif appeared (DOWN)' <<<\"\$_nw_out\""
assert_true "new DOWN interface uses the red-down marker" "grep 'New interface newif' <<<\"\$_nw_out\" | grep -q '▼'"
assert_true "new DOWN interface is counted as 1 event"    "grep -q '1 event(s)' <<<\"\$_nw_out\""
assert_eq   "bad seconds are rejected (exit 2)" "2" "$(_nw_run abc >/dev/null 2>&1; echo $?)"

rm -rf "$_nw_dir"
unset _nw_dir _nw_out
unset -f _nw_run

# --- regression: -h prints only the usage text ---
_nw_help=$(bash "$TESTS_DIR/../modules/02-netinfo/netwatch.sh" -h 2>&1)
assert_true "netwatch -h: shows Usage"          "grep -q 'Usage:' <<<\"\$_nw_help\""
assert_true "netwatch -h: no WGP-FEATURE line"  "! grep -q 'WGP-FEATURE' <<<\"\$_nw_help\""
assert_true "netwatch -h: no ==== ruler"        "! grep -q '====' <<<\"\$_nw_help\""
unset _nw_help

# --- DHCP renewal: an address that is already on the interface and is announced
# again is a "renewed" line, not "got IPv4". A real loss then re-add is "got IPv4".
# Fake `ip`: `addr show` lists 10.9.9.2/24 on d0; `monitor` replays FAKE_EVENTS.
_nw_dir=$(mktemp -d)
cat > "$_nw_dir/ip" <<'FAKE'
#!/usr/bin/env bash
if [[ "$1" == monitor ]]; then printf '%s\n' "${FAKE_EVENTS:-}"; exit 1; fi
if [[ "$1" == -o && "$2" == addr ]]; then
    echo '2: d0    inet 10.9.9.2/24 brd 10.9.9.255 scope global d0\       valid_lft 1800sec preferred_lft 1800sec'
fi
exit 0
FAKE
chmod +x "$_nw_dir/ip"
_nw_run() { ( PATH="$_nw_dir:$PATH"; netwatch_show "$@" 2>/dev/null ); }
_nw_old='2: d0    inet 10.9.9.2/24 scope global d0'
_nw_new='2: d0    inet 10.9.9.7/24 scope global d0'

_nw_out=$(FAKE_EVENTS="$_nw_old" _nw_run 1)
assert_true "renewal: existing address is reported as renewed" "grep -q 'd0 renewed 10.9.9.2/24 (DHCP lease refresh, same address)' <<<\"\$_nw_out\""
assert_true "renewal: not reported as got IPv4"                "! grep -q 'got IPv4' <<<\"\$_nw_out\""
assert_true "renewal: summary counts it"                       "grep -q '1 event(s), 1 renewal(s)' <<<\"\$_nw_out\""

_nw_out=$(FAKE_EVENTS="$_nw_new" _nw_run 1)
assert_true "new address: reported as got IPv4"  "grep -q 'd0 got IPv4 10.9.9.7/24' <<<\"\$_nw_out\""
assert_true "new address: not a renewal"         "! grep -q 'renew' <<<\"\$_nw_out\""

_nw_out=$(FAKE_EVENTS="$_nw_old"$'\nDeleted '"$_nw_old"$'\n'"$_nw_old" _nw_run 1)
assert_true "delete then re-add: first is a renewal"   "grep -q 'renewed 10.9.9.2/24' <<<\"\$_nw_out\""
assert_true "delete then re-add: loss is reported"     "grep -q 'd0 lost IPv4 10.9.9.2/24' <<<\"\$_nw_out\""
assert_true "delete then re-add: re-add is got IPv4"   "grep -q 'd0 got IPv4 10.9.9.2/24' <<<\"\$_nw_out\""

rm -rf "$_nw_dir"
unset _nw_dir _nw_out _nw_old _nw_new
unset -f _nw_run

# --- default route deleted while another default is still active: "replaced", not
# "removed — no path". netwatch_has_default 4|6 asks `ip -4/-6 route show default`.
# Fake `ip`: that query prints one default route only when FAKE_DEFAULT=1.
_nw_dir=$(mktemp -d)
cat > "$_nw_dir/ip" <<'FAKE'
#!/usr/bin/env bash
if [[ "$1" == monitor ]]; then printf '%s\n' "${FAKE_EVENTS:-}"; exit 1; fi
if [[ "$1" == -4 && "$2" == route && "$3" == show && "$4" == default ]]; then
    [[ "${FAKE_DEFAULT:-}" == 1 ]] && echo 'default via 10.9.9.1 dev d0 proto dhcp metric 100'
fi
exit 0
FAKE
chmod +x "$_nw_dir/ip"
_nw_run() { ( PATH="$_nw_dir:$PATH"; netwatch_show "$@" 2>/dev/null ); }
_nw_del='Deleted default via 10.9.9.1 dev d0 proto dhcp metric 20100'

_nw_out=$(FAKE_DEFAULT=1 FAKE_EVENTS="$_nw_del" _nw_run 1)
assert_true "default del, another active: says replaced" \
    "grep -q 'Default route via 10.9.9.1 on d0 replaced — another default route is still active' <<<\"\$_nw_out\""
assert_true "default del, another active: no 'no path'"  "! grep -q 'no path' <<<\"\$_nw_out\""
assert_true "default del, another active: no 'removed'"  "! grep -q 'removed' <<<\"\$_nw_out\""
assert_true "default del, another active: yellow ~ marker" \
    "grep 'Default route via' <<<\"\$_nw_out\" | grep -q '~'"

_nw_out=$(FAKE_EVENTS="$_nw_del" _nw_run 1)
assert_true "default del, none left: removed — no path" \
    "grep -q 'removed — no path to the internet!' <<<\"\$_nw_out\""
assert_true "default del, none left: not 'replaced'" "! grep -q 'replaced' <<<\"\$_nw_out\""

# the real VM sequence: new metric-20100 route, metric-100 route, then 20100 deleted
_nw_out=$(FAKE_DEFAULT=1 FAKE_EVENTS=$'default via 10.9.9.1 dev d0 proto dhcp metric 20100\ndefault via 10.9.9.1 dev d0 proto dhcp metric 100\n'"$_nw_del" _nw_run 1)
assert_true "VM sequence: route add is reported"  "grep -q 'internet path added' <<<\"\$_nw_out\""
assert_true "VM sequence: last route line is 'replaced'" \
    "grep 'Default route' <<<\"\$_nw_out\" | tail -n 1 | grep -q 'another default route is still active'"
assert_true "VM sequence: nothing says 'no path'" "! grep -q 'no path' <<<\"\$_nw_out\""

assert_true "netwatch_has_default 4 succeeds when a default exists" \
    "( PATH=\"$_nw_dir:\$PATH\"; FAKE_DEFAULT=1 netwatch_has_default 4 )"
assert_true "netwatch_has_default 4 fails when none exists" \
    "! ( PATH=\"$_nw_dir:\$PATH\"; netwatch_has_default 4 )"

# field_test verdict: a lone "replaced" line is not a bad event
# (test_netinfo.sh sources field_test.sh and runs before this file)
declare -F ft_netwatch_verdict >/dev/null && assert_eq "verdict: 'replaced' default route is not a bad event" "nobad" \
    "$(ft_netwatch_verdict <<<'[x] ~ Default route via 10.0.0.1 on wlan0 replaced — another default route is still active')"

rm -rf "$_nw_dir"
unset _nw_dir _nw_out _nw_del
unset -f _nw_run
