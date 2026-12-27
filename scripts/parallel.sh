#!/bin/sh
# parallel.sh -- run independent make targets at once, each with its own log.
#
#   sh scripts/parallel.sh TARGET...
#
# Every target is one `make' with its own log file, so their output cannot
# interleave. A finished gate's whole log is printed at once, in the order it
# finished, and the exit status is 1 when any gate failed. SHTAR_TEST_JOBS caps
# how many run at once (default: the machine's processor count, at least 1).
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)

if [ $# -eq 0 ]; then
    echo "usage: sh scripts/parallel.sh TARGET..." >&2
    exit 2
fi

jobs=${SHTAR_TEST_JOBS:-}
if [ -z "$jobs" ]; then
    jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || jobs=4
fi
case $jobs in
    ''|*[!0-9]*|0) jobs=4 ;;
esac

logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

# A target is one make word, so lists of them need no quoting.
drop() { # drop LIST WORD -- the space-separated LIST without its first WORD
    left=""
    for word in $1; do
        if [ "$word" = "$2" ]; then
            continue
        fi
        left="${left:+$left }$word"
    done
    printf '%s' "$left"
}

launch() { # launch TARGET
    (
        make -s -C "$root" "$1" > "$logs/$1.log" 2>&1
        printf '%s\n' "$?" > "$logs/$1.status"
    ) &
}

report() { # report TARGET STATUS
    printf '\n=== %s ===\n' "$1"
    cat "$logs/$1.log"
    if [ "$2" -ne 0 ]; then
        printf '=== %s FAILED (exit %s) ===\n' "$1" "$2"
        failed="${failed:+$failed }$1"
    fi
}

remaining="$*"
running=""
failed=""

while [ -n "$remaining" ] || [ -n "$running" ]; do
    count=0
    for target in $running; do
        count=$((count + 1))
    done
    if [ -n "$remaining" ] && [ "$count" -lt "$jobs" ]; then
        case $remaining in
            *" "*) next=${remaining%% *}; remaining=${remaining#* } ;;
            *) next=$remaining; remaining="" ;;
        esac
        running="${running:+$running }$next"
        launch "$next"
        continue
    fi
    progressed=0
    for target in $running; do
        if [ -f "$logs/$target.status" ]; then
            status=$(cat "$logs/$target.status")
            report "$target" "$status"
            running=$(drop "$running" "$target")
            progressed=1
            break
        fi
    done
    [ "$progressed" -eq 1 ] || sleep 0.2
done

if [ -n "$failed" ]; then
    count=0
    for target in $failed; do
        count=$((count + 1))
    done
    printf '\n%d gate(s) failed: %s\n' "$count" "$failed"
    exit 1
fi
printf '\nall gates passed\n'
