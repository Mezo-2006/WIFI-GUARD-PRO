#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 2 — modules/02-netinfo
source "$TESTS_DIR/../modules/02-netinfo/wifi.sh"
source "$TESTS_DIR/../modules/02-netinfo/public_ip.sh"

out=$(parse_ip_link < "$FIX/ip_link.txt")
assert_eq "ip link: loopback"  "lo UP 65536 00:00:00:00:00:00"    "$(sed -n 1p <<<"$out")"
assert_eq "ip link: ethernet"  "enp0s3 UP 1500 08:00:27:ab:cd:ef" "$(sed -n 2p <<<"$out")"
assert_eq "ip link: wifi down" "wlp2s0 DOWN 1500 3c:22:fb:11:22:33" "$(sed -n 3p <<<"$out")"
assert_eq "dBm -60 → 50%"  "50"  "$(dbm_to_pct -60)"
assert_eq "dBm -20 → 100%" "100" "$(dbm_to_pct -20)"
assert_eq "dBm -95 → 0%"   "0"   "$(dbm_to_pct -95)"
assert_eq "signal label 80" "Excellent" "$(signal_label 80)"
assert_eq "signal label 20" "Weak"      "$(signal_label 20)"
assert_eq "json ip"   "41.33.10.20"    "$(json_field ip < "$FIX/ipinfo.json")"
assert_eq "json org"  "AS8452 TE Data" "$(json_field org < "$FIX/ipinfo.json")"
unset out

# --- netinfo.sh pure helpers (state label, container filter, address lifetime) ---
source "$TESTS_DIR/../modules/02-netinfo/netinfo.sh"

assert_eq "state_label UP"             "UP"      "$(state_label UP)"
assert_eq "state_label DOWN"           "DOWN"    "$(state_label DOWN)"
assert_eq "state_label LOWERLAYERDOWN" "NO-LINK" "$(state_label LOWERLAYERDOWN)"
assert_eq "state_label DORMANT"        "DORMANT" "$(state_label DORMANT)"
assert_eq "state_label weird"          "UNKNOWN" "$(state_label SOMETHING_ELSE)"
assert_eq "state_label empty"          "UNKNOWN" "$(state_label "")"
assert_eq "state_label is case sensitive" "UNKNOWN" "$(state_label up)"

for _ni in veth1a2b br-0f3a9c docker0 virbr0 vnet3; do
    assert_true "is_container_iface $_ni" "is_container_iface $_ni"
done
for _ni in eth0 wlan0 lo enp0s3 wlp2s0 bridge0 br0; do
    assert_true "not a container iface: $_ni" "! is_container_iface $_ni"
done
unset _ni

assert_eq "addr lifetime: static"  "static forever" "$(parse_addr_lifetime < "$FIX/net_ip_addr_static.txt")"
assert_eq "addr lifetime: dynamic" "dhcp 3600"      "$(parse_addr_lifetime < "$FIX/net_ip_addr_dynamic.txt")"
assert_eq "addr lifetime: empty input" ""           "$(parse_addr_lifetime < /dev/null)"
assert_eq "addr lifetime: only first inet line" "static forever" \
    "$(cat "$FIX/net_ip_addr_static.txt" "$FIX/net_ip_addr_dynamic.txt" | parse_addr_lifetime)"
assert_eq "addr lifetime: ipv6-only line ignored" "" \
    "$(echo '2: eth0    inet6 fe80::1/64 scope link \       valid_lft forever preferred_lft forever' | parse_addr_lifetime)"

# --- field_test.sh pure helpers (redaction, check-result formatting, parsers) ---
source "$TESTS_DIR/../modules/02-netinfo/field_test.sh"

# redact_macs: keep the vendor (3 pairs), mask the rest; only exact 6-pair tokens
assert_eq "redact_macs: lower case"   "aa:bb:cc:xx:xx:xx" "$(redact_macs <<<'aa:bb:cc:dd:ee:ff')"
assert_eq "redact_macs: upper case"   "AA:BB:CC:xx:xx:xx" "$(redact_macs <<<'AA:BB:CC:DD:EE:FF')"
assert_eq "redact_macs: inside text"  "link/ether 08:00:27:xx:xx:xx brd ff:ff:ff:xx:xx:xx" \
    "$(redact_macs <<<'link/ether 08:00:27:ab:cd:ef brd ff:ff:ff:ff:ff:ff')"
assert_eq "redact_macs: two MACs separated by one space" "aa:bb:cc:xx:xx:xx 11:22:33:xx:xx:xx" \
    "$(redact_macs <<<'aa:bb:cc:dd:ee:ff 11:22:33:44:55:66')"
assert_eq "redact_macs: three MACs in a row" "a1:b2:c3:xx:xx:xx a1:b2:c4:xx:xx:xx a1:b2:c5:xx:xx:xx" \
    "$(redact_macs <<<'a1:b2:c3:00:00:01 a1:b2:c4:00:00:02 a1:b2:c5:00:00:03')"
assert_eq "redact_macs: MAC at line start and end" "[00:15:5d:xx:xx:xx]" "$(redact_macs <<<'[00:15:5d:6d:7d:9c]')"
assert_eq "redact_macs: IPv4 untouched"  "192.168.1.10/24 10.0.0.1" "$(redact_macs <<<'192.168.1.10/24 10.0.0.1')"
assert_eq "redact_macs: time untouched"  "[19:15:31] eth0 is UP" "$(redact_macs <<<'[19:15:31] eth0 is UP')"
assert_eq "redact_macs: IPv6 untouched"  "2001:db8:aa:bb:cc:dd:ee:ff fe80::42:aff:fe00:103" \
    "$(redact_macs <<<'2001:db8:aa:bb:cc:dd:ee:ff fe80::42:aff:fe00:103')"
assert_eq "redact_macs: 7 pairs untouched" "aa:bb:cc:dd:ee:ff:11" "$(redact_macs <<<'aa:bb:cc:dd:ee:ff:11')"
assert_eq "redact_macs: empty input" "" "$(redact_macs <<<'')"

# redact_public / redact_literal
assert_eq "redact_public: key=value lines" \
    "public_ip=[redacted]|isp=[redacted]|city=[redacted]|region=[redacted]|country=EG|timezone=Africa/Cairo" \
    "$(redact_public <<<$'public_ip=41.33.10.20\nisp=AS8452 TE Data\ncity=Cairo\nregion=Cairo Governorate\ncountry=EG\ntimezone=Africa/Cairo' | paste -sd'|' -)"
assert_eq "redact_public: human labels" "  Public IP          [redacted]" "$(redact_public <<<'  Public IP          41.33.10.20')"
assert_eq "redact_public: ISP / Org label" "  ISP / Org          [redacted]" "$(redact_public <<<'  ISP / Org          AS8452 TE Data')"
assert_eq "redact_public: Location label" "  Location           [redacted]" "$(redact_public <<<'  Location           Cairo, Cairo, EG')"
assert_eq "redact_public: other lines kept" "  Hostname           laptop" "$(redact_public <<<'  Hostname           laptop')"
assert_eq "redact_literal: every copy" "ip [redacted] and [redacted]" "$(redact_literal 41.33.10.20 <<<'ip 41.33.10.20 and 41.33.10.20')"

# redact_ipv6: global addresses (2000::/3) hidden; link-local, loopback, ULA, IPv4, times, dates, MACs kept
assert_eq "redact_ipv6: full address with /64" "inet6 [ipv6-redacted] scope global" \
    "$(redact_ipv6 <<<'inet6 2a02:8109:a1c0:3e00:1234:5678:9abc:def0/64 scope global')"
assert_eq "redact_ipv6: compressed" "ipv6=[ipv6-redacted]" "$(redact_ipv6 <<<'ipv6=2001:db8::1')"
assert_eq "redact_ipv6: two addresses" "[ipv6-redacted] and [ipv6-redacted]" \
    "$(redact_ipv6 <<<'2001:db8::1/64 and 3fff:1::2')"
assert_eq "redact_ipv6: link-local, loopback, ULA kept" "fe80::1/64 ::1 fd12:3456::1" \
    "$(redact_ipv6 <<<'fe80::1/64 ::1 fd12:3456::1')"
assert_eq "redact_ipv6: IPv4, time, date, masked MAC kept" "192.168.1.5 20:03:34 2026-12-13 aa:bb:cc:xx:xx:xx" \
    "$(redact_ipv6 <<<'192.168.1.5 20:03:34 2026-12-13 aa:bb:cc:xx:xx:xx')"
assert_eq "ft_redact on" "x aa:bb:cc:xx:xx:xx" "$(FT_REDACT=1 ft_redact <<<'x aa:bb:cc:dd:ee:ff')"
assert_eq "ft_redact off keeps text" "x aa:bb:cc:dd:ee:ff" "$(FT_REDACT=0 ft_redact <<<'x aa:bb:cc:dd:ee:ff')"
assert_eq "ft_redact hides the learned public IP" "ping [redacted]" "$(FT_REDACT=1 FT_PUBLIC_IP=41.33.10.20 ft_redact <<<'ping 41.33.10.20')"

# check-result formatting
assert_eq "ft_format_line PASS" "PASS  netinfo ipv4 — eth0 has 10.0.0.5/24" "$(ft_format_line PASS "netinfo ipv4" "eth0 has 10.0.0.5/24")"
assert_eq "ft_format_line FAIL" "FAIL  subnet — bad"  "$(ft_format_line FAIL subnet bad)"
assert_eq "ft_format_line SKIP pads the status" "SKIP  wifi — no adapter" "$(ft_format_line SKIP wifi "no adapter")"
assert_eq "ft_format_line without reason" "WARN  audit" "$(ft_format_line WARN audit)"

# small parsers
assert_eq "ft_kv_get"             "eth0"  "$(ft_kv_get interface <<<$'hostname=h\ninterface=eth0')"
assert_eq "ft_kv_get keeps '='"   "a=b"   "$(ft_kv_get x <<<'x=a=b')"
assert_eq "ft_kv_get missing key" ""      "$(ft_kv_get nope <<<'a=1')"
assert_true "ft_is_uint 120"    "ft_is_uint 120"
assert_true "ft_is_uint rejects text" "! ft_is_uint 12a"
assert_true "ft_is_uint rejects empty" "! ft_is_uint ''"
assert_true "ft_is_ip IPv4"     "ft_is_ip 41.33.10.20"
assert_true "ft_is_ip IPv6"     "ft_is_ip 2001:db8::1"
assert_true "ft_is_ip rejects 999.1.1.1" "! ft_is_ip 999.1.1.1"
assert_true "ft_is_ip rejects '-'" "! ft_is_ip -"
assert_true "ft_is_ip rejects text" "! ft_is_ip hello"
assert_eq "ft_has_bash_error: syntax error" "line 3: syntax error near x" "$(ft_has_bash_error <<<$'ok\nline 3: syntax error near x')"
assert_true "ft_has_bash_error: command not found" "ft_has_bash_error <<<'foo: command not found' >/dev/null"
assert_true "ft_has_bash_error: unbound variable" "ft_has_bash_error <<<'x: unbound variable' >/dev/null"
assert_true "ft_has_bash_error: too great"  "ft_has_bash_error <<<'value too great for base' >/dev/null"
assert_true "ft_has_bash_error: script line error" "ft_has_bash_error <<<'x.sh: line 5: foo: command not found' >/dev/null"
assert_true "ft_has_bash_error: bash: prefix" "ft_has_bash_error <<<'bash: x.sh: No such file or directory' >/dev/null"
assert_true "ft_has_bash_error: SSID 'invalid-guest' is not an error" "! ft_has_bash_error <<<'  invalid-guest 78% 6 WPA2'"
assert_true "ft_has_bash_error: device 'No such file' is not an error" "! ft_has_bash_error <<<'  10.0.0.7 aa:bb:cc:xx:xx:xx REACHABLE No such file'"
assert_true "ft_has_bash_error: clean output" "! ft_has_bash_error <<<'valid_lft 3600sec preferred_lft 3600sec'"

_ft_ifaces=$'\n━━ Interfaces ━━\n  IFACE TYPE STATE\n  lo loopback LOOP\n  eth0 ethernet UP\n  37 container/VM interface(s) hidden — run with --all to show them'
assert_eq "ft_count_iface_rows (hidden note is not a row)" "2" "$(ft_count_iface_rows <<<"$_ft_ifaces")"
assert_eq "ft_count_iface_rows (nothing)" "0" "$(ft_count_iface_rows <<<'no table here')"
unset _ft_ifaces
assert_eq "ft_count_scan_rows" "2" "$(ft_count_scan_rows <<<$'  SSID SIGNAL CHAN\n  Home 78% 6 WPA2\n  Cafe 41% 11 open\n  ➜ Most congested channel: 6')"
assert_eq "ft_kernel_brd" "192.168.95.255" "$(ft_kernel_brd <<<'2: eth0    inet 192.168.81.171/20 brd 192.168.95.255 scope global eth0')"
assert_eq "ft_kernel_brd: none (/32)" "" "$(ft_kernel_brd <<<'1: lo    inet 10.255.255.254/32 scope global lo')"
assert_eq "ft_kernel_nets" "192.168.80.0/20" \
    "$(ft_kernel_nets <<<$'default via 192.168.80.1 dev eth0 proto kernel\n192.168.80.0/20 dev eth0 proto kernel scope link src 192.168.81.171')"
assert_eq "ft_nmcli_inuse_signal" "78" "$(ft_nmcli_inuse_signal <<<$':45\n*:78\n:30')"
assert_eq "ft_lan_summary: first scan" "first 5" "$(ft_lan_summary <<<'✔ First scan: saved 5 device(s) as the baseline; later scans flag new ones.')"
assert_eq "ft_lan_summary: later scan" "later 5 0" "$(ft_lan_summary <<<'✔ 5 device(s) found, 0 new since last scan')"
assert_eq "ft_lan_summary: nothing"    "none"     "$(ft_lan_summary <<<'garbage')"

# netwatch verdict: a bad event, then a good one
assert_eq "netwatch verdict: down then up" "ok" "$(ft_netwatch_verdict <<<$'[10:00:01] ▼ wlan0 went DOWN (no carrier)\n[10:00:08] ▲ wlan0 is UP')"
assert_eq "netwatch verdict: route removed, addr back" "ok" \
    "$(ft_netwatch_verdict <<<$'Default route via 10.0.0.1 on wlan0 removed — no path\n[x] + wlan0 got IPv4 10.0.0.9/24')"
assert_eq "netwatch verdict: only a bad event" "nogood" "$(ft_netwatch_verdict <<<'[10:00:01] wlan0 lost IPv4 10.0.0.9/24')"
assert_eq "netwatch verdict: good event before the bad one" "nogood" \
    "$(ft_netwatch_verdict <<<$'[10:00:01] wlan0 is UP\n[10:00:05] wlan0 went DOWN (switched off)')"
assert_eq "netwatch verdict: no events" "nobad" "$(ft_netwatch_verdict <<<'Watched for 45s — 0 event(s)')"

# ft_ask: default is No; only y / yes say yes; --auto never asks
assert_true "ft_ask y"          "FT_AUTO=0 ft_ask q <<<y >/dev/null"
assert_true "ft_ask YES"        "FT_AUTO=0 ft_ask q <<<YES >/dev/null"
assert_true "ft_ask n is No"    "! FT_AUTO=0 ft_ask q <<<n >/dev/null"
assert_true "ft_ask Enter is No" "! FT_AUTO=0 ft_ask q <<<'' >/dev/null"
assert_true "ft_ask EOF is No"  "! FT_AUTO=0 ft_ask q </dev/null >/dev/null"
assert_true "ft_ask --auto is No even with y" "! FT_AUTO=1 ft_ask q <<<y >/dev/null"

# --- field_test.sh: redaction holes, host/device names, VPN, netwatch interface filter ---
assert_eq "redact_macs: after 'ether:'" "ether:aa:bb:cc:xx:xx:xx" "$(redact_macs <<<'ether:aa:bb:cc:dd:ee:ff')"
assert_eq "redact_macs: after 'mac:'"   "mac:AA:BB:CC:xx:xx:xx"   "$(redact_macs <<<'mac:AA:BB:CC:DD:EE:FF')"
assert_eq "redact_macs: after '='"      "mac=AA:BB:CC:xx:xx:xx"   "$(redact_macs <<<'mac=AA:BB:CC:DD:EE:FF')"
assert_eq "redact_macs: nmcli escaped colons" 'AA\:BB\:CC\:xx\:xx\:xx:MyWifi' "$(redact_macs <<<'AA\:BB\:CC\:DD\:EE\:FF:MyWifi')"
assert_eq "redact_macs: dash form" "aa-bb-cc-xx-xx-xx" "$(redact_macs <<<'aa-bb-cc-dd-ee-ff')"
assert_eq "redact_macs: UUID and time untouched" "123e4567-e89b-12d3-a456-426614174000 20:03:34" \
    "$(redact_macs <<<'123e4567-e89b-12d3-a456-426614174000 20:03:34')"
assert_eq "redact_macs: already masked stays" "aa:bb:cc:xx:xx:xx" "$(redact_macs <<<'aa:bb:cc:xx:xx:xx')"
assert_eq "redact_ipv6: EUI-64 link-local" "inet6 fe80::[eui64-redacted]/64" "$(redact_ipv6 <<<'inet6 fe80::a8bb:ccff:fedd:eeff/64')"
assert_eq "redact_ipv6: short EUI-64 groups" "fe80::[eui64-redacted]" "$(redact_ipv6 <<<'fe80::2:ff:fe00:1')"
assert_eq "redact_ipv6: fe80::1 and privacy id kept" "fe80::1 fe80::9c4e:1a2b:3c4d:5e6f" \
    "$(redact_ipv6 <<<'fe80::1 fe80::9c4e:1a2b:3c4d:5e6f')"

_ft_lan=$'  IP               MAC                 STATE       HOSTNAME                 NOTE\n  10.0.0.5         (this device)       -           mylaptop                 you\n  10.0.0.1         aa:bb:cc:xx:xx:xx   REACHABLE   _gateway                 router\n  10.0.0.7         11:22:33:xx:xx:xx   STALE       Ali-iPhone.lan           \n  10.0.0.9         11:22:33:xx:xx:xx   STALE       -                        '
assert_eq "redact_lan_names: names hidden, '-' kept" \
    "10.0.0.1 [name]|10.0.0.7 [name]|10.0.0.9 -" \
    "$(redact_lan_names <<<"$_ft_lan" | awk '$1 ~ /^10\.0\.0\.[179]$/ { print $1, $4 }' | paste -sd'|' -)"
assert_eq "redact_lan_names: header and this-device row untouched" "2" \
    "$(redact_lan_names <<<"$_ft_lan" | grep -cE 'HOSTNAME|\(this device\)')"
unset _ft_lan
assert_eq "redact_literal: text inside the replacement cannot loop" "[redacted] x" "$(redact_literal red <<<'red x')"
assert_eq "ft_redact hides the host name" "host [redacted] and [redacted]" \
    "$(FT_REDACT=1 FT_HOST=mylap.local ft_redact <<<'host mylap.local and mylap')"
assert_eq "ft_redact off keeps the host name" "host mylap" "$(FT_REDACT=0 FT_HOST=mylap ft_redact <<<'host mylap')"

for _vi in tun0 wg0 tailscale0 ppp0 utun3 proton0 nordlynx; do
    assert_true "ft_is_vpn_iface $_vi" "ft_is_vpn_iface $_vi"
done
for _vi in eth0 wlan0 enp0s3 wlp2s0 ""; do
    assert_true "not a VPN iface: '$_vi'" "! ft_is_vpn_iface '$_vi'"
done
unset _vi

assert_eq "netwatch verdict: interface removed, new one UP" "ok" \
    "$(ft_netwatch_verdict <<<$'[1] ▼ wlan0 was removed\n[2] ▲ New interface wlan0 appeared (UP)')"
assert_eq "netwatch verdict: new interface DOWN is not good" "nogood" \
    "$(ft_netwatch_verdict <<<$'[1] ▼ wlan0 was removed\n[2] New interface wlan0 appeared (DOWN)')"
_ft_nw=$'[1] ▼ veth12ab went DOWN (switched off)\n[2] ▲ veth12ab is UP\n[3] wlan0 went DOWN (switched off)'
assert_eq "netwatch verdict: docker noise cannot fake a pass (no iface)" "nogood" "$(ft_netwatch_verdict <<<"$_ft_nw")"
assert_eq "netwatch verdict: only the chosen interface counts" "nogood" "$(ft_netwatch_verdict "wlan0" <<<"$_ft_nw")"
assert_eq "netwatch verdict: other interface events are ignored" "nobad" \
    "$(ft_netwatch_verdict "wlan0" <<<$'[1] veth12ab went DOWN (switched off)\n[2] veth12ab is UP')"
assert_eq "netwatch verdict: any of several interfaces" "ok" \
    "$(ft_netwatch_verdict "eth0 wlan0" <<<$'[1] wlan0 went DOWN (switched off)\n[2] wlan0 is UP')"
unset _ft_nw

# --- public_ip.sh: parsers for each lookup service (fixtures, no network) ---
assert_eq "pubip ipinfo → normalised lines" \
    "public_ip=41.33.10.20|isp=AS8452 TE Data|city=Alexandria|region=Alexandria|country=EG|timezone=Africa/Cairo" \
    "$(pubip_parse_ipinfo < "$FIX/ipinfo.json" | paste -sd'|' -)"
assert_eq "pubip ipwho → normalised lines" \
    "public_ip=203.0.113.7|isp=Example Telecom|city=Cairo|region=Cairo Governorate|country=EG|timezone=Africa/Cairo" \
    "$(pubip_parse_ipwho < "$FIX/net_ipwho.json" | paste -sd'|' -)"
assert_eq "pubip ipwho: success=false → no output" "" "$(pubip_parse_ipwho < "$FIX/net_ipwho_fail.json")"
assert_eq "pubip plain (ipify) → IP only, rest '-'" \
    "public_ip=203.0.113.7|isp=-|city=-|region=-|country=-|timezone=-" \
    "$(pubip_parse_plain < "$FIX/net_ipify.txt" | paste -sd'|' -)"
assert_eq "pubip plain: HTML error page → no output" "" "$(pubip_parse_plain <<<'<html>Error 429</html>')"
assert_eq "pubip ipinfo: empty answer → no output" "" "$(pubip_parse_ipinfo <<<'')"
assert_eq "pubip ipinfo: rate-limit JSON → no output" "" "$(pubip_parse_ipinfo <<<'{"status": 429, "error": "Too many requests"}')"
assert_eq "pubip_is_ip v4"      "yes" "$(pubip_is_ip 203.0.113.7 && echo yes || echo no)"
assert_eq "pubip_is_ip v6"      "yes" "$(pubip_is_ip 2001:db8::7 && echo yes || echo no)"
assert_eq "pubip_is_ip garbage" "no"  "$(pubip_is_ip 'not an ip' && echo yes || echo no)"
assert_eq "pubip_host strips scheme and path" "ipinfo.io" "$(pubip_host https://ipinfo.io/json)"
assert_eq "pubip_host keeps ipwho.is"         "ipwho.is"  "$(pubip_host https://ipwho.is/)"

# cache: a valid normalised cache is served, an old/garbage one is ignored (no crash)
_pi_old=$PUBIP_CACHE; PUBIP_CACHE=$(mktemp)
printf '{"ip": "203.0.113.7", "isp": "x", "source": "ipwho.is"}\n' > "$PUBIP_CACHE"
assert_eq "pubip cache_ok: valid cache" "yes" "$(pubip_cache_ok && echo yes || echo no)"
printf 'public_ip=203.0.113.7\nisp=x\n' > "$PUBIP_CACHE"
assert_eq "pubip cache_ok: old key=value cache is ignored" "no" "$(pubip_cache_ok && echo yes || echo no)"
: > "$PUBIP_CACHE"
assert_eq "pubip cache_ok: empty cache is ignored" "no" "$(pubip_cache_ok && echo yes || echo no)"

# contract with dashboard.sh: after a fetch, json_field ip < cache gives the IP (stubbed lookup, no network)
rm -f "$PUBIP_CACHE"
_pi_out=$( has_cmd() { return 0; }
    public_ip_lookup() { printf 'public_ip=203.0.113.7\nisp=Ex "Tel" \\ Co\ncity=Cairo\nregion=-\ncountry=EG\ntimezone=-\nsource=ipwho.is\n'; }
    public_ip_fetch --refresh | paste -sd'|' - )
assert_eq "pubip contract: dashboard reads ip from the cache" "203.0.113.7" "$(json_field ip < "$PUBIP_CACHE")"
assert_eq "pubip fetch: prints key=value from the JSON cache" \
    "public_ip=203.0.113.7|isp=Ex Tel  Co|city=Cairo|region=-|country=EG|timezone=-|source=ipwho.is" "$_pi_out"
rm -f "$PUBIP_CACHE"; PUBIP_CACHE=$_pi_old; unset _pi_old _pi_out

# missing curl: public_ip_show prints the install hint (not "offline") and returns 1
_pi_out=$( has_cmd() { [[ "$1" != curl ]]; }; PUBIP_CACHE=$(mktemp -u); public_ip_show 2>&1 ); _pi_rc=$?
assert_eq "pubip show: curl missing → rc 1" "1" "$_pi_rc"
assert_eq "pubip show: curl missing → install hint" "yes" "$(grep -q 'sudo apt install curl' <<<"$_pi_out" && echo yes || echo no)"
assert_eq "pubip show: curl missing → no 'offline' wording" "no" "$(grep -qi 'offline' <<<"$_pi_out" && echo yes || echo no)"
unset _pi_out _pi_rc
assert_eq "netwatch verdict: a renewal is not a recovery" "nogood" \
    "$(ft_netwatch_verdict <<<$'[1] wlan0 lost IPv4 10.0.0.9/24\n[2] ↻ wlan0 renewed 10.0.0.9/24 (DHCP lease refresh, same address)')"
assert_eq "netwatch verdict: got IPv4 after a loss is still ok" "ok" \
    "$(ft_netwatch_verdict <<<$'[1] wlan0 lost IPv4 10.0.0.9/24\n[2] + wlan0 got IPv4 10.0.0.9/24')"
