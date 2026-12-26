#!/bin/sh
# mutants.sh -- prove each fence can go red.
#
# A fence nobody has broken on purpose is a fence that might be measuring
# nothing. One mutant per fence: a small edit to the tree, the fence it must
# break, and the exact line the fence must print when it breaks.
#
#   sh test/mutants.sh            every mutant
#   sh test/mutants.sh <fence>    the ones for one fence
#
# The tree is copied first, so the real one is never edited. A mutation that
# cannot be applied is reported as BROKEN -- a guard whose edit no longer applies
# has stopped guarding, and calling that a skip is how a fence rots.
#
# The edit must be one line-for-line literal (`from' occurs exactly once in the
# file), and it must be an edit the compiler survives: a mutant that fails to
# build tests the build, not the fence.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
copy=$tmp/repo
killed=0
survived=0
broken=0

# The mutants are data: test/mutants.tsv, one row each --
#   fence | file | from | to | the line that must appear when the fence breaks
mutants=$root/test/mutants.tsv

copy_tree() {
    mkdir -p "$copy"
    ( cd "$root" && tar cf - --exclude=.git --exclude=shtar-core . ) | tar xf - -C "$copy"
}

# One literal replacement, once. Exit 3 when FROM is not in the file exactly
# once: the mutant has stopped describing the tree it was written against.
mutate() {                         # mutate FILE FROM TO
    python3 - "$1" "$2" "$3" <<'PY'
import sys
path, old, new = sys.argv[1:4]
text = open(path).read()
if text.count(old) != 1:
    sys.exit(3)
open(path, 'w').write(text.replace(old, new, 1))
PY
}

run_mutant() {                     # run_mutant FENCE FILE FROM TO RED
    fence=$1
    file=$2
    from=$3
    to=$4
    red=$5
    if ! mutate "$copy/$file" "$from" "$to"; then
        printf 'BROKEN   %-16s %s: the mutant no longer applies\n' "$fence" "$file"
        broken=$((broken + 1))
        return
    fi
    out=$tmp/mutant.log
    case $fence in
        hostile|quoting|usage|roundtrip|modules|fuzz|installed|harness-mutation)
            # The new gates run against a saved image; build it from the
            # mutated tree once, so a mutant pays one compile, not one per call.
            if ! ( cd "$copy" && make -s image ) > "$tmp/build.log" 2>&1; then
                printf 'BROKEN   %-16s %s: the mutant does not compile\n' "$fence" "$file"
                broken=$((broken + 1))
                cp "$tmp/pristine/$file" "$copy/$file"
                return
            fi
            ( cd "$copy" && SHTAR='' sh "test/$fence.sh" ) > "$out" 2>&1 ;;
        *)
            ( cd "$copy" && sh test/run.sh "$fence" ) > "$out" 2>&1 ;;
    esac
    if grep -qF -- "building a saved image of this tree: FAILED" "$out"; then
        printf 'BROKEN   %-16s %s: the mutant does not compile\n' "$fence" "$file"
        broken=$((broken + 1))
        cp "$tmp/pristine/$file" "$copy/$file"
        return
    fi
    if grep -qF -- "$red" "$out"; then
        printf 'killed   %-16s %s\n               went red at: %s\n' "$fence" "$file" "$red"
        killed=$((killed + 1))
    else
        printf 'SURVIVED %-16s %s\n               no line containing: %s\n' "$fence" "$file" "$red"
        survived=$((survived + 1))
    fi
    cp "$tmp/pristine/$file" "$copy/$file"
}

copy_tree
mkdir -p "$tmp/pristine"
pristine_files=$(grep -v '^#' "$mutants" | cut -d'|' -f2 | LC_ALL=C sort -u)
for file in $pristine_files; do
    mkdir -p "$tmp/pristine/$(dirname "$file")"
    cp "$copy/$file" "$tmp/pristine/$file"
done

printf 'copy of the tree: %s\n\n' "$copy"
while IFS='|' read -r fence file from to red; do
    case $fence in ''|'#'*) continue ;; esac
    case "${1:-}" in
        ""|all) run_mutant "$fence" "$file" "$from" "$to" "$red" ;;
        *) if [ "$1" = "$fence" ]; then run_mutant "$fence" "$file" "$from" "$to" "$red"; fi ;;
    esac
done < "$mutants"

printf '\n%d killed, %d survived, %d broken\n' "$killed" "$survived" "$broken"
[ "$survived" -eq 0 ] && [ "$broken" -eq 0 ]
