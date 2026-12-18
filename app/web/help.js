'use strict'
icons.layersAI='M9 3h6v3H9zM4 8h16v12H4zM9 12v2m6-2v2m-6 3h6M2 11v5m20-5v5'
icons.upload='M12 16V3m-5 5 5-5 5 5M4 14v6h16v-6'
icons.copy='M8 8h12v13H8ZM4 16H3V3h12v1'
icons.down='M5 9l7 7 7-7'
icons.file='M5 2h9l5 5v15H5ZM14 2v6h5M8 12h8m-8 4h6'
icons.close='M5 5l14 14M5 19 19 5'

function renderHelp(sections){
  const entry=(id,icon,title,subtitle)=>`
    <div class="material-row">
      <span class="day-icon">${ico(icon)}</span>
      <div><strong>${L(title)}</strong><p>${L(subtitle)}</p></div>
      ${btn(ico('upload')+L('Import'),'openImport','solid',id,L(id==='vocab'?'Import vocabulary':'Import reading materials'))}
    </div>`
  $('#body').innerHTML=`<div class="help">
    <h2>${L('Add your own materials')}</h2>
    <section class="panel">
      ${entry('vocab','lists','Vocabulary Lists','Describe a situation to AI, then import the list it creates for you.')}
      ${entry('read','file','Reading Materials','Read an article as it is or turn it into a lesson with questions.')}
    </section>
    <h2>${L('How to use English Practice')}</h2>
    <section class="panel">
      ${sections.map(([id,paragraphs])=>`<details>
        <summary>${ico(id)}${L(pages[id])}${ico('down')}</summary>
        <div>${paragraphs.map(p=>'<p>'+p+'</p>').join('')}</div>
      </details>`).join('')}
    </section></div>`
}

const imports=(()=>{
  const dialog=document.createElement('dialog')
  dialog.id='importDialog'
  dialog.setAttribute('aria-labelledby','importTitle')
  document.body.append(dialog)
  const find=sel=>dialog.querySelector(sel)
  let fromPacks=false, view, target, pending, busy=false, revision=0, onboarding=false

  const vocabExample={
    name:'Product demos',
    words:[{word:'roll out',meaning:'to introduce something gradually',example:'We will roll out the update next week.'}]
  }
  const vocabTable='# Product demos\n\n| Word | Meaning | Example |\n| --- | --- | --- |\n| roll out | to introduce something gradually | We will roll out the update next week. |'
  const articleExample='# A small change\n\nOn Monday we invited five customers to try our new search feature.\n\nBy Friday, we had fixed two problems they found.'
  function instructions(kind){
    if(kind==='vocab'){
      const intro=inChinese()?
        '先和我聊清楚一个真实的英语使用场景。问我在跟谁交流、想完成什么、哪些话听不懂或说不出来。再确认我的英语水平和需要的词条数量。等我回答后，按这个场景选出我常会听到的单词和能直接说出口的短语。每条配简短的英文释义和符合这个场景的英文例句。':
        'First ask about a real situation where I use English. Who am I talking to, what do I want to accomplish, and what do I struggle to understand or say? Check my English level and how many entries I want. Wait for my answers before creating the list. Choose words I am likely to hear and phrases I can use in that situation. Give each a short English definition and a natural example from that situation.'
      const format=inChinese()?
        '请生成可下载的 English Practice UTF-8 JSON 文件，不要修改应用或数据库。包含 1 至 5000 个不重复的词条，name 最多 80 个字符，word、meaning、example 必须是单行文字，长度分别不超过 120、600、1000 个字符。请检查 JSON，以下内容仅展示格式。':
        'Return a downloadable UTF-8 .json file for English Practice. Do not edit the app or database. Use 1–5000 unique entries. Limit name to 80 characters. Use single lines for word, meaning and example with limits of 120, 600 and 1000 characters. Validate JSON. Example structure only:'
      return [intro,format,JSON.stringify(vocabExample,null,2)].join('\n\n')
    }
    const intro=inChinese()?
      '请向我要文章或主题和英语水平。依据我提供的内容，制作一节 English Practice 阅读课，输出一个可下载的 UTF-8 JSON 文件。不要修改应用或数据库。不要编造来源。':
      'Ask for my article or topic and English level. Create an English Practice reading lesson from my material. Return a downloadable UTF-8 .json file. Do not edit the app or database or invent sources.'
    const spec=inChinese()?
      'title 为英文标题，body 为 100 至 450 个英文单词的正文，用换行符分段。topic 为主题，zh 为中文提示。知道来源时才填 source 和 HTTPS 格式的 url。words 包含 2 至 6 个不重复的重点词。quiz 必须有 3 道不同的英文题，每题是数组，依次是题干、3 个不同的英文选项组成的数组、整数答案序号（从 0 开始）和英文解析。请核对答案和格式。以下只展示 1 题，交付时务必写满 3 题。':
      'Use an English title, body of 100–450 English words with paragraph breaks, topic, Chinese help in zh, and 2–6 distinct key words in words. Include source and HTTPS url only when known. quiz must contain exactly 3 different English questions. Each is [question, three distinct options, integer correct index starting at 0, explanation]. Verify the answers and JSON. This example shows only one question. Return all three.'
    return [intro,spec,JSON.stringify({title:'A small change',topic:'Product testing',body:'…',zh:'…',words:['feedback','search'],quiz:[['When did the test start?',['Monday','Tuesday','Friday'],0,'The first paragraph says it started on Monday.']]},null,2)].join('\n\n')
  }
  const action=(id,label,cl='',icon='')=>`<button type="button" data-import="${id}" class="${cl}">${icon?ico(icon):''}${L(label)}</button>`
  function frame(title,body){
    dialog.innerHTML=`<button class="dismiss" data-import="close" aria-label="${L('Close')}">${ico('close')}</button>
      <h2 id="importTitle" tabindex="-1" autofocus>${L(title)}</h2>
      ${body}
      <div class="import-message" role="status" aria-live="polite"></div>`
    if(fromPacks||onboarding&&view!=='welcome'){
      find('h2').insertAdjacentHTML('beforebegin',action(fromPacks?'collections':'welcome','Back','welcome-back'))
    }
    dialog.scrollTop=0
    if(dialog.open)find('h2').focus({preventScroll:true})
  }
  function picker(kind){
    const vocab=kind==='vocab'
    return `<div class="file-drop" data-drop="${kind}">
      ${action('choose',vocab?'Drop a file here or':'Drop an article here or','pick-file','upload').replace('</button>',' <b>'+L('choose a file')+'</b></button>')}
      <div class="format-help"><span>${vocab?L('JSON or Markdown'):'Markdown (.md)'}</span>${action('example','View example','sample-link')}</div>
    </div>
    <div class="import-example" hidden>
      ${vocab?'JSON<pre>'+esc(JSON.stringify(vocabExample,null,2))+'</pre>':''}
      Markdown<pre>${esc(vocab?vocabTable:articleExample)}</pre>
    </div>`
  }
  const reference=()=>`<strong>${L('Built-in lists are for reference only.')}</strong>`
  function welcome(){
    if(!onboarding&&dialog.open)return
    onboarding=true
    view='welcome'
    target=''
    pending=null
    const language=inChinese()?'en':'zh-CN'
    const option=(kind,icon,title,hint)=>`
      <button type="button" class="welcome-choice" data-import="${kind}">
        <span class="day-icon">${ico(icon)}</span>
        <span><strong>${L(title)}</strong><span>${L(hint)}</span></span>${ico('next')}
      </button>`
    frame('What would you like to learn?',`
      <div class="welcome-top">
        <button type="button" lang="${language}" data-import="language">${ico('language')}${inChinese()?'English':'简体中文'}</button>
      </div>
      <p>${L('Tell AI where you use English and what you find hard to say. Ask it to build a list for those situations.')}</p>
      <div class="welcome-options">
        ${option('vocab','vocab','Import a vocabulary list','Copy the instructions for AI or import a file you already have.')}
        ${option('read','read','Import an article','Read along with the audio or add a lesson with questions.')}
      </div>
      <div class="welcome-footer">
        <small>${reference()}<br>${L('You can import later from Help.')}</small>
        ${action('start','Start with built-in vocabulary','solid')}
      </div>`)
    if(!dialog.open)dialog.showModal()
    else find('h2').focus()
  }
  function chooseBuiltIn(){
    if(locked||busy)return
    fromPacks=false
    pending=null
    view='collections'
    const list=Object.keys(packNames).filter(id=>id!=='original'||!onboarding)
    const samples={
      general:'breakfast, weekend, ticket',ielts:'accommodation, transport, pollution',
      toefl:'campus, tuition, scholarship',ai:'harness, memory, context',
      original:L('Developer conversations, sports and reading')
    }
    const options=list.map(id=>{
      const keys=builtins[id]
      const current=!onboarding&&(P.builtin||'original')===id
      const n=keys?.filter(k=>S.skills[k]?.['识义']).length
      const count=keys?(n?num(n)+' / ':'')+num(keys.length)+(inChinese()?' 个词条':' terms'):''
      return `<button type="button" class="welcome-choice" data-import="selectPack" data-pack="${id}" ${current?'aria-current="true"':''}>
        <span class="day-icon">${ico(id==='ai'?'layersAI':id==='general'?'vocab':id==='original'?'today':'read')}</span>
        <span><strong>${L(packNames[id])}</strong><span>${samples[id]}</span></span>
        <small>${current?L('Current')+' ':''}${count}</small>${ico('next')}
      </button>`
    }).join('')
    frame('Choose built-in vocabulary',`
      <p>${reference()} ${L('For a personal list, tell AI which situations you want to practice and ask it to choose the words and phrases.')} ${action('personal','How to build a list with AI','sample-link')}</p>
      <div class="welcome-options collection-options">${options}</div>
      <p class="fine-print">${L('Switching lists keeps your review dates.')}</p>
      <p class="fine-print">${L('IELTS and TOEFL use ECDICT tags. These are unofficial study lists.')}</p>
      <p class="fine-print">${L('AI starts with 100 terms in context, followed by English and Chinese terminology from GIST.')}</p>`)
    if(dialog.open)find('h2').focus()
    else dialog.showModal()
  }
  async function selectPack(id){
    if(!Object.hasOwn(packNames,id))return
    busy=true
    try{
      if(running)await timeSave()
      await send('choosePack',{id})
      activeListId=''
      listSession=null
      stage=id==='original'?'':'focus'
      page='vocab'
      freePractice=false
      await load(stage)
      dialog.close()
    }catch(e){message(e.message)}
    finally{busy=false}
  }
  function show(){
    const vocab=view==='vocab'
    const fields=`<input id="importFile" type="file" hidden>`
    if(vocab){
      frame('Import vocabulary',`
        <label class="import-target">${L('Add to')}
          <select id="importTarget"><option value="">${L('New vocabulary list')}</option>
            ${vocabularyLists.map(l=>`<option value="${esc(l.id)}">${esc(l.name)}</option>`).join('')}
          </select>
        </label>
        <p>${L('Paste the instructions into Codex, Claude or another AI assistant. Talk through a real situation, then ask it to create a file to import here.')}</p>
        <blockquote>${L('“I can demo our product in English, but I get stuck when customers ask about pricing. Help me practice explaining what each plan includes.”')}</blockquote>
        ${action('copy','Copy instructions','solid','copy')}
        <hr><h3>${L('Already have a file?')}</h3>
        ${picker('vocab')}${fields}
        <p class="fine-print">${L('Your notes and review history stay with each word.')}</p>`)
      find('select').value=target
    }else{
      frame('Import reading materials',`
        <h3>${L('Read the original')}</h3>
        <p>${L('Keep the full text. Listen, look up words and take notes.')}</p>
        ${picker('article')}${fields}
        <hr><h3>${L('Create a lesson')}</h3>
        <p>${L('Give your article and these instructions to Codex, Claude Code, DeepSeek Harness or another coding agent.')}</p>
        <blockquote>${L('“Turn this article into a short English lesson with key vocabulary and three reading questions.”')}</blockquote>
        <div class="row">${action('copy','Copy instructions','solid','copy')}
          ${action('lesson','Import lesson (.json)','border','upload')}</div>
        <p class="fine-print">${L('You’ll find both in your Reading library.')}</p>`)
    }
  }
  function open(id){
    if(dialog.open||locked)return
    revision++
    view=id
    target=page==='vocab'?activeListId:''
    pending=null
    show()
    dialog.showModal()
  }
  function message(error,kind){
    const area=find('.import-message')
    area.textContent=error
    if(kind)area.insertAdjacentHTML('beforeend',action('fix','Copy repair instructions','sample-link'))
    area.scrollIntoView({block:'nearest'})
  }
  function preview(data){
    const {kind}=pending
    let details
    if(kind==='vocab'){
      const counts=inChinese()?
        meta(`新增 ${num(data.count)} 个词条`,data.studied?`其中 ${num(data.studied)} 个学过`:'',data.skipped?`跳过 ${num(data.skipped)} 个重复词条`:''):
        meta(`${num(data.count)} to add`,data.studied?`${num(data.studied)} previously studied`:'',data.skipped?`${num(data.skipped)} duplicates skipped`:'')
      details=`<p>${counts}</p>
        ${data.conflicts.length?'<p class="error">'+L('Kept the first definition and example for')+' '+esc(data.conflicts.join(', '))+'</p>':''}
        ${data.sample.map(e=>`<div class="preview-word"><b>${esc(e.word)}</b><br>${esc(e.meaning)}<br><small>${esc(e.example)}</small></div>`).join('')}`
    }else{
      const lesson=kind==='lesson'
      const today=todayArticle()
      details=`<p>${meta(num(data.count)+' '+L('words'),lesson?L('3 questions'):'')}</p>
        <p class="preview-text">${esc(data.sample)}${data.sample.length===300?'…':''}</p>
        ${lesson?'<p>'+esc(data.words.join(inChinese()?'、':', '))+'</p>':''}
        ${lesson&&(!today||!answers(today).length)?`<label class="assign-lesson"><input type="checkbox" id="assignLesson">${L('Use this lesson for today’s reading')}</label>`:''}`
    }
    frame('Review import',`<h3>${esc(data.title)}</h3>${details}
      <div class="buttons">${action('back','Back','border')}${action('confirm','Import','solid','upload')}</div>`)
  }
  function fileKind(filename){
    const json=/\.json$/i.test(filename)
    if(!json&&!/\.(md|markdown)$/i.test(filename))throw Error(L('Choose a JSON or Markdown file.'))
    return view==='vocab'?'vocab':json?'lesson':'article'
  }
  async function inspect(files){
    if(busy||!dialog.open||!find('#importFile'))return
    const version=revision
    const selector=find('#importTarget')
    if(selector)selector.disabled=true
    pending=null
    busy=true
    try{
      if(files.length!==1)throw Error(L('Choose one file at a time.'))
      const file=files[0],kind=fileKind(file.name)
      if(file.size>8388608)throw Error(L('Choose a file up to 8 MB.'))
      let raw
      try{raw=new TextDecoder('utf-8',{fatal:true}).decode(await file.arrayBuffer())}
      catch{throw Error(L('Could not read the file. Save it as UTF-8 and try again.'))}
      if(version!==revision)return
      pending={kind,raw,filename:file.name,target,language:uiLanguage}
      const data=await send('previewMaterial',pending)
      if(version===revision)preview(data)
    }catch(e){
      if(version===revision)message(e.message,pending?.kind)
    }finally{
      if(selector)selector.disabled=false
      busy=false
    }
  }
  async function confirm(){
    if(!pending||busy)return
    busy=true
    const assign=!!find('#assignLesson')?.checked
    const kind=pending.kind
    find('[data-import=confirm]').disabled=true
    try{
      if(running)await timeSave()
      const data=await send('importMaterial',pending)
      pending=null
      dialog.close()
      if(kind==='vocab'){
        page='vocab';activeListId=data.id;listQuery='';listOffset=0;stage=''
      }else{
        page='read';articleID=data.id
        if(assign){
          P.course.article=data.id
          P.course.tasks.read=[data.id]
          await save('course',P.course)
        }
      }
      await load()
      toast(L('Imported'))
    }catch(e){
      if(dialog.open){
        message(e.message)
        find('[data-import=confirm]').disabled=false
      }else error(e)
    }finally{busy=false}
  }
  dialog.addEventListener('change',e=>{
    if(e.target.id==='importTarget'){
      target=e.target.value
      pending=null
      find('.import-message').replaceChildren()
    }
    if(e.target.id==='importFile'&&e.target.files.length)inspect([...e.target.files])
  })
  dialog.addEventListener('cancel',e=>{
    if(busy)e.preventDefault()
    else if(fromPacks){e.preventDefault();chooseBuiltIn()}
    else if(onboarding&&view!=='welcome'){e.preventDefault();welcome()}
  })
  dialog.addEventListener('close',()=>{
    if(dialog.open)return
    onboarding=false
    fromPacks=false
    pending=null
    revision++
    dialog.replaceChildren()
  })
  dialog.addEventListener('click',async e=>{
    const button=e.target.closest('[data-import]')
    if(!button||busy)return
    const id=button.dataset.import
    if(id==='close')return dialog.close()
    if(id==='welcome')return welcome()
    if(id==='collections')return chooseBuiltIn()
    if(id==='personal'){
      fromPacks=true
      target=''
      view='vocab'
      show()
      find('h2').focus()
      return
    }
    if(id==='selectPack')return selectPack(button.dataset.pack)
    if(view==='welcome'){
      if(id==='start')return chooseBuiltIn()
      if(id==='language'){
        busy=true
        try{
          await changeLanguage(button.lang)
          welcome()
          find('[data-import=language]').focus({preventScroll:true})
        }catch(e){message(e.message)}
        finally{busy=false}
        return
      }
      if(id==='vocab'||id==='read'){
        view=id
        show()
        find('h2').focus()
      }
      return
    }
    if(id==='back'){pending=null;return show()}
    if(id==='confirm')return confirm()
    if(id==='example'){
      const el=find('.import-example')
      el.hidden=!el.hidden
      button.setAttribute('aria-expanded',!el.hidden)
      if(!el.hidden)el.scrollIntoView({block:'nearest'})
    }
    if(id==='copy'||id==='fix'){
      const kind=id==='fix'?pending.kind:view==='vocab'?'vocab':'lesson'
      const issue=find('.import-message').firstChild?.textContent
      const repair=inChinese()?'请修复我提供的文件，保留原有内容。错误信息为 ':'Please fix the file I supply without changing its meaning. Import error: '
      const spec=kind==='article'?L('Use UTF-8 Markdown. Start with # Title, then add the English article in paragraphs.'):instructions(kind)
      try{
        await send('copy',{text:id==='fix'?repair+issue+'\n'+spec:spec})
        const old=button.innerHTML
        button.innerHTML=ico('copy')+L('Copied')
        button.disabled=true
        setTimeout(()=>{button.innerHTML=old;button.disabled=false},1700)
      }catch(e){message(e.message)}
    }
    if(id==='choose'||id==='lesson'){
      const input=find('#importFile')
      input.accept=view==='vocab'?'.md,.markdown,.json':id==='lesson'?'.json':'.md,.markdown'
      input.value=''
      input.click()
    }
  })
  for(const event of ['dragover','drop'])document.addEventListener(event,e=>{
    if(!e.dataTransfer.files.length&&!Array.from(e.dataTransfer.types).includes('Files'))return
    e.preventDefault()
    const drop=find('[data-drop]')
    if(!dialog.open||!drop)return
    drop.classList.toggle('dragging',event==='dragover')
    if(event==='drop')inspect([...e.dataTransfer.files])
  })
  dialog.addEventListener('dragleave',e=>{
    if(!dialog.contains(e.relatedTarget))find('[data-drop]')?.classList.remove('dragging')
  })
  return {open,welcome,picker:chooseBuiltIn}
})()
