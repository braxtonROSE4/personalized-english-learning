"""Convert checked YouTube player captures + visible timed captions into private candidates."""

import json
import re
from pathlib import Path

from harvest import good, pair, sha, tokens


def read_captions(body, video):
    rows = body.splitlines()
    if rows[:3] != ["YouTube transcript", "Video ID: " + video, "Language: en"]:
        raise ValueError("unexpected video or language")
    result = []
    for row in rows[4:]:
        m = re.fullmatch(r"\[([0-9:]+)\] (.+)", row)
        if m:
            sec = 0
            for value in m[1].split(":"):
                sec = 60 * sec + int(value)
            result.append((sec, m[2]))
    if not result or result != sorted(result, key=lambda x: x[0]):
        raise ValueError("missing timestamps")
    return result


def verified_cue(cues, start, end, quote, word, frame):
    if (
        not start <= frame <= end
        or end - start > 15
        or word not in tokens(quote)
        or not good(quote)
    ):
        raise ValueError("invalid excerpt")
    words = []
    near = False
    for idx, (sec, text) in enumerate(cues):
        if start <= sec <= end:
            words.extend(tokens(text))
            until = min(sec + 6, cues[idx + 1][0]) if idx + 1 < len(cues) else sec + 4
            if word in tokens(text) and sec - 2 <= frame <= until + 2:
                near = True
    if (
        not near
        or " " + " ".join(tokens(quote)) + " " not in " " + " ".join(words) + " "
    ):
        raise ValueError("caption/word mismatch: " + quote)


def export(root):
    out = []
    for video in json.loads((root / "checked.json").read_text()):
        vid, series, title = video["id"], video["series"], video["title"]
        if not re.fullmatch("[a-zA-Z0-9_-]{11}", vid):
            raise ValueError("video ID")
        data = (root / (vid + ".txt")).read_bytes()
        cues = read_captions(data.decode(), vid)
        proof = "https://www.youtube.com/watch?v=" + vid
        (root / "source" / sha(proof)).write_bytes(data)
        for word, quote, start, end, frames in video["moments"]:
            for sec in frames:
                verified_cue(cues, start, end, quote, word, sec)
                path = "frames/" + vid + "-" + str(sec) + ".jpg"
                raw = (root / path).read_bytes()
                if video["frames"][str(sec)] != sha(raw):
                    raise ValueError("capture changed since review")
                if not raw.startswith(b"\xff\xd8") or len(raw) < 10000:
                    raise ValueError("invalid capture")
                out.append(
                    pair(
                        series,
                        title,
                        quote,
                        "https://youtu.be/" + vid + "?t=" + str(sec),
                        "",
                        sec * 1000,
                        track=f"capture:{sha(data)}:{start}:{end}",
                        proof=proof,
                        word=word,
                        file=path,
                    )
                )
    (root / "captures.json").write_text(json.dumps(out, indent=2))
    return len(out)


if __name__ == "__main__":
    print(export(Path(".")))
