"""A fresh user with two lists, a shared word, a studied word and a never-seen one."""

import json
import os
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path

from prepare import ROOT, vocabulary_lists as lists


def verify():
    with tempfile.TemporaryDirectory() as home:
        folder = Path(home) / "Library/Application Support/SikaiEnglish"
        folder.mkdir(parents=True)
        source = folder / "study.sqlite"
        with sqlite3.connect(source) as db:
            lists.setup(db)
            db.executescript("""
                CREATE TABLE prefs(id,value);
                CREATE TABLE memory(k,skill,due,rating,card,prior);
                CREATE TABLE attempts(id,day,k,skill,rating,correct);
            """)
            shared = dict(
                word="preflight note",
                meaning="a short reminder",
                example="Read the preflight note.",
            )
            new = dict(
                word="test runway",
                meaning="a strip of land",
                example="We saw a test runway.",
            )
            lists.create(db, "Travel", [shared, new])
            lists.create(
                db,
                "Work",
                [
                    shared,
                    dict(
                        word="session", meaning="a meeting", example="Join our session."
                    ),
                ],
            )
            updated = {
                "w": "session",
                "z": "一次学习",
                "en": ["a period of study"],
                "ex": ["The session began."],
            }
            db.execute(
                "INSERT INTO prefs VALUES(?,?)",
                ("单词/session", json.dumps({"sentence": updated})),
            )
            known = lists.attach(db, {"单词/session": {"w": "session"}})
            key = known[0]["words"][0]["key"]
            db.execute(
                "INSERT INTO attempts VALUES('test','2026-12-17',?,'识义',3,1)", (key,)
            )
        before = source.read_bytes()
        out = Path(home) / "copy.json"
        subprocess.run(
            [sys.executable, "-B", ROOT / "ios/Tools/export_study.py", out],
            check=True,
            env=dict(os.environ, HOME=home),
        )
        assert source.read_bytes() == before
        result = json.loads(out.read_text())
        assert result["lists"]["Work"][0] == result["lists"]["Travel"][0] == key
        assert result["lists"]["Work"][1] == "单词/session"
        assert result["attempts"][0]["title"] == shared["word"]
        assert result["lists"]["Travel"][1] in {m["id"] for m in result["materials"]}
        assert (
            next(x for x in result["materials"] if x["id"] == "单词/session")["example"]
            == "The session began."
        )
        print("Read-only export, membership, word identity and history passed")


if __name__ == "__main__":
    verify()
