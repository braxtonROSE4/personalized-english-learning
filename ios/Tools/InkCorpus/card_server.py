"""Publish individual signed pictures and serve the private collection behind HTTPS."""

import argparse
import hmac
import json
import os
import re
import struct
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from shelf import HOME, key, sha

MAX_RESPONSE = 3_020_000


def publish(choices, images, destination, signer):
    # The server only needs the resulting files. Keep the manifest and key on the Mac.
    destination.mkdir(mode=0o700, parents=True, exist_ok=True)
    seen = set()
    for choice in choices:
        digest = choice["digest"]
        fp = choice["fingerprint"]
        cue = choice["cardCue"].strip()
        if (
            not re.fullmatch("[a-f0-9]{24}", fp)
            or not re.fullmatch("[a-f0-9]{64}", digest)
            or fp in seen
            or not 1 <= len(cue) <= 400
            or not choice["word"]
            or (choice.get("illustration") and choice["line"]["series"] not in ("Formula 1", "English Practice"))
        ):
            raise ValueError("Invalid or duplicate editorial selection")
        seen.add(fp)
        image = (images / digest).read_bytes()
        if not 0 < len(image) <= 3_000_000 or sha(image) != digest:
            raise ValueError("Approved image missing or changed")
        row = dict(choice, start=0, size=len(image), cardCue=cue)
        index = json.dumps([row], separators=(",", ":")).encode()
        payload = struct.pack(">I", len(index)) + index + image
        if len(payload) + 68 > MAX_RESPONSE:
            raise ValueError("Card too large")
        with tempfile.NamedTemporaryFile(dir=destination, delete=False) as out:
            out.write(b"INK2" + signer.sign(bytes.fromhex(sha(payload))) + payload)
        os.replace(out.name, destination / fp)
    if not seen:
        raise ValueError("No reviewed cards")
    return len(seen)


def handler(directory, token):
    if not re.fullmatch(r"[A-Za-z0-9_-]{32,128}", token):
        raise ValueError("Provide a private access token")

    class Cards(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # Do not log study history or credentials.

        def do_GET(self):
            auth = self.headers.get("Authorization", "").encode("latin1")
            if not hmac.compare_digest(auth, ("Bearer " + token).encode()):
                self.send_error(401)
                return
            match = re.fullmatch(r"/cards/([a-f0-9]{24})", self.path)
            if not match:
                self.send_error(404)
                return
            try:
                with (directory / match[1]).open("rb") as f:
                    data = f.read(MAX_RESPONSE + 1)
            except FileNotFoundError:
                self.send_error(404)
                return
            if not 72 < len(data) <= MAX_RESPONSE:
                self.send_error(500)
                return
            self.send_response(200)
            self.send_header("Cache-Control", "private, no-store")
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    return Cards


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest="action", required=True)
    build = subs.add_parser("publish")
    build.add_argument("manifest", type=Path)
    build.add_argument("images", type=Path)
    build.add_argument("directory", type=Path)
    serve = subs.add_parser("serve")
    serve.add_argument("directory", type=Path)
    serve.add_argument("token_file", type=Path)
    serve.add_argument("--port", type=int, default=8784)
    args = parser.parse_args()
    if args.action == "publish":
        if not (HOME / "personal.key").is_file():
            parser.error("Use the Mac that signed this library.")
        print(publish(json.loads(args.manifest.read_text()), args.images, args.directory, key(HOME)))
    else:
        with ThreadingHTTPServer(
            ("127.0.0.1", args.port),
            handler(args.directory, args.token_file.read_text().strip()),
        ) as server:
            server.serve_forever()
