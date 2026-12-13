# Member 3: Network Usage Monitoring

| File | Purpose | Run alone |
|---|---|---|
| `usage.sh` | Bytes/packets received & sent per interface, errors, drops, traffic share | `bash usage.sh` |
| `bandwidth.sh` | Live ↓/↑ rate with scrolling sparklines, peak & average | `bash bandwidth.sh --live 30` |
| `vnstat_stats.sh` | vnStat today/month/all-time, daily, monthly, top days | `bash vnstat_stats.sh --daily` |
| `quota.sh` | ★ Monthly data cap with 80/100 % warnings; top processes by connections | `bash quota.sh` |
| `anomaly.sh` | ★ Traffic spikes from history and end-of-cycle forecast | `bash anomaly.sh` |

Key functions: `parse_proc_net_dev`, `iface_counters`, `bw_sample`, `quota_used_bytes`, `top_talkers`.
