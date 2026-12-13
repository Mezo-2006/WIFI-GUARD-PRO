# Task: Member 2, Network Information (`member2-netinfo`)

## Required by the spec
Verified on Ubuntu (WSL).
- [x] Show the IP address
- [x] Show the interface name
- [x] Show the interface status

## Advanced feature on this branch: security audit (`security_audit.sh`)
Checks Wi-Fi encryption, warns if the router's MAC address changes (a sign of ARP spoofing) and lists
services exposed to the network. `--trust` accepts the current router after a real router change.

## Advanced features added
- **Subnet calculator** (`subnet.sh`, `--subnet`): network, broadcast, host range, usable hosts and a binary view,
  for the primary interface or any CIDR you give. `--kv` prints `key=value`.
- **DHCP or static + lease time** (`netinfo.sh`): the "Address type" row and `addr_mode` / `lease_left` in `--kv`.
  Also a clearer STATE column (UP, DOWN, NO-LINK, LOOP) and container/VM interfaces hidden unless `--all`.
- **Duplicate IP check** (`ip_conflict.sh`, `--ipconflict`): active check with `arping -D` (needs root and
  `iputils-arping`, otherwise it prints a hint) and a passive check of the neighbour table (no root).
- **Network watcher** (`netwatch.sh`, `--netwatch`): live kernel events through `ip monitor`. Runs 60 s by default,
  `--for N` for N seconds, `--for 0` until Ctrl+C. Prints a summary at the end.
- **`lan_scan.sh` fixes**: scans the real subnet range (falls back to the device's own /24 if the network has more
  than 1024 hosts), has a pure parser `parse_neigh`, and the first scan saves a baseline instead of flagging every
  device as NEW.

Fixture tests cover the parsers of these scripts (`tests/test_netinfo.sh` and the other `tests/test_*.sh` files for them).

## File → agent
| File | Agent |
|---|---|
| `netinfo.sh`, `wifi.sh`, `lan_scan.sh`, `security_audit.sh` | Network Engineer |
| `subnet.sh`, `ip_conflict.sh`, `netwatch.sh` | Network Engineer |
| `public_ip.sh` (sends data to an outside service) | Privacy Engineer |
| `tests/test_netinfo.sh`, `tests/test_audit.sh` | Test Automation Engineer |
| `tests/test_subnet.sh`, `tests/test_lanscan.sh`, `tests/test_ipconflict.sh`, `tests/test_netwatch.sh` | Test Automation Engineer |
| `README.md`, `HOW-IT-WORKS.md` | Technical Writer |

## Next steps
- [ ] Run the audit on real Wi-Fi (a VM usually has no Wi-Fi adapter)
- [ ] Test `ip_conflict` with `sudo` and `iputils-arping` on a real Ubuntu machine
- [ ] Run `netwatch` while unplugging the cable / turning Wi-Fi off
- [ ] Scan only networks you own or have permission to test
- [ ] Run `bash modules/02-netinfo/field_test.sh` on a real Ubuntu machine and send the report
- [ ] Be ready to explain ARP, the neighbour table and `ss`
