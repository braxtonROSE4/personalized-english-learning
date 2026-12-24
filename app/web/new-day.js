'use strict'
// The service decides which study day it is. This page only asks, so the two always agree.
const staleDay='It is a new day. Please reload.'
// The page changes to the new day after a quiet minute, or after half an hour when something is unfinished.
const idleAfter=60000, leftAfter=1800000
let dayCheckRunning=false, lastInput=Date.now()
function noteInput(){
 const before=lastInput
 lastInput=Date.now()
 // The first touch after a long absence is the learner coming back, not studying.
 if(lastInput-before>=leftAfter)checkDay(before)
}
for(const type of ['input','keydown','pointerdown','scroll'])document.addEventListener(type,noteInput,true)

// Typed text, a checked or revealed answer that still needs its rating, or an open article.
function unfinished(){
 const typed=[...document.querySelectorAll('.answer,#myReply,#retell')].some(el=>el.value!==el.defaultValue)
 return typed||state.guess!=null||!!state.draft||!!state.reveal||page==='read'&&!!articleID
}
// `since` is the last input before the learner came back. A timed check uses the latest one.
async function checkDay(since){
 if(!S)return
 if(articlePlayer.playing())lastInput=Date.now()
 if(locked||dayCheckRunning)return
 dayCheckRunning=true
 try{
   const today=await send('day')
   const quiet=Date.now()-(since??lastInput)
   // When this is not a safe moment, the next check asks again.
   if(today!==S.date&&!locked&&!articlePlayer.playing()&&!document.querySelector('dialog[open]')&&quiet>=(unfinished()?leftAfter:idleAfter))await load()
 }finally{dayCheckRunning=false}
}
// The page sent a plan worked out for the day before, and the service did not save it.
async function reopenPlan(){
 const dialog=$('#wordGoalDialog')
 dialog?.close()
 await load()
 if(dialog)toast(inChinese()?'新的一天开始了，请重新打开计划再修改。':'A new day has started. Open the plan again to change it.')
}
window.addEventListener('focus',()=>checkDay(lastInput))
document.addEventListener('visibilitychange',()=>checkDay(lastInput))
setInterval(()=>checkDay(),15000)
