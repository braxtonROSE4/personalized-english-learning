"""Collect relevant editorial photos with their own caption. Keep first-party evidence."""

import json
import re
import sys
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from harvest import get, sha, terms, tokens
from race_extra import read


def pages():
    wanted = terms()
    index = get("https://www.formula1.com/en/latest/article/sitemap.xml").decode()
    maps = re.findall(
        r"<loc>(https://www.formula1.com/en/latest/articles/sitemap-\d+.xml)</loc>",
        index,
    )
    articles = {}
    for m in maps[-5:][::-1]:
        tree = get(m).decode()
        for url, date in re.findall(
            r"<loc>(https://www.formula1.com/en/latest/article/[^<]+)</loc>[^<]*(?:<xhtml:link[^>]+>\s*)*<lastmod>([^<]+)",
            tree,
        ):
            name = url.split("/")[-1].split(".")[0]
            hit = set(name.split("-")) & wanted
            special = bool(
                re.search(
                    r"pace|overtak|speed|recovery|advantage|mistake|qualifying|fight|analysis|wins|practice|safety|technical|what-the-teams|driver-of-the-day",
                    name,
                )
            )
            brand = bool(
                re.search(
                    r"leclerc|verstappen|hamilton|mclaren|norris|red-bull|mercedes|russell|piastri",
                    name,
                )
            )
            if hit or special:
                articles[url] = (int(date[:4]), bool(hit), brand, special, date)
        time.sleep(0.5)
    return sorted(articles, key=articles.get, reverse=True)


def collect(limit):
    urls = pages()[:limit]
    print(len(urls), urls[:1], flush=True)
    found = {}
    wanted = terms()
    with ThreadPoolExecutor(2) as p:
        for rows, _ in p.map(read, urls):
            for r in rows:
                l = r["line"]
                if wanted.intersection(tokens(l["quote"])):
                    found[l["picture"]] = r
            Path("raceCandidates.json").write_text(json.dumps(list(found.values())))
    print("matches", len(found), flush=True)
    out = []
    for url, r in found.items():
        try:
            get(url)
            out.append(dict(r, file="source/" + sha(url)))
            Path("race2.json").write_text(json.dumps(out))
        except Exception as e:
            if "429" in str(e):
                raise
            print(str(e)[:120])
        time.sleep(0.52)
    print(
        Counter(w for r in out for w in wanted.intersection(tokens(r["line"]["quote"])))
    )


if __name__ == "__main__":
    collect(int(sys.argv[1]))
