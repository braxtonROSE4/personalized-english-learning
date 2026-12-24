"""Exchange learning data with one paired iPhone. Both apps own their live files."""

import datetime
import fcntl
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HOME = Path.home()
RES = HOME / "Applications/英语练习.app/Contents/Resources"
SUPPORT = Path("Library/Application Support/SikaiEnglish")
DB = HOME / SUPPORT / "study.sqlite"
STATE = HOME / "Library/Application Support/EnglishPractice/PairedSync"
APP = "com.sikaili.englishpractice"
PRACTICE = {"choice": "pick", "gap": "fill", "dictation": "spell", "speak": "o"}
MODES = {"选择": "pick", "句式": "fill", "听写": "spell", "提取": "o"}
sys.path.insert(0, str(RES))
import recall
import vocabulary_lists


def encode(x):
    return json.dumps(
        x, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode()


def write(path, obj):
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(encode(obj))
    tmp.replace(path)


def load(path):
    return json.loads(path.read_bytes())


def digest(obj):
    return hashlib.sha256(encode(obj)).hexdigest()


def desktop(db, work, node):
    # Resolve today's queue with the actual installed app, without running its
    # initialization, log seeding or preference upgrades on the live database.
    folder = work / SUPPORT
    folder.mkdir(parents=True, exist_ok=True)
    snapshot = sqlite3.connect(folder / "study.sqlite")
    db.backup(snapshot)
    if (DB.parent / "Reading").exists():
        shutil.copytree(DB.parent / "Reading", folder / "Reading", dirs_exist_ok=True)
    raw = subprocess.check_output(
        [sys.executable, "-IB", RES / "bridge.py"],
        input=b'{"action":"load"}\n',
        env=dict(os.environ, HOME=str(work)),
        timeout=20,
    )
    data = json.loads(raw)["ok"]
    plan = json.loads(
        subprocess.check_output([node, ROOT / "plan.cjs", RES], input=raw, timeout=15)
    )
    return snapshot, data, plan


def word(k, c):
    dialog = c.get("dialog") or []
    value = {
        "id": k,
        "kind": "word",
        "title": c["w"],
        "body": c.get("z") or next(iter(c.get("en", [])), c["w"]),
        "hint": next(iter(c.get("en", [])), None),
        "example": "\n".join(c.get("ex", [])[:2]),
        "topic": c.get("t"),
        "opener": c.get("opener") or (dialog[0] if dialog else None),
        "reply": dialog[1] if len(dialog) > 1 else None,
        "tip": c.get("tip") or c.get("usage"),
        "credit": c.get("src"),
    }
    return {k: v for k, v in value.items() if v}


def lesson(a):
    return {
        "id": a["id"],
        "kind": "reading",
        "title": a["title"],
        "body": a["body"],
        "hint": a.get("zh"),
        "topic": a.get("topic"),
        "words": a.get("words"),
        "prompt": a.get("prompt"),
        "sources": [{"title": a["source"], "url": a["url"]}] if a.get("url") else [],
        "quiz": [
            {"question": q, "choices": c, "answer": i, "reason": e}
            for q, c, i, e in a["quiz"]
        ],
    }


def state(raw):
    if not raw:
        return None
    c = json.loads(raw)
    return {"day": c["last_review"][:10], "s": c["stability"], "d": c["difficulty"]}


def goal_fields(goal):
    # Old packets and their merge bases have only the former shared limit.
    fields = dict(daily=goal["daily"], reviewLimit=goal.get("reviewLimit", goal["daily"]),
                  total=goal["total"], end="" if goal.get("mode") == "fixed" else goal["end"])
    for k in ("daily", "reviewLimit", "total"):
        if type(fields[k]) is not int or not (0 if k == "reviewLimit" else 1) <= fields[k] <= 20000:
            raise ValueError("Invalid goal " + k)
    return fields


def export(db, d, plan):
    p, s, cards = d["prefs"], d["stats"], d["cards"]
    course, goal = plan["course"], plan["goal"]
    quick = set(d["quickWords"])
    materials = {
        a["id"]: lesson(a) for a in d["reading"]["articles"] + d["personalReading"]
    }
    needed = set(s["skills"]) | set(course["tasks"]["focus"])
    lists = {v["name"]: [w["key"] for w in v["words"]] for v in d["lists"]}
    for group in lists.values():
        needed.update(group)
    for group in PRACTICE.values():
        needed.update(course["tasks"][group])
    for k, c in cards.items():
        if (
            k in needed
            or c.get("article")
            or c.get("usageCard")
            or c.get("custom")
            or k in p
        ):
            materials[k] = word(k, c)
    # A paired iPhone term keeps its UUID, full definition and provenance.
    for key, raw in db.execute("SELECT k, entry FROM vocabulary_keys"):
        original = json.loads(raw).get("pairedMaterial")
        if original and key in materials and original.get("id") == key:
            materials[key] = original
    mac = {
        "day": s["date"],
        "article": course.get("article"),
        "focus": course["tasks"]["focus"],
        "tasks": {k: course["tasks"][v] for k, v in PRACTICE.items()},
        "positions": {k: course["pos"].get(v, 0) for k, v in PRACTICE.items()},
        "reviewOrder": [],
    }
    a = {
        "plan": {
            **goal_fields(goal),
            "level": "B1",
            "interest": "",
            "goal": "",
        },
        "mac": mac,
        "materials": list(materials.values()),
        "lists": lists,
        "memory": {},
        "attempts": [],
        "saved": [],
        "notes": {},
        "answers": {},
        "answerDates": {},
        "completed": [],
        "exerciseDays": {},
        "messages": [],
        "revision": 1,
    }
    for k, v in p.items():
        if not isinstance(v, dict):
            continue
        if k in materials:
            if v.get("star"):
                a["saved"].append(k)
            if v.get("note"):
                a["notes"][k] = v["note"]
        if k.startswith("reading-") and v.get("answers") and k[8:] in materials:
            key = k[8:]
            a["answers"][key] = v["answers"]
            dates = v.get("answerDates") or [v.get("date")] * len(v["answers"])
            a["answerDates"][key] = [day[:10] for day in dates if day]
            for day in a["answerDates"][key]:
                a["exerciseDays"][day] = a["exerciseDays"].get(day, 0) + 1
            if len(v["answers"]) == len(materials[key]["quiz"]):
                a["completed"].append(key)
    a["saved"].sort()
    for k, mode, due, r, card, old in db.execute(
        "SELECT k,skill,due,rating,card,prior FROM memory ORDER BY day,rowid"
    ):
        key = mode + "/" + k
        mac["reviewOrder"].append(key)
        a["memory"][key] = {
            "item": k,
            "mode": mode,
            "rating": r,
            "due": due,
            "state": state(card),
            "prior": state(old),
        }
    # A formal answer may also be present in the legacy log. Count it only
    # once, using the same definitions as bridge.report and wordBudget.
    rows = db.execute(
        "SELECT id,day,k,skill,source,rating,correct FROM attempts ORDER BY day,rowid"
    ).fetchall()
    formal = {
        (day, k, mode)
        for _, day, k, mode, src, _, _ in rows
        if src in ("q", "due", "o") or src.startswith("due/")
    }
    details = {}
    if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='paired_details'").fetchone():
        details = {uid: json.loads(value) for uid, value in db.execute(
            "SELECT id, value FROM paired_details"
        )}
    known = set()
    for uid, day, k, mode, src, r, correct in rows:
        if src == "word" or (src == "log" and (day, k, mode) in formal):
            continue
        c = cards[k]
        credit = "other"
        if src == "due" or src.startswith("due/"):
            credit = "review"
        elif (
            mode == "识义"
            and (
                src in ("q", "focus", "more", "list", "pack")
                or (src == "log" and k in quick)
            )
            and (k.startswith("单词/") or c.get("builtIn") or c.get("custom") == "word")
            and k not in known
        ):
            known.add(k)
            credit = "new"
        a["attempts"].append(
            {
                **details.get(uid, {}),
                "id": uid,
                "day": day,
                "item": k,
                "title": c["w"],
                "mode": mode,
                "rating": r,
                "correct": bool(correct) if correct is not None else None,
                "macCredit": credit,
            }
        )
    done = {
        x["item"]
        for x in a["attempts"]
        if x["day"] == s["date"] and x["macCredit"] != "other"
    }
    if (
        len(known) != s["vocabulary_tested"]
        or len(done) != plan["budget"]["done"]
        or len(a["attempts"]) != sum(s["activity"].values())
    ):
        raise ValueError("Desktop counts disagree. No transfer.")
    return a


def source(d):
    name = d["prefs"].get("builtin", "original")
    return "" if name == "original" else name


def shared(a, src):
    return {
        "plan": goal_fields(a["plan"]),
        "saved": sorted(a["saved"]),
        "notes": a["notes"],
        "answers": a["answers"],
        "source": src,
    }


def packet(a, src, parent, revision):
    ident = str(uuid.uuid4()).upper()
    a["mac"]["id"] = ident
    return {"study": a, "source": src, "parent": parent, "revision": revision}


def measure(a):
    today = a["mac"]["day"]
    return {
        "words": len({x["item"] for x in a["attempts"] if x["macCredit"] == "new"}),
        "today": len(
            {
                x["item"]
                for x in a["attempts"]
                if x["day"] == today and x["macCredit"] != "other"
            }
        ),
        "history": len(a["attempts"]),
        "memory": len(a["memory"]),
        "daily": a["plan"]["daily"],
        "reviewLimit": goal_fields(a["plan"])["reviewLimit"],
        "total": a["plan"]["total"],
    }


def register_terms(db, cards, phone):
    """Only import custom terms actually referenced by the incoming attempts."""
    needed = {a["item"] for a in phone["attempts"] if a["item"] not in cards}
    for term in phone.get("materials", []):
        k = term["id"]
        if k not in needed or term.get("kind") != "word":
            continue
        uuid.UUID(k)
        title = vocabulary_lists.field(term["title"], "word", 120)
        meaning = term["body"]
        example = term.get("example") or ""
        if not isinstance(meaning, str) or not meaning.strip() or len(meaning) > 10000:
            raise ValueError("Invalid paired definition")
        if not isinstance(example, str) or len(example) > 10000:
            raise ValueError("Invalid paired example")
        identity = vocabulary_lists.identity(title)
        entry = dict(word=title, meaning=meaning, example=example, pairedMaterial=term)
        if db.execute("SELECT 1 FROM vocabulary_keys WHERE term=? OR k=?", (identity, k)).fetchone():
            raise ValueError("Conflicting personal vocabulary key")
        db.execute("INSERT INTO vocabulary_keys VALUES(?,?,?)",
                   (identity, k, encode(entry).decode()))
        cards[k] = {"w": title}
        needed.remove(k)
    if needed:
        raise ValueError("Unresolved iPhone materials; original history retained")


def merge_history(db, d, plan, archive):
    """Backfill attempts without applying an older plan, recent activity or due dates."""
    attempts = archive.get("attempts", [])
    if not attempts:
        return 0
    goal = plan["goal"]
    base = dict(plan=goal_fields(goal),
                saved=[], notes={}, answers={}, source=source(d))
    return merge(db, d, plan, base, dict(base, attempts=attempts,
                 materials=archive.get("materials", []), memory=archive.get("memory", {})), history=True)


def merge(db, d, plan, before, phone, *, history=False):
    """Three-way preference merge and idempotent attempt replay in one transaction."""
    prefs, cards, stats = d["prefs"], d["cards"], d["stats"]
    prior_writes = db.total_changes
    register_terms(db, cards, phone)
    changes = shared(phone, phone["source"])

    def put(k, v):
        if prefs.get(k) != v:
            db.execute(
                "INSERT OR REPLACE INTO prefs VALUES(?,?)", (k, encode(v).decode())
            )
            prefs[k] = json.loads(encode(v))

    def choose(k, previous, mac, mobile):
        if mobile == previous or mac == mobile:
            return mac
        if mac != previous:
            raise ValueError("Both devices edited " + k + "; original copies retained")
        return mobile

    current = goal_fields(plan["goal"])
    previous = goal_fields(before["plan"])
    goal = {k: choose("goal " + k, previous[k], v, changes["plan"][k])
            for k, v in current.items()}
    if goal != current:
        if goal["end"]:
            datetime.date.fromisoformat(goal["end"])
        put("wordGoal", dict(goal, mode="date" if goal["end"] else "fixed"))
    if changes["source"] in ("", "ielts", "ai", "general", "toefl"):
        choice = choose("collection", before["source"], source(d), changes["source"])
        if choice != source(d):
            put("builtin", choice or "original")
    for k in (
        (set(changes["saved"]) ^ set(before["saved"]))
        | set(changes["notes"])
        | set(before["notes"])
    ):
        if k not in cards:
            continue
        v = prefs.get(k, {}).copy()
        if (k in changes["saved"]) != (k in before["saved"]):
            v["star"] = k in changes["saved"]
        note = choose(
            "note",
            before["notes"].get(k, ""),
            v.get("note", ""),
            changes["notes"].get(k, ""),
        )
        if note or "note" in v:
            v["note"] = note
        if v:
            put(k, v)
    articles = {a["id"]: a for a in d["reading"]["articles"] + d["personalReading"]}
    for key, answers in phone["answers"].items():
        if key not in articles or answers == before["answers"].get(key, []):
            continue
        record = prefs.get("reading-" + key, {})
        old = record.get("answers", [])
        n = min(len(old), len(answers))
        if old[:n] != answers[:n]:
            raise ValueError("Conflicting reading answers preserved")
        if len(answers) <= len(old):
            continue
        if len(answers) > len(articles[key]["quiz"]) or not all(
            x in (0, 1, 2) for x in answers
        ):
            raise ValueError("answers")
        dates = phone.get("answerDates", {}).get(key, [])
        dates = (dates + [stats["date"]] * len(answers))[: len(answers)]
        for day in dates:
            datetime.date.fromisoformat(day)
        put(
            "reading-" + key,
            dict(record, answers=answers, answerDates=dates, date=dates[-1]),
        )
    course = plan["course"]
    touched = set()
    for a in phone["attempts"]:
        uid, k, skill, day, r = [a[x] for x in ("id", "item", "mode", "day", "rating")]
        uuid.UUID(uid)
        datetime.date.fromisoformat(day)
        if r not in (1, 2, 3) or day > stats["date"]:
            raise ValueError("rating or date")
        existing = db.execute("SELECT day,k,skill,rating,correct FROM attempts WHERE id=?",
                              (uid,)).fetchone()
        if existing:
            if existing != (day, k, skill, r, a.get("correct")):
                raise ValueError("Conflicting attempt id; original history retained")
            continue
        grade, mark = [
            ("不会", "Unknown"),
            ("眼熟", "Unfamiliar"),
            ("独立", "Familiar"),
        ][r - 1]
        if a.get("practiceOnly"):
            src = MODES.get(skill, "free")
            if not history and day == course["date"] and k in course["tasks"].get(src, []):
                tasks = course["tasks"][src]
                start = course["pos"].get(src, 0)
                if k in tasks[start:]:
                    tasks.insert(start, tasks.pop(tasks.index(k, start)))
                    course["pos"][src] = start + 1
                    course["locked"] = True
                    put("course", course)
        else:
            src = (
                "focus"
                if skill == "识义"
                and not db.execute(
                    "SELECT 1 FROM memory WHERE k=? AND skill=?", (k, skill)
                ).fetchone()
                else "due"
            )
        db.execute(
            "INSERT INTO attempts VALUES(?,?,?,?,?,?,?,?,?)",
            (uid, day, k, skill, src, mark, a.get("correct"), grade, r),
        )
        detail = {key: a[key] for key in ("question", "answer", "response", "practiceOnly", "usedHint")
                  if a.get(key) is not None}
        if detail:
            db.execute("CREATE TABLE IF NOT EXISTS paired_details(id TEXT PRIMARY KEY, value TEXT NOT NULL)")
            db.execute("INSERT INTO paired_details VALUES(?,?)", (uid, encode(detail).decode()))
        if history:
            if not db.execute("SELECT 1 FROM memory WHERE k=? AND skill=?", (k, skill)).fetchone():
                touched.add((k, skill))
            continue
        touched.add((k, skill))
        v = prefs.get(k, {}).copy()
        if v.get("mark", {}).get("date", "") <= day:
            v["mark"] = {"date": day, "value": mark}
            if r < 3:
                v["noted"] = day
            put(k, v)
        recent = [
            {
                "k": k,
                "day": day,
                "source": src,
                "skill": skill,
                "mark": mark,
                "correct": a.get("correct"),
                "guess": a.get("response", ""),
                "prompt": a.get("question", ""),
            }
        ] + prefs.get("recentStudy", [])
        put("recentStudy", sorted(recent, key=lambda x: x["day"], reverse=True)[:200])
    # Rebuild only changed schedules, including offline days that arrived late.
    for k, skill in sorted(touched):
        if not history:
            db.execute("DELETE FROM memory WHERE k=? AND skill=?", (k, skill))
        for day, r in db.execute(
            "SELECT day,min(rating) FROM attempts WHERE k=? AND skill=? GROUP BY day ORDER BY day",
            (k, skill),
        ).fetchall():
            grade = ("不会", "眼熟", "独立")[r - 1]
            _, row = recall.project(db, day, k, skill, grade, True if r == 2 else None)
            if row:
                db.execute(
                    "INSERT OR REPLACE INTO memory VALUES(?,?,?,?,?,?,?,?,?)", row
                )
        if history:
            # Retain the phone's exact FSRS values (including rounding) only
            # for absent schedules reconstructed from the same observations.
            saved = phone.get("memory", {}).get(skill + "/" + k)
            if saved:
                row = db.execute(
                    "SELECT day,due,rating,card,prior FROM memory WHERE k=? AND skill=?",
                    (k, skill),
                ).fetchone()
                if (saved["item"], saved["mode"], saved["state"]["day"], saved["due"],
                    saved["rating"]) != (k, skill, *row[:3]):
                    raise ValueError("Recovered schedule disagrees with attempts")
                def exact(raw, expected):
                    if not raw and not expected:
                        return None
                    if not raw or not expected or state(raw)["day"] != expected["day"]:
                        raise ValueError("Recovered review history mismatch")
                    card = json.loads(raw)
                    for field, short in (("stability", "s"), ("difficulty", "d")):
                        if not abs(card[field] - expected[short]) < 1e-9:
                            raise ValueError("Recovered FSRS values disagree")
                        card[field] = expected[short]
                    return encode(card).decode()
                db.execute("UPDATE memory SET card=?,prior=? WHERE k=? AND skill=?",
                           (exact(row[3], saved["state"]), exact(row[4], saved.get("prior")), k, skill))
    return db.total_changes - prior_writes


def transfer(device, direction, name, path):
    if (direction, name) not in {("from", "archive"), ("from", "outbox"), ("to", "inbox")}:
        raise ValueError("Only a single inbox file may be sent to the device")
    remote = "Library/Application Support/practice.json"
    if name != "archive":
        remote += "." + name
    src, dst = (remote, path) if direction == "from" else (path, remote)
    result = subprocess.run(
        [
            "/usr/bin/xcrun",
            "devicectl",
            "device",
            "copy",
            direction,
            "--device",
            device,
            "--domain-type",
            "appDataContainer",
            "--domain-identifier",
            APP,
            "--source",
            src,
            "--destination",
            dst,
            "--timeout",
            "20",
        ],
        check=False,
        capture_output=True,
        timeout=28,
    )
    if result.returncode:
        raise ConnectionError(
            "Waiting for paired iPhone (" + direction + " " + name + ")"
        )


def fingerprint():
    items = [
        DB,
        Path(str(DB) + "-wal"),
        RES / "bridge.py",
        RES / "course.js",
        RES / "word-goal.js",
        *sorted((DB.parent / "Reading").glob("*.json")),
    ]
    return digest(
        [
            datetime.date.today().isoformat(),
            *[x.stat().st_mtime_ns if x.exists() else 0 for x in items],
        ]
    )


def run(work, config, initial=None):
    node, device = config["node"], config["device"]
    current = STATE / "current.json"
    if initial is not None:
        if current.exists() or initial.get("mac"):
            raise ValueError("Already linked")
        if initial["revision"] and not isinstance(initial.get("attempts"), list):
            raise ValueError("First pairing requires a complete phone history")
        parent, rev = None, initial["revision"]
    else:
        transfer(device, "from", "outbox", work / "phone.json")
        phone = load(work / "phone.json")
        parent = str(uuid.UUID(phone["parent"])).upper()
        rev = phone["revision"]
        base = load(STATE / (parent + ".json"))
        token = digest(phone)
        if current.exists() and load(current)[:2] == [token, fingerprint()]:
            return "unchanged"
    db = sqlite3.connect(DB.as_uri() + "?mode=rw", uri=True, timeout=5)
    version = db.execute("PRAGMA data_version").fetchone()
    start = fingerprint()
    snap, d, plan = desktop(db, work, node)
    if initial is None or initial.get("attempts"):
        if initial is None:
            # Older clients send only attempts. Resolve unknown UUIDs from the
            # matching device revision, never from a newer or unrelated archive.
            missing = {a["item"] for a in phone["attempts"] if a["item"] not in d["cards"]}
            if missing:
                transfer(device, "from", "archive", work / "archive.json")
                archive = load(work / "archive.json")
                if archive["revision"] != rev or (archive.get("mac") or {}).get("id") != parent:
                    raise ValueError("iPhone revision changed; retry with current data")
                phone["materials"] = [m for m in archive["materials"] if m["id"] in missing]
        with db:
            db.execute("BEGIN IMMEDIATE")
            if (
                version != db.execute("PRAGMA data_version").fetchone()
                or start != fingerprint()
            ):
                raise RuntimeError("Mac changed during snapshot")
            writes = (merge_history(db, d, plan, initial) if initial is not None
                      else merge(db, d, plan, base["shared"], phone))
            if writes:
                # The snapshot is an unmodified pre-transaction copy.
                backup = STATE / (
                    "before-" + datetime.date.today().isoformat() + ".sqlite"
                )
                if not backup.exists():
                    with sqlite3.connect(backup) as target:
                        snap.backup(target)
                db.execute(
                    "INSERT OR REPLACE INTO prefs VALUES('pairedRevision',?)",
                    (json.dumps(str(uuid.uuid4())),),
                )
                db.commit()
                start = fingerprint()
                snap.close()
                snap, d, plan = desktop(db, work, node)
    a = export(snap, d, plan)
    if start != fingerprint():
        raise RuntimeError("Mac changed during export")
    if initial is not None:
        exported = {attempt["id"] for attempt in a["attempts"]}
        if any(t["id"] not in exported for t in initial.get("attempts", [])):
            raise ValueError("Initial history incomplete; no transfer")
    signature = digest([a, source(d)])
    if initial is None and signature == base["digest"]:
        write(current, [token, start])
        return "matched"
    packetData = packet(a, source(d), parent, rev)
    ident = a["mac"]["id"]
    write(
        STATE / (ident + ".json"), {"shared": shared(a, source(d)), "digest": signature}
    )
    write(work / "send.json", packetData)
    transfer(device, "to", "inbox", work / "send.json")
    # Do not resend an identical delivery while iOS has not opened it yet.
    write(current, [token if initial is None else "first", start, ident])
    return measure(a)


def main():
    os.umask(0o077)
    STATE.mkdir(parents=True, exist_ok=True)
    with (STATE / "run.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with tempfile.TemporaryDirectory(dir=STATE) as temp:
            try:
                status = run(
                    Path(temp),
                    load(STATE / "config.json"),
                    load(Path(sys.argv[2]))
                    if len(sys.argv) == 3 and sys.argv[1] == "--first"
                    else None,
                )
                result = (
                    load(current_file)
                    if (current_file := STATE / "current.json").exists()
                    else []
                )
                waiting = bool(result) and len(result) > 2
                write(
                    STATE / "status.json",
                    {
                        "at": datetime.datetime.now().isoformat(),
                        "result": status,
                        "state": "sent" if waiting else "matched",
                    },
                )
                print(status)
            except Exception as error:
                write(
                    STATE / "status.json",
                    {
                        "at": datetime.datetime.now().isoformat(),
                        "state": "conflict"
                        if isinstance(error, ValueError)
                        else "offline",
                        "error": str(error)[:200],
                    },
                )
                raise


if __name__ == "__main__":
    main()
