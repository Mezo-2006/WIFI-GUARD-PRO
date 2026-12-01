# Team & Responsibilities

> Put each member's name and ID in the table. Each member owns one folder under `modules/`
> and should be ready to explain and demo it on their own to the TA.

| # | Member | Role | Folder | Spec items covered | ★ Extras |
|---|---|---|---|---|---|
| 1 | _Name / ID_ | Internet Connection Monitoring | `modules/01-connectivity/` | Ping check, connection status, failure detection | Quality score, Network Doctor, speed test, outage watcher |
| 2 | _Name / ID_ | Network Information Collection | `modules/02-netinfo/` | IP address, interface names, interface status | Wi-Fi analyzer, nearby networks, public IP/ISP, LAN discovery, ports |
| 3 | _Name / ID_ | Network Usage Monitoring | `modules/03-usage/` | Data sent/received, usage stats, vnStat | Live bandwidth graphs, data cap alerts, top processes |
| 4 | _Name / ID_ | Interface Development | `modules/04-interface/` | Dialog menu, display info, connect scripts | Live dashboard, 4 themes, gauges, settings UI |
| 5 | _Name / ID_ | Reporting & Documentation | `modules/05-reporting/`, `docs/`, `tests/` | TXT reports, date/time logging, testing, docs | CSV history, trends, log rotation, cron scheduler, CI |

Shared code in `lib/` (common helpers + drawing kit) is used by everyone.

## Demo script for the TA discussion (about 10 min)
1. **M5**: `sudo ./install.sh`, show the repo structure and `bash tests/run_tests.sh`.
2. **M4**: `wifiguard`: splash, main menu, change the theme in Settings, open the live dashboard.
3. **M1**: Full check → Network Doctor. Run `sudo ip link set enp0s3 down` in another terminal, run the doctor again (FAIL at layer 1), then bring the link up. Start the watcher, unplug for 20 s, show `outages.csv`.
4. **M2**: Network overview → public IP → LAN scan (★ NEW devices).
5. **M3**: usage table → live bandwidth graph while running `wget` on a big file → set a 1 GB data cap → warning.
6. **M5**: generate a report with the checklist, open it, show trends and the live log, schedule a daily report.

## Git workflow
- Each member works on a branch named after their folder (e.g. `member1-connectivity`) and opens a Pull Request into `main`.
- CI (ShellCheck + tests) must be green before merging.
- Commit style: `feat(member3): add data cap warnings`, `fix(member1): …`, `docs: …`.
