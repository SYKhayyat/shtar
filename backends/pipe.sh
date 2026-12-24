#!/bin/sh
# A complete backend: one command, four action words, no other machinery.
# It keeps a marker file per name, which is the least interesting thing a
# backend can do -- and enough to show the whole contract.
set -u
action=${1:-}
[ $# -gt 0 ] && shift
dir="${SHTAR_DIR:-$HOME/.config/shtar}/pipe"
name=${1:-}

# A name is one path component the line protocol can list back unchanged.
newline='
'
tab=$(printf '\t')
cr=$(printf '\r')
bad=
case $name in
    '') bad="missing name" ;;
    .|..|*/*|*\\*|*:*) bad="invalid name '$name'" ;;
esac
case $name in
    "$newline"*|*"$newline"|"$tab"*|*"$tab"|"$cr"*|*"$cr"|' '*|*' ') bad="invalid name '$name'" ;;
esac

case "$action" in
  check|apply|revert)
    if [ -n "$bad" ]; then
        printf 'pipe: %s\n' "$bad" >&2
        exit 64
    fi
    case "$action" in
      check)  test -f "$dir/$name" ;;
      apply)  mkdir -p "$dir" && : > "$dir/$name" ;;
      revert) rm -f "$dir/$name" ;;
    esac ;;
  list)   if [ -d "$dir" ]; then ls -A "$dir"; fi ;;
  *)      echo "pipe: unknown action '$action'" >&2; exit 64 ;;
esac
