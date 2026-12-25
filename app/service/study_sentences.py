"""Another sentence for a word that was answered before.

The iPhone app follows the same rule and reads the same checked sentences.
"""
import json, re
from functools import cache
from pathlib import Path

FILE=Path(__file__).with_name('study-sentences.jsonl')

def setup(db):
    # The iPhone's own answer details are kept here too, under the id of the answer.
    db.execute('create table if not exists paired_details(id text primary key, value text not null)')

@cache
def checked():
    found={}
    if FILE.is_file():
        for line in FILE.read_text().splitlines():
            row=json.loads(line)
            for meaning in row['meanings']:found[row['word'],meaning]=[en for en,_ in row['sentences']]
    return found

def fits(word,line):
    """The exercises blank the word as it is written on the card and expect that same word as the answer."""
    return len(re.findall(r"(?<![\w'’-])"+re.escape(word)+r"(?![\w'’-])",line,re.I))==1

def pick(lines,shown):
    """The first sentence that was never shown. After that, the one shown longest ago."""
    seen={line:n for n,line in enumerate(shown)}
    return min(lines,key=lambda line:seen.get(line,-1),default=None)

def is_word(k,card):
    return k.startswith('单词/') or bool(card.get('builtIn') or card.get('listTerm') or card.get('custom')=='word')

def record(db,uid,line):
    if isinstance(line,str) and 0<len(line)<=4000:
        db.execute('insert or replace into paired_details values(?,?)',(uid,json.dumps({'sentence':line},ensure_ascii=False)))

def upcoming(db,cards):
    """The sentence for the next question about each answered word, or None when there is no other one.

    An answer to a sentence card counts for its word. An answer without a recorded sentence
    showed the word's own sentence.
    """
    shown={}
    for k,detail in db.execute('select a.k,d.value from attempts a left join paired_details d on d.id=a.id order by a.day,a.rowid'):
        k=cards.get(k,{}).get('parent') or k
        if k not in cards or not is_word(k,cards[k]):continue
        lines=shown.setdefault(k,[])
        line=json.loads(detail).get('sentence') if detail else None
        if line:lines.append(line)
    out={}
    for k,lines in shown.items():
        card=cards[k]
        own={line.casefold() for line in card.get('ex',[])}
        others=[x for x in checked().get((card['w'].lower(),card.get('z') or ''),[]) if x.casefold() not in own and fits(card['w'],x)]
        out[k]=pick(others,lines)
    return out
