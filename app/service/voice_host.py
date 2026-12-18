"""Lightweight voice control. Only an explicit Natural preference starts inference."""
import sys, os, json, threading, subprocess, queue, hashlib, time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from voice_pack import BASE, CACHE, Pack, LEGACY, remove_folder
os.umask(0o077)
events=queue.Queue()
pack=Pack()
worker=None
state='off'
pending=[]
current=None
when=0
def emit(**x):
    print(json.dumps(x,separators=(',',':')),flush=True)

def pump(pipe,owner):
    try:
        for line in pipe:
            try:events.put((owner,json.loads(line)))
            except ValueError:continue
    finally:events.put((owner,None))

def stop():
    global worker,state,current,pending
    pending=[]
    if current is not None and current>0:emit(id=current,error=True)
    current=None
    if worker is not None and worker.poll() is None:
        worker.terminate()
        try:worker.wait(3)
        except subprocess.TimeoutExpired:worker.kill();worker.wait()
    worker=None
    state='off'

def start():
    global worker,state,when
    if pack.mode!='natural' or not pack.available or worker is not None:return
    args=[sys.executable if pack.installed else str(LEGACY),'-IBu',str(BASE/'voice.py')]
    if pack.installed:args.append('--managed')
    try:
        worker=subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,
            env={**os.environ,'HF_HUB_OFFLINE':'1','HF_HUB_DISABLE_TELEMETRY':'1'})
        state='loading'
        when=time.monotonic()
        threading.Thread(target=pump,args=(worker.stdout,worker),daemon=True).start()
    except OSError:state='failed'

def send(x):
    global state
    try:
        worker.stdin.write(json.dumps(x,ensure_ascii=False)+'\n')
        worker.stdin.flush()
    except (OSError,ValueError):
        stop()
        state='failed'

def cached(voice,text):
    folder=CACHE/voice
    key=hashlib.sha256((voice+'\n'+text).encode()).hexdigest()
    file=folder/(key+'.json')
    try:
        names=json.loads(file.read_text())['parts']
        if not isinstance(names,list) or not names:return
        paths=[folder/name for name in names]
        if all(p.parent==folder and p.suffix=='.wav' and not p.is_symlink() and p.stat().st_size>44 for p in paths):return list(map(str,paths))
    except (ValueError,OSError,KeyError,TypeError):pass

def warm():
    global current,when
    while current is None and state=='ready' and pending:
        item=pending.pop(0)
        if cached(item['voice'],item['text']):continue
        current=-1
        when=time.monotonic()
        send(item)

def control(x):
    global pending,current,when
    cmd=x['command']
    if cmd=='prefetch':
        pending=[]
        if pack.mode=='natural':
            for text in dict.fromkeys(x.get('texts',[])[:15]):
                if isinstance(text,str) and text.strip() and len(text)<=1000:
                    pending.append(dict(id=-1,text=text.strip(),voice='male' if x.get('voice')=='male' else 'female'))
            warm()
        return
    if cmd=='cancel':
        if worker and current is not None and current>0:send({'cancel':True})
        return
    if cmd=='read':
        token=x['id']
        kind='male' if x.get('voice')=='male' else 'female'
        text=x['text'].strip()
        if pack.mode=='natural':
            paths=cached(kind,text)
            if paths:
                emit(id=token,files=paths,last=True)
                return
        if state!='ready' or not text:
            emit(id=token,error=True)
            if state=='loading' and len(text)<=1000:
                pending.insert(0,dict(id=-1,text=text,voice=kind))
            return
        current=token
        when=time.monotonic()
        send(dict(id=token,text=text,voice=kind))
        return
    if cmd=='download':pack.start(lambda:events.put(('installed',{})))
    elif cmd=='pause':
        if pack.state=='downloading':pack.state='pausing';pack.pause.set()
    elif cmd=='clear':
        stop()
        remove_folder(CACHE)
        start()
    elif cmd=='delete':
        if pack.state in ('idle','paused','error'):
            stop()
            pack.discard()
    elif cmd=='system':
        pack.select('system')
        stop()
    elif cmd=='natural':
        pack.select('natural')
        start()
    elif cmd!='status':raise ValueError('unsupported')
    emit(control=x['control'],ok=dict(**pack.status(),worker=state))

def run():
    global state,current,when
    threading.Thread(target=pump,args=(sys.stdin,'in'),daemon=True).start()
    start()
    while True:
        try:owner,x=events.get(timeout=1)
        except queue.Empty:
            if (state=='loading' or current is not None) and time.monotonic()-when>180:
                stop();state='failed'
            continue
        if owner=='in':
            if x is None:break
            try:control(x)
            except Exception:
                if 'control' in x:emit(control=x['control'],error=True)
                elif 'id' in x:emit(id=x['id'],error=True)
        elif owner=='installed':start()
        elif owner is worker:
            if x is None:
                stop();state='failed';continue
            if x.get('ready'):
                state='ready'
                warm()
            elif x.get('id')==current:
                when=time.monotonic()
                if current>0:emit(**x)
                if 'part' not in x:
                    current=None
                    warm()
try:run()
finally:
    pack.pause.set()
    stop()
