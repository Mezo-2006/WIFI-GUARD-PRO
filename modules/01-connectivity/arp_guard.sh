#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 1 : ★ Gateway guard (ARP spoofing check)
#  Remembers the MAC address of your router and warns when it changes, or when
#  that MAC suddenly also belongs to other devices (classic man-in-the-middle).
#  Usage:  bash arp_guard.sh [--kv] [--trust] [-h]
# WGP-FEATURE: --arpguard | Gateway guard (ARP spoofing check)
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"
# shellcheck source=../../lib/ui_kit.sh
source "$WGP_ROOT/lib/ui_kit.sh"

# Baseline file lines: "gw_ip mac iface first_seen_epoch ssid" (old lines have no ssid = any ssid)
ARP_BASELINE_FILE="${ARP_BASELINE_FILE:-$WGP_STATE_DIR/arp_baseline}"

# parse_neigh_mac (stdin: `ip neigh` line(s)) → first usable MAC, lowercase.
# Empty when the entry is FAILED/INCOMPLETE or has no lladdr.
parse_neigh_mac() {
    awk '{
        state = $NF
        if (state == "FAILED" || state == "INCOMPLETE") next
        for (i = 1; i < NF; i++) if ($i == "lladdr") { print tolower($(i + 1)); exit }
    }'
}

# parse_neigh_state (stdin: `ip neigh` line) → REACHABLE / STALE / DELAY / FAILED ...
parse_neigh_state() { awk 'NR == 1 { print $NF }'; }

# find_mac_dupes MAC [EXCLUDE_IP] (stdin: full `ip neigh show`) → IPv4 addresses sharing MAC.
# FAILED/INCOMPLETE entries are ignored. NOTE: one MAC for several IPs is the classic sign of
# ARP poisoning, but it can also be legitimate (a router or VM host owning several addresses).
find_mac_dupes() {
    awk -v mac="$(printf '%s' "$1" | tr 'A-F' 'a-f')" -v skip="${2:-}" '
        $NF == "FAILED" || $NF == "INCOMPLETE" { next }
        $1 ~ /:/ || $1 == skip { next }          # skip IPv6 and the gateway itself
        { for (i = 1; i < NF; i++) if ($i == "lladdr" && tolower($(i + 1)) == mac) print $1 }'
}

# arp_verdict BASELINE_MAC CURRENT_MAC → LEARN | OK | ALERT | UNKNOWN
arp_verdict() {
    local base="${1,,}" cur="${2,,}"
    if [[ -z "$cur" ]]; then echo UNKNOWN
    elif [[ -z "$base" ]]; then echo LEARN
    elif [[ "$base" == "$cur" ]]; then echo OK
    else echo ALERT; fi
}

arpguard_help() {
    cat <<'HLP'
Gateway guard — detects ARP spoofing against your router.
  --arpguard          check now (learns the router MAC on first run)
  --arpguard --kv     machine-readable key=value output
  --arpguard --trust  accept the current MAC as the new trusted one
  The first run trusts what it sees (trust-on-first-use); the baseline is kept per gateway/interface/Wi-Fi.
HLP
}

# arp_ssid → current Wi-Fi name (spaces become "_"), "-" when unknown / wired
arp_ssid() {
    local s=""
    if has_cmd iwgetid; then s=$(iwgetid -r 2>/dev/null)
    elif has_cmd nmcli; then s=$(nmcli -t -f active,ssid dev wifi 2>/dev/null | awk -F: '$1=="yes"{print $2; exit}'); fi
    s=${s// /_}; echo "${s:--}"
}

# baseline_get GW IFACE SSID → "mac first_seen_epoch iface ssid" (empty when unknown)
baseline_get() {
    [[ -f "$ARP_BASELINE_FILE" ]] && awk -v g="$1" -v i="$2" -v s="$3" \
        '$1 == g && $3 == i && (NF < 5 || $5 == s) { print $2, $4, $3, (NF < 5 ? "-" : $5); exit }' "$ARP_BASELINE_FILE"
}

# baseline_save GW MAC IFACE SSID → replaces the line for GW/IFACE/SSID, keeps others
baseline_save() {
    local tmp
    mkdir -p "$(dirname "$ARP_BASELINE_FILE")"
    tmp=$(mktemp "$ARP_BASELINE_FILE.XXXXXX")
    { [[ -f "$ARP_BASELINE_FILE" ]] && awk -v g="$1" -v i="$3" -v s="$4" '!($1 == g && $3 == i && (NF < 5 || $5 == s))' "$ARP_BASELINE_FILE"
      echo "$1 $2 $3 $(now_epoch) $4"; } > "$tmp"
    mv "$tmp" "$ARP_BASELINE_FILE" || { rm -f "$tmp"; return 1; }
}

# arpguard_collect → sets GW IFACE MAC STATE BASE_MAC BASE_TS VERDICT DUPES (global vars)
arpguard_collect() {
    GW="" IFACE="" SSID="" MAC="" STATE="" BASE_MAC="" BASE_TS="" BASE_IFACE="" BASE_SSID="" VERDICT="" DUPES=""
    has_cmd ip || return 2
    GW=$(default_gateway); IFACE=$(default_iface); SSID=$(arp_ssid)
    [[ -z "$GW" ]] && return 1
    ping -c 1 -W 1 "$GW" >/dev/null 2>&1 || true   # only refreshes the neighbour cache
    local line
    line=$(ip neigh show "$GW" dev "$IFACE" 2>/dev/null)
    MAC=$(printf '%s\n' "$line" | parse_neigh_mac)
    STATE=$(printf '%s\n' "$line" | parse_neigh_state)
    read -r BASE_MAC BASE_TS BASE_IFACE BASE_SSID < <(baseline_get "$GW" "$IFACE" "$SSID")
    VERDICT=$(arp_verdict "$BASE_MAC" "$MAC")
    [[ -n "$MAC" ]] && DUPES=$(ip neigh show dev "$IFACE" 2>/dev/null | find_mac_dupes "$MAC" "$GW" | paste -sd' ' -)
    case "$VERDICT" in
        LEARN) baseline_save "$GW" "$MAC" "$IFACE" "$SSID"; log_info arpguard "learned $GW=$MAC on $IFACE/$SSID" ;;
        ALERT) log_error arpguard "gateway $GW MAC changed $BASE_MAC -> $MAC (possible ARP spoofing)" ;;
    esac
    [[ -n "$DUPES" ]] && log_warn arpguard "MAC $MAC also claimed by: $DUPES"
    return 0
}

arpguard_precheck() {
    arpguard_collect; local rc=$?
    case $rc in
        2) msg_warn "'ip' is missing: sudo apt install iproute2"; return 1 ;;
        1) msg_err "No default gateway found. Are you connected to a network?"; return 1 ;;
    esac
}

arpguard_kv() {
    arpguard_precheck || return 1
    printf 'gateway=%s\niface=%s\nmac=%s\nbaseline_mac=%s\nverdict=%s\ndupes=%s\nssid=%s\n' \
        "$GW" "$IFACE" "$MAC" "$BASE_MAC" "$VERDICT" "$DUPES" "$SSID"
}

arpguard_show() {
    arpguard_precheck || return 1
    section "Gateway Guard  •  $(now_ts)"
    kv "Gateway" "$GW"
    kv "Interface" "$IFACE"
    kv "Gateway MAC" "${MAC:-unknown}"
    kv "Neighbour state" "${STATE:--}"
    if [[ -n "$BASE_MAC" && "$VERDICT" != LEARN ]]; then
        kv "Trusted MAC" "$BASE_MAC  (since $(date -d "@$BASE_TS" '+%Y-%m-%d %H:%M' 2>/dev/null || echo "$BASE_TS"), learned on $BASE_IFACE/$BASE_SSID)"
    fi
    echo
    case "$VERDICT" in
        OK)      printf '  %s  gateway MAC matches the trusted baseline\n' "$(badge_ok SAFE)" ;;
        LEARN)   printf '  %s  first run: saved this MAC as the trusted baseline\n' "$(badge_ok LEARNED)" ;;
        UNKNOWN) printf '  %s  no MAC for the gateway (it did not answer ARP)\n' "$(badge_warn UNKNOWN)" ;;
        ALERT)
            printf '  %s  gateway MAC CHANGED!\n' "$(badge_bad ALERT)"
            kv "Was" "$BASE_MAC"; kv "Now" "$MAC"
            msg_warn "Possible ARP spoofing / man-in-the-middle, or the router was replaced."
            msg_info "If you changed the router yourself, run: wifiguard --arpguard --trust" ;;
    esac
    if [[ -n "$DUPES" ]]; then
        echo; msg_warn "Gateway MAC is also used by: $DUPES"
        msg_info "Typical of ARP poisoning (one attacker claiming many IPs); can be legit for multi-address routers."
    fi
}

arpguard_trust() {
    arpguard_precheck || return 1
    [[ -z "$MAC" ]] && { msg_err "Gateway MAC unknown, nothing to trust."; return 1; }
    baseline_save "$GW" "$MAC" "$IFACE" "$SSID"
    log_info arpguard "trusted new MAC for $GW: $MAC"
    msg_ok "Trusted baseline updated: $GW = $MAC"
}

arpguard_main() {
    case "${1:-}" in
        -h|--help) arpguard_help ;;
        --kv)      arpguard_kv ;;
        --trust)   arpguard_trust ;;
        "")        arpguard_show ;;
        *)         arpguard_help; return 1 ;;
    esac
}

if wgp_is_main; then arpguard_main "$@"; fi
