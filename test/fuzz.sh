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
elif [ -x "$root/shtar-core" ]; then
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

# The development wrapper compiles the system its first time out, and a compile
# note (#<CL-SOURCE-FILE ...>) only imitates the shape of a crash. That is the
# build, not an answer, so it is spent here before anything is measured.
"$shtar" --version >/dev/null 2>&1

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

crash_in() {
    grep -qE 'Unhandled |Backtrace for|invoke-debugger|#<|Control stack guard page|not of type|invalid number of arguments|malformed property list|<error:|caught ERROR' "$1"
}

crash_lines() {
    grep -nE 'Unhandled |Backtrace for|invoke-debugger|#<|Control stack guard page|not of type|invalid number of arguments|malformed property list|<error:|caught ERROR' "$1" | head -8
}

assert_clean() { # assert_clean LABEL -- judges the last run: $code and $tmp/out
    label=$1
    case $code in
        0|1|2|3|130) ;;
        *) bad "$label (exit $code, not a documented code)"; return ;;
    esac
    if crash_in "$tmp/out"; then
        bad "$label (crash or backtrace in the output)"; crash_lines "$tmp/out"; return
    fi
    ok "$label"
}

check_run() { # check_run LABEL FILE
    label=$1; file=$2
    "$shtar" check --dir "$cfg" --config "$file" > "$tmp/out" 2>&1
    code=$?
    assert_clean "$label"
}

check_record() { # check_record LABEL FILE content of $HOME/.local/state/shtar/record.sexp
    label=$1; file=$2
    head -c "$3" "$file" > "$HOME/.local/state/shtar/record.sexp"
    "$shtar" check --dir "$cfg" > "$tmp/out" 2>&1
    code=$?
    assert_clean "$label"
}

iterations=${FUZZ_ITERATIONS:-24}
valid=$tmp/valid.lisp
printf '(dir "~/fuzz")\n(pipe "x")\n' > "$valid"
valid_size=$(wc -c < "$valid" | tr -d ' ')

# 1. truncations of a valid config, at every byte offset
cut=0
while [ "$cut" -le "$valid_size" ]; do
    head -c "$cut" "$valid" > "$tmp/trunc.lisp"
    check_run "truncated config at byte $cut" "$tmp/trunc.lisp"
    cut=$((cut + 1))
done

# 1b. every truncation of a sample holding what a cut can stop inside: a string,
# a block comment, a line comment, a quoted argument, an absent form.
sample=$tmp/sample.lisp
printf '(dir "~/fuzz")\n#| a block comment |#\n; a line comment\n(pipe "x;y")\n(absent (pipe "z"))\n' > "$sample"
sample_size=$(wc -c < "$sample" | tr -d ' ')
cut=0
while [ "$cut" -le "$sample_size" ]; do
    head -c "$cut" "$sample" > "$tmp/trunc.lisp"
    check_run "truncated sample at byte $cut" "$tmp/trunc.lisp"
    cut=$((cut + 1))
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
    assert_clean "garbage record seed $((2000 + i))"
    i=$((i + 1))
done

# 3b. every truncation of a record that is known to be valid
record=$tmp/record.valid
printf '(:config "%s/config.lisp" :entries (\n  (:backend "dir" :args ("~/record") :lock nil)))\n' "$cfg" > "$record"
record_size=$(wc -c < "$record" | tr -d ' ')
cut=0
while [ "$cut" -le "$record_size" ]; do
    check_record "truncated record at byte $cut" "$record" "$cut"
    cut=$((cut + 1))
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
