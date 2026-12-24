"""Summarize a local iOS window by word, not by individual model requests."""

import argparse
import csv
import json
from collections import Counter, defaultdict
from pathlib import Path


def classify(count, kept, picked, ranked, events):
    if kept:
        return "最终保留"
    if picked:
        return "独立复审淘汰"
    if not count:
        return "图库无候选"
    if not ranked:
        return "排序没有选中"
    if any(t == "SENSE_CHECK" and ok == "true" for t, ok, _ in events):
        return "语义通过后未保存"
    if any(t == "SENSE_CHECK" for t, _, _ in events):
        return "语义交叉核验未通过"
    if any(t == "FINAL_GATE" and ok == "true" for t, ok, _ in events):
        return "验图通过后没有语义结果"
    if any(t == "FINAL_GATE" for t, _, _ in events):
        return "独立验图未通过"
    return "没有进入独立验图"


def summarize(lines, decisions):
    facts = {}
    ranks = {}
    choices = {}
    events = defaultdict(list)
    visual = defaultdict(list)
    picked = set()
    completed = False
    for line in lines:
        parts = line.split(" ", 3)
        tag = parts[0]
        if tag == "SHELF_TERM":
            _, idx, w, pair = parts
            key, n = pair.split()
            if w in facts:
                raise ValueError("multiple runs or duplicate word")
            facts[w] = (int(idx), key, int(n))
        elif tag in ("LINE_HITS", "LINE_CHOICE"):
            _, w, data = line.split(" ", 2)
            (choices if tag == "LINE_HITS" else ranks)[w] = json.loads(data)
        elif tag in ("FINAL_GATE", "SENSE_CHECK"):
            _, key, ok, why = parts
            events[key].append((tag, ok, why))
        elif tag in ("LINE_VISUAL", "LINE_OCR", "LINE_REPEAT"):
            visual[parts[1]].append(tag + " " + " ".join(parts[2:]))
        elif tag == "SHELF_OK":
            picked.add(parts[1])
        elif tag == "SHELF_REPORT":
            completed = True
    if (
        not completed
        or not facts
        or set(decisions) != picked
        or not picked.issubset(facts)
    ):
        raise ValueError("incomplete run or decisions for a different window")
    if not set(ranks).issubset(choices):
        raise ValueError("ranking evidence missing")
    for word, (idx, key, n) in facts.items():
        vote, reason = decisions.get(word, ("", ""))
        if vote and vote not in ("A", "B", "C"):
            raise ValueError("unknown grade")
        ordered = ranks.get(word, [])
        status = classify(n, vote == "A", word in picked, ordered, events[key])
        yield [
            idx + 1,
            word,
            n,
            status,
            ", ".join(choices.get(word, [])),
            ", ".join(ordered),
            " | ".join(visual[word]),
            " | ".join(" ".join(e) for e in events[key]),
            reason,
        ]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    parser.add_argument("grades", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with args.grades.open(encoding="utf-8-sig") as file:
        votes = {}
        for row in csv.DictReader(file):
            w = row["词头"]
            if w in votes or row["最终评级"] not in ("A", "B", "C"):
                raise ValueError("invalid or duplicate decision")
            votes[w] = (row["最终评级"], row["审核意见"])
    rows = list(summarize(args.log.read_text(errors="replace").splitlines(), votes))
    with args.output.open("w", encoding="utf-8-sig") as out:
        writer = csv.writer(out)
        writer.writerow(
            [
                "原词序号",
                "词头",
                "候选数",
                "最远审核阶段",
                "可选来源",
                "已选顺序",
                "逐图初筛记录",
                "独立验图与语义对照",
                "复核意见",
            ]
        )
        writer.writerows(rows)
    print(Counter(r[3] for r in rows))


if __name__ == "__main__":
    main()
