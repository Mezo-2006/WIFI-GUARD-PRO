# User Guide

## Main menu
```
◉ WiFi Guard Pro — Main Menu
  0  ◈ Command Center (new)
  1  ▣ Live Dashboard (real-time)
  2  ◎ Internet Connection      ← Member 1
  3  ⇄ Network Information      ← Member 2
  4  ▤ Network Usage            ← Member 3
  5  ✎ Reports & Logs           ← Member 5
  6  ✦ AI Assistant
  7  ✧ Showcase & Labs
  8  ★ Advanced Tools           ← extra features from every member
  9  ☰ Settings
 10  ◆ About
```
The top bar always shows: interface, IP, online/offline status, latency and time.
Navigate with ↑ ↓, Enter to select, Esc / Tab+Enter on *Back* to go back.

## G · Graphical interface (`wifiguard --gui`)
Opens in your web browser, no terminal needed. Pages: **Overview** (live score and charts), **Diagnosis**
(7-step check with fixes, runs automatically), **Tools** (every feature, one click, live output) and **Reports**.
Press `/` to search tools, **Switch light / dark** at the bottom left. Stop it with `wifiguard --gui stop`.
It listens on this computer only, behind a secret link that changes at every start.

## 0 · Command Center (`wifiguard --ui`)
A full-screen live control room. The **Overview** page shows the connection pulse, quality score,
traffic and latency graphs, network and health cards. The other 7 categories list every tool;
the right card explains the selected tool and shows its exact command.

| Key | Action |
|---|---|
| ↑ ↓ (or k j) | Move in the focused panel |
| ← → / Tab | Switch between the sidebar and the tool list |
| 1 … 8 | Jump to a category |
| Enter | Open a category / launch the selected tool |
| / | Command palette: type to search all tools, Enter to run |
| r · d · s · w | Report in the background · Network Doctor · speed test · watcher on/off |
| t · p · ? · q | Next theme · pause graphs · help · quit |

Tools run full screen; when they finish, press any key to return. Ctrl+C stops only the tool.
Needs a terminal of at least 90×28. Set `WGP_CC_TRANSPARENT=1` to keep your terminal's own background.

## 1 · Live Dashboard
Refreshes every 2 s (configurable).

| Key | Action |
|---|---|
| `q` | quit to menu |
| `p` | pause / resume |
| `r` | save a report instantly |
| `d` | run the Network Doctor |
| `s` | run a speed test |
| `w` | start / stop the outage watcher |

Panels: **Connection** (status, latency, jitter, rolling packet loss, quality score + grade),
**Network** (interface, IPs, gateway, public IP, Wi-Fi signal), **Traffic** (live ↓/↑ with sparklines,
session totals), **Latency** (history graph, min/avg/max), **Health** (data cap bar, watcher status, uptime %).

## 2 · Internet Connection
- **Full check**: pings every target in `PING_TARGETS`, then tests DNS resolution and an HTTP request.
  - `CONNECTED`: everything works
  - `LIMITED`: ping works but DNS or HTTP fails (DNS problem or captive portal)
  - `DISCONNECTED`: no target answered (failure is logged as ERROR)
- **Quality score**: starts at 100; points are lost for latency above 20 ms, for jitter, and for packet loss. Grades: A+ ≥95, A ≥85, B ≥70, C ≥55, D ≥40, F below 40.
- **Network Doctor**: checks 7 layers in order (interface → IP → gateway → router → internet → DNS → HTTP) and tells you the *first* broken layer plus the command that fixes it.
- **Speed test**: downloads 10 MB and uploads 5 MB (Cloudflare test endpoints).
- **Outage watcher**: background daemon. Every disconnection is saved to `logs/outages.csv` with its duration. It also sends a desktop notification.

## 3 · Network Information
Overview of all interfaces (type, state, MAC, MTU, speed, IPv4), primary IPv6, gateway and DNS servers.
Wi-Fi details, nearby networks (sorted by signal, with the most crowded channel highlighted), public IP / ISP / city,
LAN device discovery (devices never seen before are marked **★ NEW**), and listening ports.

## 4 · Network Usage
Bytes and packets received and sent per interface, errors and drops, and each interface's share of traffic. Also a live 30 s
bandwidth graph, vnStat summary/daily/monthly/top days, and the **data cap**: set `DATA_CAP_GB` in Settings
for warnings at 80 % and 100 %.

## 5 · Reports & Logs
- **Generate**: tick the sections you want. Reports are saved as `reports/wifiguard_report_YYYY-MM-DD_HH-MM-SS.txt`.
- **Browse / latest**: open saved reports inside the UI.
- **Trends**: latency and quality sparklines from `logs/history.csv` (one row per report or scheduled sample).
- **Live log**: follows `logs/wifiguard.log`. Every operation is logged with date and time:
  ```
  [2026-12-01 16:40:02] [INFO ] [connectivity] status=CONNECTED latency=14.8ms loss=0.0% score=99
  [2026-12-01 16:52:10] [ERROR] [watcher     ] Connection LOST
  [2026-12-01 16:53:40] [WARN ] [watcher     ] Connection RESTORED after 1m 30s
  ```
- **Scheduler**: cron jobs for automatic samples (every 5/15 min), hourly or daily reports, and starting the watcher at boot.

## 6 · Settings
Theme (cyber, ocean, matrix, sunset), data cap, ping targets, dashboard refresh rate, notifications.

## Files produced
| Path | Content |
|---|---|
| `reports/*.txt` | Full reports |
| `logs/wifiguard.log` | Timestamped activity log (rotated at 512 KB) |
| `logs/history.csv` | One sample per report or scheduled run |
| `logs/outages.csv` | Every outage: start, end, duration |

## ★ AI assistant (Guard)

1. Get a free Gemini key at https://aistudio.google.com/apikey and save it once with `wifiguard --agent-key` (or `export GEMINI_API_KEY=…`). Other providers: set `AGENT_PROVIDER` in the config or use the menu. Needs `jq` (`sudo apt install jq`).
2. `wifiguard --ai-diagnose` — finds the root cause and offers fixes. `wifiguard --ask "why is my internet slow?"` — chat.
3. Guard never changes anything without showing the command and waiting for `y`. In chat: `/deep` (stronger model for one answer), `/fix`, `/clear`, `/quit`.
4. Menu: **✦ AI Assistant**. Speed vs depth and identifier sharing are in that menu; see `modules/06-agent/README.md`.

## ★ Showcase & labs

Menu: **✧ Showcase & Labs**, or from the command line:

| Command | What it does |
|---|---|
| `wifiguard --radar` / `--radar --demo` | Animated radar of devices on your LAN (`q` quits). Demo mode needs no network. |
| `wifiguard --trace [host]` | Hop-by-hop traceroute with latency bars and where the slowdown starts. Needs `traceroute`. |
| `wifiguard --weather` | Connection quality as a weather icon plus a trend forecast (also shown in the dashboard header). |
| `wifiguard --spectrum [--live]` | Channel congestion bars and the best channel to set on your router. |
| `wifiguard --heatmap` | Walk around, name each spot, get a ranked signal map with dead zones. |
| `wifiguard --qr` | QR code guests can scan to join your Wi-Fi. Needs `qrencode`. |
| `wifiguard --bloat` | Latency under load (grade A+ to F) and which activities will work well. Downloads ~10 MB. |
| `wifiguard --dns-race` | Races public DNS servers against yours; prints the command to switch (never changes it itself). Needs `dig`. |
| `wifiguard --web start` | Live dashboard on your phone: scan the QR code; `--web stop` invalidates the link. |

Install the optional tools with `sudo apt install traceroute qrencode dnsutils python3`.
