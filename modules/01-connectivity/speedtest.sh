#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : ★ Speed Test
#  modules/01-connectivity/speedtest.sh
#
#  Measures download & upload throughput with curl (no extra packages) and
#  combines it with latency into an overall connection grade.
#
#  Usage:  bash speedtest.sh [--kv]
# =============================================================================
# shellcheck source=connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/connectivity.sh"

SPEED_UP_BYTES=$((5 * 1024 * 1024))

# speed_download → bytes/sec
speed_download() {
    curl -s -o /dev/null -m 20 -w '%{speed_download}' "$SPEEDTEST_URL" 2>/dev/null | cut -d. -f1
}

# speed_upload → bytes/sec
speed_upload() {
    head -c "$SPEED_UP_BYTES" /dev/zero 2>/dev/null \
        | curl -s -o /dev/null -m 20 -w '%{speed_upload}' --data-binary @- "$SPEEDTEST_UP_URL" 2>/dev/null \
        | cut -d. -f1
}

# speed_rating MBPS → label
speed_rating() {
    awk -v m="${1:-0}" 'BEGIN{
        if (m >= 100) print "Blazing ⚡"; else if (m >= 50) print "Excellent";
        else if (m >= 20) print "Good"; else if (m >= 5) print "Fair"; else print "Slow"
    }'
}

speedtest_kv() {
    local lat down up down_mbps up_mbps
    lat=$(conn_quick) || lat="-"
    down=$(speed_download); down=${down:-0}
    up=$(speed_upload);     up=${up:-0}
    down_mbps=$(awk -v b="$down" 'BEGIN{printf "%.2f", b*8/1e6}')
    up_mbps=$(awk -v b="$up" 'BEGIN{printf "%.2f", b*8/1e6}')
    echo "ping_ms=$lat"
    echo "download_Bps=$down"
    echo "upload_Bps=$up"
    echo "download_mbps=$down_mbps"
    echo "upload_mbps=$up_mbps"
    echo "rating=$(speed_rating "$down_mbps")"
    log_info speedtest "down=${down_mbps}Mbps up=${up_mbps}Mbps ping=${lat}ms"
}

speedtest_show() {
    require_cmds curl || return 1
    section "Speed Test  •  $(now_ts)"
    local lat down up
    lat=$(spin_run "Measuring latency…" conn_quick) || lat="-"
    kv "Ping" "${lat} ms"
    down=$(spin_run "Downloading 10 MB test file…" speed_download); down=${down:-0}
    kv "Download" "${C_GREEN}$(bits_rate "$down")${C_RESET}  ($(human_rate "$down"))"
    up=$(spin_run "Uploading 5 MB…" speed_upload); up=${up:-0}
    kv "Upload" "${C_CYAN}$(bits_rate "$up")${C_RESET}  ($(human_rate "$up"))"
    local mbps; mbps=$(awk -v b="$down" 'BEGIN{printf "%.2f", b*8/1e6}')
    kv "Rating" "${C_BOLD}$(speed_rating "$mbps")${C_RESET}"
    log_info speedtest "down=$(bits_rate "$down") up=$(bits_rate "$up") ping=${lat}ms"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv) speedtest_kv ;;
        *)    speedtest_show ;;
    esac
fi
