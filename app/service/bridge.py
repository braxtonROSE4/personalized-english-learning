"""Local study service."""
import sys, os, sqlite3, json, re
from pathlib import Path
os.umask(0o077)
folder=Path.home()/'Library'/'Application Support'/'SikaiEnglish'
res=Path(__file__).resolve().parent
sys.path.insert(0,str(res))
from reading import feed, enrich
import recall, uuid, hashlib
import vocabulary_lists as lists
import materials, study_packs, study_sentences
from learning import Library, Tutor
from translator import Translator
lex=json.loads((res/'lex.json').read_text())
folder.mkdir(mode=0o700,parents=True,exist_ok=True)
db=sqlite3.connect(folder/'study.sqlite')
db.execute('create table if not exists prefs (id text primary key, value text not null)')
lists.setup(db)
materials.setup(db)
def save(k,v):
    with db:
        db.execute('insert or replace into prefs values (?,?)',(k,json.dumps(v,ensure_ascii=False)))
# Keep recent questions separate from scheduling. Seed existing installations from graded attempts.
HISTORY_LIMIT=200
def recent_study():
    return [dict(k=k,day=d,source=src,skill=skill,mark=mark,correct=correct)
            for k,d,src,skill,mark,correct in db.execute('''
              select k,day,source,skill,mark,correct from attempts
              where source not in ('miss','word','log','library')
              order by rowid desc limit ?''',(HISTORY_LIMIT,))]
def prefs():
    values={k:json.loads(v) for k,v in db.execute('select * from prefs')}
    if 'recentStudy' not in values:values['recentStudy']=recent_study()
    return values
def remember(p,entry):
    put('recentStudy',[entry]+p['recentStudy'][:HISTORY_LIMIT-1])
import schedule as m
catalog=json.loads((res/'course.json').read_text())
deck=[k for k,v in catalog.items() if not v.get('extra')]
selected=set(catalog)
quick={k for k in deck[:8064] if catalog[k]['quick']}
oral=set(deck[:8064])-quick
library=Library(db,deck,lex)
tutor=Tutor()
translator=Translator(folder)
recall.setup(db)
study_sentences.setup(db)
m.initialize(db,folder,selected)
cards={}
def report():
    hist=m.history(db)
    first={};days={}; today=str(m.TODAY); studied=[]
    for (k,mode),seq in hist.items():
        if k not in selected:continue
        for d,g in seq:
            day=days.setdefault(d.isoformat(),[0,0])
            day[0]+=1
            day[1]+=int(g=='独立')
            if str(d)==today:studied.append([k,mode,g])
        if k in quick and mode=='识义' or k in oral and mode in ('提取','换景'):
            first[k]=min(first.get(k,m.TODAY),seq[0][0])
    speaking=m.speaking_plan([k for k in deck[:8064] if k in oral],first)
    # Count a word once across collections and the old Extra words page. A review
    # or a second copy of a formal answer must never use another new-word slot.
    studied_words={}
    for k,src,day in db.execute("""
        select k,source,min(day) from attempts a where skill='识义'
        and source in ('log','q','focus','more','list','pack')
        and (source!='log' or not exists (
            select 1 from attempts b where b.day=a.day and b.k=a.k and b.skill=a.skill and b.source='due'
        )) group by k,source
    """):
        if src=='log' and k not in quick:continue
        if k.startswith('单词/') or cards.get(k,{}).get('builtIn') or cards.get(k,{}).get('custom')=='word':
            studied_words[k]=min(day,studied_words.get(k,day))
    # A scheduled answer can appear both in the practice session and the imported log.
    activity=dict(db.execute("""
        select a.day,count(*) from attempts a
        where a.source!='word' and (a.source!='log' or not exists (
            select 1 from attempts b where b.day=a.day and b.k=a.k and b.skill=a.skill
            and (b.source in ('due','q','o') or b.source like 'due/%')
        )) group by a.day
    """))
    return dict(date=today,days=days,studied=studied,o=speaking,
        ocount=len(oral&first.keys()),vocabulary_tested=len(studied_words),activity=activity,
        newWordsToday=[k for k,d in studied_words.items() if d==today],
        # A paired iPhone keeps its own uppercase attempt ids. The Mac's are lowercase.
        phoneWords=[k for k, in db.execute("select distinct k from attempts where day=? and id=upper(id) and (source in ('due','q','focus','more','list','pack') or source like 'due/%')",(today,))],
        sentences=study_sentences.upcoming(db,cards),
        **recall.snapshot(db,today,cards))
def put(k,v):
    db.execute('insert or replace into prefs values (?,?)',(k,json.dumps(v,ensure_ascii=False)))
def sentence_id(parent,line):
    return 'usage/'+hashlib.sha256((parent+'|'+line.casefold()).encode()).hexdigest()[:32]
def preview(x):
    day=str(m.TODAY)
    k=x['k']
    if k not in cards:raise ValueError('Unknown word')
    mode=x['mode']
    if x.get('line') and not cards[k].get('usageCard'):
        k=sentence_id(k,x['line'])
        mode='句式'
    return [recall.project(db,day,k,mode,g,x.get('correct'))[0] for g in ('独立','眼熟','不会')]
def study(x):
    k,mode,src=x['k'],x['mode'],x['source']
    parent=k
    sentence=x.get('sentence')
    newcard=None
    if sentence:
        line=sentence['line']
        answer=sentence['answer']
        if not isinstance(line,str) or not isinstance(answer,str) or not answer.strip() or not line.strip() or len(line)>4000 or answer.casefold() not in line.casefold():raise ValueError('Invalid sentence')
        k=sentence_id(parent,line)
        mode='句式'
        original=cards[parent]
        newcard=dict(w=answer,ex=[line],t='Sentence patterns',en=original['en'][:1],z=original['z'],parent=parent,usageCard=True,exam='Context',quick=True,src=original['src'],url=original.get('url'),title=original.get('title'),pattern=original.get('pattern'))
    # An answer counts for the day it is given, even from a page that still shows the day before.
    mark=x['mark']; correct=x.get('correct'); day=str(m.TODAY)
    if (k not in cards and not newcard) or mode not in (*m.MODES,'句式','选择','搭配','填空','听写','口语表达'):raise ValueError('Invalid exercise')
    grade={'Familiar':'独立','Unfamiliar':'眼熟','Unknown':'不会'}[mark]
    if correct is False:grade='不会'
    uid=str(uuid.UUID(x['uid']))
    if db.execute('select 1 from attempts where id=?',(uid,)).fetchone():return dict(stats=report(),prefs=prefs())
    p=prefs()
    # A page that still shows the day before follows its own plan. The stored plan may already be for today.
    behind=x.get('date')!=day
    course=x.get('course') if behind else p.get('course')
    # Bonus speaking prompts use practice words outside the formal oral queue.
    bonus=src=='o' and (course or {}).get('bonusSpeak') and (k not in oral or p.get('builtin','original')!='original')
    official=src in ('due','q','o') and not bonus and k in selected and mode in m.MODES
    if official and not behind:
        st=report()
        scheduled = (src=='due' and any(row[:2]==[k,mode] for row in st['due']) or
                     src=='q' and mode=='识义' and k in quick
                     and k in p.get('course',{}).get('tasks',{}).get('focus',[])
                     and '识义' not in st['skills'].get(k,{}) or
                     src=='o' and mode=='提取' and k in st['o'])
        if not scheduled:
            return dict(stats=st,prefs=p,rescheduled=True)
    with db:
        task=x.get('task')
        if src in ('due','free') and task in ('pick','fill','spell'):
            src+='/'+task
        recall.observe(db,uid,day,k,mode,src,grade,correct,mark)
        study_sentences.record(db,uid,x.get('shown'))
        if official:
            recall.observe(db,f'log|{day}|{k}|{mode}',day,k,mode,'log',grade)
        if src not in ('miss','library'):
            entry=dict(k=k,day=day,source=src,skill=mode,mark=mark,correct=correct)
            for field in ('guess','prompt','label','example','meaning'):
                value=x.get(field)
                if isinstance(value,str):entry[field]=value[:2000]
            remember(p,entry)
        pref=p.get(k,{})
        if newcard:pref['sentence']=newcard
        if x.get('wordMark') and (newcard or cards[k].get('usageCard')):
            if not newcard:parent=cards[k]['parent']
            wm=x['wordMark']
            wg={'Unknown':'不会','Unfamiliar':'眼熟','Familiar':'独立'}[wm]
            recall.observe(db,uid+'-word',day,parent,'识义','word',wg,None,wm)
            wordpref=dict(p.get(parent,{}),mark=dict(date=day,value=wm))
            if wg!='独立':wordpref['noted']=day
            put(parent,wordpref)
        if src=='miss':
            pref['miss']=dict(date=day,guess=x.get('guess','')[:500])
        else:pref['mark']=dict(date=day,value=mark)
        if grade!='独立':pref['noted']=day
        if 'note' in x:pref['note']=str(x['note'])[:4000]
        put(k,pref)
        errors=set(p.get('errors',[]))
        if grade!='独立':errors.add(k)
        elif correct is True:errors.discard(k)
        put('errors',sorted(errors))
        # A page that still shows the day before must not replace today's plan.
        for field in ('drill','course'):
            if field in x and not behind:put(field,x[field])
    if official:m.mirror(day,k,mode,grade)
    if newcard:cards[k]=newcard
    return dict(stats=report(),prefs=prefs(),updated=k)
def call(x):
    action=x['action']
    today=m.TODAY=m.current_day(db)
    global cards
    if action in ('previewMaterial','importMaterial'):
        try:
            return materials.handle(db,x,today,lambda: feed(folder)['articles'])
        except materials.Problem as e:
            raise ValueError(e.zh if x.get('language')=='zh-CN' else str(e))
    if action=='examplePool':
        import dictionary
        text=x.get('text')
        if not isinstance(text,str) or not 1<=len(text)<=120:return []
        return dictionary.example_pool(' '.join(text.lower().split()))
    if action=='dictionary':
        import dictionary
        return dictionary.lookup(x.get('text'))
    if action=='chinese':
        import dictionary
        return dictionary.chinese(x.get('text'))
    if action=='translate':return translator.ask(x.get('text'),x.get('as'))
    if action=='translated':return translator.poll(x.get('token'))
    if action=='pairedStatus':
        status=folder.parent/'EnglishPractice'/'PairedSync'/'status.json'
        if not status.is_file():return None
        try:
            info=json.loads(status.read_text())
            revision=db.execute("select value from prefs where id='pairedRevision'").fetchone()
            return dict(revision=json.loads(revision[0]) if revision else None,
                        at=info['at'],state=info.get('state','offline'))
        except (OSError,ValueError,KeyError):return None
    if action=='listRevision':return lists.revision(db)
    if action=='deleteList':return lists.remove(db,x['id'])
    if action=='capture':
        response=library.capture(x)
        if response['card']:cards[response['key']]=response['card']
        return response
    if action=='testAgent':return tutor.test(x['provider'])
    if action=='agents':return tutor.detect()
    if action=='checkAgent':return tutor.check(x['provider'])
    if action=='chooseAgent':
        provider=x['provider']
        if provider not in ('codex','claude','dsh','manual'):raise ValueError('Choose an assistant.')
        save('assistantProvider',provider)
        return True
    if action=='ask':
        provider=prefs().get('assistantProvider')
        if not provider or provider!=x.get('provider'):raise ValueError('Choose an assistant.')
        return tutor.ask(x)
    if action=='poll':return tutor.poll(x['token'])
    if action=='cancel':return tutor.cancel(x['token'])
    if action=='choosePack':
        return study_packs.switch(db,prefs(),x['id'],put,str(today))
    if action=='feed':return feed(folder)
    if action=='day':return str(today)
    if action=='load':
        p=prefs()
        with db:
            for id,v in p.items():
                if isinstance(v,dict) and v.get('mark',{}).get('value') in ('Unfamiliar','Unsure','Unknown') and not v.get('noted'):
                    v['noted']=v['mark']['date']
                    put(id,v)
        reading=feed(folder)
        cards={**{k:v.copy() for k,v in catalog.items()},**library.cards(p)}
        enrich(cards,reading['articles'],res)
        cards.update({k:v['sentence'] for k,v in p.items() if k.startswith('usage/') and v.get('sentence')})
        # Use the adjective in “a concrete example”, including saved sentence cards.
        for card in cards.values():
            if card.get('w')=='concrete' and any('concrete example' in line.lower() for line in card.get('ex',[])):
                card['en']=['specific and based on real details']
        personal=materials.readings(db)
        fresh=(not db.execute('select 1 from vocabulary_lists').fetchone() and not personal and set(p)=={'recentStudy'} and not p['recentStudy']
               and not db.execute('select 1 from attempts limit 1').fetchone())
        if fresh:
            p['builtin']='general'
            save('builtin','general')
        packs=study_packs.attach(db,cards,p,p.get('builtin','original'))
        vocabulary_lists=lists.attach(db,cards)
        library.words.update({lists.identity(c['w']):k for k,c in cards.items() if k.startswith('单词/')})
        st=report()
        with db:
            for k in st['weak']:
                if k in cards and not p.get(k,{}).get('noted'):
                    p.setdefault(k,{})['noted']=st['last'][k][0]
                    put(k,p[k])
        return dict(cards=cards,quickWords=[k for k in deck if k in quick],prefs=p,stats=st,reading=reading,personalReading=personal,lists=vocabulary_lists,packs=packs,fresh=fresh)
    if action=='preview':return preview(x)
    if action=='study':return study(x)
    if action=='repeat':return dict(line=study_sentences.repeat(db,cards,x['k']),next=study_sentences.upcoming(db,cards).get(x['k']))
    if action=='saveWordGoal':
        if x.get('date')!=str(today):raise ValueError("It is a new day. Please reload.")
        m.validate_goal(x['goal'],today)
        with db:
            db.execute('BEGIN IMMEDIATE')
            if 'revision' in x and prefs().get('pairedRevision')!=x['revision']:
                raise ValueError("Progress changed on iPhone. Refresh and reopen the plan.")
            put('wordGoal',x['goal'])
            put('course',x['course'])
        return True
    if action=='save':
        k=x['key']
        if isinstance(k,str) and k.startswith('clip/'):
            old=db.execute('select value from prefs where id=?',(k,)).fetchone()
            if not old:raise ValueError('Unknown entry')
            v=x['val']
            v['capture']=json.loads(old[0])['capture']
            save(k,v)
            return True
        if k=='uiLanguage' and x['val'] not in ('en','zh-CN'):raise ValueError('Unknown language')
        if k=='voice' and x['val'] not in ('female','male'):raise ValueError('Unknown voice')
        if k not in ('target','course','drill','daily','clock','errors','marks','round','listening','voice','uiLanguage','progress') and k not in cards and not re.fullmatch('reading-[a-z0-9-]+',k):raise ValueError('Unknown entry')
        if k.startswith('reading-'):
            record=x['val']
            p=prefs()
            answers=record.get('answers',[])
            if len(answers)==len(p.get(k,{}).get('answers',[]))+1:
                record['date']=str(today)
                if record.get('answerDates'):record['answerDates'][-1]=str(today)
                with db:
                    put(k,record)
                    remember(p,dict(article=k[8:],day=record['date'],question=len(answers)-1,choice=answers[-1]))
                return dict(recentStudy=prefs()['recentStudy'],record=record)
        # The page reloads on this error, so a plan that was not saved never looks saved.
        if k=='course' and x['val'].get('date')!=str(today):raise ValueError("It is a new day. Please reload.")
        if k.startswith('usage/'):x['val']['sentence']=cards[k]
        save(k,x['val'])
        return True
    raise ValueError("Unknown action")
for line in sys.stdin:
    try:
        data={'ok':call(json.loads(line))}
    except (Exception,SystemExit) as e:
        data={'error':str(e)}
    print(json.dumps(data,ensure_ascii=False,default=str,separators=(',',':')),flush=True)

tutor.cancel()
