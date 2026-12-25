'use strict'
// A separate modal keeps the question, draft, selection and notebook dialog alive.
const openDictionary = (() => {
  const panel = document.createElement('dialog')
  panel.id='dictionary'
  panel.dataset.label='Dictionary'
  panel.innerHTML='<header><div class="row"><button data-dict="back" data-label="Back" aria-label="Back" data-title="Back" title="Back">←</button>'+
    '<strong data-caption="Dictionary">Dictionary</strong><small>⌘K</small><button data-dict="close" data-label="Close" aria-label="Close" data-title="Close (Esc)" title="Close (Esc)">✕</button></div>'+
    '<form><input type="search" data-label="Search dictionary" aria-label="Search dictionary" maxlength="5000" data-placeholder="Search a word or phrase" placeholder="Search a word or phrase" spellcheck="false" autocomplete="off" autofocus>'+
    '<button type="submit" data-caption="Search">Search</button></form>'+
    '<div class="dictTrail" role="navigation" data-label="Earlier lookups" aria-label="Earlier lookups" hidden></div></header>'+
    '<div id="dictBody" tabindex="0" lang="zh-CN"></div><button type="button" class="dictPick" data-dict="pick" hidden></button>'
  document.body.append(panel)
  const input=panel.querySelector('input'), body=panel.querySelector('#dictBody')
  const back=panel.querySelector('[data-dict="back"]')
  const trail=panel.querySelector('.dictTrail'), pick=panel.querySelector('.dictPick')
  // Each earlier lookup keeps its rendered page, so Back returns to the same place and answer.
  let history=[], current='', revision=0, job=null, whole=false, loading=false
  const tidy=s=>String(s||'').replace(/\s+/gu,' ').trim()
  const wordRx=/[A-Za-z]+(?:['’-][A-Za-z]+)*/g
  const hanRx=/[\u3400-\u9fff]/g
  const longest=5000
  const count=(text,rx)=>(text.match(rx)||[]).length
  const chinese=text=>count(text,hanRx)>count(text,wordRx)
  // A long passage keeps its paragraphs. A line wrapped in the middle of a sentence is joined.
  const passage=s=>{
    const text=String(s||'').replace(/\r\n?/g,'\n').trim()
    if(text.length<200||!text.includes('\n'))return tidy(text)
    return text.split(/\n\s*\n|(?<=[.!?:。！？：]["'”’)]*)[^\S\n]*\n/u).map(tidy).filter(Boolean).join('\n\n')
  }
  const pos={n:'名词',v:'动词',a:'形容词',r:'副词'}
  const frames={1:'事物作主语，不接宾语',2:'人作主语，不接宾语',8:'+ 事物',9:'+ 人',10:'+ 人',11:'+ 事物',
    12:'to + 人',13:'on + 事物',14:'+ 人 + 事物',15:'+ 事物 + to + 人',16:'+ 事物 + from + 人',
    17:'+ 人 + with + 事物',18:'+ 人 + of + 事物',19:'+ 事物 + on + 人',20:'+ 人 + 介词短语',
    21:'+ 事物 + 介词短语',22:'+ 介词短语',24:'+ 人 + to do',26:'that + 从句',28:'to do',32:'+ 动名词'}
  const action=(kind,value,label,cls='',name='')=>'<button class="'+cls+'" data-dict="'+kind+'" data-value="'+esc(value)+'"'+
    (name?' aria-label="'+esc(name)+'"':'')+'>'+label+'</button>'
  const link=w=>action('word',w,esc(w),'dictLink')
  const play=(s,cls='')=>action('listen',s,ico('audio'),cls,'Listen to '+s)
  const links=ws=>'<div class="row">'+ws.map(link).join('')+'</div>'
  // Older dictionary entries include the part of speech in the gloss.
  const gloss=value=>{
    const match=String(value).match(/^(.{1,14}?)\s+·\s+(.+)$/)
    return match?'<span class="dictPos">'+esc(match[1])+'</span>'+esc(match[2]):esc(value)
  }
  const rows=items=>'<div class="dictFamily">'+items.map(([w,z])=>link(w)+'<span>'+gloss(z)+'</span>').join('')+'</div>'
  const details=(title,html)=>'<details><summary>'+esc(title)+'</summary>'+html+'</details>'
  const section=(id,title,html)=>'<section id="dict-'+id+'"><h3>'+esc(title)+'</h3>'+html+'</section>'
  const more=(data,n,render,title)=>data.slice(0,n).map(render).join('')+
    (data.length>n?details(title+'（'+(data.length-n)+'）',data.slice(n).map(render).join('')):'')
  const meaning=([label,text])=>'<li><span class="dictPos">'+esc(label)+'</span>'+esc(text)+'</li>'
  const list=data=>'<ol>'+data.map(meaning).join('')+'</ol>'
  const askButton=()=>'<div class="dictAsk">'+action('ask','',L('Ask Agent'))+
    '<small data-agent-hint>'+esc(assistant.hint())+'</small></div><div class="dictAnswer" role="status"></div>'
  function cardFor(r){
    const direct=C?.['单词/'+r.query]
    return direct?.ex?.length ? direct : C?.['单词/'+r.word] || Object.values(C||{}).find(c=>c.spoken&&c.w.toLowerCase()===r.word)
  }
  const known=r=>!!(r.meanings.length||r.senses.length||r.guide.length||cardFor(r))
  function render(r){
    const w=r.word
    const card=cardFor(r)
    const group=family({w})
    const words=new Set([w,r.query,...r.forms.map(row=>row[0])])
    const sentence=(line,cn='',src='')=>{
      const marked=line.split(/([A-Za-z]+(?:['’-][A-Za-z]+)*)/).map(t=>words.has(t.toLowerCase())?'<mark>'+esc(t)+'</mark>':esc(t)).join('')
      return '<div class="dictSentence" lang="en">'+marked+' '+play(line)+'</div>'+
        (cn?'<div class="dictCN">'+esc(cn)+'</div>':'')+(src?'<span class="dictCredit">'+esc(creditText(src))+'</span>':'')
    }
    const intro='<h2 lang="en">'+esc(w)+'</h2>'
    if(!r.meanings.length&&!r.senses.length&&!card&&!r.guide.length){
      return intro+'<div class="dictEmpty"><p>本地词典未收录这个词。'+(r.suggestions.length?'你想查的是下面哪个词？':'请检查拼写，或试试原形。')+'</p>'+
        links(r.suggestions)+'</div>'+askButton()
    }
    const bars=[],blocks=[]
    function add(id,label,html){
      if(!html)return
      bars.push(action('jump',id,esc(label)))
      blocks.push(section(id,label,html))
    }
    const origin=r.query===w?'':'<small>'+esc(r.query)+' → '+esc(w)+' '+esc(r.inflection)+'</small>'
    const head=origin+'<div class="row">'+intro+play(w,'dictPlay')+
      (r.phonetic?'<small>/'+esc(r.phonetic)+'/</small>':'')+'</div>'
    const course=card?.chunk||card?.pattern||card?.usage
    const missingExample=!card?.ex?.length&&!r.guide.length&&!r.examples.length&&!r.senses.some(s=>s[3].length)
    const cn=card?.z && !card.extended && !r.meanings.some(row=>row[1]===card.z) && !/^\w+\./.test(card.z)?card.z:''
    const overview=r.guide.length?'<ol>'+r.guide.map(([meaning,pattern,en,zh])=>
      '<li><b>'+gloss(meaning)+'</b><div class="dictPattern">'+esc(pattern)+'</div>'+sentence(en,zh)+'</li>').join('')+'</ol>'+
      '<span class="dictCredit">模型编写的学习例句</span>'+ (r.meanings.length?details('其他词典释义',list(r.meanings)):''):
      (cn||course?'<div class="dictHint">课程用法　'+[cn,course].filter(Boolean).map(esc).join('<br>')+'</div>':'')+
      (r.meanings.length?list(r.meanings):'<p>'+esc(card?.en?.[0]||r.senses[0]?.[2])+'</p>')
    const original=r.original.length&&r.senses.length&&r.original[0][0]!=='复数'&&!r.original[0][1].includes('的复数')?'<div class="dictHint">'+esc(r.query)+' 也可以表示　'+esc(r.original[0][1])+
      (r.original.length>1?details('查看其他释义',list(r.original.slice(1))):'')+'</div>':''
    const familyInfo=(group?'<div class="dictHint">'+esc(group[1])+'</div>':'')+
      (r.family.length?rows(r.family.slice(0,6))+(r.family.length>6?details('更多同族词',rows(r.family.slice(6))):''):'<small>本地词库暂未收录派生词。</small>')
    const exampleRows=[]
    const seen=new Set(r.guide.map(g=>g[2]))
    function addExample(line,cn,src,note=''){
      if(!line||seen.has(line)||line===w)return
      seen.add(line)
      exampleRows.push('<div class="dictEntry">'+sentence(line,cn,src)+
        (note?'<div class="dictNote">本句用法　'+esc(note)+'<small>（自动分析）</small></div>':'')+'</div>')
    }
    const credit=(card?.src==='Original practice'?'模型编写':card?.src||'英语练习').replace(/\[(.+?)\]\(https:\/\/tatoeba.org\/en\/sentences\/show\/(\d+)\)/,'Tatoeba #$2 ($1)')
    for(const line of card?.ex||[])addExample(line,'','课程例句（'+credit+'）',line===r.examples[0]?.[0]?r.usage:'')
    r.examples.forEach((ex,i)=>addExample(...ex,i===0?r.usage:''))
    const structures=[...new Set(r.senses.flatMap(s=>s[4]).map(n=>frames[n]).filter(Boolean))]
    const grammar=(r.guide.length?[]:structures.slice(0,3)).map(s=>'<p class="dictPattern">'+esc(w+' '+s)+'</p>').join('')
    const patterns=(r.pattern&&!r.guide.length?'<div class="dictPattern">'+esc(r.pattern)+'</div>':'')+grammar+
      (r.phrases?.length?rows(r.phrases.slice(0,3)):'')
    const examples=exampleRows.length?more(exampleRows,3,s=>s,'更多例句'):''
    const senses=r.senses.map(([p,cn,en,ex,ids])=>'<li><span class="dictPos">'+esc(pos[p])+'</span><b>'+esc(cn.join('、'))+
      '</b><div>'+esc(en)+'</div>'+[...new Set(ids.map(n=>frames[n]).filter(Boolean))].map(f=>'<div class="dictPattern">'+esc(w+' '+f)+'</div>').join('')+
      ex.map(t=>sentence(t)).join('')+'</li>')
    if(r.guide.length)add('family','派生词与同族词',familyInfo)
    add('usage','用法与例句',patterns+examples+(missingExample?'<small>'+L('Ask an agent for more examples.')+'</small>':''))
    if(!r.guide.length)add('family','派生词与同族词',familyInfo)
    if(r.forms.length)add('forms','词形变化',rows(r.forms))
    if(senses.length)add('senses','分义详解','<ol>'+senses.slice(0,4).join('')+'</ol>'+
      (senses.length>4?details('其余 '+(senses.length-4)+' 个义项','<ol style="counter-reset:point 4">'+senses.slice(4).join('')+'</ol>'):''))
    bars.push(action('jump','tutor',L('Ask Agent')))
    return head+'<div class="row dictJump">'+bars.join('')+'</div>'+original+overview+blocks.join('')+
      '<div id="dict-tutor">'+askButton()+'</div>'+details('词典与语料来源',
      '<p data-plain>中文释义和词形取自 ECDICT，部分用法来自课程和补充学习材料。分义和词族关系取自 Princeton WordNet、Chinese Open Wordnet 和 MorphyNet。句法由 spaCy 在本机分析，可能有误。例句使用课程、Tatoeba 和 Wikipedia 语料，作者或文章地址见各条例句。语料例句展示原句中的用法，可能对应其他义项。</p>')
  }
  function stop(){
    revision++
    if(job!==null)send('cancel',{token:job}).catch(()=>{})
    job=null
  }
  async function ask(button){
    const out=body.querySelector('.dictAnswer')
    const label=L('Ask Agent')
    if(job!==null){stop();button.textContent=label;out.textContent=L('Stopped');return}
    const request=chinese(current)?
      (inChinese()?'请把这段中文翻译成自然的英语，给出两三种不同语气的说法，说明各自适合的场合，再讲解其中的关键搭配。不确定的内容不编造。':'Translate this Chinese text into natural English. Give two or three versions with different tones, say when to use each, and explain the key collocations in simple English.'):whole?
      (inChinese()?'请把这段英语翻译成自然的中文，再讲解句子结构、关键搭配和容易误解的地方。如果它只是一个短语，按常用程度列出义项，每义配一句英语例句和中文翻译。不确定的内容不编造。':'Translate this English text into natural Chinese, then explain its structure, key collocations and anything easy to misread, in simple English. If it is only a phrase, list its common meanings with a short example for each.'):
      inChinese()?'请用中文讲解这个英语单词或短语。按常用程度逐条列出词性和中文义项，每义配一个自然搭配、一句英语例句和中文翻译。区分派生词和词形变化，派生词注明词性和中文义。优先软件、工作和日常语境。不确定的内容不编造。若拼写有误先指出。':'Explain this English word or phrase in simple English. Include the most common meanings, parts of speech, a natural collocation and a short example for each. Point out any likely spelling issue.'
    let query
    try{query=await assistant.prepare(current,request)}catch(e){out.textContent=e.message;return}
    if(!query)return
    if(query.copied){out.textContent=L('Copied. Paste the question into your agent.');return}
    const id=++revision
    button.disabled=true
    out.textContent=L('Waiting for your agent…')
    try{
      const token=await send('ask',query)
      if(id!==revision){await send('cancel',{token});return}
      job=token
      button.disabled=false
      button.textContent=L('Stop')
      while(id===revision){
        await new Promise(resolve=>setTimeout(resolve,450))
        if(id!==revision)return
        const result=await send('poll',{token})
        if(id!==revision)return
        if(result.done){out.textContent=result.answer;break}
      }
    }catch(e){if(id===revision)out.textContent=e.message}
    finally{if(id===revision){job=null;button.disabled=false;button.textContent=label}}
  }

  // Any English word in an entry can be opened. The text stays plain, so copying,
  // selecting and the Study assistant work as they do in the rest of the app.
  const paint=!!(window.Highlight&&window.CSS?.highlights&&CSS.supports('selector(::highlight(dict-word))'))
  let hover=null, moved=null, timer=0, last=0, pressed=false, hadSelection=false
  function wordAt(x,y){
    const caret=document.caretRangeFromPoint?.(x,y)
    const node=caret?.startContainer
    if(node?.nodeType!==3||!body.contains(node))return null
    if(node.parentElement.closest('button,summary,h2,mark,small,[data-plain],.dictCredit'))return null
    for(const m of node.data.matchAll(wordRx)){
      if(m.index>caret.startOffset)break
      if(caret.startOffset>m.index+m[0].length||m[0].length<2)continue
      const range=document.createRange()
      range.setStart(node,m.index)
      range.setEnd(node,m.index+m[0].length)
      const inside=[...range.getClientRects()].some(b=>x>=b.left-1&&x<=b.right+1&&y>=b.top&&y<=b.bottom)
      return inside?{text:m[0],range}:null
    }
    return null
  }
  function chosen(){
    const s=getSelection()
    if(!s.rangeCount||s.isCollapsed)return null
    const range=s.getRangeAt(0)
    if(!body.contains(range.commonAncestorContainer))return null
    const text=passage(s.toString()).slice(0,longest)
    return /[A-Za-z]/.test(text)?{text,range}:null
  }
  function point(word){
    if(word?.text===hover?.text&&word?.range.startContainer===hover?.range.startContainer&&
      word?.range.startOffset===hover?.range.startOffset)return
    hover=word
    body.classList.toggle('dictPoint',!!word)
    if(!paint)return
    if(word)CSS.highlights.set('dict-word',new Highlight(word.range))
    else CSS.highlights.delete('dict-word')
  }
  // At most one hit test every 24 ms. The last position always gets its turn.
  function track(){
    timer=0
    last=performance.now()
    point(moved.buttons||chosen()?null:wordAt(moved.x,moved.y))
  }
  body.addEventListener('mousemove',e=>{
    moved={x:e.clientX,y:e.clientY,buttons:e.buttons}
    if(timer)return
    const wait=24-(performance.now()-last)
    if(wait<=0)track()
    else timer=setTimeout(track,wait)
  })
  body.addEventListener('mouseleave',()=>point(null))
  // Selecting more than one word offers a lookup for the phrase or the whole sentence.
  function offer(){
    const picked=pressed?null:chosen()
    if(!picked){pick.hidden=true;return}
    pick.dataset.value=picked.text
    pick.innerHTML=ico('dictionary')+esc(L('Look up'))
    pick.setAttribute('aria-label',L('Look up')+' '+picked.text)
    pick.hidden=false
    const boxes=[...picked.range.getClientRects()].filter(b=>b.width>0)
    const first=boxes[0], last=boxes.at(-1)
    if(!last){pick.hidden=true;return}
    const frameBox=panel.getBoundingClientRect(), view=body.getBoundingClientRect()
    let top=last.bottom+7
    if(top+pick.offsetHeight>view.bottom-6)top=first.top-pick.offsetHeight-7
    if(top<view.top+4||last.bottom<view.top||first.top>view.bottom){pick.hidden=true;return}
    const left=Math.max(frameBox.left+12,Math.min(last.right-pick.offsetWidth/2,frameBox.right-pick.offsetWidth-12))
    pick.style.left=left-frameBox.left+'px'
    pick.style.top=top-frameBox.top+'px'
  }
  body.addEventListener('scroll',()=>{point(null);offer()},{passive:true})
  document.addEventListener('selectionchange',()=>{if(panel.open)offer()})
  panel.addEventListener('mousedown',e=>{
    if(e.target.closest('.dictPick')){e.preventDefault();return}
    pressed=body.contains(e.target)
    hadSelection=!!chosen()
    if(pressed)pick.hidden=true
  },true)
  document.addEventListener('mouseup',()=>{
    if(!pressed)return
    pressed=false
    if(panel.open)offer()
  },true)

  function showTrail(){
    back.disabled=!history.length
    trail.hidden=!history.length
    trail.innerHTML=history.map((step,i)=>action('trail',String(i),esc(step.text),'',step.text)+'<span aria-hidden="true">›</span>').join('')+
      '<b>'+esc(current)+'</b>'
    trail.scrollLeft=trail.scrollWidth
  }
  function snapshot(){
    // An unfinished agent request is cancelled on the way out. Leave no stale status behind.
    const button=body.querySelector('[data-dict="ask"]'), out=body.querySelector('.dictAnswer')
    if(button&&(job!==null||button.disabled)){
      button.disabled=false
      button.textContent=L('Ask Agent')
      if(out)out.textContent=''
    }
    point(null)
    return {text:current,top:body.scrollTop,html:body.innerHTML,whole,loading}
  }
  function restore(index){
    const step=history[index]
    if(!step)return
    history.length=index
    // A page left before it finished loading has nothing to show. Look it up again.
    if(step.loading)return lookup(step.text,false)
    stop()
    pick.hidden=true
    point(null)
    current=step.text
    whole=step.whole
    input.value=tidy(current)
    body.innerHTML=step.html
    body.scrollTop=step.top
    showTrail()
    body.focus({preventScroll:true})
  }
  // A phrase or sentence the dictionary does not list: show it with each word explained.
  const common=new Set(('a an the to of in on at for with by from and or but if so as is are was were be been am do does did '+
    'has have had it its this that these those i you he she we they me him her us them my your his our their not no').split(' '))
  // A word pair with a pronoun or an auxiliary is rarely the phrase the dictionary lists (you see, do it).
  const loose=new Set(('and or but if so is are was were be been am do does did has have had it its this that these those '+
    'i you he she we they me him her us them my your his our their not no').split(' '))
  // The sentence decides which part of speech applies, so show the first two.
  const brief=r=>r.meanings.length?r.meanings.slice(0,2).map(([label,text])=>
      '<span class="dictGloss"><span class="dictPos">'+esc(label)+'</span>'+esc(text.split('、').slice(0,3).join('、'))+'</span>').join(''):
    gloss(r.guide[0]?.[0]||r.senses[0]?.[1]?.join('、')||r.senses[0]?.[2]||'')
  const parts=items=>'<div class="dictFamily">'+items.map(([w,html])=>link(w)+'<span>'+html+'</span>').join('')+'</div>'
  // Null when the learner has moved on to another lookup.
  async function translation(text,kind,id){
    try{
      let reply=await send('translate',{text,as:kind})
      while(reply.token&&id===revision){
        await new Promise(resolve=>setTimeout(resolve,120))
        if(id===revision)reply=await send('translated',{token:reply.token})
      }
      return id===revision?reply:null
    }catch{return id===revision?{failed:'error'}:null}
  }
  // A few words without a full stop can be an idiom or a new term. Anything longer is a passage.
  const short=text=>text.length<=60&&!/[.!?。！？\n]/.test(text)&&(chinese(text)?text.length<=12:count(text,wordRx)<=6)
  const partOfSpeech={n:'名词',v:'动词',adj:'形容词',adv:'副词',prep:'介词',conj:'连词',interj:'感叹词',phrase:'短语',name:'专名',abbr:'缩写'}
  const onlineCredit='在线词典（模型编写）'
  const onlineMeanings=reply=>reply.meanings.map(m=>[partOfSpeech[m.pos]||m.pos,m.zh])
  const quote=(text,lang)=>'<div class="dictQuote'+(text.length>600?' dictLong':'')+'"><div class="dictSentence" lang="'+lang+'">'+
    esc(text)+(lang==='en'?' '+play(text):'')+'</div>'
  const offline='现在连不上翻译服务。联网后再查一次，就能看到译文。'
  async function expression(text,id){
    whole=true
    body.innerHTML=quote(text,'en')+'<div class="dictCN" data-plain><small>正在翻译…</small></div></div><div id="dictOnline"></div>'+
      '<div class="dictHint">上面的每个单词都可以点开单独查，下面列出句中的短语和单词。要讲解句子结构，可以让 Agent 来做。</div>'+
      '<div id="dictParts"><small>正在逐词查…</small></div><div id="dict-tutor">'+askButton()+'</div>'
    await Promise.all([translateInto(text,id),breakdown(text,id)])
  }
  async function translateInto(text,id){
    const reply=await translation(text,short(text)?'entry':'passage',id)
    const line=body.querySelector('.dictQuote .dictCN')
    if(!reply||!line)return
    if(reply.failed||!reply.translation){
      line.remove()
      body.querySelector('.dictHint').textContent=reply.failed==='error'?offline+'上面的每个单词都可以点开单独查。':
        '词典里没有这一整条。上面的每个单词都可以点开单独查，下面列出句中的短语和单词。要整句的翻译和讲解，可以让 Agent 来做。'
      return
    }
    const from=text.split('\n\n'), to=reply.translation.split(/\n\s*\n/)
    // Each paragraph sits above its own translation, so a long passage reads without scrolling back.
    if(from.length>1&&from.length===to.length)body.querySelector('.dictQuote').innerHTML=from.map((part,i)=>
      '<div class="dictPair"><div class="dictSentence" lang="en">'+esc(part)+' '+play(part)+'</div><div class="dictCN" data-plain>'+esc(to[i])+'</div></div>').join('')
    else line.textContent=reply.translation
    if(!reply.meanings?.length)return
    body.querySelector('#dictOnline').innerHTML=list(onlineMeanings(reply))+
      section('usage','例句',reply.examples.map(e=>'<div class="dictEntry"><div class="dictSentence" lang="en">'+esc(e.en)+' '+play(e.en)+
        '</div><div class="dictCN">'+esc(e.zh)+'</div><span class="dictCredit">'+onlineCredit+'</span></div>').join(''))
  }
  // Chinese in, English out. The local index answers first and the online answer adds when to use which.
  async function fromChinese(text,id){
    whole=true
    const local=await send('chinese',{text}).catch(()=>null)
    if(id!==revision)return
    const words=rows=>rows.length?section('words','对应的英语',rows.every(row=>row[1])?'<div class="dictFamily">'+
      rows.map(([w,z])=>link(w)+'<span>'+gloss(z)+'</span>').join('')+'</div>':links(rows.map(row=>row[0]))):''
    const more=local?.other.length?'<p data-plain lang="en">'+esc(local.other.join('; '))+'</p>':''
    body.innerHTML=quote(text,'zh-CN')+(local?.pinyin?'<small>'+esc(local.pinyin)+'</small>':'')+
      '<div data-online><small>正在翻译…</small></div></div><div id="dictParts">'+words(local?.words||[])+more+'</div>'+
      '<div id="dict-tutor">'+askButton()+'</div>'
    const reply=await translation(text,short(text)?'entry':'passage',id)
    const line=body.querySelector('[data-online]')
    if(!reply||!line)return
    if(!reply.translation){
      line.remove()
      if(!local)body.querySelector('#dictParts').innerHTML='<div class="dictHint">'+
        (reply.failed==='error'?offline:'本地词典没有查到这个词。可以让 Agent 来翻译。')+'</div>'
      return
    }
    line.innerHTML='<div class="dictSentence" lang="en">'+esc(reply.translation)+' '+play(reply.translation)+'</div>'
    if(!reply.choices?.length)return
    const listed=new Set(reply.choices.map(c=>c.en.toLowerCase()))
    const rest=(local?.words||[]).filter(row=>!listed.has(row[0]))
    body.querySelector('#dictParts').innerHTML=words(reply.choices.map(c=>[c.en,c.zh]))+
      (rest.length||more?details('离线词典里的其他对应词',(rest.length?rows(rest):'')+more):'')
  }
  // A word the offline dictionary does not list, such as new slang, in the usual entry layout.
  async function newWord(r,id){
    const reply=await translation(r.query,'entry',id)
    if(!reply?.meanings?.length)return
    body.innerHTML=render({...r,phonetic:reply.phonetic,meanings:onlineMeanings(reply),
      examples:reply.examples.map(e=>[e.en,e.zh,onlineCredit])})
  }
  async function breakdown(text,id){
    const find=async value=>{
      try{const r=await send('dictionary',{text:value});return r.meanings.length||r.guide.length||r.senses.length?r:null}
      catch{return null}
    }
    // Phrases never cross punctuation.
    const runs=text.split(/[^A-Za-z'’ -]+/).map(run=>(run.match(wordRx)||[]).map(w=>w.toLowerCase())).filter(run=>run.length)
    const phrases=[], words=[], seen=new Set([text.toLowerCase()])
    let budget=60
    for(const run of runs)for(let i=0;i<run.length;i++)for(const n of [3,2]){
      const group=run.slice(i,i+n), value=group.join(' ')
      if(group.length<n||seen.has(value)||group.every(w=>common.has(w))||group.some(w=>loose.has(w))||budget<=0)continue
      seen.add(value)
      budget--
      const r=await find(value)
      if(id!==revision)return
      if(r&&r.word.includes(' ')&&!phrases.some(row=>row[0]===r.word))phrases.push([r.word,brief(r)])
    }
    for(const word of new Set(runs.flat())){
      if(word.length<2||common.has(word)||words.length>=40)continue
      const r=await find(word)
      if(id!==revision)return
      if(r&&!words.some(row=>row[0]===r.word))words.push([r.word,brief(r)])
    }
    const target=body.querySelector('#dictParts')
    if(!target)return
    target.innerHTML=(phrases.length?section('phrases','句中的短语和搭配',parts(phrases)):'')+
      (words.length?section('words','逐词释义',parts(words)):'')||'<small>本地词典没有查到其中的单词。</small>'
  }
  async function lookup(text,push=true){
    text=passage(text).slice(0,longest)
    pick.hidden=true
    if(push&&current&&current!==text)history.push(snapshot())
    stop()
    point(null)
    const id=revision
    current=text
    whole=false
    input.value=tidy(text)
    showTrail()
    body.scrollTop=0
    loading=false
    if(!text){
      body.innerHTML='<div class="dictEmpty"><h3>查一个单词或短语</h3><p data-plain>输入英文或中文后按回车，或在学习时选中文字按 ⌘K。词条里的英文单词都可以直接点开；选中一个短语或一整句，可以查这段文字；右键可以收藏或问 Agent。← 回到上一个词，按 Esc 回到刚才的位置。</p>'+
        links(['reproduce','screen','variance','sign in'])+'</div>'
      return
    }
    body.textContent='正在查词…'
    loading=true
    const several=count(text,wordRx)>1
    try{
      if(chinese(text)){
        await fromChinese(text,id)
        if(id===revision)loading=false
        return
      }
      // The local dictionary takes at most 96 characters. Longer text is read word by word.
      const result=text.length<=96?await send('dictionary',{text}):null
      if(id!==revision)return
      if(result&&(known(result)||!several)){
        body.innerHTML=render(result)
        if(!known(result))await newWord(result,id)
      }
      else if(several)await expression(text,id)
      else body.textContent='请输入一个单词、短语或句子。'
    }catch(e){
      if(id!==revision)return
      if(several)await expression(text,id)
      else body.textContent=e.message
    }
    if(id===revision)loading=false
  }
  function open(text=''){
    if(!panel.open){
      history=[]
      current=''
      panel.showModal()
    }
    lookup(text)
    input.focus({preventScroll:true})
    input.select()
  }
  function selected(){
    const el=document.activeElement
    if(el.matches('input,textarea'))return el.value.slice(el.selectionStart,el.selectionEnd).trim()
    return String(getSelection()).trim()
  }
  function shut(){
    stop()
    pick.hidden=true
    point(null)
    panel.close()
  }
  document.addEventListener('keydown',e=>{
    if(e.isComposing||document.querySelector('#agentDialog[open]'))return
    // The Study assistant can sit on top of the dictionary. Its own keys come first.
    const above=document.querySelector('#capture[open][data-over]')
    const command=(e.metaKey||e.ctrlKey)&&!e.altKey&&!e.shiftKey
    if(command&&e.key.toLowerCase()==='k'){
      e.preventDefault()
      if(above){above.querySelector('[data-cap="lookup"]').click();return}
      if(panel.open){
        const picked=document.activeElement===input?null:chosen()
        if(picked)lookup(picked.text)
        else{input.focus({preventScroll:true});input.select()}
        return
      }
      open(selected()||document.querySelector('#capture[open] #capText')?.textContent||'')
    }else if(panel.open&&!above&&command&&e.key==='['&&history.length){
      e.preventDefault()
      restore(history.length-1)
    }else if(panel.open&&!above&&e.key==='Escape'){
      e.preventDefault()
      shut()
    }
  },true)
  let selection=''
  document.addEventListener('mousedown',e=>{
    if(e.target.closest('#dictionaryOpen'))selection=selected()
  },true)
  document.addEventListener('click',e=>{
    if(e.target.closest('#dictionaryOpen')){
      open(e.detail?selection:'')
      selection=''
    }
  })
  // A one-line field drops line breaks and joins the words around them. Keep the pasted text for the lookup.
  let pasted=''
  input.addEventListener('paste',e=>{
    const text=e.clipboardData?.getData('text/plain')||''
    if(!text.includes('\n'))return
    e.preventDefault()
    const [from,to]=[input.selectionStart,input.selectionEnd]
    const full=from===0&&to===input.value.length
    input.setRangeText(tidy(text).slice(0,longest-input.value.length+to-from),from,to,'end')
    pasted=full?passage(text).slice(0,longest):''
  })
  panel.querySelector('form').addEventListener('submit',e=>{
    e.preventDefault()
    lookup(pasted&&tidy(pasted)===tidy(input.value)?pasted:input.value)
  })
  panel.addEventListener('cancel',()=>{stop();pick.hidden=true;point(null)})
  panel.addEventListener('click',e=>{
    if(e.target===panel){
      const r=panel.getBoundingClientRect()
      if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)shut()
      return
    }
    const b=e.target.closest('[data-dict]')
    if(!b){
      // A click that only clears a selection, or the second click of a double click, opens nothing.
      if(!body.contains(e.target)||e.detail>1||hadSelection||chosen())return
      const word=wordAt(e.clientX,e.clientY)
      if(word)lookup(word.text)
      return
    }
    const {dict,value}=b.dataset
    if(dict==='close')shut()
    if(dict==='word'||dict==='pick')lookup(value)
    if(dict==='jump')document.getElementById('dict-'+value)?.scrollIntoView({block:'start'})
    if(dict==='back')restore(history.length-1)
    if(dict==='trail')restore(+value)
    if(dict==='listen')speak(value).catch(err=>{b.title=err.message})
    if(dict==='ask')ask(b)
  })
  return open
})()

// Only offline sources. Keep these out of course tasks, answers and ratings.
const dailyWordExamples = (() => {
  const requests=new Map()
  const identity=s=>s.toLowerCase().replace(/[^\p{L}\p{N}]/gu,'')
  return async (card,day,target) => {
    const word=card.w.trim().toLowerCase()
    if(!requests.has(word)){
      if(requests.size>=256)requests.delete(requests.keys().next().value)
      requests.set(word,send('examplePool',{text:word}))
    }
    let pool
    try{pool=await requests.get(word)}
    catch{requests.delete(word);pool=[]}
    if(!target.isConnected)return
    const seen=new Set(['',identity(card.ex?.[0]||'')])
    const available=[]
    for(const [line,cn,source] of [...(card.ex||[]).slice(1).map(t=>[t,'',card.src]),...pool]){
      const id=identity(line)
      if(!seen.has(id)){seen.add(id);available.push([line,source])}
    }
    const limit=card.ex?.[0]?2:3
    if(available.length>limit){
      const offset=Math.abs(Math.floor(Date.parse(day)/86400000))%available.length
      available.push(...available.splice(0,offset))
    }
    const chosen=available.slice(0,limit)
    if(!chosen.length)return
    target.innerHTML='<small>'+esc(inChinese()?'其他语境':'Other contexts')+'</small>'+
      chosen.map(([text])=>'<p>'+esc(text)+exampleSound(text)+'</p>').join('')+
      '<details><summary>'+esc(inChinese()?'例句来源':'Example sources')+'</summary>'+
      chosen.map(([,source])=>'<small>'+esc(creditText(source||'English Practice'))+'</small>').join('')+'</details>'
  }
})()
