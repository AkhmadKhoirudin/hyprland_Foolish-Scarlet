#!/usr/bin/env bash
set -euo pipefail

choice=$(printf '%s\n' "Lock" "Sleep" "Reboot" "Shutdown" "Logout" \
    | wofi --dmenu --prompt "Power" --location top_right --xoffset -25 --yoffset 15 \
        --width 220 --height 220 --cache /dev/null | head -n 1)

[ -n "$choice" ] || exit 0

case "$choice" in
    Lock) loginctl lock-session ;;
    Sleep) systemctl suspend ;;
    Reboot) systemctl reboot ;;
    Shutdown) systemctl poweroff ;;
    Logout) hyprctl dispatch exit ;;
esac
