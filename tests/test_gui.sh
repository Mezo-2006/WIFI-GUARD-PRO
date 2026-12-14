#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh
# Tests for the graphical interface helpers (Member 4)
GUI_SRV="$TESTS_DIR/../modules/11-gui"

if command -v python3 >/dev/null; then
    py() { python3 -c "import sys; sys.path.insert(0, '$GUI_SRV'); import server; $1"; }
    assert_true "gui: server.py compiles" 'python3 -m py_compile "$GUI_SRV/server.py"'
    # The web score must match the shell formula, for several situations
    for t in "20 0 0" "44.8 0 2.3" "120 5 30" "300 20 50" "9 0 0"; do
        read -r l p j <<<"$t"
        sh_val=$(source "$TESTS_DIR/../modules/01-connectivity/connectivity.sh"; quality_score "$l" "$p" "$j")
        assert_eq "gui: score matches shell for lat=$l loss=$p jitter=$j" "$sh_val" "$(py "print(server.quality_score($l, $p, $j))")"
    done
    assert_eq "gui: no reply scores 0"     "0"  "$(py "print(server.quality_score(None, 0, 0))")"
    assert_eq "gui: grade A+"              "A+" "$(py "print(server.grade(97))")"
    assert_eq "gui: grade F"               "F"  "$(py "print(server.grade(10))")"
    assert_eq "gui: ANSI codes stripped"   "ok done" "$(py "print(server.strip('\x1b[32mok\x1b[0m\rok done'))")"
    assert_eq "gui: refuses host with shell characters" "None" \
        "$(py "print(server.start_job({'args': '--trace', 'title': 't', 'param': 'host'}, 'a; rm -rf /')[0])")"
else
    echo "  (python3 not installed: GUI server tests skipped)"
fi
gui_cat=$(bash "$GUI_SRV/catalog.sh" 2>/dev/null)
assert_true "gui: catalog lists the tools"       '(( $(wc -l <<<"$gui_cat") > 40 ))'
assert_true "gui: catalog rows have 6 fields"    '! awk -F"|" "NF != 6" <<<"$gui_cat" | grep -q .'
assert_true "gui: wifiguard.sh knows --gui"      'grep -q -- "--gui|-g)" "$TESTS_DIR/../wifiguard.sh"'
