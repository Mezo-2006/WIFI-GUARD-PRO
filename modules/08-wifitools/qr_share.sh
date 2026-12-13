#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — Wi-Fi power tools : ★ Guest Wi-Fi QR Code
#  modules/08-wifitools/qr_share.sh
#
#  Shows a QR code guests can scan with a phone camera to join your Wi-Fi.
#  The password is displayed on screen only — it is never written to the log.
#
#  Usage:  bash qr_share.sh [--manual | --help]
# =============================================================================
# shellcheck source=../02-netinfo/wifi.sh
source "$(dirname "${BASH_SOURCE[0]}")/../02-netinfo/wifi.sh"

# wifi_qr_escape TEXT → backslash-escape \ ; , : " (Wi-Fi QR spec)
wifi_qr_escape() {
    printf '%s' "$1" | sed -e 's/[\;,:"]/\\&/g'
}

# wifi_qr_payload SSID PASS SEC → WIFI:T:WPA;S:<ssid>;P:<pass>;;
#   SEC: wpa-psk | sae | wpa* → WPA, wep → WEP, empty/open/none/-- → nopass
wifi_qr_payload() {
    local ssid pass="$2" sec="${3:-}" t
    ssid=$(wifi_qr_escape "$1")
    [[ "$ssid" =~ ^[0-9A-Fa-f]+$ ]] && ssid="\"$ssid\""
    sec=${sec,,}
    case "$sec" in
        ""|open|none|nopass|--) t=nopass ;;
        wep)                    t=WEP ;;
        *)                      t=WPA ;;
    esac
    if [[ "$t" == nopass ]]; then
        printf 'WIFI:T:nopass;S:%s;;' "$ssid"
    else
        local p; p=$(wifi_qr_escape "$pass")
        [[ "$p" =~ ^[0-9A-Fa-f]+$ ]] && p="\"$p\""
        printf 'WIFI:T:%s;S:%s;P:%s;;' "$t" "$ssid" "$p"
    fi
}

# parse_active_wifi (stdin: `nmcli -t -f NAME,TYPE,DEVICE connection show --active`)
#   → name of the first Wi-Fi connection (escaped colons restored)
parse_active_wifi() {
    awk -F: '
    {
        gsub(/\\\\/, "\002"); gsub(/\\:/, "\001")
        n = split($0, f, ":")
        if (n >= 2 && (f[2] == "802-11-wireless" || f[2] == "wifi")) {
            gsub(/\001/, ":", f[1]); gsub(/\002/, "\\", f[1])
            print f[1]; exit
        }
    }'
}

qr_render() {   # qr_render PAYLOAD
    if has_cmd qrencode; then
        printf '%s' "$1" | qrencode -t ANSIUTF8
    else
        msg_warn "qrencode is not installed, so no QR image can be drawn."
        msg_info "Install it with: sudo apt install qrencode"
        kv "Payload" "$1"
        msg_info "Any online-free QR generator can turn this text into a code."
    fi
}

# nmcli_unescape → undo nmcli terse/-g escaping ("\:" → ":", "\\" → "\")
nmcli_unescape() { sed 's/\\\(.\)/\1/g'; }

qr_share() {   # qr_share [--manual]
    local ssid="" pass="" sec="" name="" out
    section "Share Wi-Fi with a Guest (QR code)"
    if [[ "${1:-}" != "--manual" ]]; then
        if ! has_cmd nmcli; then
            msg_warn "nmcli not found (sudo apt install network-manager) — switching to manual entry."
        else
            name=$(nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null | parse_active_wifi)
            if [[ -z "$name" ]]; then
                msg_warn "No active Wi-Fi connection found — switching to manual entry."
            else
                ssid=$(nmcli -g 802-11-wireless.ssid connection show "$name" 2>/dev/null | nmcli_unescape)
                ssid=${ssid:-$name}
                out=$(nmcli -s -g 802-11-wireless-security.key-mgmt,802-11-wireless-security.psk \
                      connection show "$name" 2>/dev/null)
                sec=$(sed -n 1p <<<"$out"); pass=$(sed -n 2p <<<"$out" | nmcli_unescape)
                if [[ -z "$sec" ]]; then
                    sec=open
                elif [[ "$sec" != wpa-psk && "$sec" != sae ]]; then
                    msg_warn "Security '$sec' (enterprise/WEP-style login) cannot be shared with a simple QR code."
                    return 0
                elif [[ -z "$pass" ]]; then
                    msg_warn "The password for '$ssid' is not readable (it may need sudo, or be stored by the desktop keyring)."
                    msg_info "Try:  sudo bash modules/08-wifitools/qr_share.sh   — or type it now."
                fi
            fi
        fi
    fi
    if [[ -z "$ssid" ]]; then
        read -rp "  Wi-Fi name (SSID): " ssid || return 0
        [[ -n "$ssid" ]] || { msg_warn "No SSID given."; return 0; }
        read -rp "  Security [wpa/wep/open] (default wpa): " sec || sec=wpa
        sec=${sec:-wpa}
    fi
    if [[ "${sec,,}" != open && -z "$pass" ]]; then
        read -rsp "  Password for '$ssid' (hidden while typing): " pass || pass=""
        echo
        [[ -n "$pass" ]] || { msg_warn "No password entered; nothing to share."; return 0; }
    fi
    echo
    kv "Network"  "${C_BOLD}$ssid${C_RESET}"
    kv "Security" "${sec:-open}"
    [[ "${sec,,}" != open ]] && kv "Password" "$pass"
    echo
    qr_render "$(wifi_qr_payload "$ssid" "$pass" "$sec")"
    echo
    msg_info "Guests: open the phone camera and point it at the code. Clear your screen afterwards."
    log_info qr_share "QR shown for $ssid"
}

_qr_usage() {
    cat <<'USAGE'
Usage: qr_share.sh [--manual | --help]
  (no args)  use the active Wi-Fi connection (nmcli) and show a QR code
  --manual   type the SSID, security and password yourself
Needs: qrencode (sudo apt install qrencode). The password is never logged.
USAGE
}

if wgp_is_main; then
    case "${1:-}" in
        --manual) qr_share --manual ;;
        -h|--help) _qr_usage ;;
        *) qr_share ;;
    esac
fi
