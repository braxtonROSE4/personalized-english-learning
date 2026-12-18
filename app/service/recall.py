"""One scheduled observation per skill and study day. Retain every attempt."""
from datetime import datetime, time, timezone, date
from fsrs import Scheduler,Card,Rating
from hashlib import sha256
import json
schedule=Scheduler(desired_retention=.9,learning_steps=(),relearning_steps=(),enable_fuzzing=False)
def setup(db):
    db.executescript("""
    create table if not exists attempts(id text primary key, day text, k text, skill text, source text, mark text, correct integer, grade text, rating integer);
    create index if not exists by_day on attempts(day,k,skill);
    create table if not exists memory(k text,skill text,day text,grade text,due text,card text,prior text,rating integer,passes int,primary key(k,skill));
    """)
def evaluate(grade,correct):
    rating=Rating.Again if correct is False or grade in ('不会','提示') else Rating.Good if grade=='独立' else Rating.Hard if correct is True else Rating.Again
    return rating

def observe(db,uid,day,k,skill,src,grade,correct=None,mark=None):
    rating=evaluate(grade,correct)
    if not db.execute('insert or ignore into attempts values(?,?,?,?,?,?,?,?,?)',(uid,day,k,skill,src,mark,correct,grade,int(rating))).rowcount:return
    _,record=project(db,day,k,skill,grade,correct)
    if record:db.execute('insert or replace into memory values(?,?,?,?,?,?,?,?,?)',record)

def project(db,day,k,skill,grade,correct):
    rating=evaluate(grade,correct)
    row=db.execute('select day,card,prior,rating,passes,due from memory where k=? and skill=?',(k,skill)).fetchone()
    passes=0
    prior=None
    if row:
        prev,prior,base,old,passes,due=row
        if day<prev:return due,None
        if day==prev:
            if rating>=old:return due,None
            prior=base
            passes-=int(old==Rating.Good)
    now=datetime.combine(date.fromisoformat(day),time.min,tzinfo=timezone.utc)
    cid=int.from_bytes(sha256((k+'|'+skill).encode()).digest()[:7],'big')
    c=Card.from_json(prior) if prior else Card(card_id=cid,due=now)
    c,_=schedule.review_card(c,rating,now)
    passes=passes+1 if rating==Rating.Good else 0
    due=c.due.date().isoformat()
    return due,(k,skill,day,grade,due,c.to_json(),prior,int(rating),passes)
def seed(db,hist):
    with db:
        known=set(x[0] for x in db.execute("select id from attempts where id like 'log|%'"))
        for (k,m),seq in hist.items():
            for d,g in seq:
                uid='log|%s|%s|%s'%(d,k,m)
                if uid not in known:observe(db,uid,str(d),k,m,'log',g)
def snapshot(db,today,valid):
    skills={}; due=[]; last={};weak=set(); later=None
    for k,m,d,g,n,r,p in db.execute("select k,skill,day,grade,due,rating,passes from memory order by day,rowid"):
        if k not in valid: continue
        skills.setdefault(k,{})[m]=[d,g,n,p]
        last[k]=[d,g,m,n]
        if r!=3:weak.add(k)
        if n<=today:due.append([k,m,n])
        elif not later or n<later:later=n
    done=[list(x) for x in db.execute("select distinct source,k,skill from attempts where day=?",(today,))]
    outcomes={}
    for k,source,d,correct,mark in db.execute("select k,source,day,correct,mark from attempts where correct is not null and source!='miss' order by rowid"):
        task=source.split('/')[-1]
        if task in ('pick','fill','spell'):
            outcomes.setdefault(k,{})[task]=[d,bool(correct),mark]
    return dict(outcomes=outcomes,skills=skills,last=last,weak=sorted(weak),due=sorted(due,key=lambda x:x[2]),upcoming=later,events=done)
