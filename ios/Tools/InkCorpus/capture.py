"""Attach a reviewed visible player screenshot to one indexed 10s caption.
The operator checks player time, on-screen speech and subject. This importer
checks the published ID, stored transcript and bytes. It never relabels covers.
"""

import argparse
import io
import json
import re
from pathlib import Path

import pyarrow.parquet as pq
from corpus import HOME, Families, database, put, sha, tokens
from creator import HASH, REV, frame_in_context, verify
from harvest import get, good, pair
from PIL import Image
from shelf import setup


def checked_line(vid, second, quote, word, transcript, follow):
    """Import a checked moment even when the video's cover never entered the corpus."""
    if (
        sha(transcript.read_bytes()) != HASH
        or not good(quote)
        or word not in tokens(quote)
    ):
        raise ValueError("unverified quotation")
    proof = (
        "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v="
        + vid
        + "&format=json"
    )
    data = get(proof)
    publisher = json.loads(data)
    if (
        publisher["author_name"].casefold()
        not in ("ishowspeed", "livespeedy", "live speedy")
        or publisher["thumbnail_url"] != f"https://i.ytimg.com/vi/{vid}/hqdefault.jpg"
    ):
        raise ValueError("unknown channel")
    hits = []
    for part in pq.ParquetFile(transcript).iter_batches(
        columns=["video_id", "start_sec", "scene_index", "transcript"]
    ):
        for r in part.to_pylist():
            if r["video_id"] != vid or quote not in (r["transcript"] or ""):
                continue
            n = int(r["scene_index"])
            track = "player:" + REV + (":after:" if follow else ":") + str(n)
            if r["start_sec"] == 10 * n and frame_in_context(
                track, quote, r["transcript"], 1000 * (second - 10 * n)
            ):
                hits.append(track)
    if len(hits) != 1:
        raise ValueError("no unique checked transcript")
    line = pair(
        "iShowSpeed",
        publisher["title"][:110],
        quote,
        f"https://youtu.be/{vid}?t={second}",
        "",
        second * 1000,
        track=hits[0],
    )["line"]
    return {
        "proof": proof,
        "proof_hash": sha(data),
        "data": data,
        "sha": sha(get(publisher["thumbnail_url"])),
    }, line


def attach(db, file, word, transcript, quote=None, follow=False):
    setup(db)
    match = re.fullmatch(r"([A-Za-z0-9_-]{11})-(\d{1,6})\.jpg", file.name)
    if not match:
        raise ValueError("expected videoID-seconds.jpg")
    vid, second = match[1], int(match[2])
    target = f"https://youtu.be/{vid}?t="
    candidates = []
    for row in db.execute(
        """SELECT s.sha, e.line, e.proof, e.proof_hash
           FROM source s JOIN evidence e ON e.source=s.id
           WHERE s.dataset='Library/iShowSpeed'"""
    ):
        line = json.loads(row["line"])
        if (
            line["url"].startswith(target)
            and line["track"].startswith("transcript:")
            and line["ms"] <= second * 1000 < line["ms"] + 10000
            and word in tokens(line["quote"])
        ):
            candidates.append((row, line))
    if quote:
        candidates = [checked_line(vid, second, quote, word, transcript, follow)]
    elif follow:
        raise ValueError("follow shot requires checked quote")
    if len(candidates) != 1:
        raise ValueError("no unique cue at that time")
    row, line = candidates[0]
    raw = file.read_bytes()
    digest = sha(raw)
    if digest == row["sha"]:
        raise ValueError("cover is not a player capture")
    with Image.open(io.BytesIO(raw)) as im:
        if im.format != "JPEG" or im.width < 640 or im.height < 360:
            raise ValueError("low resolution")
        im.verify()
    line.update(
        ms=second * 1000,
        url=target + str(second),
        picture="",
        track=line["track"].replace("transcript:", "player:", 1),
    )
    verify(db, transcript)
    with db:
        if quote:
            db.execute(
                "INSERT OR IGNORE INTO proof_file VALUES(?,?)",
                (row["proof_hash"], row["data"]),
            )
        origin = "player:" + sha(json.dumps(line, sort_keys=True) + digest)
        i = put(
            db,
            Families(db),
            raw,
            origin,
            "Library/iShowSpeed",
            "private-evaluation",
            line["url"],
            line["quote"],
        )
        db.execute(
            "INSERT OR IGNORE INTO evidence VALUES(?,?,?,?,?)",
            (i, json.dumps(line), row["proof"], row["proof_hash"], "capture:" + digest),
        )
        db.execute("INSERT OR IGNORE INTO frame_word VALUES(?,?)", (i, word))
    print(line["url"], word, digest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("file", type=Path)
    parser.add_argument("word")
    parser.add_argument("--transcript", type=Path, required=True)
    parser.add_argument(
        "--checked-visible-frame-and-caption", action="store_true", required=True
    )
    parser.add_argument("--quote")
    parser.add_argument("--following-shot", action="store_true")
    args = parser.parse_args()
    attach(
        database(HOME),
        args.file,
        args.word,
        args.transcript,
        args.quote,
        args.following_shot,
    )
