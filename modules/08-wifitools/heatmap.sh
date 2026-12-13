#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — Wi-Fi power tools : ★ Signal Heatmap Walk
#  modules/08-wifitools/heatmap.sh
#
#  Walk around the house, name each spot, and let the tool average the Wi-Fi
#  signal there for HEATMAP_SECONDS. At the end you get a ranked colour list,
#  the best/worst spot and dead-zone advice.
#
#  Usage:  bash heatmap.sh [--demo | --help]
# =============================================================================
# shellcheck source=../02-netinfo/wifi.sh
source "$(dirname "${BASH_SOURCE[0]}")/../02-netinfo/wifi.sh"

: "${HEATMAP_SECONDS:=3}"
HEAT_GOOD=60
HEAT_FAIR=40

# heat_color PCT → green | yellow | red
heat_color() {
    local p="${1:-0}"; p=${p%.*}
    if   ((p >= HEAT_GOOD)); then echo green
    elif ((p >= HEAT_FAIR)); then echo yellow
    else echo red; fi
}

# heat_ansi PCT → ANSI colour escape (empty under NO_COLOR)
heat_ansi() {
    case "$(heat_color "$1")" in
        green)  printf '%s' "$C_GREEN" ;;
        yellow) printf '%s' "$C_YELLOW" ;;
        *)      printf '%s' "$C_RED" ;;
    esac
}

# heat_rank (stdin: "spot pct") → same lines sorted by pct, strongest first
heat_rank() {
    awk '{ print $NF "\t" $0 }' | sort -s -t$'\t' -k1,1nr | cut -f2-
}

# heat_summary (stdin: "spot pct") → "best=<spot> worst=<spot> dead=<n>"
heat_summary() {
    awk -v fair="$HEAT_FAIR" '
    NF >= 2 {
        p = $NF + 0; s = $0; sub(/[ \t]+[^ \t]+[ \t]*$/, "", s)
        if (!n++ || p > bp) { bp = p; best = s }
        if (n == 1 || p < wp) { wp = p; worst = s }
        if (p < fair) dead++
    }
    END { printf "best=%s worst=%s dead=%d\n", best, worst, dead + 0 }'
}

# heat_signal_now → current signal 0..100 (empty when unavailable)
heat_signal_now() {
    local s=""
    s=$(wifi_kv 2>/dev/null | awk -F= '$1 == "signal" { print $2 + 0; exit }')
    if [[ -z "$s" && -r /proc/net/wireless ]]; then
        s=$(awk 'NR > 2 { q = $3; sub(/\./, "", q); printf "%d", q * 100 / 70; exit }' /proc/net/wireless)
    fi
    printf '%s' "$s"
}

# heat_sample SECONDS → average signal over the window (1 sample per second)
heat_sample() {
    local secs="${1:-3}" i v vals=()
    [[ "$secs" =~ ^[0-9]+$ ]] && ((secs > 0)) || secs=3
    for ((i = 0; i < secs; i++)); do
        v=$(heat_signal_now)
        [[ "$v" =~ ^[0-9]+$ ]] && vals+=("$v")
        ((i < secs - 1)) && sleep 1
    done
    ((${#vals[@]})) || return 1
    printf '%s\n' "${vals[@]}" | awk '{ s += $1 } END { printf "%d", s / NR + 0.5 }'
}

# heat_demo_data → fake "spot pct" samples
heat_demo_data() {
    printf '%s\n' "living room 88" "kitchen 71" "hallway 55" "bedroom 42" "bathroom 33" "garage 18"
}

# heat_report (stdin: "spot pct") → coloured ranked list + advice on stdout
heat_report() {
    local data ranked summary best worst dead spot pct col
    data=$(cat); [[ -n "$data" ]] || { msg_warn "No spots were measured."; return 0; }
    ranked=$(heat_rank <<<"$data")
    summary=$(heat_summary <<<"$data")
    best=$(sed -E 's/^best=(.*) worst=.*/\1/' <<<"$summary")
    worst=$(sed -E 's/^best=.* worst=(.*) dead=.*/\1/' <<<"$summary")
    dead=${summary##*dead=}
    section "Signal Heatmap"
    while read -r line; do
        pct=${line##* }; spot=${line% *}
        col=$(heat_ansi "$pct")
        printf '  %-18.18s %s %s%s%s\n' "$spot" "$(progress_bar "$pct" 24 "$col")" "$col" "$(heat_color "$pct")" "$C_RESET"
    done <<<"$ranked"
    echo
    kv "Best spot"  "${C_GREEN}$best${C_RESET}"
    kv "Worst spot" "${C_RED}$worst${C_RESET}"
    kv "Dead zones" "$dead  (signal below ${HEAT_FAIR}%)"
    echo
    if ((dead > 0)); then
        msg_warn "Dead zones: $(awk -v f="$HEAT_FAIR" '{ p = $NF + 0; if (p < f) { s = $0; sub(/[ \t]+[^ \t]+$/, "", s); printf "%s%s", (c++ ? ", " : ""), s } }' <<<"$data")."
        msg_info "Move the router closer to the centre of the home, raise it off the floor, or add a mesh node / Wi-Fi extender near the weak area."
    else
        msg_ok "No dead zones found — coverage is good everywhere you measured."
    fi
}

heatmap_save() {   # heatmap_save  (stdin: "spot pct") → report file path
    local file
    file="$REPORT_DIR/heatmap_$(date '+%Y-%m-%d').txt"
    mkdir -p "$REPORT_DIR" 2>/dev/null || true
    {
        printf 'WiFi Guard Pro — Signal heatmap  %s\n\n' "$(now_ts)"
        heat_rank | awk '{ p = $NF; s = $0; sub(/[ \t]+[^ \t]+$/, "", s); printf "%-20s %3d%%  %s\n", s, p, p >= 60 ? "good" : (p >= 40 ? "fair" : "DEAD") }'
    } > "$file" 2>/dev/null && printf '%s' "$file"
}

heatmap_walk() {   # heatmap_walk [--demo]
    local demo=0 spot pct data="" csv="$WGP_STATE_DIR/heatmap.csv"
    [[ "${1:-}" == "--demo" ]] && demo=1
    section "Signal Heatmap Walk"
    if ((demo)); then
        msg_info "Demo mode: using fake samples (no Wi-Fi needed, nothing saved)."
        data=$(heat_demo_data)
    else
        if [[ -z "$(heat_signal_now)" ]]; then
            msg_warn "No Wi-Fi signal available (not connected, no adapter, or nmcli/iw missing: sudo apt install network-manager iw)."
            return 0
        fi
        msg_info "Stand in a spot, type its name (e.g. kitchen) and press Enter. Type done to finish."
        while true; do
            read -rp "  spot> " spot || break
            spot=${spot//,/ }; spot=$(sed -E 's/^[[:space:]]+|[[:space:]]+$//g' <<<"$spot")
            [[ -z "$spot" ]] && continue
            [[ "${spot,,}" == "done" ]] && break
            printf '  sampling %ss ... ' "$HEATMAP_SECONDS"
            if pct=$(heat_sample "$HEATMAP_SECONDS"); then
                printf '%s%s%%%s\n' "$(heat_ansi "$pct")" "$pct" "$C_RESET"
                data+="$spot $pct"$'\n'
                mkdir -p "$WGP_STATE_DIR" 2>/dev/null || true
                printf '%s,%s,%s\n' "$spot" "$(now_epoch)" "$pct" >> "$csv"
            else
                echo; msg_warn "Could not read the signal at '$spot'; skipped."
            fi
        done
        data=${data%$'\n'}
    fi
    heat_report <<<"$data"
    if ((! demo)) && [[ -n "$data" ]]; then
        local f; f=$(heatmap_save <<<"$data")
        [[ -n "$f" ]] && msg_ok "Saved: $f"
        log_info heatmap "Heatmap walk: $(wc -l <<<"$data") spots"
    fi
}

_heatmap_usage() {
    cat <<'USAGE'
Usage: heatmap.sh [--demo | --help]
  (no args)  interactive walk: type a spot name, Enter, repeat; "done" to finish
  --demo     show a sample report with fake data (no Wi-Fi needed)
Env: HEATMAP_SECONDS  seconds to sample each spot (default 3)
USAGE
}

if wgp_is_main; then
    case "${1:-}" in
        --demo) heatmap_walk --demo ;;
        -h|--help) _heatmap_usage ;;
        *) heatmap_walk ;;
    esac
fi
