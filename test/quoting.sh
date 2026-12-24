#!/bin/sh
# quoting.sh -- hostile arguments through every shipped path that touches a shell.
#
# A config is Lisp, so the hostile alphabet is built in the config itself: spaces,
# quotes, backslashes, dollar signs, semicolons, globs, a leading dash, a newline
# and a string that tries to run `touch $HOME/pwned`. One sync and one emitted
# script, under every shell the machine has, must make exactly the things asked
# for and nothing else.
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

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

cfg=$tmp/cfg
mkdir -p "$cfg"
# The alphabet, plus the two injection shapes from #22 and #23, built with the
# throwaway home so a broken quote would write a marker we can see.
cat > "$cfg/config.lisp" <<'LISP'
(defparameter *pwn* (merge-pathnames "pwned" (home)))
(defparameter *hostile*
  (list "simple"
        "with space"
        "it's"
        "dq\"q"
        "back\\slash"
        "dollar$HOME"
        "semi;colon"
        "pipe|char"
        "star*glob"
        "lead-dash"
        "trail "
        "uni-é-✓"
        ""
        (concatenate 'string "line1" (string #\Newline) "line2")
        (concatenate 'string "x" (string #\Newline)
                     "touch " (namestring *pwn*) " #")
        (concatenate 'string "x'; touch " (namestring *pwn*) "; echo '")))
(defun hostile-count () (format nil "~a" (length *hostile*)))
(dolist (name *hostile*)
  (dir (concatenate 'string "~/q/" name)))
(file (namestring (merge-pathnames "source.txt"
                                   (make-pathname :defaults (pathname (config-path))
                                                  :name nil :type nil :version nil)))
      (concatenate 'string "~/f/" (car *hostile*)))
(symlink (concatenate 'string "~/f/" (car *hostile*))
         (concatenate 'string "~/s/" (if (string= (second *hostile*) "") "empty" (second *hostile*))))
LISP
printf 'the source\n' > "$cfg/source.txt"

count_of() { # count_of HOME
    find "$1/q" -mindepth 1 -maxdepth 1 -print0 2>/dev/null | tr -cd '\0' | wc -c | tr -d ' '
}
expected=$("$shtar" hostile-count --dir "$cfg" 2>/dev/null)
children=$((expected - 1))  # the empty name is ~/q itself
if [ "$expected" = "16" ]; then ok "the config names 16 hostile arguments"; else bad "the config names 16 hostile arguments (got $expected)"; fi

# sync, then check, then a second sync for idempotence
export HOME=$tmp/home-sync
mkdir -p "$HOME"
"$shtar" sync --dir "$cfg" > "$tmp/sync.out" 2>&1
if [ $? -eq 0 ] && [ ! -e "$HOME/pwned" ] && [ -d "$HOME/q" ] && [ "$(count_of "$HOME")" = "$children" ]; then
    ok "sync with hostile arguments makes exactly what was asked"
else
    bad "sync with hostile arguments makes exactly what was asked"
    sed -n '1,14p' "$tmp/sync.out"; ls -la "$HOME" 2>/dev/null | head
fi
if [ -f "$HOME/f/simple" ] && [ -L "$HOME/s/with space" ]; then
    ok "and the file and symlink landed under their odd names"
else
    bad "and the file and symlink landed under their odd names"
fi
"$shtar" check --dir "$cfg" > "$tmp/check.out" 2>&1
if [ $? -eq 0 ] && grep -q "18 statements: 18 ok" "$tmp/check.out"; then
    ok "check is satisfied afterwards"
else
    bad "check is satisfied afterwards"; sed -n '1,8p' "$tmp/check.out"
fi

# emit sh, then run it in a clean home under every shell present
"$shtar" emit sh --dir "$cfg" > "$tmp/run.sh" 2>"$tmp/emit.err"
if sh -n "$tmp/run.sh" 2>"$tmp/syntax.err"; then ok "emit sh writes valid shell for hostile arguments"; else bad "emit sh writes valid shell for hostile arguments"; cat "$tmp/syntax.err"; fi

shells="sh"
command -v dash >/dev/null 2>&1 && shells="$shells dash"
command -v busybox >/dev/null 2>&1 && shells="$shells busybox"
for shell in $shells; do
    export HOME=$tmp/home-$shell
    mkdir -p "$HOME"
    "$shtar" emit sh --dir "$cfg" > "$tmp/run-$shell.sh" 2>/dev/null
    if [ "$shell" = busybox ]; then
        busybox ash "$tmp/run-$shell.sh" > "$tmp/run-$shell.out" 2>&1
    else
        "$shell" "$tmp/run-$shell.sh" > "$tmp/run-$shell.out" 2>&1
    fi
    code=$?
    if [ $code -eq 0 ] && [ ! -e "$HOME/pwned" ] && [ -d "$HOME/q" ] && [ "$(count_of "$HOME")" = "$children" ]; then
        ok "the emitted script under $shell runs and injects nothing"
    else
        bad "the emitted script under $shell runs and injects nothing (exit $code)"
        sed -n '1,8p' "$tmp/run-$shell.out"
    fi
done

# A shipped package backend with a hostile package name only checks, never runs.
mkdir -p "$cfg/backends"
cp "$root"/backends/*.lisp "$root"/backends/pipe.sh "$cfg/backends/"
cat > "$cfg/pkgs.lisp" <<LISP
(apt (concatenate 'string "pkg" (string #\\Newline) "touch " (namestring (merge-pathnames "pwned" (home))) " #"))
(symlink (concatenate 'string "~/src" (string #\\Newline) "x") "~/dst-dq\\"q")
(file "/dev/null" (concatenate 'string "~/f/dq\\"q"))
LISP
export HOME=$tmp/home-pkgs
mkdir -p "$HOME"
# Its own dpkg-query, so the apt check answers without reaching the host.
fakebin=$tmp/fakebin-pkgs
mkdir -p "$fakebin"
printf '#!/bin/sh\nexit 1\n' > "$fakebin/dpkg-query"
chmod +x "$fakebin/dpkg-query"
PATH="$fakebin:$PATH" "$shtar" check --dir "$cfg" --config "$cfg/pkgs.lisp" > "$tmp/pkgs.out" 2>&1
code=$?
if [ ! -e "$HOME/pwned" ] && ! grep -qE 'Unhandled |Backtrace|syntax error' "$tmp/pkgs.out"; then
    ok "a hostile package name and destination do not reach the shell as syntax"
else
    bad "a hostile package name and destination do not reach the shell as syntax (exit $code)"
    sed -n '1,8p' "$tmp/pkgs.out"
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
