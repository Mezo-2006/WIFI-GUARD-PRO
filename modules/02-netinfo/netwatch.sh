#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : ★ Network Change Watcher
#  modules/02-netinfo/netwatch.sh
#
#  • Listens to the kernel's network events with `ip monitor` (netlink), so it
#    does NOT poll: the kernel tells us the moment something changes
#  • Prints plain-English, timestamped lines: interface up/down/removed,
#    IP address got/lost, default route added/removed
#  • Watches 60 seconds by default, then prints a summary and stops
#
#  Usage:  bash netwatch.sh [--for SECONDS] | -h      (--for 0 = until Ctrl+C)
# WGP-FEATURE: --netwatch | Network change watcher (live link, IP and route events)
# =============================================================================
# shellcheck source=../../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

NETWATCH_DEFAULT_SECONDS=60

# parse_monitor_line "RAW LINE"  (the line is the first argument)
# Prints one line "KIND|TEXT", or nothing when the line is noise.
# KIND is: down, up, gone, addr_add, addr_del, route_add, route_del
# ("new" is decided later by netwatch_show, because it needs memory.)
parse_monitor_line() {
    local line="$1" deleted=0 name flags addr what via dev
    local re_link='^[0-9]+: ([^: @]+)(@[^:]*)?: <([^>]*)>'
    local re_addr='^[0-9]+: +([^ ]+) +(inet6?) ([^ ]+)'
    local re_def='^default (via ([^ ]+) )?dev ([^ ]+)'

    # Continuation lines (link/ether..., valid_lft...) start with a space
    [[ "$line" == [[:space:]]* ]] && return 0
    # "Deleted " in front means the thing was removed
    if [[ "$line" == "Deleted "* ]]; then deleted=1; line="${line#Deleted }"; fi

    if [[ "$line" =~ $re_link ]]; then
        name="${BASH_REMATCH[1]}"; flags="${BASH_REMATCH[3]}"
        if ((deleted)); then
            echo "gone|$name was removed"
        elif [[ ",$flags," == *,LOWER_UP,* ]]; then
            echo "up|$name is UP"
        elif [[ ",$flags," == *,UP,* ]]; then
            echo "down|$name went DOWN (no carrier, e.g. cable or Wi-Fi lost)"
        else
            echo "down|$name went DOWN (switched off)"
        fi
    elif [[ "$line" =~ $re_addr ]]; then
        name="${BASH_REMATCH[1]}"; what="${BASH_REMATCH[2]}"; addr="${BASH_REMATCH[3]}"
        [[ "$addr" == fe80:* ]] && return 0          # IPv6 link-local = noise
        [[ "$what" == inet6 ]] && what="IPv6" || what="IPv4"
        if ((deleted)); then echo "addr_del|$name lost $what $addr"
        else                 echo "addr_add|$name got $what $addr"; fi
    elif [[ "$line" =~ $re_def ]]; then
        via="${BASH_REMATCH[2]}"; dev="${BASH_REMATCH[3]}"
        [[ "$line" == *" table "* ]] && return 0      # only the main table
        [[ -n "$via" ]] && via=" via $via"
        if ((deleted)); then echo "route_del|Default route$via on $dev removed — no path to the internet!"
        else                 echo "route_add|Default route$via on $dev — internet path added"; fi
    fi
    return 0
}

# netwatch_icon KIND → "colour icon" used in front of the text
netwatch_style() {
    case "$1" in
        down|gone|route_del) printf '%s▼%s' "$C_RED" "$C_RESET" ;;
        addr_del)            printf '%s−%s' "$C_YELLOW" "$C_RESET" ;;
        up|new)              printf '%s▲%s' "$C_GREEN" "$C_RESET" ;;
        addr_add)            printf '%s+%s' "$C_GREEN" "$C_RESET" ;;
        renew)               printf '%s↻%s' "$C_CYAN" "$C_RESET" ;;
        route_add)           printf '%s➜%s' "$C_GREEN" "$C_RESET" ;;
        route_chg)           printf '%s~%s' "$C_YELLOW" "$C_RESET" ;;
        *)                   printf '•' ;;
    esac
}

NETWATCH_PID=""     # process id of the running `ip monitor`
NETWATCH_STOP=0     # set to 1 by Ctrl+C / kill

netwatch_stop_monitor() {   # kill the child so no orphan `ip monitor` is left
    if [[ -n "$NETWATCH_PID" ]]; then
        kill "$NETWATCH_PID" 2>/dev/null
        wait "$NETWATCH_PID" 2>/dev/null
        NETWATCH_PID=""
    fi
}

# netwatch_has_default 4|6 → true if the main routing table still has a default route of that family
netwatch_has_default() { [[ -n "$(ip -"$1" route show default 2>/dev/null)" ]]; }

# netwatch_show [SECONDS]   (0 = until Ctrl+C)
netwatch_show() {
    local secs="${1-$NETWATCH_DEFAULT_SECONDS}"
    require_cmds ip || return 1
    if [[ ! "$secs" =~ ^[0-9]+$ ]]; then
        msg_err "Seconds must be a whole number (got '$secs'). Try: --for 30"
        return 2
    fi
    secs=$((10#$secs))           # "08" would be read as octal inside (( ))

    declare -A last_kind=()      # interface -> last link KIND (up or down)
    declare -A seen=()           # interface -> 1 once we know it exists
    declare -A have_addr=()      # "interface address" -> 1 while that address is on it
    local line parsed kind text name key family events=0 renewals=0 prev="" rc style eof=0

    # Remember the interfaces that exist now, so a later event for an unknown
    # one can be reported as a NEW interface.
    while IFS= read -r line; do
        parsed=$(parse_monitor_line "$line")
        [[ -n "$parsed" && "$line" =~ ^[0-9]+:\ ([^:@\ ]+) ]] && { last_kind[${BASH_REMATCH[1]}]="${parsed%%|*}"; seen[${BASH_REMATCH[1]}]=1; }
    done < <(ip -o link show 2>/dev/null)

    # Same for addresses: one that is already here and is announced again is a
    # DHCP lease renewal, not a newly gained address.
    while IFS= read -r line; do
        parsed=$(parse_monitor_line "$line")
        text="${parsed#*|}"
        [[ "${parsed%%|*}" == addr_add ]] && have_addr["${text%% *} ${text##* }"]=1
    done < <(ip -o addr show 2>/dev/null)

    section "Network Watch  •  $(now_ts)"
    if ((secs == 0)); then
        msg_info "Watching link, address and route events until you press Ctrl+C…"
    else
        msg_info "Watching link, address and route events for ${secs}s (Ctrl+C to stop)…"
    fi
    log_info netwatch "Watch started (${secs}s)"

    # Start `ip monitor` in the background; we read its output on descriptor 3.
    exec 3< <(exec ip monitor link address route 2>/dev/null)
    NETWATCH_PID=$!
    NETWATCH_STOP=0
    trap 'NETWATCH_STOP=1' INT TERM
    SECONDS=0
    rc=0

    while ((NETWATCH_STOP == 0)); do
        # At the time limit stop once nothing is waiting (the last read timed out),
        # so events that arrived on a slow or busy machine are not thrown away.
        # Hard stop 2 s later even if events keep coming.
        ((secs > 0 && SECONDS >= secs && (rc > 1 || SECONDS >= secs + 2))) && break
        # Wait at most 1 second for a line, so the time limit is checked often
        IFS= read -r -t 1 -u 3 line; rc=$?
        if ((rc == 1)); then eof=1; break; fi     # end of file: monitor died
        if ((rc > 1)); then continue; fi          # timeout (or signal): loop again
        parsed=$(parse_monitor_line "$line")
        [[ -z "$parsed" ]] && continue
        kind="${parsed%%|*}"; text="${parsed#*|}"; style="$kind"

        # A deleted default route is only "no path" if no other default route is left
        if [[ "$kind" == route_del ]]; then
            family=4; [[ "$line" =~ default\ via\ [^\ ]*: ]] && family=6
            if netwatch_has_default "$family"; then
                text="${text% removed — no path to the internet!} replaced — another default route is still active"
                kind="route_chg"; style="route_chg"
            fi
        # Link events: skip a repeated state, call an unseen interface "new"
        elif [[ "$kind" == up || "$kind" == down ]]; then
            [[ "$line" =~ ^[0-9]+:\ ([^:@\ ]+) ]] && name="${BASH_REMATCH[1]}"
            [[ "${last_kind[$name]:-}" == "$kind" ]] && continue
            last_kind[$name]="$kind"          # remember up/down for next time
            if [[ -z "${seen[$name]:-}" ]]; then
                text="New interface $name appeared (${kind^^})"
                [[ "$kind" == down ]] || style="new"      # a new interface that is DOWN stays red
                kind="new"
            fi
            seen[$name]=1
        elif [[ "$kind" == gone ]]; then
            [[ "$line" =~ ^Deleted\ [0-9]+:\ ([^:@\ ]+) ]] && { unset "last_kind[${BASH_REMATCH[1]}]" "seen[${BASH_REMATCH[1]}]"; }
        elif [[ "$kind" == addr_add || "$kind" == addr_del ]]; then
            key="${text%% *} ${text##* }"          # "interface address"
            if [[ "$kind" == addr_del ]]; then
                unset "have_addr[$key]"
            elif [[ -n "${have_addr[$key]:-}" ]]; then
                text="${text%% *} renewed ${text##* } (DHCP lease refresh, same address)"
                kind="renew"; style="renew"
                renewals=$((renewals + 1))
            else
                have_addr[$key]=1
            fi
        fi
        [[ "$kind|$text" == "$prev" ]] && continue   # same line twice in a row
        prev="$kind|$text"

        events=$((events + 1))
        printf '  %s[%s]%s %s %s\n' "$C_GRAY" "$(date '+%H:%M:%S')" "$C_RESET" "$(netwatch_style "$style")" "$text"
        case "$kind" in
            down|gone|addr_del|route_del) log_warn netwatch "$text" ;;
            *)                            log_info netwatch "$text" ;;
        esac
    done

    # the stream ended before the time was up and the user did not stop it
    if ((eof && NETWATCH_STOP == 0)); then
        msg_warn "ip monitor stopped early (no netlink access?)"
        log_warn netwatch "ip monitor stopped early"
    fi
    netwatch_stop_monitor
    exec 3<&-
    trap - INT TERM
    echo
    local extra=""
    ((renewals > 0)) && extra=", $renewals renewal(s)"
    msg_ok "Watched for $(human_duration "$SECONDS") — $events event(s)$extra"
    log_info netwatch "Watch ended: $events event(s) in ${SECONDS}s"
}

if wgp_is_main; then
    case "${1:-}" in
        -h|--help) sed -n '3,12p' "$0" ;;
        --for)     netwatch_show "${2-}" ;;
        "")        netwatch_show ;;
        *)         msg_err "Unknown option '$1' (use --for SECONDS or -h)"; exit 2 ;;
    esac
fi
