# Member 2: Network Information Collection

| File | Purpose | Run alone |
|---|---|---|
| `netinfo.sh` | Hostname, IPv4/IPv6, every interface (type, state, MAC, MTU, speed), gateway, DNS | `bash netinfo.sh` · `--kv` |
| `wifi.sh` | ★ SSID, signal bars, channel, bitrate, security; nearby-network scan | `bash wifi.sh` · `--scan` |
| `public_ip.sh` | ★ Public IP, ISP, location (cached 10 min) | `bash public_ip.sh` |
| `lan_scan.sh` | ★ LAN device discovery with new-device detection; listening ports | `bash lan_scan.sh` |
| `security_audit.sh` | ★ Wi-Fi encryption, router MAC change and exposed services | `bash security_audit.sh` · `--trust` |

Key functions: `parse_ip_link`, `iface_type`, `iface_ipv4`, `dns_servers`, `dbm_to_pct`, `lan_devices`.
