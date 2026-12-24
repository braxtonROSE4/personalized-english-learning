"""Create a private one-device handoff. Keep both outputs outside the checkout."""

import argparse
import hashlib
import json
import os
import re
import secrets
import sys
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from shelf import HOME, key


def provision(endpoint, folder):
    if endpoint != "https://braxli-english-cards.pages.dev" and not re.fullmatch(r"https://[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev", endpoint):
        raise ValueError("Expected the private Pages origin or a workers.dev HTTPS origin")
    if not (HOME / "personal.key").is_file():
        raise FileNotFoundError("Missing publisher key")
    if folder.resolve().is_relative_to(Path(__file__).resolve().parents[4]):
        raise ValueError("Use a private provisioning directory outside the repository")
    folder.mkdir(mode=0o700, parents=True, exist_ok=False)
    token = secrets.token_hex(32)
    body = json.dumps(dict(endpoint=endpoint, token=token, nonce=str(uuid.uuid4()))).encode()
    with (folder / "CardAccess.dat").open("xb") as handoff:
        handoff.write(key(HOME).sign(body) + body)
    (folder / "worker.json").write_text(json.dumps(
        {"DEVICE_DIGEST": hashlib.sha256(token.encode()).hexdigest()}
    ))


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("endpoint")
    parser.add_argument("new_folder", type=Path)
    args = parser.parse_args()
    provision(args.endpoint, args.new_folder)
