#!/bin/sh
# shtar installer: one command, no toolchain, no root unless you want it.
#
#   curl -fsSL https://raw.githubusercontent.com/SYKhayyat/shtar/main/install.sh | sh
#
# Environment:
#   SHTAR_PREFIX   where to install; default /usr/local when that is writable
#                  (or when run as root), else ~/.local
#   SHTAR_VERSION  a release version such as 0.3.0 or v0.3.0; default: the latest release
#   SHTAR_URL      install this tarball instead of downloading from GitHub
#                  (a mirror, or a file:// path)
#
# The layout it installs is the one shtar expects at run time:
#   $PREFIX/bin/shtar                 the wrapper
#   $PREFIX/libexec/shtar-core        the image
#   $PREFIX/share/shtar/{backends,lib}
set -eu

repo=SYKhayyat/shtar

say() { printf 'shtar: %s\n' "$*"; }
die() { printf 'shtar: %s\n' "$*" >&2; exit 1; }

# --- shell quoting for the PATH advice ---
sh_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}
path-advice() {
  printf 'add %s to PATH:  export PATH=%s:"$PATH"' "$1/bin" "$(sh_quote "$1/bin")"
}
# --- end shell quoting ---

usage() {
  cat <<'TEXT'
usage: install.sh [--prefix DIR] [--version TAG]

Installs a prebuilt shtar from the GitHub release. No SBCL, no build step.

Environment:
  SHTAR_PREFIX   where to install; default /usr/local when that is writable
                 (or when run as root), else ~/.local
  SHTAR_VERSION  a release version such as 0.3.0 or v0.3.0; default: the latest release
  SHTAR_URL      install this tarball instead of downloading from GitHub
TEXT
}

prefix=${SHTAR_PREFIX:-}
version=${SHTAR_VERSION:-}
url=${SHTAR_URL:-}

while [ $# -gt 0 ]; do
  case $1 in
    --prefix) [ $# -ge 2 ] || die "--prefix needs a directory"; prefix=$2; shift 2 ;;
    --version) [ $# -ge 2 ] || die "--version needs a release tag"; version=$2; shift 2 ;;
    --help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

os=$(uname -s)
case $os in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  *) die "no release for $os; build from source: make install" ;;
esac

arch=$(uname -m)
case $arch in
  x86_64|amd64) arch=x86_64 ;;
  arm64|aarch64) arch=arm64 ;;
  *) die "no release for $arch; build from source: make install" ;;
esac

if [ -z "$prefix" ]; then
  if [ "$(id -u)" = 0 ] || [ -w /usr/local ]; then prefix=/usr/local; else prefix=$HOME/.local; fi
fi

asset=shtar-$os-$arch.tar.gz
if [ -z "$url" ]; then
  if [ -n "$version" ]; then
    version=${version#v}
    url=https://github.com/$repo/releases/download/v$version/$asset
  else
    url=https://github.com/$repo/releases/latest/download/$asset
  fi
fi

fetch() {
  if command -v curl >/dev/null 2>&1; then curl -fLsS -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"
  else die "need curl or wget to download $1"
  fi
}

verify() {
  sums=$1
  file=$2
  fetch "$(dirname "$url")/SHA256SUMS" "$sums" 2>/dev/null ||
    { say "no SHA256SUMS beside the tarball; skipping the checksum"; return 0; }
  want=$(awk -v f="$(basename "$file")" -v g="$(basename "$url")" \
         '{ n=$2; sub(/^\*/, "", n); if (n == f || n == g) { print $1; exit } }' "$sums")
  if [ -z "$want" ]; then
    say "no checksum for $(basename "$url") in SHA256SUMS; skipping the checksum"
    return 0
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    got=$(sha256sum "$file" | awk '{print $1}')
  elif command -v shasum >/dev/null 2>&1; then
    got=$(shasum -a 256 "$file" | awk '{print $1}')
  else
    say "no sha256 tool here; skipping the checksum"
    return 0
  fi
  [ "$got" = "$want" ] || die "checksum mismatch for $asset"
  say "checksum ok"
}

tmp=$(mktemp -d)
check=
trap 'rm -rf "$tmp" "$check"' EXIT INT TERM

say "downloading $url"
fetch "$url" "$tmp/$asset"
verify "$tmp/SHA256SUMS" "$tmp/$asset"

mkdir -p "$tmp/unpack"
tar -xzf "$tmp/$asset" -C "$tmp/unpack" --strip-components=1
[ -x "$tmp/unpack/bin/shtar" ] || die "$asset does not look like a shtar release"
# Validate the unpacked tree before replacing anything in the prefix, so a
# tarball that cannot run here leaves the working install untouched. A staging
# directory under TMPDIR can be mounted noexec, so a tree that cannot start
# there is tried once beside the prefix, on the filesystem it will live on.
if ! "$tmp/unpack/bin/shtar" --version >/dev/null 2>&1; then
    install -d "$prefix"
    check=$(mktemp -d "$prefix/.shtar-check.XXXXXX" 2>/dev/null) || check=
    if [ -z "$check" ] || ! cp -R "$tmp/unpack/." "$check/"; then
        die "$asset does not run on this machine"
    fi
    "$check/bin/shtar" --version >/dev/null 2>&1 ||
        die "$asset does not run on this machine"
    rm -rf "$check"
    check=
fi

install -d "$prefix/bin" "$prefix/libexec" "$prefix/share/shtar"
install -m 755 "$tmp/unpack/bin/shtar" "$prefix/bin/shtar"
# Every file in libexec: the core, and any runtime library bundled beside it.
cp -R "$tmp/unpack/libexec/." "$prefix/libexec/"
chmod 755 "$prefix/libexec/shtar-core"
rm -rf "$prefix/share/shtar/backends" "$prefix/share/shtar/lib"
cp -R "$tmp/unpack/share/shtar/." "$prefix/share/shtar/"

installed_version=$("$prefix/bin/shtar" --version) || die "installed the files, but $prefix/bin/shtar does not run on this machine"
say "installed $installed_version in $prefix"
case ":$PATH:" in
  *":$prefix/bin:"*) ;;
  *) say "$(path-advice "$prefix")" ;;
esac
