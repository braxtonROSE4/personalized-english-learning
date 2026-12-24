"""Check when a study day starts. Run with python3 -B tests/study_day.py. No personal data or ZIP required."""
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
import uuid
from contextlib import closing
from datetime import date, datetime
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "app/service"))
import schedule

# The iPhone unit tests hold the same table. The third column is the days that already have answers.
CASES = [
    ("2026-12-24 23:59:59", "Asia/Shanghai", None, "2026-12-24"),
    ("2026-12-25 00:14:00", "Asia/Shanghai", None, "2026-12-24"),
    ("2026-12-25 03:59:59", "Asia/Shanghai", None, "2026-12-24"),
    ("2026-12-25 04:00:00", "Asia/Shanghai", None, "2026-12-25"),
    ("2026-12-25 10:00:00", "America/Los_Angeles", "2026-12-26", "2026-12-26"),
    ("2026-12-25 10:00:00", "America/Los_Angeles", "2026-12-27", "2026-12-25"),
    ("2026-12-25 10:00:00", "America/Los_Angeles", "2026-12-20", "2026-12-25"),
    ("2026-03-08 03:30:00", "America/Los_Angeles", None, "2026-03-07"),
    ("2026-03-08 04:00:00", "America/Los_Angeles", None, "2026-03-08"),
    ("2026-01-01 02:00:00", "Asia/Shanghai", None, "2025-12-31"),
    # A far-off date from a wrong clock does not hide the answer that is one day ahead.
    ("2026-12-25 10:00:00", "America/Los_Angeles", "2026-12-30 2026-12-26", "2026-12-26"),
    # The first night after the update: the old version already recorded answers after midnight.
    ("2026-12-25 01:00:00", "Asia/Shanghai", "2026-12-25", "2026-12-25"),
]
# Start the real service with a clock this test controls.
START = """import runpy, sys
from datetime import datetime
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import schedule
schedule.now = lambda: datetime.fromisoformat(Path(sys.argv[2]).read_text())
runpy.run_path(sys.argv[1] + "/bridge.py", run_name="__main__")
"""


class Rule(unittest.TestCase):
    def test_table(self):
        for wall, zone, recorded, expected in CASES:
            with self.subTest(wall=wall, zone=zone, recorded=recorded):
                zone = ZoneInfo(zone)
                moment = datetime.fromisoformat(wall).replace(tzinfo=zone)
                self.assertEqual(str(schedule.study_date(moment, zone, (recorded or "").split())), expected)

    def test_uses_the_local_zone_and_follows_a_change(self):
        before = os.environ.get("TZ")
        moment = datetime.fromisoformat("2026-12-25T04:30:00+08:00")
        try:
            for zone, expected in (("Asia/Shanghai", "2026-12-25"), ("America/Los_Angeles", "2026-12-24")):
                os.environ["TZ"] = zone
                schedule.now()
                self.assertEqual(str(schedule.study_date(moment, None, ())), expected)
        finally:
            os.environ.pop("TZ") if before is None else os.environ.update(TZ=before)
            time.tzset()


class Service(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.ui = Path(cls.temp.name) / "ui"
        for part in ("app/service", "resources"):
            shutil.copytree(ROOT / part, cls.ui, dirs_exist_ok=True, ignore=shutil.ignore_patterns("__pycache__"))

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def setUp(self):
        self.home = Path(tempfile.mkdtemp(dir=self.temp.name))
        self.clock = self.home / "clock"
        self.at("2026-12-24T22:00:00")
        self.proc = subprocess.Popen(
            [sys.executable, "-IBu", "-c", START, str(self.ui), str(self.clock)],
            env={"HOME": str(self.home), "PATH": "/usr/bin:/bin", "TZ": "Asia/Shanghai"},
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8")
        self.addCleanup(self.stop)

    def stop(self):
        self.proc.stdin.close()
        self.proc.wait(timeout=15)
        self.proc.stdout.close()

    def at(self, wall):
        self.clock.write_text(wall + "+08:00")

    def reply(self, action, **data):
        self.proc.stdin.write(json.dumps(dict(action=action, **data)) + "\n")
        self.proc.stdin.flush()
        return json.loads(self.proc.stdout.readline())

    def send(self, action, **data):
        reply = self.reply(action, **data)
        self.assertIn("ok", reply, reply)
        return reply["ok"]

    def rows(self, query, *values):
        with closing(sqlite3.connect(self.home / "Library/Application Support/SikaiEnglish/study.sqlite")) as db:
            return db.execute(query, values).fetchall()

    def words(self):
        self.send("load")
        self.send("choosePack", id="ai")
        return self.send("load")["packs"]["ai"]

    def answer(self, key, page, source="pack", mode="识义", mark="Familiar", **more):
        more.setdefault("uid", str(uuid.uuid4()))
        return self.send("study", k=key, mode=mode, source=source, date=page, mark=mark, **more)

    def test_day_changes_at_four(self):
        self.assertEqual(self.send("load")["stats"]["date"], "2026-12-24")
        for wall, expected in (("2026-12-24T23:59:59", "2026-12-24"), ("2026-12-25T00:14:00", "2026-12-24"),
                               ("2026-12-25T03:59:59", "2026-12-24"), ("2026-12-25T04:00:00", "2026-12-25")):
            self.at(wall)
            self.assertEqual(self.send("day"), expected)
            self.assertEqual(self.send("load")["stats"]["date"], expected)

    def test_answers_after_midnight_use_the_evening_allowance(self):
        words = self.words()
        self.at("2026-12-24T23:50:00")
        self.answer(words[0], "2026-12-24")
        self.at("2026-12-25T00:14:00")
        stats = self.answer(words[1], "2026-12-24")["stats"]
        self.assertEqual((stats["date"], sorted(stats["newWordsToday"])), ("2026-12-24", sorted(words[:2])))
        self.at("2026-12-25T21:00:00")
        stats = self.send("load")["stats"]
        self.assertEqual((stats["date"], stats["newWordsToday"], stats["events"]), ("2026-12-25", [], []))
        self.assertEqual(stats["vocabulary_tested"], 2)
        self.assertEqual(self.rows("select distinct day from attempts"), [("2026-12-24",)])

    def test_page_one_day_behind(self):
        words = self.words()
        plan = dict(date="2026-12-25", tasks={}, mine="today")
        drill = dict(kind="Choose", pos=1)
        self.at("2026-12-25T04:00:00")
        self.assertTrue(self.send("save", key="course", val=plan))
        self.assertTrue(self.send("save", key="drill", val=drill))
        old = dict(date="2026-12-24", tasks={}, mine="yesterday", extra=20)
        sent = dict(uid=str(uuid.uuid4()), course=old, drill=dict(kind="Choose", pos=9))
        result = self.answer(words[0], "2026-12-24", **sent)
        self.assertEqual(result["stats"]["date"], "2026-12-25")
        self.assertEqual(result["stats"]["newWordsToday"], [words[0]])
        self.assertNotIn("rescheduled", result)
        self.assertEqual(result["prefs"]["recentStudy"][0]["day"], "2026-12-25")
        self.assertEqual(self.rows("select day from attempts where k=?", words[0]), [("2026-12-25",)])
        # A retry of the same answer must not count again, and a late save must not bring the old plan back.
        self.assertEqual(self.answer(words[0], "2026-12-24", **sent)["stats"]["newWordsToday"], [words[0]])
        self.assertEqual(self.reply("save", key="course", val=old), {"error": "It is a new day. Please reload."})
        prefs = self.send("load")["prefs"]
        self.assertEqual((prefs["course"], prefs["drill"]), (plan, drill))
        # A page on the current day still saves its plan.
        moved = dict(plan, mine="moved")
        self.assertEqual(self.answer(words[1], "2026-12-25", course=moved)["prefs"]["course"], moved)

    def test_scheduled_answers_are_kept_across_the_boundary(self):
        self.send("load")
        self.send("choosePack", id="original")
        state = self.send("load")
        spoken = state["stats"]["o"][-1]
        self.at("2026-12-25T04:00:00")
        result = self.answer(spoken, "2026-12-24", source="o", mode="提取", mark="Unknown")
        self.assertNotIn("rescheduled", result)
        due = result["stats"]["skills"][spoken]["提取"][2]
        self.at(due + "T23:00:00")
        self.assertIn([spoken, "提取", due], self.send("load")["stats"]["due"])
        self.at(str(date.fromordinal(date.fromisoformat(due).toordinal() + 1)) + "T04:00:00")
        result = self.answer(spoken, due, source="due", mode="提取")
        self.assertNotIn("rescheduled", result)
        self.assertEqual(result["stats"]["last"][spoken][0], result["stats"]["date"])
        self.assertGreater(result["stats"]["date"], due)

    def planned_words(self, day, start, count=3):
        """Save the day's plan the way the page does, with new words of the original course."""
        self.send("load")
        self.send("choosePack", id="original")
        words = self.send("load")["quickWords"][start:start + count]
        plan = dict(date=day, tasks=dict(focus=words), extra=20)
        self.assertTrue(self.send("save", key="course", val=plan))
        return words, plan

    def test_new_words_from_a_page_one_day_behind_are_recorded(self):
        words, plan = self.planned_words("2026-12-24", 0)
        self.answer(words[0], "2026-12-24", source="q", course=plan)
        self.at("2026-12-25T04:00:00")
        # The page asked for more words, the service refused the old plan, and the learner answers one anyway.
        extra = self.send("load")["quickWords"][10]
        more = dict(plan, tasks=dict(focus=[extra]))
        self.assertEqual(self.reply("save", key="course", val=more), {"error": "It is a new day. Please reload."})
        for mark, key in (("Familiar", extra), ("Unknown", words[1])):
            result = self.answer(key, "2026-12-24", source="q", mark=mark, course=more)
            self.assertNotIn("rescheduled", result)
            self.assertIn(key, result["stats"]["newWordsToday"])
            self.assertEqual(self.rows("select day,source from attempts where k=? order by source", key),
                             [("2026-12-25", "log"), ("2026-12-25", "q")])
        self.assertEqual(self.send("load")["prefs"]["course"], plan)

    def test_a_plan_already_written_for_today_does_not_reject_the_old_page(self):
        words, plan = self.planned_words("2026-12-24", 0)
        self.at("2026-12-25T04:00:00")
        # The sync job writes the new day's plan while the page still shows the day before.
        _, fresh = self.planned_words("2026-12-25", 20)
        result = self.answer(words[0], "2026-12-24", source="q", course=plan)
        self.assertNotIn("rescheduled", result)
        self.assertEqual(result["stats"]["newWordsToday"], [words[0]])
        self.assertEqual(self.rows("select distinct day from attempts where k=?", words[0]), [("2026-12-25",)])
        self.assertEqual(self.send("load")["prefs"]["course"], fresh)
        # Bonus speaking on the old page stays practice, as its own plan says.
        self.send("choosePack", id="ai")
        spoken = self.send("load")["packs"]["ai"][0]
        self.answer(spoken, "2026-12-24", source="o", mode="提取", course=dict(plan, bonusSpeak=True))
        self.assertEqual(self.rows("select source from attempts where k=?", spoken), [("o",)])
        self.send("choosePack", id="original")
        # A page on the current day still has to follow today's plan.
        self.assertTrue(self.answer(words[1], "2026-12-25", source="q", course=fresh)["rescheduled"])
        self.assertEqual(self.rows("select 1 from attempts where k=?", words[1]), [])

    def test_plan_from_the_day_before_is_refused(self):
        self.send("load")
        goal = dict(mode="fixed", total=500, daily=20, end="")
        self.at("2026-12-25T04:00:00")
        request = dict(goal=goal, course=dict(date="2026-12-24", tasks={}))
        self.assertEqual(self.reply("saveWordGoal", date="2026-12-24", **request),
                         {"error": "It is a new day. Please reload."})
        self.assertNotIn("wordGoal", self.send("load")["prefs"])
        request["course"]["date"] = "2026-12-25"
        self.assertTrue(self.send("saveWordGoal", date="2026-12-25", **request))
        self.assertEqual(self.send("load")["prefs"]["wordGoal"], goal)

    def test_reading_answer_from_the_day_before(self):
        key = "reading-" + self.send("load")["reading"]["articles"][0]["id"]
        first = dict(answers=[1], date="2026-12-24", answerDates=["2026-12-24"])
        self.assertEqual(self.send("save", key=key, val=first)["record"], first)
        self.at("2026-12-25T04:00:00")
        second = dict(answers=[1, 2], date="2026-12-24", answerDates=["2026-12-24", "2026-12-24"])
        saved = self.send("save", key=key, val=second)
        expected = dict(answers=[1, 2], date="2026-12-25", answerDates=["2026-12-24", "2026-12-25"])
        self.assertEqual(saved["record"], expected)
        self.assertEqual(saved["recentStudy"][0]["day"], "2026-12-25")
        self.assertEqual(self.send("load")["prefs"][key], expected)

    def test_never_goes_back_and_ignores_a_wrong_clock(self):
        words = self.words()
        self.at("2026-12-26T09:00:00")
        self.assertEqual(self.answer(words[0], "2026-12-24")["stats"]["date"], "2026-12-26")
        self.at("2026-12-25T20:00:00")
        self.assertEqual(self.send("day"), "2026-12-26")
        self.assertEqual(self.answer(words[1], "2026-12-26")["stats"]["date"], "2026-12-26")
        self.at("2026-12-24T20:00:00")
        self.assertEqual(self.send("day"), "2026-12-24")
        # An answer recorded far ahead by a wrong clock must not move the day back either.
        self.at("2027-03-01T09:00:00")
        self.answer(words[2], "2027-03-01")
        self.at("2026-12-25T20:00:00")
        self.assertEqual(self.send("day"), "2026-12-26")


if __name__ == "__main__":
    unittest.main()
