"""Shared term identities, separate vocabulary selections and daily plans."""
import json
from pathlib import Path
from vocabulary_lists import identity

data=json.loads(Path(__file__).with_name('study-packs.json').read_text())
groups=data['groups']
topics={'general':'General English','ielts':'IELTS','toefl':'TOEFL'}
members={name:set(words) for name,words in groups.items()}

def attach(db,cards,p,active):
    # Keep an earlier imported phrase or saved clip on its original scheduling key.
    known={identity(c['w']):k for k,c in cards.items() if k.startswith('clip/word/')}
    known.update({term:k for term,k in db.execute('select term,k from vocabulary_keys')})
    def key(w):
        return known.get(w,'单词/'+w)
    keys={name:[key(w) for w in words] for name,words in groups.items()}
    # Never expand an existing custom course with unrelated cards on upgrade.
    if active=='original' and 'builtin' not in p:return keys
    for kind in ('common','ai'):
        for w,c in data[kind].items():
            k=key(w)
            selected=w in members.get(active,()) and (active=='ai')==(kind=='ai')
            if not selected:
                if k in cards:continue
                if k not in p and active=='original':continue
            topic=c.get('t') or (topics[active] if selected else 'General English')
            exam=c.get('exam') or data['common'].get(w,{}).get('exam','AI')
            if cards.get(k,{}).get("extended"):c=dict(c,extended=True)
            cards[k]=dict(c,t=topic,exam=exam,quick=True,builtIn=True)
    return keys

def switch(db,p,choice,put,today):
    if choice not in groups and choice!='original':
        raise ValueError('Unknown vocabulary collection')
    old=p.get('builtin','original')
    if choice==old:return True
    # Retain the current day's exact position for a return to a previous collection.
    plans={k:v for k,v in p.get('builtinPlans',{}).items() if v.get('date')==today}
    current=p.get('course',{})
    if current.get('date')==today:plans[old]=current
    with db:
        put('builtin',choice)
        restore=plans.pop(choice,None)
        if restore:put('course',restore)
        else:db.execute("delete from prefs where id='course'")
        put('builtinPlans',plans)
    return True
