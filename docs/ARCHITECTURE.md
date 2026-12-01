# Architecture & Design

## Layers
```
                    ┌─────────────────────────────┐
   user ──────────▶ │ wifiguard.sh  (CLI router)  │
                    └──────────────┬──────────────┘
                                   │
            ┌──────────────────────┴─────────────────────┐
            ▼                                            ▼
 ┌─────────────────────┐                     ┌──────────────────────┐
 │ 04-interface/menu   │  dialog widgets     │ 04-interface/dashboard│  ANSI live TUI
 └──────────┬──────────┘                     └──────────┬───────────┘
            │      call module functions (source)       │
 ┌──────────┴────────┬─────────────────┬────────────────┴──┬────────────────┐
 ▼                   ▼                 ▼                   ▼                ▼
01-connectivity   02-netinfo        03-usage          05-reporting     (cron / watcher)
ping · DNS · HTTP ip · /sys · nmcli /proc/net/dev     report · log     background jobs
doctor · speed    public IP · LAN   vnStat · quota    history · cron
 └──────────────────────┬──────────────────────────────────────────────────┘
                        ▼
          lib/common.sh  ·  lib/ui_kit.sh      (config, logging, formatting, drawing)
```

## Design rules
1. **Every module works in two ways.** You can `source` it (it only defines functions), or run it on its own
   (`bash modules/02-netinfo/netinfo.sh`). The `wgp_is_main` guard in `lib/common.sh` decides which.
   Each member can demo their own part without the others.
2. **Data and presentation are separate.** Each module provides:
   - `*_kv`: machine-readable `key=value` lines (used by the UI, dashboard and reports)
   - `*_show`: colored, human-readable output
   - small **pure parsers** (`parse_ping_output`, `parse_ip_link`, `parse_proc_net_dev`, …) that unit tests feed with fixtures
3. **No duplicated logic.** The menu, dashboard, report and cron jobs all call the same functions.
4. **Graceful degradation.** A missing optional tool (vnstat, nmcli, curl, notify-send, dialog) hides that one feature
   and prints a hint. It never crashes the program.
5. **Configuration is layered:** built-in defaults, then `config/wifiguard.conf`, then `~/.config/wifiguard/wifiguard.conf`.

## Data sources (OS concepts used)
| Info | Source |
|---|---|
| Interface list/state/MAC/MTU | `ip -o link show` (kernel netlink) |
| IP addresses | `ip -4/-6 -o addr show` |
| Interface type & speed | `/sys/class/net/<if>/{wireless,device,speed}` (sysfs) |
| Traffic counters | `/proc/net/dev` (procfs) |
| Default gateway | `ip route show default` (routing table) |
| ARP neighbours | `ip neigh show` |
| Sockets / processes | `ss -tunp` |
| Uptime / boot id | `/proc/uptime`, `/proc/sys/kernel/random/boot_id` |
| Usage history | `vnstatd` service database |
| Scheduling | `cron` (user crontab) |
| Background daemon | `nohup`, PID file, `kill -0`, `trap` on SIGTERM |

## Key algorithms
**Quality score (0–100)**
```
score = 100
      − min(40, (avg_latency − 20) / 4)   if latency > 20 ms
      − min(20, jitter)
      − min(40, loss% × 4)
LIMITED connectivity → score / 2
```

**Network Doctor**: checks the layers in OSI order. The first layer that fails is the root cause, because
everything above it depends on it.

**Outage watcher**: a small state machine (UNKNOWN → UP ↔ DOWN). When it goes DOWN→UP it adds a row
`start,end,duration` to `outages.csv`. Uptime % = 1 − total downtime / time since the watcher started.

**Data cap without vnStat**: kernel counters reset at reboot. The tracker keeps
`cycle, accumulated, last_counter, boot_id` in a state file. A different boot id, or a counter that went down,
means a reboot happened, so the new counter is added in full instead of as a difference.

**Dashboard rendering**: each frame is built into a string (in a subshell) and printed in one write, with the cursor
sent home first (`\e[H`) and `\e[K` clearing the rest of each line. This avoids flicker. It uses the alternate screen
buffer (`tput smcup`), and a trap restores the terminal on exit.

## Runtime files
| File | Writer |
|---|---|
| `logs/wifiguard.log` | every module (`log_info/warn/error`) |
| `logs/history.csv` | `logger.sh` (`history_record`) |
| `logs/outages.csv` | `outage_watch.sh` |
| `reports/*.txt` | `report.sh` |
| `~/.local/state/wifiguard/` | PID file, public-IP cache, quota state, known LAN devices |
