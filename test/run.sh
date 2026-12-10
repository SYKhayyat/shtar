#!/bin/sh
# End-to-end: real statements, fake backends, a throwaway HOME.
# No root, no network, nothing touched outside $tmp.
set -u

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
SHTAR=$root/shtar
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cfg=$tmp/cfg
mkdir -p "$cfg/backends"
SHTAR_DIR=$cfg
export SHTAR_DIR
unset XDG_CONFIG_HOME XDG_STATE_HOME   # the record must land in the throwaway HOME

. "$root/test/lib.sh"

sections=0

# A HOME and a backend directory per section, so nothing a section creates -- a
# file, a fixture, a deliberately broken backend -- can reach the next one.
reset_home() {
    sections=$((sections + 1))
    home=$tmp/home.$sections
    mkdir -p "$home"
    export HOME=$home
}

reset_backends() {
    rm -rf "$cfg/backends"
    mkdir -p "$cfg/backends"
    cp "$root"/backends/*.lisp "$cfg/backends/"
    cp "$root"/backends/pipe.sh "$cfg/backends/pipe.sh"
    cat > "$cfg/backends/mark.lisp" <<'LISP'
(defbackend mark
  :check  "test -f \"$HOME/marks/{1}\""
  :apply  "mkdir -p \"$HOME/marks\" && echo {1} >> \"$HOME/apply.log\" && : > \"$HOME/marks/{1}\""
  :revert "rm -f \"$HOME/marks/{1}\"")
LISP
}

# Every section starts from a clean HOME and a clean backend directory.
section() { reset_home; reset_backends; }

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

section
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

section
### absent ----------------------------------------------------------------

mkdir -p "$home/marks" && : > "$home/marks/one"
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

section
### emit ------------------------------------------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "three")
(absent (mark "two"))
LISP

run emit sh
expect_code "emit exits 0" 0
expect_in   "emit guards an apply with its check" "if ! {"
expect_in   "emit inverts an absent statement" "then rm -f"

section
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

section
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

section
### parallel across backends, serial within one ---------------------------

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

section
### :after ----------------------------------------------------------------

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

section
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

section
### prune -----------------------------------------------------------------

cat > "$cfg/backends/pool.lisp" <<'LISP'
(defbackend pool
  :check  "test -f \"$HOME/pool/{1}\""
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/{1}\""
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/{1}\"")
LISP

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

section
### adopt -----------------------------------------------------------------

cat > "$cfg/backends/pool.lisp" <<'LISP'
(defbackend pool
  :check  "test -f \"$HOME/pool/{1}\""
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/{1}\""
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/{1}\"")
LISP
mkdir -p "$home/pool" && : > "$home/pool/alpha"

run adopt pool
expect_code "adopt exits 0" 0
expect_in   "adopt prints a statement for what exists" '(pool "alpha")'

section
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

section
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

section
### the command line itself -----------------------------------------------

run backends
expect_code "backends lists them" 0
expect_in   "and names one" "mark"

run --help
expect_code "--help exits 0" 0
expect_in   "and explains the contract" "action word"

run nonsense
expect_code "an unknown verb is refused" 2

section
### the rest of the surface is open too -----------------------------------

cat > "$cfg/config.lisp" <<'LISP'
(mark "seven")

(defun report-paths (&optional (prefix "path"))
  (format nil "~a: ~{~a~^, ~}" prefix
          (mapcar (lambda (s) (statement-backend s)) (statements))))

(defun check-tally ()
  (let ((results (check-all (statements))))
    (format nil "~a ok / ~a missing"
            (count :ok results :key #'result-state)
            (count :missing results :key #'result-state))))
LISP

run report-paths
expect_code "a function from the config is callable by name" 0
expect_in   "and its string is printed" "path: mark"
run report-paths "verbs"
expect_in   "and it is given the rest of the command line" "verbs: mark"
run no-such-function
expect_code "a word that is neither a verb nor a function is refused" 2
expect_in   "and says which" "defines no function by that name"

run check-tally
expect_code "a report written in the config is a command" 0
expect_in   "and it reads the results" "0 ok / 1 missing"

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
out=$(cat "$tmp/piped.lisp" | "$SHTAR" check --config - 2>&1)
code=$?
expect_code "a config can be read from stdin" 1
expect_in   "and it is read" "fromstdin"

section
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

section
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
# --no-record: this section's earlier syncs are not this test's subject
run sync --no-record
expect_code "a sync with hooks runs" 0
expect_lines "each change was announced, and the end once" "$home/events.log" 3
expect_file_in "the change hook saw the statement" "$home/events.log" "changed: mk"
expect_file_in "the end hook saw the results" "$home/events.log" "finished: 2 result(s)"

run list-hooks
expect_code "the hook names are visible from the config" 0
expect_in   "and they are the ones attached" "statement-changed"

section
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
rm -f "$cfg/backends/both.lisp"

section
### every function-valued key takes an inline lambda ----------------------

cat > "$cfg/backends/anon.lisp" <<'LISP'
(defbackend anon
  :check  "test -f \"$HOME/anon\""
  :apply  ": > \"$HOME/anon\""
  :when   (lambda (statement) (declare (ignore statement)) t)
  :on-failure (lambda (statement result) (declare (ignore statement result)) :stop)
  :lisp   nil)
LISP
cat > "$cfg/config.lisp" <<'LISP'
(anon "x")

(add-hook :statement-changed
          (lambda (statement detail)
            (declare (ignore detail))
            (with-open-file (s (merge-pathnames "anon.log" (concatenate 'string (home) "/"))
                               :direction :output :if-exists :append
                               :if-does-not-exist :create)
              (format s "~a~%" (statement-backend statement)))))
LISP
out=$("$SHTAR" sync 2>&1)
code=$?
expect_code "a backend with inline lambdas for every function key syncs" 0
expect_file "and applies" "$home/anon"
expect_file_in "and the inline hook heard it" "$home/anon.log" "anon"

# an inline lambda in :lisp, with no command at all
cat > "$cfg/backends/inline-lisp.lisp" <<'LISP'
(defbackend inline-lisp
  :lisp (lambda (action args)
          (ecase action
            (:check (probe-file (concatenate 'string (home) "/inline-lisp")))
            (:apply (with-open-file (s (concatenate 'string (home) "/inline-lisp")
                                       :direction :output :if-exists :supersede)
                      (format s "~a~%" (length args)))
                    t))))
LISP
printf '(inline-lisp "one" "two")\n' > "$cfg/config.lisp"
out=$(PATH=/nonexistent "$(command -v sbcl)" --noinform --non-interactive \
        --disable-debugger --load "$root/run.lisp" -- sync 2>&1)
code=$?
expect_code "an inline :lisp backend syncs with no shell at all" 0
expect_file "and it ran" "$home/inline-lisp"

section
### the record: deleting a line takes back out what shtar put in -----------

mkdir -p "$home/marks"
: > "$home/marks/preexisting"
cat > "$cfg/config.lisp" <<'LISP'
(mark "kept")
(mark "dropped")
(mark "preexisting")
LISP
run sync
expect_code "a sync with a record runs" 0
expect_file "the record is written outside the config dir" "$home/.local/state/shtar/record.sexp"
expect_file_in "what shtar installed is owned" "$home/.local/state/shtar/record.sexp" '"dropped") :OWNED T'
if grep -F '"preexisting"' "$home/.local/state/shtar/record.sexp" | grep -qF OWNED; then
    bad "something already there is not claimed"
else ok "something already there is not claimed"; fi

printf '(mark "kept")\n' > "$cfg/config.lisp"
run check
expect_code "check counts a line that is gone as unsatisfied" 1
expect_in   "and names it" "[orph]"
expect_file "check removes nothing" "$home/marks/dropped"

run emit sh
expect_in "emit sh carries the removal too" "no longer in the file; shtar installed it"

run sync
expect_code "sync removes what is no longer declared" 0
expect_in   "and reports it as removed" "[rm  ]"
expect_no_file "the line's thing is gone" "$home/marks/dropped"
expect_file "a still-declared thing stays" "$home/marks/kept"
expect_file "what shtar never installed is left alone" "$home/marks/preexisting"
out=$(cat "$home/.local/state/shtar/record.sexp")
expect_not_in "and it is no longer recorded" '"dropped"'

run check
expect_code "a second check is clean" 0

# two configs on one machine do not revert each other
printf '(mark "other")\n' > "$tmp/other.lisp"
run sync --config "$tmp/other.lisp"
expect_file "another config installs its own" "$home/marks/other"
expect_file "without touching the first config's" "$home/marks/kept"
run sync
expect_file "and the first config's sync leaves the other's alone" "$home/marks/other"

# --no-record means deleting a line only stops managing it
printf '(mark "unrecorded")\n' > "$cfg/config.lisp"
run sync --no-record
printf '(mark "kept")\n' > "$cfg/config.lisp"
run sync
expect_file "a --no-record install is never removed" "$home/marks/unrecorded"

# a config read from stdin has nothing to come back to, so it records nothing
out=$(printf '(mark "piped")\n' | "$SHTAR" sync --config - 2>&1)
run sync
expect_file "a piped config's install is never removed" "$home/marks/piped"

# ABSENT drops the entry too
printf '(mark "temp")\n(mark "kept")\n' > "$cfg/config.lisp"
run sync
printf '(absent (mark "temp"))\n(mark "kept")\n' > "$cfg/config.lisp"
run sync
expect_no_file "absent removes" "$home/marks/temp"
out=$(cat "$home/.local/state/shtar/record.sexp")
expect_not_in "and the record forgets it" '"temp"'

# a backend that cannot revert: left in place, forgotten, said so
cat > "$cfg/backends/oneway.lisp" <<'LISP'
(defbackend oneway
  :check "test -f \"$HOME/oneway\""
  :apply ": > \"$HOME/oneway\"")
LISP
printf '(oneway "x")\n' > "$cfg/config.lisp"
run sync
printf '\n' > "$cfg/config.lisp"
run sync
expect_in   "a backend with no revert is forgotten, not failed" "[forg]"
expect_code "and that is not a failure" 0
expect_file "and the thing stays" "$home/oneway"
run sync
expect_not_in "and it is forgotten once" "[forg]"

# a corrupt record stops shtar rather than letting it guess
printf '(:config "x" :entries (' > "$home/.local/state/shtar/record.sexp"
run sync
expect_code "an unreadable record is the machine refusing" 3
expect_in   "and says how out" "--no-record"
rm -f "$home/.local/state/shtar/record.sexp"

# *read-eval* is off: a planted #. does not run
printf '(:config #.(progn (with-open-file (s "%s/pwned" :direction :output) s) "x") :entries ())\n' \
    "$home" > "$home/.local/state/shtar/record.sexp"
run check
expect_no_file "a record cannot run code" "$home/pwned"
rm -f "$home/.local/state/shtar/record.sexp"

section
### locks: what a statement resolved to, if its backend says --------------

cat > "$cfg/backends/ver.lisp" <<'LISP'
(defbackend ver
  :check  "test -f \"$HOME/ver/{1}\""
  :apply  "mkdir -p \"$HOME/ver\" && v=$SHTAR_LOCK && [ -n \"$v\" ] || v=1.0; echo $v > \"$HOME/ver/{1}\""
  :revert "rm -f \"$HOME/ver/{1}\""
  :lock   "cat \"$HOME/ver/{1}\"")
LISP
cat > "$cfg/backends/fnlock.lisp" <<'LISP'
(defbackend fnlock
  :check "true"
  :lock  (lambda (args) (format nil "fn-~a" (cl:first args))))
LISP
printf '(ver "tool")\n(mark "nolock")\n(fnlock "z")\n' > "$cfg/config.lisp"
run sync
expect_file_in "a :lock template's answer is recorded" "$home/.local/state/shtar/record.sexp" ':LOCK "1.0"'
expect_file_in "a :lock function's answer is recorded" "$home/.local/state/shtar/record.sexp" ':LOCK "fn-z"'
if grep -F '"nolock"' "$home/.local/state/shtar/record.sexp" | grep -qF LOCK; then
    bad "a backend without :lock keeps no lock"
else ok "a backend without :lock keeps no lock"; fi
if grep -F '"fnlock"' "$home/.local/state/shtar/record.sexp" | grep -qF OWNED; then
    bad "a lock on something already true does not claim it"
else ok "a lock on something already true does not claim it"; fi

echo 2.0 > "$home/ver/tool"
run check
expect_code "a changed lock is drift" 1
expect_in   "and says from what to what" "locked at 1.0, now 2.0"
run sync
expect_in   "sync reports the drift" "the record now says 2.0"
run check
expect_code "and the drift is accepted" 0

rm -f "$home/ver/tool"
run sync
expect_file_in "a reinstall is handed the lock as SHTAR_LOCK" "$home/ver/tool" "2.0"

cat > "$cfg/backends/badlock.lisp" <<'LISP'
(defbackend badlock :check "true" :lock t)
LISP
run backends
expect_code ":lock t without :run or :lisp is refused" 2
expect_in   "and says what to write" "Give :lock a template"
rm -f "$cfg/backends/badlock.lisp"

cat > "$cfg/config.lisp" <<'LISP'
(ver "tool")
(defun locks ()
  (format nil "~{~a~^ ~}"
          (loop for e in (record-entries)
                when (getf e :lock)
                  collect (format nil "~a=~a" (cl:first (getf e :args)) (getf e :lock)))))
LISP
run locks
expect_in "a config reads the record: a lockfile is a function you write" "tool=2.0"


section
### forget, one writer, and removal in reverse :after order ----------------

printf '(mark "a")\n' > "$cfg/config.lisp"
run sync
run forget mark a
expect_code "forget runs as a verb" 0
expect_in   "and says it left the thing installed" "forgot mark a"
: > "$cfg/config.lisp"
run sync
expect_code "a forgotten line is not an orphan" 0
expect_file "deleting a forgotten line removes nothing" "$home/marks/a"
run forget mark a
expect_in   "forgetting twice says there is nothing" "nothing recorded"

if command -v flock >/dev/null; then   # util-linux; macOS has none
state=$home/.local/state/shtar
mkdir -p "$state"
flock "$state/record.sexp.lock" sleep 1.5 &
holder=$!
sleep 0.3
printf '(mark "b")\n' > "$cfg/config.lisp"
run sync
expect_code "a second sync while one holds the record is refused" 3
expect_in   "and says why" "another shtar is changing this machine"
expect_no_file "and installs nothing" "$home/marks/b"
wait "$holder"   # killing flock would leave its sleep holding the lock
run sync
expect_code "once it is free, sync runs" 0
else ok "one writer at a time (skipped: no flock command here)"; fi

cat > "$cfg/backends/base.lisp" <<'LISP'
(defbackend base
  :check  "test -f \"$HOME/marks/base-{1}\""
  :apply  "mkdir -p \"$HOME/marks\" && : > \"$HOME/marks/base-{1}\""
  :revert "echo base >> \"$HOME/removed.log\" && rm -f \"$HOME/marks/base-{1}\"")
LISP
cat > "$cfg/backends/onbase.lisp" <<'LISP'
(defbackend onbase
  :after (base)
  :check  "test -f \"$HOME/marks/on-{1}\""
  :apply  "test -f \"$HOME/marks/base-{1}\" && : > \"$HOME/marks/on-{1}\""
  :revert "echo onbase >> \"$HOME/removed.log\" && rm -f \"$HOME/marks/on-{1}\"")
LISP
printf '(base "x")\n(onbase "x")\n' > "$cfg/config.lisp"
run sync
: > "$cfg/config.lisp"
run sync
expect_code "both orphans are removed" 0
if [ "$(tr '\n' ' ' < "$home/removed.log")" = "onbase base " ]; then
    ok "what was put in after something comes out before it"
else bad "removal order (got: $(tr '\n' ' ' < "$home/removed.log"))"; fi


section
### claim: what you installed by hand becomes shtar's to remove ------------
mkdir -p "$home/marks"; : > "$home/marks/byhand"
printf '(mark "byhand")\n' > "$cfg/config.lisp"
run sync
run claim mark byhand
expect_code "claim runs as a verb" 0
expect_in   "and says what it means" "claimed mark byhand"
: > "$cfg/config.lisp"
run sync
expect_no_file "a claimed line, deleted, is removed" "$home/marks/byhand"

section
### :before-sync: the plan, and a veto before anything runs ----------------
cat > "$cfg/config.lisp" <<'LISP'
(mark "planned")
(add-hook :before-sync 'refuse)
(defun refuse (plan)
  (format nil "~a statement~:p planned, ~a missing" (length plan)
          (count :missing plan :key #'result-state)))
LISP
run sync
expect_code "a :before-sync string stops the sync" 3
expect_in   "and the string says why" "1 statement planned, 1 missing"
expect_no_file "nothing was installed" "$home/marks/planned"

section
### lib/: include finds modules; the guard stops a sync that removes too much
cp -r "$root/lib" "$cfg/"
cat > "$cfg/config.lisp" <<'LISP'
(include "guard")
(setf *guard-limit* 1)
(mark "a") (mark "b")
LISP
run sync
expect_code "a guarded sync that removes nothing runs" 0
printf '(include "guard")\n(setf *guard-limit* 1)\n' > "$cfg/config.lisp"
run sync
expect_code "removing two past a limit of one is refused" 3
expect_in   "and the guard says what it would remove" "it would remove 2 things"
expect_file "nothing was removed" "$home/marks/a"
out=$(SHTAR_GUARD=off "$SHTAR" sync 2>&1); code=$?
expect_code "SHTAR_GUARD=off lets one run through" 0
expect_no_file "and that run removed them" "$home/marks/a"
mkdir -p "$home/marks"; : > "$home/marks/keep"
printf '(include "guard")\n(push "mark keep" *protected*)\n(absent (mark "keep"))\n' > "$cfg/config.lisp"
run sync
expect_in   "a protected removal is refused at any count" "which *protected* names"
expect_file "and kept" "$home/marks/keep"
printf '(include "nonesuch")\n' > "$cfg/config.lisp"
run check
expect_code "an include found nowhere is a config error" 2

section
### the record keeps earlier generations; history and rollback are a module
cp -r "$root/lib" "$cfg/"
state=$home/.local/state/shtar
printf '(include "history")\n(mark "a")\n' > "$cfg/config.lisp"
run sync
printf '(include "history")\n(mark "a")\n(mark "b")\n' > "$cfg/config.lisp"
run sync
expect_file "a changed record keeps the one before" "$state/record.sexp.1"
run sync
expect_no_file "a sync that changes nothing writes nothing" "$state/record.sexp.2"
run history
expect_in   "history says what the last change added" "now: +mark b"
run rollback 1
expect_code "rollback runs" 0
expect_no_file "rollback 1 removes what the last change added" "$home/marks/b"
expect_file "and keeps what was there before it" "$home/marks/a"
run rollback 9
expect_in   "a generation not kept is named" "no record 9 kept"
run sync
expect_file "the file wins at the next sync" "$home/marks/b"

section
### edit: add and drop change the file, then sync --------------------------
cp -r "$root/lib" "$cfg/"
printf '(include "edit")\n' > "$cfg/config.lisp"
run add mark c
expect_code "add runs" 0
expect_file_in "add appends the statement to the file" "$cfg/config.lisp" '(mark "c")'
expect_file "and syncs it" "$home/marks/c"
run add mark c
expect_in   "adding it again says so" "is already in"
run drop mark c
expect_code "drop runs" 0
if grep -qF '(mark "c")' "$cfg/config.lisp"; then bad "drop deletes the line"; else ok "drop deletes the line"; fi
expect_no_file "and the sync removes it" "$home/marks/c"
run drop mark zz
expect_in   "dropping a line that is not there says so" "no line"

section
### emit sh is a shell script ------------------------------------------------
# It was not: the sh renderer wrote Lisp comments, so the one artefact meant to
# carry a config to a machine without shtar would not parse there.

cat > "$cfg/config.lisp" <<'LISP'
(mark "nine")
(absent (mark "ten"))
LISP

run emit sh
printf '%s\n' "$out" > "$home/emitted.sh"
if sh -n "$home/emitted.sh" 2>/dev/null; then
    ok "emit sh is valid shell"
else
    bad "emit sh is valid shell"; sh -n "$home/emitted.sh" 2>&1 | head -3
fi
mkdir -p "$home/marks" && : > "$home/marks/ten"
sh "$home/emitted.sh" >/dev/null 2>&1
expect_file    "and running it makes what the file wants" "$home/marks/nine"
expect_no_file "and takes out what it no longer wants" "$home/marks/ten"

section
### :timeout stops the work, not just the waiting ---------------------------
# A manager is a tree: the shell shtar starts is not the install. Killing the
# shell left the install running, to finish after shtar had reported failure.

cat > "$cfg/backends/tree.lisp" <<'LISP'
(defbackend tree
  :timeout 0.3
  :check "false"
  :apply "sh -c 'sleep 2; : > \"$HOME/survived\"'")
LISP
printf '(tree "x")\n' > "$cfg/config.lisp"

run sync
expect_code "a command backend over :timeout fails rather than hanging" 1
expect_in   "and says it timed out" "timed out"
sleep 3
expect_no_file "the command it abandoned was stopped with it" "$home/survived"

section
### a manager this machine does not have is a skip --------------------------
# A config is a thing that travels. Arriving where its manager does not exist is
# not a machine that failed to converge.

cat > "$cfg/backends/ghost.lisp" <<'LISP'
(defbackend ghost
  :check  "ghost-query -q {1}"
  :apply  "ghost-install -y {1}"
  :revert "ghost-remove -y {1}")
LISP
printf '(ghost "x")\n' > "$cfg/config.lisp"

run sync
expect_code "a line for a manager that is not here is a skip" 0
expect_in   "and it says which program is missing" "this machine has no ghost-install"
expect_not_in "and does not claim it installed anything" "[chg ]"
run check
expect_code "check still reports the line as missing" 1

section
### a warning on stderr is not an item --------------------------------------
# :list output is items. dpkg-query warns on stderr, and stderr was merged into
# the list, so --prune tried to remove the warning.

cat > "$cfg/backends/noisy.lisp" <<'LISP'
(defbackend noisy
  :check  "test -f \"$HOME/pool/{1}\""
  :list   "echo 'noisy: warning: something odd' >&2; ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/{1}\"")
LISP
mkdir -p "$home/pool" && : > "$home/pool/keep" && : > "$home/pool/gone"
printf '(noisy "keep")\n' > "$cfg/config.lisp"

run sync --prune
expect_code   "prune runs" 0
expect_not_in "a warning on stderr is not treated as an item" "noisy: warning"
expect_no_file "and the item that really is gone is removed" "$home/pool/gone"
expect_file   "and the declared one is left alone" "$home/pool/keep"

section
### the record is written as it goes ----------------------------------------
# Ctrl-C on a slow manager is how a sync usually ends early. Written once at the
# end, the record forgot everything the run had installed.

cat > "$cfg/backends/wait.lisp" <<'LISP'
(defbackend wait
  :check "false"
  :apply "sleep 5")
LISP
printf '(mark "kept")\n(wait "long")\n' > "$cfg/config.lisp"

( "$SHTAR" sync >/dev/null 2>&1 ) &
pid=$!
sleep 1
kill -9 "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
record=$home/.local/state/shtar/record.sexp
expect_file    "an interrupted sync kept a record" "$record"
expect_file_in "and it holds what was already made true" "$record" 'kept'

section
### Ctrl-C is one line and exit 130 -----------------------------------------

cat > "$cfg/backends/slowstop.lisp" <<'LISP'
(defbackend slowstop
  :check "false"
  :apply "sleep 3; : > \"$HOME/after-interrupt\"")
LISP
printf '(slowstop "x")\n' > "$cfg/config.lisp"

( "$SHTAR" sync >"$home/int.log" 2>&1 ) &
pid=$!
sleep 1
kill -INT "$pid" 2>/dev/null
wait "$pid"
code=$?
if [ "$code" = 130 ]; then ok "an interrupt exits 130"; else bad "an interrupt exits 130 (exit $code)"; fi
if grep -qF "Backtrace" "$home/int.log"; then bad "an interrupt is one line, not a backtrace"; else ok "an interrupt is one line, not a backtrace"; fi
sleep 3
expect_no_file "and the command it was running was stopped" "$home/after-interrupt"

summary
