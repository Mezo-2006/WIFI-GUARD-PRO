#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for LAN discovery (Member 2): parse_neigh and the first-scan baseline. No pings.
source "$TESTS_DIR/../modules/02-netinfo/lan_scan.sh"

_ls_out=$(parse_neigh 192.168.1.0/24 < "$FIX/net_ip_neigh.txt")
assert_eq "neigh: 3 unique IPv4 devices in the subnet" "3" "$(wc -l <<<"$_ls_out" | tr -d ' ')"
assert_eq "neigh: router first, with its MAC and state" "192.168.1.1 aa:bb:cc:00:00:01 REACHABLE" "$(sed -n 1p <<<"$_ls_out")"
assert_eq "neigh: .5 sorts before .20 (numeric order)" "192.168.1.5 192.168.1.20" \
    "$(awk 'NR==2||NR==3 {print $1}' <<<"$_ls_out" | paste -sd' ' -)"
assert_eq "neigh: duplicate .5 appears once" "1" "$(grep -c '^192\.168\.1\.5 ' <<<"$_ls_out")"
assert_eq "neigh: duplicate keeps the right MAC" "aa:bb:cc:00:00:05" "$(awk '$1=="192.168.1.5"{print $2}' <<<"$_ls_out")"
assert_eq "neigh: IPv6 line skipped"             "0" "$(awk '$1 ~ /:/ {c++} END {print c+0}' <<<"$_ls_out")"
assert_eq "neigh: no fe80 in output"             "0" "$(grep -c 'fe80' <<<"$_ls_out")"
assert_eq "neigh: FAILED entry (.100) skipped"   "0" "$(grep -c '192\.168\.1\.100' <<<"$_ls_out")"
assert_eq "neigh: other-subnet entry skipped"    "0" "$(grep -c '192\.168\.2\.7' <<<"$_ls_out")"
assert_eq "neigh: empty input gives nothing"     ""  "$(parse_neigh 192.168.1.0/24 < /dev/null)"
assert_eq "neigh: other subnet picks other device" "192.168.2.7 aa:bb:cc:00:00:77 REACHABLE" \
    "$(parse_neigh 192.168.2.0/24 < "$FIX/net_ip_neigh.txt")"
assert_eq "neigh: 10.x.y.z sorts numerically past 9" "10.0.0.9 10.0.0.10" \
    "$(printf '10.0.0.10 dev e lladdr aa:aa:aa:aa:aa:10 STALE\n10.0.0.9 dev e lladdr aa:aa:aa:aa:aa:09 STALE\n' \
        | parse_neigh 10.0.0.0/24 | awk '{print $1}' | paste -sd' ' -)"

# --- first-scan baseline: run in a subshell so the overrides never leak ---
_ls_tmp=$(mktemp -d)
(
    KNOWN_DEVICES="$_ls_tmp/known.txt"
    subnet_default_cidr() { echo "192.168.1.37/24"; }
    default_gateway()     { echo "192.168.1.1"; }
    lan_devices() { cat "$_ls_tmp/devices.txt"; }
    printf '%s\n' '192.168.1.1 aa:bb:cc:00:00:01 REACHABLE router' \
                  '192.168.1.5 aa:bb:cc:00:00:05 STALE -' > "$_ls_tmp/devices.txt"
    lan_devices_show > "$_ls_tmp/scan1.txt" 2>&1
    printf '%s\n' '192.168.1.1 aa:bb:cc:00:00:01 REACHABLE router' \
                  '192.168.1.5 aa:bb:cc:00:00:05 STALE -' \
                  '192.168.1.9 AA:BB:CC:00:00:09 REACHABLE -' > "$_ls_tmp/devices.txt"
    lan_devices_show > "$_ls_tmp/scan2.txt" 2>&1
    lan_devices_show > "$_ls_tmp/scan3.txt" 2>&1
)
assert_true "baseline: first scan reports a baseline"   "grep -q 'First scan: saved 2 device' '$_ls_tmp/scan1.txt'"
assert_true "baseline: first scan flags nothing as NEW" "! grep -q 'NEW' '$_ls_tmp/scan1.txt'"
assert_eq   "baseline: known file holds 3 unique MACs after 3 scans" "3" "$(wc -l < "$_ls_tmp/known.txt" | tr -d ' ')"
assert_true "baseline: second scan flags the new device" "grep -q '1 new since last scan' '$_ls_tmp/scan2.txt'"
assert_true "baseline: NEW tag is on the newcomer row"   "grep '192.168.1.9' '$_ls_tmp/scan2.txt' | grep -q 'NEW'"
assert_true "baseline: old devices are not tagged NEW"   "! grep '192.168.1.5 ' '$_ls_tmp/scan2.txt' | grep -q 'NEW'"
assert_true "baseline: router row is marked"             "grep '192.168.1.1 ' '$_ls_tmp/scan2.txt' | grep -q 'router'"
assert_true "baseline: third scan has 0 new (MAC compare ignores case)" "grep -q '3 device(s) found, 0 new' '$_ls_tmp/scan3.txt'"
rm -rf "$_ls_tmp"
unset _ls_out _ls_tmp

# --- regression: broadcast MAC is not a device ---
assert_eq "neigh: ff:ff:ff:ff:ff:ff entry dropped, normal one kept" "192.168.1.20 aa:bb:cc:00:00:20 STALE" \
    "$(printf '192.168.1.1 dev e lladdr FF:FF:FF:FF:FF:FF REACHABLE\n192.168.1.20 dev e lladdr aa:bb:cc:00:00:20 STALE\n' | parse_neigh 192.168.1.0/24)"
assert_eq "neigh: only a broadcast entry gives nothing" "" \
    "$(echo '192.168.1.255 dev e lladdr ff:ff:ff:ff:ff:ff PERMANENT' | parse_neigh 192.168.1.0/24)"

# --- regression: an EMPTY known-devices file still counts as "no baseline yet" ---
_ls_tmp=$(mktemp -d)
(
    KNOWN_DEVICES="$_ls_tmp/known.txt"
    subnet_default_cidr() { echo "192.168.1.37/24"; }
    default_gateway()     { echo "192.168.1.1"; }
    lan_devices() { cat "$_ls_tmp/devices.txt"; }
    : > "$_ls_tmp/devices.txt"
    lan_devices_show > "$_ls_tmp/e1.txt" 2>&1                      # nothing found: leaves an empty file
    echo '192.168.1.5 aa:bb:cc:00:00:05 STALE -' > "$_ls_tmp/devices.txt"
    lan_devices_show > "$_ls_tmp/e2.txt" 2>&1                      # first device ever seen
    lan_devices_show > "$_ls_tmp/e3.txt" 2>&1
)
assert_true "empty baseline: scan with no devices says 0"             "grep -q 'First scan: saved 0 device' '$_ls_tmp/e1.txt'"
assert_true "empty baseline: next scan is still the First scan"       "grep -q 'First scan: saved 1 device' '$_ls_tmp/e2.txt'"
assert_true "empty baseline: first device is not flagged NEW"         "! grep -q 'NEW' '$_ls_tmp/e2.txt'"
assert_true "empty baseline: scan after that is a normal scan, 0 new" "grep -q '1 device(s) found, 0 new' '$_ls_tmp/e3.txt'"
rm -rf "$_ls_tmp"
unset _ls_tmp

# --- regression: with ping missing, the hint goes to stderr, never into the device rows ---
_ls_tmp=$(mktemp -d)
(
    scan_target() { echo "192.168.1.0/24"; }
    has_cmd()     { [[ "$1" != ping ]]; }
    ip()          { echo '192.168.1.5 dev eth0 lladdr aa:bb:cc:00:00:05 REACHABLE'; }
    getent()      { :; }
    lan_devices > "$_ls_tmp/out.txt" 2> "$_ls_tmp/err.txt"
)
assert_eq   "no ping: stdout holds only device rows" "192.168.1.5 aa:bb:cc:00:00:05 REACHABLE -" "$(cat "$_ls_tmp/out.txt")"
assert_true "no ping: hint printed on stderr"        "grep -q 'ping not found' '$_ls_tmp/err.txt'"
rm -rf "$_ls_tmp"
unset _ls_tmp
