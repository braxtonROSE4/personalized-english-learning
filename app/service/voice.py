"""Local voice for the Listen buttons: ZONOS3-Mini, checked by transcription, saved per text.

Reads one JSON request per line on stdin: {"id":1,"text":"...","voice":"female"|"male"}
Writes JSON lines on the original stdout: {"ready":true}, then per request
{"id":1,"part":"/path.wav"} for each piece and {"id":1,"last":true} or {"id":1,"error":"..."}.
"""
import os, sys
PIPE = os.fdopen(os.dup(1), 'w')          # protocol channel
os.dup2(2, 1)                             # anything a library prints goes to the log
os.environ.setdefault('HF_HUB_OFFLINE', '1')
os.environ.setdefault('HF_HUB_DISABLE_PROGRESS_BARS', '1')
import json, re, hashlib, difflib, time
from pathlib import Path

ROOT = Path(os.environ.get('HOME', str(Path.home()))) / 'Library/Application Support/SikaiEnglish/tts'
CACHE = ROOT / 'cache'
VOICES = {'female': ('savannah', 1.0), 'male': ('wyatt', 0.65)}   # name, gain that levels the two voices
SHORT = 4                                                        # words; short texts need the strict check
def say(**x): PIPE.write(json.dumps(x) + '\n'); PIPE.flush()
def key(voice, text): return hashlib.sha256((voice + '\n' + text).encode()).hexdigest()
def words(s): return re.sub(r"[^a-z0-9' ]", ' ', s.lower()).split()
def finish(s): return s if s[-1] in '.?!"”’)' else s[0].upper() + s[1:] + '.'
def pieces(text, limit=240):
    """Sentences grouped into pieces of at most `limit` characters."""
    out, cur = [], ''
    for part in re.split(r'(?<=[.?!])\s+|\n+', re.sub(r'[ \t]+', ' ', text.strip())):
        part = part.strip()
        if not part: continue
        if cur and len(cur)+len(part)+1>limit:
            out.append(cur);cur=''
        while len(part) > limit:
            cut = part.rfind(', ', 0, limit) + 1 or part.rfind(' ', 0, limit) or limit
            out.append(part[:cut].strip()); part = part[cut:].strip()
        cur = (cur + ' ' + part).strip()
    if cur: out.append(cur)
    return out

managed='--managed' in sys.argv
pack=ROOT/'natural-v1'
if managed:sys.path.insert(0,str(pack/'packages'))
def model(name):
    return str(pack/name) if managed else 'mlx-community/'+name

import numpy as np, soundfile as sf
from mlx_audio.tts.utils import load_model
from mlx_audio.stt.utils import load_model as load_listener
tts = load_model(model('ZONOS3-Mini'))
listener = load_listener(model('parakeet-tdt-0.6b-v2'))
SCRATCH = str(CACHE / f'.check-{os.getpid()}.wav')

def trim(a, sr, head=0.06, tail=0.25):
    frame = int(sr * 0.02); n = len(a) // frame
    if not n: return a
    rms = np.sqrt((a[:n * frame].reshape(n, frame) ** 2).mean(1)); loud = np.where(rms > max(rms.max() * 0.03, 1e-4))[0]
    if not len(loud): return a
    return a[max(0, loud[0] * frame - int(head * sr)): min(len(a), (loud[-1] + 1) * frame + int(tail * sr))]

def make(piece, name, gain):
    """Best take of one piece: (audio, rate, good enough to keep)."""
    text = finish(piece); want = words(piece); short = len(want) <= SHORT
    budget = int(15 * (2.0 + len(text) / 8)) + 12
    best = None; started = time.time()
    for attempt in range(1, 9 if short else 4):
        r = next(tts.generate(text=text, voice=name, seed=100 * attempt + 7, max_tokens=budget))
        a = np.array(r.audio, dtype=np.float32); sf.write(SCRATCH, a, r.sample_rate)
        try: heard = words(listener.generate(SCRATCH).text)
        finally: Path(SCRATCH).unlink(missing_ok=True)
        same = difflib.SequenceMatcher(None, ' '.join(want), ' '.join(heard)).ratio()
        if short: passed = len(heard) == len(want) and same >= 0.6
        else: passed = same >= 0.75 or (same >= 0.6 and 0.8 <= len(heard) / max(1, len(want)) <= 1.25)
        score = (passed, len(heard) <= len(want), same)
        if best is None or score > best[0]: best = (score, a, r.sample_rate)
        if passed or not waiting.empty() or time.time() - started > 9: break
    (passed, not_longer, same), a, sr = best
    a = np.clip(trim(a, sr) * gain, -1, 1)
    return a, sr, passed

def handle(x):
    voice = x.get('voice') if x.get('voice') in VOICES else 'female'; name, gain = VOICES[voice]
    text = str(x.get('text') or '').strip()
    if not text: raise ValueError('Nothing to read')
    folder = CACHE / voice; folder.mkdir(parents=True, exist_ok=True)
    parts, keep = [], True
    chunks = pieces(text)
    for piece in chunks:
        if not waiting.empty(): keep = False; break
        path = folder / (key(voice, piece) + '.wav')
        if not path.is_file() or path.stat().st_size<=44:
            a, sr, good = make(piece, name, gain)
            if not good:
                say(id=x.get('id'),error='check')
                return
            tmp = str(path) + '.part.wav'; sf.write(tmp, a, sr, subtype='PCM_16'); os.replace(tmp, path)
        parts.append(path.name); say(id=x.get('id'), part=str(path), count=len(chunks))
    if keep:                                   # the app reads this list to replay without asking again
        tmp = folder / (key(voice, text) + '.json.part'); tmp.write_text(json.dumps(dict(parts=parts)))
        os.replace(tmp, folder / (key(voice, text) + '.json'))
    say(id=x.get('id'), last=True)

CACHE.mkdir(parents=True, exist_ok=True)
t0 = time.time()                                   # first runs are slow; do them before anyone waits
warm = next(tts.generate(text='Ready.', voice='savannah', seed=7, max_tokens=40)); t1 = time.time()
sf.write(SCRATCH, np.array(warm.audio, dtype=np.float32), warm.sample_rate); listener.generate(SCRATCH); Path(SCRATCH).unlink(missing_ok=True)
print(f'warm-up: voice {t1 - t0:.1f}s, listener {time.time() - t1:.1f}s', file=sys.stderr, flush=True)
say(ready=True)
import queue, threading
waiting = queue.Queue()                              # a newer request stops a long passage between pieces
def read():
    for line in sys.stdin: waiting.put(line)
    waiting.put(None)
threading.Thread(target=read, daemon=True).start()
while (line := waiting.get()) is not None:
    try: x = json.loads(line)
    except ValueError: continue
    if isinstance(x, dict) and x.get('cancel'): continue
    try:
        handle(x)
    except Exception as e:
        print('error', repr(e), file=sys.stderr, flush=True); say(id=x.get('id') if isinstance(x, dict) else None, error=str(e))
