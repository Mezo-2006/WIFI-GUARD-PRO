# Task: Member 3, Network Usage Monitoring (`member3-usage`)

## Required by the spec
- [ ] Show data sent and received
- [ ] Show basic usage statistics
- [ ] Use vnStat if needed

## Advanced feature on this branch: spikes and forecast (`anomaly.sh`)
Finds unusual traffic bursts in the recorded history (more than 3 times the median rate) and estimates
this cycle's total usage against the data cap.

More advanced features (each registers itself with a `# WGP-FEATURE` header):
- `app_usage.sh` (`--apps`): bytes down/up per process from open TCP sockets
- `throttle.sh` (`--limit`): speed limiter with `tc` (needs root)
- `heatmap.sh` (`--heatmap`): weekday x hour grid of when data is used
- `link_health.sh` (`--health`): error/drop score, grade and likely cause
- `chatter.sh` (`--chatter`): background traffic while idle

## File → agent
| File | Agent |
|---|---|
| `usage.sh`, `vnstat_stats.sh`, `app_usage.sh`, `throttle.sh`, `link_health.sh` | Network Engineer |
| `bandwidth.sh` (live graphs), `heatmap.sh` | Data Visualization Engineer |
| `quota.sh`, `anomaly.sh`, `chatter.sh` | Data Engineer |
| `tests/test_usage.sh`, `tests/test_anomaly.sh`, `tests/test_apps.sh`, `tests/test_throttle.sh`, `tests/test_heatmap.sh`, `tests/test_health.sh`, `tests/test_chatter.sh` | Test Automation Engineer |
| `README.md` | Technical Writer |

## Next steps
- [ ] Collect history first: `wifiguard --schedule add sample 5`, leave it running, then `--anomaly`
- [ ] Download a large file and confirm it shows as a spike
- [ ] Be ready to explain `/proc/net/dev` and why counters restart after a reboot
- [ ] On the Ubuntu VM run `sudo bash throttle.sh on 1mbit` while `bash bandwidth.sh --live 30` runs, then `sudo bash throttle.sh off`
- [ ] Run `sudo bash app_usage.sh` and compare the numbers with `ss -tinp`
- [ ] Be ready to explain tc / token bucket and ss / sockets
