#!/usr/bin/env python3
"""Fill the library ahead of time for one interest, through the same API a phone uses.

The deployed worker writes, reviews and stores every sentence, so there is one
implementation of the rules. Words already in the library cost no model call, which
makes the job safe to stop and run again.

Usage: python3 -B pregenerate.py <interest> <level> <group>[,<group>] [threads] [limit]
  group is general, ielts, toefl, ai, or topic:<card topic> such as topic:F1
  With --notes in place of the interest, the study note for each word's most common
  meaning is written instead, together with its ordinary sentences.
"""

import concurrent.futures
import json
import sys
import time
from pathlib import Path

from ask import post

LIBRARY = Path(__file__).resolve().parents[2] / "Generated/library.json"
CHUNK = 4


def words(groups):
    library = json.loads(LIBRARY.read_text())
    cards = {i["title"].lower(): i for i in library["items"] if i["id"].startswith("单词/")}
    seen, out = set(), []
    for group in groups:
        if group.startswith("topic:"):
            names = [w for w, i in cards.items() if i.get("topic") == group[6:]]
        else:
            names = [w for w in library["groups"][group] if w in cards]
        for name in names:
            if name not in seen:
                seen.add(name)
                out.append(cards[name]["title"])
    return out


def fill(interest, level, chunk):
    total = {"generated": 0, "calls": 0, "rounds": 0, "unknown": 0}
    body = {"interest": interest, "level": level, "words": [{"word": w} for w in chunk]}
    for _ in range(8):
        try:
            answer, _ = post("pregenerate", "/v1/examples", body)
        except Exception as error:
            total["error"] = type(error).__name__
            time.sleep(5)
            continue
        total["rounds"] += 1
        total["generated"] += answer["generated"]
        total["calls"] += answer["calls"]
        total["unknown"] = sum(w["status"] == "unknown" for w in answer["words"])
        if not any(w["status"] == "pending" for w in answer["words"]):
            total.pop("error", None)
            return total
        if answer["generated"] == 0 and answer["pending"] == 0:
            # Every remaining meaning failed to write in this round; try again a few times.
            time.sleep(2)
    total["unfinished"] = True
    return total


def note(level, chunk):
    total = {"generated": 0, "calls": 0, "rounds": 0, "unknown": 0}
    for word in chunk:
        for attempt in range(3):
            try:
                answer, _ = post("pregenerate", "/v1/lesson", {"word": word, "level": level})
            except Exception as error:
                total["error"] = type(error).__name__
                time.sleep(3)
                continue
            total["calls"] += answer.get("calls", 0)
            total["generated"] += bool(answer.get("calls"))
            total["unknown"] += answer.get("status") == "unknown"
            break
        else:
            total["unfinished"] = True
    return total


def main():
    interest, level, groups = sys.argv[1], sys.argv[2], sys.argv[3].split(",")
    threads = int(sys.argv[4]) if len(sys.argv) > 4 else 8
    names = words(groups)
    if len(sys.argv) > 5:
        names = names[: int(sys.argv[5])]
    chunks = [names[i : i + CHUNK] for i in range(0, len(names), CHUNK)]
    print(len(names), "words in", len(chunks), "requests", flush=True)
    done = generated = calls = unfinished = unknown = 0
    started = time.time()
    with concurrent.futures.ThreadPoolExecutor(threads) as pool:
        work = (lambda c: note(level, c)) if interest == "--notes" else (lambda c: fill(interest, level, c))
        for result in pool.map(work, chunks):
            done += 1
            generated += result["generated"]
            calls += result["calls"]
            unknown += result["unknown"]
            unfinished += bool(result.get("unfinished"))
            if done % 50 == 0:
                print(f"{done * CHUNK} words, {generated} written, {calls} model calls, "
                      f"{unfinished} unfinished requests, {round(time.time() - started)}s", flush=True)
    print(f"finished: {len(names)} words, {generated} written, {calls} model calls, {unknown} words without senses, "
          f"{unfinished} unfinished requests, {round(time.time() - started)}s", flush=True)


if __name__ == "__main__":
    main()
