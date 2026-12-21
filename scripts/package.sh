#!/bin/sh
# scripts/package.sh OS ARCH -- write dist/shtar-OS-ARCH.tar.gz from ./shtar-core.
#
# The tree is the installed one, so an unpacked tarball works in place:
#   bin/shtar              wrapper, finds its own libexec and share
#   libexec/shtar-core     the image
#   share/shtar/backends   the backends
#   share/shtar/lib        the modules
set -eu

os=${1:?usage: scripts/package.sh OS ARCH}
arch=${2:?usage: scripts/package.sh OS ARCH}
name=shtar-$os-$arch
core=${SHTAR_CORE:-shtar-core}

[ -x "$core" ] || { echo "package: no $core here; build it first: make image" >&2; exit 1; }

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT INT TERM
root=$staging/$name

mkdir -p "$root/bin" "$root/libexec" "$root/share/shtar/backends" "$root/share/shtar/lib"

cat > "$root/bin/shtar" <<'WRAPPER'
#!/bin/sh
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
exec "$here/../libexec/shtar-core" --end-runtime-options "$@"
WRAPPER
chmod 755 "$root/bin/shtar"

install -m 755 "$core" "$root/libexec/shtar-core"
cp backends/*.lisp backends/pipe.sh "$root/share/shtar/backends/"
cp lib/*.lisp "$root/share/shtar/lib/"
cp README.org CHANGELOG.md LICENSE "$root/"

mkdir -p dist
tar -czf "dist/$name.tar.gz" -C "$staging" "$name"
echo "dist/$name.tar.gz"
