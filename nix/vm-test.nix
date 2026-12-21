# The NixOS machine the VM leg boots. Real kernel, real systemd, real /bin/sh:
# the machines a stranger has, which no container image is.
#
# A oneshot unit runs the scenario and prints `VM: <marker>` lines into the
# shared /tmp/xchg (qemu-vm mounts $TMPDIR/xchg there when USE_TMPDIR=1), then
# powers the machine off. scripts/nixos-vm-test.sh reads those markers; the
# pass condition is the machine's answer, not the exit code of a wrapper.
{ config, pkgs, modulesPath, ... }:
let
  tools = with pkgs; [
    sbcl gnumake coreutils diffutils gawk dash busybox git curl sudo
    systemd gnutar findutils gnugrep gnused bash python3 which procps util-linux
  ];
  scenario = pkgs.writeShellScript "shtar-vm-scenario" ''
    exec > /tmp/xchg/run.log 2>&1
    set -u
    export PATH="${pkgs.lib.makeBinPath tools}"
    echo "VM: BOOTED"
    echo "VM: KERNEL $(uname -sr)"

    cp -r /tmp/xchg/src /root/src
    cd /root/src

    # 1. The systemd backend, for real: no container image has a systemd bus.
    # NixOS's /etc is a read-only view of the store (and /etc/systemd/system is
    # a symlink into it), while every other distro lets `systemctl enable` write
    # its symlink there. Copy the unit directory's contents (symlinks followed)
    # to a writable place and bind-mount it over /etc/systemd/system, so the
    # backend meets a normal writable systemd unit directory.
    mkdir -p /root/svc /root/cfg/backends /tmp/systemd-dir
    # -a keeps the .wants symlinks as symlinks; following them would turn
    # targets into stray regular files and break shutdown.
    cp -a /etc/static/systemd/system/. /tmp/systemd-dir/
    mount --bind /tmp/systemd-dir /etc/systemd/system
    cp backends/*.lisp backends/pipe.sh /root/cfg/backends/
    cat > /root/svc/shtar-test.service <<EOF
    [Unit]
    Description=shtar vm test

    [Service]
    Type=simple
    ExecStart=${pkgs.coreutils}/bin/sleep 300

    [Install]
    WantedBy=multi-user.target
    EOF
    install -m 0644 /root/svc/shtar-test.service /run/systemd/system/shtar-test.service
    systemctl daemon-reload
    printf '%s\n' '(service "shtar-test.service")' > /root/cfg/config.lisp
    # The image answers the verbs; building it here keeps this leg independent
    # of the gates run below.
    make -s image >/dev/null 2>&1
    HOME=/root ./shtar-core --end-runtime-options sync --dir /root/cfg
    echo "VM: SERVICE_APPLY_RC=$?"
    if systemctl is-active --quiet shtar-test.service; then echo "VM: SERVICE_ACTIVE"; fi
    if HOME=/root ./shtar-core --end-runtime-options check --dir /root/cfg >/dev/null 2>&1; then
      echo "VM: SERVICE_CHECK_RC=0"
    else
      echo "VM: SERVICE_CHECK_RC=$?"
    fi
    : > /root/cfg/config.lisp
    HOME=/root ./shtar-core --end-runtime-options sync --dir /root/cfg
    echo "VM: SERVICE_REMOVE_RC=$?"
    if ! systemctl is-active --quiet shtar-test.service; then echo "VM: SERVICE_INACTIVE"; fi

    # 2. The whole gate suite on this machine.
    if make test > /tmp/xchg/make-test.log 2>&1; then
      echo "VM: MAKE_TEST_OK"
    else
      echo "VM: MAKE_TEST_FAILED"
    fi

    # 3. The release tarball and install.sh, on the machine.
    sh scripts/package.sh linux x86_64 >/dev/null
    ( cd dist && sha256sum shtar-linux-x86_64.tar.gz > SHA256SUMS )
    SHTAR_URL=file://$PWD/dist/shtar-linux-x86_64.tar.gz \
      sh install.sh --prefix /root/prefix >/tmp/xchg/install.log 2>&1
    echo "VM: INSTALL_RC=$?"
    /root/prefix/bin/shtar --version
    rm -rf /root/home /root/initcfg
    mkdir -p /root/home
    HOME=/root/home /root/prefix/bin/shtar init /root/initcfg
    HOME=/root/home /root/prefix/bin/shtar sync --dir /root/initcfg >/dev/null
    if HOME=/root/home /root/prefix/bin/shtar check --dir /root/initcfg >/dev/null; then
      echo "VM: INIT_LIFECYCLE_OK"
    fi
    HOME=/root/home /root/prefix/bin/shtar emit sh --dir /root/initcfg > /tmp/xchg/run.sh
    sh -n /tmp/xchg/run.sh && echo "VM: EMIT_VALID"

    echo "VM: DONE"
    sync
    # --force: a throwaway machine whose scenario is done; a unit that refuses
    # to stop must not hold the runner's VM until the timeout.
    systemctl poweroff --force
  '';
in
{
  imports = [ "${modulesPath}/virtualisation/qemu-vm.nix" ];
  boot.loader.grub.enable = false;
  system.stateVersion = "26.05";
  networking.hostName = "shtar-vm";
  virtualisation = {
    memorySize = 4096;
    cores = 4;
    graphics = false;
    diskSize = 8192;
    writableStore = true;
  };
  documentation.enable = false;
  services.openssh.enable = false;
  # The service backend runs `sudo systemctl ...`; in this machine root has to
  # be able to say sudo too, or the test measures sudoers and not shtar.
  security.sudo = {
    enable = true;
    wheelNeedsPassword = false;
    extraRules = [{
      users = [ "root" ];
      commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }];
  };
  environment.systemPackages = tools;
  systemd.services.shtar-vm = {
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" ];
    restartIfChanged = false;
    path = tools;
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; StandardOutput = "journal+console"; };
    script = "${scenario}";
  };
}
