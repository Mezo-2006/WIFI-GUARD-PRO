#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — Lab instruments (Bash does the measuring)
#  modules/11-gui/lab.sh
#
#  world  time a TCP handshake to a server in 12 cities, all at once.
#         Prints "region|ms" as each one answers (ms = - when it does not).
#         The servers are Amazon's public regional endpoints; like any web
#         visit they see your public address. Nothing else is sent.
#  doors  list the ports this computer is listening on: "proto|port|scope|program"
#         scope = local (only this computer) or network (others can knock)
#
#  Usage:  bash lab.sh world|doors
# =============================================================================
LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/common.sh
source "$LAB_DIR/../../lib/common.sh"

LAB_REGIONS="us-east-1 us-west-2 sa-east-1 eu-west-2 eu-central-1 me-central-1
             ap-south-1 ap-southeast-1 ap-northeast-1 ap-southeast-2 af-south-1 ca-central-1"

# handshake_ms LOOKUP CONNECT (seconds, from curl) → whole milliseconds, or -
handshake_ms() {
    LC_ALL=C awk -v l="${1:-0}" -v c="${2:-0}" 'BEGIN { if (c + 0 <= 0) print "-"; else printf "%d\n", (c - l) * 1000 + 0.5 }'
}

time_region() {
    local out lookup connect best="-" ms i
    for i in 1 2; do                      # best of two: one slow packet should not count
        out=$(LC_ALL=C curl -s -o /dev/null -m 4 -w '%{time_namelookup} %{time_connect}' "https://dynamodb.$1.amazonaws.com/" 2>/dev/null)
        read -r lookup connect <<<"$out"
        ms=$(handshake_ms "$lookup" "$connect")
        [[ $ms != - ]] && { [[ $best == - ]] || (( ms < best )); } && best=$ms
    done
    echo "$1|$best"
}

lab_world() {
    has_cmd curl || { echo "curl is not installed:  sudo apt install curl" >&2; return 1; }
    local r
    for r in $LAB_REGIONS; do time_region "$r" & done
    wait
}

# parse_doors "LOOPBACK_IPS"  (stdin: `ss -tulnpH`) → "proto|port|scope|program", one per proto+port
parse_doors() {
    awk -v lo="$1" '
        BEGIN { n = split(lo, a, " "); for (i = 1; i <= n; i++) mine[a[i]] = 1 }
        {
            proto = $1; addr = $5
            port = addr; sub(/.*:/, "", port)
            sub(/:[^:]*$/, "", addr)
            scope = (addr ~ /^127\./ || addr == "[::1]" || addr ~ /%lo$/ || (addr in mine)) ? "local" : "network"
            prog = ""
            if (match($0, /\(\("[^"]+"/)) prog = substr($0, RSTART + 3, RLENGTH - 4)
            key = proto "|" port
            if (!(key in s) || scope == "network") s[key] = scope
            if (prog != "") p[key] = prog
        }
        END { for (k in s) print k "|" s[k] "|" p[k] }' | sort -t'|' -k3,3r -k2,2n
}

lab_doors() {
    has_cmd ss || { echo "ss is not installed:  sudo apt install iproute2" >&2; return 1; }
    ss -tulnpH 2>/dev/null | parse_doors "$(ip -o addr show lo 2>/dev/null | awk '{ sub(/\/.*/, "", $4); printf "%s ", $4 }')"
}

if wgp_is_main; then
    case "${1:-}" in
        world) lab_world ;;
        doors) lab_doors ;;
        *) echo "Usage: $0 world|doors" >&2; exit 1 ;;
    esac
fi
