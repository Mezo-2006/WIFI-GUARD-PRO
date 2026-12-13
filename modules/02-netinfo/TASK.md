# Task: Member 2, Network Information (`member2-netinfo`)

## Required by the spec
- [ ] Show the IP address
- [ ] Show the interface name
- [ ] Show the interface status

## Advanced feature on this branch: security audit (`security_audit.sh`)
Checks Wi-Fi encryption, warns if the router's MAC address changes (a sign of ARP spoofing) and lists
services exposed to the network. `--trust` accepts the current router after a real router change.

## File → agent
| File | Agent |
|---|---|
| `netinfo.sh`, `wifi.sh`, `lan_scan.sh`, `security_audit.sh` | Network Engineer |
| `public_ip.sh` (sends data to an outside service) | Privacy Engineer |
| `tests/test_netinfo.sh`, `tests/test_audit.sh` | Test Automation Engineer |
| `README.md` | Technical Writer |

## Next steps
- [ ] Run the audit on real Wi-Fi (a VM usually has no Wi-Fi adapter)
- [ ] Scan only networks you own or have permission to test
- [ ] Be ready to explain ARP, the neighbour table and `ss`
