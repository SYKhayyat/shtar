#!/bin/sh
# hermetic.sh -- the host's package managers are off limits to every test.
#
# Prepends a bin/ of failing stubs for every program the shipped backends use
# to list, install or remove, so a test cannot reach the real manager whatever
# flags it passes. Each call is recorded, and hermetic_check makes the suite
# fail when the log is not empty. A test that needs its own fake prepends its
# own bin/ to PATH (PATH="$fakebin:$PATH"), which shadows these stubs.
set -u

SHTAR_MANAGER_PROGRAMS=${SHTAR_MANAGER_PROGRAMS:-'sudo dpkg dpkg-query apt-get brew pacman npm pipx flatpak cargo gsettings systemctl git dnf zypper apk'}

if [ -n "${tmp:-}" ]; then
    hermetic_root=$tmp
    root=${root:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)}
else
    hermetic_root=$(mktemp -d)
    root=${root:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)}
fi
hermetic_bin=$hermetic_root/host-stubs
mkdir -p "$hermetic_bin"
for _program in $SHTAR_MANAGER_PROGRAMS; do
    ln -sf "$root/test/host-stub.sh" "$hermetic_bin/$_program"
done
unset _program
SHTAR_HOST_STUB_LOG=${SHTAR_HOST_STUB_LOG:-$hermetic_root/host-stubs.log}
: > "$SHTAR_HOST_STUB_LOG"
export SHTAR_HOST_STUB_LOG
PATH=$hermetic_bin:$PATH
export PATH

# hermetic_check -- 0 when no test reached a host program; prints what it found.
hermetic_check() {
    if [ -s "$SHTAR_HOST_STUB_LOG" ]; then
        printf 'FAIL a test tried to run a host package manager:\n'
        sed 's/^/     /' "$SHTAR_HOST_STUB_LOG"
        return 1
    fi
    return 0
}
