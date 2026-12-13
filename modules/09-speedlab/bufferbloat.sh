#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — SPEED LAB : Bufferbloat & "What can I do on this line?"
#  modules/09-speedlab/bufferbloat.sh
#
#  • Phase 1 (idle)   : 10 pings at 0.2 s  → baseline latency + jitter
#  • Phase 2 (loaded) : saturate the line with a curl download (optionally an
#                       upload too) and ping 15 more times while it runs
#  • Grades the latency increase A+ … F (DSLReports style) and explains it
#  • Tells you what the line is good for: browsing, calls, gaming, 4K …
#
#  Downloads ~10 MB per loop iteration from $SPEEDTEST_URL.
#  Usage (standalone):  bash bufferbloat.sh [--kv | --up | --help]
# =============================================================================
# shellcheck source=../01-connectivity/connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/../01-connectivity/connectivity.sh"

BLOAT_IDLE_COUNT=10
BLOAT_LOAD_COUNT=15
BLOAT_INTERVAL=0.2
BLOAT_WITH_UP="${BLOAT_WITH_UP:-0}"      # 1 = also saturate the uplink

# Results of the last bloat_measure (globals, read by bloat_show / bloat_kv)
BLOAT_HOST="" BLOAT_IDLE_MS="" BLOAT_IDLE_JIT="" BLOAT_LOADED_MS="" BLOAT_LOADED_JIT=""
BLOAT_LOSS="0" BLOAT_LOADED_LOSS="0" BLOAT_DOWN_MBPS="0" BLOAT_UP_MBPS="0"
BLOAT_DELTA="0" BLOAT_GRADE="?"
BLOAT_TMP="" BLOAT_PIDS=()

# -----------------------------------------------------------------------------
# bloat_grade IDLE_MS LOADED_MS → A+ / A / B / C / D / F  (or ? if unknown)
#   Pure. Graded by latency *increase* under load.
# -----------------------------------------------------------------------------
bloat_grade() {
    awk -v i="${1:-}" -v l="${2:-}" 'BEGIN{
        if (i !~ /^[0-9]+(\.[0-9]+)?$/ || l !~ /^[0-9]+(\.[0-9]+)?$/) { print "?"; exit }
        d = l - i; if (d < 0) d = 0
        if      (d < 5)   g = "A+"
        else if (d < 30)  g = "A"
        else if (d < 60)  g = "B"
        else if (d < 200) g = "C"
        else if (d < 400) g = "D"
        else              g = "F"
        print g
    }'
}

# bloat_delta IDLE_MS LOADED_MS → increase in ms (never negative)
bloat_delta() {
    awk -v i="${1:-0}" -v l="${2:-0}" 'BEGIN{ d = l - i; if (d < 0) d = 0; printf "%.0f\n", d }'
}

# -----------------------------------------------------------------------------
# use_verdict DOWN_MBPS LAT_MS JITTER_MS LOSS_PCT
#   Pure. Prints "activity|OK/MAYBE/NO|reason", one line per activity.
# -----------------------------------------------------------------------------
use_verdict() {
    awk -v d="${1:-0}" -v lat="${2:-0}" -v jit="${3:-0}" -v loss="${4:-0}" '
    function row(n, s, w) { printf "%s|%s|%s\n", n, s, w }
    BEGIN {
        d += 0; lat += 0; jit += 0; loss += 0

        # Web browsing: >= 1 Mbps
        if (d >= 1)        row("Web browsing", "OK", sprintf("%.1f Mbps is plenty", d))
        else if (d >= 0.5) row("Web browsing", "MAYBE", sprintf("only %.1f Mbps, pages will load slowly", d))
        else               row("Web browsing", "NO", sprintf("only %.1f Mbps", d))

        # Video calls: >= 3 Mbps, latency < 150, jitter < 30, loss < 3
        if (d >= 3 && lat < 150 && jit < 30 && loss < 3) {
            row("Video calls (Zoom/Meet)", "OK", "stable enough for HD calls")
        } else {
            if      (d < 3)    w = sprintf("only %.1f Mbps (needs 3)", d)
            else if (lat >= 150) w = sprintf("latency %.0f ms (needs < 150)", lat)
            else if (jit >= 30)  w = sprintf("jitter %.0f ms (needs < 30)", jit)
            else               w = sprintf("%.1f%% packet loss (needs < 3)", loss)
            if (d < 1.5 || lat >= 250 || jit >= 50 || loss >= 5) row("Video calls (Zoom/Meet)", "NO", w)
            else row("Video calls (Zoom/Meet)", "MAYBE", w)
        }

        # Online gaming: latency < 80, jitter < 20, loss < 1 (MAYBE up to 120 ms)
        if (lat < 80 && jit < 20 && loss < 1) {
            row("Online gaming", "OK", sprintf("%.0f ms latency, low jitter", lat))
        } else {
            if      (lat >= 80) w = sprintf("latency %.0f ms (needs < 80)", lat)
            else if (jit >= 20) w = sprintf("jitter %.0f ms (needs < 20)", jit)
            else                w = sprintf("%.1f%% packet loss (needs < 1)", loss)
            if (lat <= 120 && jit < 40 && loss < 3) row("Online gaming", "MAYBE", w)
            else row("Online gaming", "NO", w)
        }

        # HD streaming: 5 Mbps
        if (d >= 5)      row("HD streaming (5 Mbps)", "OK", sprintf("%.1f Mbps available", d))
        else if (d >= 3) row("HD streaming (5 Mbps)", "MAYBE", sprintf("%.1f Mbps, may buffer", d))
        else             row("HD streaming (5 Mbps)", "NO", sprintf("only %.1f Mbps", d))

        # 4K streaming: 25 Mbps
        if (d >= 25)      row("4K streaming (25 Mbps)", "OK", sprintf("%.1f Mbps available", d))
        else if (d >= 15) row("4K streaming (25 Mbps)", "MAYBE", sprintf("%.1f Mbps, may drop quality", d))
        else              row("4K streaming (25 Mbps)", "NO", sprintf("only %.1f Mbps (needs 25)", d))

        # Large downloads
        if (d >= 20)     row("Large downloads", "OK", sprintf("%.1f Mbps, a 1 GB file in ~%d min", d, 1000 * 8 / d / 60 + 0.5))
        else if (d >= 5) row("Large downloads", "MAYBE", sprintf("%.1f Mbps, big files take a while", d))
        else             row("Large downloads", "NO", sprintf("only %.1f Mbps", d))
    }'
}

# bloat_explain GRADE DELTA_MS → plain-language explanation (pure)
bloat_explain() {
    local g="${1:-?}" d="${2:-0}"
    case "$g" in
        "A+"|A) echo "Your latency barely moves under load (+${d} ms). Calls and games stay smooth even while someone downloads." ;;
        B)      echo "Your latency rises ${d} ms when the line is busy. You may notice slight lag in calls or games during big downloads. SQM/QoS on the router would fix it." ;;
        C)      echo "Your latency rises ${d} ms when the line is busy — video calls will stutter while someone downloads. Enable SQM/QoS on the router." ;;
        D|F)    echo "Your latency rises ${d} ms when the line is busy — calls will freeze and games will lag whenever anyone downloads or uploads. Enable SQM/QoS (fq_codel / CAKE) on the router and cap it at ~90% of your line speed." ;;
        *)      echo "Not enough data to judge bufferbloat." ;;
    esac
}

# -----------------------------------------------------------------------------
# Measurement helpers
# -----------------------------------------------------------------------------
_bloat_ping() {   # _bloat_ping HOST COUNT → parse_ping_output line
    LC_ALL=C ping -n -c "$2" -i "$BLOAT_INTERVAL" -W 2 "$1" 2>/dev/null | parse_ping_output
}

# _bloat_progress LABEL PID EXPECTED_SECS — live progress line until PID exits
_bloat_progress() {
    local label="$1" pid="$2" expect="$3" t0 now pct
    if [[ ! -t 1 ]]; then wait "$pid" 2>/dev/null; return 0; fi
    t0="$EPOCHREALTIME"
    while kill -0 "$pid" 2>/dev/null; do
        now="$EPOCHREALTIME"
        pct=$(awk -v a="$t0" -v b="$now" -v e="$expect" 'BEGIN{ p=(b-a)/e*100; if (p>99) p=99; printf "%d", p }')
        printf '\r  %s%-16s%s %s\e[K' "$C_GRAY" "$label" "$C_RESET" "$(progress_bar "$pct" 26 "$C_CYAN")"
        sleep 0.1
    done
    wait "$pid" 2>/dev/null
    printf '\r  %s%-16s%s %s\e[K\n' "$C_GRAY" "$label" "$C_RESET" "$(progress_bar 100 26 "$C_GREEN")"
}

_bloat_load_down() {   # loop downloads until $1/stop exists
    while [[ ! -e "$1/stop" ]]; do
        curl -s -o "$1/part.down" -m 15 -w '%{speed_download}\n' "$SPEEDTEST_URL" >> "$1/down" 2>/dev/null \
            || sleep 0.3
    done
}

_bloat_load_up() {
    while [[ ! -e "$1/stop" ]]; do
        head -c 2097152 /dev/zero 2>/dev/null \
            | curl -s -o /dev/null -m 15 -w '%{speed_upload}\n' --data-binary @- "$SPEEDTEST_UP_URL" >> "$1/up" 2>/dev/null \
            || sleep 0.3
    done
}

_bloat_cleanup() {   # stop load generators and remove temp files
    local p
    [[ -n "$BLOAT_TMP" ]] && : > "$BLOAT_TMP/stop"
    for p in "${BLOAT_PIDS[@]}"; do
        has_cmd pkill && pkill -P "$p" 2>/dev/null
        kill "$p" 2>/dev/null
        wait "$p" 2>/dev/null
    done
    BLOAT_PIDS=()
    [[ -n "$BLOAT_TMP" ]] && rm -rf "$BLOAT_TMP"
    BLOAT_TMP=""
    return 0
}

# _bloat_mbps FILE_OF_BYTES_PER_SEC → mean Mbps of completed transfers (0 if none)
_bloat_mbps() {
    [[ -s "$1" ]] || { echo 0; return; }
    awk '$1 > 0 { s += $1; n++ } END { if (n) printf "%.2f", s / n * 8 / 1e6; else print 0 }' "$1"
}

# bloat_measure — runs both phases, fills the BLOAT_* globals. Returns 1 on failure.
bloat_measure() {
    if ! has_cmd curl; then msg_warn "curl not found — install it with: sudo apt install curl"; return 1; fi
    if ! has_cmd ping; then msg_warn "ping not found — install it with: sudo apt install iputils-ping"; return 1; fi

    BLOAT_HOST="${PING_TARGETS%% *}"
    BLOAT_TMP="$(mktemp -d)" || return 1
    trap '_bloat_cleanup; trap - INT TERM HUP; return 130' INT TERM HUP
    trap '_bloat_cleanup' EXIT

    local sent recv loss mn avg mx mdev pid t0 elapsed part_bytes

    # ---- Phase 1: idle -------------------------------------------------------
    _bloat_ping "$BLOAT_HOST" "$BLOAT_IDLE_COUNT" > "$BLOAT_TMP/idle" &
    pid=$!
    _bloat_progress "Idle latency" "$pid" 2.4
    read -r sent recv loss mn avg mx mdev < "$BLOAT_TMP/idle"
    if [[ "$avg" == "-" || -z "$avg" ]]; then
        msg_err "No ping replies from $BLOAT_HOST — are you online?"
        _bloat_cleanup; trap - INT TERM HUP EXIT
        return 1
    fi
    BLOAT_IDLE_MS="$avg"; BLOAT_IDLE_JIT="$mdev"; BLOAT_LOSS="$loss"

    # ---- Phase 2: under load ----------------------------------------------------
    _bloat_load_down "$BLOAT_TMP" & BLOAT_PIDS+=("$!")
    ((BLOAT_WITH_UP)) && { _bloat_load_up "$BLOAT_TMP" & BLOAT_PIDS+=("$!"); }
    t0="$EPOCHREALTIME"
    sleep 1   # let the transfer ramp up and fill the queues
    _bloat_ping "$BLOAT_HOST" "$BLOAT_LOAD_COUNT" > "$BLOAT_TMP/loaded" &
    pid=$!
    _bloat_progress "Latency under load" "$pid" 4.5
    elapsed=$(awk -v a="$t0" -v b="$EPOCHREALTIME" 'BEGIN{ printf "%.2f", b - a }')
    read -r sent recv loss mn avg mx mdev < "$BLOAT_TMP/loaded"
    BLOAT_LOADED_LOSS="${loss:-100}"

    # Read throughput before the load is stopped and cleaned up
    BLOAT_DOWN_MBPS=$(_bloat_mbps "$BLOAT_TMP/down")
    if [[ "$BLOAT_DOWN_MBPS" == 0 && -f "$BLOAT_TMP/part.down" ]]; then
        # first 10 MB not finished yet → estimate from the partial file
        part_bytes=$(wc -c < "$BLOAT_TMP/part.down" 2>/dev/null || echo 0)
        BLOAT_DOWN_MBPS=$(awk -v b="$part_bytes" -v t="$elapsed" 'BEGIN{ printf "%.2f", (t > 0) ? b * 8 / 1e6 / t : 0 }')
    fi
    ((BLOAT_WITH_UP)) && BLOAT_UP_MBPS=$(_bloat_mbps "$BLOAT_TMP/up")
    _bloat_cleanup; trap - INT TERM HUP EXIT

    if [[ "$avg" == "-" || -z "$avg" ]]; then
        # every ping lost under load → the line is saturated: worst case
        BLOAT_LOADED_MS=$(awk -v i="$BLOAT_IDLE_MS" 'BEGIN{ printf "%.1f", i + 1000 }')
        BLOAT_LOADED_JIT="-"
    else
        BLOAT_LOADED_MS="$avg"; BLOAT_LOADED_JIT="$mdev"
    fi
    BLOAT_DELTA=$(bloat_delta "$BLOAT_IDLE_MS" "$BLOAT_LOADED_MS")
    BLOAT_GRADE=$(bloat_grade "$BLOAT_IDLE_MS" "$BLOAT_LOADED_MS")
    log_info bufferbloat "grade=$BLOAT_GRADE idle=${BLOAT_IDLE_MS}ms loaded=${BLOAT_LOADED_MS}ms (+${BLOAT_DELTA}ms) down=${BLOAT_DOWN_MBPS}Mbps loss=${BLOAT_LOSS}%"
    return 0
}

# -----------------------------------------------------------------------------
# Rendering
# -----------------------------------------------------------------------------
# _sl_bar VALUE MAX WIDTH COLOR → ████░░░░ proportional bar
_sl_bar() {
    local f
    f=$(awk -v v="${1:-0}" -v m="${2:-1}" -v w="$3" 'BEGIN{
        if (m <= 0) m = 1; f = int(v / m * w + 0.5); if (v > 0 && f < 1) f = 1; if (f > w) f = w; print f }')
    printf '%s' "$4"
    ((f > 0)) && printf '█%.0s' $(seq 1 "$f")
    printf '%s' "$C_GRAY"
    ((f < $3)) && printf '░%.0s' $(seq 1 $(($3 - f)))
    printf '%s' "$C_RESET"
}

_bloat_grade_color() {
    case "$1" in
        "A+"|A) printf '%s' "$C_GREEN" ;;
        B)      printf '%s' "$C_YELLOW" ;;
        C)      printf '%s' "$C_ORANGE" ;;
        *)      printf '%s' "$C_RED" ;;
    esac
}

_bloat_table() {   # _bloat_table DOWN LAT JIT LOSS
    local act st why sym col
    while IFS='|' read -r act st why; do
        case "$st" in
            OK)    sym="✔"; col="$C_GREEN" ;;
            MAYBE) sym="~"; col="$C_YELLOW" ;;
            *)     sym="✘"; col="$C_RED" ;;
        esac
        printf '  %s%s%s %-24s %s%s%s\n' "$col" "$sym" "$C_RESET" "$act" "$C_GRAY" "$why" "$C_RESET"
    done < <(use_verdict "$@")
}

bloat_show() {
    bloat_measure || return 1
    local col max pad
    col=$(_bloat_grade_color "$BLOAT_GRADE")
    max=$(awk -v a="$BLOAT_IDLE_MS" -v b="$BLOAT_LOADED_MS" 'BEGIN{ print (a > b) ? a : b }')

    section "Bufferbloat Test  •  $(now_ts)"
    kv "Target" "$BLOAT_HOST"
    kv "Download" "${C_GREEN}${BLOAT_DOWN_MBPS} Mbps${C_RESET}"
    ((BLOAT_WITH_UP)) && kv "Upload" "${C_CYAN}${BLOAT_UP_MBPS} Mbps${C_RESET}"
    echo
    printf '  %sIdle   %s %s %6s ms%s\n' "$C_GRAY" "$C_RESET" "$(_sl_bar "$BLOAT_IDLE_MS" "$max" 30 "$C_GREEN")" "$BLOAT_IDLE_MS" "$C_RESET"
    printf '  %sLoaded %s %s %6s ms%s  %s+%s ms%s\n' "$C_GRAY" "$C_RESET" "$(_sl_bar "$BLOAT_LOADED_MS" "$max" 30 "$col")" \
        "$BLOAT_LOADED_MS" "$C_RESET" "$col" "$BLOAT_DELTA" "$C_RESET"

    echo
    pad=$(( (6 - ${#BLOAT_GRADE}) / 2 ))
    printf '  %s╭──────╮%s\n' "$col" "$C_RESET"
    printf '  %s│%s%*s%s%*s│%s   %sBufferbloat grade%s\n' "$col" "$C_BOLD" "$pad" "" "$BLOAT_GRADE" $((6 - pad - ${#BLOAT_GRADE})) "" "$C_RESET" "$C_GRAY" "$C_RESET"
    printf '  %s╰──────╯%s\n' "$col" "$C_RESET"
    echo
    printf '  %s\n' "$(bloat_explain "$BLOAT_GRADE" "$BLOAT_DELTA")"

    section "What is this line good for?"
    _bloat_table "$BLOAT_DOWN_MBPS" "$BLOAT_IDLE_MS" "$BLOAT_IDLE_JIT" "$BLOAT_LOSS"
    case "$BLOAT_GRADE" in
        C|D|F)
            printf '\n  %sWhile someone else is downloading:%s\n' "$C_BOLD" "$C_RESET"
            _bloat_table "$BLOAT_DOWN_MBPS" "$BLOAT_LOADED_MS" "${BLOAT_LOADED_JIT/#-/0}" "$BLOAT_LOADED_LOSS" ;;
    esac
    echo
}

bloat_kv() {
    bloat_measure || return 1
    echo "host=$BLOAT_HOST"
    echo "idle_ms=$BLOAT_IDLE_MS"
    echo "idle_jitter_ms=$BLOAT_IDLE_JIT"
    echo "loaded_ms=$BLOAT_LOADED_MS"
    echo "loaded_jitter_ms=$BLOAT_LOADED_JIT"
    echo "delta_ms=$BLOAT_DELTA"
    echo "grade=$BLOAT_GRADE"
    echo "loss_pct=$BLOAT_LOSS"
    echo "download_mbps=$BLOAT_DOWN_MBPS"
    ((BLOAT_WITH_UP)) && echo "upload_mbps=$BLOAT_UP_MBPS"
    local act st why slug
    while IFS='|' read -r act st why; do
        slug=$(printf '%s' "$act" | tr 'A-Z' 'a-z' | sed 's/ *(.*//; s/[^a-z0-9]\{1,\}/_/g')
        echo "use_${slug}=$st"
    done < <(use_verdict "$BLOAT_DOWN_MBPS" "$BLOAT_IDLE_MS" "$BLOAT_IDLE_JIT" "$BLOAT_LOSS")
}

if wgp_is_main; then
    mode=show
    for arg in "$@"; do
        case "$arg" in
            --kv) mode=kv ;;
            --up) BLOAT_WITH_UP=1 ;;
            -h|--help)
                echo "Usage: bash bufferbloat.sh [--kv] [--up]"
                echo "  --kv   machine-readable key=value output"
                echo "  --up   also saturate the uplink during the loaded phase"
                exit 0 ;;
            *) msg_err "Unknown option: $arg"; exit 2 ;;
        esac
    done
    if [[ "$mode" == kv ]]; then bloat_kv; else bloat_show; fi
fi
