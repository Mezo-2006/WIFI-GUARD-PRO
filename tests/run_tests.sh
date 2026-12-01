#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — test runner (Member 5)
#  Runs every tests/test_*.sh file. Tests use fixtures, so they pass offline.
#  Usage:  bash tests/run_tests.sh
# =============================================================================
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export WGP_STATE_DIR; WGP_STATE_DIR="$(mktemp -d)"
export NO_COLOR=1
export FIX="$TESTS_DIR/fixtures"

PASS=0; FAIL=0

assert_eq() {   # assert_eq "description" expected actual
    if [[ "$2" == "$3" ]]; then
        PASS=$((PASS + 1)); printf '  \e[32m✔\e[0m %s\n' "$1"
    else
        FAIL=$((FAIL + 1)); printf '  \e[31m✘ %s\e[0m\n      expected: [%s]\n      actual:   [%s]\n' "$1" "$2" "$3"
    fi
}
assert_true() { if eval "$2"; then assert_eq "$1" ok ok; else assert_eq "$1" true false; fi; }

for t in "$TESTS_DIR"/test_*.sh; do
    printf '\n\e[1m▶ %s\e[0m\n' "$(basename "$t")"
    # shellcheck source=/dev/null
    source "$t"
done

rm -rf "$WGP_STATE_DIR"
printf '\n\e[1mResult: \e[32m%d passed\e[0m, \e[%sm%d failed\e[0m\n' "$PASS" "$([[ $FAIL -gt 0 ]] && echo 31 || echo 32)" "$FAIL"
[[ $FAIL -eq 0 ]]
