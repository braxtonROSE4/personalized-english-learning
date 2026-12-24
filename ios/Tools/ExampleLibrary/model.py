"""Shared DeepSeek client for the offline example-library jobs.

The key comes from the DEEPSEEK_API_KEY environment variable or from the local
env file named in EXAMPLE_LIBRARY_ENV. It is never printed or written to disk.
"""

import json
import os
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROMPTS = json.loads((HERE / "prompts.json").read_text())
MODEL = PROMPTS["model"]
# Official peak prices per million tokens. Off-peak is half.
PRICE = {"hit": 0.006, "miss": 0.30, "out": 1.20}


def key():
    value = os.environ.get("DEEPSEEK_API_KEY", "")
    if value:
        return value
    env = Path(os.environ.get("EXAMPLE_LIBRARY_ENV", Path.home() / "Desktop/interlink/.env.local"))
    for line in env.read_text().splitlines():
        if line.startswith("DEEPSEEK_API_KEY="):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    raise SystemExit("Set DEEPSEEK_API_KEY or EXAMPLE_LIBRARY_ENV.")


KEY = None


def call(system, payload, temperature=0.0, max_tokens=1200):
    """Return (parsed JSON, usage). Retries network and JSON failures."""
    global KEY
    KEY = KEY or key()
    body = json.dumps(
        {
            "model": MODEL,
            "thinking": {"type": "disabled"},
            "temperature": temperature,
            "max_tokens": max_tokens,
            "response_format": {"type": "json_object"},
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": json.dumps(payload, ensure_ascii=False)},
            ],
        }
    ).encode()
    last = None
    for attempt in range(5):
        try:
            request = urllib.request.Request(
                "https://api.deepseek.com/chat/completions",
                data=body,
                headers={"Authorization": "Bearer " + KEY, "Content-Type": "application/json"},
            )
            with urllib.request.urlopen(request, timeout=180) as response:
                data = json.loads(response.read())
            if data["choices"][0].get("finish_reason") == "length":
                raise ValueError("truncated")
            u = data.get("usage", {})
            usage = {
                "hit": u.get("prompt_cache_hit_tokens", 0),
                "miss": u.get("prompt_cache_miss_tokens", u.get("prompt_tokens", 0)),
                "out": u.get("completion_tokens", 0),
            }
            return json.loads(data["choices"][0]["message"]["content"]), usage
        except Exception as error:
            last = error
            time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"model call failed: {type(last).__name__}")


def cost(usage):
    return sum(usage[k] * PRICE[k] for k in PRICE) / 1e6
