"""Online translation for text the offline dictionary does not list.

Each request runs on its own thread, so lessons and lookups never wait for the network.
Answers stay in translations.sqlite on this Mac, apart from the study record.
"""
import hashlib
import json
import re
import sqlite3
import threading
import time
import urllib.error
import urllib.request
from contextlib import closing

MAX_TEXT = 5000
MAX_ENTRY = 60
KEEP = 4000


class Translator:
    def __init__(self, folder):
        self.settings = folder/'translator.json'
        self.store = folder/'translations.sqlite'
        self.jobs = {}
        self.count = 0

    def connect(self):
        db = sqlite3.connect(self.store, timeout=5)
        db.execute('create table if not exists answers (id text primary key, data text not null, used real not null)')
        return db

    def service(self):
        """The address and this Mac's credential, or None when the Mac has none."""
        try:
            info = json.loads(self.settings.read_text())
            origin, token = info['origin'], info['token']
        except (OSError, ValueError, KeyError, TypeError):
            return None
        safe = re.fullmatch(r'https://[a-z0-9.-]+|http://127\.0\.0\.1:\d+', origin) and re.fullmatch('[0-9a-f]{64}', token)
        return (origin, token) if safe else None

    def ask(self, text, kind):
        if not isinstance(text, str) or kind not in ('entry', 'passage'):
            raise ValueError('请输入要翻译的文字。')
        text = text.strip()
        if not 1 <= len(text) <= (MAX_ENTRY if kind == 'entry' else MAX_TEXT):
            raise ValueError('文字太长，请分段查询。')
        key = hashlib.sha256((kind+'\n'+text).encode()).hexdigest()
        with closing(self.connect()) as db, db:
            row = db.execute('select data from answers where id=?', (key,)).fetchone()
            if row:
                db.execute('update answers set used=? where id=?', (time.time(), key))
                return json.loads(row[0])
        service = self.service()
        if not service:
            return dict(failed='off')
        for token, job in self.jobs.items():
            if job['key'] == key and job['reply'] is None:
                return dict(token=token)
        self.count += 1
        job = self.jobs[self.count] = dict(key=key, reply=None)
        # A page that was closed never collects its answer. Keep only the latest few.
        for old in list(self.jobs)[:-20]:
            del self.jobs[old]
        threading.Thread(target=self.run, args=(job, service, text, kind), daemon=True).start()
        return dict(token=self.count)

    def poll(self, token):
        job = self.jobs.get(token)
        if not job:
            return dict(failed='error')
        if job['reply'] is None:
            return dict(token=token)
        return self.jobs.pop(token)['reply']

    def run(self, job, service, text, kind):
        try:
            reply = self.fetch(service, text, kind)
            with closing(self.connect()) as db, db:
                db.execute('insert or replace into answers values (?,?,?)',
                           (job['key'], json.dumps(reply, ensure_ascii=False), time.time()))
                db.execute('delete from answers where id not in (select id from answers order by used desc limit ?)', (KEEP,))
        except Exception:
            # The text can be private. Report that it failed, never what was sent.
            reply = dict(failed='error')
        job['reply'] = reply

    def fetch(self, service, text, kind):
        origin, token = service
        request = urllib.request.Request(
            origin+'/v1/text', json.dumps({'as': kind, 'text': text}).encode(),
            {'Content-Type': 'application/json', 'Authorization': 'Bearer '+token, 'User-Agent': 'EnglishPractice/1'})
        direct = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        # A proxy that was switched off leaves its address in the system settings.
        openers = [urllib.request.build_opener(), direct] if urllib.request.getproxies() else [direct]
        for opener in openers:
            try:
                with opener.open(request, timeout=30) as response:
                    reply = json.loads(response.read(400_000))
                break
            except urllib.error.HTTPError:
                raise
            except OSError:
                if opener is openers[-1]:
                    raise
        if not isinstance(reply, dict) or reply.get('kind') not in ('expression', 'text', 'unknown'):
            raise ValueError('Unexpected reply')
        if reply['kind'] == 'text' and not reply.get('translation'):
            raise ValueError('Empty translation')
        return reply
