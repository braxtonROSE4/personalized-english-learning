'use strict'
// A separate modal keeps the question, draft, selection and notebook dialog alive.
const openDictionary = (() => {
  const panel = document.createElement('dialog')
  panel.id='dictionary'
  panel.dataset.label='Dictionary'
  panel.innerHTML='<header><div class="row"><button data-dict="back" data-label="Back" aria-label="Back" data-title="Back" title="Back">←</button>'+
    '<strong data-caption="Dictionary">Dictionary</strong><small>⌘K</small><button data-dict="close" data-label="Close" aria-label="Close" data-title="Close (Esc)" title="Close (Esc)">✕</button></div>'+
    '<form><input type="search" data-label="Search dictionary" aria-label="Search dictionary" maxlength="96" data-placeholder="Search a word or phrase" placeholder="Search a word or phrase" spellcheck="false" autocomplete="off" autofocus>'+
    '<button type="submit" data-caption="Search">Search</button></form></header><div id="dictBody" tabindex="0" lang="zh-CN"></div>'
  document.body.append(panel)
  const input=panel.querySelector('input'), body=panel.querySelector('#dictBody')
  const back=panel.querySelector('[data-dict="back"]')
  let history=[], current='', revision=0, job=null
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
  function render(r){
    const w=r.word
    const direct=C?.['单词/'+r.query]
    const card=direct?.ex?.length ? direct : C?.['单词/'+w] || Object.values(C||{}).find(c=>c.spoken&&c.w.toLowerCase()===w)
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
      '<p>中文释义和词形取自 ECDICT，部分用法来自课程和补充学习材料。分义和词族关系取自 Princeton WordNet、Chinese Open Wordnet 和 MorphyNet。句法由 spaCy 在本机分析，可能有误。例句使用课程、Tatoeba 和 Wikipedia 语料，作者或文章地址见各条例句。语料例句展示原句中的用法，可能对应其他义项。</p>')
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
    const request=inChinese()?'请用中文讲解这个英语单词或短语。按常用程度逐条列出词性和中文义项，每义配一个自然搭配、一句英语例句和中文翻译。区分派生词和词形变化，派生词注明词性和中文义。优先软件、工作和日常语境。不确定的内容不编造。若拼写有误先指出。':'Explain this English word or phrase in simple English. Include the most common meanings, parts of speech, a natural collocation and a short example for each. Point out any likely spelling issue.'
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
  async function lookup(text,push=true){
    stop()
    const id=revision
    text=text.trim()
    if(push&&current&&current!==text)history.push([current,body.scrollTop])
    current=text
    input.value=text
    back.disabled=!history.length
    body.scrollTop=0
    if(!text){
      body.innerHTML='<div class="dictEmpty"><h3>查一个单词或短语</h3><p>输入英文后按回车，或在学习时选中文字按 ⌘K。按 Esc 回到刚才的位置。</p>'+
        links(['reproduce','screen','variance','sign in'])+'</div>'
      return
    }
    body.textContent='正在查词…'
    try{
      const result=await send('dictionary',{text})
      if(id===revision)body.innerHTML=render(result)
    }catch(e){if(id===revision)body.textContent=e.message}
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
  document.addEventListener('keydown',e=>{
    if(e.isComposing||document.querySelector('#agentDialog[open]'))return
    if((e.metaKey||e.ctrlKey)&&!e.altKey&&!e.shiftKey&&e.key.toLowerCase()==='k'){
      e.preventDefault()
      if(panel.open&&document.activeElement===input){input.select();return}
      open(selected()||document.querySelector('#capture[open] #capText')?.textContent||'')
    }else if(panel.open&&e.key==='Escape'){
      e.preventDefault()
      stop();panel.close()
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
  panel.querySelector('form').addEventListener('submit',e=>{e.preventDefault();lookup(input.value)})
  panel.addEventListener('cancel',stop)
  panel.addEventListener('click',async e=>{
    if(e.target===panel){
      const r=panel.getBoundingClientRect()
      if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom){stop();panel.close()}
      return
    }
    const b=e.target.closest('[data-dict]')
    if(!b)return
    const {dict,value}=b.dataset
    if(dict==='close'){stop();panel.close()}
    if(dict==='word')lookup(value)
    if(dict==='jump')document.getElementById('dict-'+value)?.scrollIntoView({block:'start'})
    if(dict==='back'&&history.length){
      const [text,top]=history.pop()
      const expected=revision+1
      await lookup(text,false)
      if(revision===expected)body.scrollTop=top
    }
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
