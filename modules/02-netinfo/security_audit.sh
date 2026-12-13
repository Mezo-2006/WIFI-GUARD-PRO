#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Security Audit
#  Checks Wi-Fi encryption, router MAC changes (possible ARP spoofing) and
#  services exposed to the network. A warning is a hint to check, not proof.
#  Usage:  bash security_audit.sh [--trust]   (--trust forgets the saved router)
# WGP-FEATURE: --audit | Security audit (Wi-Fi, router, open ports)
# =============================================================================
# shellcheck source=wifi.sh
source "$(dirname "${BASH_SOURCE[0]}")/wifi.sh"

GATEWAY_BASELINE="$WGP_STATE_DIR/gateway_baseline.txt"   # "network|ip mac"

# rate_security TEXT → PASS | WARN | FAIL
rate_security() {
    case "$1" in
        *WPA3*|*WPA2*) echo PASS ;;
        *WPA*)         echo WARN ;;
        ""|open|*WEP*) echo FAIL ;;
        *)             echo WARN ;;
    esac
}

# gateway_mac (stdin: ip neigh) GATEWAY_IP → MAC
gateway_mac() {
    awk -v g="$1" '$1==g { for (i=1;i<NF;i++) if ($i=="lladdr") { print tolower($(i+1)); exit } }'
}

# shared_gateway_mac (stdin: ip neigh) GATEWAY_IP MAC → other IPv4s using that MAC
shared_gateway_mac() {
    awk -v g="$1" -v m="$2" '$1!=g && $1 ~ /^[0-9.]+$/ { for (i=1;i<NF;i++) if ($i=="lladdr" && tolower($(i+1))==m) print $1 }' \
        | paste -sd' ' -
}

# check_baseline KEY MAC FILE → NEW | SAME | CHANGED  (saves only NEW entries)
check_baseline() {
    local old
    old=$(awk -v k="$1" 'index($0, k " ")==1 { print $NF }' "$3" 2>/dev/null)
    if [[ -z "$old" ]]; then echo "$1 $2" >> "$3"; echo NEW
    elif [[ "$old" == "$2" ]]; then echo SAME
    else echo CHANGED; fi
}

# exposed_ports (stdin: ss -tulnH) → ports reachable from other machines
exposed_ports() {
    awk '$5 !~ /^(127\.|\[::1\])/ { n=split($5,a,":"); print $1 "/" a[n] }' | sort -u | paste -sd' ' -
}

audit_line() {   # audit_line RESULT TITLE DETAIL
    case "$1" in
        PASS) msg_ok   "$2: $3" ;;
        WARN) msg_warn "$2: $3"; log_warn audit "$2: $3" ;;
        FAIL) msg_err  "$2: $3"; log_error audit "$2: $3" ;;
        *)    msg_info "$2: $3" ;;
    esac
}

security_audit_show() {
    require_cmds ip awk || return 1
    section "Security Audit  •  $(now_ts)"

    local w ssid sec
    w=$(wifi_kv 2>/dev/null)
    ssid=$(awk -F= '$1=="ssid"{print $2}' <<<"$w")
    sec=$(awk -F= '$1=="security"{print $2}' <<<"$w")
    if [[ -z "$ssid" ]]; then audit_line INFO "Wi-Fi encryption" "not on Wi-Fi, skipped"
    elif [[ -z "$sec" ]]; then audit_line INFO "Wi-Fi encryption" "unknown (needs nmcli)"
    else audit_line "$(rate_security "$sec")" "Wi-Fi encryption" "$ssid uses $sec"; fi

    local gw neigh mac others
    gw=$(default_gateway)
    [[ -n "$gw" ]] && ping -n -c 1 -W 1 "$gw" >/dev/null 2>&1
    neigh=$(ip neigh show 2>/dev/null)
    mac=$(gateway_mac "$gw" <<<"$neigh")
    if [[ -z "$gw" || -z "$mac" ]]; then
        audit_line INFO "Router identity" "router MAC not available, skipped"
    else
        case "$(check_baseline "${ssid:-wired}|$gw" "$mac" "$GATEWAY_BASELINE")" in
            NEW)     audit_line INFO "Router identity" "first visit, saved $mac" ;;
            SAME)    audit_line PASS "Router identity" "$mac unchanged" ;;
            CHANGED) audit_line FAIL "Router identity" "MAC changed to $mac (new router, or ARP spoofing). If expected: --trust" ;;
        esac
        others=$(shared_gateway_mac "$gw" "$mac" <<<"$neigh")
        [[ -n "$others" ]] && audit_line WARN "Duplicate MAC" "router's MAC also used by $others"
    fi

    if has_cmd ss; then
        local ports
        ports=$(ss -tulnH 2>/dev/null | exposed_ports)
        if [[ -z "$ports" ]]; then audit_line PASS "Exposed services" "none"
        else audit_line WARN "Exposed services" "$ports"; fi
    fi
}

if wgp_is_main; then
    case "${1:-}" in
        --trust) rm -f "$GATEWAY_BASELINE"; msg_ok "Saved router forgotten; the next audit saves it again" ;;
        *)       security_audit_show ;;
    esac
fi
