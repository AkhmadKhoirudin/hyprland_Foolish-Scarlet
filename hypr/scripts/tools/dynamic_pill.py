#!/usr/bin/env python3
import json
import subprocess
import time


def run(args):
    try:
        return subprocess.run(
            ["playerctl", *args],
            capture_output=True,
            text=True,
            timeout=2,
        ).stdout.strip()
    except (subprocess.SubprocessError, OSError):
        return ""


last = ""

while True:
    status = run(["status"])
    if status in ("Playing", "Paused"):
        artist = run(["metadata", "artist"])
        title = run(["metadata", "title"])
        label = " - ".join(part for part in (artist, title) if part) or "media"
        if len(label) > 32:
            label = label[:29] + "..."
        icon = "▶" if status == "Playing" else "⏸"
        data = {
            "class": "playing" if status == "Playing" else "paused",
            "text": f"{icon} {label}",
            "tooltip": f"{label}\n{status}",
        }
    else:
        data = {
            "class": "normal",
            "text": "❄",
            "tooltip": "media idle",
        }

    line = json.dumps(data, ensure_ascii=False)
    if line != last:
        print(line, flush=True)
        last = line
    time.sleep(1)
