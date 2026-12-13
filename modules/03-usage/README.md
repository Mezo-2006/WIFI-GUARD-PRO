# Member 3: Network Usage Monitoring

★ marks extras beyond the course spec. Run from `modules/03-usage/`, or use the `wifiguard` flag.

| File | Purpose | Run alone | CLI flag |
|---|---|---|---|
| `usage.sh` | Bytes/packets received & sent per interface, errors, drops, traffic share | `bash usage.sh` | - |
| `bandwidth.sh` | Live ↓/↑ rate with scrolling sparklines, peak & average | `bash bandwidth.sh --live 30` | - |
| `vnstat_stats.sh` | vnStat today/month/all-time, daily, monthly, top days | `bash vnstat_stats.sh --daily` | - |
| `quota.sh` | ★ Monthly data cap with 80/100 % warnings; top processes by connections | `bash quota.sh` | - |
| `anomaly.sh` | ★ Traffic spikes from history and end-of-cycle forecast | `bash anomaly.sh` | `wifiguard --anomaly` |
| `app_usage.sh` | ★ Bytes down/up per process from open TCP sockets | `bash app_usage.sh [--kv \| --watch 10]` | `wifiguard --apps` |
| `throttle.sh` | ★ Speed limiter with `tc` (upload and download) | `bash throttle.sh on 1mbit` / `off` / `status` | `wifiguard --limit on 1mbit` |
| `heatmap.sh` | ★ 7 weekdays x 24 hours grid of when data is used | `bash heatmap.sh [--kv]` | `wifiguard --heatmap` |
| `link_health.sh` | ★ Error/drop percentage, 0-100 score, A-F grade, likely cause | `bash link_health.sh [--window 5]` | `wifiguard --health` |
| `chatter.sh` | ★ Night-time traffic from history, plus a live idle sample | `bash chatter.sh [--sample 10]` | `wifiguard --chatter` |

The five new scripts carry a `# WGP-FEATURE:` header, so they also appear in the Dialog menu under "Advanced tools".

Key functions: `parse_proc_net_dev`, `iface_counters`, `bw_sample`, `quota_used_bytes`, `top_talkers`,
`parse_ss_bytes`, `rate_to_bps`, `tc_burst`, `parse_tc_status`, `heatmap_matrix`, `tz_offset_seconds`,
`health_score`, `health_cause`, `quiet_usage`, `in_quiet_hour`, `history_rates`, `find_spikes`.
The parsers are pure (text in, text out), so the tests feed them fixtures.

## Demo script for the TA

1. `bash usage.sh`: show bytes received/sent per interface since boot.
2. `bash bandwidth.sh --live 30`: watch the live ↓/↑ graph. Open a download in a browser to make it move.
3. In a second terminal, while step 2 runs: `bash throttle.sh on 1mbit`. The graph flattens near 1 Mbit/s.
4. Then `bash throttle.sh status` and `bash throttle.sh off`. The graph recovers. Say that the rules lived only in kernel memory.
5. `sudo bash app_usage.sh`: show which process moved the most data. Run it without `sudo` to show `(hidden)`.
6. `bash link_health.sh`: show the grade and the likely cause.
7. History features need samples first: `wifiguard --schedule add sample 5` (cron then writes samples to `logs/history.csv`). After a few samples run `bash heatmap.sh`, `bash chatter.sh` and `bash anomaly.sh`.
8. `bash quota.sh`: show the data cap percentage and the top processes.

## Linux commands and OS concepts used

| Concept | Where | One-line explanation |
|---|---|---|
| `/proc/net/dev` | `usage.sh`, `bandwidth.sh` | The kernel counts bytes, packets, errors and drops per interface; we read the file. Rate = difference between two reads / seconds. |
| Counters reset on reboot | `quota.sh`, `link_health.sh` | The counters live in RAM and start at 0 on boot, so a smaller value than before means a reboot. |
| `boot_id` (`/proc/sys/kernel/random/boot_id`) | `quota.sh` | A random ID created at each boot. If it changed, the quota counter restarts instead of going negative. |
| `/sys/class/net/IFACE/statistics/` | `link_health.sh` | One file per driver counter (CRC, frame, fifo, carrier, collisions). These explain why packets failed. |
| `ss -tinp` (sockets, PIDs) | `app_usage.sh`, `quota.sh` | Lists open TCP sockets with kernel byte counters (`tcp_info`) and the owning process. Add up per process. |
| Process permissions (`sudo`) | `app_usage.sh`, `chatter.sh` | A normal user cannot see other users' socket owners, so they show as `(hidden)`. Root sees all. |
| `tc qdisc` and `tbf` (Token Bucket Filter) | `throttle.sh` | Upload: packets wait for tokens that arrive at the set rate, so the queue shapes the speed. |
| Ingress policing (`tc filter ... police`) | `throttle.sh` | Download: we cannot queue what already arrived, so packets over the rate are dropped and TCP slows down. |
| Root / `CAP_NET_ADMIN` | `throttle.sh` | Changing kernel network rules needs this privilege, so the script uses `sudo`. |
| Rules in kernel memory | `throttle.sh` | `tc` rules are not saved to disk. `off` or a reboot removes them. |
| vnStat daemon (systemd service) | `vnstat_stats.sh` | A background service stores traffic history across reboots. Start it with `sudo systemctl enable --now vnstat`. |
| Cron sampling into `history.csv` | `heatmap.sh`, `chatter.sh`, `anomaly.sh` | A cron job saves the counters regularly. The traffic of an interval is the difference of two rows. |
| Epoch time and timezones | `heatmap.sh`, `chatter.sh` | Rows store seconds since 1970 (UTC). We add the local offset (`date +%z`) to get weekday and hour. |
| `awk`, `sort`, `uniq` | all parsers | Text-processing pipeline: awk adds up values per key, sort ranks them, uniq counts. |

## Limitations (be honest)

- Per-app numbers only count TCP sockets that are open now. Closed connections and UDP (QUIC, many calls) are missing, and other users' processes need `sudo`.
- The throttle limits the whole interface, not one app, and needs root.
- Heatmap, chatter and anomaly need history from cron samples; with fewer than 3 usable intervals they only print a hint.
- Kernel counters reset on reboot. Intervals where the counter went backwards are skipped, so a reboot hides the traffic of that interval.
- Link health counts errors since boot, so old errors can keep the grade low; the live window shows only the last few seconds.
