'use strict'
const assistant = (() => {
  icons.assistant='M4 4h16a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1h-9l-6 4v-4H4a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1ZM8 9h8m-8 4h5'
  const dialog=document.createElement('dialog')
  dialog.id='agentDialog'
  dialog.setAttribute('aria-labelledby','agentHeading')
  document.body.append(dialog)
  const names={codex:'Codex',claude:'Claude Code',dsh:'DeepSeek Harness (DSH)',manual:'Other agent'}
  const setup={
    codex:['https://developers.openai.com/codex/cli/','Install Codex CLI. In Terminal, run codex login and sign in with your own account.'],
    claude:['https://code.claude.com/docs/en/setup','Install Claude Code. In Terminal, run claude auth login and sign in.'],
    dsh:['https://www.deepseek.com/harness/en/','Open DeepSeek Harness and set up your account or model in the desktop app.']
  }
  const selected=()=>P.assistantProvider
  const name=id=>L(names[id]||'Choose an agent')
  const find=s=>dialog.querySelector(s)
  const hint=()=>!selected()?L('Choose an agent before sending.'):selected()==='manual'?L('Copies your question for you to paste.') :
    L('Send the selection and question to {agent}.').replace('{agent}',name(selected()))
  function settings(){
    return `<section class="preference"><div class="preference-info">${ico('assistant')}<div>
      <h2>${L('AI assistant')}</h2><p>${L('Choose how to ask about words and sentences.')}</p></div></div>
      <button class="border agentChoice" type="button" data-agent-open>${name(selected())}<span aria-hidden="true">›</span></button></section>`
  }
  function refresh(){
    document.querySelectorAll('[data-agent-hint]').forEach(el=>el.textContent=hint())
    const button=document.querySelector('[data-agent-open]')
    if(button)button.firstChild.nodeValue=name(selected())
  }
  document.addEventListener('click',e=>{
    if(e.target.closest('[data-agent-open]'))choose(false)
  })
  async function choose(asking){
    if(dialog.open)return
    let provider=selected(),rev=0,testing=null,chosen=null
    const available=await send('agents').catch(()=>({}))
    if(dialog.open)return
    provider=provider||Object.keys(names).find(id=>available[id])||'codex'
    dialog.innerHTML=`<div class="split"><h2 id="agentHeading">${L('Choose an agent')}</h2>
      <button data-agent-close aria-label="${L('Close')}">✕</button></div>
      <p>${L('Use your own account. You can study without an agent.')}</p>
      <fieldset aria-label="${L('AI assistant')}">${Object.keys(names).map(id=>`<label>
      <input type="radio" name="agent" value="${id}" ${provider===id?'checked':''}><strong>${name(id)}</strong>
      <small>${id==='manual'?L('Copy and paste'):L(available[id]?'Detected':'Not found')}</small></label>`).join('')}</fieldset>
      <div id="agentDetails"></div>
      <div class="agentFooter"><button data-agent-close>${L('Not now')}</button>
      <button class="solid" data-agent-use></button></div>`
    const use=find('[data-agent-use]')
    const details=find('#agentDetails')
    const cancelTest=()=>{
      if(testing!==null)send('cancel',{token:testing}).catch(()=>{})
      testing=null
    }
    async function update(){
      const current=++rev
      cancelTest()
      provider=find('input:checked').value
      const id=provider
      use.disabled=false
      use.textContent=L(asking?(id==='manual'?'Copy question':'Use and send'):'Save')
      if(id==='manual'){
        details.innerHTML=`<p>${L('Ask Agent copies your selection and question. Paste them into any assistant. Nothing is sent automatically.')}</p>`
        return
      }
      use.disabled=true
      details.innerHTML=`<div class="split"><strong role="status">${L('Checking…')}</strong>
        <button class="border" data-agent-test disabled>${L('Test connection')}</button></div>
        <p data-agent-tip></p><small>${L('The test uses “Hello” and counts toward your usage.')}</small>`
      const status=find('[role=status]'),test=find('[data-agent-test]'),tip=find('[data-agent-tip]')
      const [url,instructions]=setup[id]
      const help=()=>`${L(instructions)} <a href="${url}">${L('Setup guide')} ↗</a>`
      try{
        const state=await send('checkAgent',{provider:id})
        if(rev!==current)return
        find('input:checked').closest('label').querySelector('small').textContent=L(state==='missing'?'Not found':'Detected')
        status.textContent=L(({signed:'Signed in',detected:'Ready to test',missing:'Not found',login:'Sign in required'})[state]||'Could not verify sign-in')
        tip.innerHTML=state==='signed'?L('Only your selection and question are sent when you ask.'):help()
        test.disabled=false
        if(['missing','login'].includes(state)){
          test.textContent=L('Check again')
          test.onclick=update
          return
        }
        use.disabled=false
        test.onclick=async()=>{
          if(testing!==null){update();return}
          status.textContent=L('Testing…')
          test.disabled=use.disabled=true
          try{
            const token=await send('testAgent',{provider:id})
            if(current!==rev){await send('cancel',{token});return}
            testing=token
            test.textContent=L('Stop')
            test.disabled=false
            while(rev===current){
              await new Promise(resolve=>setTimeout(resolve,400))
              if(rev!==current)return
              const result=await send('poll',{token})
              if(rev!==current)return
              if(result.done){
                status.textContent=L('Connected')
                tip.textContent=L('Your assistant replied to the test.')
                break
              }
            }
          }catch(e){
            if(current===rev){status.textContent=e.message;tip.innerHTML=help()}
          }finally{
            if(current===rev){
              testing=null
              test.textContent=L('Test connection')
              test.disabled=use.disabled=false
            }
          }
        }
      }catch(e){if(current===rev)status.textContent=e.message}
    }
    dialog.onchange=update
    dialog.onclick=e=>{if(e.target.closest('[data-agent-close]'))dialog.close()}
    use.onclick=async()=>{
      const id=provider
      use.disabled=true
      find('fieldset').disabled=true
      try{
        await send('chooseAgent',{provider:id})
        P.assistantProvider=id
        refresh()
        chosen=id
        dialog.close()
      }catch(e){
        details.textContent=e.message
        use.disabled=find('fieldset').disabled=false
      }
    }
    return new Promise(resolve=>{
      dialog.onclose=()=>{rev++;cancelTest();resolve(chosen)}
      dialog.showModal()
      update()
    })
  }
  async function prepare(text,request){
    const provider=selected()||await choose(true)
    if(!provider)return null
    if(provider==='manual'){
      await send('copy',{text:request+'\n\n'+text})
      return {copied:true}
    }
    return {provider,text,request}
  }
  return {settings,hint,prepare}
})()
