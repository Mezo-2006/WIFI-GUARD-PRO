#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for the Speed Lab — modules/09-speedlab (pure functions only, offline)
source "$TESTS_DIR/../modules/09-speedlab/bufferbloat.sh"
source "$TESTS_DIR/../modules/09-speedlab/dns_race.sh"

# --- bloat_grade: boundaries are exclusive upper bounds on the latency increase
assert_eq "bloat A+ (+0)"        "A+" "$(bloat_grade 20 20)"
assert_eq "bloat A+ (+4.9)"      "A+" "$(bloat_grade 20 24.9)"
assert_eq "bloat A (+5)"         "A"  "$(bloat_grade 20 25)"
assert_eq "bloat A (+29.9)"      "A"  "$(bloat_grade 20 49.9)"
assert_eq "bloat B (+30)"        "B"  "$(bloat_grade 20 50)"
assert_eq "bloat B (+59.9)"      "B"  "$(bloat_grade 20 79.9)"
assert_eq "bloat C (+60)"        "C"  "$(bloat_grade 20 80)"
assert_eq "bloat C (+199)"       "C"  "$(bloat_grade 20 219)"
assert_eq "bloat D (+200)"       "D"  "$(bloat_grade 20 220)"
assert_eq "bloat D (+399)"       "D"  "$(bloat_grade 20 419)"
assert_eq "bloat F (+400)"       "F"  "$(bloat_grade 20 420)"
assert_eq "bloat loaded<idle"    "A+" "$(bloat_grade 30 25)"
assert_eq "bloat unknown input"  "?"  "$(bloat_grade - 50)"
assert_eq "bloat delta"          "180" "$(bloat_delta 14 194)"

# --- use_verdict: fast clean line (200 Mbps, 12 ms, 1 ms jitter, 0% loss)
fast="$(use_verdict 200 12 1 0)"
assert_eq "verdict fast: 6 rows"     "6" "$(printf '%s\n' "$fast" | wc -l | tr -d ' ')"
assert_eq "verdict fast: all OK"     "6" "$(printf '%s\n' "$fast" | grep -c '|OK|')"
assert_eq "verdict fast: first row"  "Web browsing|OK|200.0 Mbps is plenty" "$(printf '%s\n' "$fast" | head -n1)"
# --- slow lossy line (0.8 Mbps, 210 ms, 60 ms jitter, 8% loss)
slow="$(use_verdict 0.8 210 60 8)"
assert_eq "verdict slow: browsing MAYBE" "MAYBE" "$(printf '%s\n' "$slow" | grep '^Web browsing' | cut -d'|' -f2)"
assert_eq "verdict slow: calls NO"       "NO"    "$(printf '%s\n' "$slow" | grep '^Video calls' | cut -d'|' -f2)"
assert_eq "verdict slow: gaming NO"      "NO"    "$(printf '%s\n' "$slow" | grep '^Online gaming' | cut -d'|' -f2)"
assert_eq "verdict slow: HD NO"          "NO"    "$(printf '%s\n' "$slow" | grep '^HD streaming' | cut -d'|' -f2)"
assert_eq "verdict slow: 4K NO"          "NO"    "$(printf '%s\n' "$slow" | grep '^4K streaming' | cut -d'|' -f2)"
assert_eq "verdict slow: downloads NO"   "NO"    "$(printf '%s\n' "$slow" | grep '^Large downloads' | cut -d'|' -f2)"
assert_eq "verdict gaming MAYBE at 100 ms" "MAYBE" "$(use_verdict 50 100 5 0 | grep '^Online gaming' | cut -d'|' -f2)"
assert_eq "verdict calls MAYBE (jitter 40)" "MAYBE" "$(use_verdict 50 40 40 0 | grep '^Video calls' | cut -d'|' -f2)"
assert_eq "verdict 4K at 25 Mbps"        "OK"    "$(use_verdict 25 10 1 0 | grep '^4K streaming' | cut -d'|' -f2)"

# --- parse_dig_time
assert_eq "dig time: ok"        "12" "$(parse_dig_time < "$FIX/speedlab_dig_ok.txt")"
assert_eq "dig time: timeout"   ""   "$(parse_dig_time < "$FIX/speedlab_dig_timeout.txt")"
assert_eq "dig time: empty"     ""   "$(parse_dig_time < /dev/null)"
assert_eq "dig time: SERVFAIL"  ""   "$(sed 's/NOERROR/SERVFAIL/' "$FIX/speedlab_dig_ok.txt" | parse_dig_time)"

# --- median
assert_eq "median odd"    "20"  "$(printf '30\n10\n20\n' | median)"
assert_eq "median even"   "25"  "$(printf '10\n20\n30\n40\n' | median)"
assert_eq "median .5"     "15.5" "$(printf '10\n21\n' | median)"
assert_eq "median empty"  ""    "$(printf '' | median)"
assert_eq "median ignores '-'" "20" "$(printf -- '-\n10\n30\n-\n20\n' | median)"

# --- dns_rank: clean servers by median, then servers with failures, all-failed last
ranked="$(printf 'a 40 0\nb - 6\nc 12 0\nd 8 2\ne 25 0\n' | dns_rank | cut -d' ' -f1 | tr '\n' ' ')"
assert_eq "dns_rank ordering" "c e a d b " "$ranked"
assert_eq "dns_rank keeps columns" "c 12 0" "$(printf 'a 40 0\nc 12 0\n' | dns_rank | head -n1)"
