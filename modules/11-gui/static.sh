#!/usr/bin/env bash
# WiFi Guard Pro — GUI helper: slow-changing facts as key=value lines
# (interface, addresses, Wi-Fi, public IP, data cap, outage stats, installed tools).
# Used by server.py every ~15 s. Run alone:  bash static.sh
GUI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/common.sh
source "$GUI_DIR/../../lib/common.sh"
# shellcheck source=/dev/null
for f in "$WGP_MODULES"/01-connectivity/{connectivity,outage_watch}.sh \
         "$WGP_MODULES"/02-netinfo/{netinfo,wifi,public_ip}.sh \
         "$WGP_MODULES"/03-usage/{usage,quota}.sh; do source "$f"; done

ifc=$(default_iface)
echo "ifc=$ifc"
echo "ipv4=$(iface_ipv4 "$ifc" | awk '{print $1}')"
echo "gw=$(default_gateway)"
echo "state=$(list_interfaces | awk -v i="$ifc" '$1==i{print $2}')"
echo "type=$(iface_type "$ifc")"
echo "dns=$(dns_servers)"
echo "host=$(hostname 2>/dev/null)"
w=$(wifi_kv 2>/dev/null)
echo "ssid=$(awk -F= '$1=="ssid"{print $2}' <<<"$w")"
echo "signal=$(awk -F= '$1=="signal"{print $2}' <<<"$w")"
echo "channel=$(awk -F= '$1=="channel"{print $2}' <<<"$w")"
echo "security=$(awk -F= '$1=="security"{print $2}' <<<"$w")"
if [[ -s "$PUBIP_CACHE" ]]; then
    echo "pubip=$(json_field ip < "$PUBIP_CACHE")"
    echo "isp=$(json_field org < "$PUBIP_CACHE")"
    echo "city=$(json_field city < "$PUBIP_CACHE")"
    echo "country=$(json_field country < "$PUBIP_CACHE")"
fi
( public_ip_fetch >/dev/null 2>&1 & )
quota_kv 2>/dev/null | sed 's/^/q_/'
outage_stats 2>/dev/null | sed 's/^/o_/'
if watch_running; then echo "watch=1"; else echo "watch=0"; fi
echo "reports=$(find "$REPORT_DIR" -maxdepth 1 -name '*.txt' 2>/dev/null | wc -l)"
