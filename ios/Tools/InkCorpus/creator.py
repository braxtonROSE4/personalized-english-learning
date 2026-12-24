"""Index third-party transcript extracts. YouTube oEmbed gives a COVER only."""

import json
import re
import subprocess
import time
from collections import defaultdict
from pathlib import Path

import pyarrow.parquet as pq
from harvest import get, good, pair, sha, terms, tokens

REV = "03e441aeef2a5bbe51345f4d7ea1ed887653a166"
LINK = f"https://huggingface.co/datasets/ronadin/ishowspeed-streams/resolve/{REV}/data/scenes.parquet"
HASH = "e4f72eb10cc7b051d1ab61db1043c883945c099685f40da27fd10e96316d6a5d"


def extract(path):
    if sha(path.read_bytes()) != HASH:
        raise ValueError("Transcript snapshot changed")
    wanted = terms() - {"speed"}
    choices = defaultdict(dict)
    for chunk in pq.ParquetFile(path).iter_batches(
        columns=["transcript", "video_id", "start_sec", "end_sec", "scene_index"]
    ):
        for row in chunk.to_pylist():
            vid = row["video_id"]
            if not re.fullmatch(r"[a-zA-Z0-9_-]{11}", vid):
                continue
            for s in re.split(r"(?<=[.!?])\s+", row["transcript"] or ""):
                if (
                    not 21 <= len(s) <= 117
                    or not s[0].isupper()
                    or s[-1] not in "?!."
                    or not good(s)
                ):
                    continue
                for word in wanted.intersection(tokens(s)):
                    rank = (
                        int(
                            bool(
                                re.search(
                                    r"\b(he|it|that|this|they)\b", s, re.IGNORECASE
                                )
                            )
                        ),
                        abs(len(tokens(s)) - 9),
                        row["scene_index"],
                    )
                    if vid not in choices[word] or rank < choices[word][vid][0]:
                        choices[word][vid] = (rank, s, row)
    groups = defaultdict(list)
    for w, picks in choices.items():
        for v, (rank, s, row) in sorted(picks.items(), key=lambda p: p[1][0])[:4]:
            groups[v].append((w, s, row))
    print(len(groups), len(choices), flush=True)
    out = []
    for vid, rows in groups.items():
        meta = (
            "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v="
            + vid
            + "&format=json"
        )
        try:
            time.sleep(0.35)
            data = json.loads(get(meta))
            if data["author_name"].lower() not in (
                "livespeedy",
                "ishowspeed",
                "live speedy",
            ):
                continue
            pic = data["thumbnail_url"]
            if pic != f"https://i.ytimg.com/vi/{vid}/hqdefault.jpg":
                continue
            raw = get(pic)
            if len(raw) < 5000:
                continue
        except (ValueError, OSError, subprocess.SubprocessError, KeyError) as exc:
            print(str(exc)[:120], flush=True)
            if "429" in str(exc):
                raise
            continue
        for w, q, row in rows:
            t = row["start_sec"]
            url = f"https://youtu.be/{vid}?t={t}"
            item = pair(
                "iShowSpeed",
                data["title"][:110],
                q,
                url,
                pic,
                t * 1000,
                track="transcript:" + REV + ":" + str(row["scene_index"]),
                word=w,
                file="source/" + sha(pic),
                proof=meta,
            )
            out.append(item)
        Path("creator.json").write_text(json.dumps(out))
    print(
        len(out),
        len({r["line"]["picture"] for r in out}),
        len({r["word"] for r in out}),
    )


if __name__ == "__main__":
    extract(Path("speed.parquet"))


def frame_in_context(track, quote, transcript, delta_ms):
    # A short follow shot must be explicit and must follow the LAST sentence.
    if ":after:" not in track:
        return 0 <= delta_ms < (10000 if track.startswith("player:") else 1)
    return (
        track.startswith("player:" + REV + ":")
        and 10000 <= delta_ms <= 13000
        and track.split(":")[-2] == "after"
        and transcript.rstrip().endswith(quote)
    )


def verify(db, path):
    """Check every quoted fragment against the original video ID, cue and time."""
    blob = path.read_bytes()
    if sha(blob) != HASH:
        raise ValueError("unrecognized transcript source")
    cues = defaultdict(list)
    for entry in db.execute("""SELECT s.id, s.caption, s.sha, e.line, e.proof_hash, e.media, p.data
        FROM source s JOIN evidence e ON e.source=s.id JOIN proof_file p ON e.proof_hash=p.digest
        WHERE s.dataset='Library/iShowSpeed'"""):
        line = json.loads(entry["line"])
        vid = line["url"].split("/")[-1].split("?")[0]
        if line["track"].startswith("capture:"):
            from creator_moments import read_captions, verified_cue

            _, digest, start, end = line["track"].split(":")
            if digest != sha(entry["data"]) or line["picture"]:
                raise ValueError("invalid player evidence")
            source = read_captions(entry["data"].decode(), vid)
            for (word,) in db.execute(
                "SELECT word FROM frame_word WHERE source=?", (entry["id"],)
            ):
                verified_cue(
                    source,
                    int(start),
                    int(end),
                    line["quote"],
                    word,
                    line["ms"] // 1000,
                )
            continue
        publisher = json.loads(entry["data"])
        frame = line["track"].startswith("player:" + REV + ":")
        if (
            not (frame or line["track"].startswith("transcript:" + REV + ":"))
            or publisher["thumbnail_url"]
            != f"https://i.ytimg.com/vi/{vid}/hqdefault.jpg"
            or (not frame and line["picture"] != publisher["thumbnail_url"])
            or (
                frame
                and (line["picture"] or entry["media"] != "capture:" + entry["sha"])
            )
            or line["url"] != f"https://youtu.be/{vid}?t={line['ms'] // 1000}"
            or publisher["author_name"].casefold()
            not in ("ishowspeed", "livespeedy", "live speedy")
        ):
            raise ValueError("unverified creator cover")
        cues[vid, int(line["track"].split(":")[-1])].append(line)
    checked = 0
    for part in pq.ParquetFile(path).iter_batches(
        columns=["video_id", "scene_index", "start_sec", "transcript"]
    ):
        for row in part.to_pylist():
            for line in cues.pop((row["video_id"], row["scene_index"]), []):
                if line["quote"] not in row["transcript"] or not frame_in_context(
                    line["track"],
                    line["quote"],
                    row["transcript"],
                    line["ms"] - 1000 * row["start_sec"],
                ):
                    raise ValueError("mismatched third-party cue")
                checked += 1
    if cues:
        raise ValueError("missing transcript")
    with db:
        db.execute("insert or ignore into proof_file values (?,?)", (HASH, blob))
    print("verified creator cues", checked, flush=True)
