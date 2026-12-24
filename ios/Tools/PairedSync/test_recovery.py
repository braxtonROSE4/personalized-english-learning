"""Exercise pairing and historical replay against a disposable desktop only."""
import json
import shutil
import sqlite3
import subprocess
import sys
import os
import tempfile
import uuid
from pathlib import Path
from unittest.mock import patch

import sync


def exercise(root):
    dbpath = root / sync.SUPPORT / "study.sqlite"
    state = root / "paired"
    state.mkdir()
    subprocess.check_output(
        [sys.executable, "-IB", sync.RES / "bridge.py"],
        input=b'{"action":"load"}\n', env=dict(os.environ, HOME=str(root))
    )
    node = shutil.which("node")
    config = {"device": "fake", "node": node}
    inbox, outbox = root / "inbox", root / "outbox"

    def cable(device, direction, name, path):
        assert device == "fake"
        if direction == "to":
            assert name == "inbox"
            shutil.copyfile(path, inbox)
        else:
            assert name in ("archive", "outbox")
            shutil.copyfile(root / "archive" if name == "archive" else outbox, path)

    def tick(initial=None):
        with tempfile.TemporaryDirectory(dir=root) as w:
            return sync.run(Path(w), config, initial)

    safe_transfer = sync.transfer
    with patch.multiple(sync, DB=dbpath, STATE=state, transfer=cable):
        db = sqlite3.connect(dbpath)
        snap, data, plan = sync.desktop(db, root / "seed", node)
        key = plan["course"]["tasks"]["focus"][0]
        day = data["stats"]["date"]
        yesterday = (sync.datetime.date.fromisoformat(day) - sync.datetime.timedelta(days=1)).isoformat()
        with db:
            sync.recall.observe(db, str(uuid.uuid4()), day, key, "识义", "focus", "独立")
        existing = db.execute("select rowid,* from memory").fetchall()
        custom = str(uuid.uuid4()).upper()
        def attempt(item):
            return dict(id=str(uuid.uuid4()), item=item, day=yesterday, mode="识义",
                        rating=3, question="test", answer="test definition")
        material = dict(id=custom, kind="word", title="fixture practice phrase",
                        body="test definition", example="A sample.", sources=[])
        prior = dict(revision=5, attempts=[attempt(key), attempt(custom)], materials=[material])
        for bad in ({"revision": 5}, dict(prior, materials=[])):
            try:
                tick(bad)
            except ValueError:
                pass
            else:
                raise AssertionError("Incomplete pairing must stop before delivery")
            assert not inbox.exists()
            assert db.execute("select rowid,* from memory").fetchall() == existing
        tick(prior)
        packet = sync.load(inbox)
        study = packet["study"]
        assert len(study["attempts"]) == 3, "first pairing discarded history"
        assert len(study["memory"]) == 2
        assert all(x in db.execute("select rowid,* from memory").fetchall() for x in existing)
        assert material in study["materials"]
        assert sum(a.get("question") == "test" for a in study["attempts"]) == 2
        assert packet["revision"] == 5 and packet["parent"] is None
        phone = dict(sync.shared(study, packet["source"]), revision=6,
                     parent=study["mac"]["id"], attempts=prior["attempts"], answerDates={})
        sync.write(outbox, phone)
        assert tick() == "matched"
        assert tick() == "unchanged"
        assert db.execute("select count(*) from attempts").fetchone()[0] == 3
        phone["attempts"][0]["rating"] = 1
        sync.write(outbox, phone)
        try:
            tick()
        except ValueError:
            pass
        else:
            raise AssertionError("Conflicting IDs must not be silently acknowledged")
        assert db.execute("select count(*) from attempts").fetchone()[0] == 3
        assert all(x in db.execute("select rowid,* from memory").fetchall() for x in existing)
        # The deployed iOS client sends only identifiers for new terms.
        fresh = dict(material, id=str(uuid.uuid4()).upper(), title="second fixture")
        phone["attempts"] = [attempt(fresh["id"])]
        phone["revision"] += 1
        sync.write(outbox, phone)
        archive = dict(revision=phone["revision"] - 1, mac=study["mac"], materials=[fresh])
        sync.write(root / "archive", archive)
        try:
            tick()
        except ValueError as error:
            assert "revision changed" in str(error)
        else:
            raise AssertionError("Stale material archive accepted")
        assert db.execute("select count(*) from attempts").fetchone()[0] == 3
        archive["revision"] += 1
        sync.write(root / "archive", archive)
        assert tick()["history"] == 4
        assert fresh in sync.load(inbox)["study"]["materials"]
        assert tick() == "unchanged"
        for direction, name in (("to","archive"), ("to","outbox"), ("to","../test")):
            try:
                safe_transfer("fake", direction, name, root / "missing")
            except ValueError:
                pass
            else:
                raise AssertionError("Unexpected file transfer accepted")
        db.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as t:
        exercise(Path(t))
    print("PASS first pairing, custom materials, review continuity, retry and conflict")
