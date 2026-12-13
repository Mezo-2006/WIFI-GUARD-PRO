#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ AI Assistant : fast network snapshot
#  modules/06-agent/snapshot.sh
#
#  Collects a compact JSON picture of the network in ~2 s by running every
#  probe in parallel. It is the only context the assistant gets up front.
#  Cached for SNAPSHOT_TTL seconds.   Usage: bash snapshot.sh
# =============================================================================
# shellcheck source=../01-connectivity/connectivity.sh
source "$(dirname "${BASH_SOURCE[0]}")/../01-connectivity/connectivity.sh"
# shellcheck source=../01-connectivity/outage_watch.sh
source "$(dirname "${BASH_SOURCE[0]}")/../01-connectivity/outage_watch.sh"
# shellcheck source=../02-netinfo/wifi.sh
source "$(dirname "${BASH_SOURCE[0]}")/../02-netinfo/wifi.sh"

SNAPSHOT_TTL=10

_snap_ping() {   # _snap_ping HOST COUNT → parsed ping stats line
    LC_ALL=C ping -n -c "$2" -W 1 -i 0.2 "$1" 2>/dev/null | parse_ping_output
}

snapshot_json() {
    local cache="$WGP_STATE_DIR/snapshot.json" now mtime
    now=$(now_epoch); mtime=$(stat -c %Y "$cache" 2>/dev/null || echo 0)
    if ((now - mtime < SNAPSHOT_TTL)) && [[ -s "$cache" ]]; then cat "$cache"; return; fi

    local d ifc gw target
    d=$(mktemp -d); ifc=$(default_iface); gw=$(default_gateway)
    target=${PING_TARGETS%% *}
    ( [[ -n "$gw" ]] && _snap_ping "$gw" 3 > "$d/gw" ) &
    _snap_ping "$target" 4 > "$d/net" &
    ( dns_check >/dev/null && echo 1 > "$d/dns" || echo 0 > "$d/dns" ) &
    ( http_check > "$d/http" 2>/dev/null ) &
    wifi_kv > "$d/wifi" 2>/dev/null &
    wait

    local sent recv loss mn av mx md gsent grecv gloss gav
    read -r sent recv loss mn av mx md < "$d/net" 2>/dev/null
    read -r gsent grecv gloss _ gav _ < "$d/gw" 2>/dev/null
    local score=0
    [[ "${av:--}" != "-" ]] && score=$(quality_score "$av" "$loss" "$md")
    local out
    out=$(jq -nc \
        --arg time "$(now_ts)" --arg iface "$ifc" --arg type "$(iface_type "$ifc")" \
        --arg ip "$(iface_ipv4 "$ifc" | cut -d' ' -f1)" --arg gw "${gw:--}" --arg dns "$(dns_servers)" \
        --arg target "$target" --arg loss "${loss:-100}" --arg av "${av:--}" --arg jit "${md:--}" \
        --arg gloss "${gloss:--}" --arg gav "${gav:--}" \
        --arg dnsok "$(cat "$d/dns" 2>/dev/null || echo 0)" --arg http "$(cat "$d/http" 2>/dev/null || echo 000)" \
        --arg sig "$(kv_get signal < "$d/wifi")" --arg chan "$(kv_get channel < "$d/wifi")" \
        --arg sec "$(kv_get security < "$d/wifi")" --arg ssid "$(kv_get ssid < "$d/wifi")" \
        --arg share "${AGENT_SHARE_IDENTIFIERS:-0}" --arg score "$score" \
        --arg outages "$(kv_get outages <<<"$(outage_stats)")" '
        { time:$time, interface:$iface, type:$type, ip:$ip, gateway:$gw, dns_servers:$dns,
          gateway_ping:{loss_pct:$gloss, avg_ms:$gav},
          internet_ping:{target:$target, loss_pct:$loss, avg_ms:$av, jitter_ms:$jit},
          dns_resolves:($dnsok=="1"), http_code:$http, quality_score:($score|tonumber),
          outages_recorded:$outages }
        + (if $sig!="" then {wifi:({signal_pct:$sig, channel:$chan, security:$sec}
                              + (if $share=="1" then {ssid:$ssid} else {} end))} else {} end)')
    rm -rf "$d"
    printf '%s' "$out" | tee "$cache"
}

if wgp_is_main; then snapshot_json; echo; fi
