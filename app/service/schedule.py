"""SQLite is authoritative. Existing users can keep their previous report as a mirror."""
import ctypes,fcntl,time
from collections import defaultdict
from datetime import date,datetime,timedelta,timezone
import recall

MODES=('识义','提取','听辨','发音','换景')
# A study day starts at 4:00 on the Mac's own clock, so practice after midnight belongs to the evening before.
DAY_START_HOUR=4
TODAY=None
REPORT=None
# The Intel runtime in the app is built without time.tzset, so call the system one directly.
tzset=getattr(time,'tzset',None) or ctypes.CDLL(None).tzset

def now():
    tzset() # The service keeps running while the Mac moves to another time zone.
    return datetime.now(timezone.utc)

def study_date(moment,zone,recorded):
    """The day that answers, daily limits and the plan belong to. The iPhone app has the same rule."""
    local=moment.astimezone(zone)
    day=local.date()
    if local.hour<DAY_START_HOUR:day-=timedelta(days=1)
    # Never go back a day after flying west or correcting the clock.
    # Dates further ahead came from a wrong clock and are left out, whatever else was recorded.
    tomorrow=day+timedelta(days=1)
    return tomorrow if str(tomorrow) in recorded else day

def current_day(db):
    return study_date(now(),None,{row[0] for row in db.execute('select distinct day from attempts')})

def initialize(db,folder,selected):
    global START,REPORT,TODAY
    TODAY=current_day(db)
    with db:
        db.execute('create table if not exists schedule_meta(start text not null)')
        row=db.execute('select start from schedule_meta').fetchone()
        if not row:
            # Only the previous desktop build used this fixed calendar.
            legacy=db.execute("select exists(select 1 from attempts) or exists(select 1 from prefs where id='course')").fetchone()[0]
            db.execute('insert into schedule_meta values(?)',('2026-12-14' if legacy else TODAY.isoformat(),))
        START=date.fromisoformat(db.execute('select start from schedule_meta').fetchone()[0])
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

def speaking_plan(keys,first):
    # Only the original speaking course follows the six-day study week.
    room=max(0,2-sum(first.get(k)==TODAY for k in keys))
    return [k for k in keys[:study_day(TODAY)*2] if k not in first][:room]

def validate_goal(goal,today):
    if (not isinstance(goal,dict) or goal.get('mode') not in ('fixed','date')
        or ('reviewLimit' in goal and (type(goal['reviewLimit']) is not int or not 0<=goal['reviewLimit']<=20000))
        or any(type(goal.get(key)) is not int or not 1<=goal[key]<=20000 for key in ('total','daily'))):
        raise ValueError('Invalid vocabulary goal.')
    end=goal.get('end')
    if end=='' and goal['mode']=='fixed':return
    if not isinstance(end,str) or len(end)!=10 or date.fromisoformat(end)<today:
        raise ValueError('Choose today or a later date.')
