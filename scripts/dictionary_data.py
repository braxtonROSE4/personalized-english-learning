"""Export the bundled, read-only dictionary or rebuild it from per-table JSON Lines."""
import argparse
import gzip
import json
import sqlite3
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "data" / "dictionary"
TABLES = {
    "terms": "zh text, phon text, forms text, freq integer",
    "senses": "data text",
    "links": "data text",
    "examples": "data text",
    "phrases": "data text",
    "morphology": "data text",
    "notes": "info text",
}


def export(database):
    with sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True) as db:
        names = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if names != TABLES.keys():
            raise ValueError("Expected only the seven dictionary tables")
        for name in TABLES:
            path = DATA / (name + ".jsonl.gz")
            with gzip.GzipFile(str(path), "wb", compresslevel=6, mtime=0) as f:
                for row in db.execute(f"SELECT * FROM {name} ORDER BY word"):
                    line = json.dumps(row, ensure_ascii=False, separators=(",", ":"))
                    f.write((line + "\n").encode("utf-8"))


def restore(database):
    if database.exists():
        raise FileExistsError(database)
    with sqlite3.connect(database) as db:
        for name, columns in TABLES.items():
            db.execute(f"CREATE TABLE {name}(word text primary key, {columns}) WITHOUT ROWID")
            placeholders = "?,?,?,?,?" if name == "terms" else "?,?"
            with gzip.open(DATA / (name + ".jsonl.gz"), "rt", encoding="utf-8") as f:
                db.executemany(f"INSERT INTO {name} VALUES ({placeholders})", map(json.loads, f))
        if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("Invalid dictionary")


def index_examples(dictionary, output):
    """Index additional attributed contexts once at build time, outside the study database."""
    import re
    from collections import defaultdict

    source = sqlite3.connect(dictionary.as_uri() + "?mode=ro", uri=True)
    pool = defaultdict(dict)
    try:
        for headword, data in source.execute("select word,data from examples order by word"):
            for row in json.loads(data):
                if len(row) < 3 or not row[2] or not 15 <= len(row[0]) <= 135:
                    continue
                for word in set(re.findall(r"[a-z]+", row[0].lower())):
                    if word != headword and len(pool[word]) < 4:
                        pool[word][row[0].casefold()] = row
    finally:
        source.close()
    out = sqlite3.connect(output)
    try:
        with out:
            out.execute("create table examples(word text primary key,data text) without rowid")
            out.executemany("insert into examples values(?,?)", (
                (k, json.dumps(list(pool[k].values()), ensure_ascii=False)) for k in sorted(pool)
            ))
    finally:
        out.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["restore", "export"])
    parser.add_argument("database", type=Path)
    args = parser.parse_args()
    (export if args.action == "export" else restore)(args.database)
