#!/bin/sh
# backends.sh -- the shipped backends against a stub machine.
#
# Every case points --backend-dir at a directory holding only the backend under
# test and puts fake managers ahead of the hermetic host stubs. Nothing on the
# machine outside the throwaway directory is read or changed.
set -u

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d)
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

# The host's package managers are off limits, whatever flags a test passes.
. "$root/test/hermetic.sh"

case $(uname -s 2>/dev/null) in
    (MINGW*|MSYS*|CYGWIN*) win_tmp=$(cygpath -m "$tmp" 2>/dev/null || printf '%s' "$tmp") ;;
    (*) win_tmp=$tmp ;;
esac

mkdir -p "$tmp/bin"
if [ -n "${SHTAR:-}" ]; then
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$SHTAR" > "$tmp/bin/shtar"
elif [ -x "$root/shtar-core" ]; then
    core=$root/shtar-core
    case $(uname -s 2>/dev/null) in
        (MINGW*|MSYS*|CYGWIN*) core=$(cygpath -m "$core" 2>/dev/null || printf '%s' "$core") ;;
    esac
    printf '#!/bin/sh\nexec "%s" --end-runtime-options "$@"\n' "$core" > "$tmp/bin/shtar"
else
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$root/shtar" > "$tmp/bin/shtar"
fi
chmod 755 "$tmp/bin/shtar"
shtar=$tmp/bin/shtar

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

unset XDG_CONFIG_HOME XDG_STATE_HOME
export XDG_CACHE_HOME=$win_tmp/cache

newcase() { # newcase NAME -> sets home, cfg, fakebin
    home=$win_tmp/home-$1
    cfg=$win_tmp/cfg-$1
    # PATH entries stay POSIX even on Windows: a C:/ path in PATH splits at
    # its colon there, and the fake manager would never be found.
    fakebin=$tmp/fakebin-$1
    mkdir -p "$home" "$cfg/backends" "$fakebin"
    export HOME=$home SHTAR_DIR=$cfg
    cat > "$fakebin/sudo" <<'SH'
#!/bin/sh
exec "$@"
SH
    chmod 755 "$fakebin/sudo"
}

shipped() { # shipped BACKEND...
    for file in "$@"; do
        case $file in
            (pipe) cp "$root/backends/pipe.lisp" "$root/backends/pipe.sh" "$cfg/backends/" ;;
            (*) cp "$root/backends/$file.lisp" "$cfg/backends/" ;;
        esac
    done
}

## dnf: an architecture-qualified listing still matches the bare declaration --
newcase dnf-arch
shipped dnf
cat > "$fakebin/dnf" <<'SH'
#!/bin/sh
case "${1:-}" in
    (list)
        printf 'Installed Packages\nbash.x86_64 5.1.8-9.el9 @System\n'
        exit 0 ;;
    (remove|erase)
        shift
        for word in "$@"; do
            case $word in
                (-*) ;;
                (*) printf '%s\n' "$word" >> "$HOME/removed.log" ;;
            esac
        done
        exit 0 ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/dnf"
printf '(dnf "bash")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ ! -e "$home/removed.log" ]; then
    ok "dnf: an .arch listing does not prune the bare package the file declares"
else
    bad "dnf: an .arch listing does not prune the bare package the file declares (exit $code)"
    printf '%s\n' "$out" | head -6
    [ -e "$home/removed.log" ] && sed -n '1,3p' "$home/removed.log"
fi

## dnf: informational lines before the header are not package names -------
newcase dnf-info
shipped dnf
cat > "$fakebin/dnf" <<'SH'
#!/bin/sh
case "${1:-}" in
    (list)
        printf '%s\n' 'Updating Subscription Management repositories.' \
            'Unable to read consumer identity' '' \
            'This system is not registered with an entitlement server.' \
            'Installed Packages' \
            'bash.x86_64 5.1.8-9.el9 @System'
        exit 0 ;;
    (remove|erase)
        shift
        for word in "$@"; do
            case $word in
                (-*) ;;
                (*) printf '%s\n' "$word" >> "$HOME/removed.log" ;;
            esac
        done
        exit 0 ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/dnf"
printf '(dnf "bash")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt dnf \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '(dnf "bash")' \
   && ! printf '%s' "$out" | grep -qE 'Unable|Installed'; then
    ok "dnf: informational lines before the header are not adopted as packages"
else
    bad "dnf: informational lines before the header are not adopted as packages (exit $code)"
    printf '%s\n' "$out" | head -6
fi
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ ! -e "$home/removed.log" ]; then
    ok "dnf: informational lines before the header are not pruned as packages"
else
    bad "dnf: informational lines before the header are not pruned as packages (exit $code)"
    printf '%s\n' "$out" | head -6
    [ -e "$home/removed.log" ] && sed -n '1,3p' "$home/removed.log"
fi

## dnf: a dot-architecture declaration protects the package it qualifies ---
newcase dnf-dot-arch
shipped dnf
native_rpm=$(uname -m)
case $native_rpm in
    (x86_64|amd64) native_rpm=x86_64 ;;
    (aarch64|arm64) native_rpm=aarch64 ;;
    (i?86) native_rpm=i686 ;;
    (armv7l|armv6l) native_rpm=armv7hl ;;
    (ppc64le) native_rpm=ppc64le ;;
    (riscv64) native_rpm=riscv64 ;;
    (s390x) native_rpm=s390x ;;
    (*) native_rpm=noarch ;;
esac
foreign_rpm=i686
[ "$native_rpm" = "$foreign_rpm" ] && foreign_rpm=aarch64
cat > "$fakebin/dnf" <<'SH'
#!/bin/sh
case "${1:-}" in
    (list)
        printf 'Installed Packages\nbash.x86_64 5.1.8-9.el9 @System\n'
        exit 0 ;;
    (remove|erase)
        shift
        for word in "$@"; do
            case $word in
                (-*) ;;
                (*) printf '%s\n' "$word" >> "$HOME/removed.log" ;;
            esac
        done
        exit 0 ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/dnf"
printf '(dnf "bash.%s")\n' "$native_rpm" > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ ! -e "$home/removed.log" ]; then
    ok "dnf: a dot-architecture declaration protects the package it qualifies"
else
    bad "dnf: a dot-architecture declaration protects the package it qualifies (exit $code)"
    printf '%s\n' "$out" | head -6
    [ -e "$home/removed.log" ] && sed -n '1,3p' "$home/removed.log"
fi
rm -f "$home/removed.log"
printf '(dnf "bash.%s")\n' "$foreign_rpm" > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && grep -qxF 'bash' "$home/removed.log" 2>/dev/null; then
    ok "dnf: a foreign dot-architecture declaration does not cover the package"
else
    bad "dnf: a foreign dot-architecture declaration does not cover the package (exit $code)"
    printf '%s\n' "$out" | head -6
fi

## piped :list templates: a failing manager is a failure, not an empty list ---
for pair in "apt:dpkg-query" "dnf:dnf" "npm:npm" "pipx:pipx" "zypper:zypper"; do
    backend=${pair%%:*}
    program=${pair#*:}
    newcase "listfail-$backend"
    shipped "$backend"
    printf '#!/bin/sh\nexit 1\n' > "$fakebin/$program"
    chmod 755 "$fakebin/$program"
    out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt "$backend" \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 2 ] && printf '%s' "$out" | grep -qF ':list failed (exit 1)'; then
        ok "$backend: a failing :list is reported, not treated as an empty answer"
    else
        bad "$backend: a failing :list is reported, not treated as an empty answer (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
done

## npm: a scoped package keeps its scope in :list ----------------------------
newcase npm-scope
shipped npm
cat > "$fakebin/npm" <<'SH'
#!/bin/sh
case "${1:-}" in
    (ls)
        case "$*" in
            (*--parseable*) printf '/usr/lib/node_modules\n/usr/lib/node_modules/@scope/pkg\n'; exit 0 ;;
            (*@scope/pkg*) exit 0 ;;
            (*) exit 1 ;;
        esac ;;
    (*) exit 1 ;;
esac
SH
chmod 755 "$fakebin/npm"
printf '(npm "@scope/pkg")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] npm'; then
    ok "npm: a scoped package listed as @scope/pkg is found by check"
else
    bad "npm: a scoped package listed as @scope/pkg is found by check (exit $code)"
    printf '%s\n' "$out" | head -4
fi
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt npm \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '(npm "@scope/pkg")'; then
    ok "npm: adopt keeps the scope of a scoped package"
else
    bad "npm: adopt keeps the scope of a scoped package (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## npm: a full listing printed with a non-zero exit is still data -----------
newcase npm-list-exit1
shipped npm
cat > "$fakebin/npm" <<'SH'
#!/bin/sh
case "${1:-}" in
    (ls)
        case "$*" in
            (*--parseable*) printf '/usr/lib/node_modules\n/usr/lib/node_modules/typescript\n'; exit 1 ;;
            (*) exit 1 ;;
        esac ;;
    (*) exit 1 ;;
esac
SH
chmod 755 "$fakebin/npm"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt npm \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '(npm "typescript")'; then
    ok "npm: a listing printed with a non-zero exit is still adopted"
else
    bad "npm: a listing printed with a non-zero exit is still adopted (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## npm: a nonzero exit with only the root line is a failed list ----------
newcase npm-root-exit1
shipped npm
cat > "$fakebin/npm" <<'SH'
#!/bin/sh
case "${1:-}" in
    (ls)
        printf '/usr/lib/node_modules\n'
        exit 1 ;;
    (*) exit 1 ;;
esac
SH
chmod 755 "$fakebin/npm"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt npm \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 2 ] && printf '%s' "$out" | grep -qF ':list failed (exit 1)'; then
    ok "npm: a nonzero exit with only the root line is a reported failure"
else
    bad "npm: a nonzero exit with only the root line is a reported failure (exit $code)"
    printf '%s\n' "$out" | head -4
fi

fakegit() { # a git that answers --version and nothing else
    printf '#!/bin/sh\ncase "${1:-}" in (--version) echo "git version 2.0" ;; (*) exit 1 ;; esac\n' > "$fakebin/git"
    chmod 755 "$fakebin/git"
}

## github: an ordinary directory is not a checkout ---------------------------
newcase github-check
shipped github
fakegit
mkdir -p "$home/project"
printf '(github "https://example.invalid/repo" "~/project")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && printf '%s' "$out" | grep -qF '[ -- ] github'; then
    ok "github: a directory without .git is reported missing, not checked out"
else
    bad "github: a directory without .git is reported missing, not checked out (exit $code)"
    printf '%s\n' "$out" | head -4
fi

newcase github-absent
shipped github
fakegit
mkdir -p "$home/Documents"
printf 'keep\n' > "$home/Documents/keep.txt"
printf '(absent (github "x" "~/Documents"))\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ -f "$home/Documents/keep.txt" ]; then
    ok "github: absent refuses to delete a directory that is not a checkout"
else
    bad "github: absent refuses to delete a directory that is not a checkout (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## github: a worktree or submodule has a .git file, not a directory ---------
newcase github-worktree
shipped github
fakegit
mkdir -p "$home/project"
printf 'gitdir: ../.git/worktrees/project\n' > "$home/project/.git"
printf '(github "https://example.invalid/repo" "~/project")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] github'; then
    ok "github: a worktree whose .git is a file is reported present"
else
    bad "github: a worktree whose .git is a file is reported present (exit $code)"
    printf '%s\n' "$out" | head -4
fi
printf '(absent (github "x" "~/project"))\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ ! -d "$home/project" ]; then
    ok "github: absent removes a worktree checkout, whose .git is a file"
else
    bad "github: absent removes a worktree checkout, whose .git is a file (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## pipe: a name cannot leave the pipe directory ------------------------------
newcase pipe-escape-apply
shipped pipe
printf 'keep\n' > "$cfg/sentinel"
printf '(pipe "../sentinel")\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && [ -f "$cfg/sentinel" ] && grep -q keep "$cfg/sentinel" \
   && printf '%s' "$out" | grep -qF '[FAIL] pipe'; then
    ok "pipe: a ../ name is refused and touches nothing outside its directory"
else
    bad "pipe: a ../ name is refused and touches nothing outside its directory (exit $code)"
    printf '%s\n' "$out" | head -4
fi

newcase pipe-escape-revert
shipped pipe
mkdir -p "$cfg/pipe"
printf 'keep\n' > "$cfg/sentinel"
printf '(absent (pipe "../sentinel"))\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ -f "$cfg/sentinel" ] && grep -q keep "$cfg/sentinel"; then
    ok "pipe: an absent ../ name does not delete the file outside its directory"
else
    bad "pipe: an absent ../ name does not delete the file outside its directory (exit $code)"
    printf '%s\n' "$out" | head -4
fi

# A backslash is a path separator too where the backends run under Git Bash,
# so a name carrying one is refused instead of reaching outside the directory.
newcase pipe-backslash-apply
shipped pipe
printf 'keep\n' > "$cfg/sentinel"
printf '(pipe "..\\\\sentinel")\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && [ -f "$cfg/sentinel" ] && grep -q keep "$cfg/sentinel" \
   && printf '%s' "$out" | grep -qF '[FAIL] pipe'; then
    ok "pipe: a backslash name is refused and touches nothing outside its directory"
else
    bad "pipe: a backslash name is refused and touches nothing outside its directory (exit $code)"
    printf '%s\n' "$out" | head -4
fi

newcase pipe-backslash-revert
shipped pipe
mkdir -p "$cfg/pipe"
printf 'keep\n' > "$cfg/sentinel"
printf '(absent (pipe "..\\\\sentinel"))\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ -f "$cfg/sentinel" ] && grep -q keep "$cfg/sentinel"; then
    ok "pipe: an absent backslash name does not delete the file outside its directory"
else
    bad "pipe: an absent backslash name does not delete the file outside its directory (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## pipe: list is a faithful enumeration --------------------------------------
newcase pipe-dotfile
shipped pipe
mkdir -p "$cfg/pipe"
: > "$cfg/pipe/.hidden"
out=$(cd "$home" && "$shtar" adopt pipe --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '(pipe ".hidden")'; then
    ok "pipe: list includes dotfiles so adopt can see them"
else
    bad "pipe: list includes dotfiles so adopt can see them (exit $code)"
    printf '%s\n' "$out" | head -4
fi

newcase pipe-edge-space
shipped pipe
printf '(pipe " lead")\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && [ ! -e "$cfg/pipe/ lead" ] \
   && printf '%s' "$out" | grep -qF '[FAIL] pipe'; then
    ok "pipe: a name the line protocol cannot list back is refused"
else
    bad "pipe: a name the line protocol cannot list back is refused (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## pipe: a missing name is refused cleanly -----------------------------------
newcase pipe-noname
shipped pipe
printf '(pipe)\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && printf '%s' "$out" | grep -qF 'pipe: missing name'; then
    ok "pipe: a statement with no name fails with a clear refusal"
else
    bad "pipe: a statement with no name fails with a clear refusal (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## templates: an operand beginning with - is still an operand ----------------
newcase dir-option
shipped dir
printf '(dir "--help")\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ -d "$home/--help" ]; then
    ok "dir: an option-looking name is created as the directory it names"
    out=$(cd "$home" && "$shtar" check --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] dir'; then
        ok "dir: the check that follows agrees"
    else
        bad "dir: the check that follows agrees (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
else
    bad "dir: an option-looking name is created as the directory it names (exit $code)"
    printf '%s\n' "$out" | head -4
fi

newcase file-option
shipped file
printf 'content\n' > "$home/src"
printf '(file "src" "--dest")\n' > "$cfg/config.lisp"
out=$(cd "$home" && "$shtar" sync --no-record --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ -f "$home/--dest" ] && grep -q content "$home/--dest"; then
    ok "file: an option-looking destination is created as the file it names"
else
    bad "file: an option-looking destination is created as the file it names (exit $code)"
    printf '%s\n' "$out" | head -4
fi

# A PATH with no managers on it. shtar starts `sh` through PATH on Windows, so
# the shell's own directory has to stay there.
bare_path() {
    case $(uname -s) in
        MINGW* | MSYS* | CYGWIN*) printf '%s:%s' "$1" "$(dirname "$(command -v sh)")" ;;
        *) printf '%s' "$1" ;;
    esac
}

## npm: a machine without npm prunes nothing and fails nothing --------------
newcase npm-absent-prune
shipped npm
printf '(npm "typescript")\n' > "$cfg/config.lisp"
mkdir -p "$home/empty"
if [ -x "$root/shtar-core" ]; then
    out=$(cd "$home" && PATH="$(bare_path "$home/empty")" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[skip] npm'; then
        ok "npm: a machine without npm skips the line and prunes it as silence"
    else
        bad "npm: a machine without npm skips the line and prunes it as silence (exit $code)"
        printf '%s\n' "$out" | head -5
    fi
else
    ok "npm: a machine without npm is silence (skipped: no saved image)"
fi

## cargo and github: a missing manager named only in the check is still a skip
newcase cargo-absent
shipped cargo
printf '(cargo "ripgrep")\n' > "$cfg/config.lisp"
mkdir -p "$home/empty"
if [ -x "$root/shtar-core" ]; then
    out=$(cd "$home" && PATH="$(bare_path "$home/empty")" "$shtar" sync --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF 'this machine has no cargo'; then
        ok "cargo: a machine without cargo skips the line, not fails it"
    else
        bad "cargo: a machine without cargo skips the line, not fails it (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
else
    ok "cargo: a machine without cargo skips the line (skipped: no saved image)"
fi

newcase github-absent-manager
shipped github
printf '(github "https://example.invalid/repo" "~/project")\n' > "$cfg/config.lisp"
mkdir -p "$home/empty"
if [ -x "$root/shtar-core" ]; then
    out=$(cd "$home" && PATH="$(bare_path "$home/empty")" "$shtar" sync --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF 'this machine has no git'; then
        ok "github: a machine without git skips the line, not fails it"
    else
        bad "github: a machine without git skips the line, not fails it (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
else
    ok "github: a machine without git skips the line (skipped: no saved image)"
fi

## github: the network command is bounded -----------------------------------
out=$(cd "$home" && "$shtar" describe github --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
if printf '%s' "$out" | grep -qF ':timeout 300'; then
    ok "github: the download backend names a :timeout"
else
    bad "github: the download backend names a :timeout"
    printf '%s\n' "$out" | head -4
fi

## apt: a virtual package is satisfied by an installed provider ------------
newcase apt-provides
shipped apt
cat > "$fakebin/dpkg-query" <<'SH'
#!/bin/sh
case "$*" in
    *Provides*) printf 'installed libc6-dev libc-dev\ninstalled zlib1g:amd64 \ninstalled curl \n' ;;
    *binary:Package*) printf 'installed libc6-dev\ninstalled zlib1g:amd64\ninstalled curl\n' ;;
    *) exit 1 ;;
esac
SH
cat > "$fakebin/apt-get" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/apt-get.log"
SH
chmod 755 "$fakebin/dpkg-query" "$fakebin/apt-get"
printf '(apt "libc-dev")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] apt'; then
    ok "apt: a virtual name an installed package provides checks as satisfied"
else
    bad "apt: a virtual name an installed package provides checks as satisfied (exit $code)"
    printf '%s\n' "$out" | head -4
fi
printf '(apt "libc-dev")\n(apt "zlib1g")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '2 statements: 2 ok'; then
    ok "apt: the group check answers a provided name and a plain one"
else
    bad "apt: the group check answers a provided name and a plain one (exit $code)"
    printf '%s\n' "$out" | head -4
fi
rm -f "$home/apt-get.log"
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && ! grep -q 'libc6-dev' "$home/apt-get.log" \
   && ! grep -q 'zlib1g' "$home/apt-get.log" \
   && grep -q 'remove.*curl' "$home/apt-get.log"; then
    ok "apt: --prune keeps the provider of a declared virtual name"
else
    bad "apt: --prune keeps the provider of a declared virtual name (exit $code)"
    printf '%s\n' "$out" | head -6
    sed -n '1,3p' "$home/apt-get.log" 2>/dev/null
fi

## pipx: a tool name is matched as a fixed string, not a grep pattern ------
newcase pipx-regex
shipped pipx
cat > "$fakebin/pipx" <<'SH'
#!/bin/sh
case "${1:-}" in
    (list) printf 'foo-bar 1.0\n' ;;
    (install)
        shift
        for word in "$@"; do
            case $word in (--) ;; (*) printf '%s\n' "$word" >> "$HOME/installed.log" ;; esac
        done ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/pipx"
printf '(pipx "foo.bar")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && grep -qxF 'foo.bar' "$home/installed.log" 2>/dev/null; then
    ok "pipx: a dot in a tool name does not match a different installed tool"
else
    bad "pipx: a dot in a tool name does not match a different installed tool (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## apt: a declared architecture is compared, not stripped -----------------
newcase apt-arch
shipped apt
native_arch=$(uname -m)
case $native_arch in
    (x86_64|amd64) native_arch=amd64 ;;
    (aarch64|arm64) native_arch=arm64 ;;
    (i?86) native_arch=i386 ;;
    (armv7l|armv6l) native_arch=armhf ;;
    (ppc64le) native_arch=ppc64el ;;
    (riscv64) native_arch=riscv64 ;;
    (s390x) native_arch=s390x ;;
    (*) native_arch=unknown ;;
esac
foreign_arch=i386
[ "$native_arch" = "$foreign_arch" ] && foreign_arch=arm64
cat > "$fakebin/dpkg-query" <<'SH'
#!/bin/sh
case "$*" in
    (*Provides*) printf 'installed zlib1g:amd64 \ninstalled curl \n' ;;
    (*binary:Package*) printf 'installed zlib1g:amd64\ninstalled curl\n' ;;
    (*) exit 1 ;;
esac
SH
cat > "$fakebin/apt-get" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/apt-get.log"
SH
chmod 755 "$fakebin/dpkg-query" "$fakebin/apt-get"
printf '(apt "zlib1g:%s")\n' "$foreign_arch" > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && printf '%s' "$out" | grep -qF '[ -- ] apt'; then
    ok "apt: a foreign architecture is not satisfied by a native package"
else
    bad "apt: a foreign architecture is not satisfied by a native package (exit $code)"
    printf '%s\n' "$out" | head -4
fi
printf '(apt "curl:%s")\n' "$foreign_arch" > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && printf '%s' "$out" | grep -qF '[ -- ] apt'; then
    ok "apt: a bare installed package is not another architecture"
else
    bad "apt: a bare installed package is not another architecture (exit $code)"
    printf '%s\n' "$out" | head -4
fi
printf '(apt "curl:%s")\n' "$native_arch" > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] apt'; then
    ok "apt: a bare installed package satisfies the native architecture"
else
    bad "apt: a bare installed package satisfies the native architecture (exit $code)"
    printf '%s\n' "$out" | head -4
fi
printf '(apt "zlib1g:%s")\n' "$foreign_arch" > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && grep -qF "install -y -- zlib1g:$foreign_arch" "$home/apt-get.log" 2>/dev/null; then
    ok "apt: sync installs the foreign architecture check called missing"
else
    bad "apt: sync installs the foreign architecture check called missing (exit $code)"
    printf '%s\n' "$out" | head -4
fi
rm -f "$home/apt-get.log"
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && grep -qF 'remove -y -- zlib1g:amd64' "$home/apt-get.log" 2>/dev/null; then
    ok "apt: prune still removes the native package a foreign declaration does not cover"
else
    bad "apt: prune still removes the native package a foreign declaration does not cover (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## apt: a machine without dpkg skips the line and prunes it as silence -----
newcase apt-absent
shipped apt
printf '(apt "ripgrep")\n' > "$cfg/config.lisp"
mkdir -p "$home/empty"
if [ -x "$root/shtar-core" ]; then
    out=$(cd "$home" && PATH="$(bare_path "$home/empty")" "$shtar" sync --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[skip] apt'; then
        ok "apt: a machine without dpkg skips the line, not fails it"
    else
        bad "apt: a machine without dpkg skips the line, not fails it (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
    : > "$cfg/config.lisp"
    out=$(cd "$home" && PATH="$(bare_path "$home/empty")" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && ! printf '%s' "$out" | grep -qF '[FAIL] apt'; then
        ok "apt: --prune treats a machine without dpkg as silence"
    else
        bad "apt: --prune treats a machine without dpkg as silence (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
else
    ok "apt: a machine without dpkg skips the line (skipped: no saved image)"
    ok "apt: --prune treats it as silence (skipped: no saved image)"
fi

## cargo: a crate whose binary has another name converges ------------------
newcase cargo-cratename
shipped cargo
cat > "$fakebin/cargo" <<'SH'
#!/bin/sh
case "${1:-}" in
    (--version) echo 'cargo 1.0' ;;
    (install)
        if [ "${2:-}" = '--list' ]; then
            if [ -f "$HOME/.cargo/installed-ripgrep" ]; then
                printf 'ripgrep v14.1.0:\n    rg\n'
            fi
        else
            printf 'install %s\n' "$*" >> "$HOME/cargo.log"
            mkdir -p "$HOME/.cargo/bin"
            : > "$HOME/.cargo/installed-ripgrep"
            : > "$HOME/.cargo/bin/rg"
        fi ;;
    (*) exit 1 ;;
esac
SH
chmod 755 "$fakebin/cargo"
printf '(cargo "ripgrep")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ]; then
    out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
fi
n=$(wc -l < "$home/cargo.log" 2>/dev/null || echo 0)
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] cargo' && [ "$n" -eq 1 ]; then
    ok "cargo: a crate whose binary has another name converges after one install"
else
    bad "cargo: a crate whose binary has another name converges after one install (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## gsettings: a machine without gsettings skips the line -------------------
newcase gsettings-absent
shipped gsettings
cat > "$cfg/config.lisp" <<'LISP'
(gsettings "org.gnome.desktop.interface" "color-scheme" "'prefer-dark'")
LISP
mkdir -p "$home/empty"
if [ -x "$root/shtar-core" ]; then
    out=$(cd "$home" && PATH="$(bare_path "$home/empty")" "$shtar" sync --no-record \
          --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
    code=$?
    if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[skip] gsettings' \
       && printf '%s' "$out" | grep -qF 'this machine has no gsettings'; then
        ok "gsettings: a machine without gsettings skips the line, not fails it"
    else
        bad "gsettings: a machine without gsettings skips the line, not fails it (exit $code)"
        printf '%s\n' "$out" | head -4
    fi
else
    ok "gsettings: a machine without gsettings skips the line (skipped: no saved image)"
fi

## npm: a Windows path listing still matches the declared package -----------
newcase npm-windows
shipped npm
cat > "$fakebin/npm" <<'SH'
#!/bin/sh
case "${1:-}" in
    (ls)
        case "$*" in
            (*--parseable*) printf '%s\n' 'C:\Users\u\AppData\Roaming\npm\node_modules' 'C:\Users\u\AppData\Roaming\npm\node_modules\typescript' 'C:\Users\u\AppData\Roaming\npm\node_modules\@scope\pkg' ;;
            (*typescript*) exit 0 ;;
            (*@scope/pkg*) exit 0 ;;
            (*) exit 1 ;;
        esac ;;
    (*) exit 1 ;;
esac
SH
chmod 755 "$fakebin/npm"
printf '(npm "typescript")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] npm'; then
    ok "npm: a Windows path listing still matches the declared package"
else
    bad "npm: a Windows path listing still matches the declared package (exit $code)"
    printf '%s\n' "$out" | head -4
fi
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt npm \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '(npm "typescript")' \
   && printf '%s' "$out" | grep -qF '(npm "@scope/pkg")' \
   && ! printf '%s' "$out" | grep -qF 'node_modules'; then
    ok "npm: adopt strips the Windows node_modules prefix"
else
    bad "npm: adopt strips the Windows node_modules prefix (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## zypper: the summary column is not the package name ----------------------
newcase zypper-name
shipped zypper
cat > "$fakebin/zypper" <<'SH'
#!/bin/sh
case "$*" in
    (*--name*) printf 'S | Name | Summary | Type\n--+------+---------+------\n' ;;
    (*install*) printf '%s\n' "$*" >> "$HOME/zypper.log" ;;
    (*search*) printf 'S | Name | Summary | Type\n--+------+---------+------\n i | cmake | Cross-platform make | package\n' ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/zypper"
printf '(zypper "make")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && printf '%s' "$out" | grep -qF '[ -- ] zypper'; then
    ok "zypper: an unrelated summary naming the word is not the package"
else
    bad "zypper: an unrelated summary naming the word is not the package (exit $code)"
    printf '%s\n' "$out" | head -4
fi
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && grep -qF 'install -y -- make' "$home/zypper.log" 2>/dev/null; then
    ok "zypper: sync installs the package the exact name names"
else
    bad "zypper: sync installs the package the exact name names (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## zypper: a package installed by name is listed as i+ --------------------
newcase zypper-iplus
shipped zypper
cat > "$fakebin/zypper" <<'SH'
#!/bin/sh
printf 'S  | Name | Summary | Type\n---+------+---------+------\ni+ | jq | JSON processor | package\n'
SH
chmod 755 "$fakebin/zypper"
printf '(zypper "jq")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '[ ok ] zypper'; then
    ok "zypper: a package installed by name (i+) counts as installed"
else
    bad "zypper: a package installed by name (i+) counts as installed (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## zypper: an installed pattern cannot satisfy a package check ------------
newcase zypper-check-pattern
shipped zypper
cat > "$fakebin/zypper" <<'SH'
#!/bin/sh
case "$*" in
    (*search*)
        printf '%s\n' 'S | Name | Summary | Type' '--+------+---------+------' \
            'i | base | Minimal System | pattern' ;;
    (*install*)
        printf '%s\n' "$*" >> "$HOME/zypper.log" ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/zypper"
printf '(zypper "base")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" check --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 1 ] && printf '%s' "$out" | grep -qF '[ -- ] zypper'; then
    ok "zypper: an installed pattern does not satisfy a package check"
else
    bad "zypper: an installed pattern does not satisfy a package check (exit $code)"
    printf '%s\n' "$out" | head -4
fi
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" sync --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && grep -qF 'install -y -- base' "$home/zypper.log" 2>/dev/null; then
    ok "zypper: sync installs a package whose name is only an installed pattern"
else
    bad "zypper: sync installs a package whose name is only an installed pattern (exit $code)"
    printf '%s\n' "$out" | head -4
fi

## zypper: pattern and product rows are not packages -----------------------
newcase zypper-pattern
shipped zypper
cat > "$fakebin/zypper" <<'SH'
#!/bin/sh
case "$*" in
    (*search*)
        printf '%s\n' 'S | Name | Summary | Type' '--+------+---------+------' \
            'i | jq | JSON processor | package' \
            'i | base | Minimal System | pattern' \
            'i | openSUSE Leap 15.5 | openSUSE Leap | product' ;;
    (*remove*|*install*)
        printf '%s\n' "$*" >> "$HOME/zypper.log" ;;
    (*) exit 0 ;;
esac
SH
chmod 755 "$fakebin/zypper"
printf '(zypper "jq")\n' > "$cfg/config.lisp"
out=$(cd "$home" && PATH="$fakebin:$PATH" "$shtar" adopt zypper \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && printf '%s' "$out" | grep -qF '(zypper "jq")' \
   && ! printf '%s' "$out" | grep -qE 'base|openSUSE'; then
    ok "zypper: pattern and product rows are not adopted as packages"
else
    bad "zypper: pattern and product rows are not adopted as packages (exit $code)"
    printf '%s\n' "$out" | head -6
fi
out=$(cd "$home" && PATH="$fakebin:$PATH" SHTAR_GUARD=off "$shtar" sync --prune --no-record \
      --dir "$cfg" --backend-dir "$cfg/backends" 2>&1)
code=$?
if [ "$code" = 0 ] && [ ! -e "$home/zypper.log" ]; then
    ok "zypper: pattern and product rows are not pruned as packages"
else
    bad "zypper: pattern and product rows are not pruned as packages (exit $code)"
    printf '%s\n' "$out" | head -6
    [ -e "$home/zypper.log" ] && sed -n '1,3p' "$home/zypper.log"
fi

hermetic_check || FAIL=$((FAIL + 1))
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
