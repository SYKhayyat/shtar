#!/bin/sh
# The tour, in thirty seconds: check, sync, check, and the script it can emit.
#
#   docker run --rm ghcr.io/sykhayyat/shtar demo
#   make demo                            (from a checkout)
set -eu

shtar=${SHTAR:-shtar}
dir=${SHTAR_DEMO_DIR:-/opt/shtar/demo}

say() { printf '\n\033[1m$ %s\033[0m\n' "$*"; }

say "shtar check --dir demo"
"$shtar" check --dir "$dir" || true

say "shtar sync --dir demo"
"$shtar" sync --dir "$dir"

say "shtar check --dir demo"
"$shtar" check --dir "$dir"

say "shtar emit sh --dir demo"
"$shtar" emit sh --dir "$dir"
