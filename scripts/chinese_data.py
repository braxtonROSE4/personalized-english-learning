"""Build the Chinese-to-English index from CC-CEDICT and the packaged ECDICT terms.

Usage: python3 -B scripts/chinese_data.py cedict.txt.gz data/chinese-index.jsonl.gz
Each line is [Chinese, pinyin, English entries in the dictionary, other glosses].
"""
import gzip
import json
import re
import sqlite3
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

ENTRY = re.compile(r"^(\S+) (\S+) \[([^\]]*)\] /(.*)/$")
SKIP = re.compile(r"^(CL:|variant of|old variant|see |also written|surname |abbr\. (for|of)|used in|\(?bound form|erhua|Japanese variant|same as|also pr\.|Taiwan pr\.)", re.I)
TONES = {"a": "āáǎà", "e": "ēéěè", "i": "īíǐì", "o": "ōóǒò", "u": "ūúǔù", "ü": "ǖǘǚǜ"}
LIMIT = 6


def accent(syllable):
    match = re.fullmatch(r"([A-Za-z:ü]+)([1-5])", syllable)
    if not match:
        return syllable
    text, tone = match[1].replace("u:", "ü").replace("U:", "Ü"), int(match[2])
    if tone == 5:
        return text
    low = text.lower()
    spot = next((low.index(v) for v in ("a", "e", "ou") if v in low), None)
    if spot is None:
        spot = max((i for i, c in enumerate(low) if c in "iouü"), default=None)
    if spot is None:
        return text
    return text[:spot] + TONES[low[spot]][tone - 1] + text[spot + 1:]


def glosses(text):
    """Split one CC-CEDICT definition into short English equivalents."""
    if SKIP.search(text):
        return []
    text = re.sub(r"\([^()]*\)|\[[^\]]*\]", " ", text)
    if re.search(r"[\u3400-\u9fff]", text):
        return []
    rows = []
    for part in re.split(r"[;,]", text):
        part = re.sub(r"\s+", " ", part).strip(" .:!?")
        part = re.sub(r"^(to be|to|a|an|the) (?=\S)", "", part)
        if 1 < len(part) <= 48:
            rows.append(part)
    return rows


def build(source, database):
    terms, reverse = {}, defaultdict(list)
    with sqlite3.connect(f"file:{database}?mode=ro", uri=True) as db:
        for word, zh, forms, freq in db.execute("SELECT word,zh,forms,freq FROM terms"):
            base = next((x[2:] for x in forms.split("/") if x.startswith("0:")), "")
            terms[word] = (freq or 0, base, bool(zh))
            # A rare word is not a useful answer to a Chinese query, however exact its gloss is.
            if base or not freq or freq > 20000 or not re.fullmatch(r"[a-z][a-z' -]+", word):
                continue
            place = 0
            for line in zh.splitlines():
                line = re.sub(r"^\[[^\]]*\].*|^[a-z]+\.\s*", "", line)
                for part in re.split(r"[,，;；、]\s*", line):
                    part = re.sub(r"[(（\[【<].*?[)）\]】>]|\s", "", part)
                    if part:
                        reverse[part].append((place, freq, word))
                        place += 1
    rows = {}
    for raw in source:
        match = ENTRY.match(raw.strip())
        if not match:
            continue
        traditional, simple, pinyin, body = match.groups()
        found = [g for definition in body.split("/") for g in glosses(definition)]
        if not found:
            continue
        # A capitalised reading is a name. The ordinary word of the same spelling comes first,
        # and the reading with the most definitions leads.
        name = pinyin[:1].isupper()
        for key in {simple, traditional}:
            rows.setdefault(key, []).append((name, " ".join(accent(s) for s in pinyin.split()), found))
    for key in set(rows) | {k for k in reverse if re.fullmatch(r"[\u3400-\u9fff]{1,8}", k)}:
        readings = sorted(rows.get(key, []), key=lambda r: (r[0], -len(r[2])))
        listed = [g for _, _, found in readings for g in found]
        score = defaultdict(float)
        for place, gloss in enumerate(listed):
            word = gloss.lower()
            if word in terms and terms[word][2]:
                freq = terms[word][0]
                score[word] = max(score[word], 10 - min(place, 8) + (2 if 0 < freq <= 10000 else 0))
        defined, best = bool(score), {}
        for place, freq, word in reverse.get(key, []):
            value = 7 - min(place, 6) + (3 if freq <= 3000 else 1.5 if freq <= 8000 else 0)
            best[word] = max(best.get(word, (0, 9, 0)), (value, place, freq))
        for word, (value, place, freq) in best.items():
            # Next to real definitions, a word from a reversed gloss has to be a common, first meaning.
            if word in score or not defined or place == 0 and freq <= 5000:
                score[word] += value
        words = sorted(score, key=lambda w: (-score[w], terms[w][0] or 99999, w))[:LIMIT]
        other = [g for g in dict.fromkeys(listed) if g.lower() not in terms][:4]
        if words or other:
            yield [key, readings[0][1] if readings else "", words, other]


def restore(source, target):
    """Write the packaged SQLite index."""
    with gzip.open(source, "rt", encoding="utf-8") as lines, sqlite3.connect(target) as db:
        db.execute("CREATE TABLE chinese(word TEXT PRIMARY KEY, data TEXT) WITHOUT ROWID")
        db.executemany("INSERT INTO chinese VALUES (?,?)", (
            (row[0], json.dumps(row[1:], ensure_ascii=False, separators=(",", ":")))
            for row in map(json.loads, lines)))
    db = sqlite3.connect(target)
    db.execute("VACUUM")
    db.close()


def main():
    source, target = map(Path, sys.argv[1:3])
    from dictionary_data import restore as restore_dictionary
    with tempfile.TemporaryDirectory() as folder:
        database = Path(folder) / "dictionary.sqlite"
        restore_dictionary(database)
        with gzip.open(source, "rt", encoding="utf-8") as lines:
            rows = sorted(build(lines, database))
    with open(target, "wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", mtime=0, filename="") as out:
        for row in rows:
            out.write((json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n").encode())
    print(len(rows), "Chinese entries")


if __name__ == "__main__":
    main()
