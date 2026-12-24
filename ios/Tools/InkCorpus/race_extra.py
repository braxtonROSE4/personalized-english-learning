import json
import re
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urljoin

from bs4 import BeautifulSoup

from harvest import clean, get, good, pair, sha, terms, tokens

urls = [
    "https://www.formula1.com/en/latest/article/in-numbers-how-the-pecking-order-has-changed-since-the-2026-season-opener.5audfzy7TXq7Jzl92vs6Pd",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-qualifying-in-austria-2026.4lXXUtrZ4wjXQGag18VEeN",
    "https://www.formula1.com/en/latest/article/norris-beats-verstappen-and-antonelli-to-victory-in-dramatic-hungarian-gp.5JQmohRAKABD2asRsMWogj",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-race-day-in-qatar-2026.g6YbgxKkDW7Udph8h1Yti",
    "https://www.formula1.com/en/latest/article/norris-beats-verstappen-and-antonelli-to-victory-in-dramatic-hungarian-gp.5JQmohRAKABD2asRsMWogj",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-qualifying-in-abu-dhabi-2026.4FeP73yCK59mVyOBrsGLmX",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-race-day-in-the-netherlands-2026.1GTy1x6hObFlkGkaXKqhNS",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-qualifying-in-qatar-2026.4edXRsCozPVWBb7op3mc7S",
    "https://www.formula1.com/en/latest/article/piastri-not-able-to-drive-through-pure-instinct-and-that-is-costing-him-stella.1MFgw725zJBXENFJBWWvnx",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-friday-in-qatar-2026.4NjrvUy3Zc6X6YN4i896S6",
    "https://www.formula1.com/en/latest/article/mercedes-suffer-one-of-the-toughest-fridays-of-the-season-but-russell-hopeful-of-fighting-for-pole.49cB5B7TCBoAI4ar4zOJlZ",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-friday-in-abu-dhabi-2026.3EdrjRE3VUBzfMz7XoLzsR",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-friday-in-belgium-2026.MRyGOUCXkm6zQru7JvoUG",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-race-day-in-mexico-city-2026.5jvq4rkRMEYHkdIE7IXwxK",
    "https://www.formula1.com/en/latest/article/what-the-teams-said-friday-in-austria-2026.4J2mw1Ll8UpeIAvJNqgrya",
]


def read(url):
    time.sleep(1)
    try:
        doc = BeautifulSoup(get(url), "html.parser")
        rows = []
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
            rows.append(
                pair("Formula 1", doc.title.text[:125], text, url, src, 0, proof=url)
            )
        return rows, [
            urljoin(url, x["href"])
            for x in doc.select('a[href^="/en/latest/article/"]')
            if re.search(
                "pace|verstappen|practice|norris|qualifying|mclaren", x["href"]
            )
        ]
    except Exception as exc:
        if "429" in str(exc):
            raise
        print(url, str(exc))
        return [], []


if __name__ == "__main__":
    data = {}
    with ThreadPoolExecutor(2) as p:
        links = set()
        for rr, x in p.map(read, dict.fromkeys(urls)):
            links.update(x)
            for r in rr:
                data[r["line"]["picture"]] = r
        for rr, x in p.map(read, sorted(links - set(urls))[:25]):
            for r in rr:
                data[r["line"]["picture"]] = r
    print(len(data), flush=True)
    out = []
    for src, r in data.items():
        hits = terms().intersection(tokens(r["line"]["quote"]))
        if not hits:
            continue
        print(hits, r["line"]["quote"], flush=True)
        try:
            time.sleep(0.55)
            get(src)
            out.append(dict(r, file="source/" + sha(src)))
            Path("race2.json").write_text(json.dumps(out))
        except Exception as exc:
            if "429" in str(exc):
                raise
            print(src, str(exc))
