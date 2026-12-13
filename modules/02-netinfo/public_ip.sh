#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Public IP & ISP lookup
#  modules/02-netinfo/public_ip.sh
#
#  Shows the public (WAN) IP address, ISP / organisation, city, country and
#  timezone. Results are cached for 10 minutes to avoid rate limits.
#
#  PRIVACY: the only data that leaves the machine is the request itself. Your
#  public IP is visible to whichever service answers (it sees it anyway, it is
#  the source address of the connection). We send a plain HTTPS GET: no
#  identifiers, no cookies, no custom headers. Plain http:// is refused.
#  Services are tried in this order, and we stop at the first good answer:
#    1. $PUBLIC_IP_URL      (default https://ipinfo.io/json)   IP + ISP + place
#    2. https://ipwho.is/                                       IP + ISP + place
#    3. https://api.ipify.org                                   IP only
#  Why three? One service can be blocked or unreachable on some networks
#  (ipinfo.io is on the student's), and the feature should not fail for that.
#  The "source=" line tells you which one answered.
#
#  Usage:  bash public_ip.sh [--kv | --refresh]
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

# The cache holds the NORMALISED answer as one flat JSON object, so its format
# does not depend on which service answered, and the dashboard (Member 4) can
# still read it with: json_field ip < "$PUBIP_CACHE"   (old files are not read)
PUBIP_CACHE="$WGP_STATE_DIR/public_ip.cache.json"
PUBIP_TTL=600
PUBIP_FALLBACK_URL="https://ipwho.is/"
PUBIP_LASTRESORT_URL="https://api.ipify.org"

# json_field KEY (stdin: flat JSON) → value   (tiny parser, no jq required)
json_field() {
    sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1
}

# pubip_to_json (stdin: key=value lines) → one flat JSON line; public_ip → "ip".
# Quotes and backslashes are removed from values so the JSON cannot break.
pubip_to_json() {
    awk -F= '{ k=$1; v=substr($0, index($0,"=")+1); gsub(/["\\]/, "", v)
               if (k=="public_ip") k="ip"
               s = s (s==""?"":", ") "\"" k "\": \"" v "\"" }
             END { print "{" s "}" }'
}

# pubip_from_json (stdin: our cache) → key=value lines again (nothing if no valid ip)
pubip_from_json() {
    local j s; j=$(cat)
    pubip_emit "$(json_field ip <<<"$j")" "$(json_field isp <<<"$j")" \
        "$(json_field city <<<"$j")" "$(json_field region <<<"$j")" \
        "$(json_field country <<<"$j")" "$(json_field timezone <<<"$j")" || return 1
    s=$(json_field source <<<"$j")
    printf 'source=%s\n' "${s:--}"
}

# pubip_is_ip TEXT → success when TEXT looks like an IPv4 or IPv6 address
pubip_is_ip() {
    [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ || "$1" =~ ^[0-9A-Fa-f:]*:[0-9A-Fa-f:]+$ ]]
}

# pubip_emit IP ISP CITY REGION COUNTRY TIMEZONE → our normalised key=value lines
# (an empty field becomes "-"; no valid IP means no output at all)
pubip_emit() {
    pubip_is_ip "$1" || return 1
    printf 'public_ip=%s\nisp=%s\ncity=%s\nregion=%s\ncountry=%s\ntimezone=%s\n' \
        "$1" "${2:--}" "${3:--}" "${4:--}" "${5:--}" "${6:--}"
}

# --- pure parsers: raw service answer on stdin → normalised lines on stdout ---
# Each prints nothing when the answer is not usable (error page, rate limit...).

# ipinfo.io:  {"ip","city","region","country":"EG","org":"AS8452 TE Data","timezone"}
pubip_parse_ipinfo() {
    local j; j=$(tr -d '\n')
    pubip_emit "$(json_field ip <<<"$j")" "$(json_field org <<<"$j")" \
        "$(json_field city <<<"$j")" "$(json_field region <<<"$j")" \
        "$(json_field country <<<"$j")" "$(json_field timezone <<<"$j")"
}

# ipwho.is (pretty-printed, one key per line):  "success": true, "ip", "city",
# "region", "country_code":"EG", "connection":{"isp"}, "timezone":{"id"}
pubip_parse_ipwho() {
    local j; j=$(cat)
    grep -q '"success"[[:space:]]*:[[:space:]]*true' <<<"$j" || return 1
    pubip_emit "$(json_field ip <<<"$j")" "$(json_field isp <<<"$j")" \
        "$(json_field city <<<"$j")" "$(json_field region <<<"$j")" \
        "$(json_field country_code <<<"$j")" "$(json_field id <<<"$j")"
}

# api.ipify.org: the body is just the address as text. No ISP or location.
pubip_parse_plain() {
    local ip; ip=$(tr -d '[:space:]')
    pubip_emit "$ip"
}

# pubip_query URL → body on stdout (fails on HTTP errors, short timeouts)
#   --proto =https      refuse anything that is not HTTPS (also on redirects)
#   --connect-timeout 3 / -m 4   give up fast, so 3 services fit in ~12 s
#   -f                  an HTTP error (e.g. 429 rate limit) counts as a failure
pubip_query() {
    curl -s -f --proto '=https' --proto-redir '=https' \
        --connect-timeout 3 -m 4 "$1" 2>/dev/null
}

# pubip_host URL → "ipinfo.io" (shown as the source)
pubip_host() { sed -E 's#^https://([^/:]+).*#\1#' <<<"$1"; }

# public_ip_lookup → normalised lines + source=HOST from the first service that
# answers properly; returns 1 when none does.
public_ip_lookup() {
    local entry url kind body out tried=" "
    for entry in "$PUBLIC_IP_URL|ipinfo" "$PUBIP_FALLBACK_URL|ipwho" "$PUBIP_LASTRESORT_URL|plain"; do
        url=${entry%|*}; kind=${entry##*|}
        [[ "$tried" == *" $url "* ]] && continue    # same URL configured twice
        tried+="$url "
        body=$(pubip_query "$url") || continue
        out=$("pubip_parse_$kind" <<<"$body") || continue
        [[ -n "$out" ]] || continue
        printf '%s\nsource=%s\n' "$out" "$(pubip_host "$url")"
        return 0
    done
    return 1
}

# pubip_cache_ok → the cache file exists and holds a valid "ip" field
pubip_cache_ok() {
    [[ -s "$PUBIP_CACHE" ]] && pubip_is_ip "$(json_field ip < "$PUBIP_CACHE")"
}

public_ip_fetch() {
    local age=$((PUBIP_TTL + 1)) fresh
    pubip_cache_ok && age=$(( $(now_epoch) - $(stat -c %Y "$PUBIP_CACHE" 2>/dev/null || echo 0) ))
    if ((age > PUBIP_TTL)) || [[ "${1:-}" == "--refresh" ]]; then
        has_cmd curl || return 1
        if fresh=$(public_ip_lookup); then
            mkdir -p "$WGP_STATE_DIR"
            # BASHPID, not $$: each background fetch (dashboard) gets its own temp file
            pubip_to_json <<<"$fresh" > "$PUBIP_CACHE.$BASHPID" && mv "$PUBIP_CACHE.$BASHPID" "$PUBIP_CACHE"
            rm -f "$PUBIP_CACHE.$BASHPID"
        fi
    fi
    # an old cached answer is still better than nothing when we are offline
    pubip_cache_ok && pubip_from_json < "$PUBIP_CACHE"
}

public_ip_kv() {
    local j
    j=$(public_ip_fetch "$@") || { echo "public_ip=-"; return 1; }
    echo "$j"
}

public_ip_show() {
    section "Public IP & ISP"
    local kv
    kv=$(public_ip_kv "$@")
    local ip; ip=$(awk -F= '$1=="public_ip"{print $2}' <<<"$kv")
    if [[ -z "$ip" || "$ip" == "-" ]]; then
        if has_cmd curl; then msg_warn "Could not reach any public-IP service (offline?)"
        else msg_warn "curl is not installed — run: sudo apt install curl"; fi
        return 1
    fi
    local place
    place=$(awk -F= '$2!="" && $2!="-" && ($1=="city"||$1=="region"||$1=="country"){a[$1]=$2}
        END{s=""; split("city region country",o," ")
            for(i=1;i<=3;i++) if(a[o[i]]!="") s=s (s==""?"":", ") a[o[i]]
            print (s==""?"-":s)}' <<<"$kv")
    kv "Public IP" "${C_BOLD}${C_GREEN}$ip${C_RESET}"
    kv "ISP / Org" "$(awk -F= '$1=="isp"{print $2}' <<<"$kv")"
    kv "Location"  "$place"
    kv "Timezone"  "$(awk -F= '$1=="timezone"{print $2}' <<<"$kv")"
    kv "Source"    "$(awk -F= '$1=="source"{print $2}' <<<"$kv")"
    log_info publicip "public_ip=$ip"
}

if wgp_is_main; then
    case "${1:-}" in
        --kv) shift; public_ip_kv "$@" ;;
        *)    public_ip_show "$@" ;;
    esac
fi
