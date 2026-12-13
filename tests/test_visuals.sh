#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for the visuals module — modules/07-visuals (pure functions only)
source "$TESTS_DIR/../modules/07-visuals/radar.sh"
source "$TESTS_DIR/../modules/07-visuals/traceviz.sh"
source "$TESTS_DIR/../modules/07-visuals/weather.sh"

# ---- parse_traceroute: traceroute -n format --------------------------------
out=$(parse_traceroute < "$FIX/visuals_traceroute.txt")
assert_eq "traceroute: 7 hops"            "7" "$(wc -l <<<"$out" | tr -d ' ')"
assert_eq "traceroute: hop 1 average"     "1 192.168.1.1 1.2"  "$(sed -n 1p <<<"$out")"
assert_eq "traceroute: hop 2 average"     "2 10.20.0.1 8.0"    "$(sed -n 2p <<<"$out")"
assert_eq "traceroute: star hop"          "3 - -"              "$(sed -n 3p <<<"$out")"
assert_eq "traceroute: partial stars"     "4 41.33.0.5 13.0"   "$(sed -n 4p <<<"$out")"
assert_eq "traceroute: continuation line" "5 41.33.8.9 15.0"   "$(sed -n 5p <<<"$out")"
assert_eq "traceroute: last hop"          "7 8.8.8.8 98.2"     "$(sed -n 7p <<<"$out")"
assert_eq "traceroute: slowest hop (far)" "6 81.0 72.14.1.1 far" "$(trace_slowest_hop <<<"$out")"

# ---- parse_traceroute: tracepath -n format ---------------------------------
out=$(parse_traceroute < "$FIX/visuals_tracepath.txt")
assert_eq "tracepath: 6 hops (dupes merged)" "6" "$(wc -l <<<"$out" | tr -d ' ')"
assert_eq "tracepath: hop 1 averaged"        "1 192.168.1.1 0.5" "$(sed -n 1p <<<"$out")"
assert_eq "tracepath: hop 2 averaged"        "2 10.20.0.1 8.0"   "$(sed -n 2p <<<"$out")"
assert_eq "tracepath: 'no reply' hop"        "3 - -"             "$(sed -n 3p <<<"$out")"
assert_eq "tracepath: asymm suffix ignored"  "4 41.33.0.5 12.9"   "$(sed -n 4p <<<"$out")"
assert_eq "tracepath: slowest hop (isp)"     "5 167.1 41.33.8.9 isp" "$(trace_slowest_hop <<<"$out")"
assert_eq "parse_traceroute: empty input"    "" "$(parse_traceroute <<<"")"

# ---- verdict hop selection / scope -----------------------------------------
assert_eq "verdict: first hop slow = local" "1 90.0 192.168.1.1 local" \
    "$(printf '1 192.168.1.1 90.0\n2 10.0.0.1 92.0\n3 8.8.8.8 95.0\n' | trace_slowest_hop)"
assert_eq "verdict: stars are skipped" "3 48.0 8.8.8.8 isp" \
    "$(printf '1 192.168.1.1 2.0\n2 - -\n3 8.8.8.8 50.0\n' | trace_slowest_hop)"
assert_eq "verdict: CGNAT is ISP" "2 28.0 100.64.0.1 isp" \
    "$(printf '1 192.168.1.1 2.0\n2 100.64.0.1 30.0\n3 8.8.8.8 31.0\n' | trace_slowest_hop)"
assert_eq "verdict: nothing answered" "" "$(printf '1 - -\n2 - -\n' | trace_slowest_hop)"
assert_eq "verdict text: your network" \
    "Slowdown starts at hop 1 (90.0 ms jump) — inside your network" "$(trace_verdict_text 1 90.0 local)"
assert_eq "verdict text: ISP" \
    "Slowdown starts at hop 5 (167.1 ms jump) — at your ISP" "$(trace_verdict_text 5 167.1 isp)"
assert_eq "verdict text: further out" \
    "Slowdown starts at hop 6 (81.0 ms jump) — further out" "$(trace_verdict_text 6 81.0 far)"
assert_true "verdict text: small jump is no slowdown" '[[ "$(trace_verdict_text 3 4.0 far)" == No\ clear\ slowdown* ]]'
assert_true "trace host: accepts hostname"  'trace_valid_host "example.com"'
assert_true "trace host: accepts IPv4"      'trace_valid_host "8.8.8.8"'
assert_true "trace host: rejects option"    '! trace_valid_host "-g"'
assert_true "trace host: rejects shell junk" '! trace_valid_host "a;rm -rf /"'

# ---- OUI lookup -------------------------------------------------------------
assert_eq "oui: Apple (colon, lower)"   "Apple"      "$(oui_lookup 3c:22:fb:11:22:33)"
assert_eq "oui: Apple (dash, upper)"    "Apple"      "$(oui_lookup 3C-22-FB-AA-BB-CC)"
assert_eq "oui: Raspberry Pi"           "Raspberry Pi" "$(oui_lookup b8:27:eb:00:00:01)"
assert_eq "oui: Espressif"              "Espressif"  "$(oui_lookup 24:0a:c4:00:00:01)"
assert_eq "oui: TP-Link"                "TP-Link"    "$(oui_lookup 50:c7:bf:00:00:01)"
assert_eq "oui: unknown vendor"         "Unknown"    "$(oui_lookup 00:11:22:33:44:55)"
assert_eq "oui: random (local-admin) MAC" "Random MAC" "$(oui_lookup d2:5e:99:01:02:03)"
assert_eq "oui: garbage input"          "Unknown"    "$(oui_lookup xyz)"

# ---- MAC hash angle / blip radius -------------------------------------------
a1=$(mac_angle 3c:22:fb:11:22:33); a2=$(mac_angle 3c:22:fb:11:22:33); a3=$(mac_angle 3C-22-FB-11-22-33)
assert_eq "angle: stable for same MAC"         "$a1" "$a2"
assert_eq "angle: separator/case independent"  "$a1" "$a3"
assert_true "angle: in range 0..359" '((a1 >= 0 && a1 <= 359))'
ok=1; for m in 00:00:00:00:00:00 ff:ff:ff:ff:ff:ff 3c:22:fb:11:22:33 b8:27:eb:de:ad:01 d2:5e:99:01:02:03 08:00:27:ab:cd:ef; do
    a=$(mac_angle "$m"); ((a >= 0 && a <= 359)) || ok=0; done
assert_eq "angle: all sample MACs in 0..359" "1" "$ok"
assert_true "angle: different MACs differ" '[[ "$(mac_angle aa:bb:cc:00:00:01)" != "$(mac_angle aa:bb:cc:00:00:02)" ]]'
assert_eq "radius: gateway near centre" "12" "$(blip_radius_pct 192.168.1.1 192.168.1.1)"
assert_eq "radius: .1 (not gateway)"    "25" "$(blip_radius_pct 192.168.1.1 192.168.1.254)"
assert_eq "radius: .254 at the edge"    "95" "$(blip_radius_pct 192.168.1.254)"
assert_true "radius: grows with last octet" '(( $(blip_radius_pct 10.0.0.20) < $(blip_radius_pct 10.0.0.200) ))'

# ---- polar → terminal cell stays inside the box ------------------------------
assert_eq "polar: 0° (up) full radius"     "3 30"  "$(polar_to_cell 0 100 13 30 10 20)"
assert_eq "polar: 90° (right) full radius" "13 50" "$(polar_to_cell 90 100 13 30 10 20)"
assert_eq "polar: 180° (down)"             "23 30" "$(polar_to_cell 180 100 13 30 10 20)"
assert_eq "polar: 270° (left)"             "13 10" "$(polar_to_cell 270 100 13 30 10 20)"
assert_eq "polar: centre"                  "13 30" "$(polar_to_cell 123 0 13 30 10 20)"
inside=1
for a in $(seq 0 15 359); do
    for r in 12 60 100; do
        read -r row col <<<"$(polar_to_cell "$a" "$r" 13 30 10 20)"
        ((row >= 3 && row <= 23 && col >= 10 && col <= 50)) || inside=0
    done
done
assert_eq "polar: 72 sample points inside the box" "1" "$inside"
RADAR_STEPS=72
beam_ok=1; beam_lines=0
while read -r idx rest; do
    ((beam_lines++)); set -- $rest
    while (($#)); do (($1 >= 3 && $1 <= 23 && $2 >= 10 && $2 <= 50)) || beam_ok=0; shift 2; done
done < <(radar_beam_table 13 30 10 20)
assert_eq "beam table: one line per step"    "72" "$beam_lines"
assert_eq "beam table: all cells inside box" "1"  "$beam_ok"
ring_ok=1
while read -r row col; do
    ((row >= 3 && row <= 23 && col >= 10 && col <= 50)) || ring_ok=0
done < <(radar_ring_cells 13 30 10 20)
assert_eq "ring cells: all inside box" "1" "$ring_ok"

# ---- weather ------------------------------------------------------------------
assert_eq "weather: 100 → Clear"         "Clear"         "$(weather_label 100)"
assert_eq "weather: 85 → Clear"          "Clear"         "$(weather_label 85)"
assert_eq "weather: 84 → Partly cloudy"  "Partly cloudy" "$(weather_label 84)"
assert_eq "weather: 70 → Partly cloudy"  "Partly cloudy" "$(weather_label 70)"
assert_eq "weather: 69 → Cloudy"         "Cloudy"        "$(weather_label 69)"
assert_eq "weather: 55 → Cloudy"         "Cloudy"        "$(weather_label 55)"
assert_eq "weather: 54 → Rain"           "Rain"          "$(weather_label 54)"
assert_eq "weather: 40 → Rain"           "Rain"          "$(weather_label 40)"
assert_eq "weather: 39 → Storm"          "Storm"         "$(weather_label 39)"
assert_eq "weather: 0 → Storm"           "Storm"         "$(weather_label 0)"
assert_eq "weather: offline → Storm"     "Storm"         "$(weather_label offline)"
assert_eq "weather: empty → Storm"       "Storm"         "$(weather_label "")"
assert_eq "weather: decimal score"       "Clear"         "$(weather_label 91.6)"
assert_eq "weather: glyph clear"         "☀" "$(weather_glyph 92)"
assert_eq "weather: glyph storm"         "⛈" "$(weather_glyph 10)"
assert_eq "weather: icon is 5 art lines + label" "6" "$(weather_icon 92 | wc -l | tr -d ' ')"
assert_eq "weather: icon label line"     "☀ Clear" "$(weather_icon 92 | tail -n 1)"
assert_eq "weather: icon label (rain)"   "🌧 Rain"  "$(weather_icon 45 | tail -n 1)"
assert_eq "weather: compact line"        "☀ Clear 92"       "$(weather_line 92)"
assert_eq "weather: compact line (mid)"  "⛅ Partly cloudy 72" "$(weather_line 72)"
assert_eq "weather: compact line (offline)" "⛈ Storm"       "$(weather_line offline)"
assert_eq "trend: improving"   "improving" "$(weather_trend 50 52 70 80)"
assert_eq "trend: worse"       "worse"     "$(weather_trend 90 90 60 60)"
assert_eq "trend: stable"      "stable"    "$(weather_trend 80 82 81 80)"
assert_eq "trend: odd count ignores middle" "improving" "$(weather_trend 40 40 99 80 80)"
assert_eq "trend: too few samples" "unknown" "$(weather_trend 80 90)"
assert_eq "trend: no samples"  "unknown"    "$(weather_trend)"
assert_true "trend text: worse wording" '[[ "$(weather_trend_text worse)" == Getting\ worse* ]]'
unset out a1 a2 a3 a ok m inside beam_ok beam_lines ring_ok row col idx rest
