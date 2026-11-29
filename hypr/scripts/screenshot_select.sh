#!/usr/bin/env bash
geometry=$(slurp)
if [ -z "$geometry" ]; then
    exit 0
fi
grim -g "$geometry" - | python3 /home/neko/.config/hypr/scripts/screenshot_clipboard.py
