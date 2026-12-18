"""Install verified, version-pinned voice files only in this user's private app folder."""
from pathlib import Path
import hashlib, json, os, platform, shutil, threading, time, urllib.request, zipfile

BASE=Path(__file__).resolve().parent
ROOT=Path.home()/'Library/Application Support/SikaiEnglish/tts'
CACHE=ROOT/'cache'
TEMP=ROOT/'downloads'
PACK=ROOT/'natural-v1'
CONFIG=ROOT/'quality'
DATA=json.loads((BASE/'voice-assets.json').read_text())
MAJOR=int((platform.mac_ver()[0] or '0').split('.')[0])
SUPPORTED=MAJOR>=14 and platform.machine()=='arm64'
ASSETS=DATA['models']+[g[str(max((int(i) for i in g if int(i)<=MAJOR),default=min(map(int,g))))] for g in DATA['wheels']]
TOTAL=sum(f['size'] for f in ASSETS)
LEGACY=ROOT/'venv/bin/python'

def previous():
    hub=Path(os.environ.get('HF_HUB_CACHE',Path(os.environ.get('HF_HOME',Path.home()/'.cache/huggingface'))/'hub'))
    if not os.access(LEGACY,os.X_OK):return False
    for f in DATA['models']:
        name,rel=f['path'].split('/',1)
        revision=f['url'].split('/resolve/')[1].split('/')[0]
        if not (hub/('models--mlx-community--'+name)/'snapshots'/revision/rel).is_file():return False
    return True

def size(path):
    try:return path.stat().st_size if path.is_file() else 0
    except OSError:return 0

def remove_folder(path):
    if path.is_symlink():path.unlink()
    elif path.is_dir():shutil.rmtree(path)

def digest(path):
    with path.open('rb') as src:return hashlib.file_digest(src,'sha256').hexdigest()

class Paused(Exception):pass

class Pack:
    def __init__(self):
        ROOT.mkdir(mode=0o700,parents=True,exist_ok=True)
        self.shared=previous()
        self.installed=(PACK/'ready').is_file()
        self.state='paused' if TEMP.is_dir() and not self.installed else 'idle'
        self.bytes=sum(size(TEMP/a['path']) for a in ASSETS) if self.state=='paused' else 0
        self.pause=threading.Event()
        self.thread=None
        try:self.mode=CONFIG.read_text().strip()
        except (OSError,UnicodeError):self.mode='system'
        if not self.available or self.mode!='natural' or not SUPPORTED:self.mode='system'
        self.error=''
    @property
    def available(self):return self.installed or self.shared
    def select(self,mode):
        if mode not in ('natural','system') or mode=='natural' and (not SUPPORTED or not self.available):return
        tmp=CONFIG.with_suffix('.tmp')
        tmp.write_text(mode)
        tmp.replace(CONFIG)
        self.mode=mode
    def status(self):
        return dict(mode=self.mode,installed=self.installed,external=self.shared and not self.installed,
                    available=self.available,supported=SUPPORTED,transfer=self.state,downloaded=self.bytes,
                    total=TOTAL,error=self.error,cache=sum(size(f) for f in CACHE.glob('*/*') if not f.name.startswith('.')))
    def check(self):
        if self.pause.is_set():raise Paused
    def start(self,done):
        if not SUPPORTED or self.installed or (self.thread and self.thread.is_alive()):return
        self.pause.clear()
        self.state='downloading'
        self.error=''
        self.thread=threading.Thread(target=self.install,args=(done,),daemon=True)
        self.thread.start()
    def discard(self):
        if self.thread and self.thread.is_alive():return
        self.select('system')
        remove_folder(TEMP)
        remove_folder(PACK)
        self.state='idle'
        self.installed=False
        self.bytes=0
        self.error=''
    def fetch(self,a):
        path=TEMP/a['path']
        path.parent.mkdir(parents=True,exist_ok=True)
        count=a['size']
        for attempt in range(3):
            self.check()
            try:
                offset=size(path)
                if offset>count:
                    path.unlink()
                    self.bytes-=offset
                    offset=0
                if offset<count:
                    headers={'Range':f'bytes={offset}-'} if offset else {}
                    with urllib.request.urlopen(urllib.request.Request(a['url'],headers=headers),timeout=18) as r:
                        if r.status==206:
                            if not r.headers.get('Content-Range','').startswith(f'bytes {offset}-'):raise OSError('range')
                        elif r.status==200:
                            self.bytes-=offset
                            offset=0
                        else:raise OSError('download')
                        with path.open('ab' if offset else 'wb') as out:
                            while offset<count:
                                self.check()
                                buf=r.read(min(512*1024,count-offset))
                                if not buf:raise OSError('short read')
                                offset+=out.write(buf)
                                self.bytes+=len(buf)
                self.check()
                if digest(path)==a['sha']:return
                self.bytes-=size(path)
                path.unlink()
                raise OSError('checksum')
            except (OSError,EOFError) as exc:
                if attempt==2 or getattr(exc,'errno',0)==28:raise
                self.pause.wait(1+attempt)
    def install(self,done):
        try:
            TEMP.mkdir(exist_ok=True)
            self.bytes=sum(size(TEMP/a['path']) for a in ASSETS)
            if shutil.disk_usage(ROOT).free<TOTAL-self.bytes+800_000_000:
                self.state='error';self.error='disk';return
            for a in ASSETS:self.fetch(a)
            self.check()
            self.state='installing'
            deps=TEMP/'packages'
            remove_folder(deps)
            deps.mkdir()
            for a in ASSETS:
                if not a['path'].endswith('.whl'):continue
                self.check()
                with zipfile.ZipFile(TEMP/a['path']) as z:
                    for name in z.namelist():
                        if Path(name).is_absolute() or '..' in Path(name).parts:raise ValueError('invalid path')
                    z.extractall(deps)
            self.check()
            (TEMP/'ready').write_text('1')
            remove_folder(PACK)
            TEMP.rename(PACK)
            for file in PACK.glob('*.whl'):file.unlink(missing_ok=True)
            self.installed=True
            self.select('natural')
            self.state='idle'
            done()
        except Paused:self.state='paused'
        except Exception as exc:
            self.error='disk' if getattr(exc,'errno',0)==28 else 'download'
            self.state='paused' if self.pause.is_set() else 'error'
