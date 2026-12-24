'use strict'
// Keep the controls outside #body. Answering an article question redraws that area.
const articlePlayer = (() => {
  icons.pause = 'M7 5h3v14H7zM14 5h3v14h-3z'
  icons.resume = 'M6 4l13 8-13 8z'
  icons.stop = 'M5 5h14v14H5z'
  const bar = document.createElement('section')
  bar.id = 'readerBar'
  bar.hidden = true
  bar.dataset.label='Article playback'
  bar.innerHTML = '<div class="reader-controls">'+
    '<button class="reader-toggle" type="button"></button>'+
    '<div class="reader-info"><div class="reader-line"><b></b><span class="reader-time"></span></div>'+
    '<progress data-label="Article progress" aria-label="Article progress" max="1" value="0"></progress></div>'+
    '<button class="reader-stop" type="button">'+ico('stop')+'<span data-caption="Stop">Stop</span></button></div>'
  document.body.append(bar)
  const toggle = bar.querySelector('.reader-toggle')
  const stop = bar.querySelector('.reader-stop')
  const time = bar.querySelector('.reader-time')
  const meter = bar.querySelector('progress')
  let active = null

  function clockText(seconds) {
    return Math.floor(seconds/60)+':'+String(Math.floor(seconds%60)).padStart(2,'0')
  }
  function draw() {
    const trigger = $('#articleListen')
    if (!active) {
      if (trigger) trigger.innerHTML = ico('audio')+L('Listen to article')
      return
    }
    const {state,elapsed,total,progress} = active.status
    const paused = state === 'paused'
    const label = paused ? ico('resume')+L('Resume') : ico('pause')+L('Pause')
    if (toggle.dataset.mode !== state) {
      toggle.dataset.mode = state
      toggle.innerHTML = label
    }
    if (trigger && trigger.dataset.mode !== state) {
      trigger.dataset.mode = state
      trigger.innerHTML = label
    }
    meter.value = progress || 0
    const position = elapsed != null ? clockText(elapsed)+(total ? ' / '+clockText(total) : '') :
      (progress ? Math.floor(progress*100)+'%' : '')
    time.textContent = state === 'preparing' ? L('Preparing…') : paused ? L('Paused')+(position?'　'+position:'') : position || L('Playing')
  }
  function close(cancel) {
    if (!active) return
    const {token,timer} = active
    active = null
    clearTimeout(timer)
    const returnFocus = bar.contains(document.activeElement)
    bar.hidden = true
    document.documentElement.classList.remove('reading-aloud')
    const trigger = $('#articleListen')
    if (trigger) {
      delete trigger.dataset.mode
      draw()
      if (returnFocus) trigger.focus({preventScroll:true})
    }
    if (cancel) send('articleAudio',{token,command:'stop'}).catch(e=>toast(e.message))
  }
  async function sendControl(command,extra={}) {
    const session = active
    if (!session) return
    clearTimeout(session.timer)
    const seq = ++session.sequence
    try {
      const status = await send('articleAudio',{command,token:session.token,...extra})
      if (active !== session || seq !== session.sequence) return
      if (status.state === 'ended' || status.state === 'failed') {
        close(false)
        if (status.state === 'failed') toast(L('Could not play this article. Try again.'))
        return
      }
      session.status = status
      draw()
      session.timer = setTimeout(()=>sendControl('status'),status.state==='paused'?750:350)
    } catch (e) {
      if (active === session && seq === session.sequence) {
        close(true)
        toast(L('Could not play this article. Try again.'))
      }
    }
  }
  function playOrPause() {
    if (active) {
      const command = active.status.state === 'paused' ? 'resume' : 'pause'
      return sendControl(command)
    }
    const a = article(articleID)
    if (page !== 'read' || !a?.body) return
    active = {article:a.id,token:uid(),sequence:0,status:{state:'preparing'}}
    bar.querySelector('b').textContent = a.title
    document.documentElement.classList.add('reading-aloud')
    bar.hidden = false
    draw()
    return sendControl('start',{text:a.body,voice:voiceOf()})
  }
  toggle.addEventListener('click',playOrPause)
  stop.addEventListener('click',()=>close(true))
  function sync() {
    if (!active) return
    if (page !== 'read' || articleID !== active.article || !article(articleID)) close(true)
    else draw()
  }
  const playing = () => !!active && active.status.state !== 'paused'
  return {playOrPause,sync,playing}
})()
