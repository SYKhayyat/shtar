#!/bin/sh
# End-to-end: real statements, fake backends, a throwaway HOME.
# No root, no network, nothing touched outside $tmp.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)

# A word instead of nothing runs one fence by name, and nothing else. The fences
# (test/fences.sh) ask the same question of every kind the tool ships; the
# sections below are the end-to-end cases.
if [ $# -gt 0 ]; then
    exec sh "$root/test/fences.sh" "$@"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# A run is several hundred shtar calls. The saved image is the same program at
# 30 ms a call where the development wrapper pays a load at each; a tree that
# was never built, a mutated copy that must not borrow a stale image
# (test/mutants.sh), and an image older than the sources it was built from
# (an edit after the last `make image') all fall back to the wrapper.
if [ -z "${SHTAR:-}" ]; then
    fresh=no
    if [ -x "$root/shtar-core" ] &&
       [ -z "$(find "$root/src" "$root/shtar.asd" "$root/run-image.lisp" \
                    -newer "$root/shtar-core" 2>/dev/null | head -n 1)" ]; then
        fresh=yes
    fi
    if [ "$fresh" = yes ]; then
        SHTAR=$tmp/shtar
        printf '#!/bin/sh\nexec "%s" --end-runtime-options "$@"\n' "$root/shtar-core" > "$SHTAR"
        chmod 755 "$SHTAR"
        SHTAR_SHIPPED=$root
        export SHTAR_SHIPPED
    else
        SHTAR=$root/shtar
    fi
fi

cfg=$tmp/cfg
mkdir -p "$cfg/backends"
SHTAR_DIR=$cfg
export SHTAR_DIR
unset XDG_CONFIG_HOME XDG_STATE_HOME   # the record must land in the throwaway HOME
export XDG_CACHE_HOME=$tmp/cache      # compile once, not once per section

. "$root/test/lib.sh"

# The Debian architecture name of this machine, the mapping src/text/argument.lisp
# uses. A bare package name stands for this architecture only, so a fixture that
# qualifies a name must use this one, and one that must stay foreign must not.
native_arch=$(
    case $(uname -m) in
        (x86_64|amd64) echo amd64 ;;
        (aarch64|arm64) echo arm64 ;;
        (i?86) echo i386 ;;
        (armv7l|armv6l) echo armhf ;;
        (ppc64le) echo ppc64el ;;
        (riscv64) echo riscv64 ;;
        (s390x) echo s390x ;;
        (*) echo unknown ;;
    esac
)
foreign_arch=i386
[ "$native_arch" = "$foreign_arch" ] && foreign_arch=arm64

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
    # Only the templates these sections use. The package-manager backends have
    # :list, and --prune asks every loaded listable backend, so copying them
    # here would make the test prune the machine running it. The shipped
    # backends are still on the default search path (run.lisp sets
    # SHTAR_SHIPPED), so every --prune and adopt in this file passes
    # --backend-dir "$cfg/backends" to stay off the host's packages.
    for kind in dir file symlink pipe; do
        cp "$root/backends/$kind.lisp" "$cfg/backends/"
    done
    cp "$root"/backends/pipe.sh "$cfg/backends/pipe.sh"
    cat > "$cfg/backends/mark.lisp" <<'LISP'
(defbackend mark
  :check  "test -f \"$HOME/marks/\"{1}"
  :apply  "mkdir -p \"$HOME/marks\" && echo {1} >> \"$HOME/apply.log\" && : > \"$HOME/marks/\"{1}"
  :revert "rm -f \"$HOME/marks/\"{1}")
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
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1}")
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
expect_in   "emit guards an apply with its check" "if ! ("
expect_in   "emit inverts an absent statement" "then if ! ( rm -f"

section
### an empty user backends directory does not hide the shipped backends ----

mkdir -p "$tmp/empty/backends"
printf '(pipe "from-shipped")\n' > "$tmp/empty/config.lisp"
run sync --dir "$tmp/empty"
expect_code "a shipped backend still finds its script with an empty user backends dir" 0
expect_in   "and reports the change" "[chg ] pipe"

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

mkdir -p "$tmp/deepinclude"
i=0
while [ "$i" -lt 105 ]; do
    next=$((i + 1))
    printf '(include "a%s")\n' "$next" > "$tmp/deepinclude/a$i.lisp"
    i=$next
done
printf '(include "a0")\n' > "$tmp/deepinclude/config.lisp"
run check --dir "$cfg" --config "$tmp/deepinclude/config.lisp"
expect_code "an acyclic include chain that nests too deeply is refused" 2
expect_in   "and it says the includes are nested too deeply" "nested too deeply"

section
### parallel across backends, serial within one ---------------------------

# Not a stopwatch: each backend's apply waits for the other to have started, so
# the run can only finish if both were running at once. In sequence, the first
# waits out its bound and fails, which is the failure this reports.
cat > "$cfg/backends/wait-a.lisp" <<'LISP'
(defbackend wait-a
  :check "false"
  :apply ": > \"$HOME/a-started\"; n=0; while [ ! -e \"$HOME/b-started\" ] && [ $n -lt 100 ]; do sleep 0.05; n=$((n+1)); done; test -e \"$HOME/b-started\"")
LISP
cat > "$cfg/backends/wait-b.lisp" <<'LISP'
(defbackend wait-b
  :check "false"
  :apply ": > \"$HOME/b-started\"; n=0; while [ ! -e \"$HOME/a-started\" ] && [ $n -lt 100 ]; do sleep 0.05; n=$((n+1)); done; test -e \"$HOME/a-started\"")
LISP
printf '(wait-a "1")\n(wait-b "1")\n' > "$cfg/config.lisp"
run sync
expect_code "two backends that each wait for the other both run" 0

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
rm -f "$home/order.log"
run emit sh
printf '%s\n' "$out" > "$home/emitted-order.sh"
sh "$home/emitted-order.sh" >/dev/null 2>&1
if [ "$(cat "$home/order.log" 2>/dev/null | tr -d '\n')" = "ab" ]; then
    ok "emit sh keeps the same :after order as sync"
else
    bad "emit sh did not keep the :after order: $(cat "$home/order.log" 2>/dev/null | tr -d '\n')"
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
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1}")
LISP

mkdir -p "$home/pool"
: > "$home/pool/alpha"
: > "$home/pool/beta"
cat > "$cfg/config.lisp" <<'LISP'
(pool "alpha")
LISP
run sync
expect_file "prune does not remove anything without --prune" "$home/pool/beta"
run sync --prune --backend-dir "$cfg/backends"
expect_code "sync --prune succeeds" 0
expect_file "prune kept the declared item" "$home/pool/alpha"
expect_no_file "prune removed the undeclared item" "$home/pool/beta"
expect_in   "prune reports the removal" "rm"

section
### prune ignores a circular :after among backends it does not prune --------

cat > "$cfg/backends/pool.lisp" <<'LISP'
(defbackend pool
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1}")
LISP
cat > "$cfg/backends/ring-a.lisp" <<'LISP'
(defbackend ring-a :after (ring-b) :check "false" :apply "true")
LISP
cat > "$cfg/backends/ring-b.lisp" <<'LISP'
(defbackend ring-b :after (ring-a) :check "false" :apply "true")
LISP
mkdir -p "$home/pool"
: > "$home/pool/alpha"
: > "$home/pool/beta"
printf '(pool "alpha")\n' > "$cfg/config.lisp"
run sync --prune --backend-dir "$cfg/backends"
expect_code "an unrelated circular :after does not stop --prune" 0
expect_no_file "and prune still removes the undeclared item" "$home/pool/beta"

section
### prune and a qualified name ----------------------------------------------
# dpkg-query prints zlib1g:amd64 where the file writes zlib1g. They are one item.

cat > "$cfg/backends/multi.lisp" <<'LISP'
(defbackend multi
  :check  "true"
  :list   "printf '%s\\n' zlib1g:amd64"
  :revert "echo removed >> \"$HOME/pruned.log\"")
LISP
printf '(multi "zlib1g")\n' > "$cfg/config.lisp"
run sync --prune --backend-dir "$cfg/backends"
expect_code "prune with an architecture-qualified list succeeds" 0
expect_no_file "prune keeps a bare name the list qualifies with an architecture" "$home/pruned.log"

section
### prune and a :run backend with no list action ---------------------------
# The contract asks a script for check, apply and revert; list is optional.
cat > "$cfg/backends/nolist.lisp" <<'LISP'
(defbackend nolist :run "sh \"$SHTAR_BACKEND_DIR/nolist.sh\"")
LISP
cat > "$cfg/backends/nolist.sh" <<'SH'
#!/bin/sh
action=${1:-}
[ $# -gt 0 ] && shift
case "$action" in
  check)  test -f "$HOME/nolist/$1" ;;
  apply)  mkdir -p "$HOME/nolist" && : > "$HOME/nolist/$1" ;;
  revert) rm -f "$HOME/nolist/$1" ;;
  *)      echo "nolist: unknown action '$action'" >&2; exit 64 ;;
esac
SH
printf '(nolist "one")\n' > "$cfg/config.lisp"
run sync --no-record --backend-dir "$cfg/backends"
run sync --prune --no-record --backend-dir "$cfg/backends"
expect_code "a :run backend with no list action does not fail --prune" 0
expect_in   "and its statement is reported ok" "[ ok ] nolist"
expect_file "and its statement is installed" "$home/nolist/one"

section
### prune respects :when ----------------------------------------------------
# A backend :when refuses does not belong on this machine now, so --prune must
# not remove what it lists.
cat > "$cfg/backends/whenprune.lisp" <<'LISP'
(defbackend whenprune
  :when (lambda (statement) (declare (ignore statement)) nil)
  :list "printf 'stray\\n'"
  :revert "echo removed >> \"$HOME/whenprune.log\"")
LISP
: > "$cfg/config.lisp"
run sync --prune --no-record --backend-dir "$cfg/backends"
expect_code "a prune of a :when-refused backend succeeds" 0
expect_no_file "and removes nothing from it" "$home/whenprune.log"

section
### the guard is on by default ----------------------------------------------
mkdir -p "$home/pool"
i=1
while [ "$i" -le 12 ]; do : > "$home/pool/p$i"; i=$((i + 1)); done
cat > "$cfg/backends/many-items.lisp" <<'LISP'
(defbackend many-items
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\""
  :revert "rm -f \"$HOME/pool/\"{1}")
LISP
: > "$cfg/config.lisp"
run sync --prune --backend-dir "$cfg/backends"
expect_code "a prune past the default guard limit stops" 3
expect_in   "and names the limit" "more than *guard-limit*"
expect_in   "and says SHTAR_GUARD=off lets one run through" "SHTAR_GUARD=off lets one run through"
expect_file "and nothing was removed" "$home/pool/p1"
printf '(setf *guard-limit* nil)\n' > "$cfg/config.lisp"
run sync --prune --backend-dir "$cfg/backends"
expect_code "a nil guard limit means no count limit" 0
expect_no_file "and with no count limit the removals happen" "$home/pool/p1"

section
### the guard does not check a sync that removes nothing twice -------------
cat > "$cfg/backends/counted.lisp" <<'LISP'
(defbackend counted
  :check  "echo {1} >> \"$HOME/checks.log\" && test -f \"$HOME/marks/\"{1}"
  :apply  "mkdir -p \"$HOME/marks\" && : > \"$HOME/marks/\"{1}"
  :revert "rm -f \"$HOME/marks/\"{1}")
LISP
printf '(counted "one")\n(counted "two")\n' > "$cfg/config.lisp"
run sync
expect_code "a sync with no removals succeeds" 0
expect_lines "a sync with no removals checks each statement once" "$home/checks.log" 2

section
### the guard does not probe an absent statement twice ---------------------
cat > "$cfg/backends/counted.lisp" <<'LISP'
(defbackend counted
  :check  "echo {1} >> \"$HOME/checks.log\" && test -f \"$HOME/marks/\"{1}"
  :apply  "mkdir -p \"$HOME/marks\" && : > \"$HOME/marks/\"{1}"
  :revert "rm -f \"$HOME/marks/\"{1}")
LISP
printf '(absent (counted "one"))\n(counted "two")\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "a sync with an absent statement succeeds" 0
expect_lines "an absent statement is probed once, like any other" "$home/checks.log" 2

section
### a probe asked before a change is not reused ----------------------------
cat > "$cfg/backends/counted.lisp" <<'LISP'
(defbackend counted
  :check  "test -f \"$HOME/marks/\"{1}"
  :apply  "mkdir -p \"$HOME/marks\" && : > \"$HOME/marks/\"{1}"
  :revert "rm -f \"$HOME/marks/\"{1}")
LISP
printf '(counted "one")\n(absent (counted "one"))\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "a sync that applies and then reverts succeeds" 0
expect_no_file "the absent statement saw the change and reverted it" "$home/marks/one"

section
### a sync --prune lists each backend once --------------------------------
cat > "$cfg/backends/listed.lisp" <<'LISP'
(defbackend listed
  :check  "true"
  :list   "echo list >> \"$HOME/lists.log\"; printf 'alpha\n'"
  :revert "echo revert $1 >> \"$HOME/reverts.log\"")
LISP
printf '(listed "alpha")\n' > "$cfg/config.lisp"
run sync --no-record --prune --backend-dir "$cfg/backends"
expect_code "a sync --prune succeeds" 0
expect_lines "a sync --prune lists each backend once" "$home/lists.log" 1

section
### a listing asked before a change is not reused -------------------------
cat > "$cfg/backends/listed.lisp" <<'LISP'
(defbackend listed
  :check  "test -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1} && : > \"$HOME/pool/stray\""
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}")
LISP
printf '(listed "alpha")\n' > "$cfg/config.lisp"
run sync --no-record --prune --backend-dir "$cfg/backends"
expect_code "a sync --prune that installs and prunes succeeds" 0
expect_no_file "prune saw the stray item the apply created" "$home/pool/stray"

section
### adopt -----------------------------------------------------------------

cat > "$cfg/backends/pool.lisp" <<'LISP'
(defbackend pool
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1}")
LISP
mkdir -p "$home/pool" && : > "$home/pool/alpha"

run adopt pool
expect_code "adopt exits 0" 0
expect_in   "adopt prints a statement for what exists" '(pool "alpha")'

cat > "$cfg/backends/empty.lisp" <<'LISP'
(defbackend empty
  :check  "false"
  :list   "true")
LISP
run adopt empty
expect_code "adopt of an empty listable backend exits 0" 0
if [ -z "$out" ]; then ok "and prints nothing"; else bad "adopt printed something for an empty machine"; fi

section
### adopt a backend the config defines with defbackend --------------------

cat > "$cfg/config.lisp" <<'LISP'
(defbackend pool
  :list  "printf '%s\\n' alpha beta"
  :check "test -d {1}"
  :apply "mkdir -p -- {1}"
  :revert "rmdir -- {1}")
(pool "alpha")
LISP
run adopt pool
expect_code "adopt finds a backend the config defines with defbackend" 0
expect_in   "and prints what it lists" '(pool "alpha")'

section
### adopt pipe, the shipped :run backend ----------------------------------

run adopt pipe
expect_code "adopt of an empty :run backend exits 0" 0
if [ -z "$out" ]; then ok "and prints nothing"; else bad "adopt printed something for an empty pipe"; fi
mkdir -p "$SHTAR_DIR/pipe" && : > "$SHTAR_DIR/pipe/foo"
run adopt pipe
expect_code "adopt of a :run backend with an item exits 0" 0
expect_in   "adopt prints what the :run script lists" '(pipe "foo")'

cat > "$cfg/backends/nolist.lisp" <<'LISP'
(defbackend nolist :run "sh \"$SHTAR_BACKEND_DIR/nolist.sh\"")
LISP
cat > "$cfg/backends/nolist.sh" <<'SH'
#!/bin/sh
echo "nolist: unknown action '$1'" >&2
exit 64
SH
run adopt nolist
expect_code "a :run backend with no list action is an error" 2
expect_in   "and it names that backend" "nolist"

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
### one call answers many -------------------------------------------------
# check asks a backend once for the whole group when it offers :check-many, and
# a failed batch answers nothing: every statement is then asked on its own.

cat > "$cfg/backends/many.lisp" <<'LISP'
(defbackend many
  :check "false"
  :check-many "echo x >> \"$HOME/many.log\"; cat \"$HOME/satisfied\" 2>/dev/null || true"
  :apply "mkdir -p \"$HOME/many\"; : > \"$HOME/many/\"{1}")
LISP
cat > "$cfg/backends/many-broken.lisp" <<'LISP'
(defbackend many-broken
  :check "true"
  :check-many "exit 1")
LISP
printf 'alpha\n' > "$home/satisfied"
cat > "$cfg/config.lisp" <<'LISP'
(many "alpha")
(many "beta")
LISP
run check
expect_code "a batch answer can still leave work" 1
expect_in   "the name the batch reported is ok" "[ ok ] many    alpha"
expect_in   "the name it did not is missing" "[ -- ] many    beta"
expect_lines "the batch command ran once for the group" "$home/many.log" 1

printf '(many-broken "gamma")\n' > "$cfg/config.lisp"
run check
expect_code "a failed batch answers nothing" 0
expect_in   "and every statement is then asked on its own" "[ ok ] many-broken"

cat > "$cfg/backends/raw.lisp" <<'LISP'
(defbackend raw
  :check "false"
  :check-many "printf '%s\\n' {}")
LISP
printf '(raw "one")\n(raw "two")\n' > "$cfg/config.lisp"
run check
expect_code "a :check-many template receives its arguments shell-quoted once" 0
expect_in   "and a raw name is satisfied" "[ ok ] raw     one"

cat > "$cfg/backends/qual.lisp" <<'LISP'
(defbackend qual
  :check "false"
  :check-many "printf '%s\\n' zlib1g")
LISP
printf '(qual "zlib1g:%s")\n' "$native_arch" > "$cfg/config.lisp"
run check
expect_code "a batch answer matches a declared name with its architecture" 0

section
### a bare listing stands for the native architecture only ------------------
# apt's ${binary:Package} prints a native package bare. A declared foo:<other>
# is another architecture, so a native foo must not count as it.

cat > "$cfg/backends/nat.lisp" <<'LISP'
(defbackend nat
  :check "false"
  :check-many "printf '%s\\n' zlib1g")
LISP
printf '(nat "zlib1g:%s")\n' "$foreign_arch" > "$cfg/config.lisp"
run check
expect_code "a bare batch answer does not satisfy another architecture" 1
expect_in   "and the foreign architecture is still missing" "[ -- ] nat     zlib1g:$foreign_arch"

cat > "$cfg/backends/natlist.lisp" <<'LISP'
(defbackend natlist
  :check  "true"
  :list   "printf '%s\\n' zlib1g"
  :revert "echo removed >> \"$HOME/pruned.log\"")
LISP
printf '(natlist "zlib1g:%s")\n' "$foreign_arch" > "$cfg/config.lisp"
run sync --prune --backend-dir "$cfg/backends"
expect_code "prune with a foreign architecture declared succeeds" 0
expect_file "prune removes a native item the file did not declare" "$home/pruned.log"

section
### the shipped batch command stays under the command line -----------------
# apt/pacman/brew hand the group to xargs in chunks: one argument list big
# enough to fail execve would fail the whole batch into per-statement checks.

cp "$root/backends/apt.lisp" "$cfg/backends/"
fakebin=$home/fakebin
mkdir -p "$fakebin"
cat > "$fakebin/dpkg-query" <<'SH'
#!/bin/sh
printf 'call\n' >> "$HOME/apt.log"
exit 0
SH
chmod +x "$fakebin/dpkg-query"
i=1
while [ "$i" -le 250 ]; do printf '(apt "p%s")\n' "$i"; i=$((i + 1)); done > "$cfg/config.lisp"
out=$(PATH="$fakebin:$PATH" "$SHTAR" check 2>&1)
code=$?
expect_code "250 statements still check in one throw" 1
expect_in   "and every one is reported" "250 statements: 250 missing"
expect_lines "the batch was split into two commands" "$home/apt.log" 2

section
### a package whose config files remain is not installed ---------------------

cp "$root/backends/apt.lisp" "$cfg/backends/"
fakebin=$home/fakebin
mkdir -p "$fakebin"
cat > "$fakebin/dpkg-query" <<'SH'
#!/bin/sh
case "$*" in
  *Status-Status*binary:Package*) printf 'config-files logrotate\n' ;;
  *Status-Status*) printf 'config-files\n' ;;
  *) printf 'logrotate\n' ;;
esac
SH
chmod +x "$fakebin/dpkg-query"
printf '(apt "logrotate")\n' > "$cfg/config.lisp"
out=$(PATH="$fakebin:$PATH" "$SHTAR" check 2>&1)
code=$?
expect_code "apt check treats a removed package with config files as missing" 1
expect_in   "and names it missing" "[ -- ] apt     logrotate"

section
### adopt apt lists only what is installed -----------------------------------

cp "$root/backends/apt.lisp" "$cfg/backends/"
fakebin=$home/fakebin
mkdir -p "$fakebin"
cat > "$fakebin/dpkg-query" <<'SH'
#!/bin/sh
printf 'installed zlib1g:amd64\nconfig-files logrotate\n'
SH
chmod +x "$fakebin/dpkg-query"
out=$(PATH="$fakebin:$PATH" "$SHTAR" adopt apt 2>&1)
code=$?
expect_code "adopt apt exits 0" 0
expect_in   "adopt emits an installed package" '(apt "zlib1g:amd64")'
expect_not_in "adopt skips a package whose config files remain" "logrotate"

section
### a list that is the whole truth ------------------------------------------
# :list-complete t lets one :list answer the group. An absent statement is never
# answered that way: a list says what is there, not what may be.

cat > "$cfg/backends/lct.lisp" <<'LISP'
(defbackend lct
  :check "true"
  :list "echo y >> \"$HOME/lc.log\"; echo alpha; echo gamma"
  :list-complete t)
LISP
cat > "$cfg/config.lisp" <<'LISP'
(lct "alpha")
(lct "beta")
(absent (lct "alpha"))
LISP
run check
expect_code "a complete list can find what is missing" 1
expect_in   "a listed name is satisfied" "[ ok ] lct     alpha"
expect_in   "an unlisted name is missing, whatever :check says" "[ -- ] lct     beta"
expect_in   "an absent statement is still asked on its own" "[ -- ] lct     alpha"
expect_lines "the list ran once" "$home/lc.log" 1

section
### native dir, file and symlink, when asked for ----------------------------
# lib/native-paths.lisp replaces the three command backends with Lisp. It is
# opt-in, and the point is that no shell runs at all.

printf 'content\n' > "$tmp/source.txt"
cat > "$cfg/config.lisp" <<LISP
(include "native-paths")
(dir "$home/native/data")
(symlink "$tmp/source.txt" "$home/native/link")
(file "$tmp/source.txt" "$home/native/copy")
LISP
interpreter=$(command -v sbcl)
out=$(PATH=/nonexistent "$interpreter" --noinform --non-interactive --disable-debugger \
          --load "$root/run.lisp" -- sync 2>&1)
code=$?
expect_code "native dir, file and symlink need no shell" 0
if [ -d "$home/native/data" ] && [ -L "$home/native/link" ] && [ -f "$home/native/copy" ]; then
    ok "and they did what they say"
else
    bad "a native backend did not act"; printf '%s\n' "$out" | head -5
fi
run check
expect_code "native backends converge to nothing to do" 0
expect_not_in "and the second check reports no change" "[chg ]"
printf 'changed\n' > "$tmp/source.txt"
run sync
expect_code "editing the source reconverges" 0
expect_in   "and the changed copy is a change" "[chg ]"
rm -f "$home/native/copy"; mkdir "$home/native/copy"
printf '(include "native-paths")\n' > "$cfg/config.lisp"
run sync --backend-dir "$cfg/backends"
expect_code "a native file removal that cannot unlink the path fails" 1
expect_in   "and the failed removal is reported" "[FAIL]"
if [ -d "$home/native/copy" ]; then ok "and the path it could not unlink is still there"; else bad "and the path it could not unlink is still there"; fi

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

# The same barrier inside one backend: each statement waits until both have
# started, which can only happen if :parallel really ran them together.
cat > "$cfg/backends/wide.lisp" <<'LISP'
(defbackend wide
  :parallel t
  :check "false"
  :apply ": > \"$HOME/wide-\"{1}\"-started\"; n=0; while [ \"$(ls \"$HOME\"/wide-*-started 2>/dev/null | wc -l)\" -lt 2 ] && [ $n -lt 100 ]; do sleep 0.05; n=$((n+1)); done; [ \"$(ls \"$HOME\"/wide-*-started 2>/dev/null | wc -l)\" -ge 2 ]")
LISP
printf '(wide "1")\n(wide "2")\n' > "$cfg/config.lisp"
run sync
expect_code ":parallel ran one backend's statements together" 0

section
### the environment: commands, describe, doctor, init, repl, completion ----
# The Emacs half: the tool can say what it can do, what a name means, and what
# this machine has -- without the manual, and without a config that works.

cat > "$cfg/config.lisp" <<'LISP'
(mark "env")
(defun tally ()
  "How many statements the file asked for."
  (format nil "~a statement(s)" (length (statements))))
LISP

run commands
expect_code "commands runs" 0
expect_in   "and lists the verbs" "check"
expect_in   "and the functions the config defines" "tally"
expect_in   "and the backends" "backends"

run commands tally
expect_in   "a pattern narrows the list" "How many statements"
run commands --all
expect_in   "--all adds what shtar provides" "forget"

run describe tally
expect_in   "describe explains a config function" "How many statements"
run describe mark
expect_in   "describe explains a backend" ":apply"
run describe check
expect_in   "describe explains a verb" "Probe every statement"
run describe nosuchname
expect_code "an unknown name is refused" 2
expect_in   "and the refusal says where to look" "shtar commands"
run describe car
expect_code "an inherited CL symbol is not a function the config defines" 2
expect_in   "and describe calls it unknown" "no name car"
expect_not_in "and never says it was defined in the config" "defined in the config"

run doctor
expect_code "doctor runs" 0
expect_in   "and reports the shell" "shell"
expect_in   "and the config" "config"
expect_in   "and the backends" "backends"
run doctor --no-record
expect_in   "--no-record is reported rather than hidden" "--no-record"
expect_code "and is not a problem" 0

run init "$tmp/fresh"
expect_code "init writes a config" 0
expect_in   "and says what to run next" "shtar check"
run check --dir "$tmp/fresh"
expect_code "the file init wrote is a config that checks" 1
expect_in   "with a backend defined in the file itself" "hello"
run sync --dir "$tmp/fresh"
expect_code "and it syncs" 0
run check --dir "$tmp/fresh"
expect_code "and converges" 0
run init "$tmp/fresh"
expect_code "init never overwrites a config" 2
run init "$tmp/fresh space"
expect_code "init accepts a directory with a space" 0
expect_in   "and quotes the directory in the check command" "shtar check --dir '$tmp/fresh space/'"
expect_in   "and quotes the directory in the sync command" "shtar sync --dir '$tmp/fresh space/'"

run init "$tmp/starter-dash"
expect_code "init writes a config for the dash-path template" 0
sed 's|(hello "~/.local/share/shtar/demo/hello.txt")|(hello "-x")|' "$tmp/starter-dash/config.lisp" > "$tmp/starter-dash/config.new"
mv "$tmp/starter-dash/config.new" "$tmp/starter-dash/config.lisp"
mkdir -p "$tmp/dash-run"
out=$(cd "$tmp/dash-run" && HOME="$home" "$SHTAR" sync --dir "$tmp/starter-dash" --no-record 2>&1); code=$?
expect_code "the starter backend creates a path that starts with a dash" 0
expect_file "and the dash-named file exists" "$tmp/dash-run/-x"
sed 's|(hello "-x")|(absent (hello "-y"))|' "$tmp/starter-dash/config.lisp" > "$tmp/starter-dash/config.new"
mv "$tmp/starter-dash/config.new" "$tmp/starter-dash/config.lisp"
: > "$tmp/dash-run/-y"
out=$(cd "$tmp/dash-run" && HOME="$home" "$SHTAR" sync --dir "$tmp/starter-dash" --no-record 2>&1); code=$?
expect_code "the starter backend removes a path that starts with a dash" 0
expect_no_file "and the dash-named file is gone" "$tmp/dash-run/-y"

mkdir -p "$home/tilde-cfg" "$home/tilde-backends" "$home/tilde-lib" "$home/tilde-include"
printf '(mark "tilde")\n' > "$home/tilde-cfg/config.lisp"
cp "$cfg/backends/mark.lisp" "$home/tilde-backends/mark.lisp"
printf '(mark "from-lib")\n' > "$home/tilde-lib/tildeish.lisp"
printf '(include "tildeish")\n' > "$home/tilde-include/config.lisp"
# shellcheck disable=SC2088  # the literal ~ is what shtar must expand
run check --dir "~/tilde-cfg" --backend-dir "$cfg/backends"
expect_code "--dir with a leading ~ names the home directory" 1
expect_in   "and reads the config there" "tilde"
# shellcheck disable=SC2088  # the literal ~ is what shtar must expand
run check --dir "$home/tilde-cfg" --backend-dir "~/tilde-backends"
expect_code "--backend-dir with a leading ~ names the home directory" 1
expect_in   "and loads the backend there" "tilde"
# shellcheck disable=SC2088  # the literal ~ is what shtar must expand
run check --config "~/tilde-cfg/config.lisp" --backend-dir "$cfg/backends"
expect_code "--config with a leading ~ names the home directory" 1
expect_in   "and reads the config file there" "tilde"
# shellcheck disable=SC2088  # the literal ~ is what shtar must expand
run check --dir "$home/tilde-include" --backend-dir "$cfg/backends" --lib-dir "~/tilde-lib"
expect_code "--lib-dir with a leading ~ finds the module in home" 1
expect_in   "and reads the included statement" "from-lib"
# shellcheck disable=SC2088  # the literal ~ is what shtar must expand
run sync --dir "$home/tilde-cfg" --backend-dir "$cfg/backends" --record "~/tilde-record.sexp"
expect_code "sync with a leading ~ in --record succeeds" 0
expect_file "and writes the record under home" "$home/tilde-record.sexp"
# shellcheck disable=SC2088  # the literal ~ is what shtar must expand
out=$(cd "$tmp" && HOME="$home" "$SHTAR" init "~/tilde-init" 2>&1); code=$?
expect_code "init with a leading ~ names the home directory" 0
expect_file "and writes the config under home" "$home/tilde-init/config.lisp"
expect_in   "and prints the expanded directory" "$home/tilde-init"

run completion bash
expect_in "completion writes a bash function" "complete -F _shtar shtar"
run completion zsh
expect_in "completion writes a zsh function" "compdef _shtar shtar"
run completion fish
expect_code "completion refuses a shell it cannot write" 2

cat > "$cfg/config.lisp" <<'LISP'
(mark "env")
(defun tally ()
  "How many statements the file asked for."
  (format nil "~a statement(s)" (length (statements))))
LISP
printf '(statements)\n(tally)\n(nosuchform)\n:quit\n' | "$SHTAR" repl > "$home/repl.out" 2>&1
code=$?
expect_code "repl exits 0 on :quit" 0
expect_file_in "the repl printed the file's statements" "$home/repl.out" '(mark "env")'
expect_file_in "and evaluated a function" "$home/repl.out" "1 statement(s)"
expect_file_in "and survived a broken form" "$home/repl.out" "undefined"

run check
expect_in "a result line carries the file and line it came from" "config.lisp:1"

cat > "$cfg/config.lisp" <<'LISP'
(mark "one")

;; a comment, and then a blank line

(mark "two")
LISP

run check
expect_in "a site skips the blanks and comments before the form" "config.lisp:5"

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
run nonsense --dir "$tmp/no-config-here"
expect_code "an unknown verb with no config is still refused" 2
expect_in   "and names the word" "nonsense is not a shtar verb"
expect_in   "and names the config path it looked for" "no-config-here"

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

(defun deploy (target &rest flags)
  (format nil "~a: ~{~a~^, ~}" target flags))
LISP

run report-paths
expect_code "a function from the config is callable by name" 0
expect_in   "and its string is printed" "path: mark"
run report-paths "verbs"
expect_in   "and it is given the rest of the command line" "verbs: mark"
run report-paths "a--b"
expect_code "a word with -- in the middle is an argument, not an option" 0
expect_in   "and is passed through as written" "a--b: mark"
run deploy prod --force
expect_code "a --word without -- is still refused as an unknown option" 2
expect_in   "and the refusal names it" "--force"
run deploy -- prod --force
expect_code "a -- word ends option scanning" 0
expect_in   "and the words after it are positional" "prod: --force"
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
  :check  "test -f \"$HOME/shadow/\"{1}"
  :apply  "mkdir -p \"$HOME/shadow\" && : > \"$HOME/shadow/\"{1}")
LISP
run sync --backend-dir "$cfg/backends:$tmp/shadow"
expect_code "a search path syncs" 0
expect_file "the later backend directory won" "$home/shadow/seven"

# the default search path lets the user's own backend shadow a shipped one
cat > "$cfg/backends/dir.lisp" <<'LISP'
(defbackend dir
  :check  "test -d \"$HOME/user-shadow/\"{1}"
  :apply  "mkdir -p \"$HOME/user-shadow\" && : > \"$HOME/user-shadow/\"{1}")
LISP
printf '(dir "taken")\n' > "$cfg/config.lisp"
run sync
expect_code "sync with the default backend path" 0
expect_file "a user backend shadows the shipped one on the default path" "$home/user-shadow/taken"
cp "$root/backends/dir.lisp" "$cfg/backends/dir.lisp"

# and the default lib path lets the user's own module win
mkdir -p "$cfg/lib"
cat > "$cfg/lib/guard.lisp" <<'LISP'
(dir "~/user-guard")
LISP
printf '(include "guard")\n' > "$cfg/config.lisp"
run sync
expect_code "sync with a module from the user lib directory" 0
expect_file "a user module shadows the shipped one on the default path" "$home/user-guard"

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
run emit sh
expect_code "emit sh skips a :when-refused statement too" 0
expect_not_in "and leaves its command out of the script" "should-not-exist"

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
  :check "test -f \"$HOME/made/\"{1}"
  :apply "mkdir -p \"$HOME/made\" && : > \"$HOME/made/\"{1}")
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
expect_in   "and the failure names the missing command" "this machine has no mkdir"

cat > "$cfg/config.lisp" <<'LISP'
(note "alpha")
(note "beta")
LISP
run emit sh
expect_in   "emit refuses to pretend a Lisp backend has a shell form" "has no shell form"

: > "$home/notes/gamma"
run sync --prune --backend-dir "$cfg/backends"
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
  :apply "sleep 0.5; : > \"$HOME/slow-survived\"")
LISP
printf '(slow-shell "x")\n' > "$cfg/config.lisp"
run sync
expect_code "a command backend over :timeout fails rather than hanging" 1
expect_in   "and says so" "timed out"
if wait_for "$home/slow-survived" 20; then bad "the timeout did not kill the command"; else ok "and the command was killed, not left to finish"; fi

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
### a :lisp backend named by a symbol stays late-bound --------------------

cat > "$cfg/backends/late.lisp" <<'LISP'
(defun late-note (action args) (declare (ignore action args)) t)
(defbackend late :lisp 'late-note)
(defun late-note (action args) (declare (ignore action args)) nil)
LISP
printf '(late "x")\n' > "$cfg/config.lisp"
run check
expect_code "redefining the function a :lisp backend names takes effect" 1
expect_in   "and the statement is reported missing" "[ -- ] late"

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
run check
expect_code "check on an orphan with no revert exits 0" 0
expect_in   "check says a backend with no revert will be forgotten" "[forg]"
expect_not_in "check does not promise a removal the backend cannot do" "[orph]"
run sync
expect_in   "a backend with no revert is forgotten, not failed" "[forg]"
expect_code "and that is not a failure" 0
expect_file "and the thing stays" "$home/oneway"
run sync
expect_not_in "and it is forgotten once" "[forg]"

# an orphan whose backend :when declines is skipped by check too, as sync does
cat > "$cfg/backends/conditional.lisp" <<'LISP'
(defbackend conditional
  :check  "test -f \"$HOME/conditional/\"{1}"
  :apply  "mkdir -p \"$HOME/conditional\" && : > \"$HOME/conditional/\"{1}"
  :revert "rm -f \"$HOME/conditional/\"{1}"
  :when   conditional-on)
LISP
printf '(conditional "thing")\n(defun conditional-on (statement) (declare (ignore statement)) t)\n' > "$cfg/config.lisp"
run sync
expect_file "a conditional backend installs where :when allows" "$home/conditional/thing"
printf '(defun conditional-on (statement) (declare (ignore statement)) nil)\n' > "$cfg/config.lisp"
run check
expect_code "check on an orphan whose :when declines exits 0" 0
expect_in   "check says the orphan is skipped" "skipped: :when said not here"
expect_not_in "check does not promise a removal sync would skip" "[orph]"
run sync
expect_code "sync skips the orphan whose :when declines" 0
expect_in   "and says why" "skipped: :when said not here"
expect_file "and leaves the orphan in place" "$home/conditional/thing"

# a :when that signals on an orphan fails that orphan, not the whole sync
cat > "$cfg/backends/sick.lisp" <<'LISP'
(defbackend sick
  :check  "test -f \"$HOME/sick/\"{1}"
  :apply  "mkdir -p \"$HOME/sick\" && : > \"$HOME/sick/\"{1}"
  :revert "rm -f \"$HOME/sick/\"{1}")
LISP
printf '(sick "thing")\n' > "$cfg/config.lisp"
run sync
expect_file "a backend installs before its :when breaks" "$home/sick/thing"
cat > "$cfg/backends/sick.lisp" <<'LISP'
(defbackend sick
  :when   (lambda (statement) (declare (ignore statement)) (error "policy broke"))
  :check  "test -f \"$HOME/sick/\"{1}"
  :apply  "mkdir -p \"$HOME/sick\" && : > \"$HOME/sick/\"{1}"
  :revert "rm -f \"$HOME/sick/\"{1}")
LISP
printf '(mark "after")\n' > "$cfg/config.lisp"
run sync
expect_code "a signalling :when on an orphan fails only that orphan" 1
expect_in   "and says the policy failed" "policy broke"
expect_file "and the rest of the sync still runs" "$home/marks/after"
expect_file "and the orphan stays" "$home/sick/thing"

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
  :check  "test -f \"$HOME/ver/\"{1}"
  :apply  "mkdir -p \"$HOME/ver\" && v=$SHTAR_LOCK && [ -n \"$v\" ] || v=1.0; echo $v > \"$HOME/ver/\"{1}"
  :revert "rm -f \"$HOME/ver/\"{1}"
  :lock   "cat \"$HOME/ver/\"{1}")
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

rm -f "$home/ver/tool"
run emit sh
printf '%s\n' "$out" > "$home/emitted-lock.sh"
sh "$home/emitted-lock.sh" >/dev/null 2>&1
expect_file_in "the emitted script carries the recorded SHTAR_LOCK too" "$home/ver/tool" "2.0"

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
### emit sh reads the record once, however many statements --------------

printf '(mark "one")\n(mark "two")\n(mark "three")\n' > "$cfg/config.lisp"
run sync
expect_code "three marks are recorded" 0
cat > "$cfg/config.lisp" <<'LISP'
(defparameter *record-reads* 0)
(let ((original (symbol-function 'shtar.record:record-entries)))
  (setf (symbol-function 'shtar.record:record-entries)
        (lambda (&rest arguments)
          (incf *record-reads*)
          (with-open-file (s (merge-pathnames "record-reads.log" (concatenate 'string (sb-ext:posix-getenv "HOME") "/"))
                             :direction :output :if-exists :append :if-does-not-exist :create)
            (write-line "read" s))
          (apply original arguments))))
(mark "one")
(mark "two")
LISP
rm -f "$home/record-reads.log"
run emit sh
expect_code "emit sh succeeds with a record and an orphan" 0
expect_lines "emit sh reads the record once" "$home/record-reads.log" 1
expect_in "and the emitted script carries the orphan too" "no longer in the file; shtar installed it"

section
### forget, one writer, and removal in reverse :after order ----------------

printf '(mark "a")\n' > "$cfg/config.lisp"
run sync
run forget mark a
expect_code "forget runs as a verb" 0
expect_in   "and says it left the thing installed" "forgot mark a"
cat > "$cfg/config.lisp" <<'LISP'
(dir "~/marks/tilde-owned")
LISP
run sync --backend-dir "$cfg/backends"
# shellcheck disable=SC2088  # shtar expands ~ itself; the shell must pass it through.
tilde='~/marks/tilde-owned'
run forget dir "$tilde"
expect_code "forget runs on a ~ path" 0
expect_in   "and expands ~ the way the config did" "forgot dir $home/marks/tilde-owned"
: > "$cfg/config.lisp"
run sync
expect_code "a forgotten line is not an orphan" 0
expect_file "deleting a forgotten line removes nothing" "$home/marks/a"
run forget mark a
expect_in   "forgetting twice says there is nothing" "nothing recorded"

if command -v flock >/dev/null; then   # util-linux; macOS has none
state=$home/.local/state/shtar
mkdir -p "$state"
# The holder signals inside the lock, so "sync runs too early" cannot happen.
rm -f "$tmp/lock-held" "$tmp/lock-release"
flock "$state/record.sexp.lock" sh -c ': > "$1/lock-held"; while [ ! -e "$1/lock-release" ]; do sleep 0.05; done' sh "$tmp" &
holder=$!
if wait_for "$tmp/lock-held"; then :; else bad "the lock holder never took the lock"; fi
printf '(mark "b")\n' > "$cfg/config.lisp"
run sync
expect_code "a second sync while one holds the record is refused" 3
expect_in   "and says why" "another shtar is changing this machine"
expect_no_file "and installs nothing" "$home/marks/b"
: > "$tmp/lock-release"
wait "$holder"   # killing flock would leave its sleep holding the lock
run sync
expect_code "once it is free, sync runs" 0
else ok "one writer at a time (skipped: no flock command here)"; fi

cat > "$cfg/backends/base.lisp" <<'LISP'
(defbackend base
  :check  "test -f \"$HOME/marks/base-\"{1}"
  :apply  "mkdir -p \"$HOME/marks\" && : > \"$HOME/marks/base-\"{1}"
  :revert "echo base >> \"$HOME/removed.log\" && rm -f \"$HOME/marks/base-\"{1}")
LISP
cat > "$cfg/backends/onbase.lisp" <<'LISP'
(defbackend onbase
  :after (base)
  :check  "test -f \"$HOME/marks/on-\"{1}"
  :apply  "test -f \"$HOME/marks/base-\"{1} && : > \"$HOME/marks/on-\"{1}"
  :revert "echo onbase >> \"$HOME/removed.log\" && rm -f \"$HOME/marks/on-\"{1}")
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
run help claim
expect_code "claim has a verb page" 0
expect_in   "and the page says what it does" "Claim an entry in the record"
: > "$cfg/config.lisp"
run sync
expect_no_file "a claimed line, deleted, is removed" "$home/marks/byhand"

cat > "$cfg/backends/full.lisp" <<'LISP'
(defbackend full
  :check  "test -f {1}"
  :apply  "mkdir -p \"$(dirname -- {1})\" && : > {1}"
  :revert "rm -f {1}")
LISP
mkdir -p "$home/marks"; : > "$home/marks/byhand-tilde"
# shellcheck disable=SC2088  # shtar expands ~ itself; the shell must pass it through.
tilde='~/marks/byhand-tilde'
printf '(full "~/marks/byhand-tilde")\n' > "$cfg/config.lisp"
run claim full "$tilde"
expect_code "claim runs on a ~ path" 0
run sync
expect_file "a claimed ~ path is still declared, so it stays" "$home/marks/byhand-tilde"
: > "$cfg/config.lisp"
run sync
expect_no_file "and a claimed ~ path is removed when its line is deleted" "$home/marks/byhand-tilde"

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
run emit sh
expect_code "emit sh stops when the :before-sync hook stops sync" 3
expect_in   "and emit says why" "1 statement planned, 1 missing"
expect_not_in "and writes no script" "#!/bin/sh"
cp -r "$root/lib" "$cfg/"
cat > "$cfg/config.lisp" <<'LISP'
(include "guard")
(setf *guard-limit* nil)
(push "mark keep" *protected*)
(mark "keep")
(add-hook :before-sync 'note)
(defun note (plan)
  (with-open-file (s (merge-pathnames "hook-ran" (home)) :direction :output
                     :if-exists :append :if-does-not-exist :create)
    (write-line "ran" s))
  nil)
LISP
run sync
expect_code "a protected mark syncs" 0
cat > "$cfg/config.lisp" <<'LISP'
(include "guard")
(setf *guard-limit* nil)
(push "mark keep" *protected*)
(add-hook :before-sync 'note)
(defun note (plan)
  (with-open-file (s (merge-pathnames "hook-ran" (home)) :direction :output
                     :if-exists :append :if-does-not-exist :create)
    (write-line "ran" s))
  nil)
LISP
run emit sh
expect_code "emit sh refuses a protected removal before any hook runs" 3
expect_in   "and a guard-refused emit names the protected removal" "which *protected* names"
expect_no_file "and a guard-refused emit runs no :before-sync hook" "$home/hook-ran"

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
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "mark keep" *protected*)\n(absent (mark "keep"))\n' > "$cfg/config.lisp"
run sync
expect_code "a protected removal stops even with no count limit" 3
expect_in   "a protected removal is refused at any count" "which *protected* names"
expect_in   "and it says SHTAR_GUARD=off lets one run through" "SHTAR_GUARD=off lets one run through"
expect_file "and kept" "$home/marks/keep"
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/keep" *protected*)\n(dir "~/keep")\n' > "$cfg/config.lisp"
run sync --backend-dir "$cfg/backends"
expect_code "a tilde-protected directory syncs" 0
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/keep" *protected*)\n' > "$cfg/config.lisp"
run sync --backend-dir "$cfg/backends"
expect_code "a protection written with ~ refuses the expanded removal" 3
expect_in   "and the refusal names the protected removal" "which *protected* names"
if [ -d "$home/keep" ]; then ok "and the tilde-protected directory is kept"; else bad "and the tilde-protected directory is kept"; fi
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
cp "$cfg/config.lisp" "$tmp/edit-before.lisp"
run add nosuchbackend x --backend-dir "$cfg/backends"
expect_code "add refuses a backend that does not exist" 2
if cmp -s "$tmp/edit-before.lisp" "$cfg/config.lisp"; then
    ok "and an unknown backend leaves the config untouched"
else
    bad "and an unknown backend leaves the config untouched"
fi
run add list x --backend-dir "$cfg/backends"
expect_code "add refuses a CL function that is not a backend" 2
if cmp -s "$tmp/edit-before.lisp" "$cfg/config.lisp"; then ok "and a CL function leaves the config untouched"; else bad "and a CL function leaves the config untouched"; fi
run add dir --backend-dir "$cfg/backends"
expect_code "add refuses a statement the reader would reject" 2
if cmp -s "$tmp/edit-before.lisp" "$cfg/config.lisp"; then ok "and a rejected statement leaves the config untouched"; else bad "and a rejected statement leaves the config untouched"; fi
run check --backend-dir "$cfg/backends"
expect_code "and the config still reads after the refusals" 0

section
### managers: one line, whichever manager this machine has -----------------
# The choice is made at read time from PATH, so check, sync, emit and the
# record see an ordinary statement. A manager whose program is absent is
# stepped over, not chosen because it was written first.

cp -r "$root/lib" "$cfg/"
cat > "$cfg/config.lisp" <<'LISP'
(include "managers")
(setf *managers* '((nosuchmanager "no-such-program-xyz") (mark "test")))
(pkg "alpha")
(pkg "beta" :via "mark")
(pkg "gamma" :mark "delta")
(absent (pkg "gone"))
LISP

run sync
expect_code "pkg syncs through the manager that is here" 0
expect_file "the manager whose program is absent was stepped over" "$home/marks/alpha"
expect_file "an explicit :via is obeyed" "$home/marks/beta"
expect_file "a manager can name the package differently" "$home/marks/delta"
run check
expect_code "and the lines read back as ordinary statements" 0
cat > "$cfg/config.lisp" <<'LISP'
(include "managers")
(setf *managers* '((nosuchmanager "no-such-program-xyz") (mark "test")))
(pkg "omega" :nosuchmanager "renamed")
(pkg "sigma" :nosuchmanager "zzz" :mark "sigma-renamed")
LISP
run sync --backend-dir "$cfg/backends"
expect_code "a rename under a missing manager does not choose that manager" 0
expect_file "the package is declared by the manager that is here" "$home/marks/omega"
expect_file "and the rename for the chosen manager is the one used" "$home/marks/sigma-renamed"

# A manager this machine does not have, whose backend is defined: the line is
# declared and skipped, so one file still serves a machine that lacks it.
cat > "$cfg/backends/ghost.lisp" <<'LISP'
(defbackend ghost
  :check  "ghost-query -q {1}"
  :apply  "ghost-install -y {1}"
  :revert "ghost-remove -y {1}")
LISP
cat > "$cfg/config.lisp" <<'LISP'
(include "managers")
(setf *managers* '((ghost "ghost-query")))
(pkg "epsilon")
LISP
run sync
expect_code "a manager this machine lacks is a skip, not a failure" 0
expect_in   "and it says which program is missing" "this machine has no ghost-install"
expect_no_file "and installed nothing" "$home/marks/epsilon"

cat > "$cfg/config.lisp" <<'LISP'
(include "managers")
(setf *managers* '((nosuchbackend "test")))
(pkg "zeta")
LISP
run sync
expect_code "a manager with no backend is a config error" 2
expect_in   "and names it" "nosuchbackend is not a backend here"

section
### emit sh is a shell script ------------------------------------------------
# It was not: the sh renderer wrote Lisp comments, so the one artefact meant to
# carry a config to a machine without shtar would not parse there.

cat > "$cfg/config.lisp" <<'LISP'
(mark "nine")
(absent (mark "ten"))
LISP

out=$("$SHTAR" emit sh 2>/dev/null)
code=$?
expect_code "emit sh exits 0" 0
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
  :timeout 0.2
  :check "false"
  :apply "sh -c 'sleep 0.5; : > \"$HOME/survived\"'")
LISP
printf '(tree "x")\n' > "$cfg/config.lisp"

run sync
expect_code "a command backend over :timeout fails rather than hanging" 1
expect_in   "and says it timed out" "timed out"
if wait_for "$home/survived" 20; then bad "the command it abandoned was stopped with it"; else ok "the command it abandoned was stopped with it"; fi
if command -v sbcl >/dev/null 2>&1; then
    if sbcl --noinform --non-interactive --disable-debugger --load "$root/test/process-test.lisp" > "$tmp/process.out" 2>&1; then
        ok "a timed-out process is closed, not leaked"
    else
        bad "a timed-out process is closed, not leaked"; sed -n '1,6p' "$tmp/process.out"
    fi
fi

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

cat > "$cfg/backends/sudoer.lisp" <<'LISP'
(defbackend sudoer
  :check  "ghost-query -q {1}"
  :apply  "sudo ghost-install -y {1}")
LISP
mkdir -p "$home/fakebin"
cat > "$home/fakebin/sudo" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/sudo.log"
exec "$@"
SH
chmod +x "$home/fakebin/sudo"
printf '(sudoer "y")\n' > "$cfg/config.lisp"
out=$(PATH="$home/fakebin:$PATH" "$SHTAR" sync 2>&1); code=$?
expect_code "a missing manager behind sudo is still a skip" 0
expect_in   "and says what is missing" "this machine has no ghost-install"
expect_no_file "and the command was not even attempted" "$home/sudo.log"

section
### service is ok only when it is both active and enabled -------------------

cp "$root/backends/service.lisp" "$cfg/backends/"
mkdir -p "$home/fakebin"
cat > "$home/fakebin/systemctl" <<'SH'
#!/bin/sh
action=$1
unit=${3:-}
case "$action" in
    is-active)  [ -f "$HOME/active" ] ;;
    is-enabled) [ -f "$HOME/enabled" ] ;;
    enable)     : > "$HOME/active"; : > "$HOME/enabled" ;;
    disable)    rm -f "$HOME/active" "$HOME/enabled" ;;
    *) exit 1 ;;
esac
SH
cat > "$home/fakebin/sudo" <<'SH'
#!/bin/sh
exec "$@"
SH
chmod +x "$home/fakebin/systemctl" "$home/fakebin/sudo"
printf '(service "thing")\n' > "$cfg/config.lisp"
: > "$home/active"
out=$(PATH="$home/fakebin:$PATH" "$SHTAR" check 2>&1); code=$?
expect_code "an active but disabled service is missing" 1
expect_in   "and is reported as missing" "[ -- ] service"
: > "$home/enabled"
out=$(PATH="$home/fakebin:$PATH" "$SHTAR" check 2>&1); code=$?
expect_code "active and enabled is ok" 0
expect_in   "and is reported ok" "[ ok ] service"
rm -f "$home/enabled"
out=$(PATH="$home/fakebin:$PATH" "$SHTAR" sync 2>&1); code=$?
expect_code "sync enables a running but disabled service" 0
expect_file "and both states are now true" "$home/enabled"

section
### a warning on stderr is not an item --------------------------------------
# :list output is items. dpkg-query warns on stderr, and stderr was merged into
# the list, so --prune tried to remove the warning.

cat > "$cfg/backends/noisy.lisp" <<'LISP'
(defbackend noisy
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "echo 'noisy: warning: something odd' >&2; ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}")
LISP
mkdir -p "$home/pool" && : > "$home/pool/keep" && : > "$home/pool/gone"
printf '(noisy "keep")\n' > "$cfg/config.lisp"

run sync --prune --backend-dir "$cfg/backends"
expect_code   "prune runs" 0
expect_not_in "a warning on stderr is not treated as an item" "noisy: warning"
expect_no_file "and the item that really is gone is removed" "$home/pool/gone"
expect_file   "and the declared one is left alone" "$home/pool/keep"

section
### the record is written as it goes ----------------------------------------
# Ctrl-C on a slow manager is how a sync usually ends early. Written once at the
# end, the record forgot everything the run had installed.

cat > "$cfg/backends/gate.lisp" <<'LISP'
(defbackend gate
  :check "false"
  :apply ": > \"$HOME/gate-started\"; while [ ! -e \"$HOME/gate-open\" ]; do sleep 0.05; done")
LISP
printf '(mark "kept")\n(gate "long")\n' > "$cfg/config.lisp"

( "$SHTAR" sync >/dev/null 2>&1 ) &
pid=$!
record=$home/.local/state/shtar/record.sexp
# Two facts, both waited for rather than guessed: the gate's apply proves the
# run reached its second statement, and the record's existence proves the first
# one was saved while the run was still going. The two backends are separate
# threads, so neither fact implies the other.
if wait_for "$home/gate-started"; then :; else bad "the second statement never started"; fi
if wait_for "$record" 50; then :; else bad "the record was never written"; fi
kill -9 "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
: > "$home/gate-open"      # let the abandoned command exit
expect_file    "an interrupted sync kept a record" "$record"
expect_file_in "and it holds what was already made true" "$record" 'kept'

section
### an interrupt after an apply but before remember still keeps ownership --

cat > "$cfg/backends/slowlock.lisp" <<'LISP'
(defbackend slowlock
  :check "false"
  :apply ": > \"$HOME/slowlock-done\""
  :lock  ": > \"$HOME/slowlock-lock\"; while [ ! -e \"$HOME/slowlock-open\" ]; do sleep 0.05; done")
LISP
printf '(slowlock "x")\n' > "$cfg/config.lisp"
( "$SHTAR" sync >"$home/slowlock.out" 2>&1 ) &
pid=$!
if wait_for "$home/slowlock-lock"; then ok "the sync reached the statement's lock command"; else bad "the sync never reached the statement's lock command"; fi
kill -INT "$pid" 2>/dev/null
wait "$pid"
code=$?
if [ "$code" = 130 ]; then ok "an interrupt during the lock command exits 130"; else bad "an interrupt during the lock command exits 130 (exit $code)"; fi
record=$home/.local/state/shtar/record.sexp
expect_file "an interrupt during the lock command keeps a record" "$record"
expect_file_in "and the applied thing is recorded as owned" "$record" '"slowlock"'
if grep -F '"slowlock"' "$record" | grep -qF OWNED; then
    ok "and its ownership survives the interrupt"
else
    bad "and its ownership survives the interrupt"
fi
: > "$home/slowlock-open"

section
### Ctrl-C is one line and exit 130 -----------------------------------------

cat > "$cfg/backends/gate.lisp" <<'LISP'
(defbackend gate
  :check "false"
  :apply ": > \"$HOME/gate-started\"; while [ ! -e \"$HOME/gate-open\" ]; do sleep 0.05; done; : > \"$HOME/after-interrupt\"")
LISP
printf '(gate "x")\n' > "$cfg/config.lisp"

( "$SHTAR" sync >"$home/int.log" 2>&1 ) &
pid=$!
# Interrupt it while its command is certainly running, not after a guessed wait.
if wait_for "$home/gate-started"; then ok "the sync was running when it was interrupted"; else bad "the sync never reached its command"; fi
kill -INT "$pid" 2>/dev/null
wait "$pid"
code=$?
if [ "$code" = 130 ]; then ok "an interrupt exits 130"; else bad "an interrupt exits 130 (exit $code)"; fi
if grep -qF "Backtrace" "$home/int.log"; then bad "an interrupt is one line, not a backtrace"; else ok "an interrupt is one line, not a backtrace"; fi
: > "$home/gate-open"      # if the tree survived, this lets it write the marker
if wait_for "$home/after-interrupt" 20; then bad "the command it was running was stopped"; else ok "the command it was running was stopped"; fi

section
### rollback and edit report a failed sync in their exit code ---------------
cp -r "$root/lib" "$cfg/"
cat > "$cfg/backends/failer.lisp" <<'LISP'
(defbackend failer
  :check  "test -f \"$HOME/fail/\"{1}"
  :apply  "test -f \"$HOME/allow\" && mkdir -p \"$HOME/fail\" && : > \"$HOME/fail/\"{1}"
  :revert "rm -f \"$HOME/fail/\"{1}")
LISP
printf '(include "history")\n(failer "a")\n' > "$cfg/config.lisp"
: > "$home/allow"
run sync
expect_file "the failer fixture installed its first statement" "$home/fail/a"
printf '(include "history")\n(failer "a")\n(mark "b")\n' > "$cfg/config.lisp"
run sync
rm -f "$home/fail/a" "$home/allow"
run rollback 1
expect_code "rollback exits non-zero when its sync failed" 1
expect_in   "and the failure is reported" "[FAIL]"
printf '(include "edit")\n' > "$cfg/config.lisp"
run add failer x
expect_code "add exits non-zero when the sync it ran failed" 1

section
### a recorded orphan that --prune also lists is counted once ---------------
cat > "$cfg/backends/pool.lisp" <<'LISP'
(defbackend pool
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1}")
LISP
printf '(pool "alpha")\n' > "$cfg/config.lisp"
run sync
printf '(setf *guard-limit* 1)\n' > "$cfg/config.lisp"
run sync --prune --backend-dir "$cfg/backends"
expect_code "one orphan listed twice is one removal" 0
expect_no_file "and it is removed" "$home/pool/alpha"

section
### the guard ignores an orphan its backend :when declines ----------------
cat > "$cfg/backends/conditional.lisp" <<'LISP'
(defbackend conditional
  :check  "test -f \"$HOME/conditional/\"{1}"
  :apply  "mkdir -p \"$HOME/conditional\" && : > \"$HOME/conditional/\"{1}"
  :revert "rm -f \"$HOME/conditional/\"{1}"
  :when   conditional-on)
LISP
printf '(conditional "thing")\n(defun conditional-on (statement) (declare (ignore statement)) t)\n' > "$cfg/config.lisp"
run sync
printf '(setf *protected* (list "conditional thing"))\n(defun conditional-on (statement) (declare (ignore statement)) nil)\n' > "$cfg/config.lisp"
run sync
expect_code "a declined orphan is not guarded" 0
expect_in   "sync skips it" "skipped: :when said not here"
expect_file "and leaves it" "$home/conditional/thing"

section
### prune takes things out in reverse :after order -------------------------
cat > "$cfg/backends/base.lisp" <<'LISP'
(defbackend base
  :check "true"
  :list "printf 'b\n'"
  :revert "echo base >> \"$HOME/prune-order.log\"")
LISP
cat > "$cfg/backends/tool.lisp" <<'LISP'
(defbackend tool
  :after (base)
  :check "true"
  :list "printf 't\n'"
  :revert "echo tool >> \"$HOME/prune-order.log\"")
LISP
: > "$cfg/config.lisp"
run sync --prune --no-record --backend-dir "$cfg/backends"
expect_code "prune with dependent backends succeeds" 0
if [ "$(sed -n 1p "$home/prune-order.log" 2>/dev/null)" = tool ] && [ "$(sed -n 2p "$home/prune-order.log" 2>/dev/null)" = base ]; then
    ok "prune removes dependents before what they depend on"
else
    bad "prune removes dependents before what they depend on ($(tr '\n' ' ' < "$home/prune-order.log" 2>/dev/null))"
fi

section
### rollback names a backend the config no longer defines ------------------
cp -r "$root/lib" "$cfg/"
cat > "$cfg/config.lisp" <<'LISP'
(include "history")
(defbackend onceonly
  :check  "test -f \"$HOME/onceonly/\"{1}"
  :apply  "mkdir -p \"$HOME/onceonly\" && : > \"$HOME/onceonly/\"{1}")
(onceonly "a")
LISP
run sync
printf '(include "history")\n(mark "b")\n' > "$cfg/config.lisp"
run sync
run rollback 1
expect_code "rollback refuses a generation whose backend is gone" 2
expect_in   "and names the missing backend" "onceonly is not defined in this config"

section
### history does not invent a diff for the oldest kept record ---------------
cp -r "$root/lib" "$cfg/"
printf '(include "history")\n(include "edit")\n' > "$cfg/config.lisp"
run add mark a
run add mark b
run add mark c
run add mark d
run add mark e
run add mark f
run history
if printf '%s
' "$out" | grep -q '^5: +'; then
    bad "the oldest kept record is not shown as all additions"
else
    ok "the oldest kept record is not shown as all additions"
fi
expect_in "history still lists the oldest generation" "5: mark a"

section
### emit sh skips a completely absent manager ------------------------------
cat > "$cfg/backends/ghost.lisp" <<'LISP'
(defbackend ghost
  :check "nosuch-ghost-check {1}"
  :apply "nosuch-ghost-apply {1}")
LISP
printf '(ghost "x")\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "sync skips a manager this machine does not have" 0
expect_in   "and says why" "this machine has no nosuch-ghost-apply"
run emit sh
printf '%s
' "$out" > "$home/ghost.sh"
sh "$home/ghost.sh" >/dev/null 2>&1; code=$?
expect_code "the emitted script skips it too" 0

section
### a check that could not run is not a statement that is absent ----------
# A check program this machine does not have used to read as `no', so an absent
# line looked satisfied and an owned orphan was dropped from the record.
cat > "$cfg/backends/uncertain.lisp" <<'LISP'
(defbackend uncertain
  :check  "no-such-query {1}"
  :apply  "mkdir -p \"$HOME/uncertain\" && : > \"$HOME/uncertain/\"{1}"
  :revert "rm -f \"$HOME/uncertain/\"{1}")
LISP
printf '(absent (uncertain "x"))\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "an absent line whose check cannot run fails" 1
expect_in   "and is reported as a failure" "[FAIL] uncertain"
expect_not_in "and is not called satisfied" "[ ok ] uncertain"
cat > "$cfg/backends/held.lisp" <<'LISP'
(defbackend held
  :check  "test -f \"$HOME/held/\"{1}"
  :apply  "mkdir -p \"$HOME/held\" && : > \"$HOME/held/\"{1}"
  :revert "rm -f \"$HOME/held/\"{1}")
LISP
printf '(held "one")\n' > "$cfg/config.lisp"
run sync
expect_code "a thing is installed and recorded" 0
cat > "$cfg/backends/held.lisp" <<'LISP'
(defbackend held
  :check  "no-such-query {1}"
  :apply  "mkdir -p \"$HOME/held\" && : > \"$HOME/held/\"{1}"
  :revert "rm -f \"$HOME/held/\"{1}")
LISP
printf '' > "$cfg/config.lisp"
run sync
expect_code "an orphan whose check cannot run fails" 1
expect_in   "and names the program it could not run" "this machine has no no-such-query"
expect_file "and the thing is left alone" "$home/held/one"
cat > "$cfg/backends/held.lisp" <<'LISP'
(defbackend held
  :check  "test -f \"$HOME/held/\"{1}"
  :apply  "mkdir -p \"$HOME/held\" && : > \"$HOME/held/\"{1}"
  :revert "rm -f \"$HOME/held/\"{1}")
LISP
run check
expect_code "the record entry is still there once the check can run again" 1
expect_in   "so check still reports the orphan" "[orph] held"

section
### a statement the tool cannot check is not a pass ------------------------
cat > "$cfg/backends/unprobed.lisp" <<'LISP'
(defbackend unprobed
  :apply  "true"
  :revert "true")
LISP
printf '(unprobed "x")\n' > "$cfg/config.lisp"
run check
expect_code "check over a statement with no :check exits 1" 1
expect_in   "and shows it as unverified" "[ ? ] unprobed"

section
### a listing that repeats itself is one item -------------------------------
cat > "$cfg/backends/dupe.lisp" <<'LISP'
(defbackend dupe
  :check  "false"
  :apply  "true"
  :revert "echo removed >> \"$HOME/dupe.log\""
  :list   "printf 'same\\nsame\\nother\\n'")
LISP
printf '' > "$cfg/config.lisp"
run adopt dupe
expect_code "adopt over a listing that repeats itself succeeds" 0
if [ "$(printf '%s\n' "$out" | grep -c '^(dupe')" = 2 ]; then
    ok "adopt names the repeated item once"
else
    bad "adopt names the repeated item once"; printf '%s\n' "$out" | head -5
fi
printf '(dupe "kept")\n' > "$cfg/config.lisp"
run sync --prune --no-record --backend-dir "$cfg/backends"
expect_code "prune over a listing that repeats itself succeeds" 0
expect_lines "and removes the repeated item once" "$home/dupe.log" 2

section
### check does not promise a removal the guard will refuse ------------------
cp -r "$root/lib" "$cfg/"
cat > "$cfg/backends/gone.lisp" <<'LISP'
(defbackend gone
  :check  "test -f \"$HOME/gone/\"{1}"
  :apply  "mkdir -p \"$HOME/gone\" && : > \"$HOME/gone/\"{1}"
  :revert "rm -f \"$HOME/gone/\"{1}")
LISP
printf '(gone "one")\n' > "$cfg/config.lisp"
run sync
expect_file "the thing is installed and owned" "$home/gone/one"
printf '(include "guard")\n(setf *guard-limit* 0)\n' > "$cfg/config.lisp"
run check
expect_code "check over an orphan the guard refuses exits 1" 1
expect_in   "and says the guard will not remove it" "sync will not remove it"
expect_not_in "and does not promise the removal" "sync will remove it"

section
### a policy that raises fails only the statement it judged ---------------
cat > "$cfg/backends/pol.lisp" <<'LISP'
(defun moody (statement)
  (if (string= (arg-string (first (statement-args statement))) "slow")
      (sb-ext:with-timeout 0.01 (sleep 1))
      t))
(defbackend pol
  :when  moody
  :check "false"
  :apply "echo applied >> \"$HOME/pol.log\"")
LISP
printf '(pol "fine")\n(pol "slow")\n(pol "also")\n' > "$cfg/config.lisp"
run check
expect_code "check with a timed-out :when exits 1" 1
expect_in   "the timed-out statement is the one that failed" "[FAIL] pol     slow"
expect_in   "and the message names the backend and :when" "backend \"pol\": :when function signalled"
expect_in   "the statement before it is still checked" "[ -- ] pol     fine"
expect_in   "and the one after it too" "[ -- ] pol     also"
run sync --no-record
expect_code "sync with a timed-out :when exits 1" 1
expect_lines "and the other two statements were still applied" "$home/pol.log" 2

section
### a statement with no apply command is a failure --------------------------
cat > "$cfg/backends/noway.lisp" <<'LISP'
(defbackend noway
  :check "false")
LISP
printf '(noway "x")\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "sync of a statement the backend cannot apply exits 1" 1
expect_in   "and is reported as a failure" "[FAIL] noway"
expect_in   "and says which action is missing" "has no apply command"
run check
expect_code "check over the same statement exits 1" 1

section
### init leaves no half-written config and reports a refused write as 3 -----
run init "$tmp/fresh-again"
expect_code "init writes a config" 0
expect_no_file "and leaves no temporary file behind" "$tmp/fresh-again/config.tmp"
(cd "$tmp" && "$SHTAR" init relcfg > "$tmp/rel-init.out" 2>&1)
code=$?
expect_code "init accepts a relative directory" 0
expect_file "and writes its config there" "$tmp/relcfg/config.lisp"
expect_no_file "with no temporary file left" "$tmp/relcfg/config.tmp"
mkdir -p "$tmp/keep-tmp"
printf 'the user\047s own data\n' > "$tmp/keep-tmp/config.tmp"
run init "$tmp/keep-tmp"
expect_code "init writes a config beside an unrelated config.tmp" 0
expect_file_in "and leaves the user's config.tmp untouched" "$tmp/keep-tmp/config.tmp" "the user's own data"
expect_file "and writes the config.lisp" "$tmp/keep-tmp/config.lisp"
mkdir -p "$home/locked"
chmod 500 "$home/locked"
if [ "$(id -u)" = 0 ]; then
    ok "init into an unwritable directory is exit 3 (skipped: root writes through 500)"
else
    run init "$home/locked"
    expect_code "init into an unwritable directory is exit 3" 3
    expect_no_file "and leaves no config behind" "$home/locked/config.lisp"
    expect_no_file "and no temporary file behind" "$home/locked/config.tmp"
fi
chmod 700 "$home/locked"
mkdir -p "$tmp/notdir"
printf 'a file, not a directory\n' > "$tmp/notdir/blocker"
run init "$tmp/notdir/blocker/config"
expect_code "init under a parent that is a file exits 3" 3
expect_in   "and names the path it could not create" "blocker"
expect_no_file "and writes no config through the file" "$tmp/notdir/blocker/config/config.lisp"

section
### the repl survives a form the reader refuses ---------------------------
printf '(mark "repl")\n' > "$cfg/config.lisp"
printf ')\n(+ 1 2)\n:quit\n' | "$SHTAR" repl > "$home/repl-bad.out" 2>&1
code=$?
expect_code "repl exits 0 after a reader error" 0
expect_file_in "the reader's complaint is a message" "$home/repl-bad.out" "; unmatched"
expect_file_in "and the next line still evaluates" "$home/repl-bad.out" "3"

section
### emit sh fails a check that cannot run instead of applying -------------
cat > "$cfg/backends/uncertain.lisp" <<'LISP'
(defbackend uncertain
  :check  "no-such-query {1}"
  :apply  "mkdir -p \"$HOME/uncertain\" && : > \"$HOME/uncertain/\"{1}"
  :revert "rm -f \"$HOME/uncertain/\"{1}")
LISP
printf '(uncertain "x")\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh writes the uncertain script" 0
printf '%s\n' "$out" > "$home/uncertain.sh"
sh "$home/uncertain.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted script fails when the check program cannot run" 1
expect_no_file "and does not run the action" "$home/uncertain/x"
printf '(absent (uncertain "x"))\n' > "$cfg/config.lisp"
run emit sh
printf '%s\n' "$out" > "$home/uncertain-absent.sh"
sh "$home/uncertain-absent.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted absent script fails when the check program cannot run" 1

section
### emit sh fails a missing check when the action's program is unguessable --
cat > "$cfg/backends/grouped.lisp" <<'LISP'
(defbackend grouped
  :check  "no-such-check {1}"
  :apply  "\"mkdir\" -p \"$HOME/g\" && : > \"$HOME/g\"/{1}"
  :revert "\"rm\" -f \"$HOME/g\"/{1}")
LISP
printf '(grouped "x")\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "sync fails when the check program is missing and the action program is unguessable" 1
expect_no_file "and sync does not run the action" "$home/g/x"
run emit sh
expect_code "emit sh writes the grouped script" 0
printf '%s\n' "$out" > "$home/grouped.sh"
sh "$home/grouped.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted script fails when the check program is missing and the action program is unguessable" 1
expect_no_file "and it does not run the action either" "$home/g/x"
printf '(absent (grouped "x"))\n' > "$cfg/config.lisp"
run emit sh
printf '%s\n' "$out" > "$home/grouped-absent.sh"
sh "$home/grouped-absent.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted absent script fails when the check program is missing and the revert program is unguessable" 1

section
### emit sh only fails a missing action where sync would need it ------------
cat > "$cfg/backends/checkonly.lisp" <<'LISP'
(defbackend checkonly :check "true")
LISP
printf '(checkonly "x")\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh writes the check-only script" 0
printf '%s\n' "$out" > "$home/checkonly.sh"
sh "$home/checkonly.sh" >/dev/null 2>&1
code=$?
expect_code "a check-only statement already satisfied exits 0" 0
cat > "$cfg/backends/checkfalse.lisp" <<'LISP'
(defbackend checkfalse :check "false")
LISP
printf '(absent (checkfalse "x"))\n' > "$cfg/config.lisp"
run emit sh
printf '%s\n' "$out" > "$home/checkfalse.sh"
sh "$home/checkfalse.sh" >/dev/null 2>&1
code=$?
expect_code "a check-only absent statement already satisfied exits 0" 0

section
### emit sh omits an orphan its backend cannot revert -----------------------
cat > "$cfg/backends/once.lisp" <<'LISP'
(defbackend once
  :check "test -f \"$HOME/once/{1}\""
  :apply "mkdir -p \"$HOME/once\" && : > \"$HOME/once/\"{1}")
LISP
printf '(once "a")\n' > "$cfg/config.lisp"
run sync
expect_code "the one-way backend installs and records" 0
expect_file "and the thing is there" "$home/once/a"
: > "$cfg/config.lisp"
run emit sh
expect_code "emit sh writes the one-way orphan script" 0
expect_not_in "the emitted script leaves out the unforgotten orphan" "no revert command"
printf '%s\n' "$out" > "$home/once.sh"
sh "$home/once.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted script exits 0 for a forgotten orphan" 0
expect_file "and leaves the unforgotten thing in place" "$home/once/a"
run sync
expect_code "sync forgets an orphan it cannot revert" 0
expect_in "and says it was forgotten" "[forg]"

section
### emit sh reverts same-backend orphans in sync's order --------------------
cat > "$cfg/backends/logorder.lisp" <<'LISP'
(defbackend logorder
  :check  "test -f \"$HOME/logs/\"{1}"
  :apply  "mkdir -p \"$HOME/logs\" && echo add {1} >> \"$HOME/order.log\" && : > \"$HOME/logs/\"{1}"
  :revert "echo rm {1} >> \"$HOME/order.log\" && rm -f \"$HOME/logs/\"{1}")
LISP
printf '(logorder "a")\n(logorder "b")\n' > "$cfg/config.lisp"
run sync
expect_code "the logging backend installs both" 0
expect_file "the logging backend made its marker" "$home/logs/a"
: > "$cfg/config.lisp"
run emit sh
printf '%s\n' "$out" > "$home/logorder.sh"
sh "$home/logorder.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted orphan reverts succeed" 0
if [ "$(tr '\n' ' ' < "$home/order.log")" = "add a add b rm b rm a " ]; then
    ok "emit sh reverts same-backend orphans in sync's order"
else
    bad "emit sh reverts same-backend orphans in sync's order (got: $(tr '\n' ' ' < "$home/order.log"))"
fi

section
### emit sexp keeps a newline in the config path inside its comment --------
nlcfg=$(printf '%s/nl\n(dir "injected").lisp' "$cfg")
printf '(mark "one")\n' > "$nlcfg"
run emit sexp --config "$nlcfg"
expect_code "emit sexp reads a config path with a newline" 0
if printf '%s\n' "$out" | grep -q '^(dir "injected")'; then
    bad "emit sexp keeps the path on the comment line"
else
    ok "emit sexp keeps the path on the comment line"
fi
rm -f "$nlcfg"

section
### emit sexp quotes a backend name that needs |...| ------------------------
cat > "$cfg/backends/quoted.lisp" <<'LISP'
(defbackend |my backend| :check "test -d {1}" :apply "mkdir -p -- {1}")
(defbackend |paren (name)| :check "test -d {1}" :apply "mkdir -p -- {1}")
(defbackend |a\|b\\c| :check "test -d {1}" :apply "mkdir -p -- {1}")
LISP
cat > "$cfg/config.lisp" <<'LISP'
(|MY BACKEND| "~/x")
(|PAREN (NAME)| "~/y")
(|A\|B\\C| "~/z")
LISP
out=$("$SHTAR" emit sexp 2>/dev/null)
code=$?
expect_code "emit sexp writes a backend whose name needs quoting" 0
printf '%s\n' "$out" > "$home/quoted.lisp"
if grep -qF '(|MY BACKEND| "~/x")' "$home/quoted.lisp"; then
    ok "emit sexp names the backend verb as a readable symbol token"
else
    bad "emit sexp names the backend verb as a readable symbol token"; grep 'MY' "$home/quoted.lisp"
fi
if grep -qF '(|A\|B\\C| "~/z")' "$home/quoted.lisp"; then
    ok "emit sexp escapes a bar and a backslash inside the verb name"
else
    bad "emit sexp escapes a bar and a backslash inside the verb name"; grep 'B' "$home/quoted.lisp"
fi
run check --config "$home/quoted.lisp"
expect_code "the emitted config reads back and finds its backends" 1
expect_in "and the quoted statement keeps its backend" "my backend"
grep -v '^;;' "$home/quoted.lisp" | grep -v '^$' > "$home/quoted-one.stmts"
"$SHTAR" emit sexp --config "$home/quoted.lisp" 2>/dev/null | grep -v '^;;' | grep -v '^$' > "$home/quoted-two.stmts"
if cmp -s "$home/quoted-one.stmts" "$home/quoted-two.stmts"; then
    ok "the quoted backend emits the same statements on a second pass"
else
    bad "the quoted backend emits the same statements on a second pass"
    diff "$home/quoted-one.stmts" "$home/quoted-two.stmts" | head
fi

section
### emit sexp quotes a backend whose name reads like a malformed number -----
cat > "$cfg/backends/ratio.lisp" <<'LISP'
(defbackend |1/0| :check "true" :apply "true")
LISP
printf '(|1/0| "x")\n' > "$cfg/config.lisp"
run emit sexp
expect_code "emit sexp writes a config with a backend named 1/0" 0
printf '%s\n' "$out" > "$home/ratio.lisp"
if grep -qF '(|1/0| "x")' "$home/ratio.lisp"; then
    ok "emit sexp bar-quotes a name the reader would reject"
else
    bad "emit sexp bar-quotes a name the reader would reject"; cat "$home/ratio.lisp"
fi
run check --config "$home/ratio.lisp"
expect_code "the emitted 1/0 config reads back" 0
expect_in   "and names the backend as written" "[ ok ] 1/0"

section
### emit sh keeps a newline in a Lisp backend name inside its comment ------
cat > "$cfg/config.lisp" <<'LISP'
(defbackend |evil
: > pwned #| :lisp (lambda (action args) t))
(|EVIL
: > PWNED #| "x")
LISP
out=$("$SHTAR" emit sh 2>/dev/null)
code=$?
expect_code "emit sh writes a script for a Lisp backend named with a newline" 0
printf '%s\n' "$out" > "$home/evil.sh"
if sh -n "$home/evil.sh" 2>/dev/null; then ok "the script with the odd backend name is valid shell"; else bad "the script with the odd backend name is valid shell"; fi
if grep -qiF 'backend evil\x0a: > pwned # is a Lisp function' "$home/evil.sh"; then
    ok "the backend name is escaped onto the comment line"
else
    bad "the backend name is escaped onto the comment line"; grep 'backend' "$home/evil.sh"
fi
( cd "$home" && HOME=$home sh "$home/evil.sh" >/dev/null 2>&1 )
code=$?
expect_code "the emitted script with the odd backend name runs clean" 0
expect_no_file "and the backend name cannot become a command" "$home/pwned"

section
### emit sh runs each template in a subshell --------------------------------
mkdir -p "$home/sub" "$home/work"
cat > "$cfg/backends/here.lisp" <<'LISP'
(defbackend here
  :check "cd \"$HOME/sub\" && test -f marker"
  :apply "cd \"$HOME/sub\" && : > marker")
LISP
cat > "$cfg/backends/exiter.lisp" <<'LISP'
(defbackend exiter
  :check "exit 1"
  :apply ": > \"$HOME/exited\"")
LISP
printf '(here "x")\n(dir "after-dir")\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh writes the stateful-template script" 0
printf '%s\n' "$out" > "$home/stateful.sh"
( cd "$home/work" && HOME=$home sh "$home/stateful.sh" >/dev/null 2>&1 )
code=$?
expect_code "a template's cd does not move the emitted script" 0
expect_file "the later relative dir lands in the script's directory" "$home/work/after-dir"
expect_no_file "and not in the directory the template cd'd to" "$home/sub/after-dir"
printf '(exiter "x")\n' > "$cfg/config.lisp"
run emit sh
printf '%s\n' "$out" > "$home/stateful-exit.sh"
( cd "$home/work" && HOME=$home sh "$home/stateful-exit.sh" >/dev/null 2>&1 )
code=$?
expect_code "a template's exit does not end the emitted script" 0
expect_file "and the apply after the failed check runs" "$home/exited"

section
### emit sh keeps :after order through a :when-refused backend -------------
cat > "$cfg/backends/base105.lisp" <<'LISP'
(defbackend base105
  :check "false"
  :apply "echo base >> \"$HOME/order2.log\"")
LISP
cat > "$cfg/backends/mid105.lisp" <<'LISP'
(defbackend mid105
  :after (base105)
  :when never105
  :check "false"
  :apply "echo mid >> \"$HOME/order2.log\"")
LISP
cat > "$cfg/backends/top105.lisp" <<'LISP'
(defbackend top105
  :after (mid105)
  :check "false"
  :apply "echo top >> \"$HOME/order2.log\"")
LISP
cat > "$cfg/config.lisp" <<'LISP'
(top105 "x")
(mid105 "x")
(base105 "x")
(defun never105 (statement) (declare (ignore statement)) nil)
LISP
rm -f "$home/order2.log"
run sync
expect_code "the :after chain through a refused backend syncs" 0
if [ "$(cat "$home/order2.log" 2>/dev/null | tr -d '\n')" = "basetop" ]; then
    ok "sync orders through the refused backend"
else
    bad "sync orders through the refused backend (got: $(cat "$home/order2.log" 2>/dev/null | tr -d '\n'))"
fi
rm -f "$home/order2.log"
run emit sh
expect_not_in "emit sh leaves out the refused statement" "echo mid"
printf '%s\n' "$out" > "$home/order2.sh"
sh "$home/order2.sh" >/dev/null 2>&1
if [ "$(cat "$home/order2.log" 2>/dev/null | tr -d '\n')" = "basetop" ]; then
    ok "emit sh keeps :after order through a refused backend"
else
    bad "emit sh keeps :after order through a refused backend (got: $(cat "$home/order2.log" 2>/dev/null | tr -d '\n'))"
fi

section
### symlink refuses a real directory as its destination ---------------------
mkdir -p "$home/dir" "$home/src"
printf '(symlink "%s/src" "%s/dir")\n' "$home" "$home" > "$cfg/config.lisp"
run sync
expect_code "symlink onto a real directory fails" 1
expect_in   "and says the apply failed" "[FAIL] symlink"
expect_no_file "and creates no link inside the directory" "$home/dir/src"

section
### a declined statement never runs the group's batch command --------------
cat > "$cfg/backends/condmany.lisp" <<'LISP'
(defbackend condmany
  :when (lambda (statement) (declare (ignore statement)) nil)
  :check "false"
  :check-many "printf x >> \"$HOME/ran\"; printf 'one\\n'")
LISP
printf '(condmany "one")\n(condmany "two")\n' > "$cfg/config.lisp"
run check
expect_code "check with only declined statements exits 0" 0
expect_no_file "no batch command ran for the declined group" "$home/ran"
expect_in "and the statements are skipped" "2 statements: 2 skipped"

section
### check asks :when once per statement, batch or not ------------------------
cat > "$cfg/backends/oncewhen.lisp" <<'LISP'
(defbackend oncewhen
  :when (lambda (statement)
          (declare (ignore statement))
          (with-open-file (s (concatenate 'string (sb-ext:posix-getenv "HOME") "/when.log")
                             :direction :output :if-exists :append :if-does-not-exist :create)
            (write-line "when" s))
          t)
  :check "false"
  :check-many "printf 'alpha\\n'")
LISP
printf '(oncewhen "alpha")\n(oncewhen "beta")\n' > "$cfg/config.lisp"
run check
expect_code "check with a logging :when exits 1" 1
expect_in   "the batch answer still reports what is satisfied" "[ ok ] oncewhen  alpha"
expect_in   "and what is missing" "[ -- ] oncewhen  beta"
expect_lines "check asks :when once per statement, not once for the batch and once for the probe" "$home/when.log" 2

section
### check probes each absent statement once ---------------------------------
cat > "$cfg/backends/b.lisp" <<'LISP'
(defbackend b
  :check "printf 'x\\n' >> \"$HOME/probes.log\"; exit 1"
  :apply "true"
  :revert "true")
LISP
printf '(absent (b "x"))\n' > "$cfg/config.lisp"
run check
expect_lines "the check command ran once, not once per guard pass" "$home/probes.log" 1

section
### one locked install writes one record change and one generation ----------
cp -r "$root/lib" "$cfg/"
cat > "$cfg/backends/ver.lisp" <<'LISP'
(defbackend ver
  :check  "test -f \"$HOME/ver/\"{1}"
  :apply  "mkdir -p \"$HOME/ver\" && v=${SHTAR_LOCK:-1.0}; echo $v > \"$HOME/ver/\"{1}"
  :revert "rm -f \"$HOME/ver/\"{1}"
  :lock   "cat \"$HOME/ver/\"{1}")
LISP
printf '(include "history")\n(mark "a")\n' > "$cfg/config.lisp"
run sync
expect_code "the first change syncs" 0
printf '(include "history")\n(mark "a")\n(ver "tool")\n' > "$cfg/config.lisp"
run sync
expect_code "the locked install syncs" 0
expect_file "the locked thing is installed" "$home/ver/tool"
state=$home/.local/state/shtar
expect_file_in "generation 1 holds the earlier change" "$state/record.sexp.1" '"mark"'
if grep -qF '"ver"' "$state/record.sexp.1" 2>/dev/null; then
    bad "generation 1 does not hold the new entry"
else
    ok "generation 1 does not hold the new entry"
fi
expect_no_file "no phantom second generation exists" "$state/record.sexp.2"
run rollback 1
expect_code "rollback 1 succeeds" 0
expect_no_file "rollback 1 removes the locked thing" "$home/ver/tool"
expect_file "and keeps the earlier change" "$home/marks/a"

section
### an orphan removal runs before the declared statements -------------------
printf x > "$home/a"
printf x > "$home/b"
printf '(file "%s/a" "%s/out")\n' "$home" "$home" > "$cfg/config.lisp"
run sync
expect_file "the file is copied" "$home/out"
printf '(file "%s/b" "%s/out")\n' "$home" "$home" > "$cfg/config.lisp"
run sync
expect_code "renaming the source syncs" 0
expect_file "the destination the file declares still exists" "$home/out"
run check
expect_code "and check agrees" 0

section
### emit sh removes orphans before the declared statements --------------
printf '(dir "~/emit-order")\n' > "$cfg/config.lisp"
run sync
expect_code "the original dir syncs" 0
printf '(dir "~/emit-order/child")\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh writes the reordered script" 0
printf '%s\n' "$out" > "$home/emit-order.sh"
sh "$home/emit-order.sh" >/dev/null 2>&1
code=$?
expect_code "the emitted script removes the orphan before adding its child" 0
expect_file "and the child directory is there" "$home/emit-order/child"

section
### a failed check skip names the action that was not attempted -------------
cat > "$cfg/backends/ghost.lisp" <<'LISP'
(defbackend ghost
  :check  "nosuch-ghost-check {1}"
  :apply  "nosuch-ghost-apply {1}"
  :revert "nosuch-ghost-remove {1}")
LISP
printf '(ghost "x")\n' > "$cfg/config.lisp"
run sync --no-record
expect_code "the ghost statement is skipped" 0
expect_in "and names the action that was not attempted" "nosuch-ghost-apply 'x' was not attempted"
expect_not_in "not the check that did run" "nosuch-ghost-check 'x' was not attempted"

section
### emit sh refuses a removal the removal guard refuses -----------------------
cp -r "$root/lib" "$cfg/"
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/keep" *protected*)\n(dir "~/keep")\n' > "$cfg/config.lisp"
run sync
expect_code "the protected directory syncs" 0
printf '(include "guard")\n(setf *guard-limit* nil)\n(push "dir ~/keep" *protected*)\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh refuses the protected removal" 3
expect_in   "and names the protected removal" "which *protected* names"
if [ -d "$home/keep" ]; then ok "and the protected directory is kept"; else bad "and the protected directory is kept"; fi

section
### emit sh skips only the statement whose :when signals --------------------
cat > "$cfg/backends/boom.lisp" <<'LISP'
(defbackend boom
  :when (lambda (statement) (declare (ignore statement)) (error "nope"))
  :check "false"
  :apply "echo boom >> \"$HOME/ran\"")
LISP
printf '(boom "x")\n(mark "after")\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh writes a script when one :when signals" 0
expect_in   "and keeps the statement after the signalling :when" "mark after"
expect_not_in "and leaves the signalling statement out" "boom"
cat > "$cfg/backends/nofn.lisp" <<'LISP'
(defbackend nofn
  :when not-defined-anywhere
  :check "false"
  :apply ": > \"$HOME/nofn-ran\"")
LISP
printf '(nofn "x")\n(mark "after")\n' > "$cfg/config.lisp"
run emit sh
expect_code "emit sh skips a :when naming an undefined function" 0
expect_not_in "and leaves that statement out" "nofn-ran"

section
### an interrupted generation rotation keeps the previous record -------------
state=$home/.local/state/shtar
printf '(mark "one")\n' > "$cfg/config.lisp"
run sync
expect_code "the first change syncs" 0
printf '(mark "one")\n(mark "two")\n' > "$cfg/config.lisp"
run sync
expect_code "the second change syncs" 0
expect_file_in "the second change keeps the first record as generation 1" "$state/record.sexp.1" '"one"'
cat > "$cfg/config.lisp" <<'LISP'
(mark "one")
(mark "two")
(mark "three")
(setf (symbol-function 'shtar.record::rotate-generations)
      (lambda () (error "interrupted during rotation")))
LISP
run sync
expect_code "the change whose rotation failed still commits its record" 0
expect_file_in "the committed record has the new statement" "$state/record.sexp" '"three"'
expect_file_in "the previous record is kept as generation 1, not deleted" "$state/record.sexp.1" '"two"'
if grep -qF '"three"' "$state/record.sexp.1" 2>/dev/null; then
    bad "generation 1 does not hold the new record"
else
    ok "generation 1 does not hold the new record"
fi

summary
