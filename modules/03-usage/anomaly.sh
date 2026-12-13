#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : ★ Usage Spikes & Forecast
#  • Flags traffic bursts in logs/history.csv: more than 3x the median rate
#    (and above 100 KiB/s, so a quiet network does not raise false alarms)
#  • Estimates this billing cycle's total usage and compares it with the cap
#  Usage:  bash anomaly.sh
# WGP-FEATURE: --anomaly | Usage spikes and end-of-cycle forecast
# =============================================================================
# shellcheck source=quota.sh
source "$(dirname "${BASH_SOURCE[0]}")/quota.sh"

SPIKE_FACTOR=3
SPIKE_MIN_BPS=102400

# history_rates [csv] → "bytes_per_sec timestamp"; skips counter resets (reboot)
history_rates() {
    awk -F, 'NR>1 {
        if (seen && $2 > e && $8 >= rx && $9 >= tx)
            printf "%d %s\n", ($8 - rx + $9 - tx) / ($2 - e), $1
        seen=1; e=$2; rx=$8; tx=$9
    }' "${1:-$WGP_HISTORY_CSV}"
}

# find_spikes (stdin: "rate timestamp") → lines above factor x median
find_spikes() {
    local data median
    data=$(cat)
    [[ -z "$data" ]] && return 0
    median=$(awk '{print $1}' <<<"$data" | sort -n | awk '{a[NR]=$1} END { print (NR%2) ? a[(NR+1)/2] : int((a[NR/2]+a[NR/2+1])/2) }')
    awk -v m="$median" -v f="$SPIKE_FACTOR" -v min="$SPIKE_MIN_BPS" '$1 > m*f && $1 > min' <<<"$data"
}

# forecast_bytes USED ELAPSED_DAYS CYCLE_DAYS → expected total at cycle end
forecast_bytes() {
    awk -v u="$1" -v e="$2" -v t="$3" 'BEGIN { if (e < 1) e = 1; printf "%.0f", u / e * t }'
}

# cycle_days → "elapsed total" for the current billing cycle
cycle_days() {
    local day="$DATA_CAP_RESET_DAY" first start end today
    ((day > 28)) && day=28
    first="$(cycle_key)-$(printf '%02d' "$day")"
    start=$(date -u -d "$first" +%s)
    end=$(date -u -d "$first +1 month" +%s)
    today=$(date -u -d "$(date +%F)" +%s)
    echo "$(( (today - start) / 86400 + 1 )) $(( (end - start) / 86400 ))"
}

anomaly_show() {
    section "Usage Spikes  •  $(now_ts)"
    local rates=""
    [[ -f "$WGP_HISTORY_CSV" ]] && rates=$(history_rates)
    if (( $(grep -c . <<<"$rates") < 3 )); then
        msg_warn "Not enough history yet. Collect samples: wifiguard --schedule add sample 5"
    else
        local spikes rate when
        spikes=$(find_spikes <<<"$rates")
        if [[ -z "$spikes" ]]; then msg_ok "No unusual bursts in the recorded history"
        else
            while read -r rate when; do
                msg_warn "$when  average $(human_rate "$rate")"
            done < <(tail -n 10 <<<"$spikes")
        fi
    fi

    section "Forecast for this cycle"
    local used elapsed total expected
    used=$(quota_used_bytes)
    read -r elapsed total <<<"$(cycle_days)"
    expected=$(forecast_bytes "$used" "$elapsed" "$total")
    kv "Used so far" "$(human_bytes "$used")  (day $elapsed of $total)"
    kv "Expected total" "$(human_bytes "$expected")"
    if ((DATA_CAP_GB > 0)); then
        if (( $(quota_pct "$expected" "$DATA_CAP_GB") >= 100 )); then
            msg_warn "At this pace you will pass your ${DATA_CAP_GB} GB cap"
            log_warn anomaly "forecast exceeds cap"
        else
            msg_ok "On track to stay within ${DATA_CAP_GB} GB"
        fi
    fi
    msg_info "The estimate is rough if monitoring started partway through the cycle."
}

if wgp_is_main; then anomaly_show; fi
