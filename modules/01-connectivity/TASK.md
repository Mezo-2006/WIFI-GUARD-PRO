# Task: Member 1, Internet Connection Monitoring (`member1-connectivity`)

## Required by the spec
- [x] Check the connection with ping
- [x] Show Connected / Disconnected
- [x] Detect connection failures

(All three implemented and verified live on Ubuntu.)

## Advanced features on this branch
- Network Doctor (`diagnose.sh`): a gateway that ignores ping gives WARN, not FAIL
- Outage watcher (`outage_watch.sh`): debounce, `flock` single instance, `USR1` = `live`, `HUP` = `reload`
- Speed test (`speedtest.sh`)
- DNS benchmark (`dns_benchmark.sh`): times resolvers with `dig`, ranks them, recommends one
- Parallel pings with TCP 443 fallback when ICMP is blocked
- Captive-portal detection
- Median latency quality score
- Exit codes 0 / 1 / 2
- Bufferbloat test (`bufferbloat.sh`, `--bufferbloat`)
- Gateway guard / ARP spoofing check (`arp_guard.sh`, `--arpguard`)

## File → agent
| File | Agent |
|---|---|
| `connectivity.sh`, `diagnose.sh`, `speedtest.sh`, `dns_benchmark.sh`, `bufferbloat.sh`, `arp_guard.sh` | Network Engineer |
| `outage_watch.sh` (background daemon) | SRE (Site Reliability Engineer) |
| `tests/test_connectivity.sh`, `tests/test_dnsbench.sh`, `tests/test_watcher.sh`, `tests/test_bufferbloat.sh`, `tests/test_arpguard.sh`, `tests/fixtures/arp_*.txt` | Test Automation Engineer |
| `README.md` | Technical Writer |

## Next steps
- [x] Run `bash dns_benchmark.sh` on Ubuntu and check the numbers against `dig` (1.1.1.1: bench 50 ms vs dig 48 ms; 8.8.8.8: 55 vs 52-64)
- [ ] Demo a failure: `sudo ip link set <iface> down`, run the Network Doctor, bring it `up` (better in a VM than WSL)
- [ ] Be ready to explain ping output parsing, the quality score, and median vs mean
- [ ] Run a manual watcher cycle before the demo: start, `live`, `reload`, `kill -9`, status, start, stop
- [ ] Tell Member 5: `docs/ARCHITECTURE.md` still says `nohup` (now `setsid` + `watcher.lock` / `watcher.status`), and `loss_pct` / `jitter_ms` can be `-` when ICMP is blocked
- [ ] Possible future features: C1 DNS hijack / uncached test, A3 website timing breakdown, A4 `tracepath` hop analysis
