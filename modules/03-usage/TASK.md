# Task: Member 3, Network Usage Monitoring (`member3-usage`)

## Required by the spec
- [ ] Show data sent and received
- [ ] Show basic usage statistics
- [ ] Use vnStat if needed

## Advanced feature on this branch: spikes and forecast (`anomaly.sh`)
Finds unusual traffic bursts in the recorded history (more than 3 times the median rate) and estimates
this cycle's total usage against the data cap.

## File → agent
| File | Agent |
|---|---|
| `usage.sh`, `vnstat_stats.sh` | Network Engineer |
| `bandwidth.sh` (live graphs) | Data Visualization Engineer |
| `quota.sh`, `anomaly.sh` | Data Engineer |
| `tests/test_usage.sh`, `tests/test_anomaly.sh` | Test Automation Engineer |
| `README.md` | Technical Writer |

## Next steps
- [ ] Collect history first: `wifiguard --schedule add sample 5`, leave it running, then `--anomaly`
- [ ] Download a large file and confirm it shows as a spike
- [ ] Be ready to explain `/proc/net/dev` and why counters restart after a reboot
