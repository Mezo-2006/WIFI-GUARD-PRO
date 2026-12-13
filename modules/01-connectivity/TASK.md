# Task: Member 1, Internet Connection Monitoring (`member1-connectivity`)

## Required by the spec
- [ ] Check the connection with ping
- [ ] Show Connected / Disconnected
- [ ] Detect connection failures

## Advanced feature on this branch: DNS benchmark (`dns_benchmark.sh`)
Times several DNS resolvers with `dig`, ranks them and recommends the fastest reliable one.

## File → agent
| File | Agent |
|---|---|
| `connectivity.sh`, `diagnose.sh`, `speedtest.sh`, `dns_benchmark.sh` | Network Engineer |
| `outage_watch.sh` (background daemon) | SRE (Site Reliability Engineer) |
| `tests/test_connectivity.sh`, `tests/test_dnsbench.sh` | Test Automation Engineer |
| `README.md` | Technical Writer |

## Next steps
- [ ] Run `bash dns_benchmark.sh` on Ubuntu and check the numbers against `dig`
- [ ] Demo a failure: `sudo ip link set <iface> down`, run the Network Doctor, bring it `up`
- [ ] Be ready to explain ping output parsing and the quality score
