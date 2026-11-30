#!/usr/bin/env bash
# Bangun ulang setup.sh dari folder backup/ + setup.template.sh.
set -euo pipefail
cd "$(dirname "$0")"

payload="$(mktemp)"
trap 'rm -f "$payload"' EXIT

tar -czf - hypr waybar wofi kitty environment.d systemd system local-bin npm opencode docs | base64 -w 76 > "$payload"

python3 - "$payload" <<'PY'
import sys
from pathlib import Path

template = Path("setup.template.sh").read_text()
marker = "@@PAYLOAD@@"
if template.count(marker) != 1:
    raise SystemExit("penanda @@PAYLOAD@@ harus tepat satu kali")
payload = Path(sys.argv[1]).read_text().rstrip("\n")
Path("setup.sh").write_text(template.replace(marker, payload))
PY

chmod +x setup.sh
printf 'setup.sh dibuat: %s bytes\n' "$(stat -c %s setup.sh)"
