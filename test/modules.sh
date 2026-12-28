#!/bin/sh
# shellcheck disable=SC2088
# modules.sh -- the shipped modules' own promises.
#
# `edit` changes the file and syncs in the same run, for a path written with a
# tilde and for one written out; `history` and `guard` answer at the edges they
# advertise. These used to be exercised only by hand.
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
cp "$root/backends/dir.lisp" "$tmp/cfg/backends/"
for module in edit guard history; do cp "$root/lib/$module.lisp" "$tmp/cfg/"; done

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

printf '(include "edit")\n(dir "~/bin")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" > /dev/null 2>&1
"$shtar" drop dir '~/bin' --dir "$tmp/cfg" > "$tmp/drop.out" 2>&1
if [ $? -eq 0 ] && [ ! -d "$HOME/bin" ]; then
    ok "edit drop removes the thing in the same run when written with a tilde"
else
    bad "edit drop removes the thing in the same run when written with a tilde"
    sed -n '1,5p' "$tmp/drop.out"
fi
if ! grep -q '~/bin' "$tmp/cfg/config.lisp"; then ok "and the line is gone from the file"; else bad "and the line is gone from the file"; fi

printf '(include "edit")\n(dir "~/other")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" > /dev/null 2>&1
"$shtar" drop dir "$HOME/other" --dir "$tmp/cfg" > "$tmp/drop2.out" 2>&1
if [ $? -eq 0 ] && [ ! -d "$HOME/other" ] && ! grep -q 'other' "$tmp/cfg/config.lisp"; then
    ok "edit drop matches a line written with ~ when given the expanded path"
else
    bad "edit drop matches a line written with ~ when given the expanded path"
    sed -n '1,4p' "$tmp/drop2.out"; cat "$tmp/cfg/config.lisp"
fi

printf '(dir "~/shared")\n' > "$tmp/cfg/extra.lisp"
printf '(include "edit")\n(include "extra")\n(dir "~/shared")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" --backend-dir "$tmp/cfg/backends" > /dev/null 2>&1
"$shtar" drop dir '~/shared' --dir "$tmp/cfg" --backend-dir "$tmp/cfg/backends" > "$tmp/drop4.out" 2>&1
if [ $? -eq 0 ] && [ -d "$HOME/shared" ]; then
    ok "edit drop keeps a declaration an included file still makes"
else
    bad "edit drop keeps a declaration an included file still makes"
    sed -n '1,5p' "$tmp/drop4.out"
fi

printf '(include "edit")\n' | "$shtar" drop dir x --dir "$tmp/cfg" --config - > "$tmp/drop3.out" 2>&1
code=$?
if [ "$code" != 4 ] && grep -q "needs a config file" "$tmp/drop3.out"; then
    ok "edit drop with a config from stdin says so instead of breaking"
else
    bad "edit drop with a config from stdin says so instead of breaking (exit $code)"
    sed -n '1,4p' "$tmp/drop3.out"
fi

# guard: removing more than the limit stops the sync before it changes a thing.
printf '(include "guard")\n(setf *guard-limit* 1)\n(dir "~/g1")\n(dir "~/g2")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" > /dev/null 2>&1
printf '(include "guard")\n(setf *guard-limit* 1)\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" > "$tmp/guard.out" 2>&1
code=$?
if [ "$code" = 3 ] && grep -q "more than" "$tmp/guard.out" && [ -d "$HOME/g1" ] && [ -d "$HOME/g2" ]; then
    ok "guard stops a sync that would remove more than its limit"
else
    bad "guard stops a sync that would remove more than its limit (exit $code)"
    sed -n '1,4p' "$tmp/guard.out"
fi
SHTAR_GUARD=off "$shtar" sync --dir "$tmp/cfg" > /dev/null 2>&1
if [ ! -d "$HOME/g1" ] && [ ! -d "$HOME/g2" ]; then ok "and SHTAR_GUARD=off lets it through once"; else bad "and SHTAR_GUARD=off lets it through once"; fi
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/keep" *protected*)\n(dir "~/keep")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" --backend-dir "$tmp/cfg/backends" > /dev/null 2>&1
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/keep" *protected*)\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" --backend-dir "$tmp/cfg/backends" > "$tmp/guard2.out" 2>&1
code=$?
if [ "$code" = 3 ] && grep -q "which \*protected\* names" "$tmp/guard2.out" && [ -d "$HOME/keep" ]; then
    ok "guard protection written with ~ matches the expanded removal"
else
    bad "guard protection written with ~ matches the expanded removal (exit $code)"
    sed -n '1,4p' "$tmp/guard2.out"
fi
# Let the protected entry go before the history case starts from a clean record.
: > "$tmp/cfg/config.lisp"
SHTAR_GUARD=off "$shtar" sync --dir "$tmp/cfg" --backend-dir "$tmp/cfg/backends" > /dev/null 2>&1

# history: a kept generation names what was added.
printf '(include "history")\n(dir "~/h1")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" > /dev/null 2>&1
"$shtar" history --dir "$tmp/cfg" > "$tmp/history.out" 2>&1
if [ $? -eq 0 ] && grep -q "now: +dir" "$tmp/history.out"; then
    ok "history prints what each kept record added"
else
    bad "history prints what each kept record added"; sed -n '1,5p' "$tmp/history.out"
fi

rec=$tmp/failrec.sexp
gen_state() {
    for gen in "$rec.1" "$rec.2" "$rec.3" "$rec.4" "$rec.5"; do
        if [ -e "$gen" ]; then printf '%s\n' "$gen"; cat "$gen"; fi
    done
}
printf '(include "history")\n(dir "~/f1")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" --record "$rec" > /dev/null 2>&1
printf '(include "history")\n(dir "~/f2")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" --record "$rec" > /dev/null 2>&1
before=$(gen_state)
mkdir -p "$rec.tmp"
printf '(include "history")\n(dir "~/f3")\n' > "$tmp/cfg/config.lisp"
"$shtar" sync --dir "$tmp/cfg" --record "$rec" > "$tmp/failed-write.out" 2>&1
rmdir "$rec.tmp"
after=$(gen_state)
if [ -n "$before" ] && [ "$before" = "$after" ]; then
    ok "a failed record write leaves history generations as they were"
else
    bad "a failed record write leaves history generations as they were"
    sed -n '1,5p' "$tmp/failed-write.out"
fi

"$shtar" rollback abc --dir "$tmp/cfg" > "$tmp/rollback.out" 2>&1
code=$?
if [ "$code" = 2 ] && grep -q 'rollback needs one generation number' "$tmp/rollback.out"; then
    ok "rollback with a non-numeric argument is a bad-input error"
else
    bad "rollback with a non-numeric argument is a bad-input error (exit $code)"
    sed -n '1,4p' "$tmp/rollback.out"
fi
"$shtar" rollback 1 2 --dir "$tmp/cfg" > "$tmp/rollback.out" 2>&1
code=$?
if [ "$code" = 2 ] && grep -q 'rollback needs one generation number' "$tmp/rollback.out"; then
    ok "rollback with an extra argument is a bad-input error"
else
    bad "rollback with an extra argument is a bad-input error (exit $code)"
    sed -n '1,4p' "$tmp/rollback.out"
fi

cat > "$tmp/cfg/backends/stall.lisp" <<'LISP'
(defbackend stall
  :check "false"
  :apply ": > \"$HOME/stall-started\"; while [ ! -e \"$HOME/stall-open\" ]; do sleep 0.05; done")
LISP
printf '(include "history")\n(stall "x")\n' > "$tmp/cfg/config.lisp"
rec2=$tmp/lockrec.sexp
"$shtar" sync --dir "$tmp/cfg" --record "$rec2" > "$tmp/stall-sync.out" 2>&1 &
pid=$!
n=0
while [ ! -e "$HOME/stall-started" ] && [ "$n" -lt 100 ]; do
    sleep 0.05
    n=$((n + 1))
done
"$shtar" history --dir "$tmp/cfg" --record "$rec2" > "$tmp/lock-history.out" 2>&1
code=$?
if [ "$code" = 3 ] && grep -q 'another shtar' "$tmp/lock-history.out"; then
    ok "history reads generations under the record lock"
else
    bad "history reads generations under the record lock (exit $code)"
    sed -n '1,4p' "$tmp/lock-history.out"
fi
"$shtar" rollback 1 --dir "$tmp/cfg" --record "$rec2" > "$tmp/lock-rollback.out" 2>&1
code=$?
if [ "$code" = 3 ] && grep -q 'another shtar' "$tmp/lock-rollback.out"; then
    ok "rollback selects its generation under the record lock"
else
    bad "rollback selects its generation under the record lock (exit $code)"
    sed -n '1,4p' "$tmp/lock-rollback.out"
fi
kill -INT "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
: > "$HOME/stall-open"

# managers: the module's own usage line works as written -------------------
mkdir -p "$tmp/mgr/backends"
cp "$root/lib/managers.lisp" "$tmp/mgr/"
cat > "$tmp/mgr/backends/dnf.lisp" <<'LISP'
(defbackend dnf
  :check "false"
  :apply "true")
LISP
example=$(sed -n 's/^;;;;   \((pkg "ncdu" :via.*)\)  *;.*$/\1/p' "$root/lib/managers.lisp" | head -n 1)
printf '(include "managers")\n%s\n' "$example" > "$tmp/mgr/config.lisp"
"$shtar" check --dir "$tmp/mgr" --backend-dir "$tmp/mgr/backends" > "$tmp/managers.out" 2>&1
code=$?
if [ "$code" = 1 ] && grep -qF '[ -- ] dnf' "$tmp/managers.out"; then
    ok "the managers module's own usage line loads as written"
else
    bad "the managers module's own usage line loads as written (exit $code)"
    sed -n '1,4p' "$tmp/managers.out"
fi

# native-paths: literal paths that hold wildcard characters ------------------
mkdir -p "$tmp/native/backends"
cp "$root/lib/native-paths.lisp" "$tmp/native/"
printf 'payload\n' > "$HOME/source"
cat > "$tmp/native/config.lisp" <<'LISP'
(include "native-paths")
(dir "~/a*b")
(dir "~/q?dir")
(dir "~/b[1]")
(dir "~/src")
(symlink "~/src" "~/link[x]")
(file "~/source" "~/target?x")
LISP
"$shtar" sync --dir "$tmp/native" --backend-dir "$tmp/native/backends" > "$tmp/native.out" 2>&1
code=$?
if [ "$code" = 0 ] && [ -d "$HOME/a*b" ] && [ -d "$HOME/q?dir" ] && [ -d "$HOME/b[1]" ] && [ -L "$HOME/link[x]" ] && [ -f "$HOME/target?x" ]; then
    ok "native-paths creates literal paths holding wildcard characters"
else
    bad "native-paths creates literal paths holding wildcard characters (exit $code)"
    sed -n '1,6p' "$tmp/native.out"
fi
"$shtar" check --dir "$tmp/native" --backend-dir "$tmp/native/backends" > "$tmp/native-check.out" 2>&1
code=$?
if [ "$code" = 0 ]; then
    ok "and check reads those same literal paths"
else
    bad "and check reads those same literal paths (exit $code)"
    sed -n '1,6p' "$tmp/native-check.out"
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
