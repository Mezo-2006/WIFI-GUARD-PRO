#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — VISUALS : ★ Animated Traceroute Visualizer
#  modules/07-visuals/traceviz.sh
#
#  • Runs traceroute (or tracepath) and prints hops one by one as they arrive,
#    each with a latency bar coloured by LATENCY_WARN_MS / LATENCY_BAD_MS
#  • Silent hops ("* * *") are shown dim
#  • Finds the hop with the largest latency jump and prints a one-line verdict:
#    inside your network / at your ISP / further out
#
#  Usage (standalone):  bash traceviz.sh [host] [--help]
#  Default host: first word of $PING_TARGETS
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

TRACE_MIN_JUMP_MS=20      # smaller jumps are not called a "slowdown"

# -----------------------------------------------------------------------------
# parse_traceroute  (stdin = traceroute -n OR tracepath -n output)
#   prints one line per hop: "hop ip avg_ms"
#   avg_ms = mean of the numeric probe times; "-" "-" when every probe is "*"
#   Pure text parser → unit-tested in tests/test_visuals.sh
# -----------------------------------------------------------------------------
parse_traceroute() {
    LC_ALL=C awk '
        function addtime(h, t) { sum[h] += t; cnt[h]++ }
        function ipv4(s) { return s ~ /^\(?[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\)?$/ }
        function touch(h) { if (!(h in seen)) { seen[h] = 1; if (h > maxh) maxh = h } }
        {
            line = $0
            # ---- tracepath:  " 3:  10.0.0.1     8.1ms asymm 4" / " 3:  no reply" ----
            if (line ~ /^ *[0-9]+: /) {
                h = line; sub(/^ */, "", h); sub(/:.*/, "", h); h += 0
                touch(h); last = h
                n = split(line, f, /[ \t]+/)
                for (i = 2; i <= n; i++) {
                    if (ipv4(f[i]) && !(h in ip)) { t = f[i]; gsub(/[()]/, "", t); ip[h] = t }
                    else if (f[i] ~ /^[0-9]+(\.[0-9]+)?ms$/) { t = f[i]; sub(/ms$/, "", t); addtime(h, t + 0) }
                }
                next
            }
            if (line ~ /^ *[0-9]+\?: / || line ~ /Resume:/ || line ~ /^ *Too many hops/) next
            # ---- traceroute: " 3  10.0.0.1  8.1 ms  7.9 ms  *" ----
            n = split(line, f, /[ \t]+/)
            s = 1; if (f[1] == "") s = 2
            if (f[s] ~ /^[0-9]+$/ && !ipv4(f[s]) && n > s) { h = f[s] + 0; touch(h); last = h; s++ }
            else if (last != "" && line ~ /^[ \t]+/ && line ~ / ms/) { h = last }       # continuation line
            else next
            for (i = s; i <= n; i++) {
                if (ipv4(f[i])) { if (!(h in ip)) { t = f[i]; gsub(/[()]/, "", t); ip[h] = t } }
                else if (f[i] ~ /^[0-9]+(\.[0-9]+)?$/ && f[i + 1] == "ms") addtime(h, f[i] + 0)
            }
        }
        END {
            for (h = 1; h <= maxh; h++) {
                if (!(h in seen)) continue
                if (cnt[h] > 0) printf "%d %s %.1f\n", h, (h in ip) ? ip[h] : "-", sum[h] / cnt[h]
                else            printf "%d - -\n", h
            }
        }'
}

# trace_slowest_hop  (stdin = parse_traceroute output)
#   prints "hop jump_ms ip scope" for the hop with the largest increase over the
#   previous responding hop (first hop: its own latency). scope = local | isp | far
#     local = private/link-local IPv4 (your LAN / router)
#     isp   = the first two public hops, or CGNAT 100.64/10
#     far   = everything beyond
#   prints nothing when no hop has a latency.
trace_slowest_hop() {
    LC_ALL=C awk '
        function priv(ip,   o) {
            split(ip, o, ".")
            if (o[1] == 10 || (o[1] == 192 && o[2] == 168) || (o[1] == 169 && o[2] == 254)) return 1
            if (o[1] == 172 && o[2] >= 16 && o[2] <= 31) return 1
            return (o[1] == 127)
        }
        function cgnat(ip,   o) { split(ip, o, "."); return (o[1] == 100 && o[2] >= 64 && o[2] <= 127) }
        $3 != "-" {
            h[++n] = $1; ip[n] = $2; ms[n] = $3 + 0
            if (ip[n] != "-" && !priv(ip[n]) && !cgnat(ip[n]) && firstpub == "") firstpub = $1 + 0
        }
        END {
            if (n == 0) exit
            best = 0; bj = -1e9; prev = 0
            for (i = 1; i <= n; i++) {
                j = ms[i] - prev; prev = ms[i]
                if (j > bj) { bj = j; best = i }
            }
            scope = "far"
            if (ip[best] != "-" && priv(ip[best]))
                scope = (firstpub == "" || h[best] < firstpub) ? "local" : "isp"
            else if (ip[best] != "-" && cgnat(ip[best])) scope = "isp"
            else if (firstpub != "" && h[best] <= firstpub + 1) scope = "isp"
            printf "%d %.1f %s %s\n", h[best], bj, ip[best], scope
        }'
}

# trace_verdict_text HOP JUMP_MS SCOPE → one-line verdict
trace_verdict_text() {
    local hop="$1" jump="$2" scope="$3" where
    if awk -v j="$jump" -v m="$TRACE_MIN_JUMP_MS" 'BEGIN{exit !(j < m)}'; then
        printf 'No clear slowdown — the biggest jump is only %s ms (hop %s)' "$jump" "$hop"
        return 0
    fi
    case "$scope" in
        local) where="inside your network" ;;
        isp)   where="at your ISP" ;;
        *)     where="further out" ;;
    esac
    printf 'Slowdown starts at hop %s (%s ms jump) — %s' "$hop" "$jump" "$where"
}

# latency_color MS → ANSI colour by LATENCY_WARN_MS / LATENCY_BAD_MS
latency_color() {
    local ms="${1:-0}"
    if awk -v v="$ms" -v b="$LATENCY_BAD_MS" 'BEGIN{exit !(v >= b)}'; then printf '%s' "$C_RED"
    elif awk -v v="$ms" -v w="$LATENCY_WARN_MS" 'BEGIN{exit !(v >= w)}'; then printf '%s' "$C_YELLOW"
    else printf '%s' "$C_GREEN"; fi
}

# latency_bar MS [WIDTH] → ████░░░░ scaled so LATENCY_BAD_MS fills the bar
latency_bar() {
    local ms="${1:-0}" w="${2:-24}" filled
    filled=$(awk -v v="$ms" -v b="$LATENCY_BAD_MS" -v w="$w" 'BEGIN{
        f = int(v / b * w + 0.5); if (f < 1) f = 1; if (f > w) f = w; print f }')
    printf '%s' "$(latency_color "$ms")"
    repeat_char '█' "$filled"
    printf '%s' "$C_GRAY"
    repeat_char '░' $((w - filled))
    printf '%s' "$C_RESET"
}

# trace_row HOP IP AVG [mark] → one formatted line (no trailing newline)
trace_row() {
    local hop="$1" ip="$2" ms="$3" mark="${4:-}"
    if [[ "$ms" == "-" ]]; then
        printf '  %s%2s  %-16s %8s  %s%s' "$C_DIM" "$hop" "* * *" "" "$(repeat_char '·' 24)" "$C_RESET"
        return 0
    fi
    printf '  %s%2s%s  %-16s %s%8s%s  %s' "$C_BOLD" "$hop" "$C_RESET" "$ip" \
        "$(latency_color "$ms")" "$ms ms" "$C_RESET" "$(latency_bar "$ms" 24)"
    [[ -n "$mark" ]] && printf '  %s%s%s' "$C_BOLD$C_ORANGE" "$mark" "$C_RESET"
    return 0
}

# trace_valid_host HOST → 0 for a hostname / IPv4 / IPv6 literal (no option injection)
trace_valid_host() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*$ ]]; }

# traceviz_show [host]
traceviz_show() {
    local host="${1:-${PING_TARGETS%% *}}" tool cmd
    if ! trace_valid_host "$host"; then msg_err "Invalid host: $host"; return 2; fi
    if has_cmd traceroute; then tool=traceroute; cmd=(traceroute -n -q 3 -w 2 "$host")
    elif has_cmd tracepath; then tool=tracepath; cmd=(tracepath -n "$host")
    else
        msg_warn "Neither traceroute nor tracepath is installed."
        msg_info "Install one with: sudo apt install traceroute   (or: sudo apt install iputils-tracepath)"
        return 1
    fi

    section "Trace route  •  $host  •  $(now_ts)"
    msg_info "Using $tool — hops appear as they answer (can take up to ~30 s)…"
    printf '\n  %s%2s  %-16s %8s  %s%s\n' "$C_BOLD" "#" "ADDRESS" "AVG" "LATENCY (full bar ≥ ${LATENCY_BAD_MS} ms)" "$C_RESET"

    local raw="" line parsed hop ip ms printed=0 maxhop rows_printed=0 all=""
    local -a ROWS=()
    while IFS= read -r line; do
        raw+="$line"$'\n'
        parsed=$(parse_traceroute <<<"$raw")
        maxhop=$(tail -n 1 <<<"$parsed" | cut -d' ' -f1)
        while read -r hop ip ms; do
            [[ -z "$hop" ]] && continue
            ((hop <= printed)) && continue
            # tracepath repeats hops over several lines: wait until the next hop starts
            [[ "$tool" == tracepath && "$hop" == "$maxhop" ]] && continue
            trace_row "$hop" "$ip" "$ms"; echo
            ROWS[hop]="$ip $ms"; printed=$hop; ((rows_printed++))
            [[ -t 1 ]] && sleep 0.05
        done <<<"$parsed"
    done < <("${cmd[@]}" 2>&1)
    parsed=$(parse_traceroute <<<"$raw")
    while read -r hop ip ms; do
        [[ -z "$hop" ]] && continue
        ((hop <= printed)) && continue
        trace_row "$hop" "$ip" "$ms"; echo
        ROWS[hop]="$ip $ms"; printed=$hop; ((rows_printed++))
    done <<<"$parsed"

    if ((rows_printed == 0)); then
        msg_warn "No hops received (offline, blocked, or host unreachable)."
        log_warn traceviz "No hops for $host"
        return 1
    fi

    local slow shop sjump sip sscope verdict
    slow=$(trace_slowest_hop <<<"$parsed")
    echo
    if [[ -z "$slow" ]]; then
        msg_warn "No hop answered — the path is filtered or the host is down."
        return 1
    fi
    read -r shop sjump sip sscope <<<"$slow"
    # Re-draw the winning row highlighted (only when it is still on screen)
    if [[ -t 1 && -n "$C_RESET" ]] && ((printed - shop + 2 < $(term_rows) - 2)); then
        printf '\e[%dA\r\e[K' $((printed - shop + 2))
        read -r ip ms <<<"${ROWS[shop]}"
        trace_row "$shop" "$ip" "$ms" "◄ biggest jump +${sjump} ms"
        printf '\e[%dB\r' $((printed - shop + 2))
    else
        printf '  %s▲ biggest jump: hop %s (%s) +%s ms%s\n' "$C_ORANGE" "$shop" "$sip" "$sjump" "$C_RESET"
    fi
    verdict=$(trace_verdict_text "$shop" "$sjump" "$sscope")
    case "$sscope" in
        local) printf '  %s%s%s\n' "$C_YELLOW" "$verdict" "$C_RESET" ;;
        *)     printf '  %s%s%s\n' "$C_CYAN" "$verdict" "$C_RESET" ;;
    esac
    log_info traceviz "$host: $verdict"
}

if wgp_is_main; then
    case "${1:-}" in
        -h|--help) echo "Usage: bash traceviz.sh [host]   (default: first of PING_TARGETS)" ;;
        *) traceviz_show "${1:-}" ;;
    esac
fi
