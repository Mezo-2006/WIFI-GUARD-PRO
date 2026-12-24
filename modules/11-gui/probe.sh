#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — Detective probes (one real test per hop of the connection)
#  modules/11-gui/probe.sh
#
#  Each probe prints ONE line:   STATUS|METRIC|FINDING      STATUS = ok|warn|bad
#  The finding is sent to the AI, so it never contains IP addresses, the Wi-Fi
#  name or device names.
#
#  Usage:  bash probe.sh adapter|wifi|router|internet|dns|web|traffic
# =============================================================================
PROBE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../01-connectivity/connectivity.sh
source "$PROBE_DIR/../01-connectivity/connectivity.sh"
# shellcheck source=../02-netinfo/wifi.sh
source "$PROBE_DIR/../02-netinfo/wifi.sh"

# ping_summary (stdin: output of `ping`) → "LOSS AVG"   (AVG is - if nothing replied)
ping_summary() {
    awk '/packet loss/ { for (i = 1; i <= NF; i++) if ($i ~ /%$/) { l = $i; sub(/%/, "", l) } }
         /^(rtt|round-trip)/ { split($0, p, "="); split(p[2], v, "/"); a = v[2]; sub(/^ +/, "", a) }
         END { printf "%d %s\n", (l == "" ? 100 : l), (a == "" ? "-" : a) }'
}

# grade_ping LOSS AVG WARN_MS → ok|warn|bad
grade_ping() {
    awk -v l="$1" -v a="$2" -v w="$3" 'BEGIN {
        if (l >= 100 || a == "-") print "bad"; else if (l > 0 || a + 0 > w + 0) print "warn"; else print "ok" }'
}

probe_adapter() {
    local ifc; ifc=$(default_iface)
    if [[ -z "$ifc" || "$ifc" == lo ]] || ! ip link show "$ifc" 2>/dev/null | grep -q 'state UP\|state UNKNOWN'; then
        echo "bad|down|No active network interface: the adapter is off or unplugged."
    elif ! ip -4 -o addr show "$ifc" 2>/dev/null | grep -q inet; then
        echo "bad|no address|Interface $ifc is up but has no IPv4 address (DHCP failed)."
    else
        echo "ok|$ifc up|Interface $ifc is up and has an address."
    fi
}

probe_wifi() {
    local kv sig
    if ! kv=$(wifi_kv 2>/dev/null); then
        echo "ok|cable|This machine uses a cable or virtual link, so Wi-Fi is not involved."; return
    fi
    sig=$(awk -F= '$1=="signal"{print $2}' <<<"$kv")
    if   [[ -z "$sig" ]]; then echo "warn|no signal|A Wi-Fi adapter is present but reports no signal."
    elif (( sig < 30 ));  then echo "bad|$sig%|Wi-Fi signal is very weak ($sig%)."
    elif (( sig < 55 ));  then echo "warn|$sig%|Wi-Fi signal is only fair ($sig%)."
    else                       echo "ok|$sig%|Wi-Fi signal is good ($sig%)."; fi
}

probe_router() {
    local gw loss avg st
    gw=$(default_gateway)
    [[ -z "$gw" ]] && { echo "bad|no route|There is no default gateway: the PC does not know where the router is."; return; }
    read -r loss avg <<<"$(LC_ALL=C ping -n -c 4 -i 0.3 -W 1 "$gw" 2>/dev/null | ping_summary)"
    st=$(grade_ping "$loss" "$avg" 30)
    if [[ $st == bad ]]; then
        if is_online; then echo "ok|silent|The router ignores ping but still forwards traffic, which is normal."
        else echo "bad|no reply|The router does not answer at all."; fi
    else
        echo "$st|$avg ms|Router replied in $avg ms on average with $loss% loss."
    fi
}

probe_internet() {
    local t loss avg r
    for t in $PING_TARGETS; do
        read -r loss avg <<<"$(LC_ALL=C ping -n -c 4 -i 0.3 -W 2 "$t" 2>/dev/null | ping_summary)"
        [[ $avg != - ]] && break
    done
    if [[ $avg == - ]]; then
        if r=$(tcp_reach); then echo "warn|no ping|Ping is blocked, but a TCP connection to the internet works (${r%% *} ms)."
        else echo "bad|no reply|No public server is reachable by its number: the provider link is down."; fi
        return
    fi
    echo "$(grade_ping "$loss" "$avg" "$LATENCY_WARN_MS")|$avg ms|A public server replied in $avg ms on average with $loss% loss."
}

probe_dns() {
    local t0 ms
    t0=$(date +%s%N)
    if ! dns_check "$DNS_TEST_HOST" >/dev/null; then
        echo "bad|failed|DNS cannot turn $DNS_TEST_HOST into an address."; return
    fi
    ms=$(( ($(date +%s%N) - t0) / 1000000 ))
    if (( ms > 800 )); then echo "warn|$ms ms|DNS works but is slow ($ms ms for one lookup)."
    else echo "ok|$ms ms|DNS resolved $DNS_TEST_HOST in $ms ms."; fi
}

probe_web() {
    local out code secs
    has_cmd curl || { echo "warn|no curl|curl is not installed, so web access was not tested."; return; }
    out=$(LC_ALL=C curl -s -o /dev/null -m 5 -w '%{http_code} %{time_total}' "$HTTP_TEST_URL" 2>/dev/null)
    read -r code secs <<<"$out"
    case "$code" in
        204)     echo "ok|$(awk -v s="$secs" 'BEGIN { printf "%d ms", s * 1000 }')|A web page loaded normally." ;;
        2??|3??) echo "warn|HTTP $code|The web request was redirected: a hotspot login page is probably in the way." ;;
        *)       echo "bad|failed|Web pages do not load (HTTP ${code:-000})." ;;
    esac
}

# probe_traffic → how much is already flowing through the interface right now
probe_traffic() {
    local ifc a b
    ifc=$(default_iface)
    a=$(awk -v i="$ifc:" '{ sub(/:/, ": ") } $1 == i { print $2, $10 }' /proc/net/dev)
    sleep 2
    b=$(awk -v i="$ifc:" '{ sub(/:/, ": ") } $1 == i { print $2, $10 }' /proc/net/dev)
    [[ -z "$a" || -z "$b" ]] && { echo "warn|unknown|Traffic counters could not be read."; return; }
    awk -v a="$a" -v b="$b" 'BEGIN {
        split(a, x, " "); split(b, y, " ")
        d = (y[1] - x[1]) * 8 / 2e6; u = (y[2] - x[2]) * 8 / 2e6
        s = (d > 8 || u > 2) ? "warn" : "ok"
        printf "%s|%.1f Mbps|This machine is downloading %.1f Mbps and uploading %.1f Mbps right now.%s\n",
               s, d, d, u, (s == "warn" ? " Something is using a lot of the line." : "") }'
}

if wgp_is_main; then
    case "${1:-}" in
        adapter|wifi|router|internet|dns|web|traffic) "probe_$1" ;;
        *) echo "Usage: $0 adapter|wifi|router|internet|dns|web|traffic" >&2; exit 1 ;;
    esac
fi
