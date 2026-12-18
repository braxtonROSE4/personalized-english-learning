"""SQLite is authoritative. Existing users can keep their previous report as a mirror."""
import fcntl
from collections import defaultdict
from datetime import date,datetime,timedelta,timezone
import recall

MODES=('识义','提取','听辨','发音','换景')
TODAY=datetime.now(timezone(timedelta(hours=8))).date()
REPORT=None

def initialize(db,folder,selected):
    global START,END,REPORT
    with db:
        db.execute('create table if not exists schedule_meta(start text not null)')
        row=db.execute('select start from schedule_meta').fetchone()
        if not row:
            # Only the previous desktop build used this fixed calendar.
            legacy=db.execute("select exists(select 1 from attempts) or exists(select 1 from prefs where id='course')").fetchone()[0]
            db.execute('insert into schedule_meta values(?)',('2026-12-14' if legacy else TODAY.isoformat(),))
        START=date.fromisoformat(db.execute('select start from schedule_meta').fetchone()[0])
        END=START+timedelta(weeks=26,days=-1)
    # Only enabled locally for an existing installation. New Macs never access Desktop.
    marker=folder/'mirror-report'
    if not marker.is_file():return
    try:
        from pathlib import Path
        path=Path(marker.read_text().strip())
        if not path.is_absolute() or path.is_symlink() or path.stat().st_nlink!=1:return
        raw=path.read_text()
        if '| 实测日期 |' not in raw:return
        rows=defaultdict(list)
        for line in raw.split('| 实测日期 |')[-1].splitlines():
            if not line.startswith('| 20'):continue
            day,k,mode,g=[v.strip() for v in line.strip().strip('|').split('|')]
            if k in selected and mode in MODES and g in ('独立','提示','眼熟','不会') and date.fromisoformat(day)<=TODAY:
                rows[k,mode].append((date.fromisoformat(day),g))
        recall.seed(db,rows)
        REPORT=path
    except (ValueError,OSError):return

def mirror(day,key,mode,grade):
    if REPORT is None:return
    try:
        if REPORT.is_symlink() or REPORT.stat().st_nlink!=1:return
        with REPORT.open('r+',encoding='utf-8') as out:
            fcntl.flock(out,fcntl.LOCK_EX)
            text=out.read()
            prefix=f'| {day} | {key} | {mode} |'
            if '| 实测日期 |' not in text or not text.rstrip().endswith('|') or prefix in text:return
            out.seek(0,2)
            out.write(('' if text.endswith('\n') else '\n')+prefix+f' {grade} |\n')
    except OSError:pass

def history(db):
    rows=defaultdict(list)
    for d,k,mode,g in db.execute("select day,k,skill,grade from attempts where source='log' order by day,rowid"):
        rows[k,mode].append((date.fromisoformat(d),g))
    return rows

def study_day(today):
    elapsed=min(147,max(0,(today-START).days+1))
    return elapsed//7*6+min(6,elapsed%7)

def plan(deck,quick,data):
    num=study_day(TODAY)
    first={}
    for (k,mode),seq in data.items():
        if (mode=='识义' if k in quick else mode in ('提取','换景')):
            first[k]=min(first.get(k,TODAY),seq[0][0])
    def queue(keys,limit):
        room=max(0,limit-sum(first.get(k)==TODAY for k in keys))
        return [k for k in keys[:num*limit] if k not in first][:room]
    return queue([k for k in deck[:8064] if k in quick],62),queue([k for k in deck[:8064] if k not in quick],2)
