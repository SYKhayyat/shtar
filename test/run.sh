#!/bin/sh
# End-to-end: real statements, fake backends, a throwaway HOME.
# No root, no network, nothing touched outside $tmp.
set -u

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
shtar=$root/shtar
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
home=$tmp/home
cfg=$tmp/cfg
mkdir -p "$home" "$cfg/backends"
export HOME=$home SHTAR_DIR=$cfg
unset XDG_CONFIG_HOME

pass=0
fail=0
ok()  { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; }

# run VERB... -> sets $code and $out
run() {
    out=$("$shtar" "$@" 2>&1)
    code=$?
}

expect_code() {   # label expected
    if [ "$code" = "$2" ]; then ok "$1"; else bad "$1 (exit $code, wanted $2)"; printf '%s\n' "$out" | head -5; fi
}
expect_in() {     # label needle
    if printf '%s' "$out" | grep -qF -- "$2"; then ok "$1"; else bad "$1 (no '$2')"; printf '%s\n' "$out" | head -5; fi
}
expect_not_in() {
    if printf '%s' "$out" | grep -qF -- "$2"; then bad "$1 (found '$2')"; else ok "$1"; fi
}
expect_file()     { if [ -e "$2" ]; then ok "$1"; else bad "$1 ($2 missing)"; fi }
expect_file_in()  { if grep -qF -- "$3" "$2" 2>/dev/null; then ok "$1"; else bad "$1 ($3 not in $2)"; cat "$2" 2>/dev/null; fi }
expect_no_file()  { if [ -e "$2" ]; then bad "$1 ($2 still there)"; else ok "$1"; fi }
expect_lines() {  # label file count
    n=$(wc -l < "$2" 2>/dev/null || echo 0)
    if [ "$n" -eq "$3" ]; then ok "$1"; else bad "$1 ($n lines in $2, wanted $3)"; cat "$2" 2>/dev/null; fi
}

### backends ---------------------------------------------------------------

cat > "$cfg/backends/mark.lisp" <<'LISP'
(defbackend mark
  :check  "test -f \"$HOME/marks/{1}\""
  :apply  "mkdir -p \"$HOME/marks\" && echo {1} >> \"$HOME/apply.log\" && : > \"$HOME/marks/{1}\""
  :revert "rm -f \"$HOME/marks/{1}\"")
LISP

cat > "$cfg/backends/slow-a.lisp" <<'LISP'
(defbackend slow-a
  :check "false"
  :apply "sleep 0.4")
LISP

cat > "$cfg/backends/slow-b.lisp" <<'LISP'
(defbackend slow-b
  :check "false"
  :apply "sleep 0.4")
LISP

cat > "$cfg/backends/first.lisp" <<'LISP'
(defbackend first
  :check "false"
  :apply "echo a >> \"$HOME/order.log\"")
LISP

cat > "$cfg/backends/second.lisp" <<'LISP'
(defbackend second
  :after (first)
  :check "false"
  :apply "echo b >> \"$HOME/order.log\"")
LISP

cat > "$cfg/backends/batch.lisp" <<'LISP'
(defbackend batch
  :once t
  :check "false"
  :apply "echo batch >> \"$HOME/batch.log\"")
LISP

cat > "$cfg/backends/pool.lisp" <<'LISP'
(defbackend pool
  :check  "test -f \"$HOME/pool/{1}\""
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/{1}\""
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/{1}\"")
LISP

cat > "$cfg/backends/pipe.lisp" <<'LISP'
(defbackend pipe
  :run "sh \"$SHTAR_DIR/backends/pipe.sh\"")
LISP
cp "$root/backends/pipe.sh" "$cfg/backends/pipe.sh"

### check is a probe, sync acts --------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "one")
(mark "two")
LISP

run check
expect_code "check on a clean machine exits 1" 1
expect_in   "check names what is missing" "[ -- ]"

run sync
expect_code "sync succeeds" 0
expect_file "sync made the first thing" "$home/marks/one"
expect_file "sync made the second thing" "$home/marks/two"
expect_lines "sync applied each statement once" "$home/apply.log" 2

run check
expect_code "check is satisfied afterwards" 0
expect_in   "check reports ok" "[ ok ]"

run sync
expect_lines "a second sync changed nothing" "$home/apply.log" 2

### absent ----------------------------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(absent (mark "one"))
LISP

run check
expect_code "absent is unsatisfied while the thing is there" 1
run sync
expect_no_file "absent removed it" "$home/marks/one"
run check
expect_code "absent is satisfied once gone" 0
expect_in   "absent reads as ok" "[ ok ]"

### emit ------------------------------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "three")
(absent (mark "two"))
LISP

run emit sh
expect_code "emit exits 0" 0
expect_in   "emit guards an apply with its check" "if ! {"
expect_in   "emit inverts an absent statement" "then rm -f"

### a broken file says where ----------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "fine")
(nosuchbackend "x")
LISP

run check
expect_code "an unknown verb is a config error" 2
expect_in   "the error names the file and line" "config.lisp:2"
expect_in   "the error names the backend" "nosuchbackend"

cat > "$cfg/config.lisp" <<'LISP'
(mark one)
LISP

run check
expect_code "an evaluated argument that is unbound is a config error" 2
expect_in   "and the error explains quoting" "quote"

### include ---------------------------------------------------------------

cat > "$cfg/more.lisp" <<'LISP'
(mark "four")
LISP
cat > "$cfg/config.lisp" <<'LISP'
(mark "three")
(include "more.lisp")
LISP

run check
expect_code "include contributes statements" 1
n=$(printf '%s' "$out" | grep -c "^\[" || true)
if [ "$n" = "2" ]; then ok "include added exactly one statement"; else bad "include produced $n result lines, wanted 2"; fi

cat > "$cfg/config.lisp" <<'LISP'
(include "config.lisp")
LISP
run check
expect_code "a file that includes itself is an error, not a hang" 2
expect_in   "and it says so" "includes itself"

### parallel across backends, serial within one ---------------------------

cat > "$cfg/config.lisp" <<'LISP'
(slow-a "1")
(slow-b "1")
LISP
# One backend, to measure startup and a single sleep.
cat > "$cfg/config.lisp" <<'LISP'
(slow-a "1")
LISP
start=$(date +%s%N)
run sync
end=$(date +%s%N)
one=$(( (end - start) / 1000000 ))

cat > "$cfg/config.lisp" <<'LISP'
(slow-a "1")
(slow-b "1")
LISP
start=$(date +%s%N)
run sync
end=$(date +%s%N)
two=$(( (end - start) / 1000000 ))
expect_code "two slow backends sync" 0
# Parallel means the second backend costs nearly nothing on top of the first.
if [ "$two" -lt $(( one + 400 )) ]; then
    ok "backends ran in parallel (one=${one}ms, two=${two}ms)"
else
    bad "backends ran one after the other (one=${one}ms, two=${two}ms)"
fi

### :after ----------------------------------------------------------------

rm -f "$home/order.log"
cat > "$cfg/config.lisp" <<'LISP'
(second "x")
(first "x")
LISP
run sync
expect_code ":after sync succeeds" 0
if [ "$(cat "$home/order.log" 2>/dev/null | tr -d '\n')" = "ab" ]; then
    ok ":after overrode the file order"
else
    bad ":after did not order the backends: $(cat "$home/order.log" 2>/dev/null | tr -d '\n')"
fi

### :once -----------------------------------------------------------------

rm -f "$home/batch.log"
cat > "$cfg/config.lisp" <<'LISP'
(batch "a")
(batch "b")
(batch "c")
LISP
run sync
expect_code ":once sync succeeds" 0
expect_lines ":once made one call for three statements" "$home/batch.log" 1

### the canonical :run form ----------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(pipe "alpha")
LISP
run check
expect_code "a :run backend probes" 1
run sync
expect_code "a :run backend applies" 0
run check
expect_code "and is idempotent" 0

### prune -----------------------------------------------------------------

mkdir -p "$home/pool"
: > "$home/pool/alpha"
: > "$home/pool/beta"
cat > "$cfg/config.lisp" <<'LISP'
(pool "alpha")
LISP
run sync
expect_file "prune does not remove anything without --prune" "$home/pool/beta"
run sync --prune
expect_code "sync --prune succeeds" 0
expect_file "prune kept the declared item" "$home/pool/alpha"
expect_no_file "prune removed the undeclared item" "$home/pool/beta"
expect_in   "prune reports the removal" "rm"

### adopt -----------------------------------------------------------------

run adopt pool
expect_code "adopt exits 0" 0
expect_in   "adopt prints a statement for what exists" '(pool "alpha")'

### the shipped backends, for real ----------------------------------------

cp "$root/backends/dir.lisp" "$root/backends/symlink.lisp" "$root/backends/file.lisp" "$cfg/backends/"
printf 'content\n' > "$tmp/source.txt"
cat > "$cfg/config.lisp" <<LISP
(dir "$home/real/data")
(symlink "$tmp/source.txt" "$home/real/link")
(file "$tmp/source.txt" "$home/real/copy")
LISP

run check
expect_code "the shipped backends report what is missing" 1
run sync
expect_code "the shipped backends converge" 0
if [ -d "$home/real/data" ] && [ -L "$home/real/link" ] && [ -f "$home/real/copy" ]; then
    ok "dir, symlink and file did what they say"
else
    bad "a shipped backend did not act"
fi
run check
expect_code "and converge to nothing to do" 0
expect_not_in "no change is reported on the second run" "[chg ]"
printf 'changed\n' > "$tmp/source.txt"
run sync
expect_code "editing the source reconverges" 0
expect_in "a changed copy is a change" "[chg ]"

### ordering mistakes and :parallel ---------------------------------------

cat > "$cfg/backends/ring-a.lisp" <<'LISP'
(defbackend ring-a :after (ring-b) :check "false" :apply "true")
LISP
cat > "$cfg/backends/ring-b.lisp" <<'LISP'
(defbackend ring-b :after (ring-a) :check "false" :apply "true")
LISP
printf '(ring-a "x")\n(ring-b "x")\n' > "$cfg/config.lisp"
run sync
expect_code "a circular :after is refused" 2
expect_in   "and it names the cycle" "circular"

cat > "$cfg/backends/wide.lisp" <<'LISP'
(defbackend wide :parallel t :check "false" :apply "sleep 0.4")
LISP
printf '(wide "1")\n' > "$cfg/config.lisp"
start=$(date +%s%N); run sync; end=$(date +%s%N)
wide_one=$(( (end - start) / 1000000 ))
printf '(wide "1")\n(wide "2")\n' > "$cfg/config.lisp"
start=$(date +%s%N); run sync; end=$(date +%s%N)
wide_two=$(( (end - start) / 1000000 ))
expect_code ":parallel sync succeeds" 0
if [ "$wide_two" -lt $(( wide_one + 300 )) ]; then
    ok ":parallel ran one backend's statements together (one=${wide_one}ms, two=${wide_two}ms)"
else
    bad ":parallel did not overlap (one=${wide_one}ms, two=${wide_two}ms)"
fi

### the command line itself -----------------------------------------------

run backends
expect_code "backends lists them" 0
expect_in   "and names one" "mark"

run --help
expect_code "--help exits 0" 0
expect_in   "and explains the contract" "action word"

run nonsense
expect_code "an unknown verb is refused" 2

### --jobs ----------------------------------------------------------------

printf '(slow-a "1")\n(slow-b "1")\n' > "$cfg/config.lisp"
start=$(date +%s%N); run sync --jobs 1; end=$(date +%s%N)
serial=$(( (end - start) / 1000000 ))
start=$(date +%s%N); run sync --jobs 2; end=$(date +%s%N)
parallel=$(( (end - start) / 1000000 ))
expect_code "--jobs 1 syncs" 0
if [ "$serial" -gt $(( parallel + 250 )) ]; then
    ok "--jobs 1 really did serialize (${serial}ms vs ${parallel}ms)"
else
    bad "--jobs 1 did not serialize (${serial}ms vs ${parallel}ms)"
fi

### a backend file that will not read ------------------------------------

printf '(defbackend broken :check "true"\n' > "$cfg/backends/broken.lisp"
printf '(broken "x")\n' > "$cfg/config.lisp"
run check
expect_code "a broken backend file is a config error" 2
expect_in   "and the error names the file" "broken.lisp:1"
rm -f "$cfg/backends/broken.lisp"

### bad options and bad statements ----------------------------------------

run check --jobs notanumber
expect_code "a --jobs that is not a number is refused" 2
expect_in   "and says so" "positive whole number"
run check --config
expect_code "an option without a value is refused" 2
expect_in   "and names the option" "--config needs a value"

cat > "$cfg/backends/toofew.lisp" <<'LISP'
(defbackend toofew :check "false" :apply "echo {3}")
LISP
printf '(toofew "onlyone")\n' > "$cfg/config.lisp"
run sync
expect_code "a statement that cannot become a command fails, it does not abort the run" 1
expect_in   "and the failure names the config line" "config.lisp:1"
expect_in   "and the reason" "placeholder {3}"
rm -f "$cfg/backends/toofew.lisp"

### renderers -------------------------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "five")
(absent (mark "two"))
LISP

run emit sh
expect_code "emit sh" 0
expect_in   "emit sh guards the apply" "if ! {"

"$shtar" emit sexp > "$tmp/roundtrip.lisp" 2>/dev/null
code=$?
out=$(cat "$tmp/roundtrip.lisp")
expect_code "emit sexp" 0
expect_in   "emit sexp writes a config form" '(mark "five")'
expect_in   "emit sexp keeps the inversion" "(absent (mark"
run check --config "$tmp/roundtrip.lisp"
expect_code "the emitted sexp reads back as the same config" 1
n=$(printf '%s' "$out" | grep -c "^\[" || true)
if [ "$n" = "2" ]; then ok "and has the same two statements"; else bad "round trip produced $n statements"; fi

run emit json
expect_code "emit json" 0
expect_in   "emit json names the backend" '"backend":"mark"'
expect_in   "emit json marks the inversion" '"absent":true'

cat > "$cfg/config.lisp" <<'LISP'
(mark "six")

(defrenderer markdown (statements)
  (with-output-to-string (out)
    (format out "# what shall be~%")
    (dolist (s statements)
      (format out "- ~a ~{~a~^ ~}~%" (statement-backend s) (statement-args s)))))
LISP
run emit markdown
expect_code "a renderer defined in the config is callable" 0
expect_in   "and produces its own format" "# what shall be"
expect_in   "and sees the statements" "- mark six"

run emit nope
expect_code "an unknown format is refused" 2
expect_in   "and the error lists what exists" "sh"

### the rest of the surface is open too -----------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "seven")

(defun report-paths (&optional (prefix "path"))
  (format nil "~a: ~{~a~^, ~}" prefix
          (mapcar (lambda (s) (statement-backend s)) (statements))))

(defreporter tally (results stream)
  (format stream "~a ok / ~a missing~%"
          (count :ok results :key #'result-state)
          (count :missing results :key #'result-state)))
LISP

run report-paths
expect_code "a function from the config is callable by name" 0
expect_in   "and its string is printed" "path: mark"
run report-paths "verbs"
expect_in   "and it is given the rest of the command line" "verbs: mark"
run no-such-function
expect_code "a word that is neither a verb nor a function is refused" 2
expect_in   "and says which" "defines no function by that name"

run check --format json
expect_code "check --format json (exit 1: the statement is still missing)" 1
expect_in   "check json has results" '"results":'
expect_in   "check json has counts" '"counts":'
run check --format tally
expect_code "a reporter defined in the config is callable" 1
expect_in   "and produces its own shape" "0 ok / 1 missing"
run check --format nope
expect_code "an unknown report format is refused" 2
expect_in   "and lists what exists" "human"

# a second backend directory shadows the first
mkdir -p "$tmp/shadow"
cat > "$tmp/shadow/mark.lisp" <<'LISP'
(defbackend mark
  :check  "test -f \"$HOME/shadow/{1}\""
  :apply  "mkdir -p \"$HOME/shadow\" && : > \"$HOME/shadow/{1}\"")
LISP
run sync --backend-dir "$cfg/backends:$tmp/shadow"
expect_code "a search path syncs" 0
expect_file "the later backend directory won" "$home/shadow/seven"

# a config that came in on standard input
printf '(mark "fromstdin")\n' > "$tmp/piped.lisp"
out=$(cat "$tmp/piped.lisp" | "$shtar" check --config - 2>&1)
code=$?
expect_code "a config can be read from stdin" 1
expect_in   "and it is read" "fromstdin"

### policies: the opinions the engine no longer holds for you -------------

cat > "$cfg/backends/tries.lisp" <<'LISP'
(defbackend tries
  :retry 4
  :check "test -f \"$HOME/ok\""
  :apply "n=$(cat \"$HOME/tries\" 2>/dev/null || echo 0); n=$((n+1)); echo $n > \"$HOME/tries\"; [ \"$n\" -ge 3 ] && : > \"$HOME/ok\"")
LISP
printf '(tries "x")\n' > "$cfg/config.lisp"
run sync
expect_code "a backend that fails twice and succeeds runs" 0
expect_in   ":retry allowed the retries" "attempt 3"
expect_file "and it did eventually apply" "$home/ok"

cat > "$cfg/backends/guarded.lisp" <<'LISP'
(defbackend guarded
  :check "false"
  :apply ": > \"$HOME/should-not-exist\""
  :when  not-this-machine)
LISP
cat > "$cfg/config.lisp" <<'LISP'
(guarded "x")

(defun not-this-machine (statement)
  (declare (ignore statement))
  nil)
LISP
run sync
expect_code "a statement :when declines is not a failure" 0
expect_in   "and is reported as skipped" "[skip]"
expect_no_file "and nothing was run for it" "$home/should-not-exist"

cat > "$cfg/config.lisp" <<'LISP'
(guarded "x")
LISP
run sync
expect_code ":when naming an undefined function is a config error" 1
expect_in   "and says what is missing" "defines no such function"

cat > "$cfg/backends/halt.lisp" <<'LISP'
(defbackend halt
  :check "false"
  :apply "false"
  :on-failure stop-it)
LISP
cat > "$cfg/config.lisp" <<'LISP'
(halt "one")
(halt "two")

(defun stop-it (statement result)
  (declare (ignore statement result))
  :stop)
LISP
run sync
expect_code ":on-failure :stop syncs and reports" 1
expect_in   "the first statement failed" "[FAIL]"
expect_in   "the second was skipped rather than run" "not attempted"

### hooks ------------------------------------------------------------------

cat > "$cfg/backends/mk.lisp" <<'LISP'
(defbackend mk
  :check "test -f \"$HOME/made/{1}\""
  :apply "mkdir -p \"$HOME/made\" && : > \"$HOME/made/{1}\"")
LISP
cat > "$cfg/config.lisp" <<'LISP'
(mk "a")
(mk "b")

(add-hook :statement-changed 'record-change)
(add-hook :sync-finished 'record-end)

(defun record-change (statement detail)
  (declare (ignore detail))
  (with-open-file (s (merge-pathnames "events.log" (concatenate 'string (sb-ext:posix-getenv "HOME") "/"))
                     :direction :output :if-exists :append :if-does-not-exist :create)
    (format s "changed: ~a~%" (statement-backend statement))))

(defun record-end (results)
  (with-open-file (s (merge-pathnames "events.log" (concatenate 'string (sb-ext:posix-getenv "HOME") "/"))
                     :direction :output :if-exists :append :if-does-not-exist :create)
    (format s "finished: ~a result(s)~%" (length results))))

(defun list-hooks () (format nil "~{~a~^, ~}" (hook-names)))
LISP
run sync
expect_code "a sync with hooks runs" 0
expect_lines "each change was announced, and the end once" "$home/events.log" 3
expect_file_in "the change hook saw the statement" "$home/events.log" "changed: mk"
expect_file_in "the end hook saw the results" "$home/events.log" "finished: 2 result(s)"

run list-hooks
expect_code "the hook names are visible from the config" 0
expect_in   "and they are the ones attached" "statement-changed"

### a backend that is a Lisp function -------------------------------------

cat > "$cfg/backends/note.lisp" <<'LISP'
(defbackend note
  :lisp (lambda (action args)
          (let ((path (merge-pathnames
                       (concatenate 'string "notes/" (arg-string (cl:first args)))
                       (concatenate 'string (home) "/"))))
            (ecase action
              (:check  (and (probe-file path) t))
              (:apply  (ensure-directories-exist path)
                       (with-open-file (s path :direction :output :if-exists :supersede)
                         (format s "~a~%" (cl:first args)))
                       t)
              (:revert (ignore-errors (delete-file path)) t)
              (:list   (mapcar (lambda (p) (pathname-name p))
                               (directory (merge-pathnames
                                           "notes/*.*"
                                           (concatenate 'string (home) "/")))))))))
LISP
cat > "$cfg/config.lisp" <<'LISP'
(note "alpha")
(note "beta")
LISP

run check
expect_code "a Lisp backend probes" 1
run sync
expect_code "a Lisp backend applies" 0
expect_file "it made the first thing" "$home/notes/alpha"
expect_file "and the second" "$home/notes/beta"
run check
expect_code "and it is idempotent" 0

# The point of this tier: no process per statement. Run the same sync with an
# empty PATH, where no shell command can run at all.
interpreter=$(command -v sbcl)
out=$(PATH=/nonexistent "$interpreter" --noinform --non-interactive --disable-debugger \
          --load "$root/run.lisp" -- check 2>&1)
code=$?
expect_code "a Lisp backend needs no shell to probe" 0
expect_in   "and reports ok" "[ ok ]"

printf '(dir "%s/should-fail")\n' "$home" > "$cfg/config.lisp"
out=$(PATH=/nonexistent "$interpreter" --noinform --non-interactive --disable-debugger \
          --load "$root/run.lisp" -- sync --backend-dir "$root/backends" 2>&1)
code=$?
expect_code "a command backend still needs a shell, and says so" 1
expect_in   "and the failure is the missing command" "not found"

cat > "$cfg/config.lisp" <<'LISP'
(note "alpha")
(note "beta")
LISP
run emit sh
expect_in   "emit refuses to pretend a Lisp backend has a shell form" "has no shell form"

: > "$home/notes/gamma"
run sync --prune
expect_code "a Lisp backend can be pruned" 0
expect_no_file "and prune removed what the list said was there" "$home/notes/gamma"
expect_file "and kept what the config declares" "$home/notes/alpha"

cat > "$cfg/backends/slowpoke.lisp" <<'LISP'
(defbackend slowpoke
  :timeout 0.3
  :lisp (lambda (action args) (declare (ignore action args)) (sleep 5) t))
LISP
printf '(slowpoke "x")\n' > "$cfg/config.lisp"
run sync
expect_code "a Lisp backend over :timeout fails instead of hanging" 1
expect_in   "and says it timed out" "timed out after 0.3"

printf '(dir "%s/slow")\n(absent (dir "%s/slow"))\n' "$home" "$home" > "$cfg/nowhere.lisp"
cat > "$cfg/backends/slow-shell.lisp" <<'LISP'
(defbackend slow-shell
  :timeout 0.3
  :check "false"
  :apply "sleep 5")
LISP
printf '(slow-shell "x")\n' > "$cfg/config.lisp"
start=$(date +%s%N)
run sync
end=$(date +%s%N)
ms=$(( (end - start) / 1000000 ))
expect_code "a command backend over :timeout fails rather than hanging" 1
expect_in   "and says so" "timed out"
if [ "$ms" -lt 3000 ]; then ok "and it was killed (${ms}ms, not 5s)"; else bad "the timeout did not kill it (${ms}ms)"; fi

cat > "$cfg/backends/both.lisp" <<'LISP'
(defbackend both
  :lisp (lambda (action args) (declare (ignore action args)) t)
  :check "true")
LISP
printf '(both "x")\n' > "$cfg/config.lisp"
run check
expect_code "a backend cannot be both a function and a command" 2
expect_in   "and the error says so" "one or the other"

### summary ---------------------------------------------------------------

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
