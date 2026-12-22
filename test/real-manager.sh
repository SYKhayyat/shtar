#!/bin/sh
# real-manager.sh -- a real package manager installs and removes a real package.
#
#   sh test/real-manager.sh BACKEND PACKAGE
#
# The fences drive the shipped backends with test/stub.sh; this drives one
# against the manager itself, with the real sudo and the real package database,
# and checks the promise both ways: the line makes the package be there, and
# deleting the line takes it back out.
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
backend=${1:?usage: real-manager.sh BACKEND PACKAGE}
package=${2:?usage: real-manager.sh BACKEND PACKAGE}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
prefix=$tmp/prefix
make -s -C "$root" install PREFIX="$prefix" >/dev/null 2>&1
home=$tmp/home
cfg=$tmp/cfg
mkdir -p "$home" "$cfg/backends"
cp "$root"/backends/*.lisp "$root"/backends/pipe.sh "$cfg/backends/"
export HOME=$home
unset XDG_CONFIG_HOME XDG_STATE_HOME
shtar=$prefix/bin/shtar

prepare() {
    case $backend in
        apt)    sudo apt-get update -qq ;;
        dnf)    sudo dnf -q makecache ;;
        pacman) sudo pacman -Sy --noconfirm >/dev/null ;;
        zypper) sudo zypper --non-interactive --quiet refresh ;;
        apk)    sudo apk update >/dev/null ;;
        brew)   : ;;
        *) echo "FAIL: no real-manager case for backend $backend"; exit 1 ;;
    esac
}

installed() {
    case $backend in
        apt)           dpkg -s "$package" >/dev/null 2>&1 ;;
        dnf|zypper)    rpm -q "$package" >/dev/null 2>&1 ;;
        pacman)        pacman -Q "$package" >/dev/null 2>&1 ;;
        apk)           apk info -e "$package" >/dev/null 2>&1 ;;
        brew)          brew list --versions "$package" >/dev/null 2>&1 ;;
    esac
}

remove_now() {
    case $backend in
        apt)    sudo apt-get remove -y "$package" >/dev/null 2>&1 || true ;;
        dnf)    sudo dnf remove -y "$package" >/dev/null 2>&1 || true ;;
        pacman) sudo pacman -Rns --noconfirm "$package" >/dev/null 2>&1 || true ;;
        zypper) sudo zypper --non-interactive remove -y "$package" >/dev/null 2>&1 || true ;;
        apk)    sudo apk del "$package" >/dev/null 2>&1 || true ;;
        brew)   brew uninstall "$package" >/dev/null 2>&1 || true ;;
    esac
}

prepare
# A runner may already carry the package (macOS runners carry jq): start from
# absent so the install that is measured is shtar's.
if installed; then remove_now; fi
printf '(%s "%s")\n' "$backend" "$package" > "$cfg/config.lisp"
"$shtar" sync --dir "$cfg"
"$shtar" check --dir "$cfg"
if installed; then echo "REAL-$backend-INSTALLED"; else echo "FAIL: $backend did not install $package"; exit 1; fi
: > "$cfg/config.lisp"
"$shtar" sync --dir "$cfg"
if installed; then echo "FAIL: $backend did not remove $package"; exit 1; else echo "REAL-$backend-REMOVED"; fi
