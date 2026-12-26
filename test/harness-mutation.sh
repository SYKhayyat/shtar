#!/bin/sh
# harness-mutation.sh -- can the checks fail?
#
# A harness is trustworthy because its checks CAN go red, not because they are
# green. Here the binary is replaced by one that does nothing and exits 0: every
# check that still passes examined nothing. The e2e suite must fail, and by a
# wide margin, or the suite is not measuring the tool.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
copy=$tmp/repo
mkdir -p "$copy"
( cd "$root" && tar cf - --exclude=.git --exclude=shtar-core . ) | tar xf - -C "$copy"

printf '#!/bin/sh\n%s\n' "${SHTAR_STUB_BODY:-exit 0}" > "$copy/shtar"
chmod 755 "$copy/shtar"

( cd "$copy" && sh test/run.sh ) > "$tmp/out" 2>&1
code=$?
fails=$(grep -a -c '^FAIL' "$tmp/out" 2>/dev/null || true)
passes=$(grep -a -c '^ok' "$tmp/out" 2>/dev/null || true)
fails=${fails:-0}
passes=${passes:-0}

if [ "$code" -eq 0 ]; then
    echo "FAIL the e2e suite passed with a shtar that does nothing"
    exit 1
fi
if [ "$fails" -lt 30 ]; then
    echo "FAIL a stub shtar turned only $fails checks red (wanted at least 30)"
    grep -a '^ok' "$tmp/out" | head -20
    exit 1
fi
printf 'ok   a stub shtar turns the e2e suite red (%s failed, %s passed)\n' "$fails" "$passes"
printf '\n1 passed, 0 failed\n'
