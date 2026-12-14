<div align="center">

```
 ██╗    ██╗██╗███████╗██╗     ██████╗ ██╗   ██╗ █████╗ ██████╗ ██████╗
 ██║    ██║██║██╔════╝██║    ██╔════╝ ██║   ██║██╔══██╗██╔══██╗██╔══██╗
 ██║ █╗ ██║██║█████╗  ██║    ██║  ███╗██║   ██║███████║██████╔╝██║  ██║
 ██║███╗██║██║██╔══╝  ██║    ██║   ██║██║   ██║██╔══██║██╔══██╗██║  ██║
 ╚███╔███╔╝██║██║     ██║    ╚██████╔╝╚██████╔╝██║  ██║██║  ██║██████╔╝
  ╚══╝╚══╝ ╚═╝╚═╝     ╚═╝     ╚═════╝  ╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝╚═════╝
                           ── P R O ──
```

### Advanced Network Monitoring System, written in pure Bash

![Bash](https://img.shields.io/badge/Bash-5.x-4EAA25?logo=gnubash&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04%20%7C%2024.04-E95420?logo=ubuntu&logoColor=white)
![UI](https://img.shields.io/badge/UI-dialog%20%2B%20live%20TUI-8A2BE2)
![CI](https://github.com/Mezo-2006/WIFI-GUARD-PRO/actions/workflows/lint.yml/badge.svg)

*AASTMT · College of Engineering & Technology · Computer Engineering · Operating Systems Project, Idea 1*

</div>

---

WiFi Guard Pro checks your internet connection, tells you **what is wrong and how to fix it**, shows all of your
network information, measures data usage live, and saves timestamped reports. You use it from a themed
**Dialog** menu or from a live full-screen **dashboard**.

## ✨ Features

| | Required (spec) | ★ Extra |
|---|---|---|
| **Connection** | Ping check · Connected/Disconnected status · failure detection | Multi-target latency/jitter/loss · DNS + HTTP + captive-portal check · **Quality score 0–100 with grade** · **Network Doctor** auto-diagnosis · **Speed test** · **Outage watcher daemon** with desktop alerts |
| **Network info** | IP address · interface names · interface status | IPv6, MAC, MTU, link speed, gateway, DNS · **Wi-Fi analyzer** (SSID, signal bars, channel) · **Nearby networks + channel congestion** · **Public IP & ISP** · **LAN device discovery with new-device alerts** · listening ports |
| **Usage** | Data sent / received · usage statistics | **Live bandwidth sparklines** · vnStat daily/monthly/top · **Monthly data cap with 80 %/100 % warnings** · **Top processes by connections** |
| **Interface** | Dialog menu | **Command Center** (live control room for all tools, palette search) · **4 color themes** · splash gauge · live status bar · mixed-gauge doctor · checklist report builder · **full-screen live dashboard** |
| **AI assistant** | — | **AI Diagnose** (root cause + fixes) · **Guard chat agent** that investigates with tools and fixes with your approval · free Gemini key by default (also Hugging Face, Groq, OpenRouter, Ollama, Anthropic) · streaming answers · `/deep` for a stronger model · identifiers masked |
| **Showcase & labs** | — | **LAN radar** (animated, `--demo`) · **traceroute visualizer** · **network weather** · **Wi-Fi spectrum + best channel** · **signal heatmap walk** · **Wi-Fi QR for guests** · **bufferbloat grade + "what can I do" verdict** · **DNS race** · **phone web dashboard** (secret link + QR) |
| **Reports** | TXT reports · date/time of every operation | Pick-your-sections reports · CSV history · **trend sparklines** · log rotation · **cron scheduler** · CI with ShellCheck + 300+ unit tests |

## 🖥 Live dashboard

```
 ◉ WiFi Guard Pro  v1.1.0 — live network dashboard
 2026-12-01 16:35:16  •  ubuntu-vm  •  up 5d 18h 10m  •  refresh 2s

╭─ CONNECTION ──────────────────────────────────╮ ╭─ NETWORK ────────────────────────────────────╮
│ Status    ● ONLINE                            │ │ Interface wlp2s0 (wifi) ▲ UP                 │
│ Latency   22.3 ms  → 8.8.8.8                  │ │ Local IP  192.168.1.42/24                    │
│ Jitter    3.6 ms                              │ │ Gateway   192.168.1.1                        │
│ Loss      0 % (last 60 probes)                │ │ Public IP 41.33.10.20                        │
│ Quality   ███████████████████░░  95%  A+      │ │ Wi-Fi     ▂▄▆█ HomeNet-5G 82%                │
╰───────────────────────────────────────────────╯ ╰──────────────────────────────────────────────╯
╭─ TRAFFIC  (wlp2s0) ────────────────────────────────────────────────────────────────────────────╮
│ ↓ Download 9.61 Mbps    ▅▃▂▅██▂▁▁▃▂▃▄▅▂▄▃▇▃▆█▄▆▃▂▄▃▇█▃▂▃▆▆▄▄▄▇▂█                               │
│ ↑ Upload   253.2 Kbps   ▂▄▂▂▆▄▆▅▇▅▆▅▇▄▅▇▅▁▆▇█▃▅▅▃▄█▇▄▅▂▇▁▅▂▅▃▁▆▂                               │
│ Session   ↓ 48.2 MiB   ↑ 3.1 MiB   •   since boot ↓ 1.00 GiB  ↑ 256.00 MiB                     │
╰────────────────────────────────────────────────────────────────────────────────────────────────╯
╭─ LATENCY ──────────────────────────────────────────────────────────────────────────────────────╮
│ ▂▂▃▂▂▁▂▂▃▂▅▂▂▂▂▃▂▂▂█▂▂▂▂▃▂▂▂▂▂                                                                 │
│ min 14.1 ms   avg 22.3 ms   max 88.0 ms   jitter 3.6 ms                                        │
╰────────────────────────────────────────────────────────────────────────────────────────────────╯
╭─ HEALTH ───────────────────────────────────────────────────────────────────────────────────────╮
│ Data cap  ███████████░░░░░░░░░░░░░░░░░░░  38%  19.02 GiB of 50 GB                              │
│ Watcher   WATCHING  outages 2  •  uptime 99.87 %                                               │
╰────────────────────────────────────────────────────────────────────────────────────────────────╯
 [q] quit  [p] pause  [r] report  [d] doctor  [s] speed test  [w] watcher on/off
```
*(In a real terminal it's fully colored. Screenshots of each screen go in `docs/screenshots/`.)*

## 🖥 Graphical interface (`wifiguard --gui`): no terminal skills needed

Opens a modern dashboard in your web browser (it runs only on your own computer, behind a secret link):

* **Overview:** a live quality score ring, plain-language verdict ("Your connection is excellent"), latency and traffic charts, network and health cards, and a "What this means" box that explains problems in simple words.
* **Diagnosis:** one click checks your connection in 7 steps (interface, IP, router, internet, DNS, web) and shows exactly where it breaks, with a suggested fix you can copy. It runs automatically when you open the page.
* **Tools:** every feature as a card with a Run button and live output. Tools that need a missing program show the install command instead of failing.
* **Reports:** create and read your saved TXT reports.

`wifiguard --gui stop` closes it. Uses port 47653 (change with `GUI_PORT`). Needs only `python3`.

## ◈ Command Center (`wifiguard --ui`)

A full-screen control room for **every** feature, written in pure Bash:

* **Live overview**: an EKG-style *pulse* of your connection (one heartbeat per ping, flatlines when you go offline), a big quality score with grade and forecast, a mirrored braille **traffic graph** (download up, upload down), a **latency graph** colored by your own warn/bad thresholds, plus network and health cards.
* **Every tool in one place**: a sidebar with 8 categories and 49 tools. Any script with a `# WGP-FEATURE:` header shows up automatically. The detail card shows what a tool does, its exact CLI command and the doc from its script header.
* **Command palette** (`/`): live search across all tools. Tools open full screen and you come back when they finish (Ctrl+C stops the tool, not the Command Center).
* **Animated gradient logo**, big clock, boot sequence that checks your real dependencies, toasts, background report (`r`), 4 themes (`t`: neon, matrix, sunset, ocean). Uses truecolor when the terminal supports it, otherwise 256 colors.

```
╭─ NAVIGATE ─────────────╮ ╭─ PULSE ─────────────────────── steady · 8.8.8.8 ─╮ ╭─ QUALITY ──────────────────╮
│▌◉ 1 Overview           │ │ ⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀ │ │  ██▀▀██ ▀▀██     A         │
│ ◎ 2 Connection      11 │ │ ⠀⠀⠀⠀⢸⡇⠀⠀⠀⠀⢸⡇⠀⠀⠀⠀⢸⡇⠀⠀⠀⠀⢸⡇⠀⠀⠀⠀⢸⡇⠀⠀⠀⠀⢸⡇⠀⠀⠀⠀⢸⡇⠀⠀⠀ │ │  ▀▀▀▀██   ██               │
│ ◈ 3 Network          6 │ │ ⠤⠤⠊⣾⣧⠊⠑⠤⠊⣾⣧⠊⠑⠤⠊⣾⣧⠊⠑⠤⠊⣾⣧⠊⠑⠤⠊⣾⣧⠊⠑⠤⠊⣾⣧⠊⠑⠤⠊⣾⣧⠊⠑⠤ │ │  ▀▀▀▀▀▀ ▀▀▀▀▀▀  /100       │
│ ▤ 4 Usage            8 │ │ ⠀⠀⠀⠁⣿⠀⠀⠀⠀⠁⣿⠀⠀⠀⠀⠁⣿⠀⠀⠀⠀⠁⣿⠀⠀⠀⠀⠁⣿⠀⠀⠀⠀⠁⣿⠀⠀⠀⠀⠁⣿⠀⠀⠀⠀ │ │  ━━━━━━━━━━━━━━━━━━━━━───  │
│ ▦ 5 Reports          5 │ │ ♥ 40.6 ms   jitter 3.6 ms   loss 0%   probes 60  │ │  forecast Clear · stable   │
│ ✦ 6 AI Assistant     3 │ ╰──────────────────────────────────────────────────╯ ╰────────────────────────────╯
│ ✧ 7 Showcase Labs   13 │ ╭─ TRAFFIC · eth0 ──────────────────────────────── ↓ 9.6Mbps  ↑ 253Kbps ─╮
│ ☰ 8 Classic UI       3 │ │ ⠀⠀⠀⠀⠀⠀⠀⢀⣀⠀⠀⠀⠀⠀⠀⢠⣤⡄⠀⠀⠀⠀⠀⠀⠀⣠⣴⣶⣦⣄⠀⠀⠀⠀⠀⠀⠀⢀⣀⣀⠀⠀⠀⠀⠀⣀⣤⣶⣿⣿⣷⣦⡀⠀⠀⠀⠀ │
│ ── live ───────────────│ │ ⣀⣀⣠⣤⣤⣶⣿⣿⣿⣷⣤⣤⣤⣴⣿⣿⣿⣿⣷⣤⣄⣀⣴⣿⣿⣿⣿⣿⣿⣿⣷⣤⣤⣤⣶⣿⣿⣿⣿⣷⣦⣤⣴⣿⣿⣿⣿⣿⣿⣿⣿⣿⣶⣤⣤⣀ │
│  ● ONLINE              │ │ ⠉⠉⠉⠛⠛⠛⠛⠋⠉⠉⠉⠉⠉⠉⠛⠛⠛⠋⠉⠉⠉⠉⠉⠉⠙⠛⠛⠛⠋⠉⠉⠉⠉⠉⠉⠉⠛⠛⠛⠉⠉⠉⠉⠉⠉⠙⠛⠛⠛⠛⠋⠉⠉⠉⠉⠉⠉ │
 ● ONLINE  40.6 ms │ ↓9.6M ↑253K │ eth0 192.168.1.42/24                          theme neon · ? help
```
Keys: `↑↓` move · `←→`/`Tab` focus · `⏎` run · `/` search · `1-8` jump · `r` report · `d` doctor · `s` speed · `w` watcher · `t` theme · `?` help · `q` quit.
It needs at least a 90×28 terminal (the big logo and clock appear from 40 rows / 110 columns). `wifiguard --ui --no-intro` skips the boot animation.

## 🚀 Quick start

```bash
git clone https://github.com/Mezo-2006/WIFI-GUARD-PRO.git
cd WIFI-GUARD-PRO
sudo ./install.sh          # installs dialog, vnstat, curl… and the `wifiguard` command
wifiguard                  # interactive menu
```

| Command | What it does |
|---|---|
| `wifiguard` | Interactive Dialog menu |
| `wifiguard --gui` | ★ Graphical interface in your browser (diagnosis, tools, reports) |
| `wifiguard --ui` | ★ Command Center: full-screen live control room for every tool |
| `wifiguard --dashboard` | Live full-screen dashboard |
| `wifiguard --check` | Internet connection check |
| `wifiguard --doctor` | Layer-by-layer diagnosis + fix suggestion |
| `wifiguard --info` | IP, interfaces, Wi-Fi, public IP |
| `wifiguard --lan` | Discover devices on your LAN |
| `wifiguard --usage` | Data sent/received + data cap |
| `wifiguard --bandwidth 60` | Live bandwidth graph for 60 s |
| `wifiguard --speed` | Download / upload speed test |
| `wifiguard --report` | Save a full TXT report to `reports/` |
| `wifiguard --watch start` | Start the background outage watcher |
| `wifiguard --schedule add report daily` | Automatic daily report (cron) |
| `wifiguard --help` | All options |

Every module also runs **on its own**, e.g. `bash modules/01-connectivity/diagnose.sh`.

## 📁 Project structure (one folder per team member)

```
WIFI-GUARD-PRO/
├── wifiguard.sh               # entry point (CLI flags → modules)
├── install.sh / uninstall.sh
├── config/wifiguard.conf      # all settings
├── lib/
│   ├── common.sh              # shared: config, logging, colors, formatting
│   └── ui_kit.sh              # shared: sparklines, bars, boxes, banner
├── modules/
│   ├── 01-connectivity/       # 👤 Member 1: Internet Connection Monitoring
│   │   ├── connectivity.sh    #    ping · status · DNS/HTTP · quality score
│   │   ├── diagnose.sh        #  ★ Network Doctor
│   │   ├── outage_watch.sh    #  ★ background outage detector
│   │   └── speedtest.sh       #  ★ speed test
│   ├── 02-netinfo/            # 👤 Member 2: Network Information
│   │   ├── netinfo.sh         #    IP · interfaces · status · gateway · DNS
│   │   ├── wifi.sh            #  ★ Wi-Fi analyzer + nearby networks
│   │   ├── public_ip.sh       #  ★ public IP & ISP
│   │   └── lan_scan.sh        #  ★ LAN devices + listening ports
│   ├── 03-usage/              # 👤 Member 3: Network Usage Monitoring
│   │   ├── usage.sh           #    RX/TX per interface (/proc/net/dev)
│   │   ├── bandwidth.sh       #    live rates + sparklines
│   │   ├── vnstat_stats.sh    #    vnStat history
│   │   └── quota.sh           #  ★ data cap + top processes
│   ├── 04-interface/          # 👤 Member 4: Interface Development
│   │   ├── menu.sh            #    Dialog menus wired to every module
│   │   ├── command_center.sh  #  ★ Command Center (wifiguard --ui)
│   │   ├── dashboard.sh       #  ★ live full-screen dashboard
│   │   └── themes/            #  ★ cyber · ocean · matrix · sunset
│   ├── 11-gui/                # ★ browser interface (server.py + www/)
│   └── 05-reporting/          # 👤 Member 5: Reporting & Documentation
│       ├── report.sh          #    TXT report generator
│       ├── logger.sh          #    timestamped log + CSV history + rotation
│       ├── history.sh         #    browse reports + trends
│       └── scheduler.sh       #  ★ cron automation
├── tests/                     # unit tests + fixtures (run offline)
├── docs/                      # INSTALL · USER_GUIDE · ARCHITECTURE · TEAM
├── reports/  logs/            # generated output (git-ignored)
└── .github/workflows/lint.yml # CI: syntax + ShellCheck + tests
```

## 📚 Documentation

- [Installation guide](docs/INSTALL.md)
- [User guide](docs/USER_GUIDE.md)
- [Architecture & design](docs/ARCHITECTURE.md)
- [Team & responsibilities](docs/TEAM.md)

## 🧪 Tests

```bash
bash tests/run_tests.sh      # 300+ offline unit tests (parsers, scoring, agents, formatting)
```

## 📝 Example report (excerpt)

```
╔══════════════════════════════════════════════════════════════════════╗
║  WiFi Guard Pro — Network Monitoring Report                          ║
║  Generated : 2026-12-01 16:40:02                                     ║
╚══════════════════════════════════════════════════════════════════════╝
━━ Internet Connection Check  •  2026-12-01 16:40:02 ━━
  Status: [● CONNECTED]
  TARGET             SENT   RECV     LOSS   AVG(ms)    JITTER
  8.8.8.8               4      4       0%    14.800     0.812
  1.1.1.1               4      4       0%    12.100     0.540
  Quality score      ████████████████████████░  98%  Grade A+
```

---
<div align="center"><sub>Built with bash · ping · ip · ss · vnStat · dialog · curl · cron. No Python, no Docker, no database.</sub></div>
