#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — Wi-Fi power tools : ★ Channel Spectrum & Best-Channel Advisor
#  modules/08-wifitools/spectrum.sh
#
#  • Scans nearby networks (nmcli, falling back to `iw dev <if> scan`)
#  • Draws a vertical bar chart per band (2.4 GHz / 5 GHz), one column per
#    channel, bar height = summed signal, colour = congestion, own channel ▼
#  • Recommends the quietest channel for your router
#
#  Usage:  bash spectrum.sh [--live | --best BAND | --help]
# =============================================================================
# shellcheck source=../02-netinfo/wifi.sh
source "$(dirname "${BASH_SOURCE[0]}")/../02-netinfo/wifi.sh"

SPEC_CANDS_24="1 6 11"
SPEC_CANDS_5="36 40 44 48 149 153 157 161"
SPEC_ROWS=8

# parse_nmcli_wifi (stdin: `nmcli -t -f SSID,CHAN,SIGNAL,FREQ dev wifi list`)
#   → "chan signal band ssid" per line (band = 2.4 | 5). Escape-aware: '\:' in
#   an SSID is a literal colon, '\\' a literal backslash.
parse_nmcli_wifi() {
    awk -F: '
    {
        gsub(/\\\\/, "\002"); gsub(/\\:/, "\001")
        n = split($0, f, ":")
        if (n < 4) next
        ssid = f[1]; chan = f[2] + 0; sig = f[3] + 0; freq = f[4] + 0
        if (chan <= 0) next
        gsub(/\001/, ":", ssid); gsub(/\002/, "\\", ssid)
        if (ssid == "") ssid = "<hidden>"
        band = (freq >= 5925) ? "6" : ((freq >= 4900 || (freq == 0 && chan > 14)) ? "5" : "2.4")
        print chan, sig, band, ssid
    }'
}

# parse_iw_scan (stdin: `iw dev IF scan`) → same format as parse_nmcli_wifi
parse_iw_scan() {
    awk '
    function flush() {
        if (freq > 0) {
            if (freq == 2484) chan = 14
            else if (freq < 3000) chan = int((freq - 2407) / 5)
            else if (freq >= 5925) chan = int((freq - 5950) / 5)
            else chan = int((freq - 5000) / 5)
            p = (dbm + 90) * 100 / 60; if (p < 0) p = 0; if (p > 100) p = 100
            print chan, int(p), (freq >= 5925 ? "6" : (freq >= 4900 ? "5" : "2.4")), (ssid == "" ? "<hidden>" : ssid)
        }
        freq = 0; dbm = -100; ssid = ""
    }
    /^BSS / { flush() }
    /^[ \t]*freq:/   { freq = $2 + 0 }
    /^[ \t]*signal:/ { dbm = $2 + 0 }
    /^[ \t]*SSID:/   { sub(/^[ \t]*SSID: ?/, ""); ssid = $0 }
    END { flush() }'
}

# channel_scores BAND [extra channels...]  (stdin: parsed lines)
#   → "chan score" for each candidate channel (lower = quieter).
#   2.4 GHz: any AP within ±4 channels interferes, weighted by signal and
#   overlap distance (same channel 100 %, 4 away 20 %).
#   5 GHz: only same-channel APs count.
channel_scores() {
    local band="${1:-2.4}"; shift
    local cands="$SPEC_CANDS_24"
    [[ "$band" == "5" ]] && cands="$SPEC_CANDS_5"
    awk -v band="$band" -v cands="$cands $*" '
    BEGIN {
        n = split(cands, c, " ")
        for (i = 1; i <= n; i++) if (!(c[i] in seen)) { seen[c[i]] = 1; order[++m] = c[i] }
    }
    $3 == band { ch[++k] = $1; sg[k] = $2 }
    END {
        for (i = 1; i <= m; i++) {
            x = order[i]; t = 0
            for (j = 1; j <= k; j++) {
                d = ch[j] - x; if (d < 0) d = -d
                if (band == "2.4") { if (d <= 4) t += sg[j] * (5 - d) / 5 }
                else if (d == 0) t += sg[j]
            }
            printf "%d %d\n", x, t + 0.5
        }
    }'
}

# best_channel BAND  (stdin: parsed lines) → channel with the lowest score
best_channel() {
    channel_scores "$1" | awk 'NR == 1 || $2 < min { min = $2; best = $1 } END { print best }'
}

# spectrum_scan_raw → parsed lines on stdout (empty + warning when impossible)
spectrum_scan_raw() {
    local ifc
    if has_cmd nmcli; then
        nmcli -t -f SSID,CHAN,SIGNAL,FREQ dev wifi list --rescan auto 2>/dev/null | parse_nmcli_wifi
    elif has_cmd iw; then
        ifc=$(wifi_iface) || return 0
        iw dev "$ifc" scan 2>/dev/null | parse_iw_scan
    else
        msg_warn "Neither nmcli nor iw found. Install one: sudo apt install network-manager iw" >&2
    fi
}

# Congestion colour for a summed-signal value
_spec_color() {
    local s="${1:-0}"
    if   ((s < 50)); then printf '%s' "$C_GREEN"
    elif ((s < 100)); then printf '%s' "$C_YELLOW"
    else printf '%s' "$C_RED"; fi
}

# _spec_chart BAND PARSED OWN_CHAN — vertical bar chart for one band
_spec_chart() {
    local band="$1" parsed="$2" own="$3"
    local -A sum=()
    local ch s chans=() maxsum=100 r h col
    while read -r ch s; do
        [[ -n "$ch" ]] || continue
        sum[$ch]=$s; ((s > maxsum)) && maxsum=$s
    done < <(awk -v b="$band" '$3 == b { t[$1] += $2 } END { for (c in t) print c, t[c] }' <<<"$parsed")
    if [[ "$band" == "2.4" ]]; then
        chans=(1 2 3 4 5 6 7 8 9 10 11 12 13)
    else
        # shellcheck disable=SC2086
        mapfile -t chans < <(printf '%s\n' $SPEC_CANDS_5 "${!sum[@]}" | sort -nu)
    fi
    if ((${#sum[@]} == 0)); then
        printf '  %sNo networks seen on %s GHz.%s\n' "$C_GRAY" "$band" "$C_RESET"
    fi
    printf '  %s%s GHz%s   %s(bar height = summed signal of all networks on the channel)%s\n' \
        "$C_BOLD" "$band" "$C_RESET" "$C_GRAY" "$C_RESET"
    # own-channel marker row
    printf '     '
    for ch in "${chans[@]}"; do
        if [[ "$ch" == "$own" ]]; then printf '%s▼   %s' "$C_CYAN" "$C_RESET"; else printf '    '; fi
    done
    printf '\n'
    for ((r = SPEC_ROWS; r >= 1; r--)); do
        printf '     '
        for ch in "${chans[@]}"; do
            s=${sum[$ch]:-0}
            h=$(((s * SPEC_ROWS + maxsum - 1) / maxsum))
            if ((h >= r)); then col=$(_spec_color "$s"); printf '%s██%s  ' "$col" "$C_RESET"
            else printf '    '; fi
        done
        printf '\n'
    done
    printf '     %s' "$C_GRAY"
    for ch in "${chans[@]}"; do printf '%-4s' "$ch"; done
    printf '%s\n\n' "$C_RESET"
}

# _spec_recommend BAND PARSED OWN_CHAN OWN_BAND
_spec_recommend() {
    local band="$1" parsed="$2" own="$3" own_band="$4" best bscore oscore
    best=$(best_channel "$band" <<<"$parsed")
    bscore=$(channel_scores "$band" <<<"$parsed" | awk -v c="$best" '$1 == c { print $2 }')
    if [[ "$band" == "$own_band" && -n "$own" ]]; then
        oscore=$(channel_scores "$band" "$own" <<<"$parsed" | awk -v c="$own" '$1 == c { print $2 }')
        if ((bscore < oscore)); then
            msg_info "Your router is on channel $own (score ${oscore:-0}). Switch to channel $best (score $bscore) in the router settings."
        else
            msg_ok "Your router is on channel $own (score ${oscore:-0}) — already among the quietest options."
        fi
    else
        msg_info "Quietest $band GHz channel: $best (score $bscore)."
    fi
}

spectrum_show() {
    section "Wi-Fi Channel Spectrum  •  $(now_ts)"
    local parsed kv own="" own_band="" freq
    parsed=$(spectrum_scan_raw)
    if [[ -z "$parsed" ]]; then
        msg_warn "No networks found (no Wi-Fi adapter, scan needs sudo with iw, or nothing in range)."
        return 0
    fi
    kv=$(wifi_kv 2>/dev/null) || kv=""
    own=$(awk -F= '$1 == "channel" { print $2 }' <<<"$kv")
    freq=$(awk -F= '$1 == "freq" { print $2 + 0 }' <<<"$kv")
    if [[ "$own" =~ ^[0-9]+$ ]]; then
        if ((freq >= 4900 || (freq == 0 && own > 14))); then own_band=5; else own_band=2.4; fi
    else
        own=""
    fi
    printf '  %s●%s low  %s●%s medium  %s●%s crowded     %s▼%s = your channel\n\n' \
        "$C_GREEN" "$C_RESET" "$C_YELLOW" "$C_RESET" "$C_RED" "$C_RESET" "$C_CYAN" "$C_RESET"
    local b
    for b in 2.4 5; do
        _spec_chart "$b" "$parsed" "$([[ "$b" == "$own_band" ]] && echo "$own")"
    done
    for b in 2.4 5; do
        grep -q " $b " <<<"$parsed" || [[ "$b" == "$own_band" ]] || continue
        _spec_recommend "$b" "$parsed" "$own" "$own_band"
    done
    log_info spectrum "Spectrum scan: $(wc -l <<<"$parsed") networks"
}

spectrum_live() {
    if [[ ! -t 1 ]]; then spectrum_show; return; fi
    trap 'cur_show; scr_alt_off; return 0' INT
    scr_alt_on; cur_hide
    local k=""
    while true; do
        scr_clear
        spectrum_show
        printf '\n  %sRefreshing every 5 s — press q to quit%s\n' "$C_GRAY" "$C_RESET"
        read -rsn1 -t 5 k || true
        [[ "$k" == "q" || "$k" == "Q" ]] && break
        k=""
    done
    cur_show; scr_alt_off
    trap - INT
}

_spectrum_usage() {
    cat <<'USAGE'
Usage: spectrum.sh [--live | --best 2.4|5 | --help]
  (no args)   scan once, draw the channel charts and recommend a channel
  --live      redraw every 5 seconds until q is pressed
  --best BAND print only the best channel number for BAND (2.4 or 5)
USAGE
}

if wgp_is_main; then
    case "${1:-}" in
        --live) spectrum_live ;;
        --best) spectrum_scan_raw | best_channel "${2:-2.4}"; echo ;;
        -h|--help) _spectrum_usage ;;
        *) spectrum_show ;;
    esac
fi
