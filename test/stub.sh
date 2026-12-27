#!/bin/sh
# stub.sh -- a manager this machine does not have, so the *shipped* backends can
# be driven end to end without installing anything.
#
# It is symlinked into a throwaway bin/ under the name of every program the
# shipped backends call (dpkg, apt-get, brew, pacman, npm, pipx, flatpak, cargo,
# gsettings, systemctl, git, sudo). Each name answers the way its real program
# answers, into $HOME/.stub/<program>/, which is machine state a test can read:
#
#   * one file per installed thing (so a check can be satisfied and a removal
#     can be observed),
#   * $HOME/.stub/log, one line per invocation -- work counted, never seconds.
#
# STUB_FAIL names programs that shall say no (space separated), so the fence
# about a failing backend command does not need a broken manager.
set -u
program=${0##*/}
state=${HOME:?HOME is not set}/.stub

# One database per manager, not per program: `dpkg -s' and `apt-get install' are
# two programs of one manager, and what one installs the other must find.
case $program in
    dpkg|dpkg-query|apt-get) family=apt ;;
    systemctl|service) family=system ;;
    sudo|git) family=$program ;;
    *) family=$program ;;
esac
db=$state/$family
mkdir -p "$db" || exit 1
printf '%s %s\n' "$program" "$*" >> "$state/log"

for failing in ${STUB_FAIL:-}; do
    [ "$failing" = "$program" ] && { echo "$program: no" >&2; exit 1; }
done

# An item name as a file name: a package and an org.example.App both fit.
key() { printf '%s' "$1" | tr '/' '_'; }

installed() { [ -f "$db/$(key "$1")" ]; }
enabled() { [ -f "$db/$(key "$1").enabled" ]; }
put() { mkdir -p "$db" && printf '1.0\n' > "$db/$(key "$1")"; }
enable_unit() { put "$1"; mkdir -p "$db" && printf '1.0\n' > "$db/$(key "$1").enabled"; }
version() { cat "$db/$(key "$1")" 2>/dev/null || echo 1.0; }
drop() { rm -f "$db/$(key "$1")"; }
all() { ls "$db" 2>/dev/null || :; }

# Skip the action's own flags, leaving the names.
names() {
    for word in "$@"; do
        case $word in -*) ;; *) printf '%s\n' "$word" ;; esac
    done
}

case $program in

sudo) exec "$@" ;;

dpkg)
    # dpkg -s NAME
    name=$(names "$@" | head -1)
    installed "$name" ;;

dpkg-query)
    # dpkg-query -W -f '${Version}' NAME   |   dpkg-query -f '${Package}' -W
    set -f                        # a bare * in 'listed' means every package
    format=""
    listed=""
    while [ $# -gt 0 ]; do
        case $1 in
            -f) format=${2:-}; shift 2 || shift ;;
            -*) shift ;;
            *) listed="$listed $1"; shift ;;
        esac
    done
    [ -n "$listed" ] || listed='*'
    status=0
    for wanted in $listed; do
        if [ "$wanted" = '*' ]; then names=$(all); else names=$wanted; fi
        for name in $names; do
            if installed "$name"; then
                case $format in
                    *Version*) version "$name" ;;
                    *Provides*) printf 'installed %s \n' "$name" ;;
                    *Status-Status*binary:Package*) printf 'installed %s\n' "$name" ;;
                    *Status-Status*) printf 'installed\n' ;;
                    *) echo "$name" ;;
                esac
            else
                status=1
            fi
        done
    done
    exit $status ;;

apt-get)
    # apt-get install -y NAME   |   apt-get remove -y NAME
    action=$1
    shift
    for name in $(names "$@"); do
        case $action in
            install) put "$name" ;;
            remove) drop "$name" ;;
        esac
    done ;;

brew)
    # brew list --versions NAME | brew leaves | brew install NAME | brew uninstall NAME
    verb=$1
    shift
    case $verb in
        list)
            listed=$(names "$@")
            [ -n "$listed" ] || listed=$(all)
            status=0
            for name in $listed; do
                if installed "$name"; then echo "$name $(version "$name")"; else status=1; fi
            done
            exit $status ;;
        leaves) all ;;
        install) for name in $(names "$@"); do put "$name"; done ;;
        uninstall) for name in $(names "$@"); do drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

pacman)
    # pacman -Qi NAME | -Q | -Qqe | -S --needed --noconfirm NAME | -Rns NAME
    verb=$1
    shift
    case $verb in
        -Qi) installed "$(names "$@" | head -1)" ;;
        -Q)
            listed=$(names "$@")
            [ -n "$listed" ] || listed=$(all)
            status=0
            for name in $listed; do
                if installed "$name"; then echo "$name $(version "$name")"; else status=1; fi
            done
            exit $status ;;
        -Qqe) all ;;
        -S) for name in $(names "$@"); do put "$name"; done ;;
        -Rns|-R) for name in $(names "$@"); do drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

npm)
    # npm ls -g --depth=0 NAME | npm install -g NAME | npm ls -g --depth=0 --parseable
    verb=$1
    shift
    case $verb in
        ls)
            case $* in
                *--parseable*) echo /usr/lib/node_modules
                               for name in $(all); do echo "/usr/lib/node_modules/$name"; done ;;
                *--json*) if installed "$(names "$@" | head -1)";
                          then printf '{"version": "%s"}\n' "$(version "$(names "$@" | head -1)")"
                          else exit 1; fi ;;
                *) installed "$(names "$@" | head -1)" ;;
            esac ;;
        install) for name in $(names "$@"); do put "$name"; done ;;
        uninstall) for name in $(names "$@"); do drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

pipx)
    # pipx list --short | pipx install NAME | pipx uninstall NAME
    verb=$1
    shift
    case $verb in
        list) for name in $(all); do echo "$name 1.0"; done ;;
        install) for name in $(names "$@"); do put "$name"; done ;;
        uninstall) for name in $(names "$@"); do drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

flatpak)
    # flatpak info NAME | install -y --noninteractive flathub NAME | list --app ...
    verb=$1
    shift
    case $verb in
        info) installed "$(names "$@" | head -1)" ;;
        install) put "$(names "$@" | tail -1)" ;;      # flatpak install REMOTE REF
        uninstall) for name in $(names "$@"); do drop "$name"; done ;;
        list) all ;;
        *) exit 1 ;;
    esac ;;

cargo)
    # cargo install --locked NAME | cargo install --list | cargo uninstall NAME -- a binary in ~/.cargo/bin
    verb=$1
    shift
    case $verb in
        --version) echo 'cargo 1.0' ;;
        install)
            if [ "${1:-}" = '--list' ]; then
                for name in $(all); do printf '%s v1.0:\n    %s\n' "$name" "$name"; done
                exit 0
            fi
            for name in $(names "$@"); do
                     mkdir -p "$HOME/.cargo/bin"
                     put "$name"
                     printf '#!/bin/sh\nexit 0\n' > "$HOME/.cargo/bin/$(key "$name")"
                     chmod +x "$HOME/.cargo/bin/$(key "$name")"
                 done ;;
        uninstall) for name in $(names "$@"); do rm -f "$HOME/.cargo/bin/$(key "$name")"; drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

gsettings)
    # gsettings get SCHEMA KEY | set SCHEMA KEY VALUE | reset SCHEMA KEY
    verb=$1
    shift
    if [ "${1:-}" = "--" ]; then shift; fi
    case $verb in
        --version) echo 'gsettings 1.0' ;;
        get) [ -f "$db/$(key "$1 $2")" ] && cat "$db/$(key "$1 $2")" || exit 1 ;;
        set) printf '%s\n' "$3" > "$db/$(key "$1 $2")" ;;
        reset) drop "$1 $2" ;;
        *) exit 1 ;;
    esac ;;

systemctl)
    # systemctl is-active --quiet UNIT | is-enabled --quiet UNIT | enable --now UNIT | disable --now UNIT
    verb=$1
    shift
    case $verb in
        is-active) installed "$(names "$@" | head -1)" ;;
        is-enabled) enabled "$(names "$@" | head -1)" ;;
        enable) for name in $(names "$@"); do enable_unit "$name"; done ;;
        disable) for name in $(names "$@"); do drop "$name"; rm -f "$db/$(key "$name").enabled"; done ;;
        *) exit 1 ;;
    esac ;;

git)
    # git clone --depth 1 URL DEST
    verb=$1
    shift
    case $verb in
        --version) echo 'git version 2.0' ;;
        clone) url=$(names "$@" | grep '://' | head -1)
               dest=$(names "$@" | tail -1)
               mkdir -p "$dest/.git" && printf '%s\n' "$url" > "$dest/.git/config" ;;
        *) exit 1 ;;
    esac ;;

dnf)
    # dnf list --installed [NAME] | install -y NAME | remove -y NAME
    verb=$1
    shift
    case $verb in
        list)
            wanted=$(names "$@")
            if [ -n "$wanted" ]; then
                status=0
                for name in $wanted; do
                    installed "$name" || status=1
                done
                exit $status
            fi
            echo "Installed Packages"
            for name in $(all); do echo "$name.x86_64  1.0  @System"; done ;;
        install) for name in $(names "$@"); do put "$name"; done ;;
        remove|erase) for name in $(names "$@"); do drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

zypper)
    # zypper ... search --installed-only [--match-exact] NAME | install -y NAME | remove -y NAME
    verb=""
    target=""
    skip=0
    for word in "$@"; do
        if [ "$skip" = 1 ]; then skip=0; continue; fi
        case $word in
            -t|--type) skip=1 ;;
            -*) ;;
            search|install|in|remove|rm) verb=$word ;;
            *) [ -z "$target" ] && target=$word ;;
        esac
    done
    case $verb in
        search)
            if [ -n "$target" ]; then
                installed "$target" && echo "i | $target | $(version "$target") | x86_64 | @System"
            else
                for name in $(all); do
                    echo "i | $name | $name summary | package"
                done
            fi ;;
        install|in) put "$target" ;;
        remove|rm) drop "$target" ;;
        *) exit 1 ;;
    esac ;;

apk)
    # apk info [-e NAME] | add NAME | del NAME
    verb=$1
    shift
    case $verb in
        info)
            if [ "${1:-}" = "-e" ]; then
                shift
                installed "$(names "$@")"
            else
                all
            fi ;;
        add) for name in $(names "$@"); do put "$name"; done ;;
        del|remove) for name in $(names "$@"); do drop "$name"; done ;;
        *) exit 1 ;;
    esac ;;

*)  echo "stub: no idea how to be $program" >&2; exit 1 ;;
esac
