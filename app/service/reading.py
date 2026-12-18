"""Read-only feed for English Practice. Run --check FILE before installing a new lesson."""
import re,json,sys
from pathlib import Path
from datetime import date
from urllib.parse import urlsplit
def read(p):
    x=json.loads(p.read_text())
    assert x['id']==p.stem and re.fullmatch('[a-z0-9-]{3,72}',x['id'])
    for k in ('title','source','url','added','topic','prompt','zh','body'):
        assert isinstance(x[k],str) and x[k].strip()
    assert urlsplit(x['url']).scheme=='https' and urlsplit(x['url']).hostname
    date.fromisoformat(x['added'])
    assert 100<=len(x['body'].split())<=450
    assert 2<=len(x['words'])<=6 and all(isinstance(w,str) and w for w in x['words'])
    assert len(x['quiz'])==3
    for q in x['quiz']:
        assert len(q)==4 and isinstance(q[1],list) and len(set(q[1]))==3 and type(q[2])==int and 0<=q[2]<3
        assert all(isinstance(t,str) and t.strip() for t in [q[0],*q[1],q[3]])
    assert not re.search('[一-鿿]',json.dumps({k:v for k,v in x.items() if k not in ('zh','situations')},ensure_ascii=False))
    for attr,size in [('examples',4),('expressions',5)]:
        if attr not in x:continue
        assert isinstance(x[attr],list) and 1<=len(x[attr])<=12
        for row in x[attr]:
            assert isinstance(row,list) and len(row)==size and all(isinstance(t,str) and 0<len(t.strip())<=400 for t in row)
            if attr=='examples':
                assert row[0] in x['words'] and re.fullmatch('[a-z]+',row[0])
                assert all(re.search(r'\b'+row[0]+r'\b',line,re.I) for line in row[2:])
    if 'situations' in x:
        assert isinstance(x['situations'],dict)
        for w,row in x['situations'].items():
            assert w in [v[0] for v in x.get('expressions',[])]
            assert isinstance(row,list) and len(row)==6 and all(isinstance(t,str) and t.strip() and len(t)<400 for t in row)
    return x
def feed(folder):
    seen=set(); result=[];bad=0
    for d in (Path(__file__).parent/'starter',folder/'Reading'):
        for p in sorted(d.glob('*.json')):
            try:
                if p.is_symlink() or p.stat().st_size>60000:raise ValueError()
                x=read(p)
                if x['url'] in seen or x['id'] in seen:continue
                seen.update((x['id'],x['url']))
                result.append(x)
            except Exception:bad+=1
    return {'articles':sorted(result,key=lambda x:x['added'],reverse=True),'skipped':bad}
if __name__=='__main__':
    assert sys.argv[1]=='--check'
    print(read(Path(sys.argv[2]))['title'])

def enrich(cards,articles,res):
    import hashlib
    existing={c['w'].lower() for c in cards.values() if not c.get('extra')}
    sum_extras=len(cards)-sum(k.startswith("单词/") for k in cards)
    for w,(z,en,focus) in json.loads((res/'extension.json').read_text()).items():
        if w in existing:continue
        cards['单词/'+w]=dict(w=w,z=z,en=en,t='Business & technology' if focus else 'Extended vocabulary',exam='ECDICT',src='ECDICT',quick=True,ex=[],extended=True)
        if len(cards)-sum_extras>=20000:break
    scenes=json.loads((res/'situations.json').read_text())
    def phrase(data,a=None):
        w,cue,line,usage,opening=data
        k='spoken/'+hashlib.sha256(w.casefold().encode()).hexdigest()[:24]
        if k not in cards:
            cards[k]=dict(sceneData=scenes.get(w.casefold()) or (a or {}).get('situations',{}).get(w),w=w,z='',en=[cue],t='US English',exam='Conversation',src='Original dialogue',quick=False,ex=[line],spoken=True,usage=usage,opener=opening,article=a and a['id'])
    for a in articles:
        for v in a.get('expressions',[]):phrase(v,a)
        for w,meaning,*lines in a.get('examples',[]):
            k='单词/'+w.lower()
            if k not in cards:cards[k]=dict(w=w,t=a['topic'],z='',exam='Reading',src='Reading',quick=True,ex=[],en=[],extended=True)
            c=cards[k]
            if 'article' in c:continue
            c.update(article=a['id'],url=a['url'],title=a['title'],ex=list(dict.fromkeys(lines+c['ex'])),en=list(dict.fromkeys([meaning]+c['en'])))
    for v in json.loads((res/'spoken.json').read_text()):phrase(v)
    upgrades={
        'assure':('assure someone that …','reassure a person by saying something confidently','Can you assure the customer that their data stays local?','I can assure you that we tested this on a fresh account.'),
        'ensure':('ensure that …','make certain that something happens','How do we ensure that every test starts in a clean browser?','We need to ensure that the session stays active.'),
        'insure':('insure something against …','protect against loss with insurance','Can we insure the equipment against accidental damage?','We should insure our laptops before the trip.'),
        'retention':('improve retention','the proportion of users who keep coming back','Did faster onboarding improve retention for new teams?','We measure retention by weekly usage.'),
        'reproduce':('reproduce a bug','make an observed problem happen again','Can you reproduce the bug in a fresh profile?','I could only reproduce the failure on mobile.'),
        'adoption':('drive adoption','the process of starting to use a product','Did the free trial drive adoption among small teams?','We tracked adoption after the launch.')}
    for w,(pattern,definition,*lines) in upgrades.items():
        c=cards.get('单词/'+w)
        if c and 'article' not in c:c.update(pattern=pattern,ex=lines,src='Original practice',en=[definition]+c['en'])
