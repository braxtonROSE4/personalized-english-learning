#!/usr/bin/env python3
"""Create device tokens and write the SQL that registers their digests.

Tokens stay in ~/Library/Application Support/SikaiEnglish/example-library/devices.json,
readable only by this user. The database stores SHA-256 digests.

Usage: python3 -B provision.py [label[:daily cells] ...], then
  wrangler d1 execute english-example-library --remote --file=data/import-devices.sql -y
"""

import hashlib
import json
import os
import secrets
import sys
from pathlib import Path

HOME = Path.home() / "Library/Application Support/SikaiEnglish/example-library"
HERE = Path(__file__).resolve().parent


def main():
    HOME.mkdir(parents=True, exist_ok=True)
    path = HOME / "devices.json"
    devices = json.loads(path.read_text()) if path.exists() else {}
    limits = {}
    for arg in sys.argv[1:]:
        label, _, limit = arg.partition(":")
        devices.setdefault(label, secrets.token_hex(32))
        limits[label] = int(limit or 300)
    path.write_text(json.dumps(devices, indent=2) + "\n")
    os.chmod(path, 0o600)
    rows = ",\n".join(
        f"('{hashlib.sha256(token.encode()).hexdigest()}', '{label}', {limits.get(label, 300)}, datetime('now'))"
        for label, token in devices.items()
    )
    (HERE / "data/import-devices.sql").write_text(
        "INSERT INTO devices (digest, label, daily_cells, created_at) VALUES\n" + rows
        + "\nON CONFLICT (digest) DO UPDATE SET daily_cells = excluded.daily_cells, active = 1;\n"
    )
    print(len(devices), "devices")


if __name__ == "__main__":
    main()
