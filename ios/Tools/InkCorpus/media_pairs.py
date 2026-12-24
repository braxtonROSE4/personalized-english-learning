import csv
import io
import json
import re
import subprocess
import sys
import tarfile
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from harvest import clean, get, good, pair, sha, terms, tokens


def millis(s):
    a = ([0] + list(map(int, re.split("[.,:]", s))))[-4:]
    return sum(x * y for x, y in zip(a, [3600000, 60000, 1000, 1]))


def track(v):
    try:
        raw = get(v["sub"]).decode("utf-8-sig").replace("\r", "")
    except (OSError, ValueError, subprocess.SubprocessError) as e:
        print(v["sub"], e, flush=True)
        return []
    out = []
    last = 0
    line = ""
    for block in re.split(r"\n\s*\n", raw):
        m = re.search(r"([0-9:,.]+) --> ([0-9:,.]+)[^\n]*\n([\s\S]+)", block)
        if not m:
            continue
        ms = (millis(m[1]) + millis(m[2])) // 2
        q = clean(re.sub("<[^>]+>", "", m[3]))
        if not q:
            continue
        if not line or ms - last > 5500 or len(line) > 180:
            line = ""
            mapping = {}
        last = ms
        for s in re.split(r"(?<=[?!.])\s+", q):
            line = (line + " " + s).strip()
            for w in wanted.intersection(tokens(s)):
                mapping[w] = ms
            if line[-1] in ".!?":
                if good(line) and line[0].isupper():
                    for w, t in mapping.items():
                        cl = v["category"] == "Live tech"
                        url = v["url"] + ("#t=" if cl else "?t=") + str(t // 1000)
                        out.append(
                            pair(
                                "Live tech" if cl else "CS50",
                                v["title"],
                                line,
                                url,
                                "",
                                t,
                                track=v["sub"],
                                proof=v["sub"],
                                video=v["media"],
                                word=w,
                            )
                        )
                line = ""
                mapping = {}
    return out


def videos():
    data = json.loads(Path(__file__).with_name("video-sources.json").read_text())
    rows = {}
    count = Counter()
    with ThreadPoolExecutor(4) as p:
        sets = list(p.map(track, data))
    found = sorted(
        (r for part in sets for r in part),
        key=lambda r: (
            abs(len(tokens(r["line"]["quote"])) - 10),
            sha(r["line"]["quote"]),
        ),
    )
    for r in found:
        k = (r["line"]["series"], r["word"])
        if count[k] >= 2 or r["line"]["url"] in rows:
            continue
        count[k] += 1
        rows[r["line"]["url"]] = r
    for r in rows.values():
        r["file"] = "frames/" + sha(r["line"]["url"]) + ".jpg"
    for name, label in [("liveShots", "Live tech"), ("tubeShots", "CS50")]:
        Path(name + ".json").write_text(
            json.dumps([r for r in rows.values() if r["line"]["series"] == label])
        )
    print("video", Counter(r["line"]["series"] for r in rows.values()), flush=True)


def images():
    count = Counter()
    rows = []
    for name in ["race", "meme", "shows"]:
        data = json.loads(Path(name + ".json").read_text())
        for r in sorted(
            data,
            key=lambda r: (
                abs(len(tokens(r["line"]["quote"])) - 9),
                sha(r["line"]["quote"]),
            ),
        ):
            x = r["line"]
            ts = wanted.intersection(tokens(x["quote"]))
            if name == "shows" and not any(count[(x["series"], w)] < 3 for w in ts):
                continue
            for w in ts:
                count[x["series"], w] += 1
            rows.append(r)

    def one(r):
        pic = r["line"]["picture"]
        time.sleep(0.45)
        try:
            get(pic)
            return dict(r, file="source/" + sha(pic))
        except (OSError, ValueError, subprocess.SubprocessError) as e:
            if "429" in str(e):
                raise
            print(str(e)[:105], flush=True)

    with ThreadPoolExecutor(3) as p:
        goodrows = []
        for r in p.map(one, rows):
            if r:
                goodrows.append(r)
            if len(goodrows) % 25 == 0:
                Path("still.json").write_text(json.dumps(goodrows))
        Path("still.json").write_text(json.dumps(goodrows))
    print("images", Counter(r["line"]["series"] for r in goodrows))


def friends():
    source = "https://raw.githubusercontent.com/declare-lab/MELD/master/data/MELD/train_sent_emo.csv"
    texts = {}
    for i, r in enumerate(csv.DictReader(io.StringIO(get(source).decode("utf-8-sig")))):
        q = clean(r["Utterance"])
        if (
            good(q)
            and q[:1].isupper()
            and q[-1] in ".!?"
            and wanted.intersection(tokens(q))
        ):
            name = f"dia{r['Dialogue_ID']}_utt{r['Utterance_ID']}"
            url = (
                "https://github.com/declare-lab/MELD/blob/master/data/MELD/train_sent_emo.csv#L"
                + str(i + 2)
            )
            ep = f"S{int(r['Season']):02}E{int(r['Episode']):02}"
            texts[name] = pair(
                "Friends",
                r["Speaker"],
                q,
                url,
                "",
                millis(r["StartTime"]),
                ep,
                name,
                proof=source,
                file="frames/" + name + ".jpg",
            )
    out = []
    with tarfile.open("MELD.tar.gz", mode="r|gz") as a:
        for x in a:
            if x.name != "MELD.Raw/train.tar.gz":
                continue
            with tarfile.open(fileobj=a.extractfile(x), mode="r|gz") as b:
                for y in b:
                    k = Path(y.name).stem
                    if k not in texts or not y.isfile() or y.size > 14000000:
                        continue
                    r = texts[k]
                    target = Path(r["file"])
                    if not target.exists():
                        raw = b.extractfile(y).read()
                        clip = Path("frames") / (k + ".tmp.mp4")
                        clip.write_bytes(raw)
                        v = subprocess.run(
                            [
                                "ffmpeg",
                                "-nostdin",
                                "-loglevel",
                                "error",
                                "-protocol_whitelist",
                                "file,pipe",
                                "-i",
                                str(clip),
                                "-frames:v",
                                "1",
                                "-q:v",
                                "2",
                                "-f",
                                "image2pipe",
                                "-vcodec",
                                "mjpeg",
                                "pipe:1",
                            ],
                            input=raw,
                            check=False,
                            capture_output=True,
                        )
                        clip.unlink()
                        if v.returncode or len(v.stdout) < 2048:
                            continue
                        target.write_bytes(v.stdout)
                    out.append(r)
                    if len(out) % 10 == 0:
                        Path("friends.json").write_text(json.dumps(out))
            break
    Path("friends.json").write_text(json.dumps(out))
    print("friends", len(out))


if __name__ == "__main__":
    wanted = terms()
    Path("frames").mkdir(exist_ok=True)
    {"videos": videos, "images": images, "friends": friends}[sys.argv[1]]()
