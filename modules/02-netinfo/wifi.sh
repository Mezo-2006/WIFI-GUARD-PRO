#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Wi-Fi Analyzer
#  modules/02-netinfo/wifi.sh
#
#  • Current SSID, signal strength (% + bars), channel, frequency, bitrate,
#    security — via nmcli, falling back to iw or /proc/net/wireless
#  • Nearby networks scan, sorted by signal, with channel congestion hint
#
#  Usage:  bash wifi.sh [--kv | --scan]
# =============================================================================
# shellcheck source=netinfo.sh
source "$(dirname "${BASH_SOURCE[0]}")/netinfo.sh"

wifi_iface() {
    local n
    for n in /sys/class/net/*; do
        n=${n##*/}
        [[ "$(iface_type "$n")" == "wifi" ]] && { echo "$n"; return 0; }
    done
    return 1
}

# dbm_to_pct DBM → 0..100   (-90 dBm = 0 %, -30 dBm = 100 %)
dbm_to_pct() {
    awk -v d="${1:--100}" 'BEGIN{p=(d+90)*100/60; if(p<0)p=0; if(p>100)p=100; printf "%d", p}'
}

signal_label() {
    local p="${1:-0}"
    if   ((p >= 75)); then echo "Excellent"
    elif ((p >= 50)); then echo "Good"
    elif ((p >= 30)); then echo "Fair"
    else echo "Weak"; fi
}

# wifi_kv → ssid, signal, channel, freq, rate, security
wifi_kv() {
    local ifc
    ifc=$(wifi_iface) || { echo "wifi=none"; return 1; }
    echo "wifi_iface=$ifc"
    if has_cmd nmcli; then
        # Escaped-colon safe parse of terse output
        nmcli -t -f ACTIVE,SSID,SIGNAL,CHAN,FREQ,RATE,SECURITY dev wifi 2>/dev/null \
            | sed 's/\\:/;/g' | awk -F: '$1=="yes"{
                printf "ssid=%s\nsignal=%s\nchannel=%s\nfreq=%s\nrate=%s\nsecurity=%s\n", $2,$3,$4,$5,$6,($7==""?"open":$7); exit}'
    elif has_cmd iw; then
        iw dev "$ifc" link 2>/dev/null | awk '
            /SSID:/ {sub(/^[ \t]*SSID: /,""); print "ssid=" $0}
            /signal:/ {d=$2; p=(d+90)*100/60; if(p<0)p=0; if(p>100)p=100; printf "signal=%d\n", p}
            /freq:/ {print "freq=" $2 " MHz"}
            /tx bitrate:/ {print "rate=" $3 " " $4}'
    elif [[ -r /proc/net/wireless ]]; then
        awk -v i="$ifc:" '$1==i{q=$3; sub(/\./,"",q); printf "signal=%d\n", q*100/70}' /proc/net/wireless
    fi
}

wifi_show() {
    section "Wi-Fi  •  $(now_ts)"
    local kv
    if ! kv=$(wifi_kv); then
        msg_warn "No wireless interface detected (wired connection or VM)."
        return 0
    fi
    local ssid sig
    ssid=$(awk -F= '$1=="ssid"{print $2}' <<<"$kv")
    sig=$(awk -F= '$1=="signal"{print $2}' <<<"$kv"); sig=${sig:-0}
    if [[ -z "$ssid" ]]; then msg_warn "Wi-Fi adapter present but not connected."; return 0; fi
    kv "SSID"      "${C_BOLD}$ssid${C_RESET}"
    kv "Signal"    "$(signal_bars "$sig") $sig %  ($(signal_label "$sig"))"
    kv "Channel"   "$(awk -F= '$1=="channel"{print $2}' <<<"$kv" | sed 's/^$/-/')"
    kv "Frequency" "$(awk -F= '$1=="freq"{print $2}' <<<"$kv" | sed 's/^$/-/')"
    kv "Bitrate"   "$(awk -F= '$1=="rate"{print $2}' <<<"$kv" | sed 's/^$/-/')"
    kv "Security"  "$(awk -F= '$1=="security"{print $2}' <<<"$kv" | sed 's/^$/-/')"
    log_info wifi "ssid=$ssid signal=$sig%"
}

wifi_scan() {
    section "Nearby Wi-Fi Networks"
    if ! has_cmd nmcli; then msg_warn "nmcli (NetworkManager) needed for scanning."; return 0; fi
    printf '  %s%-28s %-8s %-5s %-14s %s%s\n' "$C_BOLD" SSID SIGNAL CHAN SECURITY BARS "$C_RESET"
    nmcli -t -f SSID,SIGNAL,CHAN,SECURITY dev wifi list --rescan auto 2>/dev/null \
        | sed 's/\\:/;/g' | awk -F: '$1!=""' | sort -t: -k2 -nr | head -20 \
        | while IFS=: read -r ssid sig chan sec; do
            printf '  %-28.28s %-8s %-5s %-14.14s %s\n' "$ssid" "$sig%" "$chan" "${sec:-open}" "$(signal_bars "$sig")"
        done
    echo
    local busy
    busy=$(nmcli -t -f CHAN dev wifi list 2>/dev/null | sort | uniq -c | sort -nr | head -1)
    [[ -n "$busy" ]] && msg_info "Most congested channel: $(awk '{print $2" ("$1" networks)"}' <<<"$busy") — prefer a quieter one."
    log_info wifi "Scanned nearby networks"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)   wifi_kv ;;
        --scan) wifi_scan ;;
        *)      wifi_show ;;
    esac
fi
