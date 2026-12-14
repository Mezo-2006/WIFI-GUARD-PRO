#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the Command Center's pure helpers (Member 4)
declare -a g=() bt=()   # filled through namerefs by the helpers
source "$TESTS_DIR/../modules/04-interface/command_center.sh"

# --- colors ------------------------------------------------------------------
cc_hsv 0 100 100;   assert_eq "hsv red"     "255 0 0"   "$REPLY"
cc_hsv 120 100 100; assert_eq "hsv green"   "0 255 0"   "$REPLY"
cc_hsv 240 100 100; assert_eq "hsv blue"    "0 0 255"   "$REPLY"
cc_hsv 60 100 100;  assert_eq "hsv yellow"  "255 255 0" "$REPLY"
cc_hsv 400 100 100; assert_eq "hsv wraps hue past 360" "255 169 0" "$REPLY"
cc_rgb256 255 0 0;  assert_eq "rgb→256 red"   "196" "$REPLY"
cc_rgb256 0 0 0;    assert_eq "rgb→256 black" "16"  "$REPLY"

# --- braille graphs ----------------------------------------------------------
assert_eq "braille table: blank"  "⠀" "${CC_BR[0]}"
assert_eq "braille table: full"   "⣿" "${CC_BR[255]}"
cc_graph_area g 1 1 4 up 4 4;   assert_eq "area: full cell"          "⣿" "${g[0]}"
cc_graph_area g 1 1 4 up 1 0;   assert_eq "area: one dot bottom-left" "⡀" "${g[0]}"
cc_graph_area g 1 1 4 down 1 0; assert_eq "area down: dot top-left"  "⠁" "${g[0]}"
cc_graph_area g 1 2 8 up 4 8
assert_eq "area 2 rows: top half"    "⢸" "${g[0]}"
assert_eq "area 2 rows: bottom full" "⣿" "${g[1]}"
cc_graph_area g 2 1 4 up 4
assert_eq "area: short input is right-aligned" "⠀⢸" "${g[0]}"
cc_graph_area g 1 1 100 up 1 0; assert_eq "area: tiny non-zero still shows" "⡀" "${g[0]}"
cc_graph_area g 1 1 0 up 0 0;   assert_eq "area: zero max is safe" "⠀" "${g[0]}"
cc_graph_line g 1 1 0 3;        assert_eq "line: rising edge fills gap" "⡸" "${g[0]}"
cc_graph_line g 1 1 2 2;        assert_eq "line: flat"                  "⠒" "${g[0]}"

# --- big font ----------------------------------------------------------------
cc_bigtext bt "10"
assert_eq "bigtext row 1" "▀█  █▀█" "${bt[0]}"
assert_eq "bigtext row 3" "▀▀▀ ▀▀▀" "${bt[2]}"
cc_bigtext bt "7" 1
assert_eq "bigtext doubled" "▀▀▀▀██" "${bt[0]}"

# --- formatting --------------------------------------------------------------
cc_rate 0;          assert_eq "rate 0"     "0"    "$REPLY"
cc_rate 1250;       assert_eq "rate kbit"  "10K"  "$REPLY"
cc_rate 1250000;    assert_eq "rate mbit"  "10.0M" "$REPLY"
cc_rate 1201000;    assert_eq "rate mbit decimal" "9.6M" "$REPLY"
cc_wrap "one two three four" 9
assert_eq "wrap lines"  "one two|three|four" "$(IFS='|'; echo "${CC_WRAP[*]}")"

# --- catalog & search --------------------------------------------------------
cat_out=$(cc_catalog)
assert_true "catalog has the doctor"        'grep -q "^conn|--doctor|" <<<"$cat_out"'
assert_true "catalog picks up WGP-FEATURE"  'grep -q "^usage|--usage-heatmap|" <<<"$cat_out"'
assert_true "catalog maps 05 to reports"    'grep -q "^reports|--digest|" <<<"$cat_out"'
assert_eq   "catalog has no duplicate flags" "" "$(cut -d'|' -f2 <<<"$cat_out" | sort | uniq -d)"
assert_eq   "every catalog script exists" "" \
    "$(cut -d'|' -f5 <<<"$cat_out" | while read -r s; do [[ -f "$WGP_MODULES/$s" ]] || echo "$s"; done)"
assert_eq "feature category 01" conn  "$(cc_feature_category 01-connectivity)"
assert_eq "feature category 09" labs  "$(cc_feature_category 09-speedlab)"
assert_true  "match: all words, any case" 'cc_match "DNS bench" "DNS benchmark (fastest resolver)"'
assert_true  "match: empty query matches" 'cc_match "" "anything"'
assert_true  "match: missing word fails"  '! cc_match "dns radar" "DNS benchmark"'
assert_true  "script doc reads header"    'cc_script_doc "$WGP_MODULES/04-interface/command_center.sh" | grep -q "control room"'
cc_ell "Bufferbloat test" 8;  assert_eq "ellipsis cuts long text" "Bufferb…" "$REPLY"
cc_ell "short" 8;             assert_eq "ellipsis keeps short text" "short" "$REPLY"
assert_eq "needs: ai tools want jq"        "jq"       "$(cc_tool_needs "--ask")"
assert_eq "needs: args are ignored"        "dig"      "$(cc_tool_needs "--dns-race --foo")"
assert_eq "needs: plain tools need nothing" ""        "$(cc_tool_needs "--info")"
assert_eq "missing: unknown command is reported" "arping" "$(PATH=/nonexistent cc_missing "--ipconflict")"
assert_eq "install hint maps package names" "sudo apt install iputils-arping dnsutils" "$(cc_install_hint "arping dig")"
assert_true "catalog has a needs column" 'cc_catalog | grep -q "^labs|--qr|.*|qrencode$"'
