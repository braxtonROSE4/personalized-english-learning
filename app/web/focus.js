'use strict'
// Today's total and the current focus period are separate. Older clocks only had a total.
const focusTimer=(()=>{
  let minutes=30, session=0, anchor=0, savedAt=0
  const valid=n=>Number.isInteger(n)&&n>=1&&n<=1440
  const display=n=>String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0')
  function restore(){
    const old=P.clock, today=old?.date===S.date
    // A focus period that is still running goes on when a new study day begins.
    const kept=running?session:0
    minutes=valid(old?.minutes)?old.minutes:30
    elapsed=today?Math.max(0,old.elapsed||0):kept
    session=today?Math.min(elapsed,old.session??elapsed):kept
    savedAt=elapsed
    anchor=Date.now()
    if(session>=minutes*60)running=false
  }
  function saveClock(){
    savedAt=elapsed
    return save('clock',{date:S.date,elapsed,minutes,session})
  }
  function draw(){
    const timer=$('#timer')
    if(!timer)return
    $('#focusTime').textContent=display(session)+' / '+minutes+(inChinese()?' 分钟':' min')
    $('#timerSwitch').textContent=L(running?'Pause':session>0&&session<minutes*60?'Continue':'Start')
    timer.style.setProperty('--filled',Math.min(100,session/(minutes*60)*100)+'%')
  }
  function tick(){
    if(!running)return
    const seconds=Math.floor((Date.now()-anchor)/1000)
    if(seconds<1)return
    const amount=Math.max(0,Math.min(seconds,minutes*60-session))
    anchor+=seconds*1000
    elapsed+=amount
    session+=amount
    if(session>=minutes*60){
      running=false
      toast(L('Focus time complete.'))
    }
    if(!running||elapsed-savedAt>=5)saveClock()
    draw()
  }
  function toggle(){
    if(running){tick();running=false}
    else {
      if(session>=minutes*60)session=0
      running=true
      anchor=Date.now()
    }
    draw()
    return saveClock()
  }
  function close(){
    $('#focusForm')?.remove()
    $('#focusEdit')?.setAttribute('aria-expanded','false')
  }
  function edit(){
    if($('#focusForm')){close();return}
    const timer=$('#timer')
    $('#focusEdit').setAttribute('aria-expanded','true')
    timer.insertAdjacentHTML('beforeend',`<form id="focusForm" novalidate>
      <label for="focusMins">${L('Focus duration')}</label>
      <div class="row"><input type="number" id="focusMins" min="1" max="1440" step="1" inputmode="numeric" value="${minutes}">
      <span>${L('minutes')}</span><button class="solid" type="submit">${L('Save')}</button></div>
      <small role="alert"></small></form>`)
    const form=$('#focusForm'), input=$('#focusMins')
    input.focus()
    input.select()
    form.onkeydown=e=>{e.stopPropagation();if(e.key==='Escape'){close();$('#focusEdit').focus()}}
    form.onsubmit=async e=>{
      e.preventDefault()
      const n=input.valueAsNumber
      if(!valid(n)){
        form.querySelector('small').textContent=L('Enter a whole number from 1 to 1440.')
        input.focus()
        return
      }
      tick()
      minutes=n
      if(session>=minutes*60)running=false
      close()
      draw()
      $('#focusEdit').focus()
      await saveClock()
    }
  }
  function mount(){
    $('#timer').innerHTML=`<button type="button" id="focusEdit" aria-expanded="false" title="${L('Change focus duration')}">
      ${ico('time')}<span id="focusTime"></span><span class="focusCaret" aria-hidden="true"></span></button>
      <button type="button" id="timerSwitch" data-do="timer"></button>`
    $('#focusEdit').onclick=edit
    draw()
  }
  document.addEventListener('pointerdown',e=>{
    if(!e.target.closest('#focusEdit,#focusForm'))close()
  },true)
  setInterval(tick,500)
  window.addEventListener('focus',tick)
  document.addEventListener('visibilitychange',tick)
  return {restore,mount,toggle,saveClock}
})()
function timeSave(){return focusTimer.saveClock()}
