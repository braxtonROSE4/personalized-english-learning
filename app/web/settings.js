'use strict'
// Only localize presentation. Keys in the learning history, filters and commands stay stable.
let uiLanguage = 'en'
const inChinese = () => uiLanguage === 'zh-CN'
const L = text => inChinese() && Object.hasOwn(zhLabels,text) ? zhLabels[text] : text

icons.settings = 'M10 2h4l.6 2.6 2 .9L19 4.2 21.8 9l-2.2 1.7v2.6l2.2 1.7-2.8 4.8-2.4-1.3-2 .9L14 22h-4l-.6-2.6-2-.9L5 19.8 2.2 15l2.2-1.7v-2.6L2.2 9 5 4.2l2.4 1.3 2-.9ZM12 8.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 1 0 0-7'
icons.language = 'M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0M3 12h18M12 3c-5 5-5 13 0 18 5-5 5-13 0-18'

function applyLanguage(){
  uiLanguage = P.uiLanguage === 'zh-CN' ? 'zh-CN' : 'en'
  document.documentElement.lang = uiLanguage
  // These controls live outside the main view and survive navigation.
  document.querySelectorAll('[data-label]').forEach(el=>el.setAttribute('aria-label',L(el.dataset.label)))
  document.querySelectorAll('[data-title]').forEach(el=>el.title=L(el.dataset.title))
  document.querySelectorAll('[data-placeholder]').forEach(el=>el.placeholder=L(el.dataset.placeholder))
  document.querySelectorAll('[data-caption]').forEach(el=>el.textContent=L(el.dataset.caption))
}

async function changeLanguage(value){
  if(value === uiLanguage || !['en','zh-CN'].includes(value))return
  locked = true
  try {
    await send('save',{key:'uiLanguage',val:value})
    P.uiLanguage = value
    applyLanguage()
    render()
    document.querySelector('[data-do="language"][aria-pressed="true"]')?.focus({preventScroll:true})
  } finally { locked = false }
}

function renderSettings(){
  const row = (action,icon,title,hint,options,selected) => {
    const buttons = options.map(([value,label]) =>
      '<button type="button" data-do="'+action+'" data-v="'+value+'" aria-pressed="'+(value===selected)+'"'+
      (action==='language'?' lang="'+value+'"':'')+'>'+label+'</button>').join('')
    return '<section class="preference"><div class="preference-info">'+ico(icon)+
      '<div><h2 id="'+action+'Title">'+L(title)+'</h2><p id="'+action+'Hint">'+L(hint)+'</p></div></div>'+
      '<div class="preference-options" role="group" aria-labelledby="'+action+'Title" aria-describedby="'+action+'Hint">'+buttons+'</div></section>'
  }
  $('#body').innerHTML = '<div class="panel preferences">'+
    row('language','language','Interface language','Words, examples and articles stay in English.',
      [['en','English'],['zh-CN','简体中文']],uiLanguage)+
    row('voice','audio','Reading voice','Select a voice to hear a sample.',
      [['female',L('Female')],['male',L('Male')]],voiceOf())+'<div id="voiceOptions"></div>'+assistant.settings()+'</div>'
  voiceSettings.mount()
}
