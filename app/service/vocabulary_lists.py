"""Add a personal vocabulary list to English Practice from a coding agent.

Use the learner's work, interests and specific difficulties to select frequent
words to understand and phrases to use in conversation. Use a short English
definition and a natural example from the learner's situations for each.
Run with /usr/bin/python3 -IB and pass "import -" with this input on stdin:
{"name":"Demos","words":[{"word":"roll out","meaning":"to introduce something gradually","example":"We will roll out the update next week."}]}
This adds a separate list and preserves shared learning history. No app edits,
database edits or manual steps by the learner are needed."""
import argparse
import json
import os
from pathlib import Path
import sqlite3
import sys
import unicodedata

MAX_BYTES = 8 * 1024 * 1024


def identity(text):
    return " ".join(unicodedata.normalize("NFKC", text).replace("’", "'").casefold().split())


def field(value, label, limit):
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise ValueError(f"{label} must contain 1 to {limit} characters.")
    if any(unicodedata.category(ch) in ("Cc", "Cs") for ch in value):
        raise ValueError(f"{label} must be a single line of text.")
    return " ".join(value.split())


def parse(raw):
    if len(raw) > MAX_BYTES:
        raise ValueError("Choose a JSON file smaller than 8 MB.")
    try:
        data = json.loads(raw)
    except (ValueError, RecursionError):
        raise ValueError("Paste the JSON object only, without Markdown or extra text.")
    if not isinstance(data, dict):
        raise ValueError("Expected an object with a name and words.")
    name = field(data.get("name"), "List name", 80)
    if identity(name) == "daily vocabulary":
        raise ValueError("Choose a name other than Daily vocabulary.")
    rows = data.get("words")
    if not isinstance(rows, list) or not 1 <= len(rows) <= 5000:
        raise ValueError("Include 1 to 5,000 words or expressions.")
    seen, entries = set(), []
    for n, row in enumerate(rows, 1):
        if not isinstance(row, dict):
            raise ValueError(f"Entry {n} needs a word, meaning and example.")
        entry = {f: field(row.get(f), f"Entry {n}, {f}", limit)
                 for f, limit in (("word", 120), ("meaning", 600), ("example", 1000))}
        term = identity(entry["word"])
        if not any(c.isalpha() for c in term):
            raise ValueError(f"Entry {n} must contain a letter.")
        if term in seen:
            raise ValueError(f"Entry {n} repeats a word in this list. Keep one entry per word.")
        seen.add(term)
        entries.append(entry)
    return name, entries


def setup(db):
    with db:
        db.execute("""CREATE TABLE IF NOT EXISTS vocabulary_lists(
            id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
            slug TEXT NOT NULL UNIQUE, entries TEXT NOT NULL)""")
        db.execute("""CREATE TABLE IF NOT EXISTS vocabulary_keys(
            term TEXT PRIMARY KEY, k TEXT NOT NULL, entry TEXT NOT NULL)""")


def create(db, name, entries):
    try:
        with db:
            row = db.execute("INSERT INTO vocabulary_lists(name,slug,entries) VALUES(?,?,?)",
                             (name, identity(name), json.dumps(entries, ensure_ascii=False)))
    except sqlite3.IntegrityError:
        raise ValueError("A list with this name already exists. Choose a different name.")
    return str(row.lastrowid)


def remove(db, list_id):
    # Membership alone is disposable. The card, notes and FSRS records outlive any list.
    with db:
        if not db.execute("DELETE FROM vocabulary_lists WHERE id=?", (list_id,)).rowcount:
            raise ValueError("List no longer exists. Refresh Vocabulary.")
    return True


def revision(db):
    return db.execute("SELECT count(*),coalesce(max(id),0) FROM vocabulary_lists").fetchone()


def attach(db, cards):
    # A spelling has one permanent key. Match existing words and previously saved clips first.
    result = []
    with db:
        rows = db.execute("SELECT id,name,entries FROM vocabulary_lists ORDER BY id").fetchall()
        known = {t: (k, entry) for t, k, entry in db.execute("SELECT term,k,entry FROM vocabulary_keys")}
        if not rows and not known:
            return result
        existing = {}
        for k, c in cards.items():
            if k.startswith("单词/") or c.get("custom"):
                existing.setdefault(identity(c["w"]), k)
        for list_id, name, data in rows:
            words = json.loads(data)
            for entry in words:
                term = identity(entry["word"])
                if term not in known:
                    prefix = "listphrase/" if " " in term else "单词/"
                    k = existing.get(term, prefix + term)
                    encoded = json.dumps(entry, ensure_ascii=False)
                    db.execute("INSERT INTO vocabulary_keys VALUES(?,?,?)", (term, k, encoded))
                    known[term] = (k, encoded)
                entry["key"] = known[term][0]
            result.append(dict(id=str(list_id), name=name, words=words))
        for k, data in known.values():
            if k not in cards:
                entry = json.loads(data)
                cards[k] = dict(w=entry["word"], en=[entry["meaning"]], ex=[entry["example"]],
                                t="Personal lists", z="", exam="Personal", quick=True,
                                src="Vocabulary Lists", listTerm=True)
    return result


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=["check", "import"])
    parser.add_argument("file")
    args = parser.parse_args()
    if args.file == "-":
        raw = sys.stdin.buffer.read(MAX_BYTES+1)
    else:
        with open(args.file, "rb") as f:
            raw = f.read(MAX_BYTES+1)
    name, entries = parse(raw)
    if args.action == "check":
        print(f"Valid list: {name} ({len(entries)} entries)")
        return
    path = Path.home() / "Library/Application Support/SikaiEnglish/study.sqlite"
    if not path.is_file():
        raise ValueError("Open English Practice once before importing.")
    db = sqlite3.connect(path.as_uri()+"?mode=rw", uri=True, timeout=10)
    try:
        setup(db)
        list_id = create(db, name, entries)
        print(f"Added {name} ({len(entries)} entries, list {list_id}). Open Vocabulary in English Practice.")
    finally:
        db.close()


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, sqlite3.Error) as exc:
        sys.exit(str(exc))
