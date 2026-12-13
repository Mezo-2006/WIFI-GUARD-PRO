#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 3 : Speed limiter (tc traffic control)
#  modules/03-usage/throttle.sh
#
#  • Limits the speed of the network interface using the Linux kernel's
#    traffic control (tc, from iproute2). Great for a live demo: limit to
#    1mbit, watch the bandwidth graph flatten, then remove the limit.
#  • Upload   (egress)  : tbf qdisc  = Token Bucket Filter, shapes/queues.
#  • Download (ingress) : police filter on the ingress qdisc, drops extra
#    packets (we cannot queue what has already arrived).
#  • The rules live in kernel memory only: `off` or a reboot removes them.
#
#  Usage:  bash throttle.sh [on RATE | off | status | --kv] [--iface IF]
#                           [--up-only | --down-only]
#          (no arguments = show status, then ask what to do)
# =============================================================================
# WGP-FEATURE: --limit | Speed limiter (tc traffic control)
# shellcheck source=usage.sh
source "$(dirname "${BASH_SOURCE[0]}")/usage.sh"

THROTTLE_IFACE=""      # set by --iface, otherwise default_iface
THROTTLE_MODE="both"   # both | up | down

# rate_to_bps RATE → bytes per second as an integer (pure).
# Like tc: 1000-based units. "bit" units are bits/s, "bps" units are BYTES/s.
# A bare number means bits/s. Invalid input prints nothing and returns 1.
rate_to_bps() {
    local in="${1,,}" num unit
    [[ "$in" =~ ^([0-9]+([.][0-9]+)?)(bit|kbit|mbit|gbit|bps|kbps|mbps|gbps)?$ ]] || return 1
    num="${BASH_REMATCH[1]}"
    unit="${BASH_REMATCH[3]:-bit}"
    awk -v n="$num" -v u="$unit" 'BEGIN{
        m = 1
        if (u ~ /^k/) m = 1000
        else if (u ~ /^m/) m = 1000000
        else if (u ~ /^g/) m = 1000000000
        v = n * m
        if (u ~ /bit$/) v = v / 8        # bits per second -> bytes per second
        v = int(v)
        if (v < 1) exit 1
        printf "%d\n", v
    }'
}

# tc_burst BPS → burst size in bytes (pure).
# tbf/police need a bucket big enough to hold about 1/10 s of traffic
# (the kernel timer ticks fast but not infinitely), with a floor of 16 KB
# so a packet always fits. burst = max(rate_bytes_per_sec / 10, 16384).
tc_burst() {
    local bps="${1:-0}"
    [[ "$bps" =~ ^[0-9]+$ ]] || return 1
    local b=$((bps / 10))
    ((b < 16384)) && b=16384
    echo "$b"
}

# parse_tc_status → key=value (pure). Reads `tc qdisc show` + `tc filter show`
# output on stdin. Written for mawk (no gawk-only functions).
parse_tc_status() {
    awk '
        /^qdisc tbf/ { for (i = 1; i < NF; i++) if ($i == "rate") { up = $(i+1); break } }
        /police/ && /rate/ { for (i = 1; i < NF; i++) if ($i == "rate") { down = $(i+1); break } }
        END {
            if (up == "")   up = "none"
            if (down == "") down = "none"
            print "upload_limit=" up
            print "download_limit=" down
            print "limited=" ((up != "none" || down != "none") ? "yes" : "no")
        }'
}

# --- helpers that touch the system -------------------------------------------

throttle_iface() {
    if [[ -n "$THROTTLE_IFACE" ]]; then printf '%s' "$THROTTLE_IFACE"; else default_iface; fi
}

# Pick a valid interface into $IFC (never lo). Returns 1 with a message if none.
throttle_pick_iface() {
    IFC=$(throttle_iface)
    if [[ -z "$IFC" || "$IFC" == lo ]]; then
        msg_err "No usable network interface found (loopback 'lo' is never limited)."
        msg_info "Hint: connect to a network or pass --iface <name> (see: ip -br link)"
        return 1
    fi
}

# Check that tc exists and set TC_PREFIX (sudo when we are not root).
throttle_need_tc() {
    if ! has_cmd tc; then
        msg_err "'tc' is not installed."
        msg_info "Hint: sudo apt install iproute2"
        return 1
    fi
    TC_PREFIX=()
    if ((EUID != 0)); then
        if has_cmd sudo; then
            msg_info "Needs root: using sudo"
            TC_PREFIX=(sudo)
            sudo -v || { msg_err "sudo was refused"; return 1; }
        else
            msg_err "Changing traffic control needs root and 'sudo' is not available."
            msg_info "Hint: run this script as root"
            return 1
        fi
    fi
}

throttle_tc() { "${TC_PREFIX[@]}" tc "$@"; }

throttle_status_kv() {
    local ifc="${IFC:-$(throttle_iface)}"
    echo "interface=$ifc"
    if ! has_cmd tc; then
        echo "tc=missing"
        printf 'upload_limit=none\ndownload_limit=none\nlimited=no\n'
        return 0
    fi
    { tc qdisc show dev "$ifc" 2>/dev/null; tc filter show dev "$ifc" parent ffff: 2>/dev/null; } \
        | parse_tc_status
}

throttle_show() {
    local ifc kv up down limited
    throttle_pick_iface || return 1
    ifc="$IFC"
    section "Speed Limiter  •  $ifc"
    if ! has_cmd tc; then
        msg_warn "'tc' is not installed, cannot read limits."
        msg_info "Hint: sudo apt install iproute2"
        return 0
    fi
    kv=$(throttle_status_kv)
    up=$(awk -F= '$1=="upload_limit"{print $2}' <<<"$kv")
    down=$(awk -F= '$1=="download_limit"{print $2}' <<<"$kv")
    limited=$(awk -F= '$1=="limited"{print $2}' <<<"$kv")
    kv "Interface" "$ifc"
    kv "Upload limit" "$up"
    kv "Download limit" "$down"
    if [[ "$limited" == yes ]]; then
        kv "State" "$(badge_warn LIMITED)"
        msg_warn "Speed is limited. Run 'off' to remove the limit."
    else
        kv "State" "$(badge_ok UNLIMITED)"
        msg_ok "No speed limit is active."
    fi
}

# throttle_off → always leave the interface clean (ignores "no such" errors)
throttle_off() {
    throttle_pick_iface || return 1
    throttle_need_tc || return 1
    throttle_tc qdisc del dev "$IFC" root 2>/dev/null || true
    throttle_tc qdisc del dev "$IFC" ingress 2>/dev/null || true
    if [[ "$(throttle_status_kv | awk -F= '$1=="limited"{print $2}')" != no ]]; then
        msg_err "Could not remove the limit"
        return 1
    fi
    msg_ok "Speed limit removed from $IFC"
    log_info throttle "Limit removed on $IFC"
}

# throttle_on RATE → apply upload and/or download limit (idempotent)
throttle_on() {
    local rate="${1:-}" bps burst bits
    if ! bps=$(rate_to_bps "$rate"); then
        msg_err "Invalid speed: '$rate'"
        msg_info "Examples: 512kbit, 1mbit, 2.5mbit, 100kbps (kbps = kilobytes/s)"
        return 1
    fi
    throttle_pick_iface || return 1
    throttle_need_tc || return 1
    burst=$(tc_burst "$bps")
    bits=$((bps * 8))

    # Switching mode: remove the other direction so an old limit never lingers
    [[ "$THROTTLE_MODE" == up ]] && { throttle_tc qdisc del dev "$IFC" ingress 2>/dev/null || true; }
    [[ "$THROTTLE_MODE" == down ]] && { throttle_tc qdisc del dev "$IFC" root 2>/dev/null || true; }

    if [[ "$THROTTLE_MODE" != down ]]; then
        # replace = create or update, so running `on` twice is fine
        if ! throttle_tc qdisc replace dev "$IFC" root tbf rate "${bits}bit" burst "$burst" latency 400ms; then
            msg_err "Could not set the upload limit on $IFC"
            return 1
        fi
    fi
    if [[ "$THROTTLE_MODE" != up ]]; then
        # mtu 64kb: GRO/GSO can merge packets above police's default mtu (2 KB)
        # Start clean, then add the ingress qdisc and its police filter
        throttle_tc qdisc del dev "$IFC" ingress 2>/dev/null || true
        if ! throttle_tc qdisc add dev "$IFC" handle ffff: ingress ||
           ! throttle_tc filter add dev "$IFC" parent ffff: protocol all prio 1 u32 \
                match u32 0 0 police rate "${bits}bit" burst "$burst" mtu 64kb drop flowid :1; then
            msg_err "Could not set the download limit on $IFC"
            throttle_tc qdisc del dev "$IFC" ingress 2>/dev/null || true
            return 1
        fi
    fi
    msg_ok "Speed limited to $rate on $IFC (mode: $THROTTLE_MODE)"
    msg_warn "This affects the WHOLE interface, every program on this machine."
    msg_warn "Remember to run 'off' afterwards. A reboot also clears it (rules live in kernel memory, not on disk)."
    log_warn throttle "Limit $rate ($THROTTLE_MODE) applied on $IFC"
}

# No arguments: show status, then ask what to do (only when run in a terminal)
throttle_interactive() {
    throttle_show || return 1
    [[ -t 0 ]] || return 0
    local ans
    read -rp "Enter a speed (e.g. 1mbit, 512kbit), 'off', or press Enter to cancel: " ans
    case "${ans,,}" in
        "")  msg_info "Cancelled." ;;
        off) throttle_off ;;
        *)   throttle_on "$ans" ;;
    esac
}

throttle_main() {
    local action="" rate=""
    while (($#)); do
        case "$1" in
            on)          action=on; rate="${2:-}"; shift ;;
            off)         action=off ;;
            status)      action=status ;;
            --kv)        action=kv ;;
            --iface)     THROTTLE_IFACE="${2:-}"; shift ;;
            --up-only)   THROTTLE_MODE=up ;;
            --down-only) THROTTLE_MODE=down ;;
            *)           msg_err "Unknown option: $1"; return 1 ;;
        esac
        shift
    done
    case "$action" in
        on)     throttle_on "$rate" ;;
        off)    throttle_off ;;
        status) throttle_show ;;
        kv)     throttle_pick_iface && throttle_status_kv ;;
        *)      throttle_interactive ;;
    esac
}

if wgp_is_main; then
    throttle_main "$@"
fi
