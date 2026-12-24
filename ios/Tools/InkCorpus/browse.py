"""Local review UI. Only new OCR observations are persisted."""

import argparse
import json
import secrets
import sqlite3
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

from corpus import HERE, HOME, confirmed, lookup, recognize, shortlist, stats, tokens

PICKS = [
    ("speed", "226219aad8c45d"),
    ("problem", "5dc527ac23ad5c"),
    ("design", "8be5e958b28437"),
    ("screen", "b58e5ccf932a06"),
    ("code", "d6f3a48056f975"),
    ("data", "b73049da06d581"),
]


def results(db, q, raw, context, topics, page):
    if not q:
        rows = []
        for word, prefix in PICKS:
            hit = next(
                (
                    r
                    for r in lookup(db, word, -1)
                    if r["sha"].startswith(prefix) and confirmed(r, word)
                ),
                None,
            )
            if hit:
                rows.append((word, hit))
    else:
        hits = lookup(db, q, -1)
        if raw:
            hits = [r for r in hits if r["dataset"] != "Ink"]
        else:
            # Captions are evidence of dialogue, not text painted on the frame.
            listed = [
                r
                for r in hits
                if r["dataset"].startswith("Library/") and r["status"] == "quarantine"
            ]
            if listed:
                timed = {
                    "Library/The Simpsons",
                    "Library/Futurama",
                    "Library/Live tech",
                    "Library/iShowSpeed",
                    "Library/CS50",
                }
                listed = [
                    r
                    for r in listed
                    if r["dataset"] not in timed
                    or db.execute(
                        "SELECT 1 FROM frame_word WHERE source=? AND word=?",
                        (r["id"], tokens(q)[0]),
                    ).fetchone()
                ]
            hits = listed + list(
                shortlist(
                    [r for r in hits if not r["dataset"].startswith("Library/")],
                    q,
                    context,
                    topics,
                )
            )
            prefer = set(tokens(topics))
            related = set(tokens(context)) - set(tokens(q))

            def rank(row):
                words = set(tokens(row["caption"]))
                series = (
                    row["dataset"]
                    .split("/")[-1]
                    .replace("Formula 1", "Formula 1 F1")
                    .replace("Live tech", "Live tech FOSDEM")
                    .replace("CS50", "CS50 YouTube")
                )
                return 3 * len(prefer & (words | set(tokens(series)))) + 2 * len(
                    related & words
                )

            hits.sort(key=rank, reverse=True)
        rows = [(q, r) for r in hits]
    return {
        "count": len(rows),
        "hits": [
            dict(dict(r), word=word, seen=confirmed(r, word))
            for word, r in rows[page * 12 : page * 12 + 12]
        ],
    }


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, typ, data):
        self.send_response(200)
        self.send_header("Content-Type", typ)
        self.send_header(
            "Content-Security-Policy",
            "default-src 'none'; connect-src 'self'; img-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'",
        )
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        req = urlsplit(self.path)
        if self.headers.get("Host") != self.server.authority or not req.path.startswith(
            self.server.prefix
        ):
            return self.send_error(404)
        self.server.active = time.monotonic()
        key = req.path[len(self.server.prefix) :]
        db = self.server.db
        if not key:
            return self.send(
                "text/html; charset=utf-8", (HERE / "browser.html").read_bytes()
            )
        if key == "find":
            args = parse_qs(req.query)

            def field(k):
                return args.get(k, [""])[0][:100].strip()

            p = field("page")
            reader = HOME / "runtime" / "readtext"
            if field("q") and field("raw") != "1" and p == "0" and reader.is_file():
                recognize(db, [field("q")], reader, 24)
            value = results(
                db,
                field("q"),
                field("raw") == "1",
                field("context"),
                field("topics"),
                int(p) if p.isdecimal() and len(p) < 6 else 0,
            )
            value["stats"] = self.server.stats
            return self.send("application/json", json.dumps(value).encode())
        if key.isdecimal() and len(key) < 12:
            row = db.execute(
                """SELECT p.bytes FROM payload p JOIN source s USING(sha)
                WHERE s.id=? AND s.status='quarantine' AND s.dataset!='Ink'""",
                (int(key),),
            ).fetchone()
            if row:
                data = row[0]
                mime = (
                    "image/png"
                    if data.startswith(b"\x89PNG")
                    else "image/webp"
                    if data.startswith(b"RIFF")
                    else "image/jpeg"
                )
                return self.send(mime, data)
        self.send_error(404)


class Local(HTTPServer):
    def get_request(self):
        conn, addr = super().get_request()
        conn.settimeout(3)
        return conn, addr


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--no-open", action="store_true")
    opts = cli.parse_args()
    with Local(("127.0.0.1", 0), Handler) as server:
        server.db = sqlite3.connect(
            (HOME / "ink.sqlite").as_uri() + "?mode=rw", uri=True
        )
        server.db.row_factory = sqlite3.Row
        server.stats = stats(server.db)
        server.prefix = "/" + secrets.token_urlsafe(24) + "/"
        server.authority = "127.0.0.1:" + str(server.server_port)
        url = "http://" + server.authority + server.prefix
        print(url, flush=True)
        if not opts.no_open:
            webbrowser.open(url)
        server.timeout = 1
        server.active = time.monotonic()
        try:
            while time.monotonic() - server.active < 1800:
                server.handle_request()
        except KeyboardInterrupt:
            pass
