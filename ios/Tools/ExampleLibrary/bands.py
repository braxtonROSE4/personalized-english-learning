#!/usr/bin/env python3
"""Check that the three level bands really differ in difficulty.

Asks the deployed library for the same words at A2, B1 and C1 for one interest,
then compares sentence length and how rare the other words in each sentence are,
using the frequency ranks of the built-in dictionary.

Usage: python3 -B bands.py <interest> <number of words>
"""

import json
import random
import re
import sqlite3
import statistics
import sys
from pathlib import Path

from ask import post

GENERATED = Path(__file__).resolve().parents[2] / "Generated"


def main():
    interest, size = sys.argv[1], int(sys.argv[2])
    library = json.loads((GENERATED / "library.json").read_text())
    random.seed(20261224)
    words = random.sample(library["groups"]["ielts"], size)
    db = sqlite3.connect(f"file:{GENERATED / 'dictionary.sqlite'}?mode=ro", uri=True)
    rank = {w: f for w, f in db.execute("select word, freq from terms where freq > 0")}
    rows = {}
    for level in ("A2", "B1", "C1"):
        lengths, ranks, rare, count = [], [], 0, 0
        for start in range(0, len(words), 4):
            body = {"interest": interest, "level": level, "words": [{"word": w} for w in words[start : start + 4]]}
            for _ in range(6):
                answer, _ = post("pregenerate", "/v1/examples", body)
                if not any(w["status"] == "pending" for w in answer["words"]):
                    break
            for word in answer["words"]:
                for sense in word["senses"][:1]:
                    for example in sense["examples"]:
                        if example["general"]:
                            continue
                        # Names and the object's own terms start with a capital or are missing
                        # from the frequency list, so they are left out of the comparison.
                        tokens = [t for t in re.findall(r"(?<![A-Za-z'])[a-z]+(?![A-Za-z'])", example["en"][1:])]
                        others = [rank[t] for t in tokens if t != word["word"].lower() and rank.get(t, 10**9) <= 60000]
                        if len(others) < 3:
                            continue
                        count += 1
                        lengths.append(len(example["en"].split()))
                        ranks.append(statistics.median(others))
                        rare += sum(r > 3000 for r in others) / len(others)
        rows[level] = (count, statistics.mean(lengths), statistics.mean(ranks), 100 * rare / max(1, count))
        print(f"{level}: {count} sentences, {rows[level][1]:.1f} words each, "
              f"mean of each sentence's median word rank {rows[level][2]:.0f}, "
              f"{rows[level][3]:.1f}% of the other words are outside the 3000 most common", flush=True)


if __name__ == "__main__":
    main()
