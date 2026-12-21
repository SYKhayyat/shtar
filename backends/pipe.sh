#!/bin/sh
# A complete backend: one command, four action words, no other machinery.
# It keeps a marker file per name, which is the least interesting thing a
# backend can do -- and enough to show the whole contract.
set -u
action=${1:-}
[ $# -gt 0 ] && shift
dir="${SHTAR_DIR:-$HOME/.config/shtar}/pipe"
case "$action" in
  check)  test -f "$dir/$1" ;;
  apply)  mkdir -p "$dir" && : > "$dir/$1" ;;
  revert) rm -f "$dir/$1" ;;
  list)   if [ -d "$dir" ]; then ls "$dir"; fi ;;
  *)      echo "pipe: unknown action '$action'" >&2; exit 64 ;;
esac
