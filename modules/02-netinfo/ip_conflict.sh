#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Duplicate IP check
#  Asks the network "is anyone else using MY IP address?". Two checks:
#    1. Active  : arping -D (Duplicate Address Detection), needs root.
#    2. Passive : look in the neighbour table (ip neigh) for another MAC
#                 claiming our IP. Needs no root.
#  A conflict makes connections drop at random, so it is worth knowing.
#  Usage:  bash ip_conflict.sh [--kv | --help]
# WGP-FEATURE: --ipconflict | Duplicate IP check (is anyone else using my IP?)
# =============================================================================
# shellcheck source=netinfo.sh
source "$(dirname "${BASH_SOURCE[0]}")/netinfo.sh"

# arping_flavor (stdin: `arping -V` output) → iputils | other
# Ubuntu's arping comes from iputils; Thomas Habets' arping has other options.
arping_flavor() {
    if grep -qi 'iputils'; then echo iputils; else echo other; fi
}

# parse_arping_dad (stdin: arping output) → UNIQUE | CONFLICT [mac ...] | UNKNOWN
parse_arping_dad() {
    awk '
        # a reply line looks like: Unicast reply from 192.168.1.5 [AA:BB:..]  1.2ms
        /\[[0-9A-Fa-f:]+\]/ {
            match($0, /\[[0-9A-Fa-f:]+\]/)
            m = tolower(substr($0, RSTART + 1, RLENGTH - 2))
            if (!(m in seen)) { seen[m] = 1; macs = macs " " m }
        }
        # summary line: Received 1 response(s)
        /^Received/ { got = 1; n = $2 }
        END {
            if (macs != "")  print "CONFLICT" macs
            else if (got && n > 0) print "CONFLICT"
            else if (got)    print "UNIQUE"
            else             print "UNKNOWN"
        }'
}

# neigh_claims_ip MYIP MYMAC (stdin: `ip neigh show`) → other MACs claiming MYIP
neigh_claims_ip() {
    awk -v ip="$1" -v me="$(tr 'A-Z' 'a-z' <<<"$2")" '
        $1 == ip {
            for (i = 1; i < NF; i++)
                if ($i == "lladdr") {
                    m = tolower($(i + 1))
                    if (m != me && !(m in seen)) { seen[m] = 1; out = out (out ? " " : "") m }
                }
        }
        END { print out }'
}

# ic_is_root → true when running as root (raw ARP packets need root)
ic_is_root() { ((EUID == 0)); }

# ip_conflict_check → fills the IC_* variables used by _kv and _show
ip_conflict_check() {
    IC_IFACE=$(default_iface)
    IC_IP=$(iface_ipv4 "$IC_IFACE" | awk '{print $1}')   # first address
    IC_IP=${IC_IP%%/*}                                   # drop the /24 part
    IC_MAC=$(cat "/sys/class/net/$IC_IFACE/address" 2>/dev/null)
    IC_ACTIVE=skipped; IC_REASON=""; IC_PASSIVE=clear
    IC_ACTIVE_MACS=""; IC_PASSIVE_MACS=""
    [[ -z "$IC_IP" || "$IC_IFACE" == "lo" ]] && return 1

    # --- 1. active check: arping -D ---
    local out res
    if ! has_cmd arping; then
        IC_REASON=no_arping
    elif [[ "$(arping -V 2>&1 | arping_flavor)" != iputils ]]; then
        IC_REASON=wrong_arping
    elif ! ic_is_root; then
        IC_REASON=not_root
    else
        # -D duplicate detection, -c 2 probes, -w 3 seconds max, -I interface
        out=$(arping -D -c 2 -w 3 -I "$IC_IFACE" "$IC_IP" 2>&1)
        if grep -qiE 'not permitted|permission denied|socket' <<<"$out"; then
            IC_REASON=not_root
        else
            res=$(parse_arping_dad <<<"$out")
            case "$res" in
                UNIQUE)   IC_ACTIVE=unique ;;
                CONFLICT*) IC_ACTIVE=conflict; IC_ACTIVE_MACS=${res#CONFLICT}; IC_ACTIVE_MACS=${IC_ACTIVE_MACS# }
                          # our own MAC answering (bridge/multi-homed) is not a conflict
                          if [[ -n "$IC_ACTIVE_MACS" ]]; then
                              IC_ACTIVE_MACS=$(tr ' ' '\n' <<<"$IC_ACTIVE_MACS" | awk -v me="${IC_MAC,,}" '$0 != me' | paste -sd' ' -)
                              [[ -z "$IC_ACTIVE_MACS" ]] && IC_ACTIVE=unique
                          fi ;;
                *)        IC_ACTIVE=unknown ;;
            esac
        fi
    fi

    # --- 2. passive check: neighbour table ---
    IC_PASSIVE_MACS=$(ip neigh show 2>/dev/null | neigh_claims_ip "$IC_IP" "$IC_MAC")
    [[ -n "$IC_PASSIVE_MACS" ]] && IC_PASSIVE=conflict
    return 0
}

ip_conflict_kv() {
    ip_conflict_check
    local all="$IC_ACTIVE_MACS $IC_PASSIVE_MACS"
    # merge both MAC lists, unique, one line
    all=$(tr ' ' '\n' <<<"$all" | awk 'NF && !s[$0]++' | paste -sd' ' -)
    echo "ip=$IC_IP"
    echo "iface=$IC_IFACE"
    echo "active=$IC_ACTIVE"
    echo "passive=$IC_PASSIVE"
    echo "conflict_macs=$all"
}

ip_conflict_show() {
    require_cmds ip awk || return 1
    section "Duplicate IP Check  •  $(now_ts)"
    if ! ip_conflict_check; then
        msg_warn "No IPv4 address on ${IC_IFACE:-the main interface}, nothing to check"
        return 0
    fi
    kv "Interface" "$IC_IFACE"
    kv "My IP" "$IC_IP"
    kv "My MAC" "${IC_MAC:--}"

    case "$IC_ACTIVE" in
        unique)   msg_ok "Active check (arping): nobody answered, the IP is unique" ;;
        conflict) msg_err "Active check (arping): another device answered for $IC_IP (MAC $IC_ACTIVE_MACS)" ;;
        unknown)  msg_warn "Active check (arping): no clear answer (interface down or not ARP-capable?)" ;;
        *)
            case "$IC_REASON" in
                no_arping)    msg_warn "Active check skipped: arping not installed. Run: sudo apt install iputils-arping" ;;
                wrong_arping) msg_warn "Active check skipped: this arping is not the iputils one. Run: sudo apt install iputils-arping" ;;
                not_root)     msg_warn "Active check skipped: run with sudo for the active check" ;;
            esac ;;
    esac

    if [[ "$IC_PASSIVE" == conflict ]]; then
        msg_err "Neighbour table: another MAC claims $IC_IP ($IC_PASSIVE_MACS)"
    else
        msg_ok "Neighbour table: no other device claims $IC_IP"
    fi

    if [[ "$IC_ACTIVE" == conflict || "$IC_PASSIVE" == conflict ]]; then
        msg_err "Two devices seem to share one IP, so your connections may drop at random"
        msg_info "Fix: reconnect to get a new DHCP lease, or change the static IP on one device"
        log_warn ipconflict "possible duplicate of $IC_IP on $IC_IFACE (macs: $IC_ACTIVE_MACS $IC_PASSIVE_MACS)"
    fi
    return 0
}

if wgp_is_main; then
    case "${1:-}" in
        --kv)      ip_conflict_kv ;;
        -h|--help) echo "Usage: ip_conflict.sh [--kv]   (use sudo for the active arping check)" ;;
        *)         ip_conflict_show ;;
    esac
fi
