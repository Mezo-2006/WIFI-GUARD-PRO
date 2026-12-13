# Wi-Fi Power Tools

| File | Purpose | Run alone |
|---|---|---|
| `spectrum.sh` | ★ Channel spectrum bar charts (2.4 / 5 GHz), congestion colours, best-channel advisor | `bash spectrum.sh` · `--live` · `--best 2.4` |
| `heatmap.sh` | ★ Walk-around signal heatmap: ranked colour list, best/worst spot, dead-zone advice | `bash heatmap.sh` · `--demo` |
| `qr_share.sh` | ★ Guest Wi-Fi QR code from the active connection (password never logged) | `bash qr_share.sh` · `--manual` |

Key functions: `parse_nmcli_wifi`, `parse_iw_scan`, `channel_scores`, `best_channel`, `heat_color`, `heat_rank`, `heat_summary`, `wifi_qr_payload`, `wifi_qr_escape`, `parse_active_wifi`.

Notes:
- Scanning uses `nmcli` and falls back to `iw` (which usually needs `sudo`). Missing tools only print a hint, never crash.
- Heatmap samples are averaged for `HEATMAP_SECONDS` (default 3, env/config) and appended to `$WGP_STATE_DIR/heatmap.csv` (`spot,epoch,signal`); the report goes to `$REPORT_DIR/heatmap_<date>.txt`.
- QR codes need `qrencode` (`sudo apt install qrencode`); without it the Wi-Fi payload text is printed instead.
