#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — SPEED LAB : DNS Race
#  modules/09-speedlab/dns_race.sh
#
#  • Races your system resolver against Cloudflare, Google, Quad9, OpenDNS and
#    AdGuard (plus anything in $DNS_RACE_SERVERS) over ~6 common domains
#  • Servers are queried in parallel; each one is an animated racing lane
#  • Podium (median ms, failures last) + "switching would be N× faster" verdict
#  • Read-only: never changes DNS settings — it only prints the nmcli command
#
#  Needs `dig` (apt install dnsutils). Without it only the system resolver is
#  timed, via getent.
#  Usage (standalone):  bash dns_race.sh [--kv | --servers "IP IP" | --help]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

DNS_RACE_SERVERS="${DNS_RACE_SERVERS:-}"     # extra resolvers, space-separated
DNS_RACE_DOMAINS=(google.com wikipedia.org github.com amazon.com cloudflare.com bbc.com)

# Results of the last dns_race_run: lines "server|label|median|fails" (ranked)
DNS_RACE_RESULTS=""
DNS_RACE_TMP="" DNS_RACE_PIDS=()

# -----------------------------------------------------------------------------
# Pure helpers (unit-tested in tests/test_speedlab.sh)
# -----------------------------------------------------------------------------
# parse_dig_time  (dig output on stdin) → "Query time" in ms, or empty
#   Empty on timeout / unreachable server / SERVFAIL / REFUSED.
parse_dig_time() {
    awk '
        /status: (SERVFAIL|REFUSED|FORMERR)/ { bad = 1 }
        /^;; Query time:/ { t = $4 }
        END { if (!bad && t != "") print t }'
}

# median  (numbers on stdin, one per line) → median, or empty when no numbers
median() {
    awk '$1 ~ /^-?[0-9]+(\.[0-9]+)?$/ { print $1 }' | sort -n | awk '
        { a[NR] = $1 }
        END {
            if (NR == 0) exit
            v = (NR % 2) ? a[(NR + 1) / 2] : (a[NR / 2] + a[NR / 2 + 1]) / 2
            if (v == int(v)) printf "%d\n", v; else printf "%.1f\n", v
        }'
}

# dns_rank  (stdin: "server median fails") → same lines, best first
#   1) servers with no failures, fastest median first
#   2) servers with some failures (fastest first)
#   3) servers that failed every query (median "-") last
dns_rank() {
    awk '{
        med = $2; f = $3 + 0
        grp = (med == "-") ? 2 : ((f > 0) ? 1 : 0)
        printf "%d %s %d %d %s\n", grp, (med == "-") ? 0 : med, f, NR, $0
    }' | sort -k1,1n -k2,2n -k3,3n -k4,4n | cut -d' ' -f5-
}

# -----------------------------------------------------------------------------
# Querying
# -----------------------------------------------------------------------------
# dns_race_servers → "ip|label" lines (system resolver first, then defaults, then custom)
dns_race_servers() {
    local s seen=" "
    printf '%s\n' "system|System resolver" "1.1.1.1|1.1.1.1 Cloudflare" "8.8.8.8|8.8.8.8 Google" \
        "9.9.9.9|9.9.9.9 Quad9" "208.67.222.222|208.67.222.222 OpenDNS" "94.140.14.14|94.140.14.14 AdGuard"
    seen=" 1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222 94.140.14.14 "
    for s in $DNS_RACE_SERVERS; do
        [[ "$seen" == *" $s "* ]] && continue
        seen+="$s "
        printf '%s|%s\n' "$s" "$s"
    done
}

# dns_query_ms SERVER DOMAIN → ms, or nothing on failure. SERVER may be "system".
dns_query_ms() {
    local server="$1" domain="$2" out s e
    if has_cmd dig; then
        if [[ "$server" == system ]]; then
            out=$(dig +tries=1 +time=2 +stats "$domain" 2>/dev/null)
        else
            out=$(dig +tries=1 +time=2 +stats "@$server" "$domain" 2>/dev/null)
        fi
        parse_dig_time <<< "$out"
    elif [[ "$server" == system ]] && has_cmd getent; then
        s=$(date +%s%N)
        getent hosts "$domain" > /dev/null 2>&1 || return 0
        e=$(date +%s%N)
        echo $(((e - s) / 1000000))
    fi
}

_dns_worker() {   # _dns_worker SERVER OUTFILE — one result line per domain
    local d r
    for d in "${DNS_RACE_DOMAINS[@]}"; do
        r=$(dns_query_ms "$1" "$d")
        echo "${r:--}" >> "$2"
    done
}

_dns_cleanup() {
    local p
    for p in "${DNS_RACE_PIDS[@]}"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    DNS_RACE_PIDS=()
    [[ -n "$DNS_RACE_TMP" ]] && rm -rf "$DNS_RACE_TMP"
    DNS_RACE_TMP=""
    return 0
}

# _dns_lane INDEX LABEL → draws one racing lane from $DNS_RACE_TMP/INDEX
_dns_lane() {
    local f="$DNS_RACE_TMP/$1" total=${#DNS_RACE_DOMAINS[@]} n=0 fails=0 med fill col text
    if [[ -f "$f" ]]; then
        n=$(wc -l < "$f"); n=${n// /}
        fails=$(grep -c '^-$' "$f")
    fi
    fill=$((n * 10 / total))
    if ((n >= total)); then
        med=$(median < "$f")
        if [[ -z "$med" ]]; then col="$C_RED"; text="${C_RED}no answer${C_RESET}"
        else
            col="$C_GREEN"; text="${C_BOLD}${med} ms${C_RESET}"
            ((fails > 0)) && { col="$C_YELLOW"; text+=" ${C_YELLOW}(${fails} failed)${C_RESET}"; }
        fi
    else
        col="$C_CYAN"; text="${C_GRAY}…${C_RESET}"
    fi
    printf '  %-20s %s' "$2" "$col"
    ((fill > 0)) && printf '▓%.0s' $(seq 1 "$fill")
    printf '%s' "$C_GRAY"
    ((fill < 10)) && printf '░%.0s' $(seq 1 $((10 - fill)))
    printf '%s %s\e[K\n' "$C_RESET" "$text"
}

# dns_race_run [animate] — runs the race, fills DNS_RACE_RESULTS (ranked)
dns_race_run() {
    local animate="${1:-1}" i n line ip label ips=() labels=() alive
    [[ -t 1 ]] || animate=0

    if ! has_cmd dig; then
        msg_warn "dig not found — only the system resolver can be timed. Install it with: sudo apt install dnsutils"
        if ! has_cmd getent; then return 1; fi
    fi
    while IFS='|' read -r ip label; do
        # without dig, only the system resolver can be timed
        if ! has_cmd dig && [[ "$ip" != system ]]; then continue; fi
        ips+=("$ip"); labels+=("$label")
    done < <(dns_race_servers)
    n=${#ips[@]}

    DNS_RACE_TMP="$(mktemp -d)" || return 1
    trap '_dns_cleanup; trap - INT TERM; cur_show; return 130' INT TERM
    for i in "${!ips[@]}"; do
        _dns_worker "${ips[$i]}" "$DNS_RACE_TMP/$i" &
        DNS_RACE_PIDS+=("$!")
    done

    if ((animate)); then
        cur_hide
        for i in "${!ips[@]}"; do _dns_lane "$i" "${labels[$i]}"; done
        while :; do
            alive=0
            for i in "${DNS_RACE_PIDS[@]}"; do kill -0 "$i" 2>/dev/null && alive=1; done
            sleep 0.12
            printf '\e[%dA' "$n"
            for i in "${!ips[@]}"; do _dns_lane "$i" "${labels[$i]}"; done
            ((alive)) || break
        done
        cur_show
    else
        wait "${DNS_RACE_PIDS[@]}" 2>/dev/null
    fi

    local raw="" med fails
    for i in "${!ips[@]}"; do
        med=$(median < "$DNS_RACE_TMP/$i" 2>/dev/null)
        fails=$(grep -c '^-$' "$DNS_RACE_TMP/$i" 2>/dev/null)
        raw+="${ips[$i]} ${med:--} ${fails:-0}"$'\n'
    done
    local ranked; ranked=$(printf '%s' "$raw" | dns_rank)
    DNS_RACE_RESULTS=""
    while read -r ip med fails; do
        [[ -z "$ip" ]] && continue
        label="$ip"
        for i in "${!ips[@]}"; do [[ "${ips[$i]}" == "$ip" ]] && label="${labels[$i]}"; done
        DNS_RACE_RESULTS+="${ip}|${label}|${med}|${fails}"$'\n'
    done <<< "$ranked"
    _dns_cleanup; trap - INT TERM
    line=$(dns_race_winner)
    log_info dns_race "winner=${line} $(printf '%s' "$DNS_RACE_RESULTS" | awk -F'|' '{printf "%s=%sms ", $1, $3}')"
    return 0
}

# dns_race_winner → "ip|label|median" of the best-ranked server that answered
dns_race_winner() {
    printf '%s' "$DNS_RACE_RESULTS" | awk -F'|' '$3 != "-" { print $1 "|" $2 "|" $3; exit }'
}

# dns_race_system_ms → median of the system resolver ("-" if it failed)
dns_race_system_ms() {
    printf '%s' "$DNS_RACE_RESULTS" | awk -F'|' '$1 == "system" { print $3; exit }'
}

# -----------------------------------------------------------------------------
# Rendering
# -----------------------------------------------------------------------------
dns_race_show() {
    section "DNS Race  •  $(now_ts)"
    printf '  %sQuerying %d domains per server, in parallel…%s\n\n' "$C_GRAY" "${#DNS_RACE_DOMAINS[@]}" "$C_RESET"
    dns_race_run 1 || return 1

    section "Podium"
    local medals=("🥇" "🥈" "🥉") rank=0 ip label med fails
    while IFS='|' read -r ip label med fails; do
        [[ -z "$ip" ]] && continue
        if [[ "$med" == "-" ]]; then
            printf '  %s  %-20s %sno answer%s\n' "✘" "$label" "$C_RED" "$C_RESET"
        elif ((rank < 3)); then
            printf '  %s %-20s %s%s ms%s%s\n' "${medals[$rank]}" "$label" "$C_BOLD" "$med" "$C_RESET" \
                "$( ((fails > 0)) && printf ' %s(%s failed)%s' "$C_YELLOW" "$fails" "$C_RESET")"
            rank=$((rank + 1))
        else
            printf '     %-20s %s%s ms%s\n' "$label" "$C_GRAY" "$med" "$C_RESET"
        fi
    done <<< "$DNS_RACE_RESULTS"

    local w wip wlabel wms sys ratio
    w=$(dns_race_winner); sys=$(dns_race_system_ms)
    IFS='|' read -r wip wlabel wms <<< "$w"
    echo
    if [[ -z "$wip" ]]; then
        msg_err "No server answered — check your connection (try: bash modules/01-connectivity/diagnose.sh)."
    elif [[ "$wip" == system ]]; then
        msg_ok "Your system resolver is already the fastest (${wms} ms). Nothing to change."
    elif [[ "$sys" == "-" || -z "$sys" ]]; then
        msg_warn "Your system resolver did not answer at all — ${wlabel} answered in ${wms} ms."
    else
        ratio=$(awk -v s="$sys" -v w="$wms" 'BEGIN{ if (w < 1) w = 1; printf "%.1f", s / w }')
        if awk -v r="$ratio" 'BEGIN{ exit !(r >= 1.2) }'; then
            msg_info "Switching to ${wip} would make lookups ${C_BOLD}${ratio}×${C_RESET} faster (${wms} ms vs ${sys} ms)."
        else
            msg_ok "${wlabel} is only marginally faster (${wms} ms vs ${sys} ms) — not worth changing."
        fi
        _dns_hint "$wip"
    fi
    echo
}

# _dns_hint IP — print (never run) the nmcli commands
_dns_hint() {
    local conn="<connection-name>"
    if has_cmd nmcli; then
        conn=$(nmcli -t -f NAME connection show --active 2>/dev/null | head -n1)
        conn="${conn:-<connection-name>}"
    fi
    printf '\n  %sTo try it yourself (this tool does not change your DNS):%s\n' "$C_GRAY" "$C_RESET"
    printf '    nmcli connection modify "%s" ipv4.ignore-auto-dns yes ipv4.dns "%s" && nmcli connection up "%s"\n' "$conn" "$1" "$conn"
    printf '  %sTo undo:%s\n' "$C_GRAY" "$C_RESET"
    printf '    nmcli connection modify "%s" ipv4.ignore-auto-dns no ipv4.dns "" && nmcli connection up "%s"\n' "$conn" "$conn"
}

dns_race_kv() {
    dns_race_run 0 || return 1
    local ip label med fails w wip wlabel wms
    w=$(dns_race_winner); IFS='|' read -r wip wlabel wms <<< "$w"
    echo "winner=${wip:--}"
    echo "winner_ms=${wms:--}"
    echo "system_ms=$(dns_race_system_ms)"
    while IFS='|' read -r ip label med fails; do
        [[ -z "$ip" ]] && continue
        echo "dns_${ip//./_}_ms=${med}"
        echo "dns_${ip//./_}_fails=${fails}"
    done <<< "$DNS_RACE_RESULTS"
}

if wgp_is_main; then
    mode=show
    while (($#)); do
        case "$1" in
            --kv) mode=kv ;;
            --servers) shift; DNS_RACE_SERVERS="${1:-}" ;;
            -h|--help)
                echo "Usage: bash dns_race.sh [--kv] [--servers \"IP IP\"]"
                echo "  --kv        machine-readable key=value output"
                echo "  --servers   extra resolvers to race (also: DNS_RACE_SERVERS env/config)"
                exit 0 ;;
            *) msg_err "Unknown option: $1"; exit 2 ;;
        esac
        shift
    done
    if [[ "$mode" == kv ]]; then dns_race_kv; else dns_race_show; fi
fi
