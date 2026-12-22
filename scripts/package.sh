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
LD_LIBRARY_PATH="$here/../libexec${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LD_LIBRARY_PATH
exec "$here/../libexec/shtar-core" --end-runtime-options "$@"
WRAPPER
chmod 755 "$root/bin/shtar"

install -m 755 "$core" "$root/libexec/shtar-core"
cp backends/*.lisp backends/pipe.sh "$root/share/shtar/backends/"
cp lib/*.lisp "$root/share/shtar/lib/"
cp README.org CHANGELOG.md LICENSE "$root/"

# Bundle the runtime libraries the build host linked outside the system, so the
# tarball runs on a machine that has neither Homebrew zstd nor the build host's
# libraries. macOS rewrites the load path to @loader_path; Linux bundles beside
# the executable and the wrapper adds libexec to LD_LIBRARY_PATH (patchelf on a
# saved SBCL image breaks the appended core).
if [ "$(uname -s)" = Darwin ]; then
    installed="$root/libexec/shtar-core"
    for lib in $(otool -L "$installed" | awk 'NR>1 {print $1}' |
                 grep -v -E '^/usr/lib/|^/System/|^@' || true); do
        base=$(basename "$lib")
        cp "$lib" "$root/libexec/$base"
        chmod 644 "$root/libexec/$base"
        install_name_tool -id "@loader_path/$base" "$root/libexec/$base"
        install_name_tool -change "$lib" "@loader_path/$base" "$installed"
        codesign --force --sign - "$root/libexec/$base" >/dev/null 2>&1 || true
    done
    codesign --force --sign - "$installed" >/dev/null 2>&1 || true
    if otool -L "$installed" | grep -qE ' /opt/homebrew/| /usr/local/'; then
        echo "package: $installed still names a Homebrew library" >&2
        exit 1
    fi
elif command -v ldd >/dev/null 2>&1; then
    installed="$root/libexec/shtar-core"
    for lib in $(ldd "$installed" 2>/dev/null | awk '/=> \// {print $3}' |
                 grep -v -E '/lib(c|m|dl|pthread|rt|resolv)[.-]|/ld-linux' || true); do
        cp "$lib" "$root/libexec/$(basename "$lib")"
    done
fi

mkdir -p dist
tar -czf "dist/$name.tar.gz" -C "$staging" "$name"
echo "dist/$name.tar.gz"
