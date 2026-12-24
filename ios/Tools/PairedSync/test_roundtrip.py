"""Run the installed planner and SQLite service in an empty home with a fake cable."""

import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path
from unittest.mock import patch

import sync


def check(root):
    dbpath = root / sync.SUPPORT / "study.sqlite"
    state = root / "private"
    state.mkdir()
    config = {"device": "test", "node": shutil.which("node")}
    incoming = root / "inbox"
    outgoing = root / "outbox"

    def cable(device, direction, name, path):
        assert device == "test"
        if direction == "from":
            shutil.copyfile(outgoing, path)
        elif connected:
            shutil.copyfile(path, incoming)
        else:
            raise ConnectionError("Simulated lost connection during delivery")

    def tick(first=None):
        with tempfile.TemporaryDirectory(dir=root) as path:
            return sync.run(Path(path), config, first)

    def acknowledge(envelope):
        study = envelope["study"]
        return dict(
            sync.shared(study, envelope["source"]),
            revision=envelope["revision"] + 1,
            parent=study["mac"]["id"],
            attempts=[],
            answerDates=study["answerDates"],
        )

    with patch.multiple(sync, DB=dbpath, STATE=state, transfer=cable):
        raw = subprocess.check_output(
            [sys.executable, "-IB", sync.RES / "bridge.py"],
            input=b'{"action":"load"}\n',
            env=dict(os.environ, HOME=str(root)),
        )
        assert "ok" in json.loads(raw)
        connected = True
        tick({"revision": 0})
        envelope = sync.load(incoming)
        phone = acknowledge(envelope)
        sync.write(outgoing, phone)
        assert tick() == "matched"
        goal = phone["plan"]["daily"]
        day = envelope["study"]["mac"]["day"]
        word = envelope["study"]["mac"]["focus"][0]
        phone["plan"]["daily"] = goal + 1
        phone["saved"].append(word)
        phone["notes"][word] = "A mobile note"
        phone["revision"] += 1
        phone["attempts"].append(
            {
                "id": str(uuid.uuid4()),
                "item": word,
                "day": day,
                "mode": "识义",
                "rating": 2,
            }
        )
        article = envelope["study"]["mac"]["article"]
        if article:
            phone["answers"][article] = [1]
            phone["answerDates"][article] = [day]
        sync.write(outgoing, phone)
        connected = False
        try:
            tick()
        except ConnectionError:
            pass
        else:
            raise AssertionError("Offline transfer should not be marked delivered")
        with sqlite3.connect(dbpath) as db:
            assert db.execute("select count(*) from attempts").fetchone()[0] == 1
            db.execute(
                "insert or replace into prefs values(?,?)",
                ("单词/agent", json.dumps({"star": True})),
            )
        connected = True
        result = tick()
        assert (
            result["today"]
            == result["words"]
            == result["history"]
            == result["memory"]
            == 1
        )
        new = sync.load(incoming)
        study = new["study"]
        assert study["memory"]["识义/" + word]["rating"] == 2
        assert (
            study["plan"]["daily"] == goal + 1
            and study["notes"][word] == "A mobile note"
        )
        assert word in study["saved"] and "单词/agent" in study["saved"]
        assert study["answers"] == phone["answers"]
        assert new["parent"] == phone["parent"]
        phone = acknowledge(new)
        sync.write(outgoing, phone)
        assert tick() == "matched"
        assert tick() == "unchanged"
        # Independent offline edits must merge even if the review cap is zero.
        with sqlite3.connect(dbpath) as db:
            edited = dict(phone["plan"], mode="fixed", daily=31)
            db.execute("update prefs set value=? where id='wordGoal'", (json.dumps(edited),))
        phone["plan"]["reviewLimit"] = 0
        phone["revision"] += 1
        sync.write(outgoing, phone)
        tick()
        phone = acknowledge(sync.load(incoming))
        assert phone["plan"]["daily"] == 31 and phone["plan"]["reviewLimit"] == 0
        sync.write(outgoing, phone)
        assert tick() == "matched"
        with sqlite3.connect(dbpath) as db:
            edited.update(daily=32, reviewLimit=120)
            db.execute("update prefs set value=? where id='wordGoal'", (json.dumps(edited),))
        tick()
        phone = acknowledge(sync.load(incoming))
        assert phone["plan"]["daily"] == 32 and phone["plan"]["reviewLimit"] == 120
        sync.write(outgoing, phone)
        assert tick() == "matched"
        with sqlite3.connect(dbpath) as db:
            assert db.execute("select count(*) from attempts").fetchone()[0] == 1
            db.execute(
                "insert or replace into prefs values(?,?)",
                (
                    "wordGoal",
                    json.dumps(
                        {"daily": 30, "total": 3000, "mode": "fixed", "end": ""}
                    ),
                ),
            )
        phone["plan"]["daily"] = 60
        phone["revision"] += 1
        sync.write(outgoing, phone)
        try:
            tick()
        except ValueError as e:
            assert "Both devices" in str(e)
        else:
            raise AssertionError(
                "Overlapping goal changes should not overwrite either copy"
            )
        print(
            "PASS offline retry, idempotence, two-way edits, schedule, reading, conflict"
        )


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
