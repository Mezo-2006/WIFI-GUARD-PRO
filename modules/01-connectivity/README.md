# Member 1: Internet Connection Monitoring

Answers one question: **is the internet working, and if not, where does it break?**
Every script can be run alone (`bash <file>`) or through the `wifiguard` command from the project root.

## Files

| File | What it does | Run alone | Via `wifiguard` |
|---|---|---|---|
| `connectivity.sh` | Pings all `PING_TARGETS` **in parallel**, shows CONNECTED / LIMITED / DISCONNECTED. Uses the **median** latency. Falls back to **TCP 443** when ICMP is blocked. Detects **captive portals**. Also DNS + HTTP check, jitter, loss, score and grade. | `bash connectivity.sh` · `--quick` · `--kv` · `--help` | `wifiguard --check` · `wifiguard --quick` (`--kv` is standalone only) |
| `diagnose.sh` | Network Doctor: 7 layers (interface, IP, gateway, gateway ping, internet by IP, DNS, HTTP). Prints root cause + fix. A gateway that ignores ping but still forwards traffic is a **WARN**, not a FAIL. | `bash diagnose.sh` · `--raw` | `wifiguard --doctor` |
| `outage_watch.sh` | Background daemon. Probes every `WATCH_INTERVAL` s and declares an outage only after `WATCH_FAIL_THRESHOLD` failed checks in a row (**debounce**). Logs start, end and duration. One instance (**flock**). `USR1` = live snapshot, `HUP` = reload config. | `bash outage_watch.sh start\|stop\|status\|stats\|live\|reload\|run` | `wifiguard --watch <action>` (default `status`) |
| `speedtest.sh` | curl download/upload test + latency, with a rating. | `bash speedtest.sh` · `--kv` | `wifiguard --speed` |
| `dns_benchmark.sh` | Times resolvers with `dig`, ranks by failures then speed. | `bash dns_benchmark.sh` | `wifiguard --dnsbench` |
| `bufferbloat.sh` | Ping idle, then under download and upload load. Added latency gives a grade. Load is proven from `/proc/net/dev`. | `bash bufferbloat.sh` · `--kv` · `--no-upload` | `wifiguard --bufferbloat [--kv] [--no-upload]` |
| `arp_guard.sh` | Remembers the router MAC and alerts when it changes (ARP spoofing). | `bash arp_guard.sh` · `--kv` · `--trust` | `wifiguard --arpguard [--kv] [--trust]` |

`dns_benchmark.sh`, `bufferbloat.sh` and `arp_guard.sh` register themselves with a `# WGP-FEATURE: --flag | Menu title` header line, so the CLI and the menu pick them up with no router edit.

Key functions: `parse_ping_output`, `median_of`, `quality_score`, `score_grade`, `status_exit_code`, `ping_all`, `tcp_probe`, `tcp_reach`, `conn_quick`, `is_online`, `dns_check`, `http_check`, `connectivity_kv` (connectivity.sh) · `doctor_step` (diagnose.sh) · `watch_loop`, `watch_running`, `watch_write_status`, `outage_stats` (outage_watch.sh) · `parse_rtts`, `rtt_stats`, `bloat_grade`, `bloat_phase` (bufferbloat.sh) · `parse_neigh_mac`, `arp_verdict`, `find_mac_dupes` (arp_guard.sh) · `parse_dig_time`, `rank_dns` (dns_benchmark.sh).

## Output contract for other members

`connectivity_kv` (also `bash connectivity.sh --kv`) prints `key=value` lines. **Keys are only ever added, never renamed or removed.**
Read a key with `kv_get KEY <<<"$out"`. Source `connectivity.sh` to call `connectivity_kv` as a function.

| Key | Meaning |
|---|---|
| `target.N` | `host sent recv loss% min avg max mdev` for the Nth ping target |
| `status` | `CONNECTED`, `LIMITED` (reachable but DNS or HTTP fails) or `DISCONNECTED` |
| `targets_ok` | `answered/total` ping targets |
| `latency_ms` | **Median** of the responding targets (used for the score) |
| `latency_avg_ms` | Plain mean, kept for comparison |
| `latency_best_ms`, `best_target` | Fastest target and its host |
| `jitter_ms`, `loss_pct` | Median jitter, mean loss (`-` when ICMP is blocked) |
| `dns_ok`, `dns_ip` | DNS result for `DNS_TEST_HOST` |
| `http_ok`, `http_code` | HTTP check of `HTTP_TEST_URL` |
| `captive_portal` | `1` when HTTP answered 2xx/3xx but not the expected 204 (login page) |
| `icmp_ok` | `1` when at least one ping target answered |
| `tcp_ok`, `tcp_target`, `tcp_ms` | TCP fallback result; `-` when ICMP worked and no TCP probe was needed |
| `score`, `grade` | 0-100 and A+..F |

**Exit codes** (`--kv` and the normal report): `0` CONNECTED, `1` LIMITED, `2` DISCONNECTED. `--quick`: `0` online, `1` offline.
Other scripts: `bufferbloat.sh --kv` prints `idle_median_ms`, `down_*`, `up_*`, `grade` (grade `n/a` and exit 1 if no real load). `arp_guard.sh --kv` prints `gateway`, `iface`, `mac`, `baseline_mac`, `verdict` (`OK`, `LEARN`, `ALERT`, `UNKNOWN`), `dupes`.

## Settings

Set in `config/wifiguard.conf` (shared) or `~/.config/wifiguard/wifiguard.conf`. The variables marked *env* can also be set on the command line, e.g. `WATCH_FAIL_THRESHOLD=5 bash outage_watch.sh start`.

| Setting | Default | Used by |
|---|---|---|
| `PING_TARGETS` | `8.8.8.8 1.1.1.1 9.9.9.9` | check, quick, bufferbloat (first target) |
| `PING_COUNT`, `PING_TIMEOUT` | `4`, `2` | check |
| `DNS_TEST_HOST`, `HTTP_TEST_URL` | `google.com`, gstatic `generate_204` | check, doctor |
| `WATCH_INTERVAL` | `10` s | watcher |
| `NOTIFY` | `1` | watcher (`notify-send`) |
| `WATCH_FAIL_THRESHOLD` (*env*) | `3` | watcher: failed checks in a row = outage |
| `TCP_PROBE_TARGETS` (*env*) | `1.1.1.1:443 8.8.8.8:443` | TCP fallback |
| `TCP_PROBE_TIMEOUT` (*env*) | `2` s | TCP fallback |
| `SPEEDTEST_URL`, `SPEEDTEST_UP_URL` | Cloudflare `__down` / `__up` | speedtest, bufferbloat |
| `BLOAT_*` | in `bufferbloat.sh`: `IDLE_COUNT=10`, `LOAD_COUNT=20`, `RAMP=2`, `STREAMS=3`, `MIN_MBPS=1`, `LOAD_MAX=15`, `UP_BYTES=5 MB` | bufferbloat (edit the file; not env-overridable) |
| `ARP_BASELINE_FILE` (*env*) | `$WGP_STATE_DIR/arp_baseline` | arp_guard |
| `DNS_BENCH_SERVERS` (*env*) | `system 1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222` | dnsbench |
| `DNS_BENCH_DOMAINS` (*env*) | `google.com github.com wikipedia.org aast.edu` | dnsbench |

`WGP_STATE_DIR` defaults to `~/.local/state/wifiguard`. A `HUP` reload re-reads `WATCH_INTERVAL` and `WATCH_FAIL_THRESHOLD`; a bad value (not a positive integer) is rejected and the old one is kept.

## Files written

| File | Written by | Purpose |
|---|---|---|
| `logs/outages.csv` | watcher | One row per outage: `start_epoch,end_epoch,duration_s,start_time`. An open outage is saved on `stop`. |
| `logs/wifiguard.log` | all scripts | Timestamped INFO/WARN/ERROR lines (the "date and time of each operation"). |
| `$WGP_STATE_DIR/watcher.pid` | watcher | PID of the running daemon. |
| `$WGP_STATE_DIR/watcher.lock` | watcher | `flock` target. The kernel holds the lock, so it is never stale. |
| `$WGP_STATE_DIR/watcher.status` | watcher | Snapshot written on `USR1` (atomic: temp file + `mv`). Removed on stop. |
| `$WGP_STATE_DIR/watcher.since` | watcher | Start time, used for the uptime % in `stats`. |
| `$WGP_STATE_DIR/arp_baseline` | arp_guard | Lines `gw_ip mac iface first_seen_epoch`: the trusted router MAC. |

## Linux commands and OS concepts by feature (TA cheat sheet)

| Feature | Command / concept | What to say |
|---|---|---|
| Connectivity check | `ping`, ICMP echo | Sends echo requests, reads `time=` and the loss summary. `parse_ping_output` turns that text into numbers with `awk`. |
| ICMP blocked fallback | `/dev/tcp`, file descriptors, `timeout` | `exec 3<>/dev/tcp/host/443` makes bash do a real TCP handshake on fd 3. Success = reachable even if ping is filtered. |
| Parallel pings | background jobs `&`, `wait`, `$!` | One `ping` per target at the same time, so total time = slowest target, not the sum. `wait` only on our own PIDs. |
| Temp results | `mktemp -d`, `trap ... EXIT` | Each job writes to a temp file; the trap removes the directory however the function ends. |
| Median latency | median vs mean | One far anycast node (e.g. 193 ms) drags a mean up but barely moves a median. The mean stays as `latency_avg_ms`. |
| Captive portal | `curl -s -o /dev/null -w '%{http_code}'` | The `generate_204` URL must return exactly 204. A 200/302 means a login page is intercepting. |
| Status for scripts | exit codes, `$?` | 0 / 1 / 2 lets shell code branch on `connectivity.sh --kv; echo $?`. |
| Doctor | `ip link`, `ip addr`, `ip route` | Checks layer by layer; the first FAIL is the root cause. |
| Outage watcher | daemon, `setsid` | `setsid` gives a new session with no terminal, so closing the terminal does not kill it. Not `nohup`: nohup makes the process **ignore** SIGHUP, and an ignored signal cannot be trapped, which would break `reload`. |
| Single instance | `flock -n`, fd 9 | The kernel holds the lock on the open file and drops it when the process dies, so unlike a PID file it cannot go stale. |
| Signals | `trap`, `kill -TERM/-INT/-USR1/-HUP` | TERM/INT = save open outage and exit; USR1 = write snapshot; HUP = reload config. |
| Sleep that can be interrupted | `sleep N &` + `wait` | Bash runs traps during `wait`, not during a foreground `sleep`. After a signal the loop waits for the rest of the interval. |
| Debounce | counter `fails` | One lost ping is not an outage; `WATCH_FAIL_THRESHOLD` in a row is. |
| Bufferbloat | `curl` loops, `ping -i 0.2`, `/proc/net/dev` | Fill the line with curl streams, ping meanwhile, and read RX/TX byte counters from the kernel to prove the load was real. Grade = added latency. |
| ARP guard | `ip neigh`, ARP, NUD states | The neighbour table maps IP to MAC. States: REACHABLE, STALE, DELAY, FAILED. A changed router MAC, or one MAC for many IPs, is the sign of ARP spoofing (man-in-the-middle). |
| DNS benchmark | `dig`, `+tries=1 +time=2` | Reads `Query time:` and `status: NOERROR`; ranks by failures first, then speed. |
| Speed test | `curl -w '%{speed_download}'` | curl measures its own throughput. |

## Demo script for the TA

Run from the project root (`wifiguard` or `./wifiguard.sh`; replace `<iface>` with the name from `ip route`).

1. **Check**: `wifiguard --check`, then `bash modules/01-connectivity/connectivity.sh --kv; echo "exit=$?"` to show the keys and the exit code.
2. **Doctor, healthy**: `wifiguard --doctor` (7 PASS).
3. **Doctor, failure**: `sudo ip link set <iface> down`, then `wifiguard --doctor` (FAIL at layer 1 with the fix `sudo ip link set <iface> up`), then `sudo ip link set <iface> up`.
   Warning: inside **WSL**, taking the interface down can break WSL networking until WSL is restarted. Use an Ubuntu VM for this step.
4. **Watcher**: `wifiguard --watch start`, `wifiguard --watch live` (USR1 snapshot), `wifiguard --watch status`, then `wifiguard --watch stop`. Optional: run a short outage (step 3) while it runs, then `cat logs/outages.csv`.
5. **Bufferbloat**: `wifiguard --bufferbloat` (use `--no-upload` for a shorter run).
6. **ARP guard**: `wifiguard --arpguard` (learns the router MAC). To show the ALERT without touching the network, point it at a fake baseline:
   ```bash
   echo "$(ip route | awk '/default/{print $3; exit}') aa:bb:cc:dd:ee:ff x 0" > /tmp/fake_baseline
   ARP_BASELINE_FILE=/tmp/fake_baseline wifiguard --arpguard    # verdict ALERT
   ```
   The real baseline is not changed. (`--trust` would overwrite the fake file, not the real one.)
7. **DNS benchmark**: `wifiguard --dnsbench`.

## Requirements

| Tool | Package (Ubuntu) | Needed for |
|---|---|---|
| `ping`, `ip` | `iputils-ping`, `iproute2` | required |
| `curl`, `awk` | `curl`, `gawk`/`mawk` | required |
| `dig` | `bind9-dnsutils` (Ubuntu 26.04), `dnsutils` (older) | `--dnsbench` |
| `timeout`, `flock`, `setsid` | `coreutils`, `util-linux` | TCP fallback, watcher single instance, detached start |
| `notify-send` | `libnotify-bin` | optional desktop alerts |

A missing optional tool prints a hint or degrades (for example no `flock` falls back to the PID file); it does not crash.
