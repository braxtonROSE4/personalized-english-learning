#!/usr/bin/env python3
"""Build the sense table for the built-in word cards.

Each built-in card lists several Chinese meanings and one English definition that
is often a rare meaning. This job asks the model for the one to three meanings a
learner should study and writes data/senses.jsonl, one line per word. Resumable.

Usage: python3 -B build_senses.py [trial|exam|all] [threads]
"""

import concurrent.futures
import json
import re
import sys
import threading
from pathlib import Path

from model import HERE, PROMPTS, call, cost

LIBRARY = HERE.parents[1] / "Generated/library.json"
OUT = HERE / "data/senses.jsonl"
POS = {"n", "v", "adj", "adv", "prep", "conj", "pron", "det", "interj", "phrase", "num", "modal"}
TRIAL = "execute option sharp buck transit disc fashion figure deliver resignation bounty pit lockup straight paddock stagger traction lap undercut session screen harness context window run mitigate".split(" ")
lock = threading.Lock()


def cards(mode):
    library = json.loads(LIBRARY.read_text())
    items = {i["title"].lower(): i for i in library["items"] if i["id"].startswith("单词/")}
    groups = library["groups"]
    exam = set(groups["general"]) | set(groups["ielts"]) | set(groups["toefl"])
    # Cards written for one field state one meaning. Their sense follows the card, not the dictionary.
    curated = {w for w, i in items.items() if i.get("credit") in ("模型编写", "Original practice")}
    if mode == "trial":
        names = [w for w in TRIAL + ["context window"] if w in items]
    elif mode == "exam":
        names = sorted((exam | curated) & items.keys())
    else:
        first = sorted((exam | curated) & items.keys())
        names = first + sorted(items.keys() - set(first))
    for w in names:
        i = items[w]
        yield {
            "word": i["title"],
            "zh": i["body"][:240],
            "en": (i.get("hint") or "")[:240],
            "example": (i.get("example") or "").split("\n")[0][:200],
            "topic": i.get("topic", ""),
            "curated": w in curated,
            # Hand-written cards: their Chinese gloss and English hint are the meaning to teach.
            "trusted": i.get("credit") == "Original practice",
        }


def valid(card, senses):
    if not isinstance(senses, list) or not 1 <= len(senses) <= 3:
        return False
    if (card["curated"] or " " in card["word"]) and len(senses) != 1:
        return False
    for s in senses:
        if not isinstance(s, dict) or s.get("pos") not in POS:
            return False
        zh, en = str(s.get("zh", "")).strip(), str(s.get("en", "")).strip()
        if not re.search(r"[\u4e00-\u9fff]", zh) or len(zh) > 24 or not 2 <= len(en.split()) <= 26:
            return False
    return True


def run(card):
    total = {"hit": 0, "miss": 0, "out": 0}
    for attempt in range(2):
        asked = {k: v for k, v in card.items() if k != "trusted"}
        answer, usage = call(PROMPTS["senses"], asked, 0.0 if attempt == 0 else 0.3, 400)
        for k in total:
            total[k] += usage[k]
        senses = answer.get("senses")
        if valid(card, senses):
            rows = [{"pos": s["pos"], "zh": s["zh"].strip(), "en": s["en"].strip()} for s in senses]
            if card["trusted"] and len(rows) == 1:
                # The model only supplies the part of speech here.
                if len(card["zh"]) <= 24:
                    rows[0]["zh"] = card["zh"].strip()
                if 2 <= len(card["en"].split()) <= 26:
                    rows[0]["en"] = card["en"].strip()
            return {"word": card["word"], "topic": card["topic"], "curated": card["curated"], "senses": rows, "usage": total}
    return {"word": card["word"], "failed": True, "usage": total}


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "trial"
    threads = int(sys.argv[2]) if len(sys.argv) > 2 else 16
    path = HERE / "data/senses-trial.jsonl" if mode == "trial" else OUT
    if mode == "trial":
        path.unlink(missing_ok=True)
    done = set()
    if path.exists():
        done = {json.loads(l)["word"].lower() for l in path.read_text().splitlines() if '"failed"' not in l}
        kept = [l for l in path.read_text().splitlines() if '"failed"' not in l]
        path.write_text("".join(l + "\n" for l in kept))
    todo = [c for c in cards(mode) if c["word"].lower() not in done]
    print(len(todo), "cards", flush=True)
    spent = failed = 0
    with concurrent.futures.ThreadPoolExecutor(threads) as pool, path.open("a") as out:
        for n, future in enumerate(concurrent.futures.as_completed([pool.submit(run, c) for c in todo]), 1):
            try:
                row = future.result()
            except Exception as error:
                failed += 1
                print("error", error, flush=True)
                continue
            spent += cost(row["usage"])
            failed += bool(row.get("failed"))
            with lock:
                out.write(json.dumps(row, ensure_ascii=False) + "\n")
                out.flush()
            if n % 1000 == 0:
                print(n, "done, peak-price cost", round(spent, 3), "failed", failed, flush=True)
    print("finished, peak-price cost", round(spent, 3), "failed", failed, flush=True)


if __name__ == "__main__":
    main()
