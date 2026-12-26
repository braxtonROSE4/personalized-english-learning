"""Check which sentence a word gets. Run with python3 -B tests/study_sentences.py. No personal data or ZIP required."""
import json
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
import uuid
from contextlib import closing
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "app/service"))
import recall
import study_sentences

study_sentences.FILE = ROOT / "resources/study-sentences.jsonl"

# The iPhone unit tests hold the same table. The first column is the sentence saved with each answer.
# None is an answer saved before sentences were recorded. The last column is the next sentence:
# "own" is the card's sentence, and None means there is no other sentence.
CASES = [
    ([], "ABC", "own"),
    ([None], "ABC", "A"),
    (["own"], "ABC", "A"),
    (["own", "A"], "ABC", "B"),
    (["own", "B"], "ABC", "A"),
    ([None, None, "C"], "ABC", "A"),
    (["own", "A", "B", "C"], "ABC", "A"),
    (["own", "A", "B", "C", "A"], "ABC", "B"),
    (["own", "C", "A", "B"], "ABC", "C"),
    (["own", "A", "A", "own"], "AB", "B"),
    (["own"], ["own", "A"], "A"),
    (["own"], "", None),
    ([None], "", None),
]


def line(name):
    return name and f"Sentence {name} has the word in it."


class Rule(unittest.TestCase):
    def upcoming(self, answers, listed, card=None, keys=None):
        card = card or dict(w="word", z="词", ex=[line("own")])
        cards = {"单词/word": card, "usage/1": dict(w="word", z="词", ex=[line("own")], parent="单词/word", usageCard=True)}
        with closing(sqlite3.connect(":memory:")) as db:
            recall.setup(db)
            study_sentences.setup(db)
            for n, answer in enumerate(answers):
                key = (keys or ["单词/word"])[n % len(keys or [1])]
                recall.observe(db, str(n), "2026-12-24", key, "识义", "due", "独立", None, "Familiar")
                study_sentences.record(db, str(n), answer)
            with mock.patch.object(study_sentences, "checked", lambda: {("word", "词"): listed}):
                return study_sentences.upcoming(db, cards)

    def test_table(self):
        for answers, listed, expected in CASES:
            with self.subTest(answers=answers, listed=listed):
                found = self.upcoming(list(map(line, answers)), list(map(line, listed)))
                self.assertEqual(found.get("单词/word", line("own")), line(expected))

    def test_a_sentence_card_counts_for_its_word(self):
        found = self.upcoming([line("own"), line("A")], [line("A"), line("B")], keys=["单词/word", "usage/1"])
        self.assertEqual(found, {"单词/word": line("B")})

    def test_a_repeat_keeps_its_place_in_the_order(self):
        answers, listed = [line("own"), line("A")], [line("A"), line("B"), line("C")]
        with mock.patch.dict(study_sentences.repeats, {"单词/word": [(2, line("B")), (2, line("C"))]}):
            for expected in ("A", "B", "C", "A"):
                self.assertEqual(self.upcoming(answers, listed), {"单词/word": line(expected)})
                answers.append(line(expected))

    def test_the_card_must_have_the_checked_meaning(self):
        card = dict(w="word", z="另一个意思", ex=[line("own")])
        self.assertEqual(self.upcoming([None], [line("A")], card), {"单词/word": None})

    def test_only_the_form_on_the_card_is_used(self):
        """An answer is graded against the word on the card, so "supervised" cannot be the blank for "supervise"."""
        for text, expected in (("They supervised it.", None), ("Machine-supervise it.", None),
                               ("Supervise it, then supervise it back.", None), ("Supervise it, please.", "Supervise it, please.")):
            with self.subTest(text=text):
                card = dict(w="supervise", z="监督", ex=[])
                with mock.patch.object(study_sentences, "checked", lambda: {("supervise", "监督"): [text]}):
                    with closing(sqlite3.connect(":memory:")) as db:
                        recall.setup(db)
                        study_sentences.setup(db)
                        recall.observe(db, "1", "2026-12-24", "单词/supervise", "识义", "due", "独立", None, "Familiar")
                        self.assertEqual(study_sentences.upcoming(db, {"单词/supervise": card}), {"单词/supervise": expected})


class Data(unittest.TestCase):
    def test_every_checked_sentence_can_be_used(self):
        rows = [json.loads(x) for x in (ROOT / "resources/study-sentences.jsonl").read_text().splitlines()]
        self.assertGreater(len(rows), 1000)
        course = json.loads((ROOT / "resources/course.json").read_text())
        seen = set()
        for row in rows:
            word, lines = row["word"], [en for en, _ in row["sentences"]]
            with self.subTest(word=word):
                self.assertGreaterEqual(len(lines), 4)
                self.assertEqual(len(set(lines)), len(lines))
                self.assertTrue(all(study_sentences.fits(word, x) for x in lines))
                # The web page and the iPhone app cut the blank with these two patterns.
                for pattern in (r"\b%s\b", r"(?<![a-z])%s(?![a-z])"):
                    self.assertTrue(all(len(re.findall(pattern % re.escape(word), x, re.I)) == 1 for x in lines))
                self.assertTrue(all(re.search("[\u4e00-\u9fff]", zh) for _, zh in row["sentences"]))
                self.assertFalse(set(lines) & set(course.get("单词/" + word, {}).get("ex", [])))
                for meaning in row["meanings"]:
                    self.assertNotIn((word, meaning), seen)
                    seen.add((word, meaning))


class Service(unittest.TestCase):
    """Walk through the real service the way the page does."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home, ui = Path(temp.name), Path(temp.name) / "ui"
        for part in ("app/service", "resources"):
            shutil.copytree(ROOT / part, ui, dirs_exist_ok=True, ignore=shutil.ignore_patterns("__pycache__"))
        self.ui = ui
        self.start()

    def start(self):
        self.proc = subprocess.Popen([sys.executable, "-IBu", str(self.ui / "bridge.py")],
                                     env={"HOME": str(self.home), "PATH": "/usr/bin:/bin"},
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8")
        self.addCleanup(self.stop, self.proc)

    def stop(self, proc):
        if not proc.stdin.closed:
            proc.stdin.close()
            proc.wait(timeout=15)
            proc.stdout.close()

    def send(self, action, **data):
        self.proc.stdin.write(json.dumps(dict(action=action, **data)) + "\n")
        self.proc.stdin.flush()
        reply = json.loads(self.proc.stdout.readline())
        self.assertIn("ok", reply, reply)
        return reply["ok"]

    def database(self):
        return closing(sqlite3.connect(self.home / "Library/Application Support/SikaiEnglish/study.sqlite"))

    def test_each_step_gets_another_sentence(self):
        self.send("load")
        self.send("choosePack", id="ielts")
        state = self.send("load")
        cards, today = state["cards"], state["stats"]["date"]
        checked = study_sentences.checked()
        word = next(k for k in state["packs"]["ielts"]
                    if (cards[k]["w"], cards[k]["z"]) in checked and study_sentences.fits(cards[k]["w"], (cards[k]["ex"] or [""])[0]))
        own = cards[word]["ex"][0]
        self.assertNotIn(word, state["stats"]["sentences"])

        def answer(k, mode, source, **more):
            return self.send("study", k=k, mode=mode, source=source, date=today, mark="Familiar", uid=str(uuid.uuid4()), **more)["stats"]

        stats = answer(word, "识义", "pack", shown=own)
        shown = [own]
        due = stats["skills"][word]["识义"][2]
        for mode, source, task in (("选择", "free", "pick"), ("句式", "free", "fill"), ("提取", "free", None)):
            line = stats["sentences"][word]
            self.assertNotIn(line, shown)
            shown.append(line)
            more = dict(task=task, correct=True, sentence=dict(line=own, answer=cards[word]["w"])) if task else {}
            # A wrong answer is saved before the rating. Both show the same sentence.
            if task == "fill":
                self.send("study", k=word, mode="听写", source="miss", date=today, mark="Unknown", correct=False,
                          uid=str(uuid.uuid4()), shown=line, sentence=more["sentence"])
            stats = answer(word, mode, source, shown=line, **more)
        self.assertNotIn(stats["sentences"][word], shown)
        # Practising again saves no answer. Each time it shows a sentence that was not just asked.
        for _ in range(2):
            line = stats["sentences"][word]
            found = self.send("repeat", k=word)
            self.assertEqual(found["line"], line)
            self.assertNotEqual(found["next"], line)
            self.assertNotEqual(found["next"], own)
            stats["sentences"][word] = found["next"]
        self.assertEqual(self.send("load")["stats"]["sentences"][word], stats["sentences"][word])
        self.assertEqual(stats["skills"][word]["识义"][2], due)
        # Choose and Fill in belong to one sentence card, whichever sentences were shown.
        uses = [k for k in stats["skills"] if k.startswith("usage/")]
        self.assertEqual(len(uses), 1)
        self.assertEqual(self.send("load")["cards"][uses[0]]["ex"], [own])
        with self.database() as db:
            saved = [json.loads(v)["sentence"] for v, in db.execute(
                "select d.value from attempts a join paired_details d on d.id=a.id order by a.rowid")]
        self.assertEqual(saved, [own, shown[1], shown[2], shown[2], shown[3]])

    def test_old_archive(self):
        """An archive without the table for answer details opens, and its answers count as the word's own sentence."""
        self.send("load")
        self.stop(self.proc)
        word, _ = next(iter(study_sentences.checked()))
        with self.database() as db, db:
            db.execute("drop table paired_details")
            recall.observe(db, str(uuid.uuid4()), "2026-12-01", "单词/" + word, "识义", "due", "独立", None, "Familiar")
        self.start()
        self.send("load")
        self.send("choosePack", id="ielts")
        state = self.send("load")
        card = state["cards"]["单词/" + word]
        self.assertIn("单词/" + word, state["stats"]["sentences"])
        self.assertNotIn(state["stats"]["sentences"]["单词/" + word], card["ex"])


if __name__ == "__main__":
    unittest.main()
