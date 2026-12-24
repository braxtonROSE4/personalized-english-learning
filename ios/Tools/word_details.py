"""Offline sense-level connections and additional, attributed examples."""

import collections
import json
import re
import sqlite3
from pathlib import Path


def build(root):
    items = json.loads((root / "library.json").read_text())["items"]
    targets = {m["title"].lower(): m for m in items if m["id"].startswith("单词/")}
    db = sqlite3.connect(f"file:{root / 'dictionary.sqlite'}?mode=ro", uri=True)
    rank = {w: f for w, f in db.execute("select word,freq from terms") if f and f > 0}
    groups = collections.defaultdict(list)
    senses = {}
    for word, data in db.execute("select word,data from senses"):
        values = json.loads(data)
        if word in targets:
            senses[word] = values
        if not re.fullmatch("[a-z][a-z -]{1,34}", word):
            continue
        for part, _, meaning, *rest in values:
            if len(meaning) >= 12:
                groups[(part, meaning)].append(word)
    examples = collections.defaultdict(dict)
    for word, data in db.execute("select word,data from examples"):
        for row in json.loads(data):
            if len(row) < 3 or not row[2] or not 15 <= len(row[0]) <= 135:
                continue
            for w in set(re.findall(r"[a-z]+", row[0].lower())):
                if w in targets and w != word and len(examples[w]) < 8:
                    examples[w][row[0].casefold()] = row
    for line in Path(__file__).with_name("extra_examples.tsv").read_text().splitlines():
        word, *sentences = line.split("\t")
        if len(set(sentences)) != 3 or not all(
            re.search(rf"\b{re.escape(word)}\b", s, re.IGNORECASE) for s in sentences
        ):
            raise ValueError(f"Invalid examples for {word}")
        for sentence in sentences:
            examples[word][sentence.casefold()] = [
                sentence,
                "",
                "English Practice · Original example",
            ]
    db.close()
    path = root / "word_details.sqlite"
    tmp = path.with_suffix(".partial")
    tmp.unlink(missing_ok=True)
    out = sqlite3.connect(tmp)
    out.execute("create table details(word text primary key, data text) without rowid")
    stats = collections.Counter()
    for w in targets:
        matches = []
        for part, _, meaning, *rest in senses.get(w, []):
            others = set(groups[(part, meaning)]) - {w}
            if others:
                matches.append(
                    [meaning, sorted(others, key=lambda k: (rank.get(k, 10**9), k))[:4]]
                )
        more = list(examples[w].values())[:4]
        stats["shared sense"] += bool(matches)
        if more or matches:
            out.execute(
                "insert into details values (?,?)",
                (w, json.dumps([matches, more], ensure_ascii=False)),
            )
    out.commit()
    out.close()
    tmp.replace(path)
    print(len(targets), stats, path.stat().st_size)


if __name__ == "__main__":
    build(Path(__file__).resolve().parents[1] / "Generated")
