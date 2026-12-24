import tempfile
import unittest
from io import BytesIO
from pathlib import Path
from unittest.mock import patch

import pyarrow as pa
import pyarrow.parquet as pq
from PIL import Image

import corpus as c


class CorpusTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.db = c.database(self.root)
        self.addCleanup(self.db.close)
        self.groups = c.Families(self.db)
        f = BytesIO()
        im = Image.new("RGB", (460, 330), "white")
        im.paste((0, 0, 0), (0, 0, 240, 220))
        im.save(f, "JPEG")
        self.raw = f.getvalue()

    def add(self, origin, caption="A new design"):
        with self.db:
            return c.put(
                self.db,
                self.groups,
                self.raw,
                origin,
                "research",
                "unknown",
                "https://example.org",
                caption,
            )

    def test_dedup_provenance_and_block(self):
        self.assertEqual(self.add("x"), self.add("x"))
        self.add("y", "Design choices")
        self.assertEqual(c.stats(self.db)["images"], 1)
        self.assertEqual(len(c.lookup(self.db, "design")), 2)
        with self.assertRaises(ValueError):
            self.add("x", "edited source")
        with self.db:
            self.db.execute("UPDATE source SET status='blocked'")
        self.add("z")
        self.assertEqual(c.lookup(self.db, "design"), [])
        self.assertEqual(c.verify(self.db), 1)

    def test_near_duplicates(self):
        first = self.groups.group("0011223344556677")
        self.assertEqual(first, self.groups.group("0011223344556670"))
        self.assertNotEqual(first, self.groups.group("f011223344556677"))

    def test_ocr_and_word_boundaries(self):
        self.add("x")
        self.add("y", "I redesigned the menu")
        self.assertEqual(len(c.lookup(self.db, "design")), 1)
        self.assertFalse(c.lookup(self.db, "***"))
        self.assertEqual(len(c.lookup(self.db, "new design")), 1)
        self.assertFalse(list(c.shortlist(c.lookup(self.db, "design"), "design")))
        self.db.execute(
            "INSERT INTO ocr VALUES (?,?)", (c.sha(self.raw), "a new design")
        )
        self.assertEqual(
            len(list(c.shortlist(c.lookup(self.db, "design"), "design"))), 1
        )

    def test_invalid_and_corrupt(self):
        with self.assertRaises(ValueError):
            c.put(self.db, self.groups, b"", "a", "b", "", "", "test")
        with self.assertRaises(OSError):
            c.describe(b"not-an-image")
        self.add("x")
        with self.db:
            self.db.execute("UPDATE payload SET bytes=?", (b"bad",))
        with self.assertRaises(ValueError):
            c.verify(self.db)

    def test_resume_and_bad_shard(self):
        path = self.root / "data_test.parquet"
        rows = [
            {"id": str(i), "image": {"bytes": self.raw}, "answers": ["A new design"]}
            for i in range(102)
        ]
        rows.append({"id": "bad", "image": None, "answers": ["A new design"]})
        pq.write_table(pa.Table.from_pylist(rows), path)
        f = dict(
            c.SOURCES[-1],
            path="data/test.parquet",
            sha=c.sha(path.read_bytes()),
            size=path.stat().st_size,
        )
        actual = c.put

        class Stop(Exception):
            pass

        def crash(*args):
            if args[3].endswith(":97:96"):
                raise Stop
            return actual(*args)

        with patch.object(c, "put", crash), self.assertRaises(Stop):
            c.ingest(self.db, self.groups, f, self.root)
        self.assertEqual(c.stats(self.db)["sources"], 96)
        c.ingest(self.db, self.groups, f, self.root)
        path.unlink()
        c.ingest(self.db, self.groups, f, self.root)
        self.assertEqual(c.stats(self.db)["sources"], 102)
        self.assertEqual(c.verify(self.db), 1)
        path.write_bytes(b"corrupt")
        with self.assertRaises(ValueError):
            c.fetch(f, self.root)

    def test_unreviewed_never_exported(self):
        source = self.add("x")
        self.db.execute(
            "INSERT INTO reviewed VALUES(?,?,?,?)", (source, "design", "Test", "{}")
        )
        out = self.root / "pack.json"
        with self.assertRaises(ValueError):
            c.pack(self.db, {"design"}, out)
        self.assertFalse(out.exists())

    def test_original_source_binding(self):
        line = {
            "series": "Memes",
            "url": "https://imgflip.com/i/example",
            "ms": -1,
            "picture": "https://i.imgflip.com/example.jpg",
            "quote": "A new design",
        }
        self.assertTrue(
            c.check_origin(line, "design", None, {"example": line["quote"]})
        )
        self.assertFalse(
            c.check_origin(line, "design", None, {"example": "Different design"})
        )
        line["picture"] = "https://example.com/injection.jpg"
        self.assertFalse(
            c.check_origin(line, "design", None, {"example": line["quote"]})
        )


if __name__ == "__main__":
    unittest.main()
