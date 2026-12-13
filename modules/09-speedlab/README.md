# Speed Lab: Bufferbloat & DNS Race

| File | Purpose | Run alone |
|---|---|---|
| `bufferbloat.sh` | ★ Latency under load: idle vs loaded ping, A+..F grade, plain-language explanation, "what is this line good for?" table | `bash bufferbloat.sh` · `--up` · `--kv` |
| `dns_race.sh` | ★ Animated DNS race: system resolver vs Cloudflare, Google, Quad9, OpenDNS, AdGuard (+ your own), podium and "N× faster" verdict | `bash dns_race.sh` · `--kv` · `--servers "IP IP"` |

Key functions: `bloat_grade`, `bloat_delta`, `use_verdict`, `bloat_explain`, `bloat_measure`, `bloat_show`, `bloat_kv`, `parse_dig_time`, `median`, `dns_rank`, `dns_query_ms`, `dns_race_run`, `dns_race_show`, `dns_race_kv`.

## Bufferbloat
1. Idle phase: 10 pings at 0.2 s to the first word of `$PING_TARGETS` (avg + jitter via `parse_ping_output`).
2. Loaded phase: a looping `curl` download of `$SPEEDTEST_URL` (and with `--up` an upload to `$SPEEDTEST_UP_URL`) runs in the background while 15 more pings are sent. Download Mbps comes from curl's `%{speed_download}`. The load is stopped and temp files removed on exit or Ctrl-C.
3. Grade by latency increase (DSLReports style): A+ < 5 ms, A < 30, B < 60, C < 200, D < 400, F otherwise.

`use_verdict DOWN LAT JITTER LOSS` prints `activity|OK/MAYBE/NO|reason` rows. Calls need >= 3 Mbps, latency < 150 ms, jitter < 30 ms, loss < 3 %. Gaming needs latency < 80 ms (MAYBE up to 120), jitter < 20 ms, loss < 1 %. HD >= 5 Mbps, 4K >= 25 Mbps, browsing >= 1 Mbps. With grade C or worse a second table shows the verdict while the line is busy.

Downloads about 10 MB per loop iteration. Needs `curl` and `ping` (`sudo apt install curl iputils-ping`).

## DNS Race
Each server answers 6 common domains (`dig +tries=1 +time=2 +stats`, parsed from "Query time"); servers run in parallel and the lanes fill as results arrive. Ranking (`dns_rank`): servers with no failures by median first, then servers with some failures, then servers that never answered.

Without `dig` (`sudo apt install dnsutils`) only the system resolver is timed, via `getent hosts`. Add resolvers with `DNS_RACE_SERVERS="9.9.9.10 185.228.168.9"` (env or config). The module never changes DNS: it only prints the `nmcli` command you could run, and the undo command.

Note: local caches (systemd-resolved, router) can make the system resolver look faster than a cold lookup would be.

## Tests
`bash tests/run_tests.sh` runs `tests/test_speedlab.sh` (pure functions, fixtures `tests/fixtures/speedlab_*.txt`, offline).
