#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : ★ Usage Heatmap (hour x weekday)
#  • Shows WHEN data is used: 7 weekdays x 24 hours, shaded by bytes moved
#  • Source: logs/history.csv (rx/tx kernel counters sampled by cron)
#  Usage:  bash heatmap.sh [--kv] [--csv FILE]
# WGP-FEATURE: --usage-heatmap | Usage heatmap by hour and weekday
# =============================================================================
# shellcheck source=usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/usage.sh"

MAX_GAP=10800   # ignore intervals longer than 3 h (e.g. laptop suspended)

# tz_offset_seconds [+HHMM] → seconds east of UTC (+0200 → 7200, -0530 → -19800)
tz_offset_seconds() {
    local z="${1:-$(date +%z)}"
    local sign=1 h m
    [[ "$z" == -* ]] && sign=-1
    z="${z#[+-]}"
    h=$((10#${z:0:2})); m=$((10#${z:2:2}))
    echo $(( sign * (h * 3600 + m * 60) ))
}

# Shared awk: walks consecutive CSV rows and adds each interval's bytes to the
# bucket (weekday, hour) of the LATER row. Counters that went backwards (reboot)
# or an epoch that did not advance are skipped, like history_rates does.
# Rows with rx=tx=0 (interface was down) are ignored; so are intervals over MAX_GAP.
# mode=matrix prints 7 lines x 24 numbers; mode=samples prints the interval count.
_HEATMAP_AWK='
NR > 1 {
    if ($8 == 0 && $9 == 0) next                 # sampler wrote zeros: interface was down
    if (seen && $2 > e && $2 - e <= max && $8 >= rx && $9 >= tx) {
        local_t = $2 + off                       # shift epoch to local time
        h  = int((local_t % 86400) / 3600)       # hour of day 0..23
        wd = (int(local_t / 86400) + 3) % 7      # 1970-01-01 was Thu; Mon=0
        b[wd * 24 + h] += ($8 - rx) + ($9 - tx)
        n++
    }
    seen = 1; e = $2; rx = $8; tx = $9
}
END {
    if (mode == "samples") { print n + 0; exit }
    for (d = 0; d < 7; d++) {
        line = ""
        for (h = 0; h < 24; h++)
            line = line (h ? " " : "") sprintf("%d", b[d * 24 + h])
        print line
    }
}'

# heatmap_matrix CSV OFFSET_SECONDS → 7 lines (Mon..Sun) of 24 byte counts
heatmap_matrix() {
    awk -F, -v off="${2:-0}" -v max="$MAX_GAP" -v mode=matrix "$_HEATMAP_AWK" "$1"
}

# heatmap_samples CSV → number of usable intervals
heatmap_samples() {
    awk -F, -v off=0 -v max="$MAX_GAP" -v mode=samples "$_HEATMAP_AWK" "$1"
}

# heatmap_render (stdin: 7x24 matrix) → shaded grid + legend
heatmap_render() {
    local matrix max
    matrix=$(cat)
    max=$(awk '{ for (i = 1; i <= NF; i++) if ($i > m) m = $i } END { print m + 0 }' <<<"$matrix")
    awk -v max="$max" -v gray="$C_GRAY" -v cy="$C_CYAN" -v gr="$C_GREEN" \
        -v ye="$C_YELLOW" -v rd="$C_RED" -v rs="$C_RESET" '
    BEGIN { split("Mon Tue Wed Thu Fri Sat Sun", dn, " ")
            split("· ░ ▒ ▓ █", g, " ")
            col[0] = gray; col[1] = cy; col[2] = gr; col[3] = ye; col[4] = rd
            printf "    "                              # indent under day names
            for (h = 0; h < 24; h++) printf "%s", (h % 3 == 0) ? sprintf("%02d", h) : "  " }
    BEGIN { printf "\n" }
    { printf "%s ", dn[NR]
      for (h = 1; h <= NF; h++) {
          lvl = ($h <= 0 || max <= 0) ? 0 : int((4 * $h + max - 1) / max)   # ceil(4*v/max)
          printf "%s%s%s ", col[lvl], g[lvl + 1], rs
      }
      printf "\n" }' <<<"$matrix"
    printf '%s· none%s  ░ low  ▒  ▓  █ peak (= %s)\n' "$C_GRAY" "$C_RESET" "$(human_bytes "$max")"
}

# heatmap_kv [csv] → key=value summary
heatmap_kv() {
    local csv="${1:-$WGP_HISTORY_CSV}" samples=0 matrix=""
    if [[ -f "$csv" ]]; then
        samples=$(heatmap_samples "$csv")
        matrix=$(heatmap_matrix "$csv" "$(tz_offset_seconds)")
    fi
    [[ -z "$matrix" ]] && matrix=$(yes "$(printf '0 %.0s' {1..24})" | head -n 7)
    echo "samples=$samples"
    awk -v samples="$samples" '
    BEGIN { split("Mon Tue Wed Thu Fri Sat Sun", dn, " ") }
    { for (h = 1; h <= 24; h++) {
          total += $h; row[NR] += $h; hour[h] += $h
          if ($h > pk) { pk = $h; pd = NR; ph = h - 1 } } }
    END {
        bd = 1; for (d = 2; d <= 7; d++) if (row[d] > row[bd]) bd = d
        qh = 1; for (h = 2; h <= 24; h++) if (hour[h] < hour[qh]) qh = h
        printf "total_bytes=%d\n", total
        printf "peak_day=%s\npeak_hour=%d\npeak_bytes=%d\n", pk ? dn[pd] : "-", ph, pk
        printf "busiest_day=%s\nquietest_hour=%d\n", total ? dn[bd] : "-", qh - 1
    }' <<<"$matrix"
}

heatmap_show() {
    section "Usage Heatmap  •  $(now_ts)"
    local csv="${1:-$WGP_HISTORY_CSV}" samples=0
    [[ -f "$csv" ]] && samples=$(heatmap_samples "$csv")
    if ((samples < 3)); then
        msg_warn "Not enough history yet. Collect samples: wifiguard --schedule add sample 5"
        return 0
    fi
    heatmap_matrix "$csv" "$(tz_offset_seconds)" | heatmap_render
    local k pd ph pb bd qh
    k=$(heatmap_kv "$csv")
    pd=$(grep '^peak_day=' <<<"$k"); pd=${pd#*=}
    ph=$(grep '^peak_hour=' <<<"$k"); ph=${ph#*=}
    pb=$(grep '^peak_bytes=' <<<"$k"); pb=${pb#*=}
    bd=$(grep '^busiest_day=' <<<"$k"); bd=${bd#*=}
    qh=$(grep '^quietest_hour=' <<<"$k"); qh=${qh#*=}
    echo
    kv "Busiest day" "$bd"
    kv "Peak hour slot" "$(printf '%s %02d:00-%02d:00, %s' "$pd" "$ph" $(((ph + 1) % 24)) "$(human_bytes "$pb")")"
    kv "Quietest hour" "$(printf '%02d:00-%02d:00' "$qh" $(((qh + 1) % 24)))"
    log_info heatmap "peak $pd ${ph}h, busiest $bd, $samples intervals"
}

if wgp_is_main; then
    csv=""
    while (($#)); do
        case "$1" in
            --csv) csv="${2:-}"; shift ;;
            --kv)  mode=kv ;;
        esac
        shift
    done
    if [[ "${mode:-}" == kv ]]; then heatmap_kv "${csv:-$WGP_HISTORY_CSV}"
    else heatmap_show "${csv:-$WGP_HISTORY_CSV}"; fi
fi
