# Member 1: Internet Connection Monitoring

| File | Purpose | Run alone |
|---|---|---|
| `connectivity.sh` | Multi-target ping, CONNECTED / LIMITED / DISCONNECTED, DNS + HTTP check, latency/jitter/loss, quality score & grade | `bash connectivity.sh` · `--quick` · `--kv` |
| `diagnose.sh` | ★ Network Doctor: 7-layer diagnosis with root cause + fix | `bash diagnose.sh` |
| `outage_watch.sh` | ★ Background outage detector, logs to `logs/outages.csv`, desktop alerts | `bash outage_watch.sh start\|stop\|status` |
| `speedtest.sh` | ★ curl-based download/upload test | `bash speedtest.sh` |
| `dns_benchmark.sh` | ★ Ranks DNS resolvers by speed and reliability (needs `dig`) | `bash dns_benchmark.sh` |

Key functions: `parse_ping_output`, `quality_score`, `score_grade`, `dns_check`, `http_check`, `is_online`, `doctor_step`.
