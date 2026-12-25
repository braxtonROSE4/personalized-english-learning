'use strict';
(() => {
  // Reuse the selected range so copying, keyboard selection and lookup remain native.
  if (window.Highlight && CSS.highlights && CSS.supports('selector(::highlight(study-selection))')) {
    document.addEventListener('selectionchange', () => {
      const selection = document.getSelection()
      const range = selection?.rangeCount && !selection.isCollapsed ? selection.getRangeAt(0) : null
      if (range) CSS.highlights.set('study-selection', new Highlight(range))
      else CSS.highlights.delete('study-selection')
      document.documentElement.classList.toggle('study-selection', !!range)
    })
  }

  const panel = document.createElement('dialog')
  panel.id = 'capture'
  panel.lang = 'zh-CN'
  panel.dataset.label='Study assistant'
  document.body.append(panel)
  const find = selector => panel.querySelector(selector)
  const tidy = s => (s||'').replace(/\s+/gu,' ').trim()
  const wordRx = /[\p{L}\p{M}\p{N}]+(?:[-'’‐‑][\p{L}\p{M}\p{N}]+)*/gu
  const token = (text,pos) => {
    for(const m of text.matchAll(wordRx)) {
      if(m.index<=pos && pos<=m.index+m[0].length) return m[0]
    }
    return ''
  }
  const sentenceAt = (text,pos) => {
    if(Intl.Segmenter) {
      const parts = new Intl.Segmenter('en',{granularity:'sentence'}).segment(text)
      for(const part of parts) if(pos < part.index+part.segment.length) return tidy(part.segment)
    }
    return tidy(text)
  }
  // A secondary click in WebKit can replace a manual selection before contextmenu.
  let prior=null, active=null, job=null, generation=0, drag=null
  const editing = el => el.matches('textarea,input[type=text],input:not([type]),input[type=search]')
  function selection(e) {
    const el=e.target
    if(editing(el))return tidy(el.value.slice(el.selectionStart,el.selectionEnd))
    const s=getSelection()
    if(!s || s.isCollapsed || !s.rangeCount)return ''
    const r=s.getRangeAt(0)
    if(![...r.getClientRects()].some(b=>e.clientX>=b.left-2&&e.clientX<=b.right+2&&e.clientY>=b.top-2&&e.clientY<=b.bottom+2))return ''
    if(!r.intersectsNode(el))return ''
    const fragment=r.cloneContents()
    fragment.querySelectorAll('.key,svg').forEach(n=>n.remove())
    return tidy(fragment.textContent||s.toString())
  }
  document.addEventListener('mousedown',e=>{
    prior=null
    if(e.button===2||e.ctrlKey)prior={text:selection(e),target:e.target,time:Date.now()}
    drag=e.button===0&&e.target.closest('.options button,.pick')?{x:e.clientX,y:e.clientY}:null
  },true)
  document.addEventListener('click',e=>{
    if(drag && e.detail && Math.hypot(e.clientX-drag.x,e.clientY-drag.y)>4 && !getSelection().isCollapsed){
      e.preventDefault();e.stopImmediatePropagation()
    }
    drag=null
  },true)
  function inspect(e) {
    let el=e.target
    // A dictionary entry is built from short blocks. Its nearest block is the sentence.
    const entry=el.closest('#dictionary')
    const chosen=prior?.target===el&&Date.now()-prior.time<2000?prior.text:selection(e)
    prior=null
    let term='',line='',context=''
    const option=el.closest('button[data-do="answer"],button[data-do="quiz"]')
    if(option){
      line=tidy(option.dataset.do==='answer'?option.dataset.v:option.textContent)
      if(!line) return
      term=line
    }
    if(editing(el)){
      if(!chosen)return
      context=chosen
    } else {
      const caret=document.caretRangeFromPoint?.(e.clientX,e.clientY)
      const n=caret?.startContainer
      if(n?.nodeType===3 && el.contains(n) && !n.parentElement.closest('.key')){
        let pos=caret.startOffset, text=n.data
        const block=n.parentElement.closest(entry?'button,div,p,li,summary,h2,h3':'p,h1,h2,h3,.sentence,.eng,.pick,summary,li,.reading')
        if(block && !option){
          const range=document.createRange()
          range.selectNodeContents(block)
          range.setEnd(n,pos)
          pos=range.toString().length
          text=block.textContent
        }
        const word=token(text,pos)
        if(word && (!option || /\s/.test(line)))term=word
        if(!line)line=sentenceAt(text,pos)
      }
      if(!line && el.matches('b,span,p,h1,h2,h3,summary,small,li,.eng,.sentence,.reading,.cue,button')) line=tidy(el.innerText)
      context=line
    }
    if(chosen){
      term=chosen
      line=chosen
    }
    if(!term)term=line
    if(!term||!/[\p{L}\p{N}]/u.test(term))return
    const source=entry?'Dictionary · '+entry.querySelector('input').value:page==='read'&&article(articleID)?[article(articleID).title,article(articleID).url].filter(Boolean).join(' '):
      dlg.open?'My words':pages[page]+(isFreePractice()?' ('+drill.kind+')':'')
    const long=line || chosen || term
    return {term,line:long,context,source,asPhrase:/\s/.test(term),inside:!!entry}
  }
  function stop() {
    generation++
    if(job!==null)send('cancel',{token:job}).catch(()=>{})
    job=null
  }
  function close(){
    stop()
    panel.close()
  }
  panel.addEventListener('cancel',e=>{e.preventDefault();close()})
  panel.addEventListener('click',e=>{
    if(e.target!==panel)return
    const r=panel.getBoundingClientRect()
    if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)close()
  })
  function position(){
    const {x,y}=active
    panel.style.left=Math.max(10,Math.min(x+4,innerWidth-panel.offsetWidth-12))+'px'
    panel.style.top=Math.max(10,Math.min(y+5,innerHeight-panel.offsetHeight-12))+'px'
  }
  window.addEventListener('resize',()=>{if(panel.open)position()})
  const button=(id,label,cls='')=>'<button type="button" data-cap="'+id+'" class="'+cls+'">'+label+'</button>'
  function show(data,x,y){
    stop()
    active={...data,x,y}
    // Opened from a dictionary entry, this panel sits on top of the dictionary.
    panel.toggleAttribute('data-over',!!data.inside)
    const phrase=data.line!==data.term
    panel.innerHTML='<div class="split capHead"><small>'+L('Study assistant')+'</small><div class="row">'+
      button('copy',L('Copy'))+button('listen',L('Listen'))+button('close',L('Close'))+'</div></div>'+
      '<div class="capTerm"><div id="capText" tabindex="0"></div>'+button('lookup',ico('dictionary')+L('Dictionary'))+'</div>'+
      (phrase?'<div class="capSwitch">'+button('term',L('Selected word'))+button('line',L('Full sentence'))+'</div>':'')+
      '<div class="capActions">'+button('word',ico('bookmark')+' '+L('Save word'))+button('phrase',ico('book')+' '+L('Save sentence'))+'</div>'+
      '<textarea rows="2" maxlength="2000" aria-label="'+L('Your request')+'" placeholder="'+L('Ask about usage, compare similar words or request a practice question…')+'" autofocus></textarea>'+
      '<div class="split capSend"><small data-agent-hint>'+esc(assistant.hint())+'</small>'+button('ask',L('Ask Agent'),'solid')+'</div>'+
      '<div id="capStatus" role="status"></div><div id="capResult" hidden></div><div id="capSave" hidden>'+button('saveNote',L('Save answer as a note'),'border')+'</div>'
    select('term')
    panel.showModal()
    position()
    find('textarea').focus({preventScroll:true})
  }
  function select(target){
    active.target=target
    active.text=active[target]
    find('#capText').textContent=active.text
    for(const b of panel.querySelectorAll('.capSwitch button'))b.setAttribute('aria-pressed',b.dataset.cap===target)
    find('[data-cap=word]').disabled=target==='line'&&active.line!==active.term
    find('[data-cap=phrase]').textContent=target==='term'&&active.line!==active.term?L('Save the full sentence'):L('Save sentence')
    find('[data-cap=phrase]').title=active.line
    find('#capResult').hidden=find('#capSave').hidden=true
    find('#capStatus').textContent=''
    if(panel.open)position()
  }
  document.addEventListener('contextmenu',e=>{
    if(!K || e.target.closest('select,option,svg,#timer,#dictionary header,#agentDialog'))return
    const entry=e.target.closest('#dictionary')
    if(panel.open && !entry && !e.target.closest('#capResult,#capText'))return
    const data=inspect(e)
    if(!data)return
    e.preventDefault()
    e.stopPropagation()
    // This panel can be open underneath the dictionary with a question or an answer in it.
    // Keep that work and open the word in the dictionary directly.
    if(entry && panel.open && (job!==null || find('textarea').value.trim() || !find('#capResult').hidden)){
      openDictionary(data.term)
      return
    }
    if(panel.open)close()
    show(data,e.clientX,e.clientY)
  },true)
  function status(text){
    find('#capStatus').textContent=text
    position()
  }
  async function capture(kind,note=''){
    const data=active
    const text=kind==='phrase'?data.line:data.term
    const result=await send('capture',{kind,text,note,context:data.context,source:data.source})
    const k=result.key
    P[k]=result.pref
    if(result.card) {
      C[k]=result.card
      if(!K.includes(k))K.push(k)
    }
    document.querySelectorAll('[data-do="star"]').forEach(b=>{
      if(b.dataset.v!==k)return
      b.classList.add('saved')
      b.title=L('Unsave')
      b.setAttribute('aria-label',L('Unsave'))
    })
    if(page==='book'&&!dlg.open)book()
    if(active!==data)return
    const shelf=kind==='phrase'?L('Sentence notebook'):L('Word notebook')
    const message=note?L('Note saved'):result.already?L('Already saved'):
      (inChinese()?'已收藏到'+shelf:'Saved to '+shelf)
    close()
    const entry=document.querySelector('#dictionary[open]')
    if(dlg.open||entry){
      if(dlg.open&&note&&dlg.dataset.k===k){
        const area=dlg.querySelector('textarea')
        if(!area.value.includes(note))area.value=[area.value,note].filter(Boolean).join('\n\n')
      }
      const tip=document.createElement('small')
      tip.className='captureTip'
      tip.textContent=message
      ;(entry||dlg).append(tip)
      setTimeout(()=>tip.remove(),2200)
    } else toast(message)
  }
  function busy(flag){
    panel.querySelectorAll('.capSwitch button,.capActions button').forEach(b=>b.disabled=flag)
    if(!flag)find('[data-cap=word]').disabled=active.target==='line'&&active.line!==active.term
    find('[data-cap=ask]').textContent=flag?L('Stop'):L('Ask Agent')
    find('textarea').readOnly=flag
  }
  async function ask(){
    if(find('textarea').readOnly){stop();busy(false);status(L('Stopped'));return}
    const request=find('textarea').value.trim()
    if(!request){status(L('Enter a question or request first.'));find('textarea').focus();return}
    if(/^(请|帮我)?(把它|将它)?(添加|加|收录|收藏|保存|记|存)(一下|起来|入|到|进)?(我的)?(单词库|词库|生词本|句式库|短语库|句子库)?[。！!]?$/u.test(request)){
      return capture(/句|短语/.test(request)||active.target==='line'||active.asPhrase?'phrase':'word')
    }
    const query=await assistant.prepare(active.text,request)
    if(!query)return
    if(query.copied)return status(L('Copied. Paste the question into your agent.'))
    const current=++generation
    find('#capSave').hidden=find('#capResult').hidden=true
    busy(true)
    status(L('Waiting for your agent…'))
    try{
      const token=await send('ask',query)
      if(current!==generation){await send('cancel',{token});return}
      job=token
      while(current===generation){
        await new Promise(r=>setTimeout(r,450))
        if(current!==generation)return
        const answer=await send('poll',{token})
        if(current!==generation)return
        if(answer.done){
          const output=find('#capResult')
          output.textContent=answer.answer
          output.hidden=find('#capSave').hidden=false
          status('')
          output.scrollTop=0
          break
        }
      }
    }catch(e){if(current===generation)status(e.message)}
    finally{if(current===generation){job=null;busy(false);position()}}
  }
  async function handleAction(action){
    if(action==='lookup'){
      const text=active.text
      if(active.inside)close()
      return openDictionary(text)
    }
    if(action==='close')return close()
    if(action==='term'||action==='line')return select(action)
    if(action==='listen')return speak(active.text)
    if(action==='copy'){await send('copy',{text:active.text});return status(L('Copied'))}
    if(action==='ask')return ask()
    if(action==='word'||action==='phrase')return capture(action)
    if(action==='saveNote')return capture(active.target==='line'||active.asPhrase?'phrase':'word',find('#capResult').textContent)
  }
  panel.addEventListener('click',e=>{
    const b=e.target.closest('[data-cap]')
    if(b)handleAction(b.dataset.cap).catch(err=>status(err.message))
  })
  panel.addEventListener('keydown',e=>{
    if(e.key==='Enter'&&e.target.matches('textarea')&&!e.shiftKey&&!e.isComposing){
      e.preventDefault()
      if(!e.target.readOnly)ask().catch(err=>status(err.message))
    }
  })
})()
