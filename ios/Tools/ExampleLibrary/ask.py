#!/usr/bin/env python3
"""Ask the deployed library for examples, as a phone would. Prints timing and counts.

Usage: python3 -B ask.py <device label> <interest> <level> word [word ...]
"""

import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

HOST = "https://english-example-library.pages.dev"
DEVICES = Path.home() / "Library/Application Support/SikaiEnglish/example-library/devices.json"


def post(label, path, body):
    token = json.loads(DEVICES.read_text())[label]
    request = urllib.request.Request(
        HOST + path,
        data=json.dumps(body).encode(),
        headers={"Authorization": "Bearer " + token, "Content-Type": "application/json", "User-Agent": "english-practice/1.0"},
    )
    started = time.time()
    # A busy moment on the server answers 503; the request is safe to repeat.
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=180) as response:
                return json.loads(response.read()), round(time.time() - started, 2)
        except urllib.error.HTTPError as error:
            if error.code != 503 or attempt == 3:
                raise
            time.sleep(3 * (attempt + 1))


if __name__ == "__main__":
    label, interest, level, *words = sys.argv[1:]
    answer, seconds = post(label, "/v1/examples", {"interest": interest, "level": level, "words": [{"word": w} for w in words]})
    print(f"{seconds}s object={answer['object']} private={answer['private']} generated={answer['generated']} "
          f"model calls={answer['calls']} pending={answer['pending']}")
    for word in answer["words"]:
        for sense in word["senses"]:
            print(f"  {word['word']} [{sense['pos']} {sense['zh']}] {sense['source']}/{sense['fit']} {len(sense['examples'])} examples")
            for example in sense["examples"][:2]:
                print("     ", example["en"], "|", example["zh"])
        if word["status"] != "ready":
            print(f"  {word['word']}: {word['status']}")
