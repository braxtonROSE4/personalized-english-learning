"""Build a private, signed candidate snapshot. Prior scoped reviews are optional."""

import argparse
import base64
import io
import json
import os
import re
import struct
from collections import Counter
from pathlib import Path

from corpus import HERE, HOME, Families, database, lookup, put, sha, shortlist, tokens
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from harvest import good, pair
from PIL import Image, ImageOps


def key(root):
    p = root / "personal.key"
    if not p.exists():
        with os.fdopen(
            os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "wb"
        ) as f:
            f.write(Ed25519PrivateKey.generate().private_bytes_raw())
    return Ed25519PrivateKey.from_private_bytes(p.read_bytes())


def setup(db):
    db.execute("""CREATE TABLE IF NOT EXISTS evidence(source INTEGER PRIMARY KEY REFERENCES source,
        line TEXT NOT NULL, proof TEXT NOT NULL, proof_hash TEXT NOT NULL, media TEXT NOT NULL)""")

    db.execute(
        "CREATE TABLE IF NOT EXISTS proof_file(digest TEXT PRIMARY KEY, data BLOB NOT NULL)"
    )
    db.execute(
        "CREATE TABLE IF NOT EXISTS frame_word(source INTEGER REFERENCES source, word TEXT, PRIMARY KEY(source,word))"
    )


def ingest(db):
    groups = Families(db)
    setup(db)
    counts = Counter()
    observed = {}
    saved = set()
    for name in ["youtube", "livestream"]:
        if not Path(name + ".log").is_file():
            continue
        for row in Path(name + ".log").read_text().splitlines():
            if row.startswith("frames/"):
                f, t = row.split()
                observed[f] = float(t)
    clip_index = {}
    if Path("checked.json").exists():
        from creator_moments import export

        export(Path("."))
    for name in [
        "still",
        "friends",
        "tubeShots",
        "liveShots",
        "race2",
        "creator",
        "series-bbt",
        "series-friends",
        "captures",
    ]:
        manifest = Path(name + ".json")
        if not manifest.exists():
            continue
        for r in json.loads(manifest.read_text()):
            l = r["line"]
            f = Path(r["file"])
            if not f.exists() or not good(l["quote"]):
                continue
            if "video" in r and abs(observed.get(str(f), -100) - l["ms"] / 1000) > 0.12:
                continue
            if f.resolve().parent not in [
                Path("source").resolve(),
                Path("frames").resolve(),
            ]:
                raise ValueError("media path")
            proof = Path("source") / sha(r["proof"])
            if not proof.exists():
                continue
            raw = f.read_bytes()
            data = proof.read_bytes()
            digest = sha(data)
            wordset = set()
            if name.startswith("series-"):
                from harvest import terms
                from series_context import cues, verify_pair

                if (
                    digest
                    != "00294cbd3c1c4c3842c470307b0397ef842b0ff6d292391542553c7673da4b33"
                ):
                    raise ValueError("subtitle revision")
                if not clip_index:
                    clip_index = dict(cues(data, terms()))
                verify_pair(name.split("-")[1], r, raw, clip_index)
            if name == "captures" and not Path("checked.json").exists():
                raise ValueError("missing checked capture manifest")
            if "video" in r or name == "captures" or l["series"] == "iShowSpeed":
                wordset = {r["word"]}
            elif name.startswith("series-"):
                if not l["track"].startswith("tvqa:"):
                    raise ValueError("missing episode reference")
                wordset.update(tokens(l["quote"]))
            elif l["series"] in ("The Simpsons", "Futurama"):
                for c in json.loads(data)["Subtitles"]:
                    if c["RepresentativeTimestamp"] == l["ms"]:
                        wordset.update(tokens(c["Content"]))
            uid = "ink:" + sha(json.dumps(l, sort_keys=True) + sha(raw))
            try:
                with db:
                    i = put(
                        db,
                        groups,
                        raw,
                        uid,
                        "Library/" + l["series"],
                        "private-evaluation",
                        l["url"],
                        l["quote"],
                    )
                    db.execute(
                        "INSERT OR IGNORE INTO evidence VALUES(?,?,?,?,?)",
                        (
                            i,
                            json.dumps(l),
                            r["proof"],
                            digest,
                            r.get("video", l["picture"] or l["track"]),
                        ),
                    )
                    if digest not in saved:
                        db.execute(
                            "INSERT OR IGNORE INTO proof_file VALUES(?,?)",
                            (digest, data),
                        )
                    for w in wordset.intersection(tokens(l["quote"])):
                        db.execute(
                            "INSERT OR IGNORE INTO frame_word VALUES(?,?)", (i, w)
                        )
                saved.add(digest)
                counts[l["series"]] += 1
            except (OSError, ValueError, Image.DecompressionBombError):
                counts["invalid"] += 1
    print("ingested", counts)


def library(db, word, context, topics):
    rows = lookup(db, word, -1)
    for row in rows:
        if row["dataset"].startswith("Library/"):
            ev = db.execute(
                "SELECT line FROM evidence WHERE source=?", (row["id"],)
            ).fetchone()
            if ev:
                yield row, json.loads(ev[0])
        if row["status"] == "recheck":
            ev = db.execute(
                "SELECT line FROM reviewed WHERE source=? and word=? and example=?",
                (row["id"], word, context),
            ).fetchone()
            if ev:
                yield row, json.loads(ev[0])
    memes = [
        r
        for r in rows
        if r["dataset"] in ["Dhruv-goyal/memes_with_captions", "QCRI/MemeLens"]
    ]
    for r in shortlist(memes, word, context, topics):
        if not good(r["caption"]):
            continue
        # A shard may carry many captions for one background. Require all caption
        # words in their original order before asking the independent pixel reader.
        a = " " + " ".join(tokens(r["caption"])) + " "
        b = (
            " "
            + " ".join(
                tokens(
                    re.sub(
                        r"imgf?l?i?p\.com", "", r["transcription"], flags=re.IGNORECASE
                    )
                )
            )
            + " "
        )
        if a not in b:
            continue
        file, index, _ = r["origin"].split(":", 2)
        path = db.execute("SELECT path FROM ingest WHERE digest=?", (file,)).fetchone()[
            0
        ]
        title = r["dataset"] + " · " + path + " · " + index
        yield (
            r,
            pair(
                "Memes",
                title,
                r["caption"],
                r["link"] + "#row-" + index,
                "",
                track="archive:" + r["sha"],
            )["line"],
        )


def check_evidence(db):
    for key, data in db.execute("SELECT digest,data FROM proof_file"):
        if sha(data) != key:
            raise ValueError("source file integrity")
    if db.execute(
        "SELECT 1 FROM evidence e LEFT JOIN proof_file f ON e.proof_hash=f.digest WHERE f.digest IS NULL LIMIT 1"
    ).fetchone():
        raise ValueError("missing source evidence")


def attach_reviews(index, audit):
    """An explicit local export of reviewed word/quote/asset combinations."""
    scope = [[v.strip().lower() for v in audit[k]] for k in ("interests", "shows")]
    profile = sha(
        json.dumps(
            [sorted(set(v)) for v in scope], separators=(",", ":"), ensure_ascii=False
        )
    )
    targets = {
        (
            r["fingerprint"],
            r["original"],
            r["digest"],
            r["line"]["quote"],
            r["line"]["url"],
            r["line"]["ms"],
        ): r
        for r in index
    }
    seen = set()
    for review in audit["reviews"]:
        fp = review["fingerprint"]
        r = targets.get(
            (
                fp,
                review["original"],
                review["digest"],
                review["quote"],
                review["url"],
                review["ms"],
            )
        )
        if not r or fp in seen or not 1 <= len(review["cue"]) <= 400:
            raise ValueError("duplicate, missing or changed review")
        seen.add(fp)
        r["review"] = {
            "profile": profile,
            "cue": review["cue"],
            "reviewedAt": review["reviewedAt"],
        }
    return len(seen)


def build(db, words, topics, dest, root=HOME, audit=None, priority=None):
    check_evidence(db)
    items = {
        m["title"].lower(): m
        for m in json.loads((HERE.parents[1] / "Generated/library.json").read_text())[
            "items"
        ]
        if m["id"].startswith("单词/")
    }
    deny = json.loads(
        (HERE.parents[1] / "Editorial/word-art-exclusions.json").read_text()
    )
    index = []
    blobs = bytearray()
    offsets = {}
    covered = Counter()
    complete = words is None
    if complete:
        words = [w for w in items if re.fullmatch("[a-z]{3,35}", w)]
        print(
            "Dictionary entries",
            len(items),
            "single-word lookups",
            len(words),
            flush=True,
        )
    # Fill the current lessons and pinned approvals first. Reserve space for
    # the remaining dictionary, spreading bytes across terms before extra options.
    priority = set(priority or ())
    if not priority.issubset(set(words)):
        raise ValueError("Unknown priority lesson")
    pinned = {r["fingerprint"]: r for r in (audit or {}).get("reviews", [])}

    def focus(w):
        m = items[w]
        ex = (m.get("example") or "").split("\n")[0]
        fp = sha(chr(31).join([m["title"], m["body"], ex, m.get("topic", "")]))[:24]
        return w in priority or fp in pinned

    if complete and priority:
        words.sort(key=lambda word: not focus(word))
    for w in words:
        if w not in items:
            continue
        m = items[w]
        ex = (m.get("example") or "").split("\n")[0]
        fp = sha(chr(31).join([m["title"], m["body"], ex, m.get("topic", "")]))[:24]
        rows = list(library(db, w, ex, topics))

        pinned_review = pinned.get(fp)

        def rank(entry, ex=ex, w=w, review=pinned_review):
            r, l = entry
            match = set(tokens(l["quote"])) & set(tokens(topics + " " + ex)) - {
                w,
                "the",
                "a",
                "of",
                "and",
                "is",
                "in",
                "to",
                "my",
                "for",
                "it",
                "on",
                "i",
            }
            return (
                # A newer near-duplicate must not displace the exact evidence
                # before attach_reviews validates its digest and learning scope.
                not (
                    review
                    and r["sha"] == review["original"]
                    and l["url"] == review["url"]
                    and l["ms"] == review["ms"]
                    and l["quote"] == review["quote"]
                ),
                not l["track"].startswith(("capture:", "player:")),
                r["status"] != "recheck",
                -len(match),
                abs(len(tokens(l["quote"])) - 10),
                r["id"],
            )

        groups = set()
        series = Counter()
        lines = set()
        for r, l in sorted(rows, key=rank):
            # Keep transcript-only leads searchable on the Mac, never ship covers as frames.
            if l["series"] == "iShowSpeed" and not l["track"].startswith(
                ("capture:", "player:")
            ):
                continue
            # Only the subtitle containing this word can select its video frame.
            if (
                l["series"]
                in (
                    "CS50",
                    "Live tech",
                    "The Simpsons",
                    "Futurama",
                    "iShowSpeed",
                    "Fireship",
                    "Yahiamice LIVE",
                    "The Big Bang Theory",
                )
                and r["dataset"].startswith("Library/")
                and not db.execute(
                    "SELECT 1 FROM frame_word WHERE source=? AND word=?", (r["id"], w)
                ).fetchone()
            ):
                continue
            ident = (
                "line-" + sha(l["url"] + "|" + str(l["ms"]) + "|" + l["picture"])[:24]
            )
            if (
                ident in deny.get(fp, [])
                or ident in lines
                or r["family"] in groups
                or (not complete and series[l["series"]] >= 4)
            ):
                continue
            if r["sha"] not in offsets:
                # Preserve space for other lessons when the device budget is tight.
                if (
                    complete
                    and priority
                    and w not in priority
                    and fp not in pinned
                    and (
                        len(blobs) >= 680_000_000
                        or (len(blobs) >= 515_000_000 and covered[w] >= 2)
                    )
                ):
                    continue
                raw = db.execute(
                    "SELECT bytes FROM payload WHERE sha=?", (r["sha"],)
                ).fetchone()[0]
                if sha(raw) != r["sha"]:
                    raise ValueError("bad bytes")
                with Image.open(io.BytesIO(raw)) as im:
                    img = ImageOps.exif_transpose(im).convert("RGB")
                    img.thumbnail((840, 740))
                    out = io.BytesIO()
                    img.save(out, format="JPEG", quality=85)
                data = out.getvalue()
                offsets[r["sha"]] = {
                    "start": len(blobs),
                    "size": len(data),
                    "digest": sha(data),
                }
                blobs.extend(data)
            index.append(
                dict(
                    word=w,
                    fingerprint=fp,
                    line=l,
                    family=r["family"],
                    original=r["sha"],
                    **offsets[r["sha"]],
                )
            )
            series[l["series"]] += 1
            groups.add(r["family"])
            lines.add(ident)
            covered[w] += 1
    if audit is not None:
        print("verified prior reviews", attach_reviews(index, audit))
    header = json.dumps(index, separators=(",", ":")).encode()
    payload = struct.pack(">I", len(header)) + header + blobs
    if (
        len(payload) > 740000000
        or len(header) > 55000000
        or not 1 <= len(index) <= 95000
    ):
        raise ValueError("empty or too large")
    signer = key(root)
    signature = signer.sign(bytes.fromhex(sha(payload)))
    # A linked file must never expose a partial package to the phone.
    import tempfile

    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as tmp:
        staging = Path(tmp.name)
        try:
            tmp.write(b"INK2" + signature + payload)
            tmp.flush()
            os.fsync(tmp.fileno())
            os.replace(staging, dest)
        finally:
            staging.unlink(missing_ok=True)
    print(
        "pairs",
        len(index),
        "pictures",
        len(offsets),
        "words",
        len(covered),
        "size",
        len(payload),
        Counter(r["line"]["series"] for r in index),
    )
    print(
        "publisher", base64.b64encode(signer.public_key().public_bytes_raw()).decode()
    )


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("dest", type=Path)
    parser.add_argument(
        "--topics", default="AI startup F1 software product design Friends iShowSpeed"
    )
    parser.add_argument("--library-only", action="store_true")
    parser.add_argument("--reviews", type=Path)
    parser.add_argument("--dictionary", action="store_true")
    parser.add_argument(
        "--priority",
        type=Path,
        help="JSON list of planned words to pack before the rest of the dictionary",
    )
    opt = parser.parse_args()
    if opt.priority and not opt.dictionary:
        parser.error("--priority requires --dictionary")
    db = database(HOME)
    setup(db)
    if not opt.library_only:
        if Path("creator.json").is_file() and not Path("speed.parquet").is_file():
            raise ValueError("Original transcript file required")
        ingest(db)
        if Path("creator.json").is_file():
            from creator import verify

            verify(db, Path("speed.parquet"))
    build(
        db,
        None if opt.dictionary else json.loads(Path("window.json").read_text()),
        opt.topics,
        opt.dest,
        audit=json.loads(opt.reviews.read_text()) if opt.reviews else None,
        priority=json.loads(opt.priority.read_text()) if opt.priority else None,
    )
