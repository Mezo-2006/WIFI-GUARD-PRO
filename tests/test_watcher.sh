#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Member 1 — modules/01-connectivity/outage_watch.sh (debounce + exit trap)
#
# watch_loop never ends by itself, so each run happens in a ( subshell ) with:
#   • is_online   → replays a scripted UP/DOWN sequence ("1 0 0 0 1") and moves a
#                   fake clock (T1W_T) 10 s forward per check. is_online runs in
#                   the loop's own shell, so the clock change is kept.
#                   (The loop runs `sleep ... &` as a background job; a mock
#                   `sleep` runs in a child process, so it cannot move the clock.)
#   • now_epoch   → prints the fake clock
#   • sleep       → returns at once (no real waiting)
# When the script is used up, is_online sends SIGTERM to its own subshell, so the
# real `trap watch_on_exit TERM INT` path runs and the loop stops. Nothing touches
# the network and nothing leaks out of the subshell.

# _t1w_mocks → defines the shared mocks (call it inside a subshell only)
# shellcheck disable=SC2329  # mocks, called by watch_loop
_t1w_mocks() {
    log_info() { :; }; log_warn() { :; }; log_error() { :; }
    notify() { :; }
    now_epoch() { echo "$T1W_T"; }
    sleep() { :; }
    wgp_load_config() { [[ -n "${T1W_NEW_THR:-}" ]] && WATCH_FAIL_THRESHOLD=$T1W_NEW_THR; return 0; }   # HUP reload
    is_online() {
        if ((T1W_I >= ${#T1W_SEQ[@]})); then
            kill -TERM "$BASHPID"   # stop like `outage_watch.sh stop` does
            return 0
        fi
        if [[ -n "${T1W_SIG:-}" && "$T1W_I" == "${T1W_SIG_AT:-}" ]]; then
            kill -"$T1W_SIG" "$BASHPID"   # the trap runs right after this builtin returns
            cp "$WATCH_STATUS_FILE" "$T1W_DIR/snap" 2>/dev/null
            cp "$WATCH_PID_FILE" "$T1W_DIR/snap.pid" 2>/dev/null
        fi
        local r=${T1W_SEQ[T1W_I]}
        T1W_I=$((T1W_I + 1)); T1W_T=$((T1W_T + 10))   # next check is 10 s later
        [[ "$r" == 1 ]]
    }
}

# _t1w_setup → sources the watcher and points its files at a temp dir
_t1w_setup() {
    # shellcheck source=../modules/01-connectivity/outage_watch.sh
    source "$TESTS_DIR/../modules/01-connectivity/outage_watch.sh"
    T1W_DIR=$(mktemp -d)
    OUTAGE_CSV="$T1W_DIR/outages.csv"
    WATCH_PID_FILE="$T1W_DIR/watcher.pid"
    WATCH_LOCK_FILE="$T1W_DIR/watcher.lock" WATCH_STATUS_FILE="$T1W_DIR/watcher.status"
    : >"$WATCH_PID_FILE"
    WATCH_FAIL_THRESHOLD=3 WATCH_INTERVAL=10 NOTIFY=0
}

# _t1w_rows "SEQUENCE" → outage rows written (start,end,duration), "|"-joined
_t1w_rows() {
    (
        _t1w_setup
        read -r -a T1W_SEQ <<<"$1"
        T1W_I=0 T1W_T=1000
        _t1w_mocks
        # run the loop in an inner subshell so its `exit` returns here
        ( watch_loop >/dev/null 2>&1; echo "NOT-STOPPED" >>"$T1W_DIR/err" )
        [[ -s "$T1W_DIR/err" ]] && echo "loop-did-not-stop"
        [[ -f "$WATCH_PID_FILE" ]] && echo "pid-file-left"
        tail -n +2 "$OUTAGE_CSV" | cut -d, -f1-3 | paste -sd'|' -
        rm -rf "$T1W_DIR"
    )
}

# Fake clock: check #1 at t=1000, #2 at 1010, #3 at 1020, ... (1 = online, 0 = offline)
assert_eq "watcher: one failed check is not an outage"            "" "$(_t1w_rows "1 0 1 1")"
assert_eq "watcher: 2 failures (< threshold 3) are not an outage" "" "$(_t1w_rows "1 0 0 1 1")"
assert_eq "watcher: failures that are not in a row are not counted" "" "$(_t1w_rows "0 0 1 0 0 1")"
assert_eq "watcher: 3 failures then UP → 1 row, start = first failure" \
    "1010,1040,30" "$(_t1w_rows "1 0 0 0 1")"
assert_eq "watcher: long outage measured from first failure" \
    "1010,1060,50" "$(_t1w_rows "1 0 0 0 0 0 1 1")"
assert_eq "watcher: two separate outages → 2 rows" \
    "1000,1030,30|1050,1080,30" "$(_t1w_rows "0 0 0 1 1 0 0 0 1")"
assert_eq "watcher: stopped (TERM) while DOWN → open outage saved" \
    "1010,1040,30" "$(_t1w_rows "1 0 0 0")"
assert_eq "watcher: stopped before threshold → no row" "" "$(_t1w_rows "1 0 0")"

# Stop during the sleep: the loop must stop at once and kill its background sleep.
# Here `sleep` becomes a real 30 s sleep (exec keeps the same PID, which is the
# $! the loop saves in sleep_pid). Every wait below is on a condition, with a
# limit, never a fixed delay.
assert_eq "watcher: TERM during sleep stops loop and kills the sleep process" "stopped sleep-gone" "$(
    (
        _t1w_setup
        # shellcheck disable=SC2329  # mocks, called by watch_loop
        (
            log_info() { :; }; log_warn() { :; }; log_error() { :; }; notify() { :; }
            is_online() { return 0; }
            sleep() { echo "$BASHPID" >"$T1W_DIR/sleep.pid"; exec sleep 30; }
            watch_loop >/dev/null 2>&1
            echo "NOT-STOPPED" >>"$T1W_DIR/err"
        ) & T1W_LOOP=$!
        for ((i = 0; i < 100; i++)); do [[ -s "$T1W_DIR/sleep.pid" ]] && break; command sleep 0.05; done
        T1W_SP=$(cat "$T1W_DIR/sleep.pid" 2>/dev/null)
        kill -TERM "$T1W_LOOP" 2>/dev/null
        for ((i = 0; i < 100; i++)); do kill -0 "$T1W_LOOP" 2>/dev/null || break; command sleep 0.05; done
        if kill -0 "$T1W_LOOP" 2>/dev/null || [[ -s "$T1W_DIR/err" ]]; then printf 'running '; else printf 'stopped '; fi
        for ((i = 0; i < 100; i++)); do kill -0 "$T1W_SP" 2>/dev/null || break; command sleep 0.05; done
        if [[ -n "$T1W_SP" ]] && ! kill -0 "$T1W_SP" 2>/dev/null; then echo "sleep-gone"; else echo "sleep-alive"; fi
        kill "$T1W_LOOP" "$T1W_SP" 2>/dev/null   # cleanup if the test failed
        rm -rf "$T1W_DIR"
    ))"

# --- B2 daemon controls: USR1 snapshot, HUP reload, single instance (flock) ---------

# _t1w_sig "SEQUENCE" SIGNAL AT → the loop sends itself SIGNAL just before check number AT
# (0-based), then runs until the script is used up (TERM). Prints
# "<snapshot state> <checks> <fails> <pid-ok> <checks-after> <rows>".
_t1w_sig() {
    (
        _t1w_setup
        read -r -a T1W_SEQ <<<"$1"
        T1W_I=0 T1W_T=1000 T1W_SIG=$2 T1W_SIG_AT=$3
        _t1w_mocks
        ( watch_loop >/dev/null 2>&1; echo "NOT-STOPPED" >>"$T1W_DIR/err" )
        snap=$(cat "$T1W_DIR/snap" 2>/dev/null)
        pid_ok=no
        [[ -s "$T1W_DIR/snap.pid" && "$(kv_get pid <<<"$snap")" == "$(cat "$T1W_DIR/snap.pid")" ]] && pid_ok=yes
        [[ -s "$T1W_DIR/err" ]] && echo "loop-did-not-stop"
        [[ -e "$WATCH_STATUS_FILE" ]] && echo "status-file-left"
        echo "$(kv_get state <<<"$snap") $(kv_get checks <<<"$snap") $(kv_get fails <<<"$snap") $pid_ok $(tail -n +2 "$OUTAGE_CSV" | cut -d, -f1-3 | paste -sd'|' -)"
        rm -rf "$T1W_DIR"
    )
}

# Before check #5 (index 4) the watcher is DOWN (3 failures in a row, 4 checks done).
# USR1 must write that snapshot, the loop must go on (check #5 still runs, it fails
# too) and the later TERM saves the open outage exactly once: 1010 → 1050.
assert_eq "watcher: USR1 snapshot (state DOWN, 4 checks, 3 fails), loop continues, outage saved once" \
    "DOWN 4 3 yes 1010,1050,40" "$(_t1w_sig "1 0 0 0 0" USR1 4)"
assert_eq "watcher: USR1 before any failure → state UP, nothing recorded" \
    "UP 2 0 yes " "$(_t1w_sig "1 1 1" USR1 2)"

# HUP: the reload function runs and the new threshold is used. With threshold 3 the
# sequence "1 0 0 1" is no outage; HUP before check #2 lowers it to 2 → one outage.
assert_eq "watcher: without HUP threshold 3 → no outage"          "   no " "$(_t1w_sig "1 0 0 1" NONE 99)"
assert_eq "watcher: HUP reloads config, new threshold 2 applies"  "   no 1010,1030,20" "$(T1W_NEW_THR=2 _t1w_sig "1 0 0 1" HUP 1)"
assert_eq "watcher: HUP with a bad threshold keeps the old one"   "   no " "$(T1W_NEW_THR=abc _t1w_sig "1 0 0 1" HUP 1)"

# Single instance: another process holds the lock → second watcher exits 1 and
# leaves the PID file alone. Needs flock (util-linux; may be missing in Git Bash).
if command -v flock >/dev/null 2>&1; then
    assert_eq "watcher: second instance (lock held) exits 1 and keeps the PID file" "exit=1 pidfile-empty" "$(
        (
            _t1w_setup
            _t1w_mocks
            exec 8>"$WATCH_LOCK_FILE"; flock -n 8      # "the first watcher"
            ( watch_loop >/dev/null 2>&1 ); rc=$?
            [[ -s "$WATCH_PID_FILE" ]] && pf=pidfile-written || pf=pidfile-empty
            echo "exit=$rc $pf"
            rm -rf "$T1W_DIR"
        ))"
    assert_eq "watcher: watch_running sees the held lock, and a free lock" "held free" "$(
        (
            _t1w_setup
            ( exec 8>"$WATCH_LOCK_FILE"; flock -n 8; watch_running && printf 'held ' ) || printf 'not-held '
            watch_running && echo "held" || echo "free"
            rm -rf "$T1W_DIR"
        ))"
else
    echo "  (skipped: flock not installed here, single-instance tests need util-linux flock)"
fi
