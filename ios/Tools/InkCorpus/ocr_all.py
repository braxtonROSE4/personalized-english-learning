"""Fill the local meme OCR cache in resumable batches using macOS Vision."""

import base64
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from queue import Queue

from corpus import HOME, database


def process(db, reader, workers=3):
    queue = Queue()
    ids = [
        r[0]
        for r in db.execute("""SELECT DISTINCT s.sha FROM source s LEFT JOIN ocr USING(sha)
        WHERE s.status='quarantine' AND s.dataset IN ('QCRI/MemeLens','Dhruv-goyal/memes_with_captions')
        AND ocr.sha IS NULL""")
    ]
    print("pending", len(ids), flush=True)
    if not ids:
        return

    def scan(pair):
        digest, data = pair
        p = queue.get()
        try:
            p.stdin.write(base64.b64encode(data) + b"\n")
            p.stdin.flush()
            return digest, json.loads(p.stdout.readline())
        finally:
            queue.put(p)

    with ExitStack() as stack:
        children = [
            stack.enter_context(
                subprocess.Popen(
                    [reader], stdin=subprocess.PIPE, stdout=subprocess.PIPE
                )
            )
            for _ in range(workers)
        ]
        for child in children:
            queue.put(child)
        with ThreadPoolExecutor(workers) as pool:
            for i in range(0, len(ids), 60):
                batch = [
                    (
                        key,
                        db.execute(
                            "select bytes from payload where sha=?", (key,)
                        ).fetchone()[0],
                    )
                    for key in ids[i : i + 60]
                ]
                rows = [
                    (key, text)
                    for key, text in pool.map(scan, batch)
                    if text is not None
                ]
                with db:
                    db.executemany("INSERT OR IGNORE INTO ocr VALUES (?,?)", rows)
                if i % 600 == 0:
                    print(i + len(batch), flush=True)
        for c in children:
            c.stdin.close()


if __name__ == "__main__":
    process(database(HOME), HOME / "runtime/readtext")
