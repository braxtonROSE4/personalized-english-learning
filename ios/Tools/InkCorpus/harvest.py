"""Import real, linked pairs into Ink's private candidate inbox. No public hosting."""

import html
import json
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urljoin, urlsplit

from bs4 import BeautifulSoup

from corpus import SKIP, sha, tokens


def get(url):
    u = urlsplit(url)
    if (
        u.scheme != "https"
        or u.username
        or u.password
        or u.port
        or u.hostname
        not in (
            "imgflip.com",
            "i.imgflip.com",
            "frinkiac.com",
            "morbotron.com",
            "www.formula1.com",
            "media.formula1.com",
            "cdn.cs50.net",
            "cs50.harvard.edu",
            "media.ccc.de",
            "cdn.media.ccc.de",
            "static.media.ccc.de",
            "video.fosdem.org",
            "raw.githubusercontent.com",
            "www.youtube.com",
            "i.ytimg.com",
        )
    ):
        raise ValueError("Unexpected source host")
    file = Path("source") / sha(url)
    file.parent.mkdir(exist_ok=True)
    if not file.exists():
        raw = subprocess.check_output(
            [
                "curl",
                "--proto",
                "=https",
                "-fsS",
                "--max-filesize",
                "10000000",
                "--max-time",
                "32",
                url,
            ]
        )
        if not raw:
            raise ValueError("Empty response")
        file.write_bytes(raw)
    return file.read_bytes()


def clean(s):
    return " ".join(html.unescape(s).split())


def pair(series, title, quote, url, picture, ms=-1, episode="", track="", **meta):
    return dict(
        line={
            "series": series,
            "title": title,
            "quote": clean(quote),
            "url": url,
            "picture": picture,
            "ms": ms,
            "episode": episode,
            "track": track,
        },
        **meta,
    )


def good(text):
    return (
        2 <= len(tokens(text)) <= 23
        and len(text) <= 153
        and not SKIP.search(text)
        and not re.search(r"[<>@\[\]]|https?://|www\.|\d{6}", text, re.IGNORECASE)
    )


def terms():
    return set(json.loads(Path("window.json").read_text()))


def crawl(kind):
    wanted = terms()

    def relevant(text):
        return good(text) and wanted.intersection(tokens(text))

    def show(t):
        name, host, ep = t
        url = f"https://{host}/api/episode/{ep}/0/1550000"
        doc = json.loads(get(url))
        assert doc["Episode"]["Key"] == ep
        subs = doc["Subtitles"]
        for i, r in enumerate(subs):
            ms = r["RepresentativeTimestamp"]
            if not (
                r["Episode"] == ep
                and r["Language"] == "en"
                and r["StartTimestamp"] <= ms <= r["EndTimestamp"]
                and ms > 0
            ):
                continue
            q = clean(r["Content"])
            if not relevant(q):
                continue
            if q[-1] not in ".!?" and i + 1 < len(subs):
                nxt = subs[i + 1]
                if (
                    nxt["Episode"] == ep
                    and 0 <= nxt["StartTimestamp"] - r["EndTimestamp"] <= 350
                    and nxt["Content"][:1].islower()
                ):
                    q += " " + clean(nxt["Content"])
            if not relevant(q) or q[-1] not in ".!?" or not q[0].isupper():
                continue
            yield pair(
                name,
                doc["Episode"]["Title"],
                q,
                f"https://{host}/caption/{ep}/{ms}",
                f"https://{host}/img/{ep}/{ms}.jpg",
                ms,
                ep,
                doc["Episode"]["OriginalAirDate"],
                proof=url,
            )

    def race(url):
        doc = BeautifulSoup(get(url), "html.parser")
        for t in doc.select("img"):
            card = t.parent.parent
            if not any(
                k.startswith("ImageCard-module_imagecard")
                for k in card.get("class", [])
            ):
                continue
            src = t.get("src", "")
            text = clean(card.get_text(" ", strip=True))
            if not src.startswith("https://media.formula1.com/") or not good(text):
                continue
            if text[-1] not in ".!?":
                text += "."
            yield pair("Formula 1", doc.title.text[:125], text, url, src, 0, proof=url)

    def meme(tag):
        url = "https://imgflip.com/tag/" + tag
        doc = BeautifulSoup(get(url), "html.parser")
        for img in doc.select("img.base-img"):
            m = re.fullmatch(
                r"//i\.imgflip\.com/([a-z0-9]{3,12})\.jpg", img.get("src", "")
            )
            alt = img.get("alt", "").split(" | ")
            if not m or len(alt) < 3 or not alt[2].lower().startswith("image tagged"):
                continue
            code = m[1]
            q = clean(alt[1])
            if not relevant(q):
                continue
            yield pair(
                "Memes",
                "Imgflip · " + code,
                q,
                "https://imgflip.com/i/" + code,
                "https:" + m[0],
                proof=url,
            )

    if kind == "shows":
        jobs = [
            (show, (n, h, f"S{s:02}E{i:02}"))
            for n, h, seasons in [
                (
                    "The Simpsons",
                    "frinkiac.com",
                    [5, 6, 7, 8, 9, 10, 12, 15, 21, 24, 27],
                ),
                ("Futurama", "morbotron.com", [1, 2, 3, 4, 5, 6, 7]),
            ]
            for s in seasons
            for i in range(1, 9)
        ]
    elif kind == "race":
        root = "https://www.formula1.com/en/latest"
        links = [
            x["href"]
            for x in BeautifulSoup(get(root), "html.parser").select(
                'a[href^="/en/latest/article/"]'
            )
        ]
        jobs = [(race, urljoin(root, x)) for x in dict.fromkeys(links)][:20]
    elif kind == "meme":
        jobs = [
            (meme, t)
            for t in [
                "ishowspeed",
                "gaming",
                "f1",
                "verstappen",
                "formula+1",
                "twitch",
                "programming",
                "chatgpt",
                "youtube",
                "software",
                "coding",
                "friends",
                "the+office",
                "ai",
                "computer",
                "technology",
                "developer",
                "design",
                "team",
                "speed",
                "windows",
                "productivity",
                "the+simpsons",
                "internet",
                "minecraft",
                "discord",
            ]
        ]

    def run(job):
        fn, x = job
        time.sleep(0.75 if kind == "meme" else 0.48)
        try:
            return list(fn(x))
        except Exception as e:
            print(str(e)[:130], flush=True)
            if "429" in str(e):
                raise
            return []

    found = {}
    with ThreadPoolExecutor(1 if kind == "meme" else 2) as p:
        for values in p.map(run, jobs):
            for row in values:
                found[row["line"]["picture"]] = row
            Path(kind + ".json").write_text(json.dumps(list(found.values())))
    print(kind, len(found))


if __name__ == "__main__":
    crawl(sys.argv[1])
