'use strict'
const voiceSettings=(()=>{
  let status, timer, preload, revision=0, pending=false, confirmation='', requested=false
  icons.voiceWave='M3 10v4m4-8v12m5-15v18m5-15v12m4-8v4'
  icons.voiceCache='M4 5c0-4 16-4 16 0v14c0 4-16 4-16 0ZM4 5c0 4 16 4 16 0M4 12c0 4 16 4 16 0'
  const bytes=n=>n>=1e9?(n/1e9).toFixed(2)+' GB':n>=1e6?(n/1e6).toFixed(1)+' MB':n?Math.ceil(n/1000)+' KB':'0 MB'
  const button=(cmd,label,css='border')=>`<button type="button" data-voice-action="${cmd}" class="${css}">${L(label)}</button>`
  const info=(icon,title,hint)=>`<div class="preference-info">${ico(icon)}<div><h2>${L(title)}</h2><p>${hint}</p></div></div>`
  function paint(){
    const slot=$('#voiceOptions')
    if(!slot||!status)return
    const {mode,transfer,available,external,installed,supported,worker,total,downloaded,error,cache}=status
    const natural=mode==='natural'
    const active=['downloading','pausing','installing'].includes(transfer)
    const incomplete=['paused','error'].includes(transfer)
    const hint=natural?(worker==='loading'?'Preparing natural voices. System speech is available now.':
          worker==='failed'?'Natural voices could not start. Using system speech.':
          'Natural voices run on this Mac.'):'Use the voices included with macOS.'
    const toggle=(id,text)=>`<button type="button" data-voice-action="${id}" aria-pressed="${mode===id}" ${active?'disabled':''}>${L(text)}</button>`
    let detail=''
    if(active||incomplete){
      const progress=`<progress aria-label="${L('Download progress')}" max="${total}" value="${downloaded}"></progress>`
      const caption=error?(error==='disk'?'Free up space on this Mac, then retry.':'Download interrupted. Check your network and retry.'):
        ({downloading:'Downloading voices',paused:'Download paused',pausing:'Pausing…',installing:'Installing voices…'})[transfer]
      const action=transfer==='downloading'?button('pause','Pause download'):incomplete?button('download',error?'Retry':'Resume download'):''
      detail=`<div class="voiceTransfer"><div class="split"><b>${L(caption)}</b><small>${bytes(downloaded)} / ${bytes(total)}</small></div>
        ${progress}<div class="row">${action}${incomplete?button('remove','Discard download','quiet'):''}</div></div>`
    }else if(requested&&!available){
      detail=supported?`<div class="voiceTransfer"><b>${L('Natural voices')} (${bytes(total)})</b>
       <p>${L('Download once for offline playback. Allow 5 GB of free space. Your learning materials stay on this Mac.')}</p>
       <div class="row">${button('download','Download and use','solid')}${button('dismiss','Cancel','quiet')}</div></div>`:
       `<p class="voiceHint">${L('Natural voices require Apple silicon and macOS 14 or later.')}</p>`
    }else if(worker==='failed'&&natural){
      detail=button('natural','Retry')
    }
    let storage=''
    if(cache||installed||external&&natural){
      const actions=(cache?button('clean','Clear cache'):'')+(installed?button('remove','Delete models','quiet'):'')
      const size=`${L('Cached audio')} (${bytes(cache)})`
      const tip=external&&natural?L('Existing shared models stay on this Mac.'):installed?L('Voice models are installed on this Mac.'):''
      storage=`<section class="preference">${info('voiceCache','Audio storage',size+(tip?'<br>'+tip:''))}
         <div class="row">${actions}</div></section>`
    }
    const confirm=confirmation?`<div class="voiceTransfer" role="alert"><p>${L(confirmation==='clear'?
        'Clear saved audio? Your words, notes and progress will stay.':installed?
        'Delete downloaded models and switch to system speech? Your cached audio and study data will stay.':
        'Discard this download? You will need to start again.')}</p>
      <div class="row">${button('confirm',confirmation==='clear'?'Clear cache':installed?'Delete models':'Discard download','border')}
      ${button('dismiss','Cancel','quiet')}</div></div>`:''
    const focus=slot.contains(document.activeElement)?document.activeElement.dataset.voiceAction:null
    slot.innerHTML=`<section class="preference">${info('voiceWave','Voice quality',L(hint))}
        <div class="preference-options" role="group" aria-label="${L('Voice quality')}">${toggle('system','System')+toggle('natural','Natural')}</div>
        ${detail}</section>${storage}${confirm}`
    if(focus)slot.querySelector('[data-voice-action="'+focus+'"]')?.focus({preventScroll:true})
  }
  async function update(command='status'){
    if(pending&&command==='status')return
    const seq=++revision
    pending=true
    clearTimeout(timer)
    try{
      const result=await send('voiceControl',{command})
      if(seq!==revision||!result?.mode)return
      status=result
      paint()
      if(['downloading','installing','pausing'].includes(status.transfer)||status.worker==='loading'){
        timer=setTimeout(()=>update(),850)
      }
    }catch(e){
      if($('#voiceOptions'))$('#voiceOptions').textContent=L('Voice settings unavailable. System speech is still available.')
    }finally{if(seq===revision)pending=false}
  }
  document.addEventListener('click',e=>{
    const b=e.target.closest('[data-voice-action]')
    if(!b||!status||b.disabled)return
    let cmd=b.dataset.voiceAction
    if(cmd==='confirm')cmd=confirmation
    confirmation=''
    requested=false
    if(cmd==='clean'||cmd==='remove'){
      confirmation=cmd==='clean'?'clear':'delete'
      paint()
      const confirm=$('[data-voice-action="confirm"]')
      confirm?.focus({preventScroll:true})
      confirm?.scrollIntoView({block:'nearest'})
      return
    }
    if(cmd==='natural'&&(!status.available||!status.supported)){
      requested=true;paint()
      $('#voiceOptions .voiceTransfer')?.scrollIntoView({block:'nearest'})
      return
    }
    if(cmd==='dismiss'){paint();return}
    b.disabled=true
    update(cmd)
  })
  function mount(){
    requested=false
    confirmation=''
    paint()
    update()
  }
  function queue(texts){
    clearTimeout(preload)
    if(status&&status.mode==='system'&&status.transfer==='idle')return
    preload=setTimeout(()=>{
      const list=[...new Set(texts.filter(t=>typeof t==='string'&&/[A-Za-z]/.test(t)&&t.length<=1000))].slice(0,15)
      send('voiceControl',{command:'prefetch',voice:voiceOf(),texts:list}).catch(()=>{})
    },300)
  }
  function prepare(c){
    let terms=[]
    if(studyingList())terms=listSession.items.slice(listSession.pos,listSession.pos+10).map(x=>x.word)
    else {
      const items=page==='us'?spokenList.slice(spokenPos):isFreePractice()?drill.keys.slice(drill.pos):page==='vocab'?wordQueue().map(x=>x.item):daily()[stage]||[]
      terms=items.slice(0,10).map(id=>C[Array.isArray(id)?id[0]:id]?.w)
    }
    queue([c.w,state.shown,c.ex?.[0],...(state.type==='Dialogue'?(state.dialog||[]):[]),...terms])
  }
  return {mount,prepare,queue}
})()
