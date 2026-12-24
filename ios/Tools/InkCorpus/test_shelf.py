import contextlib
import json
import tempfile
import unittest
from io import BytesIO
from pathlib import Path
from unittest.mock import patch

import corpus
import media_pairs
import shelf
from harvest import get, pair
from PIL import Image


class LibraryTests(unittest.TestCase):
    def test_subtitle_word_stays_in_its_own_cue(self):
        raw = b"1\n00:00:01,000 --> 00:00:02,000\nA software\n\n2\n00:00:02,200 --> 00:00:03,200\nengineer wrote this code.\n"
        source = {
            "title": "Talk",
            "category": "CS50",
            "url": "https://youtu.be/example",
            "sub": "sub",
            "media": "video",
        }
        with (
            patch.object(media_pairs, "wanted", {"engineer", "software"}, create=True),
            patch.object(media_pairs, "get", return_value=raw),
        ):
            got = media_pairs.track(source)
        self.assertEqual(
            {r["word"]: r["line"]["ms"] for r in got},
            {"software": 1500, "engineer": 2700},
        )

    def test_no_arbitrary_sources(self):
        with self.assertRaises(ValueError):
            get("https://example.org/image")

    def test_signed_archive_retains_evidence_and_rejects_damage(self):
        with tempfile.TemporaryDirectory() as temp, contextlib.chdir(temp):
            db = corpus.database(Path.cwd())
            try:
                Path("source").mkdir()
                Path("frames").mkdir()
                proof = "https://cdn.cs50.net/example.srt"
                (Path("source") / corpus.sha(proof)).write_bytes(b"Test the interface.")
                r = pair(
                    "CS50",
                    "Course",
                    "Test the interface.",
                    "https://youtu.be/sample?t=1",
                    "",
                    1000,
                    proof=proof,
                    track=proof,
                    word="interface",
                    file="frames/unit.jpg",
                    video="sample.mp4",
                )
                data = BytesIO()
                img = Image.new("RGB", (640, 480), "white")
                img.paste((30, 40, 100), (0, 0, 320, 240))
                img.save(data, "JPEG")
                Path(r["file"]).write_bytes(data.getvalue())
                Path("tubeShots.json").write_text(json.dumps([r]))
                Path("youtube.log").write_text("frames/unit.jpg 1.50\n")
                shelf.ingest(db)
                self.assertFalse(corpus.lookup(db, "interface"))
                Path("youtube.log").write_text("frames/unit.jpg 1.03\n")
                shelf.ingest(db)
                shelf.ingest(db)
                self.assertEqual(len(corpus.lookup(db, "interface")), 1)
                self.assertEqual(
                    [a[0] for a in db.execute("SELECT word FROM frame_word")],
                    ["interface"],
                )
                (Path("source") / corpus.sha(proof)).unlink()
                shelf.check_evidence(db)
                db.execute("UPDATE proof_file SET data=x'00'")
                with self.assertRaises(ValueError):
                    shelf.check_evidence(db)
            finally:
                db.close()

    def test_review_bound_to_exact_original_and_profile(self):
        row = {
            "fingerprint": "fp",
            "original": "source",
            "digest": "jpg",
            "line": {"quote": "One word.", "url": "url", "ms": 500},
        }
        r = {
            "fingerprint": "fp",
            "original": "source",
            "digest": "jpg",
            "quote": "One word.",
            "url": "url",
            "ms": 500,
            "cue": "A count",
            "reviewedAt": 15,
        }
        audit = {"interests": ["AI", "design"], "shows": ["Friends"], "reviews": [r]}
        self.assertEqual(shelf.attach_reviews([row], audit), 1)
        profile = row["review"]["profile"]
        shelf.attach_reviews([row], dict(audit, interests=["design", "ai"]))
        self.assertEqual(row["review"]["profile"], profile)
        shelf.attach_reviews([row], dict(audit, shows=[]))
        self.assertNotEqual(row["review"]["profile"], profile)
        for field in ("fingerprint", "original", "digest", "quote", "url", "ms"):
            with self.assertRaises(ValueError):
                shelf.attach_reviews(
                    [row], dict(audit, reviews=[dict(r, **{field: "changed"})])
                )
        with self.assertRaises(ValueError):
            shelf.attach_reviews([row], dict(audit, reviews=[r, r]))


class TimedSources(unittest.TestCase):
    def test_only_transcribed_word_at_the_moment(self):
        import creator_moments as c

        vid = "NMyul5DZB0M"
        raw = f"YouTube transcript\nVideo ID: {vid}\nLanguage: en\n\n[08:12] I had a full inventory.\n[08:15] Next step.\n"
        cues = c.read_captions(raw, vid)
        c.verified_cue(cues, 492, 497, "I had a full inventory.", "inventory", 495)
        for t, quote in [
            (498, "I had a full inventory."),
            (492, "I had an empty inventory."),
        ]:
            with self.assertRaises(ValueError):
                c.verified_cue(cues, 492, 497, quote, "inventory", t)
        with self.assertRaises(ValueError):
            c.read_captions(raw, "other")

    def test_tv_clip_binding(self):
        import series_context as s

        clip = "s02e16_seg02_clip_03"
        raw = b"sample"
        quote = "Don't sit in his spot."
        index = {(clip, 39): ("S02E16", 1, quote)}
        row = pair(
            "The Big Bang Theory",
            clip,
            quote,
            s.TEXT + "#L1",
            "",
            12667,
            "S02E16",
            "tvqa:" + clip + ":39",
            proof=s.TEXT,
            archive=s.ROOT + s.SETS["bbt"][1],
            member="bbt_frames/" + clip + "/00039.jpg",
            file="frames/" + s.sha(raw) + ".jpg",
        )
        s.verify_pair("bbt", row, raw, index)
        with self.assertRaises(ValueError):
            s.verify_pair("bbt", row, b"changed", index)
        row["line"]["ms"] = 13000
        with self.assertRaises(ValueError):
            s.verify_pair("bbt", row, raw, index)

    def test_follow_shot_requires_last_sentence_and_explicit_time(self):
        from creator import REV, frame_in_context

        line = "Let me repair this car."
        track = "player:" + REV
        self.assertTrue(frame_in_context(track + ":after:664", line, line, 12000))
        self.assertFalse(
            frame_in_context(track + ":after:664", line, line + " No.", 12000)
        )
        self.assertFalse(frame_in_context(track + ":664", line, line, 12000))
        self.assertFalse(frame_in_context(track + ":after:664", line, line, 13001))
        self.assertFalse(frame_in_context(track + ":after:664", line, line, 9999))
