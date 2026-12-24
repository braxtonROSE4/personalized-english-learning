"""Build an on-device subset of an already approved private scene library."""

import argparse
import json
import os
import struct
import tempfile
from collections import Counter
from pathlib import Path

from shelf import HOME, key, sha


def subset(source: Path, words: set[str], output: Path, limit: int = 3):
    if source.resolve() == output.resolve() or limit <= 0 or not words:
        raise ValueError(
            "Choose a separate output, a positive limit and a nonempty word list."
        )
    if not (HOME / "personal.key").is_file():
        raise FileNotFoundError("Use the computer that signed the approved library.")
    signer = key(HOME)
    with source.open("rb") as f:
        if f.read(4) != b"INK2":
            raise ValueError("Invalid library")
        signature = f.read(64)
        signer.public_key().verify(signature, bytes.fromhex(sha(f.read())))
        f.seek(68)
        rows = json.loads(f.read(int.from_bytes(f.read(4), "big")))
        base = f.tell()
        keep, buf, used, seen = [], bytearray(), {}, Counter()
        for row in sorted(rows, key=lambda r: "review" not in r):
            word, digest = row["word"], row["digest"]
            if word not in words or seen[word] >= limit:
                continue
            if digest not in used:
                f.seek(base + row["start"])
                image = f.read(row["size"])
                if len(image) != row["size"] or sha(image) != digest:
                    raise ValueError("Corrupt image")
                used[digest] = len(buf)
                buf += image
            keep.append(dict(row, start=used[digest]))
            seen[word] += 1
    if not keep:
        raise ValueError("No matches, keeping the previous cache")
    header = json.dumps(keep, separators=(",", ":")).encode()
    payload = struct.pack(">I", len(header)) + header + buf
    signed = b"INK2" + signer.sign(bytes.fromhex(sha(payload))) + payload
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        temp.write(signed)
    os.replace(temp.name, output)
    return {
        "matches": len(keep),
        "images": len(used),
        "words": len(seen),
        "bytes": len(signed),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("words", type=Path, help="JSON array of target words")
    parser.add_argument("output", type=Path)
    parser.add_argument("--limit", type=int, default=3)
    args = parser.parse_args()
    words = json.loads(args.words.read_text())
    if not isinstance(words, list) or not all(isinstance(w, str) for w in words):
        parser.error("Expected a JSON array of words")
    print(
        subset(args.source, {w.strip().lower() for w in words}, args.output, args.limit)
    )
