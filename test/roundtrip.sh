#!/bin/sh
# roundtrip.sh -- emit sexp reads back to the same statements.
#
# For a config using only backends that exist on the search path, the emitted
# config, read again, must emit the same statements and the same shell run.
# The hostile strings are there so quoting is part of what round-trips.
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
for kind in dir file symlink pipe; do cp "$root/backends/$kind.lisp" "$tmp/cfg/backends/"; done
cp "$root/backends/pipe.sh" "$tmp/cfg/backends/"

cat > "$tmp/cfg/config.lisp" <<'LISP'
(dir "~/plain")
(dir (concatenate 'string "~/with space" " and 'quote'"))
(dir (concatenate 'string "~/line" (string #\Newline) "break"))
(dir (concatenate 'string "~/back\\slash\"dq$dollar;semi"))
(absent (dir "~/gone"))
(file "/dev/null" "~/copy of nothing")
(symlink "~/plain" (concatenate 'string "~/link " (string #\Tab) "tab"))
(pipe "with space")
(pipe (concatenate 'string "uni-é-✓"))
(pipe 'symbol-pipe)
(pipe '|~/symbol-tilde|)
LISP

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

"$shtar" emit sexp --dir "$tmp/cfg" > "$tmp/first.lisp" 2>/dev/null
if [ $? -eq 0 ] && grep -q '^(pipe ' "$tmp/first.lisp"; then ok "emit sexp writes a config"; else bad "emit sexp writes a config"; fi
"$shtar" emit sexp --dir "$tmp/cfg" --config "$tmp/first.lisp" > "$tmp/second.lisp" 2>/dev/null
grep -v '^;;' "$tmp/first.lisp" | grep -v '^$' > "$tmp/first.stmts"
grep -v '^;;' "$tmp/second.lisp" | grep -v '^$' > "$tmp/second.stmts"
if cmp -s "$tmp/first.stmts" "$tmp/second.stmts"; then ok "the emitted config reads back to the same statements"; else bad "the emitted config reads back to the same statements"; diff "$tmp/first.stmts" "$tmp/second.stmts" | head; fi

"$shtar" emit sh --dir "$tmp/cfg" 2>/dev/null | grep -v '^#' | grep -v '^$' > "$tmp/first.sh"
"$shtar" emit sh --dir "$tmp/cfg" --config "$tmp/first.lisp" 2>/dev/null | grep -v '^#' | grep -v '^$' > "$tmp/second.sh"
if cmp -s "$tmp/first.sh" "$tmp/second.sh"; then
    ok "the shell run of the read-back config is the same run"
else
    bad "the shell run of the read-back config is the same run"; diff "$tmp/first.sh" "$tmp/second.sh" | head
fi
if grep -qF "$HOME/symbol-tilde" "$tmp/first.sh"; then
    ok "a quoted symbol argument starting with ~ is home-expanded like a string"
else
    bad "a quoted symbol argument starting with ~ is home-expanded like a string"; grep 'symbol-tilde' "$tmp/first.sh"
fi
if sh -n "$tmp/first.sh"; then ok "and that shell run is valid shell"; else bad "and that shell run is valid shell"; fi

count=$(grep -c '^(' "$tmp/first.lisp")
if [ "$count" = "11" ]; then ok "all eleven statements are in the config"; else bad "all eleven statements are in the config (found $count)"; fi
if grep -qF '(pipe "symbol-pipe")' "$tmp/first.lisp"; then
    ok "a quoted symbol argument keeps the case arg-string gives it"
else
    bad "a quoted symbol argument keeps the case arg-string gives it"
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
