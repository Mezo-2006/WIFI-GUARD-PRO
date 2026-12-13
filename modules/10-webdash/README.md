# Phone Web Dashboard

| File | Purpose | Run alone |
|---|---|---|
| `webdash.sh` | ★ Serves a live status page on the LAN; scan the QR code with your phone | `bash webdash.sh start\|stop\|status\|url` |
| `www/index.html` | Self-contained page (inline CSS/JS, no CDN): status pill, score ring, latency/jitter/loss, Wi-Fi bars, live rates, sparklines, stale warning | copied on `start` |

Key functions: `webdash_json` (key=value on stdin → JSON, no jq needed), `json_escape`, `webdash_token`, `webdash_url IP PORT TOKEN`, `webdash_collect`, `webdash_write_status`.

## How it works
- `start` creates `$WGP_STATE_DIR/webdash/www/` with an empty `index.html` (no directory listing) and a folder named by a random 16-hex token holding `index.html` + `status.json`. URL: `http://<LAN-IP>:<WEB_PORT>/<token>/`.
- `python3 -m http.server` serves the folder (fallback: `busybox httpd`). A second background loop rewrites `status.json` atomically every `WEB_REFRESH` seconds. Both are PID-tracked like the outage watcher.
- `stop` kills both and deletes the folder, so the link dies and a new token is used next time.

## Config (env or `config/wifiguard.conf`)
`WEB_PORT=8088` · `WEB_REFRESH=3`

## Privacy
Anyone on the same network who has the link can view the page (status, latency, traffic counters, hostname). It is read-only static files. Stop it when you do not need it.

Optional: `sudo apt install qrencode` for the terminal QR code, `jq` for richer data.
