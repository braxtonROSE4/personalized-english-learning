"""Local research inbox. Only exact, previously reviewed app pairs may leave the inbox."""

import argparse
import base64
import collections
import hashlib
import html
import io
import json
import os
import re
import sqlite3
import subprocess
from pathlib import Path

from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
HOME = Path.home() / "Library/Application Support/EnglishPractice/InkCorpus"
SOURCES = json.loads((HERE / "sources.json").read_text())
Image.MAX_IMAGE_PIXELS = 16000000
# This only filters obvious junk. A pass does not indicate safe or licensed content.
SKIP = re.compile(
    r"\b(?:nsfw|porn\w*|sex\w*|nude\w*|kill\w*|suicid\w*|fuck\w*|nigg\w*|rape\w*|bitch\w*|dick\w*|shit\w*|racis\w*|gore|nazi\w*|slut\w*|pussy|retard\w*|hitler|nudes?|boobs?|hentai|horny|genocide|murder\w*|school shooting)\b|https?://",
    re.IGNORECASE,
)


def sha(x):
    return hashlib.sha256(x if isinstance(x, bytes) else x.encode()).hexdigest()


def tokens(text):
    return re.findall("[a-z0-9]+", text.lower())


def database(root):
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    db = sqlite3.connect(root / "ink.sqlite", timeout=30)
    db.row_factory = sqlite3.Row
    db.executescript("""
    PRAGMA foreign_keys=ON;
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS image(
      sha TEXT PRIMARY KEY,w INTEGER,h INTEGER,visual TEXT,family TEXT,size INTEGER);
    CREATE TABLE IF NOT EXISTS payload(sha TEXT PRIMARY KEY REFERENCES image,bytes BLOB NOT NULL);
    CREATE TABLE IF NOT EXISTS source(
      id INTEGER PRIMARY KEY, origin TEXT UNIQUE, dataset TEXT, license TEXT,
      link TEXT, sha TEXT NOT NULL REFERENCES image, caption TEXT, normalized TEXT,
      status TEXT DEFAULT 'quarantine', created TEXT DEFAULT CURRENT_TIMESTAMP);
    CREATE INDEX IF NOT EXISTS by_image ON source(sha);
    CREATE INDEX IF NOT EXISTS by_caption ON source(normalized);
    CREATE INDEX IF NOT EXISTS by_dataset ON source(dataset);
    CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(caption,content=source,content_rowid=id);
    CREATE TRIGGER IF NOT EXISTS indexed AFTER INSERT ON source BEGIN
      INSERT INTO words(rowid,caption) VALUES(new.id,new.caption);
    END;
    CREATE TRIGGER IF NOT EXISTS respect_block AFTER INSERT ON source
    WHEN EXISTS(SELECT 1 FROM source WHERE sha=new.sha AND status='blocked') BEGIN
      UPDATE source SET status='blocked' WHERE id=new.id;
    END;
    CREATE TABLE IF NOT EXISTS ingest(digest TEXT PRIMARY KEY, path TEXT, processed INTEGER,
      kept INTEGER, finished INTEGER DEFAULT 0,updated TEXT DEFAULT CURRENT_TIMESTAMP);
    CREATE TABLE IF NOT EXISTS ocr(sha TEXT PRIMARY KEY REFERENCES image, transcription TEXT);
    CREATE TABLE IF NOT EXISTS reviewed(source INTEGER REFERENCES source, word TEXT, example TEXT,
      line TEXT, PRIMARY KEY(source,word,example));
    """)
    return db


def describe(raw):
    if not raw or len(raw) > 6_000_000:
        raise ValueError("file size")
    with Image.open(io.BytesIO(raw), formats=("PNG", "JPEG", "WEBP")) as image:
        w, h = image.size
        if (
            min(w, h) < 160
            or w * h > Image.MAX_IMAGE_PIXELS
            or getattr(image, "n_frames", 1) != 1
        ):
            raise ValueError("invalid dimensions or animation")
        image.load()
        gray = ImageOps.grayscale(image)
        if gray.getextrema()[1] - gray.getextrema()[0] < 35:
            raise ValueError("low contrast")
        p = gray.resize((9, 8), Image.Resampling.LANCZOS).tobytes()
        signature = sum(1 << i for i in range(64) if p[i + i // 8] > p[i + i // 8 + 1])
        return w, h, f"{signature:016x}"


class Families:
    # Four disjoint 16-bit buckets find all representatives at distance <=3.
    # Preserve different text variants, even for an identical template.
    def __init__(self, db):
        self.index = collections.defaultdict(list)
        for row in db.execute(
            "SELECT visual FROM image WHERE visual=family GROUP BY visual"
        ):
            self.add(int(row[0], 16))

    def buckets(self, n):
        return [(i, (n >> (16 * i)) & 65535) for i in range(4)]

    def add(self, n):
        for b in self.buckets(n):
            self.index[b].append(n)

    def group(self, h):
        n = int(h, 16)
        closest = min(
            (((n ^ x).bit_count(), x) for b in self.buckets(n) for x in self.index[b]),
            default=(64, n),
        )
        if closest[0] <= 3:
            return f"{closest[1]:016x}"
        self.add(n)
        return h


def put(db, groups, raw, origin, dataset, license, link, caption):
    if not isinstance(raw, bytes) or len(raw) > 6_000_000:
        raise ValueError("invalid payload")
    digest = sha(raw)
    old = db.execute(
        "SELECT id,sha,caption FROM source WHERE origin=?", (origin,)
    ).fetchone()
    if old:
        if old["sha"] != digest or old["caption"] != caption:
            raise ValueError("changed immutable source")
        return old["id"]
    if not db.execute("SELECT 1 FROM image WHERE sha=?", (digest,)).fetchone():
        w, h, visual = describe(raw)
        db.execute(
            "INSERT INTO image VALUES(?,?,?,?,?,?)",
            (digest, w, h, visual, groups.group(visual), len(raw)),
        )
        db.execute("INSERT INTO payload VALUES(?,?)", (digest, raw))
    return db.execute(
        """INSERT INTO source(origin,dataset,license,link,sha,caption,normalized)
      VALUES(?,?,?,?,?,?,?)""",
        (origin, dataset, license, link, digest, caption, " ".join(tokens(caption))),
    ).lastrowid


def fetch(f, directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    dest = directory / f["path"].replace("/", "_")
    url = (
        f"https://huggingface.co/datasets/{f['dataset']}/resolve/{f['rev']}/{f['path']}"
    )
    if not dest.exists():
        partial = dest.with_suffix(".part")
        if not partial.exists() or partial.stat().st_size != f["size"]:
            subprocess.run(
                [
                    "curl",
                    "--proto",
                    "=https",
                    "-fLsS",
                    "--retry",
                    "2",
                    "--max-time",
                    "900",
                    "--max-filesize",
                    str(f["size"]),
                    "-C",
                    "-",
                    "-o",
                    str(partial),
                    url,
                ],
                check=True,
            )
    else:
        partial = dest
    with partial.open("rb") as fp:
        if (
            partial.stat().st_size != f["size"]
            or hashlib.file_digest(fp, "sha256").hexdigest() != f["sha"]
        ):
            partial.rename(partial.with_suffix(".bad"))
            raise ValueError("shard failed integrity check")
    if partial != dest:
        partial.rename(dest)
    return dest


def ingest(db, groups, f, directory):
    import pyarrow.parquet as pq

    prev = db.execute("SELECT * FROM ingest WHERE digest=?", (f["sha"],)).fetchone()
    if prev and prev["finished"]:
        print("Already indexed", f["path"])
        return
    file = fetch(f, directory)
    parquet = pq.ParquetFile(file)
    offset = prev["processed"] if prev else 0
    kept = prev["kept"] if prev else 0
    total = 0
    link = f"https://huggingface.co/datasets/{f['dataset']}/blob/{f['rev']}/{f['path']}"
    for batch in parquet.iter_batches(96):
        if total + len(batch) <= offset:
            total += len(batch)
            continue
        with db:
            for r in batch.to_pylist():
                total += 1
                if total <= offset:
                    continue
                if f["dataset"] == "QCRI/MemeLens":
                    if r["label"] != "not-offensive":
                        continue
                    text = r["text"]
                elif f["dataset"] == "Dhruv-goyal/memes_with_captions":
                    text = (r["answers"] or [""])[0]
                else:
                    raise ValueError("unsupported feed")
                if (
                    not isinstance(text, str)
                    or not isinstance(r.get("image"), dict)
                    or not r["image"].get("bytes")
                ):
                    continue
                text = " ".join(text.split())
                if (
                    SKIP.search(text)
                    or not (2 <= len(tokens(text)) <= 48)
                    or len(text) > 320
                ):
                    continue
                try:
                    put(
                        db,
                        groups,
                        r["image"]["bytes"],
                        f"{f['sha']}:{total}:{r['id']}",
                        f["dataset"],
                        f["license"],
                        link,
                        text,
                    )
                except (ValueError, OSError, Image.DecompressionBombError):
                    continue
                kept += 1
            db.execute(
                "INSERT OR REPLACE INTO ingest VALUES(?,?,?,?,?,CURRENT_TIMESTAMP)",
                (
                    f["sha"],
                    f["path"],
                    total,
                    kept,
                    int(total == parquet.metadata.num_rows),
                ),
            )
    print(file.name, total, kept, flush=True)


def lookup(db, term, limit=30):
    query = " ".join(tokens(term))
    if not query:
        return []
    return db.execute(
        """SELECT s.id,s.sha,s.caption,s.dataset,s.status,s.link,s.origin,
        i.family,i.w,i.h,ocr.transcription FROM words JOIN source s ON s.id=words.rowid
        JOIN image i USING(sha) LEFT JOIN ocr USING(sha)
        WHERE words MATCH ? AND s.status!='blocked' ORDER BY rank, s.id LIMIT ?""",
        ('"' + query + '"', limit),
    ).fetchall()


def recognize(db, terms, reader, maximum):
    done = failed = 0
    queue = {}
    for term in terms:
        for row in lookup(db, term, maximum):
            if row["transcription"] is None and row["dataset"] != "Ink":
                queue[row["sha"]] = True
    if not queue:
        return
    print("OCR pending", len(queue), flush=True)
    with subprocess.Popen(
        [reader], stdin=subprocess.PIPE, stdout=subprocess.PIPE
    ) as child:
        for digest in queue:
            raw = db.execute(
                "SELECT bytes FROM payload WHERE sha=?", (digest,)
            ).fetchone()[0]
            child.stdin.write(base64.b64encode(raw) + b"\n")
            child.stdin.flush()
            text = json.loads(child.stdout.readline())
            if text is None:
                failed += 1
                continue
            with db:
                db.execute("INSERT OR IGNORE INTO ocr VALUES (?,?)", (digest, text))
            done += 1
            if done % 200 == 0:
                print("OCR", done, flush=True)
        child.stdin.close()
    print("OCR complete", done, "errors", failed)


def check_origin(line, word, cache, memes):
    text, ms = line["quote"], line["ms"]
    if word not in tokens(text):
        return False

    def read(url):
        return (cache / sha(url)[:24]).read_text()

    if line["series"] == "Memes":
        code = line["url"].split("/")[-1]
        return (
            line["url"] == "https://imgflip.com/i/" + code
            and ms == -1
            and line["picture"] == "https://i.imgflip.com/" + code + ".jpg"
            and tokens(memes.get(code, "")) == tokens(text)
        )
    if line["series"] in ["Futurama", "The Simpsons"]:
        host = "morbotron.com" if line["series"] == "Futurama" else "frinkiac.com"
        ep = line["episode"]
        if (
            line["url"] != f"https://{host}/caption/{ep}/{ms}"
            or line["picture"] != f"https://{host}/img/{ep}/{ms}.jpg"
        ):
            return False
        subs = json.loads(read(f"https://{host}/api/episode/{ep}/0/1550000"))[
            "Subtitles"
        ]
        for i, cue in enumerate(subs):
            if (
                cue["Episode"] == ep
                and cue["RepresentativeTimestamp"] == ms
                and cue["StartTimestamp"] <= ms <= cue["EndTimestamp"]
                and word in tokens(cue["Content"])
            ):
                adjacent = tokens(" ".join(s["Content"] for s in subs[i : i + 2]))
                return adjacent[: len(tokens(text))] == tokens(text)
        return False

    def stamp(value):
        h, m, s, n = ([0] + list(map(int, re.split(r"[.,:]", value))))[-4:]
        return ((h * 60 + m) * 60 + s) * 1000 + n

    videos = json.loads((HERE.parents[1] / "Editorial/usage-sources.json").read_text())
    video = next(
        (
            v
            for v in videos
            if v["sub"] == line["track"] and v["category"] == line["series"]
        ),
        None,
    )
    sep = "#t=" if line["series"] == "Live tech" else "?t="
    if not video or line["url"] != video["url"] + sep + str(ms // 1000):
        return False
    nearby = []
    aligned = False
    for block in re.split(r"\n\s*\n", read(line["track"])):
        match = re.search(r"([0-9:,.]+) --> ([0-9:,.]+)[^\n]*\n([\s\S]*)", block)
        if not match:
            continue
        mid = (stamp(match[1]) + stamp(match[2])) // 2
        if mid == ms and word in tokens(match[3]):
            aligned = True
        if abs(mid - ms) < 45000:
            nearby.extend(tokens(match[3]))
    return aligned and (" " + " ".join(tokens(text)) + " ") in (
        " " + " ".join(nearby) + " "
    )


def import_review(db, root):
    """Join the existing iOS editorial review with independent cached subtitle evidence."""
    groups = Families(db)
    cache = root / "Cold/audit.json.usage-index"
    memes = {}
    for p in cache.iterdir():
        page = p.read_text(errors="replace")
        for code, alt in re.findall(
            r"<img class='base-img' src='//i\.imgflip\.com/([a-z0-9]{3,12})\.jpg' alt='([^']{1,800})'",
            page,
        ):
            fields = alt.split(" | ")
            if len(fields) >= 3 and fields[2].lower().startswith("image tagged"):
                memes[code] = html.unescape(fields[1])
    selected = {e["id"]: e for e in json.loads((root / "selected.json").read_text())}
    frames = {}
    for path in (root / "Cold/WordPhotoAudit").glob("*.photo"):
        frame = json.loads(path.read_text())
        frames[frame["credit"]["id"]] = path
    count = 0
    with db:
        for obj in json.loads((root / "Curated.json").read_text()).values():
            line = obj.get("line")
            if not line:
                continue
            key = "line-" + sha(f"{line['url']}|{line['ms']}|{line['picture']}")[:24]
            item = selected.get(key)
            if not item or key != obj.get("approvedID") or key not in frames:
                continue
            frame = json.loads(frames[key].read_text())
            if (
                frame["credit"]["source"] != line["url"]
                or item["url"] != line["url"]
                or not check_origin(line, item["word"], cache, memes)
            ):
                print("Skipped unconfirmed evidence", key)
                continue
            raw = base64.b64decode(frame["bytes"], validate=True)
            source = put(
                db,
                groups,
                raw,
                key,
                "Ink",
                "private-recheck-only",
                line["url"],
                line["quote"],
            )
            db.execute(
                "UPDATE source SET status='recheck' WHERE id=? AND status='quarantine'",
                (source,),
            )
            db.execute(
                "INSERT OR IGNORE INTO reviewed VALUES(?,?,?,?)",
                (
                    source,
                    item["word"],
                    item["lesson"],
                    json.dumps(line, sort_keys=True),
                ),
            )
            count += 1
    print("Matched review records", count)


def pack(db, words, path):
    records = []
    items = {
        m["title"]: m
        for m in json.loads((HERE.parents[1] / "Generated/library.json").read_text())[
            "items"
        ]
        if m["id"].startswith("单词/")
    }
    excluded = json.loads(
        (HERE.parents[1] / "Editorial/word-art-exclusions.json").read_text()
    )
    for r in db.execute("""SELECT s.*,r.word,r.example,r.line,p.bytes FROM reviewed r
        JOIN source s ON s.id=r.source JOIN payload p USING(sha)
        WHERE s.dataset='Ink' AND s.status='recheck' AND s.license='private-recheck-only' ORDER BY s.id"""):
        word = r["word"]
        m = items.get(word)
        if (
            word not in words
            or not m
            or (m.get("example") or "").split("\n")[0] != r["example"]
        ):
            continue
        fingerprint = sha(
            chr(31).join([word, m["body"], r["example"], m.get("topic", "")])
        )[:24]
        if r["origin"] in excluded.get(fingerprint, []):
            continue
        if sha(r["bytes"]) != r["sha"]:
            raise ValueError("Corrupt image")
        records.append(
            {
                "word": word,
                "fingerprint": fingerprint,
                "line": json.loads(r["line"]),
                "digest": r["sha"],
                "bytes": base64.b64encode(r["bytes"]).decode(),
            }
        )
    data = json.dumps(
        {"version": 1, "records": records}, separators=(",", ":")
    ).encode()
    if not 0 < len(records) <= 300 or len(data) > 24000000:
        raise ValueError("empty or oversized pack, select a smaller non-empty window")
    with path.open("xb") as output:
        output.write(data)
    print("Private cache entries", len(records), "bytes", len(data))


def confirmed(row, term):
    # OCR is supporting evidence only. A word in the title or explanation is insufficient.
    return (" " + " ".join(tokens(term)) + " ") in (
        " " + " ".join(tokens(row["transcription"] or "")) + " "
    )


def shortlist(rows, term, context="", interests=""):
    skip = {
        "in",
        "it",
        "for",
        "on",
        "of",
        "to",
        "and",
        "or",
        "the",
        "a",
        "an",
        "is",
        "are",
        "my",
        "that",
        "with",
        "as",
        "at",
        "from",
        "have",
        "when",
        "this",
    }
    related = set(tokens(context)) - skip - set(tokens(term))
    topics = set(tokens(interests)) - skip - set(tokens(term))
    ranked = []
    for row in rows:
        caption = row["caption"]
        words = tokens(caption)
        visible = tokens(row["transcription"] or "")
        if (
            row["status"] != "quarantine"
            or not confirmed(row, term)
            or not (3 <= len(words) <= 23)
            or SKIP.search(row["transcription"])
            or min(row["w"], row["h"]) < 220
            or max(row["w"], row["h"]) < 360
        ):
            continue
        overlap = sum(
            (collections.Counter(words) & collections.Counter(visible)).values()
        ) / len(words)
        if overlap < 0.8:
            continue
        score = (
            3 * len(topics.intersection(words))
            + 2 * len(related.intersection(words))
            + overlap
        )
        ranked.append((-score, abs(9 - len(words)), row["id"], row))
    groups = set()
    captions = set()
    for _, _, _, row in sorted(ranked):
        clean = " ".join(tokens(row["caption"]))
        if row["family"] not in groups and clean not in captions:
            groups.add(row["family"])
            captions.add(clean)
            yield row


def stats(db):
    def first(query):
        return dict(db.execute(query).fetchone())

    return {
        **first(
            "SELECT sum(processed) examined,sum(kept) kept FROM ingest WHERE finished=1"
        ),
        **first(
            "SELECT count(*) images,count(distinct family) families,sum(size) bytes FROM image"
        ),
        **first(
            "SELECT count(*) sources, count(distinct normalized) captions FROM source"
        ),
        **first("SELECT count(*) read_images FROM ocr"),
        **first(
            "SELECT count(*) private_pairs FROM reviewed JOIN source ON source.id=reviewed.source WHERE status='recheck'"
        ),
    }


def verify(db):
    if (
        db.execute("PRAGMA integrity_check").fetchall()[0][0] != "ok"
        or db.execute("PRAGMA foreign_key_check").fetchall()
    ):
        raise ValueError("SQLite check failed")
    with db:
        db.execute("INSERT INTO words(words,rank) VALUES('integrity-check',1)")
    n = 0
    for row in db.execute(
        "SELECT image.sha,image.size,payload.bytes FROM image LEFT JOIN payload USING(sha)"
    ):
        if (
            not row["bytes"]
            or len(row["bytes"]) != row["size"]
            or sha(row["bytes"]) != row["sha"]
        ):
            raise ValueError("payload integrity failed: " + row["sha"])
        n += 1
    return n


def report(db, terms):
    import statistics
    import time

    results = []
    times = []
    matched = set()
    ready = set()
    for word in terms:
        start = time.perf_counter_ns()
        rows = [r for r in lookup(db, word, -1) if r["dataset"] != "Ink"]
        times.append((time.perf_counter_ns() - start) / 1e6)
        visible = {r["sha"] for r in rows if confirmed(r, word)}
        unique = {r["sha"] for r in rows}
        ready.update(visible)
        matched.update(unique)
        candidates = list(shortlist(rows, word))
        results.append(
            {
                "word": word,
                "images": len(unique),
                "visible": len(visible),
                "candidates": len(candidates),
            }
        )
    return {
        "stats": stats(db),
        "terms": len(results),
        "matched_images": len(matched),
        "ocr_matched_images": len(ready),
        "unscanned": len(matched - {r[0] for r in db.execute("SELECT sha FROM ocr")}),
        "hit_terms": {
            k: sum(row[k] > 0 for row in results)
            for k in ["images", "visible", "candidates"]
        },
        "query_ms": {
            "median": round(statistics.median(times), 3),
            "p95": round(sorted(times)[int((len(times) - 1) * 0.95)], 3),
        },
        "details": results,
    }


def expand(number):
    # Only opt into extra individual shards of this pinned dataset. No arbitrary URL fetch.
    if number not in range(100):
        raise ValueError("expected shard 0..99")
    template = next(
        s for s in SOURCES if s["dataset"] == "Dhruv-goyal/memes_with_captions"
    )
    url = f"https://huggingface.co/api/datasets/{template['dataset']}/tree/{template['rev']}/data"
    files = json.loads(
        subprocess.check_output(
            ["curl", "--proto", "=https", "-fsS", "--max-time", "45", url]
        )
    )
    name = f"data/train-{number:05}-of-00100.parquet"
    f = next(x for x in files if x["path"] == name)
    if (
        not re.fullmatch("[0-9a-f]{64}", f["lfs"]["oid"])
        or not 0 < f["size"] < 1_100_000_000
    ):
        raise ValueError("invalid manifest")
    return dict(template, path=name, size=f["size"], sha=f["lfs"]["oid"])


def read_terms(path):
    words = json.loads(path.read_text())
    if (
        not isinstance(words, list)
        or not words
        or not all(isinstance(w, str) and tokens(w) for w in words)
    ):
        raise ValueError("expected a non-empty JSON word list")
    return list(dict.fromkeys(w.lower().strip() for w in words))


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=HOME)
    actions = parser.add_subparsers(dest="cmd", required=True)
    sync = actions.add_parser("sync")
    sync.add_argument("--staging", type=Path)
    sync.add_argument(
        "--shard", type=int, action="append", help="only additional shard numbers"
    )
    for name in ["verify", "stats"]:
        actions.add_parser(name)
    actions.add_parser("reviewed").add_argument("folder", type=Path)
    for name in ["ocr", "pack", "report"]:
        p = actions.add_parser(name)
        p.add_argument("window", type=Path)
        if name == "ocr":
            p.add_argument("--reader", type=Path, required=True)
        if name == "pack":
            p.add_argument("dest", type=Path)
    query = actions.add_parser("search")
    query.add_argument("word")
    query.add_argument("--context", default="")
    query.add_argument("--interests", default="")
    query.add_argument("--raw", action="store_true")
    query.add_argument("--limit", type=int, default=8)
    actions.add_parser("block").add_argument("digest")
    actions.add_parser("backup").add_argument("dest", type=Path)
    opt = parser.parse_args()
    db = database(opt.root)
    if opt.cmd == "sync":
        groups = Families(db)
        for f in map(expand, opt.shard) if opt.shard else SOURCES:
            ingest(db, groups, f, opt.staging or opt.root / "staging")
    if opt.cmd == "reviewed":
        import_review(db, opt.folder)
    if opt.cmd == "ocr":
        recognize(db, read_terms(opt.window), opt.reader.resolve(), -1)
    if opt.cmd == "pack":
        pack(db, set(read_terms(opt.window)), opt.dest)
    if opt.cmd == "search":
        rows = lookup(db, opt.word, -1)
        if not opt.raw:
            rows = list(shortlist(rows, opt.word, opt.context, opt.interests))
        for r in rows[: opt.limit]:
            print(json.dumps(dict(r), ensure_ascii=False))
    if opt.cmd == "report":
        print(
            json.dumps(report(db, read_terms(opt.window)), ensure_ascii=False, indent=2)
        )
    if opt.cmd == "verify":
        print("Verified images", verify(db))
    if opt.cmd == "stats":
        print(json.dumps(stats(db), indent=2))
    if opt.cmd == "block":
        with db:
            changed = db.execute(
                "UPDATE source SET status='blocked' WHERE sha=?", (opt.digest,)
            ).rowcount
            if not changed:
                raise ValueError("unknown image")
            print("Blocked sources", changed)
    if opt.cmd == "backup":
        opt.dest.touch(exist_ok=False, mode=0o600)
        dest = sqlite3.connect(opt.dest)
        dest.row_factory = sqlite3.Row
        db.backup(dest)
        print("Verified backup", verify(dest))
        dest.close()
    db.close()


if __name__ == "__main__":
    main()
