#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 5 : ★ Health Digest
#  Summarises the last N days of history samples and outages into a TXT file.
#  Usage:  bash digest.sh [days]      (default 7)
# WGP-FEATURE: --digest | Health digest for the last 7 days
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

# digest_history SINCE_EPOCH [csv] →
#   "samples availability% avg_latency worst_latency avg_score"
digest_history() {
    awk -F, -v since="$1" 'NR>1 && $2>=since {
        n++; if ($3 != "DISCONNECTED") up++; s += $7
        if ($4 != "-") { l += $4; ln++; if ($4+0 > worst) worst = $4+0 }
    } END {
        if (!n) { print "0 - - - -"; exit }
        printf "%d %.1f %s %s %.0f\n", n, up*100/n, (ln ? sprintf("%.1f", l/ln) : "-"), (ln ? sprintf("%.1f", worst) : "-"), s/n
    }' "${2:-$WGP_HISTORY_CSV}" 2>/dev/null || echo "0 - - - -"
}

# digest_outages SINCE_EPOCH [csv] → "count total_seconds longest_seconds"
digest_outages() {
    awk -F, -v since="$1" 'NR>1 && $2>=since { n++; d+=$3; if ($3>m) m=$3 }
        END { printf "%d %d %d\n", n, d, m }' "${2:-$LOG_DIR/outages.csv}" 2>/dev/null || echo "0 0 0"
}

digest_text() {
    local days="$1" since n avail lat worst score count down longest
    since=$(( $(now_epoch) - days * 86400 ))
    read -r n avail lat worst score <<<"$(digest_history "$since")"
    read -r count down longest <<<"$(digest_outages "$since")"
    n=${n:-0} count=${count:-0}
    echo "WiFi Guard Pro — Health Digest"
    echo "Generated : $(now_ts)"
    echo "Period    : last $days day(s)"
    echo
    if ((n == 0)); then
        echo "No history samples in this period."
    else
        echo "Samples        : $n"
        echo "Availability   : $avail % of samples"
        echo "Latency        : average $lat ms, worst $worst ms"
        echo "Quality score  : $score / 100"
    fi
    echo "Outages        : $count (total $(human_duration "${down:-0}"), longest $(human_duration "${longest:-0}"))"
    ((count == 0)) && echo "Note: outages are only recorded while the outage watcher is running."
}

if wgp_is_main; then
    days="${1:-7}"
    [[ "$days" =~ ^[1-9][0-9]{0,3}$ ]] || { msg_err "Usage: digest.sh [days]"; exit 1; }
    file="$REPORT_DIR/wifiguard_digest_$(now_file).txt"
    digest_text "$days" | tee "$file"
    echo; msg_ok "Saved: $file"
    log_info digest "Digest saved → $file"
fi
