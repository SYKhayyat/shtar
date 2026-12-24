#!/bin/sh
# usage.sh -- what every verb takes, checked as a table.
#
# The parser's answers are a contract too: an extra word, a flag that belongs
# to another verb, a missing value. Each row says the exit code it must give.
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
unset XDG_CONFIG_HOME XDG_STATE_HOME
export XDG_CACHE_HOME=$tmp/cache
export HOME=$tmp/home
mkdir -p "$HOME" "$tmp/cfg/backends"
printf '(pipe "one")\n' > "$tmp/cfg/config.lisp"
cp "$root/backends/pipe.lisp" "$root/backends/pipe.sh" "$tmp/cfg/backends/"

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

row() { # row EXPECTED_EXIT LABEL ARGS...
    want=$1; label=$2; shift 2
    "$shtar" "$@" > "$tmp/out" 2>&1 < /dev/null
    code=$?
    if [ "$code" = "$want" ]; then
        ok "$label"
    else
        bad "$label (exit $code, wanted $want)"
        sed -n '1,3p' "$tmp/out"
    fi
}

# Bad words and foreign flags: refused, never ignored.
row 2 "check refuses an extra word" check --dir "$tmp/cfg" extra
row 2 "sync refuses --all" sync --dir "$tmp/cfg" --all
row 2 "check refuses --prune" check --dir "$tmp/cfg" --prune
row 2 "doctor refuses --gone" doctor --dir "$tmp/cfg" --gone
row 2 "commands refuses two patterns" commands one two --dir "$tmp/cfg"
row 2 "describe refuses two names" describe check sync
row 2 "describe needs a name" describe
row 2 "adopt needs a backend" adopt
row 2 "adopt refuses two backends" adopt apt brew
row 2 "emit refuses two formats" emit sh sexp --dir "$tmp/cfg"
row 2 "init refuses two dirs" init one two
row 2 "repl refuses a word" repl extra
row 2 "backends refuses a word" backends extra
row 2 "completion refuses two shells" completion bash zsh
row 2 "completion refuses an unknown shell" completion fish
row 2 "help refuses two names" help check sync
row 2 "help refuses an unknown verb" help frobnicate
row 2 "version refuses a word" version extra
row 2 "--version refuses a word" --version extra
row 2 "forget --gone with a backend" forget --gone apt
row 2 "forget --config with a backend" forget --config "$tmp/x.lisp" apt
row 2 "forget with nothing to forget" forget
row 2 "unknown option" check --nope --dir "$tmp/cfg"
row 2 "option written --x=y" check "--dir=$tmp/cfg"
row 2 "single-dash letter is not a verb" -h
row 2 "--config without a value" check --dir "$tmp/cfg" --config
row 2 "--dir without a value" check --dir
row 2 "--backend-dir without a value" check --backend-dir
row 2 "--lib-dir without a value" check --lib-dir
row 2 "--record without a value" check --record

# The good shapes still work.
row 1 "check on a clean config" check --dir "$tmp/cfg"
row 1 "check with no verb reads default config" check --dir "$tmp/cfg"
row 0 "sync with --prune" sync --dir "$tmp/cfg" --prune --backend-dir "$tmp/cfg/backends"
row 0 "emit with a format" emit sexp --dir "$tmp/cfg"
row 0 "emit with the default format" emit --dir "$tmp/cfg"
row 0 "commands with a pattern" commands sync --dir "$tmp/cfg"
row 0 "commands --all" commands --all --dir "$tmp/cfg"
row 0 "describe a verb" describe check
row 0 "describe a backend" describe pipe --dir "$tmp/cfg"
row 0 "help with no name" help
row 0 "help one verb" help check
row 0 "completion bash" completion bash
row 0 "completion zsh" completion zsh
row 0 "version" version
row 0 "--version" --version
row 0 "--help" --help
row 0 "backends" backends --dir "$tmp/cfg"
row 0 "doctor" doctor --dir "$tmp/cfg"
row 0 "forget --gone with no dead section" forget --gone --dir "$tmp/cfg"
row 0 "init into a new directory" init "$tmp/newcfg"
row 2 "init refuses to overwrite" init "$tmp/newcfg"
row 0 "repl exits 0 at end of input" repl --dir "$tmp/cfg"
row 2 "unknown word with a config" frobnicate --dir "$tmp/cfg"
row 2 "unknown word with no config" frobnicate --dir "$tmp/empty"

# The summary adds up when something is skipped.
printf '(pipe "one")\n' > "$tmp/cfg/config.lisp"
cat > "$tmp/cfg/backends/shy.lisp" <<'LISP'
(defbackend shy :check "false" :apply "true" :when (lambda (s) (declare (ignore s)) nil))
LISP
printf '(shy "x")\n(pipe "one")\n' > "$tmp/cfg/skip.lisp"
"$shtar" check --dir "$tmp/cfg" --config "$tmp/cfg/skip.lisp" > "$tmp/out" 2>&1
if grep -qE '^2 statements: .*1 skipped$' "$tmp/out"; then
    ok "the summary counts skipped statements"
else
    bad "the summary counts skipped statements"
    cat "$tmp/out"
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
