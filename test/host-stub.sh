#!/bin/sh
# host-stub.sh -- refuses to be a host package manager or root command.
#
# test/hermetic.sh symlinks this into a throwaway bin/ at the front of PATH,
# under the name of every program the shipped backends use to list, install or
# remove. A test reaching one records the call and fails the suite; the real
# manager is never run.
set -u
printf '%s %s\n' "${0##*/}" "$*" >> "${SHTAR_HOST_STUB_LOG:?}"
printf 'shtar test: refusing to run the host command %s\n' "${0##*/}" >&2
exit 1
