#!/usr/bin/env bash
set -euo pipefail

name="${EARLYOOM_NAME:-unknown}"
pid="${EARLYOOM_PID:-?}"
rss="${EARLYOOM_VM_RSS_MB:-?}"
cmd="${EARLYOOM_CMDLINE:-}"
cmd="${cmd:0:120}"

export XDG_RUNTIME_DIR=/run/user/1000
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus

/usr/bin/notify-send -u critical -t 10000 \
    "earlyoom: proses dihentikan" \
    "$name (PID $pid, RSS ${rss}MB)\n$cmd"
