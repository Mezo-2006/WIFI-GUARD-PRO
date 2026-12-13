#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for Wi-Fi power tools — modules/08-wifitools
source "$TESTS_DIR/../modules/08-wifitools/spectrum.sh"
source "$TESTS_DIR/../modules/08-wifitools/heatmap.sh"
source "$TESTS_DIR/../modules/08-wifitools/qr_share.sh"

parsed=$(parse_nmcli_wifi < "$FIX/wifitools_nmcli.txt")
assert_eq "nmcli parse: plain 2.4 line"      "6 80 2.4 HomeNet"     "$(sed -n 1p <<<"$parsed")"
assert_eq "nmcli parse: escaped colon SSID"  "1 60 2.4 Cafe:Free"   "$(sed -n 2p <<<"$parsed")"
assert_eq "nmcli parse: hidden SSID"         "11 20 2.4 <hidden>"   "$(sed -n 5p <<<"$parsed")"
assert_eq "nmcli parse: 5 GHz band"          "36 70 5 Five"         "$(sed -n 6p <<<"$parsed")"
assert_eq "nmcli parse: line count"          "8"                    "$(wc -l <<<"$parsed" | tr -d ' ')"

s24=$(channel_scores 2.4 <<<"$parsed")
assert_eq "2.4 score ch1"   "1 60"   "$(sed -n 1p <<<"$s24")"
assert_eq "2.4 score ch6"   "6 130"  "$(sed -n 2p <<<"$s24")"
assert_eq "2.4 score ch11"  "11 50"  "$(sed -n 3p <<<"$s24")"
assert_eq "2.4 best channel" "11"    "$(best_channel 2.4 <<<"$parsed")"
assert_eq "2.4 overlap weighting" "1 60|6 40|11 0" \
    "$(echo "3 100 2.4 X" | channel_scores 2.4 | paste -sd'|' | sed 's/ /_/g; s/_/ /g')"
assert_eq "2.4 extra channel arg" "3 100" "$(echo "3 100 2.4 X" | channel_scores 2.4 3 | tail -1)"

s5=$(channel_scores 5 <<<"$parsed")
assert_eq "5 score ch36 (same channel only)" "36 110" "$(sed -n 1p <<<"$s5")"
assert_eq "5 score ch40 (neighbour ignored)" "40 0"   "$(sed -n 2p <<<"$s5")"
assert_eq "5 score ch149"  "149 20" "$(grep '^149 ' <<<"$s5")"
assert_eq "5 best channel" "40"     "$(best_channel 5 <<<"$parsed")"

iw_out=$(printf 'BSS aa:bb:cc:dd:ee:ff(on wlan0)\n\tfreq: 2437\n\tsignal: -60.00 dBm\n\tSSID: Lab\nBSS 11:22:33:44:55:66(on wlan0)\n\tfreq: 5180\n\tsignal: -30.00 dBm\n\tSSID: Fast\n' | parse_iw_scan)
assert_eq "iw parse: 2.4 GHz" "6 50 2.4 Lab"  "$(sed -n 1p <<<"$iw_out")"
assert_eq "iw parse: 5 GHz"   "36 100 5 Fast" "$(sed -n 2p <<<"$iw_out")"

assert_eq "heat_color 60 → green"   "green"  "$(heat_color 60)"
assert_eq "heat_color 59 → yellow"  "yellow" "$(heat_color 59)"
assert_eq "heat_color 40 → yellow"  "yellow" "$(heat_color 40)"
assert_eq "heat_color 39 → red"     "red"    "$(heat_color 39)"
heat_in=$'kitchen 71\ngarage 18\nliving room 88\nbedroom 42'
assert_eq "heat_rank order" "living room 88|kitchen 71|bedroom 42|garage 18" \
    "$(heat_rank <<<"$heat_in" | paste -sd'|')"
assert_eq "heat_summary" "best=living room worst=garage dead=1" "$(heat_summary <<<"$heat_in")"
assert_eq "heat_summary empty" "best= worst= dead=0" "$(heat_summary </dev/null)"

assert_eq "QR WPA payload"  'WIFI:T:WPA;S:Home;P:secret123;;' "$(wifi_qr_payload Home secret123 wpa-psk)"
assert_eq "QR SAE payload"  'WIFI:T:WPA;S:Home;P:pw;;'        "$(wifi_qr_payload Home pw sae)"
assert_eq "QR open payload" 'WIFI:T:nopass;S:Home;;'          "$(wifi_qr_payload Home "" open)"
assert_eq "QR open (empty sec)" 'WIFI:T:nopass;S:Home;;'      "$(wifi_qr_payload Home ignored "")"
assert_eq "QR hex-looking SSID is quoted" 'WIFI:T:nopass;S:"Cafe";;' "$(wifi_qr_payload Cafe "" open)"
assert_eq "QR hex-looking password is quoted" 'WIFI:T:WPA;S:Home;P:"12345678";;' "$(wifi_qr_payload Home 12345678 WPA2)"
assert_eq "QR escaping" 'WIFI:T:WPA;S:a\;b\,c\:d;P:p\\w\"x\;y;;' \
    "$(wifi_qr_payload 'a;b,c:d' 'p\w"x;y' wpa-psk)"
assert_eq "active wifi parse" "Home:5G" \
    "$(printf 'lo:loopback:lo\nHome\\:5G:802-11-wireless:wlan0\n' | parse_active_wifi)"
unset parsed s24 s5 iw_out heat_in
