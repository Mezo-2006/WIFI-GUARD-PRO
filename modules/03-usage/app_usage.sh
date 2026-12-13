#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : ★ Real data used per app
#  modules/03-usage/app_usage.sh
#  WGP-FEATURE line below registers this script in the CLI and the menu.
#
# WGP-FEATURE: --apps | Data used per app (live TCP sockets)
#
#  • Asks the kernel (through `ss -tinp`) for every open TCP socket. For each
#    socket the kernel keeps byte counters (tcp_info) and knows which process
#    owns it, so we can add the bytes up per process.
#  • Only TCP sockets that are open right now are counted.
#
#  Usage:  bash app_usage.sh [--kv | --watch SECONDS]
# =============================================================================
# shellcheck source=usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/usage.sh"

# parse_ss_bytes  (pure: text on stdin → text on stdout)
# Input : output of `ss -tinpH`. One socket = a header line (addresses, users:(...))
#         followed by an info line that starts with a space/tab (the counters).
# Output: "process rx_bytes tx_bytes conns", biggest rx+tx first.
parse_ss_bytes() {
    awk '
    # Add the finished socket to its process totals.
    function flush() {
        if (!have) return
        rx[name] += r; tx[name] += t; n[name]++
        have = 0
    }
    # num(line, key): the number after "key:" or -1 when the key is missing.
    function num(line, key) {
        if (match(line, key ":[0-9]+"))
            return substr(line, RSTART + length(key) + 1, RLENGTH - length(key) - 1) + 0
        return -1
    }
    /^[ \t]/ {                       # info line: the byte counters of the current socket
        if (!have) next
        r = num($0, "bytes_received"); if (r < 0) r = 0
        t = num($0, "bytes_sent")
        if (t < 0) {                 # older kernels have no bytes_sent: use bytes_acked-1
            t = num($0, "bytes_acked") - 1
            if (t < 0) t = 0
        }
        next
    }
    NF > 0 {                         # header line: a new socket starts here
        flush()
        name = "(hidden)"            # no users:(...) → the process belongs to another user
        if (match($0, /users:\(\("[^"]*"/)) {
            # first name only, so a socket shared by several processes counts once
            name = substr($0, RSTART + 9, RLENGTH - 10)
            gsub(/[ \t]/, "_", name)
        }
        have = 1; r = 0; t = 0
    }
    END {
        flush()
        for (p in n) printf "%d %s %d %d %d\n", rx[p] + tx[p], p, rx[p], tx[p], n[p]
    }' | sort -k1,1nr -k2,2 | cut -d' ' -f2-
}

# app_bytes → live data from the kernel. Prints nothing and returns 1 without ss.
app_bytes() {
    has_cmd ss || return 1
    ss -tinpH state established 2>/dev/null | parse_ss_bytes
}

# app_usage_kv → key=value lines (easy for other scripts to read)
app_usage_kv() {
    local out i=0 p rx tx c total_rx=0 total_tx=0
    out=$(app_bytes)
    while read -r p rx tx c; do
        [[ -z "$p" ]] && continue
        i=$((i + 1))
        echo "app${i}_name=$p"
        echo "app${i}_rx=$rx"
        echo "app${i}_tx=$tx"
        echo "app${i}_conns=$c"
        total_rx=$((total_rx + rx)); total_tx=$((total_tx + tx))
    done <<<"$out"
    echo "apps=$i"
    echo "total_rx=$total_rx"
    echo "total_tx=$total_tx"
}

# app_usage_show → human-readable table
app_usage_show() {
    section "Data Used per App (open TCP connections)"
    if ! has_cmd ss; then
        msg_warn "The 'ss' command is missing. Install it with: sudo apt install iproute2"
        return 0
    fi
    local out hidden=0 max=1 p rx tx c
    out=$(app_bytes)
    if [[ -z "$out" ]]; then
        msg_warn "No open TCP connections visible (run with sudo to see all users' processes)."
    else
        while read -r p rx tx c; do
            [[ "$p" == "(hidden)" ]] && hidden=1
            ((rx + tx > max)) && max=$((rx + tx))
        done <<<"$out"
        printf '  %s%-22s %12s %12s %6s  %s%s\n' "$C_BOLD" PROCESS DOWN UP CONNS BAR "$C_RESET"
        while read -r p rx tx c; do
            printf '  %-22s %12s %12s %6s  %s\n' "$p" "$(human_bytes "$rx")" "$(human_bytes "$tx")" "$c" \
                "$(progress_bar $(((rx + tx) * 100 / max)) 20 "$C_CYAN" | sed 's/ *[0-9]*%$//')"
        done <<<"$out"
    fi
    msg_info "Only TCP connections open right now are counted. Closed connections and UDP (many video calls, QUIC) are not."
    if [[ -z "$out" || $hidden -eq 1 ]]; then
        msg_info "Run with sudo to see every user's processes."
    fi
    log_info app_usage "Displayed per-app usage"
}

# app_usage_watch SECONDS → redraw every 2 s until the time is over
app_usage_watch() {
    local secs="${1:-10}" end
    [[ "$secs" =~ ^[0-9]+$ ]] || { msg_err "--watch needs a number of seconds"; return 1; }
    end=$((SECONDS + secs))
    while ((SECONDS < end)); do
        clear 2>/dev/null || printf '\033c'
        app_usage_show
        sleep 2
    done
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)    app_usage_kv ;;
        --watch) app_usage_watch "${2:-10}" ;;
        *)       app_usage_show ;;
    esac
fi
