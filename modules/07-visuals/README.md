# Visuals: Terminal Showpieces

| File | Purpose | Run alone |
|---|---|---|
| `radar.sh` | ★ Animated LAN radar: rotating sweep beam, one blip per device (angle = MAC hash, radius = last IPv4 octet, router near the centre), fading trails, legend with IP / hostname / vendor / ★ NEW, background rescan every 30 s | `bash radar.sh` · `--demo` (fake devices, no network) · `--frames N` |
| `traceviz.sh` | ★ Traceroute visualizer: hops appear as they answer with a latency bar (green / yellow / red from `LATENCY_WARN_MS` / `LATENCY_BAD_MS`), silent hops dimmed, biggest jump highlighted, one-line verdict | `bash traceviz.sh [host]` |
| `weather.sh` | ★ "Network Weather": quality score as ☀ / ⛅ / ☁ / 🌧 / ⛈, sparkline "forecast" of the last 24 history scores, trend sentence | `bash weather.sh` · `--line SCORE` · `SCORE` |
| `oui.txt` | Small bundled MAC-vendor table (`AABBCC Vendor`, subset only, not authoritative) used by the radar legend | – |

Key functions: `oui_lookup`, `mac_angle`, `blip_radius_pct`, `polar_to_cell`, `radar_run`, `parse_traceroute`, `trace_slowest_hop`, `trace_verdict_text`, `traceviz_show`, `weather_label`, `weather_icon`, `weather_line`, `weather_trend`, `weather_show`.

## Radar

- Uses the alternate screen and a hidden cursor; `q` quits and Ctrl-C restores the terminal (trap). Needs about 50x14 characters; 100x26 or larger shows the full 21-row radar plus legend.
- Devices come from `lan_devices` (`modules/02-netinfo/lan_scan.sh`). A blip's angle is a stable hash of its MAC, so a device always sits at the same spot. Its radius grows with the last IPv4 octet; the default gateway is pinned near the centre.
- Blips are numbered/lettered to match the legend. They flash white when the beam passes, then fade green (orange for ★ NEW).
- ★ NEW means the MAC is not in `$WGP_STATE_DIR/known_devices.txt`. The radar only reads that file; `lan_scan.sh` is what adds MACs to it.
- Only scans your own /24 (same as `lan_scan.sh`). `--demo` never touches the network.

## Traceroute visualizer

- Prefers `traceroute -n -q 3 -w 2`, falls back to `tracepath -n`. If neither is installed it prints `sudo apt install traceroute`.
- The verdict looks at the largest latency increase between consecutive responding hops: private IPv4 = inside your network; the first public hops (or CGNAT `100.64/10`) = at your ISP; anything later = further out. Jumps under 20 ms are reported as "no clear slowdown".
- `parse_traceroute` (stdin → `hop ip avg_ms`, `-` for all-star hops) understands both tools' output, including multi-line tracepath hops and traceroute continuation lines.

## Weather

| Score | Weather |
|---|---|
| 85+ | ☀ Clear |
| 70-84 | ⛅ Partly cloudy |
| 55-69 | ☁ Cloudy |
| 40-54 | 🌧 Rain |
| below 40 or offline | ⛈ Storm |

- `weather_show` takes the newest score from `history_column score` (`modules/05-reporting/logger.sh`), or does a quick live ping + `quality_score` when there is no history yet.
- Trend: mean of the first half vs the second half of the last 24 scores; a change of 5 points or more counts as improving / getting worse.
- `weather_line SCORE` gives the compact `☀ Clear 92` form for a dashboard header.

Tests: `tests/test_visuals.sh` (pure functions only, fixtures `tests/fixtures/visuals_*.txt`).
