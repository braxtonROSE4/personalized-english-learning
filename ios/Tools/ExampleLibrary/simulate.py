#!/usr/bin/env python3
"""Play learners against the deployed library and report what came from the library.

  week <device> <interest> <level> <days> <words per day>
      A learner's daily word list for several days, one request per day, repeated
      until nothing is pending.
  pair <first device> <first spelling> <second device> <second spelling> <level> <words>
      One learner asks first, a second learner asks for the same words with another
      spelling of the interest.
"""

import json
import random
import statistics
import sys
from pathlib import Path

from ask import post

LIBRARY = Path(__file__).resolve().parents[2] / "Generated/library.json"


def plan(seed, size):
    words = json.loads(LIBRARY.read_text())["groups"]["ielts"]
    random.seed(seed)
    return random.sample(words, size)


def day(device, interest, level, words):
    """Returns per-day totals. The first request tells what was already in the library."""
    total = {"rounds": 0, "seconds": 0.0, "generated": 0, "calls": 0, "first_seconds": 0.0, "first_pending": 0}
    body = {"interest": interest, "level": level, "words": [{"word": w} for w in words]}
    for _ in range(12):
        answer, seconds = post(device, "/v1/examples", body)
        if total["rounds"] == 0:
            total["first_seconds"], total["first_pending"] = seconds, answer["pending"] + answer["generated"]
            total["senses"] = sum(len(w["senses"]) for w in answer["words"]) + answer["pending"]
        total["rounds"] += 1
        total["seconds"] += seconds
        total["generated"] += answer["generated"]
        total["calls"] += answer["calls"]
        if not any(w["status"] == "pending" for w in answer["words"]):
            total["object"] = sum(s["source"] in ("object", "mixed") for w in answer["words"] for s in w["senses"])
            total["all"] = sum(len(w["senses"]) for w in answer["words"])
            total["examples"] = sum(len(s["examples"]) for w in answer["words"] for s in w["senses"])
            break
    return total


def main():
    mode = sys.argv[1]
    if mode == "week":
        device, interest, level, days, size = sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5]), int(sys.argv[6])
        words = plan(7, days * size)
        rows = [day(device, interest, level, words[i * size : (i + 1) * size]) for i in range(days)]
        for n, r in enumerate(rows, 1):
            print(f"day {n}: {r['all']} meanings, {r['generated']} cells written, {r['calls']} model calls, "
                  f"{r['rounds']} requests, {r['seconds']:.1f}s, {r['object']} meanings with sentences set in the interest, "
                  f"{r['examples']} sentences")
        print(f"total: {sum(r['all'] for r in rows)} meanings, {sum(r['generated'] for r in rows)} cells written, "
              f"{sum(r['calls'] for r in rows)} model calls, median first request {statistics.median(r['first_seconds'] for r in rows):.2f}s")
    else:
        a, first, b, second, level, size = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6], int(sys.argv[7])
        words = plan(11, size)
        one = day(a, first, level, words)
        two = day(b, second, level, words)
        for label, r in (("first learner", one), ("second learner", two)):
            print(f"{label}: {r['all']} meanings, {r['generated']} cells written, {r['calls']} model calls, "
                  f"{r['rounds']} requests, {r['seconds']:.1f}s in all, {r['object']} meanings with sentences set in the interest")


if __name__ == "__main__":
    main()
