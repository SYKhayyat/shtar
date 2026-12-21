#!/bin/sh
# Boot a NixOS machine and run shtar on it for real.
#
# A container borrows the host's kernel and has no init system; this is a real
# boot. The VM runs the systemd backend against a real unit (systemctl is not
# stubbed), the whole make test gate suite, and the release tarball through
# install.sh. scripts/nixos-vm-test.sh builds the VM, boots it with /dev/kvm,
# and judges the markers it wrote into /tmp/xchg/run.log.
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$root/target/nixos-vm
rm -rf "$work"
mkdir -p "$work/xchg"

if ! nix-instantiate --find-file nixpkgs >/dev/null 2>&1; then
    export NIX_PATH="nixpkgs=${SHTAR_NIXOS_NIXPKGS:-https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz}"
    echo "no nixpkgs on NIX_PATH; using $NIX_PATH"
fi

echo "-> staging the tree into $work/xchg/src"
mkdir -p "$work/xchg/src"
( cd "$root" && tar cf - --exclude=.git --exclude=.freebuff --exclude=shtar-core --exclude=target . ) |
    tar xf - -C "$work/xchg/src"

echo "-> building the VM"
nix-build '<nixpkgs/nixos>' -A vm -I "nixos-config=$root/nix/vm-test.nix" -o "$work/vm" \
    > "$work/build.log" 2>&1 || {
        echo "FAIL: the VM did not build; last of $work/build.log:"
        tail -n 30 "$work/build.log"
        exit 1
    }

echo "-> booting (console in $work/console.log)"
( cd "$work" && USE_TMPDIR=1 TMPDIR="$work" NIX_DISK_IMAGE="$work/disk.qcow2" \
    timeout 2700 "$work"/vm/bin/run-*-vm > "$work/console.log" 2>&1 ) || \
    echo "the VM exited non-zero; judging what it logged"

log=$work/xchg/run.log
[ -s "$log" ] || {
    echo "FAIL: the scenario wrote no log; the console said:"
    tail -n 60 "$work/console.log"
    exit 1
}
grep '^VM: ' "$log" || true

rc=0
for want in BOOTED SERVICE_APPLY_RC=0 SERVICE_ACTIVE SERVICE_CHECK_RC=0 \
            SERVICE_REMOVE_RC=0 SERVICE_INACTIVE MAKE_TEST_OK \
            INSTALL_RC=0 INIT_LIFECYCLE_OK EMIT_VALID DONE; do
    if ! grep -qx "VM: $want" "$log"; then
        echo "FAIL: missing 'VM: $want'"
        rc=1
    fi
done
if [ "$rc" = 0 ]; then
    echo "PASS: shtar ran on a real NixOS machine"
else
    echo "---- $log"
    cat "$log"
    if [ -s "$work/xchg/make-test.log" ]; then
        echo "---- failing lines of make test"
        grep -a -n '^FAIL' "$work/xchg/make-test.log" | head -20 || true
        tail -n 15 "$work/xchg/make-test.log"
    fi
    echo "---- last of $work/console.log"
    tail -n 60 "$work/console.log"
fi
exit "$rc"
