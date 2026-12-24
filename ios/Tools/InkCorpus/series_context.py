"""Sample a bounded prefix of a TVQA frame archive. Match the caption interval at 3 fps."""

import argparse
import json
import re
import subprocess
import tarfile
from pathlib import Path

from harvest import clean, good, pair, sha, terms, tokens

TEXT = "https://huggingface.co/datasets/allenai/Molmo2-TVQA/blob/26b689f73ee942349e06944bf746b6c77ae1724b/tvqa_preprocessed_subtitles.jsonl"
ROOT = "https://huggingface.co/datasets/Yuxuan0701/tvqa-frames/resolve/2f549706b392e13377af734b287cced82768cafa/"
SETS = {
    "bbt": ("The Big Bang Theory", "bbt_frames.tar.gz"),
    "friends": ("Friends", "friends_frames.tar"),
}


def cues(text, wanted):
    for num, raw in enumerate(text.splitlines(), 1):
        rec = json.loads(raw)
        clip = rec["vid_name"]
        m = re.fullmatch(r"(?:friends_)?(s\d{2}e\d{2})_seg\d+_clip_\d+", clip)
        if not m:
            continue
        for sub in rec["sub"]:
            q = clean(sub["text"].split(" : ", 1)[-1])
            if (
                q
                and q[0].isupper()
                and q[-1] in ".?!"
                and not q.endswith("...")
                and good(q)
                and len(tokens(q)) >= 4
                and wanted.intersection(tokens(q))
            ):
                mid = (sub["start"] + sub["end"]) / 2
                frame = int(mid * 3) + 1
                if sub["start"] <= (frame - 1) / 3 <= sub["end"] and 1 <= frame <= 300:
                    yield (clip, frame), (m[1].upper(), num, q)


def verify_pair(key, row, raw, index):
    clip, frame = row["line"]["track"].removeprefix("tvqa:").split(":")
    frame = int(frame)
    episode, line, quote = index[(clip, frame)]
    label, archive = SETS[key]
    l = row["line"]
    if not (
        l["track"] == f"tvqa:{clip}:{frame}"
        and l["series"] == label
        and l["episode"] == episode
        and l["title"] == clip
        and l["quote"] == quote
        and l["url"] == TEXT + "#L" + str(line)
        and row["proof"] == TEXT
        and row["archive"] == ROOT + archive
        and row["member"] == f"{key}_frames/{clip}/{frame:05d}.jpg"
        and row["file"] == "frames/" + sha(raw) + ".jpg"
        and l["ms"] == round((frame - 1) * 1000 / 3)
    ):
        raise ValueError("clip and timed subtitle differ")


def sample(key, mb):
    text = Path("tv.jsonl").read_bytes()
    if sha(text) != "00294cbd3c1c4c3842c470307b0397ef842b0ff6d292391542553c7673da4b33":
        raise ValueError("subtitle revision")
    pairs = dict(cues(text, terms()))
    label, archive = SETS[key]
    output = Path("series-" + key + ".json")
    out = []
    (Path("source") / sha(TEXT)).write_bytes(text)
    cmd = [
        "curl",
        "--proto",
        "=https",
        "--proto-redir",
        "=https",
        "-fsSL",
        "--max-time",
        "300",
        "--range",
        f"0-{mb * 1000000 - 1}",
        "--max-filesize",
        str(mb * 1000000),
        ROOT + archive,
    ]
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE)
    try:
        with tarfile.open(fileobj=p.stdout, mode="r|*", bufsize=1048576) as tar:
            for f in tar:
                if not f.isfile() or not 1024 < f.size < 500000:
                    continue
                parts = Path(f.name).parts
                if (
                    len(parts) != 3
                    or parts[0] != key + "_frames"
                    or not re.fullmatch(r"\d{5}.jpg", parts[-1])
                ):
                    continue
                clip = parts[1]
                frame = int(parts[2][:5])
                if (clip, frame) not in pairs:
                    continue
                episode, line, quote = pairs[(clip, frame)]
                buf = tar.extractfile(f).read()
                if not buf.startswith(b"\xff\xd8") or not buf.endswith(b"\xff\xd9"):
                    continue
                file = Path("frames") / (sha(buf) + ".jpg")
                file.write_bytes(buf)
                out.append(
                    pair(
                        label,
                        clip,
                        quote,
                        TEXT + "#L" + str(line),
                        "",
                        round((frame - 1) * 1000 / 3),
                        episode,
                        "tvqa:" + clip + ":" + str(frame),
                        proof=TEXT,
                        file=str(file),
                        member=f.name,
                        archive=ROOT + archive,
                    )
                )
                output.write_text(json.dumps(out))
    except (tarfile.ReadError, EOFError) as e:
        print("end of bounded sample", e)
    finally:
        p.stdout.close()
        status = p.wait()
    print(label, len(out), status, flush=True)
    if status or not out:
        raise RuntimeError("incomplete retrieval")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("show", choices=SETS)
    ap.add_argument("--mb", type=int, default=400)
    args = ap.parse_args()
    if not 1 <= args.mb <= 1000:
        ap.error("sample size must be 1 to 1000 MB")
    sample(args.show, args.mb)
