"""Build the public course bundle. No personal data or API credentials."""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
R = ROOT / "resources"
G = ROOT / "ios/Generated"
sys.path[:0] = [str(ROOT / "app/service"), str(ROOT / "scripts")]
import dictionary_data  # noqa: E402
import reading  # noqa: E402
import vocabulary_lists as vocabulary_lists  # noqa: E402


def load(path):
    return json.loads(path.read_text())


def lesson(a):
    return dict(
        id=a["id"],
        kind="reading",
        title=a["title"],
        body=a["body"],
        hint=a["zh"],
        topic=a["topic"],
        words=a["words"],
        prompt=a["prompt"],
        sources=[dict(title=a["source"], url=a["url"])],
        quiz=[
            dict(question=q, choices=c, answer=i, reason=e) for q, c, i, e in a["quiz"]
        ],
    )


def word(k, c):
    dialog = c.get("dialog") or []
    return {
        a: b
        for a, b in dict(
            id=k,
            kind="word",
            title=c["w"],
            body=c.get("z") or next(iter(c["en"]), c["w"]),
            hint=next(iter(c.get("en", [])), None),
            example="\n".join(c.get("ex", [])[:2]),
            topic=c.get("t", "English"),
            opener=c.get("opener") or (dialog[0] if dialog else None),
            reply=dialog[1] if dialog else None,
            tip=c.get("tip") or c.get("usage"),
            credit=c.get("src"),
        ).items()
        if b
    }


def materials(articles):
    cards = load(R / "course.json")
    reading.enrich(cards, articles, R)
    packs = load(R / "study-packs.json")
    for group in ("common", "ai"):
        for w, c in packs[group].items():
            key = "单词/" + w
            if group == "ai" and c.get("ex"):
                cards[key] = {**cards.get(key, {}), **c}
            else:
                cards.setdefault(key, c)
    return cards, packs["groups"]


if __name__ == "__main__":
    G.mkdir(exist_ok=True)
    articles = [
        reading.read(p) for p in sorted((R / "starter").glob("*.json"), reverse=True)
    ]
    cards, groups = materials(articles)
    items = (
        load(Path(__file__).with_name("listening.json"))
        + [lesson(a) for a in articles]
        + [word(k, c) for k, c in cards.items()]
    )
    for a in articles[:2]:
        listening = lesson(a)
        listening.update(id="listen-" + listening["id"], kind="listening")
        items.append(listening)
    (G / "library.json").write_text(
        json.dumps(
            dict(items=items, groups=groups), ensure_ascii=False, separators=(",", ":")
        )
    )
    notices = [
        ROOT / "LICENSE",
        ROOT / "NOTICE",
        ROOT / "app/service/fsrs/LICENSE",
        ROOT / "app/service/fsrs/NOTICE",
        *sorted(R.glob("*.txt")),
    ]
    (G / "Credits.txt").write_text(
        "\n\n".join(p.name + "\n" + p.read_text() for p in notices)
    )
    print("Course entries", len(items))
    db = G / "dictionary.sqlite"
    if not db.exists():
        tmp = db.with_suffix(".partial")
        tmp.unlink(missing_ok=True)
        dictionary_data.restore(tmp)
        tmp.replace(db)
    from word_details import build as build_details
    build_details(G)
