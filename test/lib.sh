# shellcheck shell=sh
# lib.sh -- the assertions, so a section reads as what it checks.
#
# Sets $SHTAR to the binary under test (exported by run.sh), counts in PASS/FAIL,
# and never calls exit: the suite must report every failure, not the first one.

PASS=0
FAIL=0

# No test may reach the host's package managers, whatever flags it passes.
. "$root/test/hermetic.sh"

ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

# run VERB... -> sets $out (both streams) and $code
run() {
    out=$("$SHTAR" "$@" 2>&1)
    code=$?
}

expect_code() {   # label expected-exit
    if [ "$code" = "$2" ]; then ok "$1"; else bad "$1 (exit $code, wanted $2)"; printf '%s\n' "$out" | head -5; fi
}

expect_in() {     # label needle
    if printf '%s' "$out" | grep -qF -- "$2"; then ok "$1"; else bad "$1 (no '$2')"; printf '%s\n' "$out" | head -5; fi
}

expect_not_in() {
    if printf '%s' "$out" | grep -qF -- "$2"; then bad "$1 (found '$2')"; else ok "$1"; fi
}

expect_file()     { if [ -e "$2" ]; then ok "$1"; else bad "$1 ($2 missing)"; fi }
expect_no_file()  { if [ -e "$2" ]; then bad "$1 ($2 still there)"; else ok "$1"; fi }

expect_file_in() {   # label file needle
    if grep -qF -- "$3" "$2" 2>/dev/null; then ok "$1"; else bad "$1 ($3 not in $2)"; cat "$2" 2>/dev/null; fi
}

expect_lines() {     # label file count
    n=$(wc -l < "$2" 2>/dev/null || echo 0)
    if [ "$n" -eq "$3" ]; then ok "$1"; else bad "$1 ($n lines in $2, wanted $3)"; cat "$2" 2>/dev/null; fi
}

# wait_for FILE [tenths] -- 0 when FILE appears, 1 when it does not.
# A bounded poll, not a sleep: a test that waits for the thing it needs cannot
# flake because a machine was busy.
wait_for() {
    n=0
    while [ ! -e "$1" ] && [ "$n" -lt "${2:-100}" ]; do sleep 0.05; n=$((n + 1)); done
    [ -e "$1" ]
}

expect_faster_than() {  # label milliseconds-not-exceeded actual-ms limit-ms
    if [ "$2" -lt "$3" ]; then ok "$1 (${2}ms)"; else bad "$1 (${2}ms, wanted under ${3}ms)"; fi
}

summary() {
    hermetic_check || FAIL=$((FAIL + 1))
    printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
    [ "$FAIL" -eq 0 ]
}
