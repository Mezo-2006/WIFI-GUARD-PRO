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
http_check() {
    local url="${1:-$HTTP_TEST_URL}" code
    has_cmd curl || return 2
    code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$url" 2>/dev/null)
    printf '%s' "${code:-000}"
    [[ "$code" =~ ^[23] ]]
}

# conn_quick → single fast probe, prints latency in ms (empty if offline)
conn_quick() {
    local t
    for t in $PING_TARGETS; do
        local out
        out=$(LC_ALL=C ping -n -c 1 -W 1 "$t" 2>/dev/null | awk -F'time=' '/time=/{split($2,a," "); print a[1]; exit}')
        [[ -n "$out" ]] && { printf '%s' "$out"; return 0; }
    done
    return 1
}

# is_online → exit status only (used by the watcher & doctor)
is_online() { conn_quick >/dev/null; }

# -----------------------------------------------------------------------------
# connectivity_kv → full check as key=value lines (machine readable)
# -----------------------------------------------------------------------------
connectivity_kv() {
    local t line sent recv loss mn av mx md
    local ok_targets=0 total=0 sum_lat=0 sum_loss=0 sum_jit=0 n_lat=0
    for t in $PING_TARGETS; do
        ((total++))
        line=$(ping_target "$t")
        read -r sent recv loss mn av mx md <<<"$line"
        echo "target.$total=$t $sent $recv $loss $mn $av $mx $md"
        ((recv > 0)) && ((ok_targets++))
        sum_loss=$(awk -v a="$sum_loss" -v b="$loss" 'BEGIN{print a+b}')
        if [[ "$av" != "-" ]]; then
            sum_lat=$(awk -v a="$sum_lat" -v b="$av" 'BEGIN{print a+b}')
            sum_jit=$(awk -v a="$sum_jit" -v b="$md" 'BEGIN{print a+b}')
            ((n_lat++))
        fi
    done

    local avg_lat="-" avg_jit="-" avg_loss
    avg_loss=$(awk -v s="$sum_loss" -v n="$total" 'BEGIN{printf "%.1f", (n?s/n:100)}')
    if ((n_lat > 0)); then
        avg_lat=$(awk -v s="$sum_lat" -v n="$n_lat" 'BEGIN{printf "%.1f", s/n}')
        avg_jit=$(awk -v s="$sum_jit" -v n="$n_lat" 'BEGIN{printf "%.1f", s/n}')
    fi

    local dns_ip dns_ok=0 http_code http_ok=0
    dns_ip=$(dns_check) && dns_ok=1
    http_code=$(http_check) && http_ok=1

    local status
    if ((ok_targets == 0)); then status="DISCONNECTED"
    elif ((dns_ok == 0 || http_ok == 0)); then status="LIMITED"
    else status="CONNECTED"; fi

    local score=0
    [[ "$avg_lat" != "-" ]] && score=$(quality_score "$avg_lat" "$avg_loss" "$avg_jit")
    [[ "$status" == "LIMITED" ]] && score=$((score / 2))

    echo "status=$status"
    echo "targets_ok=$ok_targets/$total"
    echo "latency_ms=$avg_lat"
    echo "jitter_ms=$avg_jit"
    echo "loss_pct=$avg_loss"
    echo "dns_ok=$dns_ok"
    echo "dns_ip=${dns_ip:--}"
    echo "http_ok=$http_ok"
    echo "http_code=${http_code:-000}"
    echo "score=$score"
    echo "grade=$(score_grade "$score")"

    log_info connectivity "status=$status latency=${avg_lat}ms loss=${avg_loss}% score=$score"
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
    kv "Avg latency"  "${lat} ms"
    kv "Avg jitter"   "${jit} ms"
    kv "Packet loss"  "${loss} %"
    if [[ "$(kv_get dns_ok <<<"$kv")" == 1 ]]; then
        kv "DNS"  "${C_GREEN}OK${C_RESET}  ($DNS_TEST_HOST → $(kv_get dns_ip <<<"$kv"))"
    else
        kv "DNS"  "${C_RED}FAILED${C_RESET}  (cannot resolve $DNS_TEST_HOST)"
    fi
    if [[ "$(kv_get http_ok <<<"$kv")" == 1 ]]; then
        kv "HTTP" "${C_GREEN}OK${C_RESET}  (code $(kv_get http_code <<<"$kv"))"
    else
        kv "HTTP" "${C_RED}FAILED${C_RESET}  (code $(kv_get http_code <<<"$kv") — captive portal or blocked?)"
    fi
    printf '  %s%-18s%s %s  %sGrade %s%s\n' "$C_GRAY" "Quality score" "$C_RESET" \
        "$(score_bar "$score" 25)" "$C_BOLD" "$grade" "$C_RESET"

    if [[ "$status" == "DISCONNECTED" ]]; then
        echo; msg_err "Internet connection failure detected. Try: wifiguard --doctor"
    fi
}

# -----------------------------------------------------------------------------
if wgp_is_main; then
    case "${1:-}" in
        --kv)    connectivity_kv ;;
        --quick) if lat=$(conn_quick); then msg_ok "Online (${lat} ms)"; else msg_err "Offline"; exit 1; fi ;;
        -h|--help) sed -n '2,12p' "$0" ;;
        *)       require_cmds ping awk || exit 1; connectivity_show ;;
    esac
fi
