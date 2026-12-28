#!/bin/sh
# hostile.sh -- the contract holds when the input is trying to break it.
#
# Every run below must end in one of the documented exit codes (0, 1, 2, 3,
# 130) with no interpreter backtrace in its output, whatever the config, the
# record or the command line says. This is the gate for the failure mode no
# feature fence was written to see: an error escaping its boundary.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'chmod -R u+rwX "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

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

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

cfg=$tmp/cfg
mkdir -p "$cfg"
unset XDG_CONFIG_HOME XDG_STATE_HOME
export XDG_CACHE_HOME=$tmp/cache

# The development wrapper compiles the system its first time out, and a compile
# note (#<CL-SOURCE-FILE ...>) only imitates the shape of a crash. That is the
# build, not an answer, so it is spent here before anything is measured.
"$shtar" --version >/dev/null 2>&1

use_home() {
    export HOME=$tmp/home-$1
    mkdir -p "$HOME"
}

# A crash has a shape: SBCL's debugger, an unhandled condition, a printed object.
crash_in() {
    grep -qE 'Unhandled |Backtrace for|invoke-debugger|#<|Control stack guard page|not of type|invalid number of arguments|malformed property list|<error:|caught ERROR' "$1"
}

# invariant LABEL EXITS -- COMMAND... : exits in EXITS, output has no crash.
invariant() {
    label=$1; exits=$2; shift 2
    out=$tmp/out
    "$@" > "$out" 2>&1
    code=$?
    hit=no
    for e in $exits; do [ "$code" = "$e" ] && hit=yes; done
    if [ "$hit" != yes ]; then
        bad "$label (exit $code, wanted $exits)"; sed -n '1,4p' "$out"; return
    fi
    if crash_in "$out"; then
        bad "$label (a crash or backtrace reached the output)"; sed -n '1,6p' "$out"; return
    fi
    ok "$label"
}

expect_in() { # label needle file
    if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3 (no '$2')"; sed -n '1,4p' "$1"; fi
}

# ---- the command line ------------------------------------------------------
use_home cli
printf '(dir "~/d")\n' > "$cfg/config.lisp"
printf '(dir "~/d")\n' > "$tmp/run.lisp"
invariant "a config path containing run.lisp is not stripped" 1 \
    "$shtar" check --dir "$cfg" --config "$tmp/run.lisp"
cp "$cfg/config.lisp" "$cfg/args.lisp"
printf '(defun echoargs (&rest a) (format nil "~s" a))\n' >> "$cfg/args.lisp"
"$shtar" echoargs hello run.lisp world --dir "$cfg" --config "$cfg/args.lisp" > "$tmp/args.out" 2>&1
if grep -qF '"run.lisp"' "$tmp/args.out"; then ok "a user function keeps an argument containing run.lisp"; else bad "a user function keeps an argument containing run.lisp"; cat "$tmp/args.out"; fi
invariant "extra word on check is refused" 2 "$shtar" check --dir "$cfg" extra
invariant "foreign --prune on check is refused" 2 "$shtar" check --dir "$cfg" --prune
invariant "foreign --all on sync is refused" 2 "$shtar" sync --dir "$cfg" --all
invariant "--config with no value" 2 "$shtar" check --dir "$cfg" --config
invariant "--dir with no value" 2 "$shtar" check --dir
invariant "--backend-dir with no value" 2 "$shtar" check --backend-dir
invariant "--lib-dir with no value" 2 "$shtar" check --lib-dir
invariant "--record with no value" 2 "$shtar" check --record
invariant "unknown option" 2 "$shtar" check --nope --dir "$cfg"
invariant "--config=path form" 2 "$shtar" check --config="$cfg/config.lisp"
invariant "-h is not a verb" 2 "$shtar" -h
invariant "describe without a name" 2 "$shtar" describe
invariant "emit with two formats" 2 "$shtar" emit sh sexp --dir "$cfg"
invariant "completion ui" 2 "$shtar" completion fish
invariant "help with two names" 2 "$shtar" help check sync
invariant "forget --gone with a backend" 2 "$shtar" forget --gone apt
invariant "forget --config with a backend" 2 "$shtar" forget --config "$tmp/x.lisp" apt

# ---- config files ----------------------------------------------------------
use_home config
invariant "missing config" 2 "$shtar" check --dir "$cfg" --config "$tmp/nope.lisp"
invariant "config is a directory" 2 "$shtar" check --dir "$cfg" --config "$cfg"
invariant "a wildcard config path is a config error" 2 "$shtar" check --dir "$cfg" --config "$tmp/nosuch*.lisp"
expect_in "$tmp/out" "cannot read" "and the wildcard path says it cannot be read"
invariant "doctor with a wildcard config path does not break" 1 "$shtar" doctor --dir "$cfg" --config "$tmp/nosuch*.lisp"
invariant "a user command with a wildcard config path is a config error" 2 "$shtar" nosuchverb --dir "$cfg" --config "$tmp/nosuch*.lisp"
printf ';; caf\xe9\n(dir "~/x")\n' > "$tmp/latin.lisp"
invariant "latin-1 config bytes do not crash" "1 2" "$shtar" check --dir "$cfg" --config "$tmp/latin.lisp"
printf '(\n' > "$tmp/unbalanced.lisp"
invariant "unbalanced config" 2 "$shtar" check --dir "$cfg" --config "$tmp/unbalanced.lisp"
awk 'BEGIN{s="";for(i=0;i<20000;i++)s=s "(";for(i=0;i<20000;i++)s=s ")";print s}' > "$tmp/deep.lisp"
invariant "twenty thousand nested parentheses" 2 "$shtar" check --dir "$cfg" --config "$tmp/deep.lisp"
awk 'BEGIN{s="";for(i=0;i<20000;i++)s=s "(";for(i=0;i<20000;i++)s=s ")";print "#;x " s}' > "$tmp/discard.lisp"
invariant "twenty thousand nested parentheses after a reader discard" 2 "$shtar" check --dir "$cfg" --config "$tmp/discard.lisp"
awk 'BEGIN{s="";for(i=0;i<2000;i++)s=s "#;";print s "x"}' > "$tmp/discards.lisp"
invariant "two thousand reader discards in a row" 2 "$shtar" check --dir "$cfg" --config "$tmp/discards.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then ok "and the discards are counted as reader depth"; else bad "and the discards are counted as reader depth"; fi
awk 'BEGIN{s="";for(i=0;i<20000;i++)s=s "\047";print s "x"}' > "$tmp/quotes.lisp"
invariant "twenty thousand quote prefixes" 2 "$shtar" check --dir "$cfg" --config "$tmp/quotes.lisp"
awk 'BEGIN{s="";for(i=0;i<20000;i++)s=s "#.";print s "1"}' > "$tmp/evalchain.lisp"
invariant "twenty thousand read-time evaluations in a row" 2 "$shtar" check --dir "$cfg" --config "$tmp/evalchain.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then ok "and the read-time evaluations are counted as reader depth"; else bad "and the read-time evaluations are counted as reader depth"; fi
awk 'BEGIN{s="";for(i=0;i<20000;i++)s=s "#+sbcl ";print s "1"}' > "$tmp/guardchain.lisp"
invariant "twenty thousand feature guards in a row" 2 "$shtar" check --dir "$cfg" --config "$tmp/guardchain.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then ok "and the feature guards are counted as reader depth"; else bad "and the feature guards are counted as reader depth"; fi
awk 'BEGIN{for(i=0;i<501;i++){p=(i%2)?"#-sbcl":"#+sbcl";print p " (progn 1)"}}' > "$tmp/flatguards.lisp"
invariant "501 flat feature guards are read, not refused as nested" 0 "$shtar" check --dir "$cfg" --config "$tmp/flatguards.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then bad "and the flat guards are not counted as reader depth"; else ok "and the flat guards are not counted as reader depth"; fi
awk 'BEGIN{s="";for(i=0;i<600;i++)s=s "#+sbcl #;x ";print s "1"}' > "$tmp/guarddiscard.lisp"
invariant "600 feature guards each followed by a reader discard" 2 "$shtar" check --dir "$cfg" --config "$tmp/guarddiscard.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then ok "and a discarded datum does not close the pending feature guard"; else bad "and a discarded datum does not close the pending feature guard"; fi
awk 'BEGIN{s="";for(i=0;i<600;i++)s=s "(";for(i=0;i<600;i++)s=s ")";printf "(defparameter *bar* (quote |%s|))\n", s}' > "$tmp/bar.lisp"
invariant "a legal escaped symbol is not refused for parentheses" 0 "$shtar" check --dir "$cfg" --config "$tmp/bar.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then bad "and its parentheses were not counted"; else ok "and its parentheses were not counted"; fi
awk 'BEGIN{s="";for(i=0;i<600;i++)s=s "(";for(i=0;i<600;i++)s=s ")";print "#| #| |# " s " |#"}' > "$tmp/nested-comment.lisp"
invariant "a nested block comment is not refused for parentheses" 0 "$shtar" check --dir "$cfg" --config "$tmp/nested-comment.lisp"
if grep -qF 'nest deeper' "$tmp/out"; then bad "and comment parentheses were not counted"; else ok "and comment parentheses were not counted"; fi
printf '#| outer #| inner |# still outer\n|# (bogus)\n' > "$tmp/nested-line.lisp"
invariant "a form after a nested block comment is read on its own line" 2 "$shtar" check --dir "$cfg" --config "$tmp/nested-line.lisp"
expect_in "$tmp/out" "$tmp/nested-line.lisp:2" "and the error names line 2"
printf '(sb-ext:with-timeout 0.01 (loop))\n' > "$tmp/timeout-form.lisp"
invariant "a config form that times out is a config error" 2 "$shtar" check --dir "$cfg" --config "$tmp/timeout-form.lisp"
printf '#.(sb-ext:with-timeout 0.01 (loop))\n' > "$tmp/read-timeout.lisp"
invariant "a read-time evaluation that times out is a config error" 2 "$shtar" check --dir "$cfg" --config "$tmp/read-timeout.lisp"
expect_in "$tmp/out" "cannot read a form here" "and the timeout is reported as a reader error"
printf '(error (quote unbound-variable) :name 42)\n' > "$tmp/unbound-name.lisp"
invariant "a crafted unbound-variable name is a config error" 2 "$shtar" check --dir "$cfg" --config "$tmp/unbound-name.lisp"
expect_in "$tmp/out" "quote it as '42," "and the hint names it without crashing"
awk 'BEGIN{s="";for(i=0;i<200000;i++)s=s "y";print "(dir \"" s "\")"}' > "$tmp/huge.lisp"
invariant "a 200 KB argument" 1 "$shtar" check --dir "$cfg" --config "$tmp/huge.lisp"
: > "$tmp/empty.lisp"
invariant "empty config" 0 "$shtar" check --dir "$cfg" --config "$tmp/empty.lisp"
printf '(dir "~/before-eof")\n:eof\n(dir "~/after-eof")\n' > "$tmp/eofkw.lisp"
invariant "a top-level :eof keyword does not end the config" 1 "$shtar" check --dir "$cfg" --config "$tmp/eofkw.lisp"
expect_in "$tmp/out" "after-eof" "and forms after :eof are still read"
printf '\357\273\277(dir "~/bom")\n' > "$tmp/bom.lisp"
invariant "a UTF-8 BOM is not part of the first form" 1 "$shtar" check --dir "$cfg" --config "$tmp/bom.lisp"
expect_in "$tmp/out" "bom" "and the BOM-saved config reads as written"
printf '(dir "~/caf\303\251")\n' > "$tmp/stdin-utf8.lisp"
"$shtar" emit sexp --dir "$cfg" --config "$tmp/stdin-utf8.lisp" > "$tmp/utf8-file.out" 2>&1
"$shtar" emit sexp --dir "$cfg" --config - < "$tmp/stdin-utf8.lisp" > "$tmp/utf8-stdin.out" 2>&1
grep -v '^;' "$tmp/utf8-file.out" > "$tmp/utf8-file.stmts"
grep -v '^;' "$tmp/utf8-stdin.out" > "$tmp/utf8-stdin.stmts"
if cmp -s "$tmp/utf8-file.stmts" "$tmp/utf8-stdin.stmts"; then
    ok "a UTF-8 config on standard input reads the same as the file"
else
    bad "a UTF-8 config on standard input reads the same as the file"
fi
use_home envempty
mkdir -p "$HOME/.config/shtar"
printf '(dir "~/envdir")\n' > "$HOME/.config/shtar/config.lisp"
env SHTAR_DIR= XDG_CONFIG_HOME= XDG_STATE_HOME= HOME="$HOME" "$shtar" sync > "$tmp/out" 2>&1
code=$?
if [ "$code" = 0 ] && [ -d "$HOME/envdir" ] && [ -f "$HOME/.local/state/shtar/record.sexp" ]; then
    ok "empty path environment values fall back to the documented defaults"
else
    bad "empty path environment values fall back to the documented defaults (exit $code)"
fi
# A config arriving through a pipe. The writer is its own sh process: the
# parent shell never opens the FIFO, so there is no redirection rendezvous to
# deadlock on macOS bash, and the wait is bounded so a hang is a named FAIL.
mkfifo "$tmp/config.fifo"
rm -f "$tmp/fifo.rc"
( exec 4>&-
  "$shtar" check --dir "$cfg" --config "$tmp/config.fifo" > "$tmp/out" 2>&1
  echo $? > "$tmp/fifo.rc" ) &
fifo_worker=$!
# More than one read(2) chunk, so the loop past the first buffer is tested too.
sh -c '{ i=0; while [ "$i" -lt 600 ]; do echo ";; padding $i"; i=$((i + 1)); done; echo "(dir \"~/fifo-dir\")"; } > "$1"' sh "$tmp/config.fifo" &
fifo_writer=$!
fifo_n=0
while [ ! -s "$tmp/fifo.rc" ] && [ "$fifo_n" -lt 80 ]; do
    sleep 0.1
    fifo_n=$((fifo_n + 1))
done
if [ -s "$tmp/fifo.rc" ]; then
    wait "$fifo_worker" 2>/dev/null
    wait "$fifo_writer" 2>/dev/null
    code=$(cat "$tmp/fifo.rc")
    if [ "$code" = 1 ] && ! crash_in "$tmp/out"; then
        ok "config from a FIFO is read"
    else
        bad "config from a FIFO is read (exit $code)"; sed -n '1,5p' "$tmp/out"
    fi
else
    echo "  ---- fifo diagnostic:"
    ps -axo pid,ppid,stat,command 2>/dev/null | grep -F "$tmp" | grep -v grep | head -8
    sed -n '1,5p' "$tmp/out" 2>/dev/null
    fifo_pid=$(ps -axo pid,command 2>/dev/null | grep 'shtar.*config\.fifo' | grep -v grep | awk '{print $1}' | head -1)
    if [ -n "$fifo_pid" ] && command -v sample >/dev/null 2>&1; then
        sample "$fifo_pid" 1 -file "$tmp/sample.log" >/dev/null 2>&1 || true
        grep -A18 'Call graph' "$tmp/sample.log" 2>/dev/null | head -22
    fi
    mkfifo "$tmp/diag.fifo"
    ( "$shtar" check --dir "$cfg" --config "$tmp/diag.fifo" > "$tmp/diag.out" 2>&1; echo $? > "$tmp/diag.rc" ) &
    diag_p=$!
    sh -c 'printf "(\n" > "$1"' sh "$tmp/diag.fifo" &
    diag_w=$!
    dn=0
    while [ ! -s "$tmp/diag.rc" ] && [ "$dn" -lt 40 ]; do sleep 0.1; dn=$((dn + 1)); done
    echo "  diag rc=$(cat "$tmp/diag.rc" 2>/dev/null || echo none)"
    sed -n '1,3p' "$tmp/diag.out" 2>/dev/null
    kill -9 "$diag_p" "$diag_w" 2>/dev/null
    kill -9 "$fifo_worker" "$fifo_writer" 2>/dev/null
    bad "config from a FIFO is read (hung past 8 seconds)"
fi
if command -v bash >/dev/null 2>&1 && [ -e /dev/fd/0 ]; then
    invariant "config from process substitution is read" 1 \
        bash -c '"$1" check --dir "$2" --config <(printf "%s\n" "(dir \"~/ps-dir\")")' sh "$shtar" "$cfg"
fi

# ---- records ---------------------------------------------------------------
use_home record
mkdir -p "$HOME/.local/state/shtar"
rec=$HOME/.local/state/shtar/record.sexp
printf '(dir "~/d")\n' > "$cfg/config.lisp"
printf 'not a list [[[' > "$rec"
invariant "a garbage record is exit 3" 3 "$shtar" sync --dir "$cfg"
printf '(:config "/tmp/x/config.lisp" :entries ((:backend "dir" :args "notalist" :owned t) "junk"))\n' > "$rec"
invariant "a bad record entry is exit 3" 3 "$shtar" check --dir "$cfg"
printf '(:config "/tmp/x/config.lisp" :entries ((:backend "dir" :args "notalist" :owned t)))\n' > "$rec"
invariant "a record entry whose args are not a list is exit 3" 3 "$shtar" check --dir "$cfg"
printf '(nil)\n' > "$rec"
invariant "a nil record section is exit 3" 3 "$shtar" sync --dir "$cfg"
printf '(:config "/tmp/x" :entries (#.(progn (with-open-file (o "/tmp/shtar-hostile-pwn" :direction :output :if-exists :supersede) (write-string "p" o)) nil)))\n' > "$rec"
invariant "a record with #. never evaluates" 3 "$shtar" sync --dir "$cfg"
if [ -e /tmp/shtar-hostile-pwn ]; then bad "a record with #. never evaluates (the code ran)"; rm -f /tmp/shtar-hostile-pwn; else ok "a record with #. never evaluates"; fi
awk 'BEGIN{s="(:config \"/x\" :entries (";for(i=0;i<20000;i++)s=s "(";for(i=0;i<20000;i++)s=s ")";print s "))"}' > "$rec"
invariant "a deeply nested record is exit 3" 3 "$shtar" check --dir "$cfg"
awk 'BEGIN{s="(:config \"/x\" :entries (";for(i=0;i<20000;i++)s=s "#+sbcl ";print s "nil))"}' > "$rec"
invariant "a record with a feature-guard chain is exit 3" 3 "$shtar" check --dir "$cfg"
rm -f "$rec" "$rec.lock" "$rec".*
if [ "$(id -u)" = 0 ]; then
    ok "an unwritable record directory is exit 3 (skipped: root writes through 500)"
else
    chmod 500 "$HOME/.local/state/shtar"
    invariant "an unwritable record directory is exit 3" 3 "$shtar" sync --dir "$cfg"
    chmod 700 "$HOME/.local/state/shtar"
fi
rm -f "$rec"; mkdir -p "$rec"
invariant "a record that is a directory is exit 3" 3 "$shtar" sync --dir "$cfg"
rmdir "$rec"

# ---- backends and policies -------------------------------------------------
use_home backend
mkdir -p "$cfg/backends"
printf '(defbackend m :timeout "x" :check "false" :apply "true")\n' > "$cfg/backends/m.lisp"
printf '(m "a")\n' > "$cfg/config.lisp"
invariant ":timeout of the wrong type is a config error" 2 "$shtar" check --dir "$cfg"
printf '(defbackend m :retry "x" :check "false" :apply "true")\n' > "$cfg/backends/m.lisp"
invariant ":retry of the wrong type is a config error" 2 "$shtar" check --dir "$cfg"
printf '(defbackend m :check 42 :apply "true")\n' > "$cfg/backends/m.lisp"
invariant ":check of the wrong type is a config error" 2 "$shtar" check --dir "$cfg"
printf '(defbackend m :check)\n' > "$cfg/backends/m.lisp"
invariant "a defbackend key with no value is a config error" 2 "$shtar" check --dir "$cfg"
printf '(defbackend m :aply "true" :check "true")\n' > "$cfg/backends/m.lisp"
invariant "an unknown defbackend key is a config error" 2 "$shtar" check --dir "$cfg"
printf '(defbackend m :check "false" :apply "true" :apply "false")\n' > "$cfg/backends/m.lisp"
invariant "a repeated defbackend key is a config error" 2 "$shtar" check --dir "$cfg"
if grep -qF 'names the key :apply twice' "$tmp/out"; then ok "and the error names the repeated key"; else bad "and the error names the repeated key"; sed -n '1,3p' "$tmp/out"; fi
printf '(defbackend w :check "false" :apply "true" :when (lambda (s) (declare (ignore s)) (error "kaboom")))\n(w "x")\n' > "$cfg/backends/m.lisp"
printf '(w "x")\n' > "$cfg/config.lisp"
invariant "a signalling :when is a statement failure" 1 "$shtar" check --dir "$cfg"
if grep -qF 'backend "w": :when function signalled' "$tmp/out"; then ok "and the message names the backend and :when"; else bad "and the message names the backend and :when"; sed -n '1,3p' "$tmp/out"; fi
printf '(defbackend w :check "false" :apply "true" :when (lambda (s) (declare (ignore s)) (sb-ext:with-timeout 0.01 (sleep 1))))\n' > "$cfg/backends/m.lisp"
invariant "a non-error condition escaping a :when is a statement failure" 1 "$shtar" check --dir "$cfg"
# A :lock that times out is a non-error serious condition raised past the
# per-statement guards: only the phase guard stands between it and a crash.
printf '(defbackend k :check "true" :apply "true" :lock (lambda (s) (declare (ignore s)) (sb-ext:with-timeout 0.01 (sleep 1))))\n(k "x")\n' > "$cfg/backends/m.lisp"
printf '(k "x")\n' > "$cfg/config.lisp"
invariant "a non-error condition escaping a :lock is a statement failure" 1 "$shtar" check --dir "$cfg"
printf '(defbackend f :check "false" :apply "false" :on-failure (lambda (s r) (declare (ignore s r)) (error "olive")))\n(f "x")\n' > "$cfg/backends/m.lisp"
printf '(f "x")\n' > "$cfg/config.lisp"
invariant "a signalling :on-failure is a statement failure" 1 "$shtar" sync --dir "$cfg"
if grep -qF 'backend "f": :on-failure function signalled' "$tmp/out"; then ok "and the message names the backend and :on-failure"; else bad "and the message names the backend and :on-failure"; sed -n '1,3p' "$tmp/out"; fi
for key in revert list check-many covers; do
    printf '(defbackend l :lisp (lambda (action args) (declare (ignore action args)) t) :%s "{1}")\n' "$key" > "$cfg/backends/m.lisp"
    printf '(l "x")\n' > "$cfg/config.lisp"
    invariant ":lisp with :$key is a config error" 2 "$shtar" check --dir "$cfg"
done
if grep -qF 'has both :lisp and commands' "$tmp/out"; then ok "and the message says a backend is one or the other"; else bad "and the message says a backend is one or the other"; sed -n '1,3p' "$tmp/out"; fi
printf '(defbackend l :lisp (lambda (action args) (declare (ignore action args)) (error "boom")))\n' > "$cfg/backends/m.lisp"
printf '(l "x")\n' > "$cfg/config.lisp"
invariant "a signalling :lisp backend is a statement failure" 1 "$shtar" check --dir "$cfg"

# ---- prune reports a broken :list -----------------------------------------
use_home prune
mkdir -p "$HOME/toys"
: > "$HOME/toys/stray"
cat > "$cfg/backends/toy.lisp" <<'LISP'
(defbackend toy
  :check "test -f \"$HOME/toys/\"{1}"
  :apply "mkdir -p \"$HOME/toys\" && : > \"$HOME/toys/\"{1}"
  :revert "rm -f \"$HOME/toys/\"{1}"
  :list "exit 3")
LISP
printf '(toy "keep")\n' > "$cfg/config.lisp"
out=$tmp/out
"$shtar" sync --prune --dir "$cfg" --backend-dir "$cfg/backends" > "$out" 2>&1
code=$?
if [ "$code" = 1 ] && grep -qF '[FAIL] toy' "$out" && [ -f "$HOME/toys/stray" ]; then
    ok "a failing :list during --prune is reported, not swallowed"
else
    bad "a failing :list during --prune is reported, not swallowed (exit $code)"
    sed -n '1,6p' "$out"
fi

# ---- the repl --------------------------------------------------------------
use_home repl
printf '(dir "~/x")\n' > "$cfg/config.lisp"
out=$tmp/out
printf '(dir "~/x"\n' | "$shtar" repl --dir "$cfg" > "$out" 2>&1
if crash_in "$out"; then bad "repl EOF inside a form is clean (backtrace in the output)"; sed -n '1,6p' "$out"; else ok "repl EOF inside a form is clean"; fi

# ---- a HOME that is hard to quote -----------------------------------------
use_home "h o'me"
invariant "a HOME with a space and a quote still works" 0 "$shtar" sync --dir "$cfg"
if [ -d "$HOME/x" ]; then ok "and the directory landed where it was asked"; else bad "and the directory landed where it was asked"; fi

# ---- json-string escapes control characters --------------------------------
cat > "$tmp/json.lisp" <<'LISP'
(defrenderer j (statements)
  (with-output-to-string (out)
    (dolist (s statements)
      (format out "~a~%" (json-string (car (statement-args s)))))))
(dir (concatenate 'string "~/a" (string (code-char 13)) (string (code-char 1)) (string (code-char 11)) "b"))
LISP
"$shtar" emit j --dir "$cfg" --config "$tmp/json.lisp" > "$tmp/out.json" 2>&1
if LC_ALL=C grep -q "$(printf '\r')" "$tmp/out.json" || LC_ALL=C grep -q "$(printf '\001')" "$tmp/out.json" || LC_ALL=C grep -q "$(printf '\013')" "$tmp/out.json"; then
    bad "json-string escapes control characters (a raw control byte is in the output)"
else
    ok "json-string escapes control characters"
fi
if grep -qiF '\u0001' "$tmp/out.json" && grep -qiF '\u000b' "$tmp/out.json" && grep -qF '\r' "$tmp/out.json"; then
    ok "and the escapes are the JSON ones"
else
    bad "and the escapes are the JSON ones"; cat -v "$tmp/out.json"
fi

# ---- user-written paths are literal, wildcards included --------------------
use_home literal
wildcfg="$tmp/wild*cfg"
mkdir -p "$wildcfg"
printf '(dir "~/wild-config-dir")\n' > "$wildcfg/config.lisp"
invariant "a --dir holding a wildcard is read literally" 1 "$shtar" check --dir "$wildcfg"
expect_in "$tmp/out" "wild-config-dir" "and the config in that directory is read"

wildinit="$tmp/init*cfg"
invariant "init into a directory holding a wildcard" 0 "$shtar" init "$wildinit"
if [ -f "$wildinit/config.lisp" ]; then ok "and the config lands at the literal path"; else bad "and the config lands at the literal path"; fi

wildinc="$tmp/inc*lude"
mkdir -p "$wildinc"
printf '(dir "~/from-wild-include")\n' > "$wildinc/part*one.lisp"
printf '(include "part*one")\n' > "$wildinc/config.lisp"
invariant "an include name holding a wildcard is read literally" 1 "$shtar" check --dir "$wildinc"
expect_in "$tmp/out" "from-wild-include" "and the included statement is read"

wildlib="$tmp/l*ib"
libcfg=$tmp/libcfg
mkdir -p "$wildlib" "$libcfg"
printf '(dir "~/from-wild-lib")\n' > "$wildlib/ext*mod.lisp"
printf '(include "ext*mod")\n' > "$libcfg/config.lisp"
invariant "a --lib-dir holding a wildcard is searched literally" 1 \
    "$shtar" check --dir "$libcfg" --lib-dir "$wildlib"
expect_in "$tmp/out" "from-wild-lib" "and the module in that directory is found"

wildb="$tmp/back*ends"
mkdir -p "$wildb"
cp "$root/backends/dir.lisp" "$wildb/"
printf '(dir "~/from-wild-backend")\n' > "$tmp/wildb-config.lisp"
invariant "a --backend-dir holding a wildcard is loaded literally" 1 \
    "$shtar" check --config "$tmp/wildb-config.lisp" --backend-dir "$wildb"
expect_in "$tmp/out" "from-wild-backend" "and the backend in that directory is loaded"

# ---- a final component with a dot is one name, not a name and a type ------
dottedcfg="$tmp/cfg.d"
mkdir -p "$dottedcfg"
printf '(defbackend envprobe :check "printf %%s \\"$SHTAR_DIR\\" > \\"%s\\"" :apply "true" :revert "true")\n(envprobe "x")\n(dir "~/dotted-config-dir")\n' \
    "$tmp/seen-shtar-dir" > "$dottedcfg/config.lisp"
invariant "a --dir with a dotted final component is read literally" 1 "$shtar" check --dir "$dottedcfg"
expect_in "$tmp/out" "dotted-config-dir" "and the config in that directory is read"
expect_in "$tmp/seen-shtar-dir" "$dottedcfg" "and SHTAR_DIR keeps the dotted directory"

dottedlib="$tmp/l.ib"
mkdir -p "$dottedlib"
printf '(dir "~/from-dotted-lib")\n' > "$dottedlib/extmod.lisp"
printf '(include "extmod")\n' > "$dottedcfg/include.lisp"
invariant "a --lib-dir with a dotted final component is searched literally" 1 \
    "$shtar" check --config "$dottedcfg/include.lisp" --lib-dir "$dottedlib"
expect_in "$tmp/out" "from-dotted-lib" "and the module in that directory is found"

dottedb="$tmp/back.ends"
mkdir -p "$dottedb"
cp "$root/backends/dir.lisp" "$dottedb/"
printf '(dir "~/from-dotted-backend")\n' > "$tmp/dottedb-config.lisp"
invariant "a --backend-dir with a dotted final component is loaded literally" 1 \
    "$shtar" check --config "$tmp/dottedb-config.lisp" --backend-dir "$dottedb"
expect_in "$tmp/out" "from-dotted-backend" "and the backend in that directory is loaded"

dottedinit="$tmp/ini.t"
invariant "init into a directory with a dotted final component" 0 "$shtar" init "$dottedinit"
if [ -f "$dottedinit/config.lisp" ]; then ok "and the config lands at the dotted directory"; else bad "and the config lands at the dotted directory"; fi

use_home wildrecord
wildrec="$tmp/record*one.sexp"
printf '(dir "~/wild-record-dir")\n' > "$tmp/wildrec-config.lisp"
invariant "a --record path holding a wildcard is written literally" 0 \
    "$shtar" sync --config "$tmp/wildrec-config.lisp" --record "$wildrec"
if [ -f "$wildrec" ]; then ok "and the record is at the literal name"; else bad "and the record is at the literal name"; fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
