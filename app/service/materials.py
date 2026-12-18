"""Local imports. Parse user-selected text only. A preview never writes learning data."""
import hashlib
import json
import re
import unicodedata
from pathlib import Path
from urllib.parse import urlsplit

import vocabulary_lists as lists

def setup(db):
    with db:
        db.execute('''CREATE TABLE IF NOT EXISTS reading_imports(
            id TEXT PRIMARY KEY, article TEXT NOT NULL)''')

def readings(db):
    return [json.loads(row[0]) for row in db.execute(
        'SELECT article FROM reading_imports ORDER BY rowid DESC')]

class Problem(ValueError):
    def __init__(self, en, zh):
        super().__init__(en)
        self.zh = zh

def text(value, limit, en, zh):
    if not isinstance(value, str) or not value.strip() or len(value)>limit or any(
            unicodedata.category(c) in ('Cs','Cc') and c not in '\n\r\t' for c in value):
        raise Problem(f'Check {en}. Use 1 to {limit} characters.', f'请检查{zh}，长度应为 1 至 {limit} 个字符。')
    return ' '.join(value.split())

def unpack(raw):
    raw=raw.lstrip('\ufeff').strip()
    lines=raw.splitlines()
    if len(lines)>1 and re.fullmatch(r'[\x60]{3}(?:json|md|markdown)?',lines[0],re.I) and lines[-1].strip()=='\x60'*3:
        return '\n'.join(lines[1:-1]).strip()
    return raw

def parse_json(raw):
    try:
        obj=json.loads(raw)
    except json.JSONDecodeError as e:
        raise Problem(f'Check the JSON at line {e.lineno}, column {e.colno}.',f'请检查 JSON 第 {e.lineno} 行第 {e.colno} 列。')
    except (ValueError, RecursionError):
        raise Problem('Invalid JSON file.','JSON 文件格式有误。')
    if not isinstance(obj,dict):
        raise Problem('Use a single JSON object.','请使用单个 JSON 对象。')
    return obj

def inline(line):
    line=re.sub(r'!?\[([^\]\n]{0,1000})\]\([^)]+\)',r'\1',line)
    line=re.sub(r'(\*\*|__|~~|\x60)([^\n]{1,1000}?)\1',r'\2',line)
    return re.sub(r'(?<!\w)[*_]([^\n*_]{1,1000})[*_](?!\w)',r'\1',line).strip()

def markdown(raw, fallback):
    lines=raw.splitlines()
    if lines and lines[0].strip()=='---':
        for i,line in enumerate(lines[1:],1):
            if line.strip() in ('---','...'):
                lines=lines[i+1:]
                break
    lines=[line.strip() for line in lines if line.strip()]
    title=fallback
    if lines and lines[0].startswith('# '):
        title=inline(lines.pop(0)[2:])
    return title,lines

def table(raw, fallback):
    name,lines=markdown(raw,fallback)
    fields=('word','meaning','example')
    entries=[]
    for n,line in enumerate(lines,1):
        cells=[inline(s.replace(r'\|','|')) for s in re.split(r'(?<!\\)\|',line.removeprefix('|').removesuffix('|'))]
        if n==1 and [v.lower() for v in cells] in [list(fields),['单词','释义','例句'],['词条','释义','例句']]:
            continue
        if n==2 and len(cells)==3 and all(re.fullmatch(':?-{2,}:?',s) for s in cells):
            continue
        if len(cells)!=3:
            raise Problem(f'Table row {n} needs three columns: Word, Meaning, Example.',f'表格第 {n} 行需要三列，分别是单词、释义和例句。')
        entries.append(dict(zip(fields,cells)))
    return dict(name=name,words=entries)

def vocabulary(db, obj, target, commit):
    rows=obj.get('words')
    if not isinstance(rows,list) or not 1<=len(rows)<=5000:
        raise Problem('Include 1 to 5,000 words or phrases.','请提供 1 至 5,000 个单词或短语。')
    existing=[]
    if target:
        match=db.execute('SELECT name,entries FROM vocabulary_lists WHERE id=?',(target,)).fetchone()
        if not match:
            raise Problem('This list is no longer available. Reload the app.','找不到该词库，请刷新后重试。')
        name,existing=match[0],json.loads(match[1])
    else:
        name=text(obj.get('name'),80,'the list name','词库名称')
        if lists.identity(name) in ('daily vocabulary','每日词汇'):
            raise Problem('Choose a different name for your list.','请换一个词库名称。')
        if db.execute('SELECT 1 FROM vocabulary_lists WHERE slug=?',(lists.identity(name),)).fetchone():
            raise Problem('That list already exists. Select it under “Add to” or rename the file’s list.',
                          '已有同名词库。请在「添加到」中选择它，或修改文件里的词库名称。')
    seen={lists.identity(e['word']):e for e in existing}
    fresh=[]
    changed=[]
    for i,row in enumerate(rows,1):
        if not isinstance(row,dict):
            raise Problem(f'Check entry {i}. Include word, meaning and example.',f'请检查第 {i} 条，需要单词、释义和例句。')
        e={k:text(row.get(k),size,f'entry {i}, {k}',f'第 {i} 条的{zh}') for k,size,zh in
           [('word',120,'单词'),('meaning',600,'释义'),('example',1000,'例句')]}
        key=lists.identity(e['word'])
        if not any(c.isalpha() for c in key):
            raise Problem(f'Entry {i} needs a word or phrase.',f'第 {i} 条需要填写单词或短语。')
        if key in seen:
            if any(e[k]!=seen[key][k] for k in ('meaning','example')):
                changed.append(e['word'])
            continue
        fresh.append(e)
        seen[key]=e
    if not fresh:
        raise Problem('All these words are already in this list. No changes made.','所有词条都已在该词库中，原有内容未改动。')
    if len(seen)>5000:
        raise Problem('This would exceed 5,000 entries. Create a separate list.','合并后将超过 5,000 条，请另建词库。')
    # Keep the stored list within the standalone importer's size limit.
    entries=existing+fresh
    if len(json.dumps(dict(name=name,words=entries),ensure_ascii=False).encode())>lists.MAX_BYTES:
        raise Problem('The combined list exceeds 8 MB. Split it into smaller lists.','合并后词库超过 8 MB，请拆成多个词库。')
    studied={lists.identity(w) for (w,) in db.execute('SELECT DISTINCT k FROM attempts')}
    known=dict(db.execute('SELECT term,k FROM vocabulary_keys'))
    for k,v in db.execute("SELECT id,value FROM prefs WHERE id LIKE 'clip/%'"):
        clip=json.loads(v).get('capture',{})
        if clip.get('text'):known.setdefault(lists.identity(clip['text']),k)
    def has_history(entry):
        term=lists.identity(entry['word'])
        return lists.identity(known.get(term,'单词/'+term)) in studied
    result=dict(title=name,count=len(fresh),sample=fresh[:3],skipped=len(rows)-len(fresh),
                conflicts=changed[:4],studied=sum(map(has_history,fresh)))
    if commit:
        if target:
            db.execute('UPDATE vocabulary_lists SET entries=? WHERE id=?',(json.dumps(entries,ensure_ascii=False),target))
        else:
            target=lists.create(db,name,entries)
        result['id']=target
    return result

def lesson(obj):
    title=text(obj.get('title'),300,'the title','文章标题')
    raw=obj.get('body')
    body=text(raw,30000,'the article','正文')
    if not 100<=len(body.split())<=450:
        raise Problem('Use 100 to 450 words for a lesson. For a longer article, import Markdown under “Read the original”.',
                      '课程正文需要 100 至 450 个英文单词。长文可以用 Markdown 从「阅读原文」导入。')
    body='\n'.join(' '.join(t.split()) for t in raw.splitlines() if t.strip())
    words=obj.get('words')
    if not isinstance(words,list) or not 2<=len(words)<=6:
        raise Problem('Include 2 to 6 key words in “words”.','请在 words 中提供 2 至 6 个重点词。')
    words=[text(w,120,'a key word','重点词') for w in words]
    if len(set(map(lists.identity,words)))!=len(words):
        raise Problem('Remove repeated key words.','请去掉重复的重点词。')
    quiz=obj.get('quiz')
    if not isinstance(quiz,list) or len(quiz)!=3:
        raise Problem('Include three questions in “quiz”.','请在 quiz 中提供 3 道阅读理解题。')
    questions=[]
    for i,q in enumerate(quiz,1):
        if isinstance(q,dict):
            q=[q.get(k) for k in ('question','options','answer','explanation')]
        if not (isinstance(q,list) and len(q)==4 and isinstance(q[1],list) and len(q[1])==3
                and type(q[2]) is int and q[2] in range(3)):
            raise Problem(f'Check question {i}. Include a question, three options, answer index 0, 1 or 2, and an explanation.',
                          f'请检查第 {i} 题，需要题干、三个选项、正确答案序号（0、1 或 2）和解析。')
        clean=lambda t:text(t,2000,f'question {i}',f'第 {i} 题')
        options=list(map(clean,q[1]))
        if len(set(map(lists.identity,options)))!=3:
            raise Problem(f'Question {i} has duplicate options.',f'第 {i} 题的选项有重复。')
        questions.append([clean(q[0]),options,q[2],clean(q[3])])
    if len({lists.identity(q[0]) for q in questions})!=3:
        raise Problem('Use three different questions.','请提供三道不同的题目。')
    url=obj.get('url') or ''
    if url:
        url=text(url,2000,'the link','来源链接')
        try:
            link=urlsplit(url)
            valid=link.scheme=='https' and link.hostname and not link.username and ' ' not in url
        except ValueError:valid=False
        if not valid:raise Problem('Use an HTTPS source link or omit it.','请使用 HTTPS 来源链接，或留空。')
    return dict(title=title,body=body,words=words,quiz=questions,url=url,
        source=text(obj['source'],300,'the source','来源') if obj.get('source') else '',
        topic=text(obj['topic'],100,'the topic','主题') if obj.get('topic') else 'Reading lesson',
        zh=text(obj['zh'],6000,'the Chinese summary','中文提示') if obj.get('zh') else '')

def original(raw, fallback):
    title,lines=markdown(raw,fallback)
    if raw.startswith(('{','[')) and re.search(r'"(?:quiz|body|words)"\s*:',raw):
        raise Problem('Use “Import lesson” for lesson JSON.','请用「导入课程」导入 JSON 课程。')
    lines=[inline(re.sub(r'^(?:#{1,6}\s+|>\s*|[-*+]\s+)','',line))
           for line in lines if not re.fullmatch(r'(?:---+|\*\*\*+|\x60{3}.*)',line)]
    body='\n'.join(line for line in lines if line)
    if not body or not re.search('[a-zA-Z]',body):
        raise Problem('Add English paragraphs below the article title.','请在标题下添加英文正文。')
    text(body,250000,'the article','正文')
    return dict(title=text(title,300,'the title','文章标题'),body=body,words=[],quiz=[],url='',source='',topic='Original article',zh='')

def handle(db, request, today, feed):
    kind=request.get('kind')
    raw=request.get('raw')
    if not isinstance(raw,str) or len(raw.encode())>lists.MAX_BYTES:
        raise Problem('Choose a text file up to 8 MB.','请选择不超过 8 MB 的文本文件。')
    raw=unpack(raw)
    if not raw:raise Problem('This file is empty.', '这个文件是空的。')
    name=Path(request.get('filename','')).stem
    commit=request['action']=='importMaterial'
    with db:
        if commit:db.execute('BEGIN IMMEDIATE')
        if kind=='vocab':
            obj=parse_json(raw) if raw.startswith(('{','[')) or request.get('filename','').lower().endswith('.json') else table(raw,name)
            return vocabulary(db,obj,request.get('target',''),commit)
        if kind=='lesson':
            a=lesson(parse_json(raw))
        elif kind=='article':
            a=original(raw,name)
        else:raise Problem('Choose a supported file.','请选择支持的文件。')
        fingerprint=hashlib.sha256(lists.identity(a['body']).encode()).hexdigest()[:32]
        a.update(id='personal-'+fingerprint,added=today.isoformat(),personal=True)
        if db.execute('SELECT 1 FROM reading_imports WHERE id=?',(a['id'],)).fetchone() or any(
                lists.identity(old['body'])==lists.identity(a['body']) or (a['url'] and a['url']==old['url']) for old in feed()):
            raise Problem('This article is already in your Reading library.','这篇文章已经在阅读库中。')
        if commit:
            db.execute('INSERT INTO reading_imports VALUES(?,?)',(a['id'],json.dumps(a,ensure_ascii=False)))
        return dict(id=a['id'],title=a['title'],count=len(a['body'].split()),sample=a['body'][:300],words=a['words'])
