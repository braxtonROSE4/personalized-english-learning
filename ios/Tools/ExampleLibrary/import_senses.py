#!/usr/bin/env python3
"""Turn data/senses.jsonl into SQL for the senses table. Existing rows keep their ids.

Usage: python3 -B import_senses.py, then
  wrangler d1 execute english-example-library --remote --file=data/import-senses.sql -y
"""

import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent


def quote(text):
    return "'" + text.replace("'", "''") + "'"


def norm(text):
    return re.sub(r"\s+", " ", text.strip().lower())


def main():
    rows = []
    for line in (HERE / "data/senses.jsonl").read_text().splitlines():
        entry = json.loads(line)
        for rank, sense in enumerate(entry.get("senses", []), 1):
            rows.append(
                f"({quote(norm(entry['word']))}, {rank}, {quote(entry['word'])}, "
                f"{quote(sense['pos'])}, {quote(sense['zh'])}, {quote(sense['en'])})"
            )
    out = []
    for start in range(0, len(rows), 200):
        out.append(
            "INSERT OR IGNORE INTO senses (word, rank, headword, pos, zh, en) VALUES\n"
            + ",\n".join(rows[start : start + 200])
            + ";\n"
        )
    (HERE / "data/import-senses.sql").write_text("".join(out))
    print(len(rows), "senses")


if __name__ == "__main__":
    main()
