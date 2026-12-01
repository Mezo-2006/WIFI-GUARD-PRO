#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Public IP & ISP lookup
#  modules/02-netinfo/public_ip.sh
#
#  Shows the public (WAN) IP address, ISP / organisation, city, country and
#  timezone. Results are cached for 10 minutes to avoid rate limits.
#
#  Usage:  bash public_ip.sh [--kv | --refresh]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

PUBIP_CACHE="$WGP_STATE_DIR/public_ip.json"
PUBIP_TTL=600

# json_field KEY (stdin: flat JSON) → value   (tiny parser, no jq required)
json_field() {
    sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1
}

public_ip_fetch() {
    local age=$((PUBIP_TTL + 1))
    [[ -f "$PUBIP_CACHE" ]] && age=$(( $(now_epoch) - $(stat -c %Y "$PUBIP_CACHE" 2>/dev/null || echo 0) ))
    if ((age > PUBIP_TTL)) || [[ "${1:-}" == "--refresh" ]]; then
        has_cmd curl || return 1
        curl -s -m 6 "$PUBLIC_IP_URL" 2>/dev/null | tr -d '\n' > "$PUBIP_CACHE.tmp" \
            && [[ -s "$PUBIP_CACHE.tmp" ]] && mv "$PUBIP_CACHE.tmp" "$PUBIP_CACHE"
        rm -f "$PUBIP_CACHE.tmp"
    fi
    [[ -s "$PUBIP_CACHE" ]] && cat "$PUBIP_CACHE"
}

public_ip_kv() {
    local j
    j=$(public_ip_fetch "$@") || { echo "public_ip=-"; return 1; }
    echo "public_ip=$(json_field ip <<<"$j")"
    echo "isp=$(json_field org <<<"$j")"
    echo "city=$(json_field city <<<"$j")"
    echo "region=$(json_field region <<<"$j")"
    echo "country=$(json_field country <<<"$j")"
    echo "timezone=$(json_field timezone <<<"$j")"
}

public_ip_show() {
    section "Public IP & ISP"
    local kv
    kv=$(public_ip_kv "$@")
    local ip; ip=$(awk -F= '$1=="public_ip"{print $2}' <<<"$kv")
    if [[ -z "$ip" || "$ip" == "-" ]]; then msg_warn "Could not reach $PUBLIC_IP_URL (offline?)"; return 1; fi
    kv "Public IP" "${C_BOLD}${C_GREEN}$ip${C_RESET}"
    kv "ISP / Org" "$(awk -F= '$1=="isp"{print $2}' <<<"$kv")"
    kv "Location"  "$(awk -F= '$1=="city"{c=$2} $1=="region"{r=$2} $1=="country"{k=$2} END{print c", "r", "k}' <<<"$kv")"
    kv "Timezone"  "$(awk -F= '$1=="timezone"{print $2}' <<<"$kv")"
    log_info publicip "public_ip=$ip"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv) shift; public_ip_kv "$@" ;;
        *)    public_ip_show "$@" ;;
    esac
fi
