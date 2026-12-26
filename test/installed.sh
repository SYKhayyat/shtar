#!/bin/sh
# installed.sh -- the shipped artifact, not the checkout.
#
# `make install` writes bin/shtar, libexec/shtar-core and share/shtar; the
# wrapper finds the image and the backends from its own path with nothing set.
# The e2e suite runs against that binary, from a directory that is not the repo.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# The host's package managers are off limits, whatever flags a test passes.
. "$root/test/hermetic.sh"
prefix=$tmp/prefix

if ! make -s -C "$root" install PREFIX="$prefix" > "$tmp/install.log" 2>&1; then
    echo "FAIL make install did not finish"; cat "$tmp/install.log"; exit 1
fi

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

# install.sh's PATH advice is one pasteable shell line: the prefix is quoted.
sed -n '/^# --- shell quoting for the PATH advice ---/,/^# --- end shell quoting ---/p' \
    "$root/install.sh" > "$tmp/install-quote.sh"
# shellcheck disable=SC1090
. "$tmp/install-quote.sh"
cat > "$tmp/want-advice" <<'SH'
add /opt/$TOOLS/shtar/bin to PATH:  export PATH='/opt/$TOOLS/shtar/bin':"$PATH"
SH
if [ "$(path_advice '/opt/$TOOLS/shtar')" = "$(cat "$tmp/want-advice")" ]; then
    ok "install.sh quotes a prefix holding a dollar as one shell word"
else
    bad "install.sh quotes a prefix holding a dollar as one shell word"
    path_advice '/opt/$TOOLS/shtar'
fi
cat > "$tmp/want-quote" <<'SH'
add /opt/it's/shtar/bin to PATH:  export PATH='/opt/it'\''s/shtar/bin':"$PATH"
SH
if [ "$(path_advice "/opt/it's/shtar")" = "$(cat "$tmp/want-quote")" ]; then
    ok "install.sh escapes a single quote in the prefix"
else
    bad "install.sh escapes a single quote in the prefix"
    path_advice "/opt/it's/shtar"
fi

for path in bin/shtar libexec/shtar-core share/shtar/backends/dir.lisp share/shtar/lib/guard.lisp; do
    if [ -e "$prefix/$path" ]; then ok "installed $path"; else bad "installed $path"; fi
done

# A prefix with a space works the way install.sh's does: every path in the recipe
# is quoted and the wrapper finds its own libexec instead of a baked prefix.
spaced="$tmp/prefix with space"
if make -s -C "$root" install PREFIX="$spaced" > "$tmp/install-spaced.log" 2>&1; then
    ok "make install into a prefix with a space"
else
    bad "make install into a prefix with a space"; cat "$tmp/install-spaced.log"
fi
if [ "$("$spaced/bin/shtar" --version 2>/dev/null)" = "shtar 0.3.0" ]; then
    ok "and the wrapper in the spaced prefix prints the version"
else
    bad "and the wrapper in the spaced prefix prints the version"
fi

unset SHTAR_SHIPPED XDG_CONFIG_HOME XDG_STATE_HOME
export HOME=$tmp/home
mkdir -p "$HOME"
cd "$tmp" || exit 1
if [ "$("$prefix/bin/shtar" --version)" = "shtar 0.3.0" ]; then ok "the installed wrapper prints the version"; else bad "the installed wrapper prints the version"; fi
"$prefix/bin/shtar" init cfg > "$tmp/init.out" 2>&1 && "$prefix/bin/shtar" sync --dir cfg > "$tmp/sync.out" 2>&1 && "$prefix/bin/shtar" check --dir cfg > "$tmp/check.out" 2>&1
if [ $? -eq 0 ] && grep -q "1 ok" "$tmp/check.out"; then ok "init, sync and check work from the installed tree"; else bad "init, sync and check work from the installed tree"; cat "$tmp/sync.out" "$tmp/check.out"; fi
"$prefix/bin/shtar" emit sh --dir cfg > "$tmp/run.sh" 2>/dev/null && sh -n "$tmp/run.sh"
if [ $? -eq 0 ]; then ok "the installed tool emits a valid script"; else bad "the installed tool emits a valid script"; fi
if "$prefix/bin/shtar" doctor --dir cfg > "$tmp/doctor.out" 2>&1 && grep -q "share/shtar/backends" "$tmp/doctor.out"; then
    ok "doctor finds the installed backends with nothing set"
else
    bad "doctor finds the installed backends with nothing set"; cat "$tmp/doctor.out"
fi

# The whole e2e suite, pointed at the installed binary.
if SHTAR="$prefix/bin/shtar" sh "$root/test/run.sh" > "$tmp/e2e.log" 2>&1; then
    ok "the e2e suite passes against the installed binary"
else
    bad "the e2e suite passes against the installed binary"
    grep -a -n '^FAIL' "$tmp/e2e.log" | head -10
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
