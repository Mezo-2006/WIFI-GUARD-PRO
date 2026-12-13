# Member 5: Reporting & Documentation

| File | Purpose | Run alone |
|---|---|---|
| `report.sh` | Full timestamped TXT report (choose sections) → `reports/` | `bash report.sh` · `--all` · `report.sh usage netinfo` |
| `logger.sh` | CSV history samples, log tail, log rotation | `bash logger.sh --record` |
| `history.sh` | List reports, latency/quality trends, purge old reports | `bash history.sh --trends` |
| `digest.sh` | ★ Health summary of the last N days | `bash digest.sh 7` |
| `scheduler.sh` | ★ cron jobs: samples, hourly/daily reports, watcher at boot | `bash scheduler.sh add report daily` |

Also owns `tests/` (run `bash tests/run_tests.sh`) and `docs/`.
