# Member 2: Network Information Collection

| File | Purpose | Run alone |
|---|---|---|
| `netinfo.sh` | Hostname, IPv4/IPv6, DHCP or static address with lease time, every interface (type, state, MAC, MTU, speed), gateway, DNS. Container/VM interfaces are hidden unless you pass `--all` | `bash netinfo.sh` · `--all` · `--kv` · `--list` |
| `wifi.sh` | ★ SSID, signal bars, channel, bitrate, security; nearby-network scan | `bash wifi.sh` · `--scan` |
| `public_ip.sh` | ★ Public IP, ISP, location (cached 10 min) | `bash public_ip.sh` |
| `lan_scan.sh` | ★ LAN device discovery over the real subnet, new-device detection; listening ports | `bash lan_scan.sh` · `--devices` · `--ports` |
| `security_audit.sh` | ★ Wi-Fi encryption, router MAC change and exposed services | `bash security_audit.sh` · `--trust` |
| `subnet.sh` | ★ Subnet calculator: netmask, network, broadcast, host range, binary view | `bash subnet.sh [CIDR]` · `--kv [CIDR]` · `wifiguard --subnet` |
| `ip_conflict.sh` | ★ Duplicate IP check: active (`arping -D`, needs sudo) and passive (neighbour table) | `bash ip_conflict.sh` · `--kv` · `wifiguard --ipconflict` |
| `netwatch.sh` | ★ Live network events: link up/down, IP gained/lost, default route changes | `bash netwatch.sh` · `--for N` · `wifiguard --netwatch` |
| `field_test.sh` | Developer tool: runs every script above on a real machine, checks the results, writes a report in `reports/` (not a menu feature) | `bash modules/02-netinfo/field_test.sh` · `--auto` · `--lan` · `--no-redact` |

`HOW-IT-WORKS.md` explains every script, the commands behind it and likely TA questions.

Flags in `wifiguard.sh`: `--info` runs netinfo, wifi and public_ip. `--lan` runs lan_scan. The features marked
with a `WGP-FEATURE` header (`--audit`, `--subnet`, `--ipconflict`, `--netwatch`) are registered by that header line.

Key functions: `parse_ip_link`, `iface_type`, `state_label`, `parse_addr_lifetime`, `iface_ipv4`, `dns_servers`,
`dbm_to_pct`, `subnet_calc`, `parse_neigh`, `lan_devices`, `parse_arping_dad`, `parse_monitor_line`.
