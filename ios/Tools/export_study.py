"""Read the Mac database without modifying it. Export only learning data to a user-selected file."""

import argparse
import json
import os
import sqlite3
from datetime import date
from pathlib import Path

from prepare import G, R, lesson, load, materials, reading, vocabulary_lists, word

parser = argparse.ArgumentParser()
parser.add_argument("output", type=Path)
args = parser.parse_args()
home = Path.home() / "Library/Application Support/SikaiEnglish"
db = sqlite3.connect((home / "study.sqlite").as_uri() + "?mode=ro", uri=True)
prefs = {k: json.loads(v) for k, v in db.execute("select id,value from prefs")}
a = [reading.read(p) for p in sorted((home / "Reading").glob("*.json"), reverse=True)]
base = [reading.read(p) for p in (R / "starter").glob("*.json")]
cards, _ = materials(base + a)
built = {m["id"]: m for m in load(G / "library.json")["items"]}
rows = [lesson(x) for x in a if lesson(x) != built.get(x["id"])]
overrides = set()
for k, v in prefs.items():
    if isinstance(v, dict) and v.get("sentence"):
        cards[k] = v["sentence"]
        overrides.add(k)
# attach may resolve new list entries. Keep those writes in an isolated copy.
with sqlite3.connect(":memory:") as snapshot:
    db.backup(snapshot)
    lists = vocabulary_lists.attach(snapshot, cards)
    personal = {k for (k,) in snapshot.execute("select k from vocabulary_keys")}
for k, c in cards.items():
    if k in overrides or (
        k not in built and (k in prefs or k in personal or k.startswith("spoken/"))
    ):
        rows.append(word(k, c))
goal = prefs.get("wordGoal", {})
out = dict(
    plan=dict(
        daily=goal.get("daily", 10),
        reviewLimit=goal.get("reviewLimit", goal.get("daily", 10)),
        total=goal.get("total", 3000),
        end=goal.get("end", "") if goal.get("mode") == "date" else "",
        level="B1",
        goal="",
        interest="",
    ),
    materials=rows,
    lists={ls["name"]: [w["key"] for w in ls["words"]] for ls in lists},
    attempts=[],
    memory={},
    notes={},
    saved=[],
    answers={},
    completed=[],
    exerciseDays={},
    revision=1,
    messages=[],
)
known = set(built) | {m["id"] for m in rows}
for k in known:
    v = prefs.get(k, {})
    if v.get("star"):
        out["saved"].append(k)
    if v.get("note"):
        out["notes"][k] = v["note"]
    if prefs.get("reading-" + k, {}).get("answers"):
        record = prefs["reading-" + k]
        out["answers"][k] = record["answers"]
        dates = record.get("answerDates") or [record.get("date")] * len(
            record["answers"]
        )
        for value in dates[: len(record["answers"])]:
            if value:
                day = date.fromisoformat(value[:10]).isoformat()
                out["exerciseDays"][day] = out["exerciseDays"].get(day, 0) + 1


def mode(skill):
    if skill not in ("识义", "提取", "听写", "句式", "选择", "口语表达", "听辨"):
        raise ValueError("Unsupported exercise: " + skill)
    return skill


def recall(raw):
    if raw:
        c = json.loads(raw)
        return dict(day=c["last_review"][:10], s=c["stability"], d=c["difficulty"])


for k, skill, due, r, card, prior in db.execute(
    "select k,skill,due,rating,card,prior from memory"
):
    if k not in known:
        raise ValueError("Missing material " + k)
    out["memory"][mode(skill) + "/" + k] = dict(
        item=k, mode=skill, due=due, rating=r, state=recall(card), prior=recall(prior)
    )
for uid, day, k, skill, r, c in db.execute(
    "select id,day,k,skill,rating,correct from attempts order by day,rowid"
):
    if k not in known:
        raise ValueError("Missing material " + k)
    out["attempts"].append(
        dict(
            id=uid,
            item=k,
            day=day,
            mode=mode(skill),
            rating=r,
            title=cards[k]["w"],
            correct=bool(c) if c is not None else None,
        )
    )
os.umask(0o077)
with args.output.open("x") as f:
    json.dump(out, f, ensure_ascii=False)
print(
    "Attempts",
    len(out["attempts"]),
    "reviews",
    len(out["memory"]),
    "extra materials",
    len(rows),
)
