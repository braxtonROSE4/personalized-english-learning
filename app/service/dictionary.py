"""Local dictionary. No calls to the study store, scheduler, or tutor."""
import json
import re
import sqlite3
import unicodedata
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parent
COURSE_EXAMPLES = json.loads((ROOT/'word-examples.json').read_text(encoding='utf8'))
GUIDE = json.loads((ROOT/'usage.json').read_text(encoding='utf8'))
FORMS = {'p':'过去式','d':'过去分词','i':'现在分词','3':'第三人称单数',
         's':'复数','r':'比较级','t':'最高级'}
BASE = {'does':'do','am':'be','are':'be','was':'be','were':'be','been':'be'}
POS = {'n':'名词','v':'动词','a':'形容词','r':'副词','adv':'副词','adj':'形容词',
       'vt':'及物动词','vi':'不及物动词','pl':'复数','pron':'代词','prep':'介词',
       'conj':'连词','interj':'感叹词','aux':'助动词','art':'冠词','num':'数词'}
LABEL = re.compile(r'^([a-z]+)\.\s*|^\[([^\]]+)\]\s*')

@lru_cache(maxsize=1)
def connect():
    uri = (ROOT/'dictionary.sqlite').as_uri()+'?mode=ro&immutable=1'
    return sqlite3.connect(uri,uri=True)

def term(w):
    row = connect().execute('SELECT zh,phon,forms FROM terms WHERE word=?',(w,)).fetchone()
    if not row:
        return '', '', {}
    return row[0],row[1],dict(x.split(':',1) for x in row[2].split('/') if ':' in x)

def records(table,w):
    row = connect().execute('SELECT data FROM '+table+' WHERE word=?',(w,)).fetchone()
    return json.loads(row[0]) if row else []

def meanings(translation):
    rows=[]
    for line in translation.splitlines():
        m=LABEL.match(line)
        label=''
        if m:
            label=POS.get(m[1],m[1]) if m[1] else m[2]
            line=line[m.end():]
        if not label and re.fullmatch(r"[a-z -]+的(过去式|过去分词|复数|现在分词|第三人称单数).*",line):
            continue
        parts=list(dict.fromkeys(re.split(r'[,，;；]\s*',line.strip())))
        if any(parts):
            rows.append([label,'、'.join(filter(None,parts))])
    return rows

def suggest(w):
    db=connect()
    if not re.fullmatch("[a-z '-]{2,36}",w):
        return []
    # Use primary-key lookups even for misspellings. Never scan the dictionary.
    candidates={w[:i]+w[i+1:] for i in range(len(w))}
    candidates.update(w[:i]+w[i+1]+w[i]+w[i+2:] for i in range(len(w)-1))
    if len(w)<=14:
        for i in range(len(w)+1):
            for ch in 'abcdefghijklmnopqrstuvwxyz':
                candidates.add(w[:i]+ch+w[i:])
                candidates.add(w[:i]+ch+w[i+1:])
    params=sorted(candidates)
    sql='select word from terms where word in ('+','.join('?' for _ in params)+') order by freq,word limit 4'
    options=[r[0] for r in db.execute(sql,params)]
    prefix=db.execute('select word from terms where word>=? and word<? order by word limit 5',(w,w+'\uffff'))
    return list(dict.fromkeys(options+[r[0] for r in prefix]))[:7]

def brief(word,translation):
    text=GUIDE.get(word,{}).get('brief')
    rows=meanings(translation)
    if text and '. ' in text:
        tag,gloss=text.split('. ',1)
        text=POS.get(tag,tag)+' · '+gloss
    if not text and rows:
        label,line=next((row for row in rows if row[0] in POS.values()),rows[0])
        text=(label+' · ' if label else '')+'、'.join(line.split('、')[:2])
    if not text:
        senses=records('senses',word)
        if not senses:return ''
        pos,cn,en,*_=senses[0]
        text=POS[pos]+' · '+('、'.join(cn) or en)
    return text

def related(w,forms):
    group=GUIDE.get(w,{}).get('family',[])
    morph=records('morphology',w)
    # Some WordNet adverbs point to synonyms of their adjectival base (quick -> faster).
    # Keep direct, corroborated relatives first and exclude other stems.
    stem=w[:min(3,max(2,len(w)-2))]
    links=[v for v in records('links',w) if v.startswith(stem) or w in v or v in w]
    words=list(dict.fromkeys(group+morph+links))
    result=[]
    for other in words:
        if other==w or other in forms or other in GUIDE.get(w,{}).get('exclude',[]):continue
        translation,_,exchange=term(other)
        if exchange.get('0') and exchange['0']!=other and other not in GUIDE:continue
        text=brief(other,translation)
        if not text:continue
        result.append([other,text])
    return result

@lru_cache(maxsize=1)
def example_index():
    path=ROOT/'example-pool.sqlite'
    if path.is_file():
        return sqlite3.connect(path.as_uri()+'?mode=ro&immutable=1',uri=True)


@lru_cache(maxsize=512)
def example_pool(word):
    guide=GUIDE.get(word,{})
    if word in COURSE_EXAMPLES:
        return [[text,'','English Practice'] for text in COURSE_EXAMPLES[word]]
    rows=records('examples',word)
    if guide.get('skipFirst'):rows=rows[1:]
    if guide.get('example'):rows.insert(0,[guide['example'],'','English Practice'])
    rows=[[v[2],v[3],'English Practice'] for v in guide.get('uses',[])]+rows
    index=example_index()
    if index:
        extra=index.execute('select data from examples where word=?',(word,)).fetchone()
        if extra:rows+=json.loads(extra[0])
    whole=re.compile(r'(?<![a-z0-9])'+re.escape(word)+r'(?![a-z0-9])',re.I)
    return [r for r in rows if len(r)>=3 and whole.search(r[0])]


@lru_cache(maxsize=1)
def chinese_index():
    path=ROOT/'chinese.sqlite'
    if path.is_file():
        return sqlite3.connect(path.as_uri()+'?mode=ro&immutable=1',uri=True)

def chinese(text):
    """English words for a Chinese word, each with its own Chinese meaning."""
    if not isinstance(text,str) or len(text)>40:return None
    q=re.sub(r'\s','',unicodedata.normalize('NFKC',text)).strip('.,!?:;，。！？、‘’“”()（）《》…')
    index=chinese_index()
    row=index.execute('select data from chinese where word=?',(q,)).fetchone() if index and q else None
    if not row:return None
    pinyin,words,other=json.loads(row[0])
    return dict(word=q,pinyin=pinyin,words=[[w,brief(w,term(w)[0])] for w in words],other=other)

def lookup(text):
    if not isinstance(text,str) or len(text)>256:raise ValueError('请输入一个单词或短语。')
    q=' '.join(unicodedata.normalize('NFKC',text).replace('’',"'").replace('‑','-').replace('‐','-').casefold().split())
    q=q.strip(" \t.,!?:;，。！？‘'\"“”()[]（）")
    if not q or len(q)>96 or not re.search('[a-z]',q):raise ValueError('请输入英文单词或短语。')
    original=term(q)
    base=q if GUIDE.get(q,{}).get('translation') else BASE.get(q,original[2].get('0',q))
    if q.endswith("'s") and not original[0]:base=q[:-2]
    zh,phon,exchange=term(base)
    if not zh and base!=q:
        base=q
        zh,phon,exchange=original
    forms={}
    if base=='cache':
        exchange.update({'i':'caching','p':'cached','d':'cached','3':'caches','s':'caches'})
    for code,name in FORMS.items():
        word=exchange.get(code)
        if word:forms.setdefault(word,[]).append(name)
    senses=records('senses',base)
    guide=GUIDE.get(base,{})
    rows=meanings(guide.get('translation',zh))
    examples=records('examples',base)
    if guide.get('skipFirst'):examples=examples[1:]
    if guide.get('example'):
        examples.insert(0,[guide['example'],'','模型编写的学习例句'])
    note=connect().execute('SELECT info FROM notes WHERE word=?',(base,)).fetchone()
    phrases=[]
    for phrase,cn in records('phrases',base):
        translation=GUIDE.get(phrase,{}).get('translation',cn.strip())
        if translation.startswith('[') and not translation.startswith('[计]'):continue
        clean=meanings(translation)
        if clean:
            phrases.append([phrase,clean[0][1]])
    matched=bool(rows or senses or guide.get('uses'))
    return dict(query=q,word=base,phonetic=phon,meanings=rows,senses=senses,phrases=phrases,
                usage=note[0] if note else '',pattern=guide.get('pattern',''),
                original=meanings(original[0]) if base!=q else [],
                inflection='、'.join(forms.get(q,[])) if base!=q else '',
                forms=[[w,'、'.join(names)] for w,names in forms.items()],
                family=related(base,forms),guide=guide.get('uses',[]),examples=examples,
                suggestions=[] if matched else suggest(q))
