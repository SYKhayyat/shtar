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

wrapper_home=$win_tmp/wrapper-home
mkdir -p "$wrapper_home"
out=$(cd "$root" && unset SHTAR_SHIPPED && HOME="$wrapper_home" "$root/shtar" backends 2>&1); code=$?
if [ "$code" = 0 ] && printf '%s\n' "$out" | grep -qx "dir"; then
    ok "the dev wrapper finds the checkout's shipped backends on Windows"
else
    bad "the dev wrapper finds the checkout's shipped backends on Windows (exit $code)"
    printf '%s\n' "$out" | head -4
fi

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
    bad "the stub backend tests pass"; grep -A6 '^FAIL' "$tmp/backends.log"; tail -5 "$tmp/backends.log"
fi
# Same promises on Windows: reader depth, config errors, edit validation, managers, guard.
awk 'BEGIN{s="";for(i=0;i<20000;i++)s=s "(";for(i=0;i<20000;i++)s=s ")";print "#;x " s}' > "$win_tmp/discard.lisp"
run "a deeply nested discarded form is a config error" 2 check --dir "$cfg" --config "$win_tmp/discard.lisp" --backend-dir "$cfg/backends"
awk 'BEGIN{s="";for(i=0;i<2000;i++)s=s "#;";print s "x"}' > "$win_tmp/discards.lisp"
run "a chain of reader discards is a config error" 2 check --dir "$cfg" --config "$win_tmp/discards.lisp" --backend-dir "$cfg/backends"
printf '(sb-ext:with-timeout 0.01 (loop))\n' > "$win_tmp/timeout-form.lisp"
run "a timed-out config form is a config error" 2 check --dir "$cfg" --config "$win_tmp/timeout-form.lisp" --backend-dir "$cfg/backends"

mcfg=$win_tmp/mcfg
mkdir -p "$mcfg/backends" "$mcfg/lib"
cp "$root/lib/managers.lisp" "$mcfg/lib/"
cp "$root/lib/guard.lisp" "$mcfg/lib/"
cp "$cfg/backends/mark.lisp" "$mcfg/backends/"
cp "$root/backends/dir.lisp" "$mcfg/backends/"
cat > "$mcfg/config.lisp" <<'LISP'
(include "managers")
(setf *managers* '((nosuchmanager "no-such-program-xyz") (mark "test")))
(pkg "omega" :nosuchmanager "renamed")
LISP
out=$(shtar sync --dir "$mcfg" --backend-dir "$mcfg/backends" --lib-dir "$mcfg/lib" 2>&1); code=$?
if [ "$code" = 0 ] && [ -f "$HOME/marks/omega" ]; then ok "a rename under a missing manager uses the manager that is here"; else bad "a rename under a missing manager uses the manager that is here"; printf '%s\n' "$out" | head -4; fi

printf '(include "edit")\n' > "$mcfg/config.lisp"
cp "$root/lib/edit.lisp" "$mcfg/lib/"
cp "$mcfg/config.lisp" "$win_tmp/edit-before.lisp"
out=$(shtar add notabackend x --dir "$mcfg" --backend-dir "$mcfg/backends" --lib-dir "$mcfg/lib" 2>&1); code=$?
if [ "$code" = 2 ] && cmp -s "$win_tmp/edit-before.lisp" "$mcfg/config.lisp"; then ok "add refuses an unknown backend and leaves the config untouched"; else bad "add refuses an unknown backend and leaves the config untouched (exit $code)"; printf '%s\n' "$out" | head -4; fi

printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/wkeep" *protected*)\n(dir "~/wkeep")\n' > "$mcfg/config.lisp"
out=$(shtar sync --dir "$mcfg" --backend-dir "$mcfg/backends" --lib-dir "$mcfg/lib" 2>&1); code=$?
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/wkeep" *protected*)\n' > "$mcfg/config.lisp"
out=$(shtar sync --dir "$mcfg" --backend-dir "$mcfg/backends" --lib-dir "$mcfg/lib" 2>&1); code=$?
if [ "$code" = 3 ] && [ -d "$HOME/wkeep" ]; then ok "guard protection written with ~ matches the expanded removal"; else bad "guard protection written with ~ matches the expanded removal (exit $code)"; printf '%s\n' "$out" | head -4; fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
