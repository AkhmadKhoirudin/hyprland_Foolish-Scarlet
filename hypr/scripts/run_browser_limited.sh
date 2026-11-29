#!/usr/bin/env bash
set -euo pipefail

case "${0##*/}" in
    firefox) set -- /usr/lib/firefox/firefox "$@" ;;
esac

exec /usr/bin/systemd-run --user --scope \
    --unit="browser-limited-$RANDOM" \
    -p CPUQuota=200% \
    -p CPUWeight=80 \
    -p MemoryHigh=3G \
    -p MemoryMax=4G \
    -- "$@"
