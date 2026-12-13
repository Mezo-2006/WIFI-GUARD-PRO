#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 4 : ★ Live Full-Screen Dashboard
#  modules/04-interface/dashboard.sh
#
#  A real-time terminal dashboard (like htop, but for your network):
#    ┌ CONNECTION ┐┌ NETWORK ┐   status badge, latency, rolling loss, score
#    ┌ TRAFFIC ───────────────┐   live ↓/↑ rates with scrolling sparklines
#    ┌ LATENCY ───────────────┐   latency sparkline + min/avg/max
#    ┌ HEALTH ────────────────┐   quality gauge, data cap, outage watcher
#  Keys:  q quit   p pause   r report   d doctor   s speed test   t theme colors
#
#  Usage:  bash dashboard.sh
# =============================================================================
DASH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/ui_kit.sh
source "$DASH_DIR/../../lib/ui_kit.sh"
# shellcheck source=/dev/null
for f in "$WGP_MODULES"/01-connectivity/{connectivity,outage_watch}.sh \
         "$WGP_MODULES"/02-netinfo/{netinfo,wifi,public_ip}.sh \
         "$WGP_MODULES"/03-usage/{usage,quota}.sh \
         "$WGP_MODULES"/07-visuals/weather.sh; do source "$f"; done
unset f

HIST_LEN=60
declare -a H_RX=() H_TX=() H_LAT=() H_OK=()
PAUSED=0
TICK=0
SESSION_RX=0 SESSION_TX=0
PUBIP="…"; SSID=""; SIG=0
FLASH=""

now_ms() { local t; t=$(date +%s%N 2>/dev/null); [[ "$t" == *N ]] && echo $(( $(date +%s) * 1000 )) || echo $((t / 1000000)); }

dash_cleanup() {
    trap - EXIT INT TERM
    cur_show; stty echo 2>/dev/null; scr_alt_off
    log_info dashboard "Dashboard closed after $TICK ticks"
    exit 0
}

# push ARRAY_NAME VALUE — append and keep last HIST_LEN values
push() {
    local -n _a="$1"; _a+=("$2")
    ((${#_a[@]} > HIST_LEN)) && _a=("${_a[@]:1}")
    return 0
}

# Static-ish info refreshed every 15 ticks (cheap) and public IP once (bg cache)
refresh_static() {
    IFC=$(default_iface)
    IPV4=$(iface_ipv4 "$IFC"); IPV4=${IPV4:--}
    GW=$(default_gateway); GW=${GW:--}
    IFSTATE=$(list_interfaces | awk -v i="$IFC" '$1==i{print $2}')
    IFTYPE=$(iface_type "$IFC")
    local w; w=$(wifi_kv 2>/dev/null)
    SSID=$(awk -F= '$1=="ssid"{print $2}' <<<"$w")
    SIG=$(awk -F= '$1=="signal"{print $2}' <<<"$w"); SIG=${SIG:-0}
    if [[ -s "$PUBIP_CACHE" ]]; then PUBIP=$(json_field ip < "$PUBIP_CACHE"); fi
    ( public_ip_fetch >/dev/null 2>&1 & )
    QUOTA_KV=$(quota_kv 2>/dev/null)
    WATCH_KV=$(outage_stats 2>/dev/null)
    watch_running && WATCH_ON=1 || WATCH_ON=0
}

sample() {
    local t_now rx tx dt lat
    t_now=$(now_ms)
    read -r rx tx <<<"$(iface_counters "$IFC")"; rx=${rx:-0}; tx=${tx:-0}
    if [[ -n "${PREV_T:-}" ]]; then
        dt=$((t_now - PREV_T)); ((dt <= 0)) && dt=1
        local drx=$((rx - PREV_RX)) dtx=$((tx - PREV_TX))
        ((drx < 0)) && drx=0; ((dtx < 0)) && dtx=0
        SESSION_RX=$((SESSION_RX + drx)); SESSION_TX=$((SESSION_TX + dtx))
        push H_RX $((drx * 1000 / dt)); push H_TX $((dtx * 1000 / dt))
    fi
    PREV_T=$t_now; PREV_RX=$rx; PREV_TX=$tx

    lat=$(LC_ALL=C ping -n -c 1 -W 1 "${PING_TARGETS%% *}" 2>/dev/null | awk -F'time=' '/time=/{split($2,a," "); print a[1]; exit}')
    if [[ -n "$lat" ]]; then push H_LAT "$lat"; push H_OK 1
    else push H_LAT 0; push H_OK 0; fi
}

# last_of ARRAY_NAME [default] — safe last element (empty arrays allowed)
last_of() { local -n _lo="$1"; local n=${#_lo[@]}; ((n)) && printf "%s" "${_lo[n-1]}" || printf '%s' "${2:-0}"; }

# tail_of ARRAY_NAME N — last N elements, works when array is shorter than N
tail_of() { local -n _ta="$1"; local n=${#_ta[@]} k="$2" s; s=$((n > k ? n - k : 0)); ((n)) && printf '%s\n' "${_ta[@]:s}"; return 0; }

# Rolling metrics from history arrays
metrics() {
    local ok=0 n=${#H_OK[@]} v
    for v in "${H_OK[@]}"; do ((ok += v)); done
    LOSS=$(( n ? (n - ok) * 100 / n : 0 ))
    read -r LMIN LAVG LMAX LJIT <<<"$(printf '%s\n' "${H_LAT[@]}" | awk '$1>0{
            v=$1+0; if(c==0||v<mn)mn=v; if(v>mx)mx=v; s+=v; if(c>0){d=v-p; if(d<0)d=-d; j+=d} p=v; c++}
            END{ if(c==0){print "- - - 0"} else printf "%.1f %.1f %.1f %.1f\n", mn, s/c, mx, (c>1?j/(c-1):0) }')"
    if [[ "$LAVG" == "-" ]]; then SCORE=0; else SCORE=$(quality_score "$LAVG" "$LOSS" "$LJIT"); fi
    LAST_OK=$(last_of H_OK)
    CUR_RX=$(last_of H_RX); CUR_TX=$(last_of H_TX)
    LAST_LAT=$(last_of H_LAT)
}

# Side-by-side helper: prints two pre-rendered panel line arrays
two_cols() {
    local -n _l="$1" _r="$2"; local i max=${#_l[@]}
    ((${#_r[@]} > max)) && max=${#_r[@]}
    for ((i = 0; i < max; i++)); do
        printf '%s %s\e[K\n' "${_l[i]:-$(printf '%*s' "$LW" '')}" "${_r[i]:-}"
    done
}

render() {
    local cols rows W
    cols=$(term_cols); rows=$(term_rows)
    W=$((cols - 2)); ((W > 118)) && W=118; ((W < 76)) && W=76
    LW=$((W / 2)); local RW=$((W - LW - 1))
    local spark_w=$((W - 34)); ((spark_w > HIST_LEN)) && spark_w=$HIST_LEN

    local out
    out=$(
        printf '\e[H'
        if ((rows >= 40)); then wgp_banner | sed 's/$/\x1b[K/'; else
            printf '%s%s ◉ WiFi Guard Pro %s%s v%s — live network dashboard\e[K\n' "$C_BOLD" "$C_CYAN" "$C_RESET" "$C_GRAY" "$WGP_VERSION$C_RESET"
        fi
        printf ' %s%s  •  %s  •  up %s  •  refresh %ss  •  %s%s%s%s\e[K\n\e[K\n' "$C_GRAY" "$(now_ts)" "$(hostname)" \
            "$(human_duration "$(uptime_seconds)")" "$DASHBOARD_REFRESH" "$C_RESET$C_BOLD" "$(weather_line "${SCORE:-0}")" "$C_GRAY" \
            "$( ((PAUSED)) && printf '  %s⏸ PAUSED' "$C_YELLOW")$C_RESET"

        # ── CONNECTION + NETWORK panels ─────────────────────────────────
        local -a L=() R=() st latc
        if ((LAST_OK)) && ((LOSS < 50)); then st="$(badge_ok '● ONLINE')"
        elif ((LAST_OK)); then st="$(badge_warn '◐ UNSTABLE')"
        else st="$(badge_bad '○ OFFLINE')"; fi
        if awk -v a="$LAST_LAT" -v b="$LATENCY_BAD_MS" 'BEGIN{exit !(a>b)}'; then latc=$C_RED
        elif awk -v a="$LAST_LAT" -v b="$LATENCY_WARN_MS" 'BEGIN{exit !(a>b)}'; then latc=$C_YELLOW
        else latc=$C_GREEN; fi
        L+=("$(box_top "$LW" CONNECTION)")
        L+=("$(box_line "$LW" "Status    $st")")
        L+=("$(box_line "$LW" "Latency   ${latc}${C_BOLD}${LAST_LAT} ms${C_RESET}  ${C_GRAY}→ ${PING_TARGETS%% *}${C_RESET}")")
        L+=("$(box_line "$LW" "Jitter    ${LJIT} ms")")
        L+=("$(box_line "$LW" "Loss      $( ((LOSS > LOSS_WARN_PCT)) && printf '%s' "$C_RED" || printf '%s' "$C_GREEN")${LOSS} %${C_RESET} ${C_GRAY}(last ${#H_OK[@]} probes)${C_RESET}")")
        L+=("$(box_line "$LW" "Quality   $(score_bar "$SCORE" $((LW - 28)))  ${C_BOLD}$(score_grade "$SCORE")${C_RESET}")")
        L+=("$(box_bottom "$LW")")

        R+=("$(box_top "$RW" NETWORK)")
        R+=("$(box_line "$RW" "Interface ${C_BOLD}$IFC${C_RESET} ($IFTYPE) $( [[ "$IFSTATE" == UP || "$IFSTATE" == UNKNOWN ]] && printf '%s▲ UP' "$C_GREEN" || printf '%s▼ DOWN' "$C_RED")${C_RESET}")")
        R+=("$(box_line "$RW" "Local IP  ${C_GREEN}$IPV4${C_RESET}")")
        R+=("$(box_line "$RW" "Gateway   $GW")")
        R+=("$(box_line "$RW" "Public IP ${C_CYAN}${PUBIP:--}${C_RESET}")")
        if [[ -n "$SSID" ]]; then R+=("$(box_line "$RW" "Wi-Fi     $(signal_bars "$SIG") ${SSID:0:18} ${C_GRAY}${SIG}%${C_RESET}")")
        else R+=("$(box_line "$RW" "Wi-Fi     ${C_GRAY}not in use${C_RESET}")"); fi
        R+=("$(box_bottom "$RW")")
        two_cols L R

        # ── TRAFFIC panel ───────────────────────────────────────────────
        local rx_s tx_s lat_s
        local -a srx stx slat
        mapfile -t srx  < <(tail_of H_RX "$spark_w")
        mapfile -t stx  < <(tail_of H_TX "$spark_w")
        mapfile -t slat < <(tail_of H_LAT "$spark_w")
        rx_s=$(sparkline "${srx[@]}")
        tx_s=$(sparkline "${stx[@]}")
        lat_s=$(sparkline "${slat[@]}")
        box_top "$W" "TRAFFIC  ($IFC)"; printf '\e[K\n'
        box_line "$W" "${C_GREEN}↓ Download${C_RESET} $(printf '%-12s' "$(bits_rate "$CUR_RX")") ${C_GREEN}${rx_s}${C_RESET}"; printf '\e[K\n'
        box_line "$W" "${C_BLUE}↑ Upload  ${C_RESET} $(printf '%-12s' "$(bits_rate "$CUR_TX")") ${C_BLUE}${tx_s}${C_RESET}"; printf '\e[K\n'
        box_line "$W" "${C_GRAY}Session   ↓ $(human_bytes "$SESSION_RX")   ↑ $(human_bytes "$SESSION_TX")   •   since boot ↓ $(human_bytes "$PREV_RX")  ↑ $(human_bytes "$PREV_TX")${C_RESET}"; printf '\e[K\n'
        box_bottom "$W"; printf '\e[K\n'

        # ── LATENCY panel ───────────────────────────────────────────────
        box_top "$W" "LATENCY"; printf '\e[K\n'
        box_line "$W" "${C_YELLOW}${lat_s}${C_RESET}"; printf '\e[K\n'
        box_line "$W" "min ${C_GREEN}${LMIN}${C_RESET} ms   avg ${C_BOLD}${LAVG}${C_RESET} ms   max ${C_RED}${LMAX}${C_RESET} ms   jitter ${LJIT} ms"; printf '\e[K\n'
        box_bottom "$W"; printf '\e[K\n'

        # ── HEALTH panel ────────────────────────────────────────────────
        local qpct cap wstat
        qpct=$(awk -F= '$1=="used_pct"{print $2}' <<<"$QUOTA_KV")
        cap=$(awk -F= '$1=="used_human"{print $2}' <<<"$QUOTA_KV")
        if ((WATCH_ON)); then wstat="$(badge_ok 'WATCHING')"; else wstat="$(badge 'OFF' 245)"; fi
        box_top "$W" "HEALTH"; printf '\e[K\n'
        if ((DATA_CAP_GB > 0)); then
            box_line "$W" "Data cap  $(progress_bar "${qpct:-0}" 30)  $cap of ${DATA_CAP_GB} GB"
        else
            box_line "$W" "Data used ${C_BOLD}${cap:-0 B}${C_RESET} this cycle ${C_GRAY}(no cap set)${C_RESET}"
        fi; printf '\e[K\n'
        box_line "$W" "Watcher   $wstat  outages $(awk -F= '$1=="outages"{print $2}' <<<"$WATCH_KV")  •  uptime $(awk -F= '$1=="uptime_pct"{print $2}' <<<"$WATCH_KV") %"; printf '\e[K\n'
        box_bottom "$W"; printf '\e[K\n'

        # ── Footer ──────────────────────────────────────────────────────
        printf ' %s[q]%s quit  %s[p]%s pause  %s[r]%s report  %s[d]%s doctor  %s[s]%s speed test  %s[w]%s watcher on/off' \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        [[ -n "$FLASH" ]] && printf '   %s%s%s' "$C_MAGENTA" "$FLASH" "$C_RESET"
        printf '\e[K\n\e[J'
    )
    printf '%s' "$out"
}

# Run a full-screen command outside the dashboard, then come back
run_outside() {
    scr_alt_off; cur_show; stty echo 2>/dev/null; clear
    "$@"
    printf '\n%sPress any key to return to the dashboard…%s' "$C_GRAY" "$C_RESET"
    read -rsn1
    stty -echo 2>/dev/null; scr_alt_on; cur_hide; scr_clear
}

dashboard_main() {
    require_cmds ping ip awk || return 1
    trap dash_cleanup INT TERM EXIT
    scr_alt_on; cur_hide; stty -echo 2>/dev/null; scr_clear
    log_info dashboard "Dashboard opened"
    refresh_static
    local key
    while true; do
        if ((!PAUSED)); then
            ((TICK % 15 == 0)) && refresh_static
            sample; metrics; ((TICK++))
        fi
        render
        FLASH=""
        key=""
        read -rsn1 -t "$DASHBOARD_REFRESH" key
        case "$key" in
            q|Q) break ;;
            p|P) PAUSED=$((1 - PAUSED)) ;;
            r|R) FLASH="Report saved → $(bash "$WGP_MODULES/05-reporting/report.sh" | strip_ansi | sed 's|.*/||')" ;;
            d|D) run_outside bash "$WGP_MODULES/01-connectivity/diagnose.sh" ;;
            s|S) run_outside bash "$WGP_MODULES/01-connectivity/speedtest.sh" ;;
            w|W) if watch_running; then watch_stop >/dev/null; FLASH="Outage watcher stopped"
                 else watch_start >/dev/null; FLASH="Outage watcher started"; fi
                 refresh_static ;;
        esac
    done
    dash_cleanup
}
# (dash_cleanup clears its own traps so it only runs once)

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then dashboard_main; fi
