#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : ★ DNS Benchmark
#  Times DNS resolvers with dig, ranks them and recommends the fastest one.
#  Usage:  bash dns_benchmark.sh
# WGP-FEATURE: --dnsbench | DNS benchmark (find the fastest resolver)
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

DNS_BENCH_SERVERS="${DNS_BENCH_SERVERS:-system 1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222}"
DNS_BENCH_DOMAINS="${DNS_BENCH_DOMAINS:-google.com github.com wikipedia.org aast.edu}"

# parse_dig_time (stdin: dig output) → milliseconds; empty unless the answer is NOERROR
parse_dig_time() {
    awk '/status: NOERROR/ {ok=1} /Query time:/ {t=$4} END { if (ok && t != "") print t }'
}

# rank_dns (stdin "server avg_ms answered total") → fewest failures first, then fastest
rank_dns() {
    awk '{ print $4 - $3, ($2 == "-" ? 999999 : $2), $0 }' | sort -k1,1n -k2,2n | cut -d' ' -f3-
}

# bench_server SERVER → "server avg_ms answered total"
bench_server() {
    local server="$1" d ms sum=0 ok=0 total=0 avg="-"
    local -a at=()
    [[ "$server" != system ]] && at=("@$server")
    for d in $DNS_BENCH_DOMAINS; do
        ((total++))
        ms=$(dig "${at[@]}" "$d" +tries=1 +time=2 2>/dev/null | parse_dig_time)
        [[ -n "$ms" ]] && { ((ok++)); sum=$((sum + ms)); }
    done
    ((ok > 0)) && avg=$((sum / ok))
    echo "$server $avg $ok $total"
}

dns_benchmark_show() {
    if ! has_cmd dig; then msg_warn "dig is needed: sudo apt install dnsutils"; return 1; fi
    section "DNS Benchmark  •  $(now_ts)"
    local s results="" server avg ok total best=""
    for s in $DNS_BENCH_SERVERS; do
        msg_info "Testing $s …"
        results+="$(bench_server "$s")"$'\n'
    done
    printf '\n  %s%-18s %9s %10s%s\n' "$C_BOLD" RESOLVER "AVG(ms)" ANSWERED "$C_RESET"
    while read -r server avg ok total; do
        [[ -z "$server" ]] && continue
        printf '  %-18s %9s %10s\n' "$server" "$avg" "$ok/$total"
        [[ -z "$best" && "$ok" -gt 0 ]] && best="$server ($avg ms)"
    done < <(printf '%s' "$results" | rank_dns)
    echo
    if [[ -n "$best" ]]; then
        msg_ok "Fastest reliable resolver: $best"
        log_info dnsbench "best=$best"
    else
        msg_err "No resolver answered. Run: wifiguard --doctor"
        log_error dnsbench "no resolver answered"
    fi
}

if wgp_is_main; then dns_benchmark_show; fi
