#!/bin/sh
# fences.sh -- the promises shtar makes, each checked over a population rather
# than over an example.
#
# Every fence here asks the same question of *every* kind the tool ships, and the
# population is computed from the tree: `shtar backends' for the kinds, the
# repository's own config files for the configs, lib/managers.lisp for the
# managers. A kind added without a row in the table is red, not skipped.
#
#   sh test/run.sh <fence>     one fence, alone (see the list below)
#   sh test/run.sh             everything, which is what `make test' runs
#
# The machine is a throwaway HOME and a PATH whose managers are test/stub.sh --
# the shipped apt, brew, pacman, npm, pipx, flatpak, cargo, gsettings, service
# and github templates run for real, and install nothing.
#
# Work is counted, never timed: what a fence asserts is which commands ran and
# what the machine holds afterwards, so a loaded machine makes a fence slower
# and never red.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
SHTAR_SHIPPED=$root
export SHTAR_SHIPPED
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)   # a physical path, so record keys match on macOS
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
unset XDG_CONFIG_HOME XDG_STATE_HOME   # the record must land in the throwaway HOME
cd "$tmp" || exit 1                    # a verb that writes a relative path writes it here

. "$root/test/lib.sh"

SHTAR=$tmp/shtar                  # set by build_image: a saved image of this tree
out=""
code=0

## The machine -------------------------------------------------------------

stubs=$SHTAR_MANAGER_PROGRAMS

# A manager this machine does not have: the shipped templates are exercised by
# test/stub.sh, which keeps state under $HOME/.stub so a removal is observable.
machine() {                        # machine HOME
    rm -rf "$1" "$1.record" "$1.record".*
    mkdir -p "$1/bin" "$1/.stub"
    for program in $stubs; do ln -sf "$root/test/stub.sh" "$1/bin/$program"; done
    : > "$1/.stub/log"
    printf '# the file the file backend copies\n' > "$1/fence-src"
}

# shtar, on that machine: HOME and PATH point at the fixture, the backends and
# modules are the ones in this tree.
on() {                             # on HOME ARGS...
    run_home=$1
    shift
    out=$(HOME=$run_home PATH="$run_home/bin:$PATH" SHTAR_SHIPPED="$root" \
          "$SHTAR" "$@" --backend-dir "$root/backends" --lib-dir "$root/lib" \
                  --record "$run_home.record" 2>&1)
    code=$?
}

# shtar on a machine whose manager says no.
on_failing() {                     # on_failing HOME PROGRAM ARGS...
    run_home=$1
    program=$2
    shift 2
    out=$(HOME=$run_home PATH="$run_home/bin:$PATH" STUB_FAIL="$program" \
          SHTAR_SHIPPED="$root" \
          "$SHTAR" "$@" --backend-dir "$root/backends" --lib-dir "$root/lib" \
                  --record "$run_home.record" 2>&1)
    code=$?
}

# Does the last `on' output show any one of these keys?
answers() {                        # answers LABEL KEY...
    label=$1
    shift
    for key in "$@"; do
        if printf '%s' "$out" | grep -qF -- "$key"; then ok "$label ($key)"; return 0; fi
    done
    bad "$label (none of: $*)"
}

# A row that is a gap rather than a pass: something true today, worth saying out
# loud, and not a failure of this fence. It names the issue it would take to
# close, so the grid can say "fenced, blocked on #N" instead of "green".
gap() {
    printf 'gap  %s\n' "$1"
}

write_config() {                   # write_config DIR: the statement(s) on stdin
    mkdir -p "$1/backends"
    cat > "$1/config.lisp"
}

# What a machine holds, one line per thing: a file's checksum, a symlink's
# target, a directory's name. The record is kept outside HOME (--record) so that
# what is compared is machine state and nothing else; the stub's work log is the
# one thing that is meant to differ between two ways of arriving somewhere.
snapshot() {                       # snapshot HOME
    ( cd "$1" 2>/dev/null || return 1
      find . -type d -o -type f -o -type l | LC_ALL=C sort |
      while IFS= read -r path; do
          case $path in
              ./.stub|./.stub/log) continue ;;
              ./.stub/*) [ -d "$path" ] && continue ;;   # made by the stub, not by shtar
          esac
          if [ -L "$path" ]; then printf '%s -> %s\n' "$path" "$(readlink "$path")"
          elif [ -f "$path" ]; then printf '%s %s\n' "$path" "$(cksum < "$path" | cut -d' ' -f1)"
          else printf '%s/\n' "$path"; fi
      done )
}

# The image is built from the sources this tree has *now*: `make image'
# rebuilds whenever a source is newer, so a cached ./shtar-core never lies --
# including when test/mutants.sh edits a copy of the tree and builds there.
build_image() {
    printf 'building a saved image of this tree: '
    if make -s -C "$root" image > "$tmp/build.log" 2>&1; then
        printf 'ok\n'
    else
        printf 'FAILED\n'
        tail -20 "$tmp/build.log"
        exit 1
    fi
    printf '#!/bin/sh\nexec "%s/shtar-core" --end-runtime-options "$@"\n' "$root" > "$tmp/shtar"
    chmod +x "$tmp/shtar"
}

# The kinds this tree implements, asked of the tool itself.
implemented_kinds() {
    on "$tmp/none" backends
    printf '%s' "$out" | grep -E '^[a-z0-9-]+$' | LC_ALL=C sort
}

## The table ---------------------------------------------------------------
#
# One row per kind: the statement that declares it, and how it is made to fail.
# The names here are checked against `shtar backends' in both directions by
# fence_table, so this can go stale only in a way that is red.
#
# kind|statement|how a failing apply is produced
#   program:NAME   the manager says no (STUB_FAIL)
#   form:STATEMENT a statement that cannot be made true
#   readonly-dir   the directory the backend writes into refuses
table='
apk|(apk "fence-pkg")|program:apk
apt|(apt "fence-pkg")|program:apt-get
brew|(brew "fence-formula")|program:brew
cargo|(cargo "fence-tool")|program:cargo
dir|(dir "~/fence-dir")|form:(dir "/proc/fence-nope/inside")
dnf|(dnf "fence-pkg")|program:dnf
file|(file "~/fence-src" "~/fence-dst")|form:(file "~/fence-absent-src" "~/fence-dst")
flatpak|(flatpak "org.fence.App")|program:flatpak
github|(github "https://example.invalid/fence" "~/fence-repo")|program:git
gsettings|(gsettings "org.fence.Schema" "fence-key" "'\''fence'\''")|program:gsettings
npm|(npm "fence-pkg")|program:npm
pacman|(pacman "fence-pkg")|program:pacman
pipe|(pipe "fence-item")|readonly-dir
pipx|(pipx "fence-tool")|program:pipx
service|(service "fence.service")|program:systemctl
symlink|(symlink "~/fence-src" "~/fence-link")|form:(symlink "~/fence-src" "/proc/fence-link")
zypper|(zypper "fence-pkg")|program:zypper
'

## fence_table -------------------------------------------------------------
# The table and the tree name the same kinds, and every kind can be both probed
# and applied -- a backend with a :check and no :apply is a statement that can
# never be made true.
fence_table() {
    tree=$(implemented_kinds | tr '\n' ' ')
    named=''
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        named="$named$kind
"
    done <<EOF
$table
EOF
    named=$(printf '%s' "$named" | LC_ALL=C sort | tr '\n' ' ')
    if [ "$tree" = "$named" ]; then
        ok "the table and the tree name the same kinds ($tree)"
    else
        bad "the table and the tree name the same kinds (tree: $tree / table: $named)"
    fi

    duplicated=$(printf '%s' "$named" | tr ' ' '\n' | grep -v '^$' | uniq -d)
    if [ -z "$duplicated" ]; then ok "no kind has two rows"; else bad "one row per kind ($duplicated)"; fi

    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        on "$tmp/none" describe "$kind"
        expect_code "describe $kind" 0
        # A backend answers the four action words either with the sugar keys or
        # with one command given the word (`:run') -- so either shape counts.
        answers "$kind: can be probed" ":check" ":run" ":lisp"
        answers "$kind: can be applied" ":apply" ":run" ":lisp"
        answers "$kind: can be reverted, so (absent ...) works on it" ":revert" ":run" ":lisp"
    done <<EOF
$table
EOF
}

# Files and symlinks only: what a removal is judged by. A manager keeps its own
# directories (~/.cargo/bin) and a removal is not obliged to delete them.
contents() {                       # contents HOME
    snapshot "$1" | grep -v '/$'
}

## fence_kinds_probe -------------------------------------------------------
# Every kind is probeable on a machine where it is missing: check runs the
# backend's own check command, says what is missing, and exits 1.
fence_kinds_probe() {
    n=0
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        n=$((n + 1))
        machine "$tmp/probe/$kind/home"
        write_config "$tmp/probe/$kind/cfg" <<LISP
$statement
LISP
        on "$tmp/probe/$kind/home" check --dir "$tmp/probe/$kind/cfg"
        expect_code "$kind: check on a clean machine exits 1" 1
        expect_in   "$kind: and reports it missing" "[ -- ] $kind"
        expect_in   "$kind: in a run of one statement" "1 statement: 1 missing"
        # The same statement twice makes a group, which is where a backend that
        # offers :check-many is asked once for both instead of twice for one.
        write_config "$tmp/probe/$kind/cfg" <<LISP2
$statement
$statement
LISP2
        on "$tmp/probe/$kind/home" check --dir "$tmp/probe/$kind/cfg"
        expect_code "$kind: a group of two exits 1" 1
        expect_in   "$kind: answers for both, not just the first" "2 statements: 2 missing"
    done <<EOF
$table
EOF
    ok "probed $n kinds"
}

## fence_kinds_apply -------------------------------------------------------
# Every kind is appliable: sync makes it true, and the check that follows agrees.
fence_kinds_apply() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/apply/$kind/home
        cfg=$tmp/apply/$kind/cfg
        machine "$home"
        write_config "$cfg" <<LISP
$statement
LISP
        on "$home" sync --dir "$cfg"
        expect_code "$kind: sync succeeds" 0
        expect_in   "$kind: and says it changed" "1 statement: 1 changed"
        expect_not_in "$kind: and says nothing failed" "[FAIL]"
        on "$home" check --dir "$cfg"
        expect_code "$kind: the check that follows exits 0" 0
        expect_in   "$kind: and calls it ok" "[ ok ] $kind"
    done <<EOF
$table
EOF
}

## fence_kinds_idempotent --------------------------------------------------
# The product's central claim: a second sync changes nothing. Measured two ways,
# because "nothing changed" as a line of output and "nothing changed" on the
# machine are different facts.
fence_kinds_idempotent() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/idem/$kind/home
        cfg=$tmp/idem/$kind/cfg
        record=$home.record
        machine "$home"
        write_config "$cfg" <<LISP
$statement
LISP
        on "$home" sync --dir "$cfg"
        expect_code "$kind: the first sync converges" 0
        before=$(snapshot "$home")
        record_before=$(cksum "$record" 2>/dev/null)
        on "$home" sync --dir "$cfg"
        expect_code "$kind: a second sync exits 0" 0
        expect_not_in "$kind: and changes nothing" "[chg ]"
        expect_not_in "$kind: and removes nothing" "[rm  ]"
        expect_not_in "$kind: and fails nothing" "[FAIL]"
        expect_in   "$kind: and says so in the summary" "statement: 1 ok"
        if [ "$before" = "$(snapshot "$home")" ]; then
            ok "$kind: the machine it converges to is the same machine"
        else
            bad "$kind: the machine it converges to is the same machine"
            printf '%s\n' "$before" | cksum
            snapshot "$home" | cksum
        fi
        if [ "$record_before" = "$(cksum "$record" 2>/dev/null)" ]; then
            ok "$kind: and the record it wrote is byte for byte the same"
        else
            bad "$kind: and the record it wrote is byte for byte the same"
        fi
    done <<EOF
$table
EOF
}

## fence_kinds_script ------------------------------------------------------
# The compiled script is a second client. For every kind: shtar makes the
# statement true on a machine, then the script `emit sh' wrote makes it true on
# the same machine from scratch, and the two end states are compared. If they
# disagree, one of the two clients is the bug.
fence_kinds_script() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/script/$kind/home
        cfg=$tmp/script/$kind/cfg
        script=$tmp/script/$kind/run.sh
        machine "$home"
        write_config "$cfg" <<LISP
$statement
LISP
        on "$home" sync --dir "$cfg"
        expect_code "$kind: shtar converges" 0
        snapshot "$home" > "$tmp/script/$kind/by-shtar"
        on "$home" emit sh --dir "$cfg"
        expect_code "$kind: emit sh writes a script" 0
        printf '%s\n' "$out" > "$script"
        machine "$home"                       # the same machine, before shtar ever ran
        # A strict caller: `set -e' must not turn a guard that says "missing"
        # into an abort, so the script is run the way a person runs a script.
        ( cd "$home" && HOME=$home PATH="$home/bin:$PATH" sh -eu "$script" \
            > "$tmp/script/$kind/script.log" 2>&1 )
        strict=$?
        if [ "$strict" -eq 0 ]; then
            ok "$kind: the script runs clean under a caller's set -e"
        else
            bad "$kind: the script runs clean under a caller's set -e (exit $strict)"
            head -3 "$tmp/script/$kind/script.log"
        fi
        snapshot "$home" > "$tmp/script/$kind/by-script"
        if cmp -s "$tmp/script/$kind/by-shtar" "$tmp/script/$kind/by-script"; then
            ok "$kind: the script leaves the machine where shtar left it"
        else
            bad "$kind: the script leaves the machine where shtar left it"
            diff "$tmp/script/$kind/by-shtar" "$tmp/script/$kind/by-script" | head -6
        fi
        case $failmode in
        program:*)
            # The action fails: the script says so in its exit code, and -e is
            # not what reports it (a guard that hides the failure would exit 0).
            failing=${failmode#program:}
            machine "$home"                    # machine() walks $program; do not reuse it
            ( cd "$home" && HOME=$home PATH="$home/bin:$PATH" STUB_FAIL="$failing" \
                sh -eu "$script" > "$tmp/script/$kind/script-fail.log" 2>&1 )
            if [ $? -ne 0 ]; then
                ok "$kind: and exits non-zero when the apply fails"
            else
                bad "$kind: and exits non-zero when the apply fails (it exited 0)"
            fi ;;
        esac
    done <<EOF
$table
EOF

    # Relative paths are resolved before they are baked into the script.
    rel=$tmp/script/relative
    home=$rel/home
    machine "$home"
    mkdir -p "$rel/cfg/backends" "$rel/elsewhere"
    cat > "$rel/cfg/backends/local.lisp" <<'LISP'
(defbackend local :run "sh \"$SHTAR_BACKEND_DIR/local.sh\"")
LISP
    cat > "$rel/cfg/backends/local.sh" <<'SH'
#!/bin/sh
action=${1:-}; name=${2:-}
case "$action" in
 check) test -f "$SHTAR_DIR/local-$name" ;;
 apply) mkdir -p "$SHTAR_DIR" && : > "$SHTAR_DIR/local-$name" ;;
 revert) rm -f "$SHTAR_DIR/local-$name" ;;
 list) : ;;
esac
SH
    printf '(local "fence-item")\n' > "$rel/cfg/config.lisp"
    out=$(cd "$rel" && HOME=$home PATH="$home/bin:$PATH" SHTAR_SHIPPED="$root" \
          "$SHTAR" emit sh --dir cfg --record "$home.record" 2>&1)
    code=$?
    expect_code "relative dir: emit sh writes a script" 0
    printf '%s\n' "$out" > "$rel/run.sh"
    ( cd "$rel/elsewhere" && HOME=$home PATH="$home/bin:$PATH" \
        sh -eu "$rel/run.sh" > "$rel/script.log" 2>&1 )
    code=$?
    expect_code "relative dir: the script runs from another directory" 0
    expect_file "relative dir: and finds its local backend and SHTAR_DIR" "$rel/cfg/local-fence-item"

    # A failed apply before the last statement is remembered: the script keeps
    # going, names the statement that failed, and exits non-zero without a
    # caller's set -e.
    fail=$tmp/script/early
    home=$fail/home
    cfg=$fail/cfg
    machine "$home"
    mkdir -p "$cfg/backends" "$home/ok"
    cat > "$cfg/config.lisp" <<LISP
(defbackend flaky :check "false" :apply "false")
(flaky "x")
(dir "$home/ok")
LISP
    on "$home" emit sh --dir "$cfg"
    expect_code "early failure: emit sh writes a script" 0
    printf '%s\n' "$out" > "$fail/run.sh"
    ( cd "$home" && HOME=$home PATH="$home/bin:$PATH" sh "$fail/run.sh" \
        > "$fail/script.log" 2>&1 )
    code=$?
    if [ "$code" -ne 0 ]; then
        ok "early failure: a failed apply before the last statement exits non-zero"
    else
        bad "early failure: a failed apply before the last statement exits non-zero (it exited 0)"
    fi
    if grep -qF "flaky x" "$fail/script.log"; then
        ok "early failure: and the script names the statement that failed"
    else
        bad "early failure: and the script names the statement that failed"
        head -3 "$fail/script.log"
    fi

    # An action the backend cannot spell is a failure, not a message that exits 0.
    norev=$tmp/script/norevert
    home=$norev/home
    cfg=$norev/cfg
    machine "$home"
    mkdir -p "$cfg/backends"
    printf '(defbackend norevert :check "true")\n(absent (norevert "x"))\n' > "$cfg/config.lisp"
    on "$home" emit sh --dir "$cfg"
    expect_code "no revert: emit sh writes a script" 0
    printf '%s\n' "$out" > "$norev/run.sh"
    ( cd "$home" && HOME=$home PATH="$home/bin:$PATH" sh "$norev/run.sh" \
        > "$norev/script.log" 2>&1 )
    code=$?
    if [ "$code" -ne 0 ]; then
        ok "no revert: a missing action command exits non-zero"
    else
        bad "no revert: a missing action command exits non-zero (it exited 0)"
    fi

    # The script says which engine policies it cannot enforce instead of
    # letting them disappear silently.
    held=$tmp/script/policies
    home=$held/home
    cfg=$held/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defun keep-going (statement result) (declare (ignore statement result)) nil)
(defbackend slow :check "false" :apply "true" :timeout 0.2 :retry 2 :on-failure keep-going)
(slow "x")
LISP
    on "$home" emit sh --dir "$cfg"
    expect_code "policies: emit sh writes a script" 0
    expect_in "policies: the script says it cannot enforce :timeout" ":timeout"
    expect_in "policies: the script says it cannot enforce :retry" ":retry"
    expect_in "policies: the script says it cannot enforce :on-failure" ":on-failure"
}

## fence_kinds_failure -----------------------------------------------------
# A backend command that fails is reported and does not appear as success: the
# run says so, exits 1, changes nothing, and claims nothing in the record (a
# failure that were recorded would become a removal on the next run).
fence_kinds_failure() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/fail/$kind/home
        cfg=$tmp/fail/$kind/cfg
        record=$home.record
        machine "$home"
        case $failmode in
            program:*)
                write_config "$cfg" <<LISP
$statement
LISP
                on_failing "$home" "${failmode#program:}" sync --dir "$cfg" ;;
            form:*)
                write_config "$cfg" <<LISP
${failmode#form:}
LISP
                on "$home" sync --dir "$cfg" ;;
            readonly-dir)
                write_config "$cfg" <<LISP
$statement
LISP
                if [ "$(id -u)" = 0 ]; then
                    # root writes through a chmod a-w directory: give the
                    # backend a regular file where its own directory belongs.
                    : > "$cfg/pipe"
                else
                    chmod a-w "$cfg"
                fi
                on "$home" sync --dir "$cfg" ;;
            *) bad "$kind: the table row says how it fails ('$failmode')"; continue ;;
        esac
        expect_code   "$kind: a failing apply exits 1" 1
        expect_in     "$kind: and is reported as a failure" "[FAIL] $kind"
        expect_in     "$kind: and the summary counts it" "1 statement: 1 failed"
        expect_not_in "$kind: and nothing appears as changed" "[chg ]"
        if [ -e "$record" ] && grep -qF ":backend \"$kind\"" "$record"; then
            bad "$kind: a failed apply claims nothing in the record"
        else
            ok "$kind: a failed apply claims nothing in the record"
        fi
        on "$home" check --dir "$cfg"
        expect_code "$kind: and the statement is still missing" 1
    done <<EOF
$table
EOF
}

## fence_kinds_removal -----------------------------------------------------
# Deleting the line de-configures exactly that resource: the machine it leaves
# behind is the machine it started from, and the second client does the same.
fence_kinds_removal() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/remove/$kind/home
        cfg=$tmp/remove/$kind/cfg
        machine "$home"
        contents "$home" > "$tmp/remove/$kind/pristine"
        write_config "$cfg" <<LISP
$statement
LISP
        on "$home" sync --dir "$cfg"
        expect_code "$kind: the thing is installed" 0
        on "$home" emit sh --dir "$cfg"
        printf '%s\n' "$out" > "$tmp/remove/$kind/install.sh"
        : > "$cfg/config.lisp"                # the line is deleted
        on "$home" emit sh --dir "$cfg"
        printf '%s\n' "$out" > "$tmp/remove/$kind/remove.sh"
        on "$home" sync --dir "$cfg"
        expect_code "$kind: deleting the line syncs" 0
        expect_in   "$kind: and removes what it installed" "[rm  ] $kind"
        # Declared again from scratch, it is missing: what the check says about
        # the machine, not what the (now empty) file says.
        write_config "$tmp/remove/$kind/again" <<LISP
$statement
LISP
        on "$home" check --dir "$tmp/remove/$kind/again"
        expect_code "$kind: and declared again, it is missing" 1
        expect_in   "$kind: which is what the check says" "[ -- ] $kind"
        contents "$home" > "$tmp/remove/$kind/after"
        if cmp -s "$tmp/remove/$kind/pristine" "$tmp/remove/$kind/after"; then
            ok "$kind: and the machine holds nothing it made"
        else
            bad "$kind: and the machine holds nothing it made"
            diff "$tmp/remove/$kind/pristine" "$tmp/remove/$kind/after" | head -6
        fi
        # the same two steps, driven by the scripts instead of by shtar
        machine "$home"
        ( cd "$home" && HOME=$home PATH="$home/bin:$PATH" sh "$tmp/remove/$kind/install.sh" \
            > "$tmp/remove/$kind/install.log" 2>&1
          HOME=$home PATH="$home/bin:$PATH" sh "$tmp/remove/$kind/remove.sh" \
            > "$tmp/remove/$kind/remove.log" 2>&1 )
        contents "$home" > "$tmp/remove/$kind/after-script"
        if cmp -s "$tmp/remove/$kind/pristine" "$tmp/remove/$kind/after-script"; then
            ok "$kind: and the script takes it back out the same way"
        else
            bad "$kind: and the script takes it back out the same way"
            diff "$tmp/remove/$kind/pristine" "$tmp/remove/$kind/after-script" | head -6
        fi
    done <<EOF
$table
EOF
}

## fence_prune -------------------------------------------------------------
# `sync --prune' removes what a :list backend has and the file does not name --
# including what shtar never installed. For every kind that can list, two
# questions: a file that names the thing must not have it pruned, and a file that
# names nothing must have everything pruned. For every kind that cannot list,
# `adopt' says so instead of pretending.
fence_prune() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/prune/$kind/home
        cfg=$tmp/prune/$kind/cfg
        machine "$home"
        write_config "$cfg" <<LISP
$statement
LISP
        on "$tmp/none" describe "$kind"
        if printf '%s' "$out" | grep -qF -e ':list' -e ':run'; then
            # A file that names the thing: --prune leaves it alone.
            on "$home" sync --no-record --dir "$cfg"
            expect_code "$kind: the thing is there, and shtar does not own it" 0
            on "$home" sync --prune --dir "$cfg"
            expect_code "$kind: --prune exits 0" 0
            expect_not_in "$kind: and keeps what the file names" "[rm  ]"
            expect_in   "$kind: and reports it ok" "[ ok ] $kind"
            # A file that names nothing: everything the backend lists is
            # undeclared, so everything it lists is what --prune is for.
            : > "$cfg/config.lisp"
            on "$home" sync --prune --dir "$cfg"
            expect_code "$kind: --prune on an empty file exits 0" 0
            if printf '%s' "$out" | grep -qF "[rm  ]"; then
                ok "$kind: and prunes what the file does not name"
            else
                bad "$kind: an empty file prunes what the backend lists"
                printf '%s\n' "$out" | head -4
            fi
        else
            on "$home" adopt "$kind"
            expect_code "$kind: cannot list, so adopt refuses" 2
            expect_in   "$kind: and says which backend cannot list" "$kind"
        fi
    done <<EOF
$table
EOF

    # A :parallel backend is not pruned item by item: one skip line names it,
    # and the undeclared item stays where it is.
    home=$tmp/prune/parallel/home
    cfg=$tmp/prune/parallel/cfg
    machine "$home"
    mkdir -p "$home/par"
    : > "$home/par/stray"
    write_config "$cfg" <<'LISP'
(defbackend par
  :parallel t
  :check  "test -f \"$HOME/par/\"{1}"
  :list   "ls \"$HOME/par\" 2>/dev/null"
  :revert "rm -f \"$HOME/par/\"{1}"
  :apply  "mkdir -p \"$HOME/par\" && : > \"$HOME/par/\"{1}")
(par "keep")
LISP
    on "$home" sync --prune --dir "$cfg"
    expect_code ":parallel: --prune still converges and exits 0" 0
    expect_in   ":parallel: an undeclared item is named in a skip line" "[skip] par"
    expect_in   ":parallel: and the skip line says why" "backend is :parallel"
    expect_file ":parallel: and the undeclared item is left alone" "$home/par/stray"
    expect_file ":parallel: while the declared item was applied" "$home/par/keep"

    # The guard is the safety net for an empty file: more removals than its
    # limit stops the sync before anything changes.
    ghome=$tmp/prune/guard/home
    gcfg=$tmp/prune/guard/cfg
    machine "$ghome"
    mkdir -p "$ghome/pool"
    : > "$ghome/pool/one"
    : > "$ghome/pool/two"
    write_config "$gcfg" <<'LISP'
(include "guard")
(defbackend pool
  :check  "test -f \"$HOME/pool/\"{1}"
  :list   "ls \"$HOME/pool\" 2>/dev/null"
  :revert "rm -f \"$HOME/pool/\"{1}"
  :apply  "mkdir -p \"$HOME/pool\" && : > \"$HOME/pool/\"{1}")
(setf *guard-limit* 1)
LISP
    on "$ghome" sync --prune --dir "$gcfg"
    expect_code "guard: an empty file past the limit stops the sync" 3
    expect_in   "guard: and names what it would remove" "would remove 2 things"
    expect_file "guard: and nothing was removed" "$ghome/pool/one"
    expect_file "guard: not even the second" "$ghome/pool/two"
}

## fence_drift -------------------------------------------------------------
# A :lock kind answers a version, and the record keeps it. When the machine's
# version moves on its own -- a package upgraded under shtar -- the run must say
# so, not call the statement ok. Population: the kinds whose template names a
# lock, computed from the tree.
fence_drift() {
    locked=$(grep -l '^  :lock' "$root"/backends/*.lisp 2>/dev/null |
             sed 's|.*/||; s|\.lisp$||' | LC_ALL=C sort)
    if [ -z "$locked" ]; then bad "a backend ships a :lock to drift (found none)"; return; fi
    for kind in $locked; do
        home=$tmp/drift/$kind/home
        cfg=$tmp/drift/$kind/cfg
        machine "$home"
        write_config "$cfg" <<LISP
($kind "fence-lock")
LISP
        on "$home" sync --dir "$cfg"
        expect_code "$kind: a :lock kind converges" 0
        printf '2.0\n' > "$home/.stub/$kind/fence-lock"    # someone upgraded it
        on "$home" check --dir "$cfg"
        expect_code "$kind: a version that moved is not reported converged" 1
        expect_in   "$kind: and the run calls it drift" "[drift] $kind"
        expect_in   "$kind: and names both versions" "locked at 1.0, now 2.0"
        expect_not_in "$kind: and does not call the statement ok" "[ ok ] $kind"
        on "$home" sync --dir "$cfg"
        expect_in   "$kind: sync after drift takes the new version" "the record now says 2.0"
        on "$home" check --dir "$cfg"
        expect_code "$kind: so the next check is satisfied" 0
    done
}

## fence_chunking ----------------------------------------------------------
# A backend that offers :check-many is asked about a whole group at once, in
# calls no larger than the size its own template names (`xargs -n N'). The
# population is the kinds that offer it, each with one statement per item and
# more than one call's worth of items, so a chunk that is never split and a
# chunk that loses an item are both red.
fence_chunking() {
    batched=$(grep -l ':check-many' "$root"/backends/*.lisp 2>/dev/null |
              sed 's|.*/||; s|\.lisp$||' | LC_ALL=C sort)
    if [ -z "$batched" ]; then bad "a backend offers :check-many (found none)"; return; fi
    # The second table: the size this fence expects the templates to name. It is
    # written down here on purpose, so changing a template's chunk size is a
    # deliberate edit in two places rather than a quiet change of behaviour --
    # and so the expectation cannot come from the very file a mutant edits.
    documented_size=200
    for kind in $batched; do
        size=$(sed -n 's/.*:check-many.*xargs -n \([0-9][0-9]*\).*/\1/p' \
                "$root/backends/$kind.lisp" | head -1)
        batch_program=$(sed -n 's/.*xargs -n [0-9][0-9]* \([a-z][a-z0-9-]*\).*/\1/p' \
                         "$root/backends/$kind.lisp" | head -1)
        if [ -z "$size" ] || [ -z "$batch_program" ]; then
            gap "$kind: offers :check-many and its template names no chunk size or no command"
            continue
        fi
        if [ "$size" = "$documented_size" ]; then
            ok "$kind: the template's chunk size is the one this fence documents ($documented_size)"
        else
            bad "$kind: the template's chunk size is the one this fence documents ($documented_size, found $size)"
        fi
        size=$documented_size
        home=$tmp/chunking/$kind/home
        cfg=$tmp/chunking/$kind/cfg
        machine "$home"
        mkdir -p "$cfg"
        total=$((size + 7))
        : > "$cfg/config.lisp"
        i=1
        while [ "$i" -le "$total" ]; do
            printf '(%s "%s-item-%s")\n' "$kind" "$kind" "$i" >> "$cfg/config.lisp"
            i=$((i + 1))
        done
        on "$home" check --dir "$cfg"
        expect_code "$kind: a group of $total is answered" 1
        expect_in   "$kind: and every statement in it is accounted for" "$total statements: $total missing"
        calls=$(grep -c "^$batch_program " "$home/.stub/log")
        want=$(( (total + size - 1) / size ))
        if [ "$calls" -eq "$want" ]; then
            ok "$kind: asked in $want calls of at most $size"
        else
            bad "$kind: asked in $want calls of at most $size (it was asked $calls)"
        fi
        grep -o -- "$kind-item-[0-9][0-9]*" "$home/.stub/log" | LC_ALL=C sort -u > "$tmp/chunking/$kind/sent"
        i=1
        : > "$tmp/chunking/$kind/wanted"
        while [ "$i" -le "$total" ]; do
            printf '%s-item-%s\n' "$kind" "$i" >> "$tmp/chunking/$kind/wanted"
            i=$((i + 1))
        done
        LC_ALL=C sort -u "$tmp/chunking/$kind/wanted" > "$tmp/chunking/$kind/wanted.sorted"
        mv "$tmp/chunking/$kind/wanted.sorted" "$tmp/chunking/$kind/wanted"
        if cmp -s "$tmp/chunking/$kind/wanted" "$tmp/chunking/$kind/sent"; then
            ok "$kind: every item reached a call, and no other item did"
        else
            bad "$kind: every item reached a call, and no other item did"
            diff "$tmp/chunking/$kind/wanted" "$tmp/chunking/$kind/sent" | head -6
        fi
    done
}

## fence_hooks -------------------------------------------------------------
# Hooks are the file's own notices. Every event the manual documents must fire
# when the situation it describes happens -- on a shipped kind, with no fake
# backend involved. Population: the events in README.org's hook table.
fence_hooks() {
    # Two sources that must agree: the manual's event table names the events,
    # and the engine's own call sites are the events that can fire. A firing site
    # removed without the manual's row removed is red here -- which is the whole
    # point, since the events a fence drives cannot come from the code it breaks.
    documented=$( { sed -n '/^| event /,/^$/p' "$root/README.org" |
                      sed -n 's/^| `\(:[a-z][a-z-]*\)`.*/\1/p'
                    sed -n '/Hooks are \*notices\*/,/^\* /p' "$root/README.org" |
                      grep -o '`:\(statement\|sync\|before\)-[a-z-]*`' | tr -d '`' ; } |
                    LC_ALL=C sort -u)
    fired=$(grep -oh -e 'run-hooks :[a-z][a-z-]*' -e 'ask-hooks :[a-z][a-z-]*' \
                 "$root"/src/engine/*.lisp |
            sed 's/.*-hooks //' | LC_ALL=C sort -u)
    if [ -z "$documented" ]; then bad "the manual documents the hook events (found none)"; return; fi
    for event in $documented; do
        if printf '%s\n' "$fired" | grep -qx -- "$event"; then
            ok "$event: is documented and the engine fires it"
        else
            bad "$event: is documented and the engine never fires it"
        fi
    done
    for event in $fired; do
        if printf '%s\n' "$documented" | grep -qx -- "$event"; then :; else
            gap "the engine fires $event and the manual's table does not name it"
        fi
    done
    events=$documented
    for event in $events; do
        # The event name starts with a colon: it may be a label, never a path
        # (a colon in PATH splits the entry, and the stubs would fall off it).
        where=$tmp/hooks/$(printf '%s' "$event" | tr -d ':')
        home=$where/home
        cfg=$where/cfg
        fired=$where/fired
        mkdir -p "$where"
        : > "$fired"
        machine "$home"
        write_config "$cfg" <<LISP
(defun record-it (&rest arguments)
  (declare (ignore arguments))
  (with-open-file (s "$fired" :direction :output :if-exists :append
                     :if-does-not-exist :create)
    (format s "~a~%" "$event")))
(add-hook $event 'record-it)
(apt "hook-pkg")
LISP
        case $event in
        :statement-ok)     on "$home" sync --no-record --dir "$cfg"   # already true, not shtar's
                           on "$home" sync --dir "$cfg" ;;
        :statement-failed) on_failing "$home" apt-get sync --dir "$cfg" ;;
        *)                 on "$home" sync --dir "$cfg" ;;
        esac
        expect_file_in "$event: fires on a shipped kind" "$fired" "$event"
    done
}

## fence_arity -------------------------------------------------------------
# Every argument a statement names must be *used*: change it, and what the run
# makes must change with it. Population: every kind, one run per argument, with
# the statement the table gives it. An argument one *more* than the template
# knows is issue #5, so the surplus is a measured gap row until it is fixed.
fence_arity() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/arity/$kind/home
        cfg=$tmp/arity/$kind/cfg
        mkdir -p "$tmp/arity/$kind"
        arguments=$(printf '%s' "$statement" | grep -o '"[^"]*"' | tr -d '"')
        n=0
        for literal in $arguments; do
            n=$((n + 1))
            machine "$home"
            write_config "$cfg" <<LISP
$statement
LISP
            on "$home" sync --dir "$cfg"
            settled "$home" "$cfg" > "$tmp/arity/$kind/plain-$n"
            variant=$(printf '%s' "$statement" | sed "s|$literal|$literal-probe|")
            machine "$home"
            write_config "$cfg" <<LISP
$variant
LISP
            on "$home" sync --dir "$cfg"
            settled "$home" "$cfg" > "$tmp/arity/$kind/changed-$n"
            if cmp -s "$tmp/arity/$kind/plain-$n" "$tmp/arity/$kind/changed-$n"; then
                bad "$kind: argument $n is used -- changing it changes the machine"
                diff "$tmp/arity/$kind/plain-$n" "$tmp/arity/$kind/changed-$n" | head -4
            else
                ok "$kind: argument $n is used -- changing it changes the machine"
            fi
        done
        # One argument more than the statement's own shape: nothing reads it.
        machine "$home"
        write_config "$cfg" <<LISP
$statement
LISP
        on "$home" sync --dir "$cfg"
        settled "$home" "$cfg" > "$tmp/arity/$kind/plain-0"
        surplus=$(printf '%s' "$statement" | sed 's/)[[:space:]]*$/ "fence-surplus")/')
        machine "$home"
        write_config "$cfg" <<LISP
$surplus
LISP
        on "$home" sync --dir "$cfg"
        surplus_out=$out
        surplus_code=$code
        settled "$home" "$cfg" > "$tmp/arity/$kind/surplus-0"
        on "$tmp/none" describe "$kind"
        described=$out
        case $described in
        *':run '*|*':lisp '*)
            if printf '%s' "$surplus_out" | grep -qF "cannot check"; then
                ok "$kind: a surplus argument is reported to the person running it"
            else
                bad "$kind: a surplus argument is reported to the person running it"
            fi ;;
        *)
            if [ "$surplus_code" = 2 ]; then
                ok "$kind: a surplus argument is refused as a config error"
            else
                bad "$kind: a surplus argument is refused as a config error (exit $surplus_code)"
            fi ;;
        esac
        if cmp -s "$tmp/arity/$kind/plain-0" "$tmp/arity/$kind/surplus-0"; then
            case $described in
            *':run '*|*':lisp '*)
                ok "$kind: a surplus argument is noticed" ;;
            *)
                bad "$kind: a surplus argument changes nothing and is reported to nobody" ;;
            esac
        else
            ok "$kind: a surplus argument is noticed"
        fi
    done <<EOF
$table
EOF

    # Templates that take every argument have no upper bound.
    home=$tmp/arity/all-args/home
    cfg=$tmp/arity/all-args/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defbackend allargs :check "true {}")
(defbackend starargs :check "true {*}")
(allargs "a" "b")
(starargs "c" "d")
LISP
    on "$home" check --dir "$cfg"
    expect_code "a {} or {*} template accepts any number of arguments" 0
    expect_in   "and both statements are checked" "2 statements: 2 ok"

    # The same rule applies when doctor or repl loads the config.
    write_config "$cfg" <<'LISP'
(defbackend one :check "true" :apply "true")
(one "a" "b")
LISP
    on "$home" doctor --dir "$cfg"
    expect_code "doctor refuses a surplus argument" 1
    expect_in   "and doctor reports the arity error" "takes at most"
    out=$(printf ':quit\n' | HOME=$home PATH="$home/bin:$PATH" SHTAR_SHIPPED="$root" \
          "$SHTAR" repl --dir "$cfg" --backend-dir "$root/backends" --lib-dir "$root/lib" \
          --record "$home.record" 2>&1)
    code=$?
    expect_code "repl refuses a config with a surplus argument" 0
    expect_in   "and repl reports the arity error" "takes at most"
    write_config "$cfg" <<'LISP'
(defbackend one :check "true" :apply "true")
LISP
    out=$(printf '(one "a" "b")\n(statements)\n:quit\n' | \
          HOME=$home PATH="$home/bin:$PATH" SHTAR_SHIPPED="$root" \
          "$SHTAR" repl --dir "$cfg" --backend-dir "$root/backends" --lib-dir "$root/lib" \
          --record "$home.record" 2>&1)
    code=$?
    expect_in "repl refuses an interactive surplus argument" "takes at most"
    if printf '%s' "$out" | grep -qF '(one "a" "b")'; then
        bad "repl does not keep the rejected statement"
    else
        ok "repl does not keep the rejected statement"
    fi
}

# What a run left behind: the machine, and whatever the run wrote next to the
# file (the pipe backend keeps its markers there, outside HOME).
settled() {                        # settled HOME CFG
    snapshot "$1"
    ( cd "$2" 2>/dev/null &&
      find . -path ./config.lisp -prune -o -print | LC_ALL=C sort )
}

## fence_keys --------------------------------------------------------------
# A backend's keys are declared twice: as slots in `src/backend/struct.lisp' and
# as rows in the manual's table. The two must name the same set, in both
# directions -- a key the tool takes and the manual never mentions is a feature
# nobody can find, and a key the manual promises that the tool does not take is
# a lie a reader only discovers at run time.
fence_keys() {
    declared=$(awk '/^\(defstruct \(backend/,/^$/' "$root/src/backend/struct.lisp" |
               tr '\n' ' ' | sed 's/.*(&key//; s/).*//' | tr -s ' ' | tr ' ' '\n' |
               grep . | grep -v '^name$' | LC_ALL=C sort)
    documented=$(sed -n '/^| `:[a-z]/p' "$root/README.org" |
                 sed -n 's/^| `:\([a-z][a-z-]*\)`.*/\1/p' |
                 grep -vE '^(statement|sync|before)-' | LC_ALL=C sort -u)
    if [ -z "$declared" ]; then bad "a backend declares its keys (found none)"; return; fi
    if [ -z "$documented" ]; then bad "the manual names the backend keys (found none)"; return; fi
    for key in $declared; do
        if printf '%s\n' "$documented" | grep -qx -- "$key"; then
            ok ":$key: the tool takes it and the manual names it"
        else
            bad ":$key: the tool takes it and the manual names it (README.org never says the word)"
        fi
    done
    for key in $documented; do
        if printf '%s\n' "$declared" | grep -qx -- "$key"; then :; else
            bad ":$key: the manual names it and the tool takes it (struct.lisp has no such slot)"
        fi
    done
}

## fence_lisp --------------------------------------------------------------
# A backend may be a Lisp function instead of a command -- the second way to
# write one, and the one that costs no process per statement. Its whole contract
# is watched here, on a backend the config declares: probe, apply, idempotence,
# :list, removal, a refusal that carries its reason, and the promise that
# `emit sh' says what it cannot carry instead of pretending.
fence_lisp() {
    prelude='(defun note-path (name)
  (merge-pathnames (concatenate (quote string) "notes/" (arg-string name))
                   (concatenate (quote string) (home) "/")))
(defun note-touch (path)
  (ensure-directories-exist path)
  (with-open-file (s path :direction :output :if-exists :append
                          :if-does-not-exist :create)
    (write-string "" s))
  t)
(defbackend note
  :lisp (lambda (action args)
          (let ((path (note-path (cl:first args))))
            (ecase action
              (:check  (and (probe-file path) t))
              (:apply  (note-touch path))
              (:revert (ignore-errors (delete-file path)) t)
              (:list   (mapcar (lambda (p) (pathname-name p))
                               (directory (merge-pathnames
                                           "notes/*.*"
                                           (concatenate (quote string) (home) "/")))))))))'

    home=$tmp/lisp/home
    cfg=$tmp/lisp/cfg
    machine "$home"
    write_config "$cfg" <<LISP
$prelude
(note "first-note")
(note "second-note")
LISP
    on "$home" check --dir "$cfg"
    expect_code ":lisp: a clean machine reports it missing" 1
    expect_in   ":lisp: and the statement is a statement" "[ -- ] note"
    on "$home" sync --dir "$cfg"
    expect_code ":lisp: sync applies it" 0
    expect_in   ":lisp: and says what it changed" "2 statements: 2 changed"
    expect_file ":lisp: and the function's own effect is on the machine" "$home/notes/first-note"
    on "$home" sync --dir "$cfg"
    expect_code ":lisp: a second sync is satisfied" 0
    expect_in   ":lisp: and has nothing to do" "2 statements: 2 ok"

    # :list answers a list, not lines of text, and prune can use it.
    : > "$home/notes/stray-note"
    on "$home" sync --prune --dir "$cfg"
    expect_in   ":lisp: a stray item is found through :list and pruned" "[rm  ] note"
    expect_no_file ":lisp: and the stray is gone from the machine" "$home/notes/stray-note"

    # The line goes: the record takes it out, and the function's revert runs.
    write_config "$cfg" <<LISP
$prelude
(note "second-note")
LISP
    on "$home" sync --dir "$cfg"
    expect_code ":lisp: removing a line is a sync, not a prune" 0
    expect_in   ":lisp: and it reports the removal" "[rm  ] note"
    expect_no_file ":lisp: and the function's revert ran" "$home/notes/first-note"

    # A refusal is a result with a reason, not a crash.
    write_config "$cfg" <<LISP
(defbackend grumpy
  :lisp (lambda (action args)
          (declare (ignore args))
          (declare (ignorable args))
          (ecase action
            (:check nil)
            (:apply (values nil "the note is not for me"))
            (:revert t)
            (:list nil))))
(grumpy "a-note")
LISP
    on "$home" sync --dir "$cfg"
    expect_code ":lisp: a refusal exits 1" 1
    expect_in   ":lisp: and is reported as a failure" "[FAIL] grumpy"
    expect_in   ":lisp: with the reason the function gave" "the note is not for me"

    # No process per statement: a Lisp backend answers on a machine whose PATH
    # holds nothing shtar could call, while a template backend says so.
    write_config "$cfg" <<LISP
(defbackend local-only
  :lisp (lambda (action args)
          (declare (ignore action args))
          (probe-file (concatenate (quote string) (home) "/notes/first-note"))))
(local-only "here")
LISP
    out=$(HOME=$home PATH="$home/empty" "$SHTAR" check --dir "$cfg" \
              --backend-dir "$root/backends" --lib-dir "$root/lib" \
              --record "$home.record" 2>&1)
    code=$?
    expect_code ":lisp: works on a machine with nothing on PATH" 1
    expect_in   ":lisp: and answers from Lisp, not from a command" "[ -- ] local-only"

    # `emit sh' cannot carry a Lisp backend, and says which one.
    write_config "$cfg" <<LISP
$prelude
(note "first-note")
LISP
    on "$home" emit sh --dir "$cfg"
    expect_code ":lisp: emit sh still writes a script" 0
    expect_in   ":lisp: and the script names the backend it cannot carry" "backend note is a Lisp function"
    printf '%s\n' "$out" > "$tmp/lisp/run.sh"
    ( cd "$home" && HOME=$home PATH="$home/bin:$PATH" sh -eu "$tmp/lisp/run.sh" \
        > "$tmp/lisp/script.log" 2>&1 )
    if [ $? -eq 0 ]; then
        ok ":lisp: and the script runs clean, saying nothing it cannot do"
    else
        bad ":lisp: and the script runs clean, saying nothing it cannot do"
        head -3 "$tmp/lisp/script.log"
    fi

    # The script is the script and nothing else. Config output and warnings
    # stay on stderr, and compiler chatter is muffled.
    write_config "$cfg" <<'LISP'
(defbackend chatty
  :lisp (lambda (action args) (declare (ignore args)) t))
(format t "config says hi~%")
(warn "config warns")
(chatty "a-note")
LISP
    out=$(HOME=$home PATH="$home/bin:$PATH" SHTAR_SHIPPED="$root" \
          "$SHTAR" emit sh --dir "$cfg" --backend-dir "$root/backends" \
          --lib-dir "$root/lib" --record "$home.record" 2>"$tmp/lisp/chatty.err")
    code=$?
    expect_code ":lisp: emit sh with a chatty config exits 0" 0
    printf '%s\n' "$out" > "$tmp/lisp/chatty.sh"
    case $(printf '%s\n' "$out" | head -1) in
    '#!/bin/sh') ok ":lisp: emit sh writes the script and nothing else" ;;
    *) bad ":lisp: emit sh writes the script and nothing else (line 1: $(printf '%s\n' "$out" | head -1))" ;;
    esac
    if sh -n "$tmp/lisp/chatty.sh" 2>/dev/null; then
        ok ":lisp: and a config that warns while loading still yields a shell script"
    else
        bad ":lisp: and a config that warns while loading still yields a shell script"
        head -3 "$tmp/lisp/chatty.sh"
    fi
    if grep -qF "config says hi" "$tmp/lisp/chatty.err" &&
       grep -qF "config warns" "$tmp/lisp/chatty.err"; then
        ok ":lisp: config output and warnings stay on stderr"
    else
        bad ":lisp: config output and warnings stay on stderr"
        head -4 "$tmp/lisp/chatty.err"
    fi

    # The manual's own example, run as written: it is what a reader copies.
    example=$(awk '/A backend may be a Lisp function/{found=1}
                   found && /^#\+begin_src lisp/{inside=1; next}
                   inside && /^#\+end_src/{exit}
                   inside' "$root/README.org")
    if [ -z "$example" ]; then
        bad "the manual's :lisp example is in README.org"
    else
        write_config "$cfg" <<LISP
$example
(note "first-note")
LISP
        out=$(HOME=$home PATH="$home/bin:$PATH" "$SHTAR" sync --dir "$cfg" \
                  --backend-dir "$root/backends" --lib-dir "$root/lib" \
                  --record "$home.record" 2>&1)
        code=$?
        case $out in
        *"undefined function"*|*"Unhandled"*|*"unhandled"*)
            bad "the manual's own :lisp example runs without an undefined name"
            printf '%s\n' "$out" | head -4 ;;
        *)
            if [ "$code" = 0 ]; then
                ok "the manual's :lisp example runs as written"
            else
                bad "the manual's :lisp example runs as written (exit $code)"
                printf '%s\n' "$out" | head -4
            fi ;;
        esac
    fi

    # A function that signals instead of refusing: what a config author gets for
    # a typo inside a :lisp backend.
    write_config "$cfg" <<LISP
(defbackend broken
  :lisp (lambda (action args) (declare (ignore action args)) (error "boom")))
(broken "x")
LISP
    out=$(HOME=$home PATH="$home/bin:$PATH" "$SHTAR" check --dir "$cfg" \
              --backend-dir "$root/backends" --lib-dir "$root/lib" \
              --record "$home.record" 2>&1)
    code=$?
    expect_code "an error inside a :lisp backend exits 1 on check" 1
    expect_in   "an error inside a :lisp backend is a failure on check" "[FAIL] broken"
    expect_in   "an error inside a :lisp backend carries its message on check" "boom"
    expect_in   "an error inside a :lisp backend is counted failed on check" "1 failed"
    if printf '%s' "$out" | grep -qE 'Backtrace|backtrace|Unhandled'; then
        bad "an error inside a :lisp backend is reported, not a backtrace"
        printf '%s\n' "$out" | head -4
    else
        ok "an error inside a :lisp backend is reported, not a backtrace"
    fi
    if printf '%s' "$out" | grep -qF "config.lisp:"; then
        ok "an error inside a :lisp backend names the statement's site"
    else
        bad "an error inside a :lisp backend names the statement's site"
    fi
    out=$(HOME=$home PATH="$home/bin:$PATH" "$SHTAR" sync --dir "$cfg" \
              --backend-dir "$root/backends" --lib-dir "$root/lib" \
              --record "$home.record" 2>&1)
    code=$?
    expect_code "an error inside a :lisp backend exits 1 on sync" 1
    expect_in   "an error inside a :lisp backend is reported as a failure" "[FAIL] broken"
    expect_in   "an error inside a :lisp backend carries the condition message" "boom"
    if [ -e "$home.record" ] && grep -qF ':backend "broken"' "$home.record"; then
        bad "an error inside a :lisp backend claims nothing in the record"
    else
        ok "an error inside a :lisp backend claims nothing in the record"
    fi

    # A :list function that signals is a failed backend result, not an exit 4.
    write_config "$cfg" <<'LISP'
(defbackend list-broken
  :lisp (lambda (action args) (declare (ignore action args)) (error "list boom")))
(dir "~/notes")
LISP
    on "$home" sync --prune --dir "$cfg"
    expect_code ":lisp: a signalling :list fails the run instead of crashing" 1
    expect_in   ":lisp: and reports the backend as failed" "[FAIL] list-broken"
    expect_in   ":lisp: and carries the condition message" "list boom"
    if printf '%s' "$out" | grep -qE 'Backtrace|Unhandled|debugger invoked'; then
        bad ":lisp: a signalling :list is reported, not a backtrace"
    else
        ok ":lisp: a signalling :list is reported, not a backtrace"
    fi
}

## fence_policies ----------------------------------------------------------
# The opinions the engine would otherwise hold belong to whoever writes the
# backend, so each one is watched on a backend the *config* declares: no shipped
# backend sets them, and that is the population. The keys come from struct.lisp,
# so a key added there has to be either driven here or named as a gap.
fence_policies() {
    declared=$(awk '/^\(defstruct \(backend/,/^$/' "$root/src/backend/struct.lisp" |
               tr '\n' ' ' | sed 's/.*(&key//; s/).*//; s/;;.*//' | tr -s ' ')
    if [ -z "$declared" ]; then bad "a backend declares its keys (found none)"; return; fi

    # :when -- a statement that does not belong on this machine is skipped, and
    # nothing is run for it.
    home=$tmp/policies/when/home
    cfg=$tmp/policies/when/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defun never (statement) (declare (ignore statement)) nil)
(defbackend shy
  :check  "dpkg -s {1}"
  :apply  "sudo apt-get install -y {1}"
  :revert "sudo apt-get remove -y {1}"
  :when   never)
(shy "shy-pkg")
LISP
    on "$home" sync --dir "$cfg"
    expect_code ":when: a skipped statement is not a failure" 0
    expect_in   ":when: and the run says why" "skipped: :when said not here"
    expect_in   ":when: and it is not counted as changed" "1 skipped"
    if [ -s "$home/.stub/log" ]; then
        bad ":when: and nothing runs for it"
        tail -3 "$home/.stub/log"
    else
        ok ":when: and nothing runs for it"
    fi

    # :retry -- a failing apply earns its extra attempts, and still fails.
    home=$tmp/policies/retry/home
    cfg=$tmp/policies/retry/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defbackend shaky
  :check  "dpkg -s {1}"
  :apply  "sudo apt-get install -y {1}"
  :revert "sudo apt-get remove -y {1}"
  :retry  3)
(shaky "shaky-pkg")
LISP
    on_failing "$home" apt-get sync --dir "$cfg"
    expect_code ":retry: an apply that keeps failing exits 1" 1
    expect_in   ":retry: and the failure is reported" "[FAIL]"
    tries=$(grep -c '^sudo apt-get install' "$home/.stub/log")
    if [ "$tries" -eq 4 ]; then
        ok ":retry: :retry 3 means four attempts in all"
    else
        bad ":retry: :retry 3 means four attempts in all (it was $tries)"
        cat "$home/.stub/log" | head -6
    fi

    # :on-failure -- the rest of that backend is left alone, and says so.
    home=$tmp/policies/on-failure/home
    cfg=$tmp/policies/on-failure/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defun stop-it (statement result) (declare (ignore statement result)) :stop)
(defbackend brittle
  :check  "dpkg -s {1}"
  :apply  "sudo apt-get install -y {1}"
  :revert "sudo apt-get remove -y {1}"
  :on-failure stop-it)
(brittle "first-pkg")
(brittle "second-pkg")
LISP
    on_failing "$home" apt-get sync --dir "$cfg"
    expect_in ":on-failure: the statement that failed is a failure" "[FAIL] brittle"
    expect_in ":on-failure: and the next one of that backend is skipped" "[skip] brittle"
    expect_in ":on-failure: and the skip names who asked" "an earlier statement asked to stop"
    if grep -q 'second-pkg' "$home/.stub/log"; then
        bad ":on-failure: and nothing runs for the one left alone"
    else
        ok ":on-failure: and nothing runs for the one left alone"
    fi

    # :timeout -- a check that would never answer is abandoned, so a statement a
    # hanging command would call satisfied is reported missing instead.
    home=$tmp/policies/timeout/home
    cfg=$tmp/policies/timeout/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defbackend patient
  :check  "sleep 30"
  :apply  "true"
  :revert "true"
  :timeout 1)
(patient "anything")
LISP
    on "$home" check --dir "$cfg"
    expect_code ":timeout: the run ends instead of waiting" 1
    expect_in   ":timeout: and the statement is missing, not satisfied" "[ -- ] patient"
    expect_in   ":timeout: and it is counted as missing" "1 statement: 1 missing"

    # :after -- a backend waits for the ones it names, whatever the file order.
    # The two lanes each wait for the other's start marker, so the *order in the
    # log* says which of them was allowed to begin: with :after the second cannot
    # start until the first has ended, without it both start.
    #
    # This fence, and the :parallel one below, are the suite's one place with a
    # wall-clock bound, and the bound is structural rather than lazy: a lane that
    # gives up only when its partner starts would never give up in the serial
    # case, because the partner cannot start until the lane is done. What the
    # assertions read is the log's content, never the time; the budget is 200
    # polls of a tenth of a second, ten seconds of slack, so a loaded machine
    # slows this fence instead of reddening it.
    lanes='(defun note-line (line)
  (with-open-file (s (concatenate (quote string) (home) "/log")
                     :direction :output :if-exists :append
                     :if-does-not-exist :create)
    (format s "~a~%" line)))
(defun mark (name)
  (with-open-file (s (concatenate (quote string) (home) "/" name)
                     :direction :output :if-exists :append
                     :if-does-not-exist :create)
    (write-string "" s))
  t)
(defun wait-for (name)
  (loop repeat 100
        do (when (probe-file (concatenate (quote string) (home) "/" name)) (return t))
           (sleep 0.1)))
(defun lane (name other)
  (lambda (action args)
    (declare (ignore args))
    (let ((done (concatenate (quote string) "done-" name))
          (started (concatenate (quote string) "start-" name)))
      (case action
        (:check (probe-file (concatenate (quote string) (home) "/" done)))
        (:apply (note-line (concatenate (quote string) "start " name))
                (mark started)
                (wait-for (concatenate (quote string) "start-" other))
                (note-line (concatenate (quote string) "end " name))
                (mark done))
        (:revert t)
        (:list nil)))))'
    for ordered in yes no; do
        home=$tmp/policies/after-$ordered/home
        cfg=$tmp/policies/after-$ordered/cfg
        machine "$home"
        if [ "$ordered" = yes ]; then
            attribute=':after (first-one)'
        else
            attribute=''
        fi
        write_config "$cfg" <<LISP
$lanes
(defbackend second-one
  $attribute
  :lisp (lane "second" "first"))
(defbackend first-one
  :lisp (lane "first" "second"))
(second-one "b")
(first-one "a")
LISP
        on "$home" sync --dir "$cfg"
        expect_code ":after ($ordered): a run with two :lisp backends succeeds" 0
        expect_in   ":after ($ordered): both backends ran" "2 statements: 2 changed"
        ahead=$(head -2 "$home/log" 2>/dev/null | tr '\n' ' ')
        case "$ordered:$ahead" in
        yes:"start first end first ")
            ok ":after: the backend it names ends before it starts, though the file lists it last" ;;
        no:"start first start second "|no:"start second start first ")
            ok ":after: without it the same two backends begin together, so the key is what ordered them" ;;
        *)
            bad ":after ($ordered): the log says who began first (log: $ahead)" ;;
        esac
    done

    # :after given a bare name is refused, and a name no backend answers to is
    # refused rather than silently dropped from the ordering.
    home=$tmp/policies/after-bare/home
    cfg=$tmp/policies/after-bare/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defbackend second-one
  :after first-one
  :lisp (lambda (action args) (declare (ignore action args)) t))
(defbackend first-one
  :lisp (lambda (action args) (declare (ignore action args)) t))
(second-one "b")
(first-one "a")
LISP
    on "$home" check --dir "$cfg"
    expect_code ":after: a bare name instead of a list is refused" 2
    expect_in   ":after: and the refusal says it takes a list" "list of backend names"

    home=$tmp/policies/after-unknown/home
    cfg=$tmp/policies/after-unknown/cfg
    machine "$home"
    write_config "$cfg" <<'LISP'
(defbackend second-one
  :after (nosechbackend)
  :lisp (lambda (action args) (declare (ignore action args)) t))
(second-one "b")
LISP
    on "$home" check --dir "$cfg"
    expect_code ":after: an unknown name is refused, not dropped" 2
    expect_in   ":after: and the refusal names the backend it cannot find" "nosechbackend"
    on "$home" doctor --dir "$cfg"
    expect_code ":after: doctor also refuses an unknown name" 1
    expect_in   ":after: and doctor names the backend it cannot find" "nosechbackend"
    out=$(printf ':quit\n' | HOME=$home PATH="$home/bin:$PATH" SHTAR_SHIPPED="$root" \
          "$SHTAR" repl --dir "$cfg" --backend-dir "$root/backends" --lib-dir "$root/lib" \
          --record "$home.record" 2>&1)
    code=$?
    expect_code ":after: repl refuses an unknown name too" 0
    expect_in   ":after: and repl names the backend it cannot find" "nosechbackend"

    # :list-complete -- one :list answers a whole group instead of a question per
    # statement: the same answers, one call.
    home=$tmp/policies/list-complete/home
    cfg=$tmp/policies/list-complete/cfg
    machine "$home"
    mkdir -p "$home/.stub/apt"
    : > "$home/.stub/apt/p-one"
    : > "$home/.stub/apt/p-two"
    write_config "$cfg" <<'LISP'
(defbackend whole
  :check  "dpkg -s {1}"
  :apply  "sudo apt-get install -y {1}"
  :revert "sudo apt-get remove -y {1}"
  :list   "dpkg-query -f '${Package}\n' -W"
  :list-complete t)
(whole "p-one")
(whole "p-two")
(whole "p-three")
LISP
    on "$home" check --dir "$cfg"
    expect_code ":list-complete: the run answers" 1
    expect_in   ":list-complete: and the answers match the machine" "3 statements: 2 ok, 1 missing"
    list_calls=$(grep -c '^dpkg-query' "$home/.stub/log")
    asked_calls=$(grep -c '^dpkg ' "$home/.stub/log")
    if [ "$list_calls" -eq 1 ] && [ "$asked_calls" -eq 0 ]; then
        ok ":list-complete: one :list answered the group, and nothing was asked per statement"
    else
        bad ":list-complete: one :list answered the group, and nothing was asked per statement ($list_calls list, $asked_calls per statement)"
    fi

    # :parallel -- a backend's statements may go at once. Two statements, each
    # writing its start and waiting for the other's: together, both start before
    # either ends; one after another, the first ends before the second starts.
    for together in yes no; do
        home=$tmp/policies/parallel-$together/home
        cfg=$tmp/policies/parallel-$together/cfg
        machine "$home"
        if [ "$together" = yes ]; then
            attribute=':parallel t'
        else
            attribute=''
        fi
        write_config "$cfg" <<LISP
(defun note (line)
  (with-open-file (s (concatenate (quote string) (home) "/log")
                     :direction :output :if-exists :append
                     :if-does-not-exist :create)
    (format s "~a~%" line)))
(defun wait-for (path)
  (loop repeat 100
        do (when (probe-file path) (return t)) (sleep 0.1)))
(defun lane (name other)
  (lambda (action args)
    (declare (ignore args))
    (let ((own (concatenate (quote string) (home) "/" name))
          (theirs (concatenate (quote string) (home) "/" other)))
      (case action
        (:check (probe-file own))
        (:apply (note (concatenate (quote string) "start " name))
                (wait-for theirs)
                (note (concatenate (quote string) "end " name))
                (with-open-file (s own :direction :output :if-exists :append
                                     :if-does-not-exist :create)
                  (write-string "" s))
                t)
        (:revert t)
        (:list nil)))))
(defbackend pair
  $attribute
  :lisp (lambda (action args)
          (funcall (if (string= (arg-string (cl:first args)) "a")
                       (lane "a" "b")
                       (lane "b" "a"))
                   action args)))
(pair "a")
(pair "b")
LISP
        on "$home" sync --dir "$cfg"
        started=$(head -2 "$home/log" 2>/dev/null | grep -c '^start ')
        if [ "$together" = yes ]; then
            if [ "$started" -eq 2 ]; then
                ok ":parallel: both statements start before either ends"
            else
                bad ":parallel: both statements start before either ends (log: $(tr '\n' ' ' < "$home/log"))"
            fi
        else
            if [ "$started" -eq 1 ]; then
                ok ":parallel: without it the same two statements run one after the other"
            else
                bad ":parallel: without it the same two statements run one after the other (log: $(tr '\n' ' ' < "$home/log"))"
            fi
        fi
    done

    # Every key a backend can set is either driven here or named as a gap.
    for key in $declared; do
        case "$key" in when|retry|on-failure|timeout|after|parallel|list-complete) continue ;; esac
        case "$key" in name|check|apply|revert|list|check-many|covers|run|lock|lisp) continue ;; esac
        gap "the backend key :$key has no scenario in this fence"
    done
}

## fence_record ------------------------------------------------------------
# The record is one file holding every config's entries. Two promises: a sync of
# one config never loses another's, and a section whose config file is gone is
# visible to doctor and dropped only by an explicit forget.
fence_record() {
    home=$tmp/record/home
    cfg_a=$tmp/record/a/cfg
    cfg_b=$tmp/record/b/cfg
    machine "$home"
    write_config "$cfg_a" <<LISP
(apt "record-a")
LISP
    write_config "$cfg_b" <<LISP
(apt "record-b")
LISP
    on "$home" sync --dir "$cfg_a"
    on "$home" sync --dir "$cfg_b"
    sections=$(grep -c ':config ' "$home.record" 2>/dev/null || echo 0)
    if [ "$sections" -ge 2 ]; then
        ok "the record holds one section per config ($sections)"
    else
        bad "the record holds one section per config (it holds $sections)"
        cat "$home.record" 2>/dev/null | head -5
    fi

    # A deleted config leaves a section; doctor sees it and says so.
    rm -rf "$tmp/record/a"
    on "$home" doctor --dir "$cfg_b"
    expect_in "doctor reports the section whose config is gone" "1 section"
    expect_in "and says a config is not there" "not there"

    # One live section's bytes, to prove forget leaves it untouched.
    file_a=$cfg_a/config.lisp
    file_b=$cfg_b/config.lisp
    live_line=$(grep -nF "(:config \"$file_b\"" "$home.record" | cut -d: -f1 | head -1)
    tail -n +"$live_line" "$home.record" > "$tmp/record/live-before"

    on "$home" forget --config "$file_a"
    expect_code "forget --config drops one dead section" 0
    expect_in   "and says which section it dropped" "forgot the section"
    if grep -qF -- "$file_a" "$home.record" 2>/dev/null; then
        bad "the dropped section is gone from the record"
    else
        ok "the dropped section is gone from the record"
    fi
    live_line=$(grep -nF "(:config \"$file_b\"" "$home.record" | cut -d: -f1 | head -1)
    tail -n +"$live_line" "$home.record" > "$tmp/record/live-after"
    if cmp -s "$tmp/record/live-before" "$tmp/record/live-after"; then
        ok "forget leaves every live section byte-identical"
    else
        bad "forget leaves every live section byte-identical"
        diff "$tmp/record/live-before" "$tmp/record/live-after" | head -6
    fi

    # A sync after the forget does not bring the dead section back.
    on "$home" sync --dir "$cfg_b"
    expect_code "a sync after forget succeeds" 0
    if grep -qF -- "$file_a" "$home.record" 2>/dev/null; then
        bad "a second sync does not recreate the forgotten section"
    else
        ok "a second sync does not recreate the forgotten section"
    fi

    # --gone drops every dead section and keeps the live one.
    cfg_c=$tmp/record/c/cfg
    cfg_d=$tmp/record/d/cfg
    file_c=$cfg_c/config.lisp
    file_d=$cfg_d/config.lisp
    write_config "$cfg_c" <<LISP
(apt "record-c")
LISP
    write_config "$cfg_d" <<LISP
(apt "record-d")
LISP
    on "$home" sync --dir "$cfg_c"
    on "$home" sync --dir "$cfg_d"
    rm -rf "$tmp/record/c" "$tmp/record/d"
    on "$home" forget --gone
    expect_code "forget --gone drops every dead section" 0
    expect_in   "and counts what it dropped" "forgot 2 dead sections"
    if grep -qE -- "$file_c|$file_d" "$home.record" 2>/dev/null; then
        bad "and no dead section is left in the record"
    else
        ok "and no dead section is left in the record"
    fi
    expect_file_in "and the live section is still there" "$home.record" "$file_b"
    on "$home" doctor --dir "$cfg_b"
    expect_in "doctor now reports no dead section" "no section names a config that is gone"

    # A config reached through a symlinked parent keeps the resolved record key.
    lhome=$tmp/record/link/home
    lreal=$tmp/record/link/real
    llink=$tmp/record/link/link
    machine "$lhome"
    mkdir -p "$lreal"
    ln -s "$lreal" "$llink"
    write_config "$lreal" <<'LISP'
(defbackend symlinked
  :lisp (lambda (action args) (declare (ignore args)) (eq action :apply)))
(symlinked "item")
LISP
    on "$lhome" sync --dir "$llink"
    expect_code "symlinked parent: sync records the config" 0
    rm "$lreal/config.lisp"
    on "$lhome" forget --config "$llink/config.lisp"
    expect_code "symlinked parent: forget --config drops the stored section" 0
    expect_in   "symlinked parent: and says which section it dropped" "forgot the section"
    if grep -qF "$lreal/config.lisp" "$lhome.record" 2>/dev/null; then
        bad "symlinked parent: the recorded section is gone"
    else
        ok "symlinked parent: the recorded section is gone"
    fi

    # An unreadable record is a doctor problem, not a clean bill of health.
    chome=$tmp/record/corrupt/home
    machine "$chome"
    printf 'garbage (((' > "$chome.record"
    on "$chome" doctor --dir "$cfg_b"
    expect_code "doctor reports an unreadable record" 1
    expect_in   "doctor says the record cannot be read" "cannot be read"
}

## fence_install -----------------------------------------------------------
# The installer is how most people get shtar: a release tarball unpacked into a
# prefix, no toolchain, no clone. Watched with no network, through install.sh's
# own SHTAR_URL hook, from a tarball this tree builds.
fence_install() {
    if [ ! -f "$root/install.sh" ] || [ ! -f "$root/scripts/package.sh" ]; then
        gap "install.sh or scripts/package.sh is not in this tree, so the installed layout is not watched"
        return
    fi
    work=$tmp/install
    mkdir -p "$work"
    # package.sh reads the tree it stands in and writes ./dist, like CI runs it.
    # It stands in a throwaway copy of the tree, not in $root: the gates run at
    # once (scripts/parallel.sh) and harness-mutation tars $root while this one
    # would be creating and removing $root/dist under it.
    tree=$work/tree
    mkdir -p "$tree"
    cp -R "$root/scripts" "$root/backends" "$root/lib" "$tree/"
    cp "$root/README.org" "$root/CHANGELOG.md" "$root/LICENSE" "$tree/"
    for lib in "$root"/lib*.dylib; do
        [ -f "$lib" ] && cp "$lib" "$tree/"
    done
    case $(uname -s) in Darwin) host_os=darwin ;; *) host_os=linux ;; esac
    ( cd "$tree" && SHTAR_CORE=$SHTAR sh scripts/package.sh "$host_os" "$(uname -m)" ) \
        > "$work/package.log" 2>&1
    built=$?
    tarball=$tree/dist/shtar-$host_os-$(uname -m).tar.gz
    if [ "$built" -ne 0 ] || [ ! -f "$tarball" ]; then
        bad "a release tarball is built from this tree"
        head -3 "$work/package.log"
        return
    fi
    ok "a release tarball is built from this tree"
    mv "$tarball" "$work/"
    tarball=$work/$(basename "$tarball")
    ( cd "$work" && SHTAR_PREFIX="$work/prefix" SHTAR_URL="file://$tarball" \
        sh "$root/install.sh" ) > "$work/install.log" 2>&1
    code=$?
    expect_code "the installer unpacks it into a prefix" 0
    expect_file "and leaves a wrapper behind" "$work/prefix/bin/shtar"
    want=$(ls "$root"/backends/*.lisp | wc -l)
    found=$("$work/prefix/bin/shtar" backends 2>/dev/null | wc -l)
    if [ "$found" -eq "$want" ]; then
        ok "and the installed tool finds all $want backends"
    else
        bad "and the installed tool finds all $want backends (it found $found)"
    fi
    # A tarball whose core cannot start is refused before it replaces a working
    # install: the previous version still runs and answers.
    ( cd "$work" && SHTAR_PREFIX="$work/kept" SHTAR_URL="file://$tarball" \
        sh "$root/install.sh" ) > "$work/install-kept.log" 2>&1
    code=$?
    expect_code "a good tarball installs into a prefix" 0
    kept_before=$("$work/kept/bin/shtar" --version 2>&1)
    mkdir -p "$work/broken/unpack"
    tar -xzf "$tarball" -C "$work/broken/unpack" --strip-components=1
    printf '#!/bin/sh\nexit 1\n' > "$work/broken/unpack/libexec/shtar-core"
    chmod 755 "$work/broken/unpack/libexec/shtar-core"
    tar -czf "$work/broken/shtar-broken.tar.gz" -C "$work/broken" unpack
    ( cd "$work" && SHTAR_PREFIX="$work/kept" SHTAR_URL="file://$work/broken/shtar-broken.tar.gz" \
        sh "$root/install.sh" ) > "$work/install-broken.log" 2>&1
    code=$?
    expect_code "a tarball whose core cannot start is refused" 1
    expect_file_in "and says it does not run" "$work/install-broken.log" "does not run"
    if [ "$("$work/kept/bin/shtar" --version 2>&1)" = "$kept_before" ]; then
        ok "and the working install in that prefix still runs"
    else
        bad "and the working install in that prefix still runs"
    fi
    # The installer checks a checksum when the release ships one beside the
    # tarball, and refuses one that does not match.
    sums=$(command -v sha256sum || command -v shasum)
    if [ -n "$sums" ]; then
        ( cd "$work" && case $sums in
                        *sha256sum) sha256sum "$(basename "$tarball")" > SHA256SUMS ;;
                        *) shasum -a 256 "$(basename "$tarball")" > SHA256SUMS ;;
                        esac )
        ( cd "$work" && SHTAR_PREFIX="$work/checked" SHTAR_URL="file://$tarball" \
            sh "$root/install.sh" ) > "$work/install-ok.log" 2>&1
        code=$?
        expect_code "the installer takes a tarball that matches its checksum" 0
        expect_file_in "and says so" "$work/install-ok.log" "checksum ok"
        # A binary-mode sums file writes *name in the second field.
        sed 's/  / */' "$work/SHA256SUMS" > "$work/SHA256SUMS.bin"
        mv "$work/SHA256SUMS.bin" "$work/SHA256SUMS"
        ( cd "$work" && SHTAR_PREFIX="$work/binary" SHTAR_URL="file://$tarball" \
            sh "$root/install.sh" ) > "$work/install-binary.log" 2>&1
        code=$?
        expect_code "the installer reads a binary-mode checksum line" 0
        expect_file_in "and says so" "$work/install-binary.log" "checksum ok"
        # A sums file with no line for the tarball says the check was skipped.
        printf '%064d  %s\n' 0 some-other-asset.tar.gz > "$work/SHA256SUMS"
        ( cd "$work" && SHTAR_PREFIX="$work/unlisted" SHTAR_URL="file://$tarball" \
            sh "$root/install.sh" ) > "$work/install-unlisted.log" 2>&1
        code=$?
        expect_code "the installer still installs when no line names the tarball" 0
        expect_file_in "and says the checksum was skipped" "$work/install-unlisted.log" "no checksum for"
        # A mirror's tarball is matched by the URL's basename, not the local name.
        cp "$tarball" "$work/shtar-0.3.0-linux.tar.gz"
        ( cd "$work" && case $sums in
                        *sha256sum) sha256sum shtar-0.3.0-linux.tar.gz > SHA256SUMS ;;
                        *) shasum -a 256 shtar-0.3.0-linux.tar.gz > SHA256SUMS ;;
                        esac )
        ( cd "$work" && SHTAR_PREFIX="$work/mirror" SHTAR_URL="file://$work/shtar-0.3.0-linux.tar.gz" \
            sh "$root/install.sh" ) > "$work/install-mirror.log" 2>&1
        code=$?
        expect_code "the installer finds a checksum named by the URL's basename" 0
        expect_file_in "and says so" "$work/install-mirror.log" "checksum ok"
        printf '%064d  %s\n' 0 "$(basename "$tarball")" > "$work/SHA256SUMS"
        ( cd "$work" && SHTAR_PREFIX="$work/refused" SHTAR_URL="file://$tarball" \
            sh "$root/install.sh" ) > "$work/install-bad.log" 2>&1
        code=$?
        expect_code "and refuses a tarball that does not match" 1
        expect_file_in "and names the mismatch" "$work/install-bad.log" "checksum mismatch"
        expect_no_file "and installs nothing when it refuses" "$work/refused/bin/shtar"
    else
        gap "no sha256sum or shasum here, so the installer's checksum branch is not watched"
    fi
    # A version given as the published tag shape carries one leading v in the URL.
    fake=$work/fakebin
    mkdir -p "$fake"
    printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/curl.args"\nexit 1\n' "$work" > "$fake/curl"
    chmod 755 "$fake/curl"
    ( cd "$work" && PATH="$fake:$PATH" SHTAR_VERSION=v0.3.0 SHTAR_PREFIX="$work/vprefix" \
        sh "$root/install.sh" ) > "$work/install-v.log" 2>&1
    if grep -qF "releases/download/v0.3.0/shtar-" "$work/curl.args" &&
       ! grep -qF "vv0.3.0" "$work/curl.args"; then
        ok "a version given with its leading v builds the release URL with one v"
    else
        bad "a version given with its leading v builds the release URL with one v"
        cat "$work/curl.args"
    fi
    mkdir -p "$work/cfg"
    printf '(dir "%s/demo-dir")\n' "$work" > "$work/cfg/config.lisp"
    out=$(cd "$work" && HOME=$work/home "$work/prefix/bin/shtar" check --dir "$work/cfg" 2>&1)
    code=$?
    expect_code "and it checks a config with a shipped backend" 1
    expect_in   "and reports the directory missing" "[ -- ] dir"
}

## fence_demo --------------------------------------------------------------
# The shipped tour, which is the first thing anyone runs: demo/run.sh drives the
# real demo/config.lisp with the real backends, in a throwaway HOME.
fence_demo() {
    if [ ! -f "$root/demo/run.sh" ]; then
        gap "demo/run.sh is not in this tree, so the tour is not watched here"
        return
    fi
    home=$tmp/demo/home
    machine "$home"
    out=$(HOME=$home PATH="$home/bin:$PATH" SHTAR_SHIPPED="$root" SHTAR="$SHTAR" \
          SHTAR_DEMO_DIR="$root/demo" sh "$root/demo/run.sh" 2>&1)
    code=$?
    tour=$out                      # `on' below overwrites the global
    expect_code "the shipped tour runs end to end" 0
    expect_in   "and it made things true" "[chg ]"
    expect_not_in "and nothing failed on the way" "[FAIL]"
    on "$home" check --dir "$root/demo"
    expect_code "what the tour left is converged" 0
    expect_not_in "with nothing missing" "[ -- ]"
    # The README prints the same tour, so the detail line it shows under the
    # [chg ] result must be the line the tour prints -- an older template quoted
    # in the manual is an output a reader can never reproduce (#126).
    documented=$(sed -n 's/^       \(mkdir -p .*\)$/\1/p' "$root/README.org" | head -1 |
                 sed "s|/home/shaul|$home|g")
    printed=$(printf '%s\n' "$tour" | grep -F -- 'mkdir -p ' | head -1 |
              sed 's/^ *//')
    if [ -n "$documented" ] && [ "$documented" = "$printed" ]; then
        ok "the detail line the README shows is the one the tour printed"
    else
        bad "the detail line the README shows is the one the tour printed"
        printf '  README: %s\n  tour:   %s\n' "$documented" "$printed"
    fi
}

## fence_configs -----------------------------------------------------------
# The whole of what the repository ships as config, not one favourite file: each
# converges, a second sync changes nothing, and `emit sexp' -- the statements as
# config again -- reads back in and is already satisfied.
fence_configs() {
    found=$(cd "$root" && find . -name config.lisp -not -path './test/*' | LC_ALL=C sort)
    if [ -z "$found" ]; then bad "the tree ships a config to check (found none)"; fi
    for file in $found; do
        name=$(printf '%s' "$file" | tr './' '__')
        home=$tmp/configs/$name/home
        dir=$home/.config/shtar
        machine "$home"
        mkdir -p "$dir"
        sourcedir=$(dirname "$file")
        cp -r "$root/$sourcedir/." "$dir/"
        # A config that names its own directory beside itself (the example's
        # ~/.config/shtar/example/notes.rc) needs that directory under its name.
        if [ "$sourcedir" != "." ]; then
            cp -r "$root/$sourcedir" "$dir/$(basename "$sourcedir")"
        fi
        on "$home" sync --dir "$dir"
        expect_code   "$file: syncs" 0
        expect_not_in "$file: with nothing failing" "[FAIL]"
        expect_not_in "$file: and nothing skipped" "[skip]"
        dangling=$(find "$home" -type l -exec sh -c 'for link; do [ -e "$link" ] || printf "%s\n" "$link"; done' sh {} +)
        if [ -z "$dangling" ]; then
            ok "$file: nothing it linked is dangling"
        else
            bad "$file: nothing it linked is dangling ($dangling)"
        fi
        snapshot "$home" > "$tmp/configs/$name/before"
        on "$home" sync --dir "$dir"
        expect_code   "$file: a second sync exits 0" 0
        expect_not_in "$file: and changes nothing" "[chg ]"
        expect_not_in "$file: and removes nothing" "[rm  ]"
        snapshot "$home" > "$tmp/configs/$name/after"
        if cmp -s "$tmp/configs/$name/before" "$tmp/configs/$name/after"; then
            ok "$file: the machine it converges to is the same machine"
        else
            bad "$file: the machine it converges to is the same machine"
            diff "$tmp/configs/$name/before" "$tmp/configs/$name/after" | head -6
        fi
        on "$home" emit sexp --dir "$dir"
        expect_code "$file: emit sexp writes statements" 0
        printf '%s\n' "$out" > "$tmp/configs/$name/statements.sexp"
        on "$home" check --config "$tmp/configs/$name/statements.sexp"
        expect_code "$file: and they read back in, already satisfied" 0
    done
}

## fence_untouched ---------------------------------------------------------
# The promise that makes the tool safe to run: a sync changes the statements it
# was given and nothing else. For every kind, plant a resource the config never
# mentions, plant it without claiming it (--no-record, so shtar does not own it
# and may neither adopt nor remove it), then sync a different resource of the
# same kind and require the planted one to be exactly where it was -- while the
# run says nothing about it.
fence_untouched() {
    while IFS='|' read -r kind statement failmode; do
        [ -n "$kind" ] || continue
        home=$tmp/untouched/$kind/home
        cfg=$tmp/untouched/$kind/cfg
        machine "$home"
        mkdir -p "$tmp/untouched/$kind"
        plant=$(printf '%s' "$statement" | sed 's/"\([^"]*\)"/"\1-planted"/g')
        # A kind whose argument is a source needs that source to exist: give the
        # planted variant a twin of whatever the fenced one reads.
        for literal in $(printf '%s' "$plant" | grep -o '"~/[^"]*"'); do
            relative=$(printf '%s' "$literal" | tr -d '"')
            relative=${relative#\~/}
            twin=$home/${relative%-planted}
            if [ -e "$twin" ] && [ ! -e "$home/$relative" ]; then cp "$twin" "$home/$relative"; fi
        done
        write_config "$cfg" <<LISP
$plant
LISP
        on "$home" sync --no-record --dir "$cfg"
        expect_code "$kind: a resource can be planted without being claimed" 0
        untouched_state "$home" "$cfg" > "$tmp/untouched/$kind/before"
        if [ -s "$tmp/untouched/$kind/before" ]; then
            ok "$kind: the planted resource is on the machine, to be watched"
        else
            gap "$kind: nothing observable was planted, so 'leaves it alone' is not watched"
            continue
        fi
        write_config "$cfg" <<LISP
$statement
LISP
        on "$home" sync --dir "$cfg"
        expect_code "$kind: the config's own statement is applied" 0
        expect_in   "$kind: and the run reports it as changed" "[chg ] $kind"
        expect_not_in "$kind: and the run never mentions the planted one" "-planted"
        untouched_state "$home" "$cfg" > "$tmp/untouched/$kind/after"
        if cmp -s "$tmp/untouched/$kind/before" "$tmp/untouched/$kind/after"; then
            ok "$kind: the planted resource is exactly where it was"
        else
            bad "$kind: the planted resource is exactly where it was"
            diff "$tmp/untouched/$kind/before" "$tmp/untouched/$kind/after" | head -6
        fi
    done <<EOF
$table
EOF
}

# What the planted resource looks like on the machine: its paths under HOME (the
# .stub record is excluded from snapshot), the stub's own file for it, and
# anything written beside the config -- the pipe backend keeps markers there.
untouched_state() {                # untouched_state HOME CFG
    snapshot "$1" | grep -F -- '-planted'
    ls "$1"/.stub/*/*-planted* 2>/dev/null | LC_ALL=C sort
    ( cd "$2" 2>/dev/null && find . -name '*-planted*' 2>/dev/null | LC_ALL=C sort )
}

## fence_grammar -----------------------------------------------------------
# The names a config may write: every manager lib/managers.lisp offers either
# has a backend here -- and then `(pkg ...)' declares a statement for it -- or it
# has none, and `(pkg ...)' says so, naming the manager. Silence is the failure.
fence_grammar() {
    home=$tmp/grammar/home
    cfg=$tmp/grammar/cfg
    machine "$home"
    mkdir -p "$cfg"
    cat > "$cfg/config.lisp" <<'LISP'
(include "managers")
(dolist (entry *managers*) (format t "~(~a~) ~a~%" (car entry) (cadr entry)))
LISP
    on "$home" check --dir "$cfg"
    expect_code "the managers module reads" 0
    managers=$(printf '%s\n' "$out" | grep -E '^[a-z]+ [a-z-]+$' | LC_ALL=C sort)
    if [ -n "$managers" ]; then
        ok "the manager population is computed from the module ($(printf '%s\n' "$managers" | grep -c .) of them)"
    else
        bad "the manager population is computed from the module (found none)"
        printf '%s\n' "$out" | head -5
    fi
    implemented=$(implemented_kinds)
    printf '%s\n' "$managers" | while read -r manager program; do
        [ -n "$manager" ] || continue
        home=$tmp/grammar/$manager/home
        cfg=$tmp/grammar/$manager/cfg
        machine "$home"
        ln -sf "$root/test/stub.sh" "$home/bin/$program"
        write_config "$cfg" <<LISP
(include "managers")
(setf *managers* '(( $manager "$program")))
(pkg "fence-pkg")
LISP
        on "$home" check --dir "$cfg"
        if printf '%s\n' "$implemented" | grep -qx "$manager"; then
            expect_code "$manager: (pkg ...) declares a $manager statement" 1
            expect_in   "$manager: and the statement is missing, so it is declared" "[ -- ] $manager"
            expect_in   "$manager: and it names the package" "fence-pkg"
        else
            expect_code "$manager: (pkg ...) has a $manager backend" 1
            expect_in   "$manager: and the statement is declared" "[ -- ] $manager"
            bad "$manager: a manager in lib/managers.lisp has a backend"
        fi
    done > "$tmp/grammar/report"
    report=$(cat "$tmp/grammar/report")
    PASS=$((PASS + $(printf '%s\n' "$report" | grep -c '^ok')))
    FAIL=$((FAIL + $(printf '%s\n' "$report" | grep -c '^FAIL')))
    printf '%s\n' "$report"
}

## fence_errors ------------------------------------------------------------
# A statement that references something absent fails with a message naming it, at
# the line of the file that said it. What must never happen is the other shape: a
# Lisp condition trace, which leaves the person reading the compiler instead of
# the answer.
fence_errors() {
    errors='
unknown backend|(nosuchbackend "x")|check|2|nosuchbackend
unknown module|(include "nosuchmodule")|check|2|nosuchmodule
absent needs a statement|(absent 5)|check|2|absent
too few arguments|(gsettings "only-one")|check|1|placeholder
a source file that is not there|(file "~/fence-absent-src" "~/fence-dst")|sync|1|fence-absent-src
a backend that cannot be listed|(adopt nosuchbackend)|adopt|2|nosuchbackend
'
    while IFS='|' read -r label config verb want needle; do
        [ -n "$label" ] || continue
        home=$tmp/errors/$verb/home
        cfg=$tmp/errors/$verb/cfg
        machine "$home"
        mkdir -p "$cfg"
        : > "$cfg/config.lisp"
        case $verb in
            adopt) on "$home" adopt "$needle" ;;
            *)     write_config "$cfg" <<LISP
$config
LISP
                   on "$home" "$verb" --dir "$cfg" ;;
        esac
        expect_code "$label exits $want" "$want"
        expect_in "$label is reported, and the message names it" "$needle"
        if printf '%s\n' "$out" | grep -qF "config.lisp:"; then
            ok "$label: the answer carries the file and the line"
        elif [ "$verb" = adopt ]; then
            ok "$label: the answer names the backend (adopt reads no file)"
        else
            bad "$label: the answer carries the file and the line"
            printf '%s\n' "$out" | head -6
        fi
        if printf '%s\n' "$out" | tail -3 |
           grep -qE 'STYLE-WARNING|compilation unit finished|caught ERROR|caught WARNING|Backtrace|debugger invoked'; then
            bad "$label: the answer is a message, not a Lisp condition trace"
        else
            ok "$label: the answer is a message, not a Lisp condition trace"
        fi
    done <<EOF
$errors
EOF

    # The one place a trace still appears is before the message, not after it:
    # SBCL warns about the undefined function while the form is compiled. The
    # answer is right and the noise around it is a defect of its own.
    home=$tmp/errors/noise/home
    cfg=$tmp/errors/noise/cfg
    machine "$home"
    write_config "$cfg" <<LISP
(nosuchbackend "x")
LISP
    on "$home" check --dir "$cfg"
    if printf '%s\n' "$out" | grep -qE 'STYLE-WARNING|compilation unit finished'; then
        bad "an unknown backend is answered with no compiler warning before it"
        printf '%s\n' "$out" | head -6
    else
        ok "an unknown backend is answered with no compiler warning before it"
    fi
}

## fence_verbs -------------------------------------------------------------
# Every word the manual tells you to type is a verb the tool has, and every verb
# the tool has is in the manual -- both directions, computed from the two files
# that are meant to agree.
fence_verbs() {
    home=$tmp/verbs/home
    cfg=$tmp/verbs/cfg
    machine "$home"
    mkdir -p "$cfg"
    : > "$cfg/config.lisp"
    # The manual's verb block: lines that read `shtar WORD   # ...'. Prose that
    # happens to start with the word shtar is not a promise about a verb.
    documented=$(sed -n '/^\* Verbs$/,/^\* /p' "$root/README.org" | grep -E '^shtar ' |
                 awk '{print $2}' | grep -E '^[a-z]+$' | LC_ALL=C sort -u)
    on "$home" commands --dir "$cfg"
    expect_code "commands lists what the tool has" 0
    listed=$(printf '%s\n' "$out" | sed -n '/^verbs$/,/^$/p' | awk '{print $1}' | grep -v '^verbs$' | LC_ALL=C sort)
    for word in $documented; do
        if printf '%s\n' "$listed" | grep -qx "$word"; then
            ok "the manual's '$word' is a verb the tool has"
        else
            bad "the manual's '$word' is a verb the tool has (the manual names it, shtar commands does not)"
        fi
    done
    for word in $listed; do
        if printf '%s\n' "$documented" | grep -qx "$word"; then
            ok "the verb '$word' is in the manual's list"
        elif grep -qw -- "$word" "$root/README.org"; then
            gap "the manual names '$word' but its verb block does not list it (filed as issue #6)"
        else
            bad "the verb '$word' is in the manual's list (the tool has it, README.org never says the word)"
        fi
        on "$home" help "$word"
        expect_code "the verb '$word' has a page of its own" 0
    done

    # A word that is neither a verb nor a config function, on a machine whose
    # config does not exist: both facts in one line, exit 2.
    on "$home" nosuchword --dir "$tmp/verbs/empty"
    expect_code "an unknown word with no config is refused" 2
    expect_in   "and names the word" "nosuchword is not a shtar verb"
    expect_in   "and says there is no config to define one" "no config at"

    # Called once on a machine that has a config, every verb either works or says
    # what it needs. What none of them may do is fall over: exit 3 (the machine
    # refused), exit 4 (shtar broke), or a trace.
    for word in $listed; do
        on "$home" "$word" --dir "$cfg" < /dev/null
        case $code in
            0|1) ok "the verb '$word' runs (exit $code)" ;;
            2)   if printf '%s\n' "$out" | grep -qE '^shtar: '; then
                     ok "the verb '$word' says what is wrong, in one line (exit 2)"
                 else
                     bad "the verb '$word' says what is wrong, in one line (exit 2, and nothing said)"
                     printf '%s\n' "$out" | head -3
                 fi ;;
            *)   bad "the verb '$word' runs without breaking (exit $code)"
                 printf '%s\n' "$out" | head -3 ;;
        esac
        if printf '%s' "$out" | grep -qiE 'Backtrace|debugger invoked|unhandled condition'; then
            bad "the verb '$word' does not fall over"
        fi
    done
}

## the runner --------------------------------------------------------------

fences="table kinds-probe kinds-apply kinds-idempotent kinds-script kinds-failure kinds-removal prune drift chunking arity hooks keys lisp policies record configs install untouched demo grammar errors verbs"

usage() {
    printf 'fences:\n'
    for name in $fences; do printf '  %s\n' "$name"; done
    printf '\nnothing else runs: sh test/run.sh <fence>\n'
}

run_fence() {
    printf '\n### %s\n' "$1"
    "fence_$(printf '%s' "$1" | tr '-' '_')"
}

build_image

case "${1:-}" in
    ""|all) for name in $fences; do run_fence "$name"; done ;;
    list|help|-h|--help) usage; exit 0 ;;
    *)
        if printf '%s\n' $fences | grep -qx "$1"; then
            run_fence "$1"
        else
            printf 'no fence called %s\n\n' "$1"
            usage
            exit 2
        fi ;;
esac

summary
