#!/bin/sh
# fuzz.sh -- fixed-seed garbage through the reader and the record reader.
#
# The corpus is generated, not remembered: deterministic seeds, a fixed lette
# alphabet, and truncations of a config that is known to be valid. What is
# asserted is only the contract every run must keep: a documented exit code,
# and no interpreter backtrace in the output.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# The host's package managers are off limits, whatever flags a test passes.
. "$root/test/hermetic.sh"
mkdir -p "$tmp/bin"
if [ -n "${SHTAR:-}" ]; then
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$SHTAR" > "$tmp/bin/shtar"
elif false && [ -x "$root/shtar-core" ]; then
    export SHTAR_SHIPPED=$root
    printf '#!/bin/sh\nexec "%s" --end-runtime-options "$@"\n' "$root/shtar-core" > "$tmp/bin/shtar"
else
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$root/shtar" > "$tmp/bin/shtar"
fi
chmod 755 "$tmp/bin/shtar"
shtar=$tmp/bin/shtar
cfg=$tmp/cfg
mkdir -p "$cfg"
unset XDG_CONFIG_HOME XDG_STATE_HOME
export XDG_CACHE_HOME=$tmp/cache
export HOME=$tmp/home
mkdir -p "$HOME"

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

crash_in() {
    grep -qE 'Unhandled |Backtrace for|invoke-debugger|#<|Control stack guard page|not of type|invalid number of arguments|malformed property list|<error:|caught ERROR' "$1"
}

crash_lines() {
    grep -nE 'Unhandled |Backtrace for|invoke-debugger|#<|Control stack guard page|not of type|invalid number of arguments|malformed property list|<error:|caught ERROR' "$1" | head -8
    printf 'total lines: %s\n' "$(wc -l < "$1")"
    tail -5 "$1"
}

check_run() { # check_run LABEL FILE
    label=$1; file=$2
    "$shtar" check --dir "$cfg" --config "$file" > "$tmp/out" 2>&1
    code=$?
    case $code in
        0|1|2|3|130) ;;
        *) bad "$label (exit $code, not a documented code)"; return ;;
    esac
    if crash_in "$tmp/out"; then
        bad "$label (crash or backtrace in the output)"; crash_lines "$tmp/out"; return
    fi
    ok "$label"
}

iterations=${FUZZ_ITERATIONS:-24}
valid=$tmp/valid.lisp
printf '(dir "~/fuzz")\n(pipe "x")\n' > "$valid"
valid_size=$(wc -c < "$valid" | tr -d ' ')

# 1. truncations of a valid config, at fixed offsets
i=0
while [ "$i" -lt "$iterations" ]; do
    cut=$(( (i * 7 + 3) % (valid_size + 1) ))
    head -c "$cut" "$valid" > "$tmp/trunc.lisp"
    check_run "truncated config at byte $cut" "$tmp/trunc.lisp"
    i=$((i + 1))
done

# 2. deterministic garbage from the reader's own alphabet
i=0
while [ "$i" -lt "$iterations" ]; do
    awk -v seed="$((1000 + i))" -v n="$((20 + i * 13))" 'BEGIN {
        srand(seed)
        alpha = "()\"'\''\\;#$| \n\tabcdefxyz019{}[].,"
        s = ""
        for (j = 0; j < n; j++) s = s substr(alpha, int(rand() * length(alpha)) + 1, 1)
        print s
    }' > "$tmp/garbage.lisp"
    check_run "garbage config seed $((1000 + i))" "$tmp/garbage.lisp"
    i=$((i + 1))
done

# 3. the same garbage as a record, beside a valid config
printf '(dir "~/record-fuzz")\n' > "$cfg/config.lisp"
mkdir -p "$HOME/.local/state/shtar"
i=0
while [ "$i" -lt 12 ]; do
    awk -v seed="$((2000 + i))" -v n="$((10 + i * 11))" 'BEGIN {
        srand(seed)
        alpha = "()\"'\''\\;#.abcxyz012: "
        s = ""
        for (j = 0; j < n; j++) s = s substr(alpha, int(rand() * length(alpha)) + 1, 1)
        print s
    }' > "$HOME/.local/state/shtar/record.sexp"
    "$shtar" check --dir "$cfg" > "$tmp/out" 2>&1
    code=$?
    case $code in
        0|1|2|3|130) ;;
        *) bad "garbage record seed $((2000 + i)) (exit $code, not a documented code)"; i=$((i + 1)); continue ;;
    esac
    if crash_in "$tmp/out"; then
        bad "garbage record seed $((2000 + i)) (crash or backtrace)"; sed -n '1,5p' "$tmp/out"
    else
        ok "garbage record seed $((2000 + i))"
    fi
    i=$((i + 1))
done

# 4. garbage in a backend file
mkdir -p "$cfg/backends"
i=0
while [ "$i" -lt 8 ]; do
    awk -v seed="$((3000 + i))" -v n="$((15 + i * 9))" 'BEGIN {
        srand(seed)
        alpha = "()\"'\''\\;#$abc01: "
        s = ""
        for (j = 0; j < n; j++) s = s substr(alpha, int(rand() * length(alpha)) + 1, 1)
        print s
    }' > "$cfg/backends/junk.lisp"
    check_run "garbage backend seed $((3000 + i))" "$cfg/config.lisp"
    i=$((i + 1))
done
rm -f "$cfg/backends/junk.lisp"

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
