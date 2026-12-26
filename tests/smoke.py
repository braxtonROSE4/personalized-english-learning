"""Verify a locally built ZIP in an empty home directory. No model or account required."""
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import uuid
from contextlib import contextmanager
from pathlib import Path


@contextmanager
def service(ui, env):
    python = ui / "runtime/bin/python3.13"
    with subprocess.Popen([python, "-IBu", ui / "bridge.py"], cwd="/", env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                          encoding="utf-8") as proc:
        def send(action, **data):
            proc.stdin.write(json.dumps(dict(action=action, **data)) + "\n")
            proc.stdin.flush()
            reply = json.loads(proc.stdout.readline())
            assert "ok" in reply, reply
            return reply["ok"]

        try:
            yield send
        finally:
            proc.stdin.close()
            assert proc.wait(timeout=15) == 0


def test_study(ui, env):
    with service(ui, env) as send:
        state = send("load")
        assert state["fresh"] and not state["stats"]["skills"]
        assert send("dictionary", text="variance")
        assert "postpone" in [row[0] for row in send("chinese", text="推迟")["words"]]
        # A new installation has no translation credential and must send nothing.
        assert send("translate", **{"text": "Hello there.", "as": "passage"}) == {"failed": "off"}
        assert (ui / "example-pool.sqlite").is_file()
        assert (ui / "study-sentences.jsonl").is_file()
        for word in ("config", "overcut", "session", "variance"):
            rows = send("examplePool", text=word)
            assert len({r[0].lower() for r in rows}) >= 3
            assert all(word in r[0].lower() and r[2] for r in rows)
            assert rows == send("examplePool", text=" " + word.upper() + " ")
        assert send("examplePool", text="") == []
        assert not send("load")["stats"]["skills"]
        for pack, count in [("general", 3000), ("ielts", 4042), ("toefl", 4870), ("ai", 3504)]:
            keys = state["packs"][pack]
            assert len(keys) == len(set(keys)) == count

        send("choosePack", id="ai")
        state = send("load")
        word = "单词/memory"
        assert word in state["packs"]["ai"]
        answer = dict(k=word, mode="识义", source="pack", date=state["stats"]["date"],
                      mark="Familiar", uid=str(uuid.uuid4()))
        for _ in range(2):
            assert send("study", **answer)["stats"]["vocabulary_tested"] == 1

        goal = dict(mode="date", total=500, daily=20, reviewLimit=120, end=state["stats"]["date"])
        course = dict(date=goal["end"], tasks={"focus": []})
        assert send("saveWordGoal", date=goal["end"], goal=goal, course=course, revision=None)

        vocab = dict(kind="vocab", filename="words.json", target="", language="zh",
                     raw=json.dumps({"name": "Example", "words": [
                         {"word": "memory", "meaning": "stored information",
                          "example": "The agent keeps the answer in memory."}]}))
        assert send("previewMaterial", **vocab)["studied"] == 1
        send("importMaterial", **vocab)
        article = dict(kind="article", filename="article.md", language="zh",
                       raw="# A short article\n\nCan the agent remember what I said?")
        preview = send("previewMaterial", **article)
        assert not send("load")["personalReading"]
        assert send("importMaterial", **article)["id"] == preview["id"]

    with service(ui, env) as send:
        state = send("load")
        key = state["lists"][0]["words"][0]["key"]
        assert key == word and key in state["stats"]["skills"]
        assert state["stats"]["vocabulary_tested"] == 1
        assert state["stats"]["newWordsToday"] == [word]
        assert state["prefs"]["wordGoal"] == goal
        assert state["prefs"]["course"] == course
        assert state["personalReading"][0]["title"] == "A short article"


def check(archive):
    arch = archive.stem.split("-")[-1]
    assert arch in {"arm64", "x86_64"}
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        home = folder / "home"
        home.mkdir()
        env = {"HOME": str(home), "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"}
        subprocess.run(["ditto", "-x", "-k", archive, folder], check=True)
        app = folder / "英语练习.app"
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        ui = app / "Contents/Resources"
        root = Path(__file__).resolve().parents[1]
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        version = info["CFBundleShortVersionString"]
        assert archive.name == f"English-Practice-{version}-macos-{arch}.zip"
        for name, visible in [("LICENSE", "个人使用许可.txt"), ("NOTICE", "NOTICE.txt")]:
            expected = (root / name).read_bytes()
            assert (folder / visible).read_bytes() == expected
            assert (ui / name).read_bytes() == expected
        assert (ui / "fsrs/LICENSE").read_bytes() == (root / "app/service/fsrs/LICENSE").read_bytes()
        for source in (root / "resources").glob("*.txt"):
            assert (ui / source.name).read_bytes() == source.read_bytes()
        python = ui / "runtime/bin/python3.13"
        for binary in [app / "Contents/MacOS/Practice", python, *ui.rglob("*.so"), *ui.rglob("*.dylib")]:
            assert subprocess.check_output(["lipo", "-archs", binary], text=True).strip() == arch
        subprocess.run([python, "-IB", "-c", "import sys, sysconfig, ssl, sqlite3; "
                        "assert sysconfig.get_config_var('prefix') == sys.prefix"], env=env, check=True)
        voice = subprocess.check_output([python, "-IBu", ui / "voice_host.py"], env=env,
                                        input=b'{"command":"status","control":1}\n', timeout=20)
        status = json.loads(voice)["ok"]
        assert status["mode"] == "system" and status["downloaded"] == 0
        if arch == "x86_64":
            assert not status["supported"]
        test_study(ui, env)
        print("PASS", archive.name)


if __name__ == "__main__":
    if len(sys.argv) < 2 or not __debug__:
        sys.exit("Usage: python3 -B tests/smoke.py dist/*.zip (without -O)")
    for filename in sys.argv[1:]:
        check(Path(filename).resolve())
