#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : Internet Connection Monitoring
#  modules/01-connectivity/connectivity.sh
#
#  • Checks whether the internet is reachable (multi-target ping)
#  • Displays status: CONNECTED / LIMITED / DISCONNECTED
#  • Detects failures (packet loss, DNS failure, captive portal / HTTP failure)
#  • Measures latency, jitter and packet loss and computes a quality score
#
#  Usage (standalone):  bash connectivity.sh [--kv | --quick | --help]
#  Exit code (show and --kv modes): 0 = CONNECTED, 1 = LIMITED, 2 = DISCONNECTED
#  Exit code (--quick): 0 = online, 1 = offline
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

# -----------------------------------------------------------------------------
# parse_ping_output  (reads `ping` output on stdin)
#   prints: "<sent> <received> <loss%> <min> <avg> <max> <mdev>"
#   Pure text parser → unit-tested in tests/test_connectivity.sh
# -----------------------------------------------------------------------------
parse_ping_output() {
    awk '
        /packets transmitted/ {
            for (i=1; i<=NF; i++) {
                if ($(i+1) ~ /^packets?$/ && $(i+2) ~ /^transmitted/) sent=$i
                if ($(i+1) ~ /^received/) recv=$i
                if ($(i+1) == "packet" && $(i+2) ~ /^loss/) { loss=$i; sub(/%/,"",loss) }
            }
        }
        /min\/avg\/max/ {
            split($0, a, "=")
            gsub(/ ms/, "", a[2]); gsub(/ /, "", a[2])
            split(a[2], r, "/")
            mn=r[1]; av=r[2]; mx=r[3]; md=r[4]
        }
        END {
            if (sent == "") sent=0
            if (recv == "") recv=0
            if (loss == "") loss=100
            if (av == "") { mn=av=mx=md="-" }
            printf "%s %s %s %s %s %s %s\n", sent, recv, loss, mn, av, mx, md
        }'
}

# median_of  (numbers on stdin, one or more per line) -> median with 1 decimal, "-" if none
#   Odd count: the middle value.  Even count (incl. 2 targets): mean of the two middle values.
#   Why: one far-away anycast node (e.g. 193 ms) must not drag the score down like a mean does.
median_of() {
    awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+(\.[0-9]+)?$/) a[n++] = $i + 0 }
        END {
            if (!n) { print "-"; exit }
            for (i = 1; i < n; i++) { v = a[i]; j = i - 1; while (j >= 0 && a[j] > v) { a[j+1] = a[j]; j-- } a[j+1] = v }
            m = (n % 2) ? a[(n-1)/2] : (a[n/2-1] + a[n/2]) / 2
            printf "%.1f\n", m
        }'
}

# status_exit_code STATUS -> 0 CONNECTED, 1 LIMITED, 2 anything else (DISCONNECTED)
status_exit_code() {
    case "$1" in CONNECTED) return 0 ;; LIMITED) return 1 ;; *) return 2 ;; esac
}

# ping_target HOST → parsed stats line (see parse_ping_output)
ping_target() {
    local host="$1"
    LC_ALL=C ping -n -c "$PING_COUNT" -W "$PING_TIMEOUT" -i 0.3 "$host" 2>/dev/null \
        | parse_ping_output
}

# quality_score AVG_MS LOSS_PCT JITTER_MS → 0..100
quality_score() {
    awk -v lat="${1:-0}" -v loss="${2:-100}" -v jit="${3:-0}" 'BEGIN{
        if (lat == "-" || loss >= 100) { print 0; exit }
        s = 100
        if (lat > 20) { p = (lat - 20) / 4; if (p > 40) p = 40; s -= p }
        p = jit * 1.0;   if (p > 20) p = 20; s -= p
        p = loss * 4;    if (p > 40) p = 40; s -= p
        if (s < 0) s = 0
        printf "%d\n", s + 0.5
    }'
}

# score_grade SCORE → A+ / A / B / C / D / F
score_grade() {
    local s="${1:-0}"
    if   ((s >= 95)); then echo "A+"
    elif ((s >= 85)); then echo "A"
    elif ((s >= 70)); then echo "B"
    elif ((s >= 55)); then echo "C"
    elif ((s >= 40)); then echo "D"
    else echo "F"; fi
}

# dns_check HOST → prints resolved IP, returns 0 on success
dns_check() {
    local host="${1:-$DNS_TEST_HOST}" ip=""
    if has_cmd getent; then
        ip=$(getent ahosts "$host" 2>/dev/null | awk 'NR==1{print $1}')
    elif has_cmd nslookup; then
        ip=$(nslookup "$host" 2>/dev/null | awk '/^Address: /{print $2; exit}')
    fi
    [[ -n "$ip" ]] && { printf '%s' "$ip"; return 0; }
    return 1
}

# http_check URL → prints HTTP code, returns 0 if 2xx/3xx
#   (a generate_204 URL must return exactly 204; 200/302 there = captive portal)
http_check() {
    local url="${1:-$HTTP_TEST_URL}" code
    has_cmd curl || return 2
    code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$url" 2>/dev/null)
    printf '%s' "${code:-000}"
    [[ "$url" == *generate_204* ]] && { [[ "$code" == 204 ]]; return; }
    [[ "$code" =~ ^[23] ]]
}

# TCP fallback targets (host:port) — used when ICMP (ping) is blocked
TCP_PROBE_TARGETS="${TCP_PROBE_TARGETS:-1.1.1.1:443 8.8.8.8:443}"
TCP_PROBE_TIMEOUT="${TCP_PROBE_TIMEOUT:-2}"

# tcp_probe HOST PORT → prints TCP connect time in ms, returns 0 if the port opened
#   Uses bash's /dev/tcp pseudo-device: opening it performs a real TCP handshake.
#   The clock is read inside the child shell, right around the connect, so the
#   time to start `timeout`/`bash` is not counted.
#   Returns 2 (no crash) when `timeout` is missing, 1 when the connection fails.
tcp_probe() {
    local host="$1" port="${2:-443}" us
    has_cmd timeout || return 2
    [[ -n "$host" && "$port" =~ ^[0-9]+$ ]] || return 1
    # Host/port are passed as positional args ($1 $2), never pasted into the code.
    # shellcheck disable=SC2016
    us=$(timeout "$TCP_PROBE_TIMEOUT" bash -c '
        now() { if [[ -n "${EPOCHREALTIME:-}" ]]; then echo "${EPOCHREALTIME/[.,]/}"; else date +%s%6N; fi; }
        t0=$(now)
        exec 3<>"/dev/tcp/$1/$2" || exit 1
        t1=$(now)
        exec 3>&-
        echo $((t1 - t0))' _ "$host" "$port" 2>/dev/null) || return 1
    if [[ "$us" =~ ^[0-9]+$ ]]; then
        printf '%d.%d' $((us / 1000)) $((us % 1000 / 100))
    else
        printf '%s' "-"   # connected, but this system's clock gave no microseconds
    fi
    return 0
}

# tcp_reach → tries every TCP_PROBE_TARGETS entry in order
#   prints "<ms> <host:port>" for the first that opens; returns 0 / 1 (2 = no timeout cmd)
tcp_reach() {
    local hp ms
    has_cmd timeout || return 2
    for hp in $TCP_PROBE_TARGETS; do
        if ms=$(tcp_probe "${hp%:*}" "${hp##*:}"); then
            printf '%s %s' "$ms" "$hp"; return 0
        fi
    done
    return 1
}

# conn_quick → single fast probe, prints latency in ms (empty if offline)
#   ICMP first; if every ping fails, falls back to a TCP 443 connect (ICMP may be blocked)
conn_quick() {
    local t out r
    for t in $PING_TARGETS; do
        out=$(LC_ALL=C ping -n -c 1 -W 1 "$t" 2>/dev/null | awk -F'time=' '/time=/{split($2,a," "); print a[1]; exit}')
        [[ -n "$out" ]] && { printf '%s' "$out"; return 0; }
    done
    if r=$(tcp_reach); then
        [[ "${r%% *}" =~ ^[0-9.]+$ ]] && printf '%s' "${r%% *}" || printf '0.0'   # keep output numeric
        return 0
    fi
    return 1
}

# is_online → exit status only (used by the watcher & doctor)
is_online() { conn_quick >/dev/null; }

# ping_all → pings every PING_TARGETS host at the same time (background jobs),
#   then prints one parsed stats line per target, in PING_TARGETS order.
ping_all() {
    (   # subshell: the EXIT trap below stays local and cannot clobber a caller's trap
    local t i=0 tmp line
    trap 'rm -rf -- "$tmp"' EXIT
    local -a pids=()
    if ! tmp=$(mktemp -d "${TMPDIR:-/tmp}/wgp-ping.XXXXXX" 2>/dev/null); then
        for t in $PING_TARGETS; do ping_target "$t"; done   # fallback: sequential
        return 0
    fi
    for t in $PING_TARGETS; do
        ((i++))
        ping_target "$t" >"$tmp/$i" &
        pids+=("$!")
    done
    # wait only for OUR jobs (a caller may have other background jobs running)
    ((${#pids[@]})) && wait "${pids[@]}"
    for ((i = 1; i <= ${#pids[@]}; i++)); do
        line=$(<"$tmp/$i")
        printf '%s\n' "${line:-0 0 100 - - - -}"
    done
    )
}

# -----------------------------------------------------------------------------
# connectivity_kv → full check as key=value lines (machine readable)
# -----------------------------------------------------------------------------
connectivity_kv() {
    local t line sent recv loss mn av mx md
    local ok_targets=0 total=0 sum_lat=0 sum_loss=0 sum_jit=0 n_lat=0
    local lat_list="" jit_list="" best_lat="-" best_target="-"
    local -a targets results
    read -r -a targets <<<"$PING_TARGETS"
    mapfile -t results < <(ping_all)
    for t in "${targets[@]}"; do
        line="${results[total]}"
        ((total++))
        read -r sent recv loss mn av mx md <<<"$line"
        echo "target.$total=$t $sent $recv $loss $mn $av $mx $md"
        ((recv > 0)) && ((ok_targets++))
        sum_loss=$(awk -v a="$sum_loss" -v b="$loss" 'BEGIN{print a+b}')
        if [[ "$av" != "-" ]]; then
            sum_lat=$(awk -v a="$sum_lat" -v b="$av" 'BEGIN{print a+b}')
            sum_jit=$(awk -v a="$sum_jit" -v b="$md" 'BEGIN{print a+b}')
            lat_list+="$av"$'\n'
            [[ "$md" != "-" ]] && jit_list+="$md"$'\n'
            if [[ "$best_lat" == "-" ]] || awk -v a="$av" -v b="$best_lat" 'BEGIN{exit !(a<b)}'; then
                best_lat="$av"; best_target="$t"
            fi
            ((n_lat++))
        fi
    done

    # latency/jitter used for the score = MEDIAN of the responding targets
    # (robust against one far anycast node); the plain mean is kept as latency_avg_ms.
    local avg_lat="-" avg_jit="-" avg_loss mean_lat="-"
    avg_loss=$(awk -v s="$sum_loss" -v n="$total" 'BEGIN{printf "%.1f", (n?s/n:100)}')
    if ((n_lat > 0)); then
        mean_lat=$(awk -v s="$sum_lat" -v n="$n_lat" 'BEGIN{printf "%.1f", s/n}')
        avg_lat=$(median_of <<<"$lat_list")
        avg_jit=$(median_of <<<"$jit_list")
        best_lat=$(awk -v b="$best_lat" 'BEGIN{printf "%.1f", b}')
    fi

    # ICMP vs TCP: if no ping answered, try a TCP connect (ICMP may just be blocked)
    local icmp_ok=0 tcp_ok="-" tcp_ms="-" tcp_target="-" r
    ((ok_targets > 0)) && icmp_ok=1
    if ((icmp_ok == 0)); then
        if r=$(tcp_reach); then
            tcp_ok=1; tcp_ms="${r%% *}"; tcp_target="${r#* }"
        elif has_cmd timeout; then
            tcp_ok=0
        fi
    fi
    local icmp_blocked=0
    ((icmp_ok == 0)) && [[ "$tcp_ok" == 1 ]] && icmp_blocked=1
    if ((icmp_blocked)) && [[ "$avg_lat" == "-" ]]; then
        avg_lat="$tcp_ms"; mean_lat="$tcp_ms"; best_lat="$tcp_ms"; best_target="$tcp_target"
    fi

    local dns_ip dns_ok=0 http_code http_ok=0
    dns_ip=$(dns_check) && dns_ok=1
    http_code=$(http_check) && http_ok=1
    local captive_portal=0
    ((http_ok == 0)) && [[ "$http_code" =~ ^[23] ]] && captive_portal=1

    local status
    if ((ok_targets == 0 && icmp_blocked == 0)); then status="DISCONNECTED"
    elif ((dns_ok == 0 || http_ok == 0)); then status="LIMITED"
    else status="CONNECTED"; fi

    local score=0
    if ((icmp_blocked)); then
        # ping loss is meaningless when ICMP is filtered: score on TCP connect time only
        [[ "$avg_lat" != "-" ]] && score=$(quality_score "$avg_lat" 0 0)
    else
        [[ "$avg_lat" != "-" ]] && score=$(quality_score "$avg_lat" "$avg_loss" "$avg_jit")
    fi
    [[ "$status" == "LIMITED" ]] && score=$((score / 2))

    echo "status=$status"
    echo "targets_ok=$ok_targets/$total"
    echo "latency_ms=$avg_lat"          # median of the responding targets
    echo "latency_avg_ms=$mean_lat"      # plain mean (transparency)
    echo "latency_best_ms=$best_lat"
    echo "best_target=$best_target"
    ((icmp_blocked)) && { avg_loss="-"; avg_jit="-"; }   # ping stats are meaningless when ICMP is filtered
    echo "jitter_ms=$avg_jit"
    echo "loss_pct=$avg_loss"
    echo "dns_ok=$dns_ok"
    echo "dns_ip=${dns_ip:--}"
    echo "http_ok=$http_ok"
    echo "http_code=${http_code:-000}"
    echo "captive_portal=$captive_portal"
    echo "icmp_ok=$icmp_ok"
    echo "tcp_ok=$tcp_ok"
    echo "tcp_target=$tcp_target"
    echo "tcp_ms=$tcp_ms"
    echo "score=$score"
    echo "grade=$(score_grade "$score")"

    log_info connectivity "status=$status latency=${avg_lat}ms loss=${avg_loss}% score=$score"
    ((icmp_blocked)) && log_warn connectivity "ICMP appears blocked; reachability confirmed over TCP ($tcp_target, ${tcp_ms}ms)"
    [[ "$status" == "DISCONNECTED" ]] && log_error connectivity "Internet connection FAILURE detected"
    [[ "$status" == "LIMITED" ]] && log_warn connectivity "Limited connectivity (dns_ok=$dns_ok http=$http_code)"
    return 0
}

# kv_get KEY <<< "$kv_output"
kv_get() { awk -F= -v k="$1" '$1==k{sub(/^[^=]*=/,""); print; exit}'; }

# -----------------------------------------------------------------------------
# connectivity_show → pretty, colored, human-readable report
# -----------------------------------------------------------------------------
connectivity_show() {
    local kv
    kv=$(connectivity_kv)
    local status lat jit loss score grade
    status=$(kv_get status <<<"$kv"); lat=$(kv_get latency_ms <<<"$kv")
    jit=$(kv_get jitter_ms <<<"$kv"); loss=$(kv_get loss_pct <<<"$kv")
    score=$(kv_get score <<<"$kv");   grade=$(kv_get grade <<<"$kv")

    section "Internet Connection Check  •  $(now_ts)"
    case "$status" in
        CONNECTED)    printf '  Status: %s\n' "$(badge_ok '● CONNECTED')" ;;
        LIMITED)      printf '  Status: %s\n' "$(badge_warn '◐ LIMITED')" ;;
        *)            printf '  Status: %s\n' "$(badge_bad '○ DISCONNECTED')" ;;
    esac

    printf '\n  %s%-16s %6s %6s %8s %9s %9s%s\n' "$C_BOLD" "TARGET" "SENT" "RECV" "LOSS" "AVG(ms)" "JITTER" "$C_RESET"
    local line host sent recv l mn av mx md col
    while IFS= read -r line; do
        read -r host sent recv l mn av mx md <<<"${line#*=}"
        if ((recv == 0)); then col="$C_RED"
        elif awk -v a="$av" -v w="$LATENCY_WARN_MS" 'BEGIN{exit !(a>w)}'; then col="$C_YELLOW"
        else col="$C_GREEN"; fi
        printf '  %s%-16s%s %6s %6s %7s%% %9s %9s\n' "$col" "$host" "$C_RESET" "$sent" "$recv" "$l" "$av" "$md"
    done < <(grep '^target\.' <<<"$kv")

    echo
    local best_host best_ms
    best_host=$(kv_get best_target <<<"$kv"); best_ms=$(kv_get latency_best_ms <<<"$kv")
    kv "Latency"      "${lat} ms (median of targets)"
    [[ "$best_host" != "-" && -n "$best_host" ]] && kv "Best target" "$best_host (${best_ms} ms)"
    kv "Jitter"       "${jit} ms (median)"
    kv "Packet loss"  "${loss} %"
    if [[ "$(kv_get icmp_ok <<<"$kv")" == 0 && "$(kv_get tcp_ok <<<"$kv")" == 1 ]]; then
        local tcp_target
        tcp_target=$(kv_get tcp_target <<<"$kv")
        kv "ICMP" "${C_YELLOW}blocked${C_RESET} — reachability confirmed over TCP ${tcp_target##*:} ($tcp_target)"
    fi
    if [[ "$(kv_get dns_ok <<<"$kv")" == 1 ]]; then
        kv "DNS"  "${C_GREEN}OK${C_RESET}  ($DNS_TEST_HOST → $(kv_get dns_ip <<<"$kv"))"
    else
        kv "DNS"  "${C_RED}FAILED${C_RESET}  (cannot resolve $DNS_TEST_HOST)"
    fi
    if [[ "$(kv_get http_ok <<<"$kv")" == 1 ]]; then
        kv "HTTP" "${C_GREEN}OK${C_RESET}  (code $(kv_get http_code <<<"$kv"))"
    elif [[ "$(kv_get captive_portal <<<"$kv")" == 1 ]]; then
        kv "HTTP" "${C_RED}FAILED${C_RESET}  (code $(kv_get http_code <<<"$kv") — captive portal: log in via a browser)"
    else
        kv "HTTP" "${C_RED}FAILED${C_RESET}  (code $(kv_get http_code <<<"$kv") — captive portal or blocked?)"
    fi
    printf '  %s%-18s%s %s  %sGrade %s%s\n' "$C_GRAY" "Quality score" "$C_RESET" \
        "$(score_bar "$score" 25)" "$C_BOLD" "$grade" "$C_RESET"

    if [[ "$status" == "DISCONNECTED" ]]; then
        echo; msg_err "Internet connection failure detected. Try: wifiguard --doctor"
    fi
    status_exit_code "$status"   # return code: 0 CONNECTED, 1 LIMITED, 2 DISCONNECTED
}

# -----------------------------------------------------------------------------
if wgp_is_main; then
    case "${1:-}" in
        --kv)    # connectivity_kv itself always returns 0 (it is used inside $(...) by other
                 # modules); the process exit code is derived here from its status= line.
                 out=$(connectivity_kv); printf '%s\n' "$out"
                 status_exit_code "$(kv_get status <<<"$out")"; exit $? ;;
        --quick) if lat=$(conn_quick); then msg_ok "Online (${lat} ms)"; else msg_err "Offline"; exit 1; fi ;;
        -h|--help) sed -n '2,/^# ====/p' "$0" ;;
        *)       require_cmds ping awk || exit 1; connectivity_show; exit $? ;;
    esac
fi
