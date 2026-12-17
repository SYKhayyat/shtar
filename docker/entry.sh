#!/bin/sh
# In the container, `demo' is the tour and every other word is a shtar verb.
set -eu
if [ "$#" -eq 0 ]; then set -- demo; fi
if [ "$1" = demo ]; then exec /usr/local/bin/demo; fi
exec shtar "$@"
