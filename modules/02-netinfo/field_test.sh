#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — MEMBER 2 : field test (developer tool, not a menu feature)
#  modules/02-netinfo/field_test.sh
#
#  Run it ONCE on a real Ubuntu machine (laptop with Wi-Fi, or a VM). It runs
#  every Member 2 script, checks the answers against what the kernel says,
#  guides the two manual steps (sudo arping, Wi-Fi off/on) and writes a text
#  report you can send back for analysis.
#
#  • It never changes the network configuration; the manual steps are yours.
#  • It writes the report to reports/ and appends to logs/wifiguard.log (the
#    modules log there). Every module runs with NO_COLOR=1 and a temporary
#    WGP_STATE_DIR, so your saved baselines and known-devices list are not touched.
#  • Each check prints PASS / FAIL / WARN / SKIP. Exit code 0 = no FAIL.
#
#  Usage:  bash modules/02-netinfo/field_test.sh [--auto] [--lan] [--no-redact] [-h]
#    (no option)   interactive: asks before the LAN scan, sudo and the 45 s watch
#    --auto        no questions; skips sudo, the manual watch and the LAN scan
#    --lan         with --auto: also run the LAN scan (you own this network)
#    --no-redact   keep MACs, the public IP, global IPv6, host and device names in the report
# =============================================================================
# shellcheck source=wifi.sh
source "$(dirname "${BASH_SOURCE[0]}")/wifi.sh"
# shellcheck source=ip_conflict.sh
source "$(dirname "${BASH_SOURCE[0]}")/ip_conflict.sh"   # for arping_flavor
# shellcheck source=subnet.sh
source "$(dirname "${BASH_SOURCE[0]}")/subnet.sh"        # for ip_in_subnet

# =============================================================================
#  Pure helpers (text in → text out, no system calls; covered by tests/)
# =============================================================================

# redact_macs (stdin) → keep the vendor part (first 3 pairs), mask the rest.
# Handles aa:bb:.. (also right after "ether:" or "mac="), aa-bb-.. and nmcli's
# aa\:bb\:.. . Only an exact 6-pair token is touched: not IPv4, times (19:15:31), IPv6.
# The surrounding character must not be a hex digit (or ':' / '-'); two passes are
# needed for the ':' form because two MACs separated by one space share that separator.
redact_macs() {
    local h='[0-9A-Fa-f]{2}'
    local colon="(^|[^0-9A-Fa-f:]|[A-Za-z]{3,}:)($h):($h):($h):$h:$h:$h(\$|[^0-9A-Fa-f:])"
    local dash="(^|[^0-9A-Fa-f-])($h)-($h)-($h)-$h-$h-$h(\$|[^0-9A-Fa-f-])"
    local esc="(^|[^0-9A-Fa-f])($h)\\\\:($h)\\\\:($h)\\\\:$h\\\\:$h\\\\:$h(\$|[^0-9A-Fa-f\\\\])"
    sed -E \
        -e "s/$colon/\1\2:\3:\4:xx:xx:xx\5/g" -e "s/$colon/\1\2:\3:\4:xx:xx:xx\5/g" \
        -e "s/$dash/\1\2-\3-\4-xx-xx-xx\5/g" \
        -e "s/$esc/\1\2\\\\:\3\\\\:\4\\\\:xx\\\\:xx\\\\:xx\5/g"
}

# redact_public (stdin) → hide public IP, ISP/org, city, region and location
# lines (the key=value form and the human "Public IP / ISP / Org / Location" form)
redact_public() {
    sed -E \
        -e 's/^([[:space:]]*(public_ip|isp|city|region))=.*/\1=[redacted]/' \
        -e 's/^([[:space:]]*(Public IP|ISP \/ Org|Location))([[:space:]]+).*/\1\3[redacted]/'
}

# redact_literal TEXT (stdin) → replace every copy of TEXT with [redacted]
redact_literal() {
    FT_LIT="$1" awk '{ t = ENVIRON["FT_LIT"]; out = ""; rest = $0
        while (t != "" && (i = index(rest, t)) > 0) { out = out substr(rest, 1, i - 1) "[redacted]"; rest = substr(rest, i + length(t)) }
        print out rest }'
}

# redact_ipv6 (stdin) → replace global IPv6 addresses (2000::/3: first group 2xxx or 3xxx,
# with an optional /prefix) by [ipv6-redacted], and a link-local address that embeds the
# MAC (EUI-64: ...ff:fe... in the middle) by fe80::[eui64-redacted].
# fe80::1, ::1 and fdxx: (private) stay.
redact_ipv6() {
    sed -E -e 's/(^|[^0-9A-Fa-f:])[23][0-9A-Fa-f]{3}:[0-9A-Fa-f:]+(\/[0-9]+)?/\1[ipv6-redacted]/g' \
           -e 's/(^|[^0-9A-Fa-f:])[Ff][Ee]80::[0-9A-Fa-f]{1,4}:[0-9A-Fa-f]{0,2}[Ff][Ff]:[Ff][Ee][0-9A-Fa-f]{2}:[0-9A-Fa-f]{1,4}/\1fe80::[eui64-redacted]/g'
}

# redact_lan_names (stdin) → in the lan_scan device rows (IP, MAC, STATE, HOSTNAME, ...)
# replace the HOSTNAME of other devices (e.g. Ali-iPhone) by [name]; "-" stays.
redact_lan_names() {
    sed -E 's/^([[:space:]]+[0-9]{1,3}(\.[0-9]{1,3}){3}[[:space:]]+[0-9A-Fa-fx:]{17}[[:space:]]+[^[:space:]]+[[:space:]]+)[^[:space:]-][^[:space:]]*/\1[name]/'
}

# ft_redact (stdin) → everything above in one filter; a no-op with --no-redact.
# FT_HOST (this computer's name) and FT_PUBLIC_IP are literals; empty ones are skipped.
ft_redact() {
    if (( ${FT_REDACT:-1} == 0 )); then cat; return; fi
    redact_macs | redact_public | redact_ipv6 | redact_lan_names \
        | redact_literal "${FT_HOST:-}" | redact_literal "${FT_HOST%%.*}" | redact_literal "${FT_PUBLIC_IP:-}"
}

# ft_format_line STATUS NAME [REASON] → "PASS  name — reason"
ft_format_line() {
    if [[ -n "${3:-}" ]]; then printf '%-4s  %s — %s' "$1" "$2" "$3"
    else printf '%-4s  %s' "$1" "$2"; fi
}

# ft_kv_get KEY (stdin: key=value lines) → the value of KEY
ft_kv_get() { awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

# ft_is_uint VALUE → true for 0, 7, 120 (digits only)
ft_is_uint() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

# ft_is_ip VALUE → true when VALUE looks like an IPv4 (octets <= 255) or IPv6 address
ft_is_ip() {
    local v="${1:-}" o
    if [[ "$v" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
        for o in ${v//./ }; do (( 10#$o <= 255 )) || return 1; done
        return 0
    fi
    [[ "$v" =~ ^[0-9A-Fa-f:]*:[0-9A-Fa-f:]*:[0-9A-Fa-f:.]*$ ]]
}

# ft_has_bash_error (stdin) → prints the first line that looks like a bash/script error
ft_has_bash_error() {
    grep -m1 -E '(^|: )line [0-9]+: |^bash: |: syntax error|: command not found|: unbound variable|value too great for base'
}

# ft_count_iface_rows (stdin: netinfo output) → number of rows in the Interfaces table
ft_count_iface_rows() {
    awk '/━━ Interfaces ━━/ { on = 1; hdr = 1; next }
         on && hdr { hdr = 0; next }              # the column-title line
         on && NF > 0 && !/hidden — run with --all/ { n++ }
         END { print n + 0 }'
}

# ft_count_scan_rows (stdin: wifi.sh --scan output) → number of networks listed
ft_count_scan_rows() { grep -cE '[0-9]+%[[:space:]]'; }

# ft_kernel_brd (stdin: ip -4 -o addr show dev X) → broadcast of the first address ("" if none)
ft_kernel_brd() {
    awk '/ inet / { for (i = 1; i < NF; i++) if ($i == "brd") { print $(i+1); exit } exit }'
}

# ft_kernel_nets (stdin: ip route show dev X) → connected networks (proto kernel scope link)
ft_kernel_nets() { awk '/proto kernel/ && /scope link/ { print $1 }'; }

# ft_nmcli_inuse_signal (stdin: nmcli -t -f IN-USE,SIGNAL dev wifi) → signal of the row marked *
ft_nmcli_inuse_signal() { awk -F: '$1 == "*" { print $2; exit }'; }

# ft_lan_summary (stdin: lan_scan --devices output) → "first N" | "later N K" | "none"
ft_lan_summary() {
    awk '/First scan: saved/ { for (i = 1; i <= NF; i++) if ($i == "saved") { print "first " $(i+1); f = 1; exit } }
         /device\(s\) found,/ { for (i = 1; i <= NF; i++) if ($i == "device(s)") { print "later " $(i-1) " " $(i+2); f = 1; exit } }
         END { if (!f) print "none" }'
}

# ft_netwatch_verdict [IFACE...] (stdin: netwatch output) → ok | nobad | nogood
# ok = a bad event (down / removed / lost IPv4 / default route removed) followed by a good one
# (up / new interface UP / got IPv4 / route added). With IFACE names only lines that mention
# one of them count; without, docker/veth/bridge lines are ignored.
ft_netwatch_verdict() {
    awk -v ifs="$*" 'BEGIN { n = split(ifs, w, " ") }
         function mine(   i) { for (i = 1; i <= n; i++) if (index($0, w[i])) return 1; return 0 }
         n > 0 && !mine() { next }
         n == 0 && /veth|br-|docker/ { next }
         /went DOWN|was removed|lost IPv4|Default route.*removed/ && !bad { bad = 1; next }
         bad && /is UP|New interface .* appeared \(UP\)|got IPv4|internet path added/ { good = 1 }
         END { print (good ? "ok" : (bad ? "nogood" : "nobad")) }'
}

# ft_is_vpn_iface NAME → true for tunnel-style names (tun0, wg0, tailscale0, ppp0, ...)
ft_is_vpn_iface() {
    case "${1:-}" in tun*|wg*|tailscale*|ppp*|utun*|proton*|nordlynx*) return 0 ;; *) return 1 ;; esac
}

# =============================================================================
#  Runner helpers
# =============================================================================
FT_AUTO=0; FT_LAN=0; FT_REDACT=1
FT_N_PASS=0; FT_N_FAIL=0; FT_N_WARN=0; FT_N_SKIP=0
FT_LINES=()          # every check line, in order (for the report summary)
FT_PUBLIC_IP=""      # learned from public_ip.sh, used for redaction
FT_IFACE=""; FT_SSID=""
FT_HOST=""         # this computer's name, hidden in the report
FT_VPN=0; FT_BAD=FAIL   # a VPN makes some checks unreliable: FT_BAD is WARN then
FT_SUDO=0            # 1 once this script asked for the sudo password

ft_now_ms() {        # milliseconds since the epoch (bash 5 has EPOCHREALTIME)
    if [[ -n "${EPOCHREALTIME:-}" ]]; then local t=${EPOCHREALTIME/[.,]/}; echo $(( t / 1000 ))
    else echo $(( $(date +%s) * 1000 )); fi
}

# ft_result STATUS NAME [REASON] → print one live line and remember it
ft_result() {
    local c line
    case "$1" in
        PASS) FT_N_PASS=$((FT_N_PASS + 1)); c=$C_GREEN ;;
        FAIL) FT_N_FAIL=$((FT_N_FAIL + 1)); c=$C_RED ;;
        WARN) FT_N_WARN=$((FT_N_WARN + 1)); c=$C_YELLOW ;;
        *)    FT_N_SKIP=$((FT_N_SKIP + 1)); c=$C_GRAY ;;
    esac
    line=$(ft_format_line "$@" | ft_redact)
    FT_LINES+=("$line")
    printf '%s%s%s%s\n' "$c" "${line:0:4}" "$C_RESET" "${line:4}"
}

# ft_run NAME [--live] [--noscan] [--sudo] [--timeout N] -- CMD...
# Runs CMD with NO_COLOR=1 and the temporary state dir, stdin closed, a timeout,
# stdout+stderr captured. Sets FT_OUT (text), FT_RC, FT_DUR (seconds) and appends
# the command to the raw log. A bash-looking error in the output is a FAIL.
ft_run() {
    local name="$1" live=0 scan=1 sudo=0 tmo=60; shift
    while [[ "${1:-}" != -- ]]; do
        case "$1" in
            --live) live=1 ;;  --noscan) scan=0 ;;  --sudo) sudo=1 ;;
            --timeout) tmo="$2"; shift ;;
        esac
        shift
    done
    shift
    local -a cmd=(env NO_COLOR=1 "WGP_STATE_DIR=$FT_STATE")
    has_cmd timeout && cmd+=(timeout --foreground "$tmo")   # --foreground: Ctrl+C reaches the command
    cmd+=("$@")
    (( sudo )) && cmd=(sudo -n "${cmd[@]}")      # sudo -n: the password was asked before

    local f="$FT_TMP/out.txt" t0 ms
    t0=$(ft_now_ms)
    if (( live )); then
        "${cmd[@]}" </dev/null 2>&1 | tee "$f"; FT_RC=${PIPESTATUS[0]}
    else
        "${cmd[@]}" </dev/null >"$f" 2>&1; FT_RC=$?
    fi
    ms=$(( $(ft_now_ms) - t0 ))
    printf -v FT_DUR '%d.%03d' $((ms / 1000)) $((ms % 1000))
    FT_OUT=$(strip_ansi < "$f")
    {
        printf '### %s\n$ %s\nrc=%s duration=%ss\n' "$name" "$*" "$FT_RC" "$FT_DUR"
        printf '%s\n\n' "$FT_OUT"
    } >> "$FT_RAW"

    if (( scan )); then
        local bad; bad=$(ft_has_bash_error <<<"$FT_OUT")
        [[ -n "$bad" ]] && ft_result FAIL "$name: error text in output" "$bad"
    fi
    return 0
}

# ft_ask QUESTION → true only for y / yes (default No; EOF = No; --auto = No)
ft_ask() {
    (( FT_AUTO )) && return 1
    local ans=""
    printf '%s ' "$1"
    read -r ans || ans=""
    [[ -t 0 ]] || echo "$ans"          # show the answer when it came from a pipe
    [[ "$ans" =~ ^[Yy]([Ee][Ss])?$ ]]
}

# =============================================================================
#  The checks
# =============================================================================
FT_MOD="modules/02-netinfo"
FT_ENV=""            # environment text, printed live and put in the report

ft_check_environment() {
    section "Environment"
    local os virt wsl="no" tools="" t path note hint
    os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"')
    grep -qi microsoft /proc/version 2>/dev/null && wsl="yes"
    virt="not detected"
    if has_cmd systemd-detect-virt; then virt=$(systemd-detect-virt 2>/dev/null); virt=${virt:-none}; fi
    tools=$(printf '  %-11s %-8s %s\n' TOOL STATUS "PATH / NOTE")
    for t in ip ss ping nmcli iw arping curl dialog shellcheck timeout; do
        if has_cmd "$t"; then
            path=$(command -v "$t"); note=""
            if [[ "$t" == arping ]]; then
                if [[ "$(arping -V 2>&1 | arping_flavor)" == iputils ]]; then note=" (iputils flavor: OK)"
                else note=" (NOT the iputils flavor: sudo apt install iputils-arping)"; fi
            fi
            tools+=$'\n'$(printf '  %-11s %-8s %s%s' "$t" found "$path" "$note")
        else
            case "$t" in
                ip|ss)    hint="sudo apt install iproute2" ;;
                ping)     hint="sudo apt install iputils-ping" ;;
                nmcli)    hint="sudo apt install network-manager" ;;
                arping)   hint="sudo apt install iputils-arping" ;;
                timeout)  hint="sudo apt install coreutils" ;;
                *)        hint="sudo apt install $t" ;;
            esac
            tools+=$'\n'$(printf '  %-11s %-8s %s' "$t" MISSING "$hint")
        fi
    done
    FT_ENV=$(printf '  OS:          %s\n  Kernel:      %s\n  Bash:        %s\n  WSL:         %s\n  Virtual:     %s\n  User:        uid %s\n\n%s' \
        "${os:-unknown}" "$(uname -r)" "$BASH_VERSION" "$wsl" "$virt" "$EUID" "$tools")
    printf '%s\n' "$FT_ENV"
    [[ "$wsl" == yes ]] && echo "  Note: WSL has no Wi-Fi adapter, so the Wi-Fi checks will be skipped."
}

ft_check_netinfo() {
    section "netinfo"
    local rows_default rows_all kv state ip4 mode left
    ft_run "netinfo.sh (default)" -- bash "$FT_MOD/netinfo.sh"
    rows_default=$(ft_count_iface_rows <<<"$FT_OUT")
    if (( FT_RC == 0 )); then ft_result PASS "netinfo default run" "rc 0, $rows_default interface row(s) shown"
    else ft_result FAIL "netinfo default run" "rc $FT_RC"; fi

    ft_run "netinfo.sh --kv" -- bash "$FT_MOD/netinfo.sh" --kv
    kv=$FT_OUT
    FT_IFACE=$(ft_kv_get interface <<<"$kv")
    ip4=$(ft_kv_get ipv4 <<<"$kv"); state=$(ft_kv_get state <<<"$kv")
    if [[ -n "$ip4" ]]; then ft_result PASS "netinfo ipv4" "$FT_IFACE has $ip4"
    else ft_result FAIL "netinfo ipv4" "no IPv4 on primary interface '$FT_IFACE' (is the machine connected?)"; fi
    if [[ "$state" == UP ]]; then ft_result PASS "netinfo state" "$FT_IFACE is UP"
    else ft_result "$FT_BAD" "netinfo state" "$FT_IFACE state is '${state:-empty}', expected UP"; fi

    mode=$(ft_kv_get addr_mode <<<"$kv"); left=$(ft_kv_get lease_left <<<"$kv")
    case "$mode" in
        static) ft_result PASS "netinfo addr_mode" "static address" ;;
        dhcp)
            if ft_is_uint "$left" && (( left > 0 )); then ft_result PASS "netinfo addr_mode" "dhcp, lease has ${left}s left"
            elif [[ "$left" == forever ]]; then ft_result WARN "netinfo addr_mode" "dhcp but lease_left is 'forever' (unusual)"
            else ft_result FAIL "netinfo addr_mode" "dhcp but lease_left='$left' is not a positive number"; fi ;;
        *) ft_result FAIL "netinfo addr_mode" "expected dhcp or static, got '${mode:-empty}'" ;;
    esac

    ft_run "netinfo.sh --all" -- bash "$FT_MOD/netinfo.sh" --all
    rows_all=$(ft_count_iface_rows <<<"$FT_OUT")
    if (( FT_RC == 0 && rows_all >= rows_default )); then ft_result PASS "netinfo --all" "$rows_all row(s) >= $rows_default in the default view"
    else ft_result FAIL "netinfo --all" "rc $FT_RC, $rows_all row(s) vs $rows_default in the default view"; fi
}

ft_check_subnet() {
    section "subnet"
    local kv net prefix bc hosts kbrd knets
    ft_run "subnet.sh --kv" -- bash "$FT_MOD/subnet.sh" --kv
    if (( FT_RC != 0 )); then ft_result FAIL "subnet --kv" "rc $FT_RC (no IPv4 address?)"; return; fi
    kv=$FT_OUT
    net=$(ft_kv_get network <<<"$kv"); prefix=$(ft_kv_get prefix <<<"$kv")
    bc=$(ft_kv_get broadcast <<<"$kv"); hosts=$(ft_kv_get hosts <<<"$kv")

    # what the kernel says (read-only commands, saved in the report too)
    ft_run "ip -4 -o addr show dev $FT_IFACE" --noscan -- ip -4 -o addr show dev "$FT_IFACE"
    kbrd=$(ft_kernel_brd <<<"$FT_OUT")
    ft_run "ip route show dev $FT_IFACE" --noscan -- ip route show dev "$FT_IFACE"
    knets=$(ft_kernel_nets <<<"$FT_OUT")

    if [[ -z "$kbrd" ]]; then
        ft_result SKIP "subnet broadcast" "kernel shows no brd for $FT_IFACE (point-to-point or /32)"
    elif [[ "$bc" == "$kbrd" ]]; then ft_result PASS "subnet broadcast" "$bc matches the kernel brd"
    else ft_result FAIL "subnet broadcast" "subnet.sh says '$bc', kernel brd is '$kbrd'"; fi

    if [[ -z "$knets" ]]; then
        ft_result WARN "subnet network" "no 'proto kernel scope link' route for $FT_IFACE to compare with"
    elif grep -qxF "$net/$prefix" <<<"$knets"; then ft_result PASS "subnet network" "$net/$prefix matches the kernel route"
    else ft_result "$FT_BAD" "subnet network" "subnet.sh says $net/$prefix, kernel routes: $(paste -sd' ' - <<<"$knets")"; fi

    if ft_is_uint "$hosts" && (( hosts > 0 )); then ft_result PASS "subnet hosts" "$hosts usable host(s)"
    else ft_result FAIL "subnet hosts" "hosts='$hosts', expected > 0"; fi
}

ft_check_wifi() {
    section "wifi"
    if ! wifi_iface >/dev/null; then
        ft_result SKIP "wifi" "no Wi-Fi adapter (VM/WSL?)"
        return
    fi
    local w iface sig chan sec nm_sig diff n
    iface=$(wifi_iface)
    ft_run "wifi.sh --kv" -- bash "$FT_MOD/wifi.sh" --kv
    w=$FT_OUT
    FT_SSID=$(ft_kv_get ssid <<<"$w")
    if [[ -z "$FT_SSID" ]]; then
        if has_cmd nmcli && [[ "$(nmcli -t -f RUNNING general 2>/dev/null)" != running ]]; then
            ft_result WARN "wifi connection" "NetworkManager not running (sudo systemctl start NetworkManager)"
        else
            ft_result WARN "wifi connection" "adapter $iface present but not connected: connect to Wi-Fi and run again"
        fi
    else
        ft_result PASS "wifi ssid" "connected to '$FT_SSID' on $iface"
        sig=$(ft_kv_get signal <<<"$w"); chan=$(ft_kv_get channel <<<"$w"); sec=$(ft_kv_get security <<<"$w")
        if ft_is_uint "$sig" && (( sig <= 100 )); then ft_result PASS "wifi signal" "$sig %"
        else ft_result FAIL "wifi signal" "'$sig' is not a number from 0 to 100"; fi
        if ! has_cmd nmcli; then
            ft_result WARN "wifi channel/security" "nmcli not installed — sudo apt install network-manager"
        else
            if ft_is_uint "$chan"; then ft_result PASS "wifi channel" "$chan"
            else ft_result FAIL "wifi channel" "'$chan' is not numeric"; fi
            if [[ -n "$sec" ]]; then ft_result PASS "wifi security" "$sec"
            else ft_result FAIL "wifi security" "empty (open networks should say 'open')"; fi
            # cross-check with nmcli's own number for the connected network
            ft_run "nmcli -t -f IN-USE,SIGNAL dev wifi" --noscan -- nmcli -t -f IN-USE,SIGNAL dev wifi
            nm_sig=$(ft_nmcli_inuse_signal <<<"$FT_OUT")
            if ft_is_uint "$nm_sig" && ft_is_uint "$sig"; then
                diff=$(( sig > nm_sig ? sig - nm_sig : nm_sig - sig ))
                if (( diff <= 5 )); then ft_result PASS "wifi signal vs nmcli" "$sig % vs $nm_sig % (diff $diff)"
                else ft_result FAIL "wifi signal vs nmcli" "$sig % vs $nm_sig % (diff $diff > 5)"; fi
            else ft_result WARN "wifi signal vs nmcli" "no nmcli row marked * to compare"; fi
        fi
    fi
    if has_cmd iw; then
        ft_run "iw dev $iface link" --noscan -- iw dev "$iface" link
        if grep -q 'Not connected' <<<"$FT_OUT"; then ft_result WARN "iw dev link" "Not connected."
        else ft_result PASS "iw dev link" "raw output saved in the report"; fi
    else
        ft_result SKIP "iw dev link" "iw not installed — sudo apt install iw"
    fi
    if ! has_cmd nmcli; then
        ft_result SKIP "wifi --scan" "nmcli not installed — sudo apt install network-manager"
    else
        ft_run "wifi.sh --scan" --noscan --timeout 60 -- bash "$FT_MOD/wifi.sh" --scan
        n=$(ft_count_scan_rows <<<"$FT_OUT")
        if (( n >= 1 )); then ft_result PASS "wifi --scan" "$n network(s) listed in ${FT_DUR}s"
        elif [[ "$(nmcli radio wifi 2>/dev/null)" == disabled ]]; then ft_result WARN "wifi --scan" "Wi-Fi radio is off"
        else ft_result FAIL "wifi --scan" "no network listed (rc $FT_RC)"; fi
    fi
}

ft_check_public_ip() {
    section "public_ip"
    if ! has_cmd curl; then ft_result SKIP "public_ip" "curl not installed — sudo apt install curl"; return; fi
    local ip
    ft_run "public_ip.sh --kv --refresh" -- bash "$FT_MOD/public_ip.sh" --kv --refresh
    ip=$(ft_kv_get public_ip <<<"$FT_OUT")
    if [[ -z "$ip" || "$ip" == "-" ]]; then ft_result SKIP "public_ip" "no answer from the lookup service (offline?)"
    elif ft_is_ip "$ip"; then FT_PUBLIC_IP=$ip; ft_result PASS "public_ip" "looks like a valid IP address"
    else ft_result FAIL "public_ip" "'$ip' is not an IP address"; fi
}

ft_check_audit() {
    section "security_audit"
    local enc1 id1 id2 warns
    ft_run "security_audit.sh (1st run)" -- bash "$FT_MOD/security_audit.sh"
    if (( FT_RC == 0 )); then ft_result PASS "audit run" "rc 0 in ${FT_DUR}s"
    else ft_result FAIL "audit run" "rc $FT_RC"; fi
    enc1=$(grep 'Wi-Fi encryption' <<<"$FT_OUT")
    id1=$(grep 'Router identity' <<<"$FT_OUT")
    if [[ -n "$FT_SSID" ]]; then
        if [[ -z "$enc1" ]]; then ft_result FAIL "audit Wi-Fi encryption" "line missing"
        elif [[ "$enc1" == *unknown* ]]; then ft_result FAIL "audit Wi-Fi encryption" "says unknown while on Wi-Fi: $enc1"
        else ft_result PASS "audit Wi-Fi encryption" "${enc1#* }"; fi
    else
        ft_result SKIP "audit Wi-Fi encryption" "not connected to Wi-Fi"
    fi
    warns=$(grep -cE '^(⚠|✘)' <<<"$FT_OUT")
    (( warns > 0 )) && ft_result WARN "audit findings" "$warns warning line(s) (see raw output; may be normal, e.g. open ports)"

    if [[ -z "$id1" ]]; then ft_result FAIL "audit router identity" "line missing"; return; fi
    if [[ "$id1" == *"first visit"* ]]; then
        ft_result PASS "audit router identity (1st)" "first visit, as expected with a fresh state dir"
        ft_run "security_audit.sh (2nd run)" -- bash "$FT_MOD/security_audit.sh"
        id2=$(grep 'Router identity' <<<"$FT_OUT")
        if [[ "$id2" == *unchanged* ]]; then ft_result PASS "audit router identity (2nd)" "unchanged"
        else ft_result FAIL "audit router identity (2nd)" "expected 'unchanged', got: ${id2:-no line}"; fi
    elif [[ "$id1" == *"not available"* ]]; then
        ft_result WARN "audit router identity" "router MAC not in the neighbour table, so nothing was compared"
    else
        ft_result FAIL "audit router identity (1st)" "expected 'first visit', got: ${id1#* }"
    fi
}

ft_check_lan() {
    section "lan_scan"
    if (( FT_AUTO && ! FT_LAN )); then ft_result SKIP "lan_scan" "not run in --auto (add --lan to include it)"; return; fi
    if (( ! FT_AUTO )); then
        ft_ask "Only scan networks you own or may test. Scan this network now? [y/N]" \
            || { ft_result SKIP "lan_scan" "you did not confirm the scan"; return; }
    fi
    local sum gw target n k s1
    ft_run "lan_scan.sh --devices (1st)" --timeout 300 -- bash "$FT_MOD/lan_scan.sh" --devices
    s1=$FT_DUR
    if (( FT_RC == 124 )); then ft_result WARN "lan_scan run" "timed out (slow DNS or very large network?)"; return; fi
    if (( FT_RC == 0 )); then ft_result PASS "lan_scan run" "rc 0 in ${s1}s"
    else ft_result "$FT_BAD" "lan_scan run" "rc $FT_RC"; fi
    sum=$(ft_lan_summary <<<"$FT_OUT"); n=$(awk '{print $2}' <<<"$sum")
    if [[ "$sum" == first* ]]; then ft_result PASS "lan_scan baseline" "first scan saved $n device(s) as the baseline"
    else ft_result "$FT_BAD" "lan_scan baseline" "no 'First scan: saved' message (got: $sum)"; fi

    if ft_is_uint "$n" && (( n >= 1 )); then ft_result PASS "lan_scan devices" "$n device(s) found"
    elif grep -q 'is large' <<<"$FT_OUT"; then ft_result WARN "lan_scan devices" "none found; only one /24 of a big network was scanned"
    else ft_result "$FT_BAD" "lan_scan devices" "no device found (not even the router)"; fi

    # the gateway must be tagged "router", if it lies inside the scanned range
    gw=$(default_gateway)
    target=$(sed -n 's/.*Scanning \([0-9.]*\/[0-9]*\).*/\1/p' <<<"$FT_OUT" | head -1)
    if ! ft_is_ip "$gw"; then ft_result SKIP "lan_scan router tag" "no default gateway address (got '$gw')"
    elif [[ -n "$target" ]] && ! ip_in_subnet "$gw" "$target"; then
        ft_result SKIP "lan_scan router tag" "gateway $gw is outside the scanned $target"
    elif awk -v g="$gw" '$1 == g && /router/ { f = 1 } END { exit !f }' <<<"$FT_OUT"; then
        ft_result PASS "lan_scan router tag" "gateway $gw is tagged router"
    else ft_result "$FT_BAD" "lan_scan router tag" "gateway $gw is not tagged router"; fi

    if ! ft_is_uint "$n" || (( n == 0 )); then
        ft_result SKIP "lan_scan 2nd run" "no baseline was saved (0 devices)"; return
    fi
    ft_run "lan_scan.sh --devices (2nd)" --timeout 300 -- bash "$FT_MOD/lan_scan.sh" --devices
    sum=$(ft_lan_summary <<<"$FT_OUT"); k=$(awk '{print $3}' <<<"$sum")
    if (( FT_RC == 124 )); then ft_result WARN "lan_scan 2nd run" "timed out (slow DNS or very large network?)"
    elif [[ "$sum" != later* ]]; then ft_result "$FT_BAD" "lan_scan 2nd run" "no '... found, N new' message (got: $sum), ${FT_DUR}s"
    elif [[ "$k" == 0 ]]; then ft_result PASS "lan_scan 2nd run" "0 new device(s), ${FT_DUR}s"
    else ft_result WARN "lan_scan 2nd run" "$k new device(s): a device woke up between scans, or the scan missed one the first time"; fi
}

ft_check_ipconflict() {
    section "ip_conflict"
    local kv passive active
    ft_run "ip_conflict.sh --kv" -- bash "$FT_MOD/ip_conflict.sh" --kv
    kv=$FT_OUT
    passive=$(ft_kv_get passive <<<"$kv"); active=$(ft_kv_get active <<<"$kv")
    if (( FT_RC != 0 )); then ft_result FAIL "ip_conflict run" "rc $FT_RC"
    else ft_result PASS "ip_conflict run" "rc 0"; fi
    if [[ "$passive" == clear ]]; then ft_result PASS "ip_conflict passive" "no other MAC claims our IP"
    else ft_result FAIL "ip_conflict passive" "passive='$passive' (possible duplicate IP: $(ft_kv_get conflict_macs <<<"$kv"))"; fi
    if (( EUID == 0 )); then ft_result SKIP "ip_conflict without sudo" "running as root, active=$active"
    elif [[ "$active" == skipped ]]; then ft_result PASS "ip_conflict without sudo" "active=skipped (needs root)"
    else ft_result FAIL "ip_conflict without sudo" "expected active=skipped, got '$active'"; fi

    # the active check: needs the iputils arping and root
    if ! has_cmd arping || [[ "$(arping -V 2>&1 | arping_flavor)" != iputils ]]; then
        ft_result SKIP "ip_conflict active (sudo)" "iputils arping missing — sudo apt install iputils-arping, then run again"
        return
    fi
    if (( FT_AUTO )); then ft_result SKIP "ip_conflict active (sudo)" "sudo step is not run in --auto"; return; fi
    ft_ask "Run the active duplicate-IP check with sudo? [y/N]" \
        || { ft_result SKIP "ip_conflict active (sudo)" "you did not confirm"; return; }
    if (( EUID != 0 )) && ! sudo -n true 2>/dev/null; then        # no sudo ticket yet: ask for the password
        if sudo -v; then FT_SUDO=1; else ft_result SKIP "ip_conflict active (sudo)" "sudo password not accepted"; return; fi
    fi
    if (( EUID == 0 )); then ft_run "ip_conflict.sh --kv (root)" -- bash "$FT_MOD/ip_conflict.sh" --kv
    else ft_run "sudo ip_conflict.sh --kv" --sudo -- bash "$FT_MOD/ip_conflict.sh" --kv; fi
    if grep -q 'sudo:' <<<"$FT_OUT"; then
        ft_result SKIP "ip_conflict active (sudo)" "sudo refused: $(grep -m1 'sudo:' <<<"$FT_OUT")"; return
    fi
    active=$(ft_kv_get active <<<"$FT_OUT")
    case "$active" in
        unique)   ft_result PASS "ip_conflict active (sudo)" "active=unique, nobody else answered for our IP" ;;
        conflict) ft_result FAIL "ip_conflict active (sudo)" "another device answered: $(ft_kv_get conflict_macs <<<"$FT_OUT")" ;;
        *)        ft_result FAIL "ip_conflict active (sudo)" "expected active=unique, got '${active:-empty}'" ;;
    esac
}

ft_check_netwatch() {
    section "netwatch"
    ft_run "netwatch.sh --for 3" --timeout 20 -- bash "$FT_MOD/netwatch.sh" --for 3
    if (( FT_RC == 0 )) && grep -q 'Watched for' <<<"$FT_OUT"; then
        ft_result PASS "netwatch short run" "rc 0, summary line present"
    else ft_result FAIL "netwatch short run" "rc $FT_RC, summary line 'Watched for' missing"; fi

    if (( FT_AUTO )); then ft_result SKIP "netwatch manual test" "needs you (not run in --auto)"; return; fi
    echo
    echo "  Manual test: when you press Enter, a 45-second watch starts."
    echo "  Turn Wi-Fi off, wait 5 s, turn it on again (or unplug and re-plug the cable)."
    ft_ask "Run the 45-second manual netwatch test now? [y/N]" \
        || { ft_result SKIP "netwatch manual test" "you did not confirm"; return; }
    printf 'Press Enter to start the 45 s watch... '
    read -r _ || true
    ft_run "netwatch.sh --for 45 (manual)" --live --timeout 60 -- bash "$FT_MOD/netwatch.sh" --for 45
    case "$(ft_netwatch_verdict "$FT_IFACE $(wifi_iface 2>/dev/null)" <<<"$FT_OUT")" in
        ok)     ft_result PASS "netwatch manual test" "saw the link/IP go down and come back" ;;
        nobad)  ft_result FAIL "netwatch manual test" "no 'down / lost IPv4 / route removed' event (did you switch it off?)" ;;
        *)      ft_result FAIL "netwatch manual test" "went down but no 'UP / got IPv4 / path added' event followed" ;;
    esac
}

ft_check_project() {
    section "project health"
    local res flag missing=""
    ft_run "tests/run_tests.sh" --noscan --timeout 300 -- bash tests/run_tests.sh
    res=$(grep 'Result:' <<<"$FT_OUT" | tail -1)
    if (( FT_RC == 0 )); then ft_result PASS "run_tests.sh" "${res:-rc 0} (${FT_DUR}s)"
    else ft_result FAIL "run_tests.sh" "rc $FT_RC ${res}"; fi

    if ! has_cmd shellcheck; then
        ft_result SKIP "shellcheck" "not installed — sudo apt install shellcheck"
    else
        ft_run "shellcheck -x -S warning modules/02-netinfo/*.sh" --noscan -- shellcheck -x -S warning "$FT_MOD"/*.sh
        if (( FT_RC == 0 )); then ft_result PASS "shellcheck" "no warnings"
        else ft_result FAIL "shellcheck" "rc $FT_RC (see raw output)"; fi
    fi

    ft_run "wifiguard.sh --help" --noscan -- bash wifiguard.sh --help
    for flag in --subnet --ipconflict --netwatch --audit; do
        grep -q -- "$flag" <<<"$FT_OUT" || missing+=" $flag"
    done
    if [[ -z "$missing" ]]; then ft_result PASS "wifiguard --help" "lists --subnet --ipconflict --netwatch --audit"
    else ft_result FAIL "wifiguard --help" "missing:$missing"; fi

    ft_run "wifiguard.sh --info" -- bash wifiguard.sh --info
    if (( FT_RC == 0 )); then ft_result PASS "wifiguard --info" "rc 0"
    elif grep -qE 'Could not reach|curl is not installed' <<<"$FT_OUT"; then
        # public_ip.sh returns 1 when the lookup fails (offline or curl missing)
        if has_cmd curl; then ft_result WARN "wifiguard --info" "rc $FT_RC only because the public IP lookup is offline"
        else ft_result WARN "wifiguard --info" "rc $FT_RC only because the public IP lookup failed (curl missing)"; fi
    else ft_result FAIL "wifiguard --info" "rc $FT_RC"; fi
}

ft_manual_checklist() {
    section "Manual checklist (not automated)"
    if has_cmd dialog; then
        echo "  1. Run:  bash wifiguard.sh"
        echo "  2. Open \"Network Information\" and \"Advanced Tools\"."
        echo "  3. Confirm the subnet, duplicate-IP, network-watch and audit tools appear and open without errors."
    else
        echo "  dialog is not installed: sudo apt install dialog, then run  bash wifiguard.sh"
        echo "  and check \"Network Information\" and \"Advanced Tools\" show the new tools."
    fi
}

# =============================================================================
#  Report
# =============================================================================
ft_write_report() {   # ft_write_report FILE
    local file="$1" branch commit mode
    branch=$(git -C "$WGP_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
    commit=$(git -C "$WGP_ROOT" rev-parse --short HEAD 2>/dev/null || echo "unknown")
    mode="interactive"; (( FT_AUTO )) && mode="--auto"; (( FT_LAN )) && mode+=" --lan"
    {
        echo "WiFi Guard Pro - field test report"
        echo "=================================="
        echo "Date:       $(now_ts)"
        echo "Repo:       branch $branch, commit $commit"
        echo "Mode:       $mode"
        if (( FT_REDACT )); then
            echo "Redaction:  ON (hidden: MACs after the vendor part, public IP, ISP, location, global IPv6, this computer's name, names of other LAN devices)"
        else
            echo "Redaction:  OFF (--no-redact): MACs, public IP, IPv6, computer and device names are in this file"
        fi
        echo "Review before sharing: NOT hidden are your Wi-Fi name (SSID), interface names and local IP addresses."
        echo
        echo "== Environment =="
        echo "$FT_ENV"
        echo
        echo "== Summary =="
        printf '%s\n' "${FT_LINES[@]}"
        echo
        echo "PASS $FT_N_PASS   FAIL $FT_N_FAIL   WARN $FT_N_WARN   SKIP $FT_N_SKIP"
        echo
        echo "== Raw output =="
        cat "$FT_RAW"
    } | ft_redact > "$file"
}

ft_main() {
    local arg
    if (( EUID == 0 )); then msg_err "Run without sudo — the script asks for sudo only when needed"; return 2; fi
    for arg in "$@"; do
        case "$arg" in
            --auto) FT_AUTO=1 ;;
            --lan) FT_LAN=1 ;;
            --no-redact) FT_REDACT=0 ;;
            -h|--help) sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,2\}//'; return 0 ;;
            *) msg_err "Unknown option '$arg' (use --auto, --lan, --no-redact or -h)"; return 2 ;;
        esac
    done

    cd "$WGP_ROOT" || return 1                    # all commands use paths relative to the repo
    FT_TMP=$(mktemp -d) || { msg_err "cannot create a temp dir"; return 1; }
    trap 'rm -rf "$FT_TMP"; if (( FT_SUDO )); then sudo -k; fi' EXIT   # temp dir (and our sudo ticket) always go away
    trap 'exit 130' INT TERM
    FT_STATE="$FT_TMP/state"; FT_RAW="$FT_TMP/raw.txt"
    mkdir -p "$FT_STATE"; : > "$FT_RAW"
    FT_HOST=$(hostname 2>/dev/null)
    if ft_is_vpn_iface "$(default_iface)"; then FT_VPN=1; FT_BAD=WARN; fi

    section "WiFi Guard Pro field test  •  $(now_ts)"
    echo "  This runs every Member 2 script on this machine and writes a report."
    echo "  It does not change your network settings. Answer y/N when asked; N is the default."

    if (( FT_VPN )); then
        msg_warn "A VPN looks active ($(default_iface)): disconnect it and run again for accurate results"
    fi
    ft_check_environment
    ft_check_netinfo
    ft_check_subnet
    ft_check_wifi
    ft_check_public_ip
    ft_check_audit
    ft_check_lan
    ft_check_ipconflict
    ft_check_netwatch
    ft_check_project
    ft_manual_checklist

    section "Summary"
    printf '  PASS %d   FAIL %d   WARN %d   SKIP %d\n' "$FT_N_PASS" "$FT_N_FAIL" "$FT_N_WARN" "$FT_N_SKIP"
    local report
    report="$REPORT_DIR/field_test_$(now_file).txt"
    mkdir -p "$REPORT_DIR"
    ft_write_report "$report"
    echo
    msg_info "Report written to: $report"
    msg_info "Read it before you send it: your Wi-Fi name, interface names and local IP addresses are NOT hidden."
    (( FT_N_FAIL == 0 ))
}

if wgp_is_main; then ft_main "$@"; fi
