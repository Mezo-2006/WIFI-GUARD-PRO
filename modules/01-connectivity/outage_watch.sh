#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : ★ Outage Watcher (background daemon)
#  modules/01-connectivity/outage_watch.sh
#
#  Runs in the background, probes the internet every WATCH_INTERVAL seconds,
#  and records every disconnection: when it started, when it ended and how
#  long it lasted. Sends a desktop notification on DOWN / UP (notify-send).
#
#  Daemon controls (all done with Unix signals, see `man 7 signal`):
#    one instance  flock on $WGP_STATE_DIR/watcher.lock (kernel-held lock)
#    TERM / INT    save an open outage, clean up, exit            (stop)
#    USR1          write a live snapshot to watcher.status        (live)
#    HUP           reload the config without a restart            (reload)
#
#  Usage:  bash outage_watch.sh start | stop | status | stats | live | reload | run
# =============================================================================
# shellcheck source=connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/connectivity.sh"

WATCH_PID_FILE="$WGP_STATE_DIR/watcher.pid"
WATCH_SINCE_FILE="$WGP_STATE_DIR/watcher.since"
WATCH_LOCK_FILE="$WGP_STATE_DIR/watcher.lock"
WATCH_STATUS_FILE="$WGP_STATE_DIR/watcher.status"
# Outage CSV: start_epoch,end_epoch,duration_s,start_human
OUTAGE_CSV="$LOG_DIR/outages.csv"
# Failed checks in a row before an outage is declared (filters one-off ping drops)
WATCH_FAIL_THRESHOLD="${WATCH_FAIL_THRESHOLD:-3}"

notify() {   # notify "title" "body" [urgency]
    [[ "$NOTIFY" == 1 ]] || return 0
    has_cmd notify-send && notify-send -u "${3:-normal}" -a "WiFi Guard Pro" "$1" "$2" 2>/dev/null
    printf '\a' 2>/dev/null   # terminal bell as fallback
    return 0
}

# watch_lock_held → 0 = a watcher holds the lock, 1 = lock is free, 2 = cannot tell
# (no flock / no lock file yet). Opens the lock file read-only in a subshell and
# tries a non-blocking lock; the subshell exit releases it again.
watch_lock_held() {
    has_cmd flock && [[ -e "$WATCH_LOCK_FILE" ]] || return 2
    ( flock -n 9 ) 9<"$WATCH_LOCK_FILE" 2>/dev/null && return 1
    return 0
}

# Running = the kernel says the lock is held. Without flock, fall back to the PID file.
watch_running() {
    local rc=0
    watch_lock_held || rc=$?
    case $rc in
        0) return 0 ;;
        1) return 1 ;;
    esac
    [[ -f "$WATCH_PID_FILE" ]] && kill -0 "$(cat "$WATCH_PID_FILE")" 2>/dev/null
}

# Write a live snapshot (key=value) atomically: temp file + rename, so a reader
# never sees a half-written file. Called by the USR1 handler.
watch_write_status() {
    local now tmp; now=$(now_epoch)
    status_seq=$((${status_seq:-0} + 1))
    tmp="$WATCH_STATUS_FILE.$BASHPID.tmp"
    {
        printf 'seq=%d\n' "$status_seq"
        printf 'snapshot_ns=%s\n' "$(date +%s%N 2>/dev/null)"
        printf 'pid=%s\n' "$BASHPID"
        printf 'state=%s\n' "${state:-UNKNOWN}"
        printf 'fails=%d\n' "${fails:-0}"
        printf 'threshold=%d\n' "$WATCH_FAIL_THRESHOLD"
        printf 'interval=%s\n' "$WATCH_INTERVAL"
        printf 'down_since=%d\n' "${down_since:-0}"
        printf 'last_check=%d\n' "${last_check:-0}"
        printf 'checks=%d\n' "${checks:-0}"
        printf 'started=%d\n' "${started:-$now}"
        printf 'uptime_s=%d\n' "$((now - ${started:-$now}))"
    } >"$tmp" && mv -f "$tmp" "$WATCH_STATUS_FILE"
}

# USR1 handler: snapshot only, never exits, the loop carries on afterwards.
watch_on_usr1() {
    watch_write_status
    log_info watcher "Status snapshot written (state ${state:-UNKNOWN}, checks ${checks:-0})"
}

# HUP handler: re-read the config files so new settings apply without a restart.
# A bad value (not a positive integer) keeps the old one: `sleep abc` would fail
# at once and turn the loop into a busy-spin.
watch_on_hup() {
    local old_interval=$WATCH_INTERVAL old_threshold=$WATCH_FAIL_THRESHOLD
    wgp_load_config
    WATCH_FAIL_THRESHOLD="${WATCH_FAIL_THRESHOLD:-3}"
    if [[ ! "$WATCH_INTERVAL" =~ ^[1-9][0-9]*$ ]]; then
        log_warn watcher "Config reload: bad WATCH_INTERVAL '$WATCH_INTERVAL', keeping ${old_interval}s"
        WATCH_INTERVAL=$old_interval
    fi
    if [[ ! "$WATCH_FAIL_THRESHOLD" =~ ^[1-9][0-9]*$ ]]; then
        log_warn watcher "Config reload: bad WATCH_FAIL_THRESHOLD '$WATCH_FAIL_THRESHOLD', keeping $old_threshold"
        WATCH_FAIL_THRESHOLD=$old_threshold
    fi
    # OUTAGE_CSV is deliberately not recomputed: the file must not change under a running loop
    log_info watcher "config reloaded (interval ${WATCH_INTERVAL}s, threshold $WATCH_FAIL_THRESHOLD)"
}

# TERM/INT handler: save an outage that is still open, then exit.
# state/down_since are globals (not `local`) so this handler always sees them.
watch_on_exit() {
    [[ -n "${sleep_pid:-}" ]] && kill "$sleep_pid" 2>/dev/null
    # Race fallback: a signal can land after `sleep &` but before `sleep_pid=$!`.
    # Then sleep_pid is stale, so also kill any `sleep` that is our direct child.
    has_cmd pkill && pkill -P "$BASHPID" -x sleep 2>/dev/null
    if [[ "$state" == "DOWN" ]]; then
        local now; now=$(now_epoch)
        echo "$down_since,$now,$((now - down_since)),$(date -d "@$down_since" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" >> "$OUTAGE_CSV"
    fi
    log_info watcher "Outage watcher stopped"
    rm -f "$WATCH_PID_FILE" "$WATCH_STATUS_FILE"   # the lock is released by the kernel on exit
    exit 0
}

# Sleep WATCH_INTERVAL seconds without blocking signals. USR1/HUP interrupt `wait`
# (it returns >128) while the sleep is still running, so we wait again for the
# REST of the interval: the probe rhythm stays exact, nothing is skipped or doubled.
watch_sleep() {
    local rc
    sleep_pid=""   # never leave a stale PID that might be reused by another process
    # 9>&- : the sleep must not inherit the lock fd, or an orphaned sleep would keep the lock
    sleep "$WATCH_INTERVAL" 9>&- & sleep_pid=$!
    while true; do
        wait "$sleep_pid"; rc=$?
        # >128 = interrupted by a trapped signal and the sleep still alive → wait again
        { ((rc > 128)) && kill -0 "$sleep_pid" 2>/dev/null; } || break
    done
}

# The actual loop (foreground). `start` runs this detached.
watch_loop() {
    # globals on purpose: the signal handlers read them
    state="UNKNOWN" down_since=0 fails=0 checks=0 last_check=0 status_seq=0 sleep_pid=""
    started=$(now_epoch)
    local now dur first_fail=0
    mkdir -p "$(dirname "$WATCH_LOCK_FILE")" 2>/dev/null
    # --- single instance -----------------------------------------------------
    # A PID file can be stale (crash, reboot, PID reused). A flock() lock lives in
    # the kernel on the open file: it is released automatically when the process
    # dies, however it dies, so it can never be stale.
    if has_cmd flock; then
        exec 9>"$WATCH_LOCK_FILE"   # open the lock file on fd 9 (kept open for the whole life of the process)
        if ! flock -n 9; then
            log_error watcher "another watcher is running (lock $WATCH_LOCK_FILE held), exiting"
            exit 1
        fi
    else
        log_warn watcher "flock not found (install util-linux): single-instance check uses the PID file only"
        local other; other=$(cat "$WATCH_PID_FILE" 2>/dev/null)
        if [[ "$other" =~ ^[0-9]+$ && "$other" != "$BASHPID" ]] && kill -0 "$other" 2>/dev/null; then
            log_error watcher "another watcher is running (pid $other), exiting"
            exit 1
        fi
    fi
    rm -f "$WATCH_STATUS_FILE"   # a snapshot left by a killed (kill -9) watcher is stale
    echo "$BASHPID" > "$WATCH_PID_FILE"   # correct even when started directly with `run`
    trap watch_on_exit TERM INT
    trap watch_on_usr1 USR1
    trap watch_on_hup HUP
    [[ -f "$OUTAGE_CSV" ]] || echo "start_epoch,end_epoch,duration_s,start_time" > "$OUTAGE_CSV"
    log_info watcher "Outage watcher started (interval ${WATCH_INTERVAL}s, pid $BASHPID)"
    while true; do
        now=$(now_epoch)
        # 9>&- : probe children (ping, curl...) must not inherit the lock fd
        if is_online 9>&-; then
            if [[ "$state" == "DOWN" ]]; then
                dur=$((now - down_since))
                state="UP"; fails=0   # before the CSV write: a TERM in between must not re-log this outage
                echo "$down_since,$now,$dur,$(date -d "@$down_since" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" >> "$OUTAGE_CSV"
                log_warn watcher "Connection RESTORED after $(human_duration "$dur")"
                notify "✔ Internet restored" "Back online after $(human_duration "$dur")" normal 9>&-
            fi
            state="UP"; fails=0
        else
            ((fails == 0)) && first_fail=$now
            fails=$((fails + 1))
            if [[ "$state" != "DOWN" ]] && ((fails >= WATCH_FAIL_THRESHOLD)); then
                down_since=$first_fail
                log_error watcher "Connection LOST"
                notify "✘ Internet connection lost" "WiFi Guard Pro detected an outage at $(now_ts)" critical 9>&-
                state="DOWN"
            fi
        fi
        checks=$((checks + 1)); last_check=$now
        # background sleep + wait: bash runs traps during `wait`, not during a foreground sleep
        watch_sleep
    done
}

watch_start() {
    if watch_running; then msg_warn "Watcher already running (pid $(cat "$WATCH_PID_FILE" 2>/dev/null))"; return 0; fi
    rm -f "$WATCH_PID_FILE" "$WATCH_STATUS_FILE"
    now_epoch > "$WATCH_SINCE_FILE"
    # setsid = new session, no terminal, so closing the terminal cannot HUP it. Not nohup:
    # nohup makes the process IGNORE SIGHUP, and an ignored signal cannot be trapped,
    # which would break `reload`.
    if has_cmd setsid; then
        setsid bash "${BASH_SOURCE[0]}" run </dev/null >/dev/null 2>&1 &
    else
        nohup bash "${BASH_SOURCE[0]}" run >/dev/null 2>&1 &
    fi
    # the child takes the lock and writes its own PID: wait (max 3 s) until it has
    local i
    for ((i = 0; i < 30; i++)); do
        watch_running && [[ -s "$WATCH_PID_FILE" ]] && break
        command sleep 0.1
    done
    if watch_running; then
        msg_ok "Outage watcher started (pid $(cat "$WATCH_PID_FILE")) — checking every ${WATCH_INTERVAL}s"
    else
        msg_err "Outage watcher did not start (see $WGP_LOG_FILE)"; return 1
    fi
}

watch_stop() {
    if ! watch_running; then msg_warn "Watcher is not running"; rm -f "$WATCH_PID_FILE"; return 0; fi
    local pid i; pid=$(cat "$WATCH_PID_FILE" 2>/dev/null)
    if [[ ! "$pid" =~ ^[0-9]+$ ]]; then msg_warn "Watcher holds the lock but its PID file is missing"; return 1; fi
    kill "$pid" 2>/dev/null
    # the TERM handler runs only after the probe in progress finishes (~7 s when offline)
    for ((i = 0; i < 120; i++)); do
        kill -0 "$pid" 2>/dev/null || break
        ((i == 10)) && echo "  waiting for the current probe to finish…"
        command sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
        msg_warn "Watcher (pid $pid) did not stop within 12 s"; return 1
    fi
    rm -f "$WATCH_PID_FILE" "$WATCH_STATUS_FILE"
    msg_ok "Outage watcher stopped"
}

# watch_signal SIGNAL → send it to the running watcher (pid from the PID file)
watch_signal() {
    watch_running || { msg_warn "Watcher is not running"; return 1; }
    local pid; pid=$(cat "$WATCH_PID_FILE" 2>/dev/null)
    [[ "$pid" =~ ^[0-9]+$ ]] || { msg_warn "No valid PID in $WATCH_PID_FILE"; return 1; }
    kill -"$1" "$pid" 2>/dev/null || { msg_err "Could not signal pid $pid"; return 1; }
}

watch_reload() {
    watch_signal HUP && msg_ok "Reload requested (SIGHUP): see the log for \"config reloaded\""
}

# print a snapshot file in human form
watch_print_snapshot() {
    local s now; s=$(cat "$WATCH_STATUS_FILE" 2>/dev/null); now=$(now_epoch)
    [[ -n "$s" ]] || return 1
    local st down_since_v last_v
    st=$(kv_get state <<<"$s"); down_since_v=$(kv_get down_since <<<"$s"); last_v=$(kv_get last_check <<<"$s")
    case $st in
        UP)   kv "State" "$(badge_ok UP)" ;;
        DOWN) kv "State" "$(badge_bad DOWN)" ;;
        *)    kv "State" "$st" ;;
    esac
    kv "Failed in a row" "$(kv_get fails <<<"$s") (outage after $(kv_get threshold <<<"$s"))"
    if [[ "$down_since_v" -gt 0 ]]; then
        kv "Down since" "$(date -d "@$down_since_v" '+%F %T' 2>/dev/null) ($(human_duration "$((now - down_since_v))") ago)"
    else
        kv "Down since" "-"
    fi
    if [[ "$last_v" -gt 0 ]]; then
        kv "Last check" "$(date -d "@$last_v" '+%F %T' 2>/dev/null)"
    else
        kv "Last check" "(none yet)"
    fi
    kv "Checks done"  "$(kv_get checks <<<"$s") (every $(kv_get interval <<<"$s")s)"
    kv "Running for"  "$(human_duration "$(kv_get uptime_s <<<"$s")")"
}

# live → ask the daemon for a fresh snapshot (SIGUSR1) and print it
watch_live() {
    watch_running || { msg_warn "Watcher is not running (start it with: $0 start)"; return 1; }
    local old new i
    old=$(cat "$WATCH_STATUS_FILE" 2>/dev/null)
    watch_signal USR1 || return 1
    # the handler runs after a probe in progress finishes (~7 s when offline)
    for ((i = 0; i < 120; i++)); do
        new=$(cat "$WATCH_STATUS_FILE" 2>/dev/null)
        [[ -n "$new" && "$new" != "$old" ]] && break
        ((i == 10)) && echo "  waiting for the current probe to finish…"
        command sleep 0.1
    done
    if [[ -z "$new" || "$new" == "$old" ]]; then
        msg_warn "No answer from the watcher within 12 s"; return 1
    fi
    section "Outage Watcher — live snapshot"
    watch_print_snapshot
}

# outage_stats → key=value summary of recorded outages
outage_stats() {
    local since total_time
    since=$(cat "$WATCH_SINCE_FILE" 2>/dev/null || now_epoch)
    total_time=$(( $(now_epoch) - since ))
    ((total_time <= 0)) && total_time=1
    if [[ ! -f "$OUTAGE_CSV" ]]; then
        printf 'outages=0\ndowntime_s=0\nlongest_s=0\nuptime_pct=100.00\nlast=-\n'; return
    fi
    awk -F, -v T="$total_time" 'NR>1 && $3!="" {
            n++; d+=$3; if ($3>m) m=$3; last=$4
        }
        END {
            up = 100 - (d / T * 100); if (up < 0) up = 0
            printf "outages=%d\ndowntime_s=%d\nlongest_s=%d\nuptime_pct=%.2f\nlast=%s\n", n, d, m, up, (last==""?"-":last)
        }' "$OUTAGE_CSV"
}

watch_status() {
    if watch_running; then
        printf '  Watcher: %s  pid %s, since %s\n' "$(badge_ok 'RUNNING')" "$(cat "$WATCH_PID_FILE" 2>/dev/null)" \
            "$(date -d "@$(cat "$WATCH_SINCE_FILE" 2>/dev/null || now_epoch)" '+%F %T' 2>/dev/null)"
        if watch_lock_held; then
            kv "Lock" "held by pid $(cat "$WATCH_PID_FILE" 2>/dev/null) ($WATCH_LOCK_FILE)"
        else
            kv "Lock" "flock unavailable, PID file only"
        fi
        if [[ -s "$WATCH_STATUS_FILE" ]]; then
            printf '  Last snapshot (%s):\n' "$(date -r "$WATCH_STATUS_FILE" '+%T' 2>/dev/null)"
            watch_print_snapshot
        fi
    else
        printf '  Watcher: %s\n' "$(badge_bad 'STOPPED')"
    fi
    local s; s=$(outage_stats)
    kv "Outages recorded" "$(kv_get outages <<<"$s")"
    kv "Total downtime"   "$(human_duration "$(kv_get downtime_s <<<"$s")")"
    kv "Longest outage"   "$(human_duration "$(kv_get longest_s <<<"$s")")"
    kv "Uptime"           "$(kv_get uptime_pct <<<"$s") %"
    kv "Last outage"      "$(kv_get last <<<"$s")"
}

if wgp_is_main; then
    case "${1:-status}" in
        start)  watch_start ;;
        stop)   watch_stop ;;
        run)    watch_loop ;;
        stats)  outage_stats ;;
        live)   watch_live ;;
        reload) watch_reload ;;
        status) section "Outage Watcher"; watch_status ;;
        *)      echo "Usage: $0 start|stop|status|stats|live|reload|run"; exit 1 ;;
    esac
fi
