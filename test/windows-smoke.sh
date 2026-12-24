#!/bin/sh
# windows-smoke.sh -- the runtime on Windows, not just the build.
#
# The Windows job builds shtar-core and asks its version; this runs the verbs:
# a config, sync/check, the record, deletion as removal, emit sh, init, and the
# error contract. Git Bash supplies the POSIX sh the backends are written in,
# and cygpath -m gives shtar a C:/ path it and the shell agree on.
set -u
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# The host's package managers are off limits, whatever flags a test passes.
. "$root/test/hermetic.sh"
win_tmp=$(cygpath -m "$tmp" 2>/dev/null || echo "$tmp")
export HOME="$win_tmp/home"
unset XDG_CONFIG_HOME XDG_STATE_HOME
mkdir -p "$HOME" "$win_tmp/cfg/backends"
cfg=$win_tmp/cfg
shtar() { "$root/shtar-core" --end-runtime-options "$@"; }

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

run() { # run LABEL WANT_CODE ARGS...
    label=$1; want=$2; shift 2
    out=$(shtar "$@" 2>&1)
    code=$?
    if [ "$code" = "$want" ]; then ok "$label"; else
        bad "$label (exit $code, wanted $want)"; printf '%s\n' "$out" | head -4
    fi
}

version=$(shtar version 2>/dev/null)
if [ "$version" = "shtar 0.3.0" ]; then ok "version on Windows"; else bad "version on Windows (got '$version')"; fi

cat > "$cfg/backends/mark.lisp" <<'LISP'
(defbackend mark
  :check  "test -f \"$HOME/marks/\"{1}"
  :apply  "mkdir -p \"$HOME/marks\" && : > \"$HOME/marks/\"{1}"
  :revert "rm -f \"$HOME/marks/\"{1}")
LISP
cat > "$cfg/config.lisp" <<'LISP'
(mark "one")
(mark "two")
(absent (mark "three"))
LISP
run "check on a clean machine exits 1" 1 check --dir "$cfg"
run "sync converges" 0 sync --dir "$cfg"
run "check is satisfied" 0 check --dir "$cfg"
if [ -f "$HOME/marks/one" ] && [ -f "$HOME/marks/two" ] && [ ! -e "$HOME/marks/three" ]; then
    ok "the backends ran through Windows sh"
else
    bad "the backends ran through Windows sh"; ls -la "$HOME/marks" 2>&1 | head -4
fi
if grep -q '"mark"' "$HOME/.local/state/shtar/record.sexp" 2>/dev/null; then
    ok "the record was written where HOME says"
else
    bad "the record was written where HOME says"; ls -la "$HOME/.local/state/shtar" 2>&1 | head -4
fi
printf '(mark "one")\n(absent (mark "three"))\n' > "$cfg/config.lisp"
run "deleting a line removes its thing" 0 sync --dir "$cfg"
if [ ! -e "$HOME/marks/two" ] && [ -f "$HOME/marks/one" ]; then
    ok "the orphan was removed and the declared one kept"
else
    bad "the orphan was removed and the declared one kept"
fi
run "a second sync is satisfied" 0 check --dir "$cfg"
if shtar emit sh --dir "$cfg" > "$tmp/run.sh" 2>/dev/null && sh -n "$tmp/run.sh" && head -1 "$tmp/run.sh" | grep -q '^#!/bin/sh'; then
    ok "emit sh writes a valid script"
else
    bad "emit sh writes a valid script"
fi
run "emit sexp exits 0" 0 emit sexp --dir "$cfg"
cp "$cfg/config.lisp" "$win_tmp/run.lisp"
run "a config path containing run.lisp is read" 0 check --dir "$cfg" --config "$win_tmp/run.lisp"
run "init writes a working config" 0 init "$win_tmp/initcfg"
run "init sync" 0 sync --dir "$win_tmp/initcfg"
run "init check" 0 check --dir "$win_tmp/initcfg"
run "commands" 0 commands --dir "$cfg"
run "describe" 0 describe check
run "doctor" 0 doctor --dir "$cfg"
run "an extra word is refused" 2 check --dir "$cfg" extra
run "an unknown option is refused" 2 check --dir "$cfg" --nope

if sh "$root/test/backends.sh" > "$tmp/backends.log" 2>&1; then
    ok "the stub backend tests pass"
else
    bad "the stub backend tests pass"; tail -20 "$tmp/backends.log"
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
