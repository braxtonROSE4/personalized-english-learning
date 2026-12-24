// Run with node --test tests/new-day.cjs. No personal data or browser required.
const {test}=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const vm=require('node:vm')
const path=require('node:path')
const read=file=>fs.readFileSync(path.join(__dirname,'../app/web',file),'utf8')

// The study page with a stand-in for the service. `serviceDay` is the day it reports.
// `clock` is the time on the page, which starts with an input at 0.
function page(){
 const calls=[], listeners={}
 const listen=(type,run)=>(listeners[type]??=[]).push(run)
 const fields=[], dialogs=[]
 const ctx=vm.createContext({
   calls,listeners,fields,dialogs,serviceDay:'2026-12-24',clock:0,toasts:[],feed:[],
   C:{a:{ex:[]},b:{ex:[]}},K:['a','b'],P:{course:{date:'2026-12-24',tasks:{focus:['a'],due:[],o:[]},pos:{},before:{},core:[]}},
   S:{date:'2026-12-24',skills:{},o:[],due:[],studied:[],events:[],newWordsToday:[],vocabulary_tested:0},
   key:'a',mode:'识义',state:{},page:'vocab',stage:'focus',articleID:'',locked:false,running:true,reading:[],
   listening:false,articlePlayer:{playing:()=>ctx.listening},
   levels:['Unknown','Unfamiliar','Familiar'],drill:null,spokenPos:0,spokenList:[],listSession:null,
   dlg:{open:false,close(){this.open=false}},repeatDialog:{},pastDialog:{},
   inChinese:()=>false,L:x=>x,tr:{},linked:()=>[],article:id=>ctx.reading.find(a=>a.id===id)||null,
   isFreePractice:()=>false,studyingList:()=>false,exerciseSkill:()=>'识义',dueAnswer:()=>false,checkListChanges:async()=>{},timeSave:async()=>{},
   crypto:{getRandomValues:a=>a},toast:t=>ctx.toasts.push(t),reset:()=>calls.push('reset'),
   $:q=>q==='#exercise'?{}:q==='#wordGoalDialog'?dialogs[0]:null,
   document:{querySelectorAll:()=>fields,querySelector:()=>dialogs.find(d=>d.open)||null,addEventListener:listen},
   window:{addEventListener:listen,webkit:{messageHandlers:{practice:{postMessage:async x=>JSON.stringify(service(x))}}}},
   setInterval:run=>listen('timer',run),setTimeout:run=>setTimeout(run,0),
   Date:class extends Date{static now(){return ctx.clock}},
   save:async(k)=>{calls.push('save '+k)},
   load:async()=>{calls.push('load');ctx.S={...ctx.S,date:ctx.serviceDay};ctx.state={}}
 })
 const service=x=>{
   calls.push(x.action)
   if(x.action==='day')return {ok:ctx.serviceDay}
   if(x.action==='feed')return {ok:{articles:ctx.feed}}
   if(x.action==='study'){ctx.sent=x;return {ok:{stats:{...ctx.S,date:ctx.serviceDay},prefs:{...ctx.P}}}}
   if(x.action==='save'&&x.key==='course'&&x.val.date!==ctx.serviceDay)return {error:'It is a new day. Please reload.'}
   return {ok:true}
 }
 const html=read('index.html')
 const send=html.slice(html.indexOf('const send=async'),html.indexOf('function error(e)'))
 const handle=html.slice(html.indexOf('async function handle(a,v){'),html.indexOf('// A new phone revision'))
 for(const code of [send,read('new-day.js'),read('word-goal.js'),read('course.js'),handle])vm.runInContext(code,ctx)
 vm.runInContext("quickWords=new Set();builtins={}",ctx)
 ctx.loads=()=>calls.filter(c=>c==='load').length
 ctx.touch=type=>listeners[type][0]()
 return ctx
}
const minute=60000
// Let the requests and timers that are already under way finish.
const settle=()=>new Promise(done=>setTimeout(done,20))

test('the page asks the service for the day on focus, when shown and on a timer',async()=>{
 const p=page()
 for(const type of ['focus','visibilitychange','timer']){
   assert.equal(p.listeners[type].length,1)
   p.serviceDay='2026-12-24'
   p.S.date='2026-12-24'
   p.clock+=minute
   const before=p.loads()
   await p.touch(type)
   assert.equal(p.loads(),before)
   p.serviceDay='2026-12-25'
   await p.touch(type)
   assert.equal(p.loads(),before+1)
   await p.touch(type)
   assert.equal(p.loads(),before+1)
 }
 // The focus timer keeps running through the reload.
 assert.equal(p.running,true)
})

test('a dialog, a request or a playing article holds the reload for as long as it lasts',async()=>{
 const blocks=[
   [p=>p.dialogs.push({open:true}),p=>p.dialogs.pop()],
   [p=>p.locked=true,p=>p.locked=false],
   [p=>p.listening=true,p=>p.listening=false]
 ]
 for(const [start,finish] of blocks){
   const p=page()
   p.serviceDay='2026-12-25'
   start(p)
   p.clock=600*minute
   for(const type of ['focus','visibilitychange','timer'])await p.touch(type)
   assert.equal(p.loads(),0)
   finish(p)
   p.clock+=minute
   await p.touch('timer')
   assert.equal(p.loads(),1)
 }
})

test('the page changes after a quiet minute, never while the learner is active',async()=>{
 for(const type of ['keydown','pointerdown','scroll','input']){
   const p=page()
   p.serviceDay='2026-12-25'
   for(let i=0;i<5;i++){
     p.clock+=minute-1
     await p.touch('timer')
     assert.equal(p.loads(),0,type)
     p.touch(type)
   }
   p.clock+=minute
   await p.touch('timer')
   assert.equal(p.loads(),1,type)
 }
})

const unfinished={
 'typed text':p=>p.fields.push({value:'hel',defaultValue:''}),
 'a checked answer':p=>p.state={guess:'hello',correct:true,reveal:true},
 'a draft':p=>p.state={draft:'I would say'},
 'a revealed card':p=>p.state={reveal:true},
 'speaking aloud with no draft':p=>p.state={speaking:'check',reveal:true,draft:''},
 'an open article':p=>{p.page='read';p.articleID='now'}
}
test('unfinished work stays on screen until half an hour without the learner',async()=>{
 for(const [name,start] of Object.entries(unfinished)){
   const p=page()
   p.serviceDay='2026-12-25'
   start(p)
   p.clock=29*minute
   await p.touch('timer')
   assert.equal(p.loads(),0,name)
   p.touch('scroll')
   p.clock+=30*minute-1
   for(const type of ['timer','focus','visibilitychange'])await p.touch(type)
   assert.equal(p.loads(),0,name)
   p.clock+=1
   await p.touch('timer')
   assert.equal(p.loads(),1,name)
 }
})

test('half an hour is counted from the end of the article playback',async()=>{
 const p=page()
 p.serviceDay='2026-12-25'
 unfinished['an open article'](p)
 p.listening=true
 for(p.clock=0;p.clock<40*minute;p.clock+=15000)await p.touch('timer')
 p.listening=false
 p.clock+=29*minute
 await p.touch('timer')
 assert.equal(p.loads(),0)
 p.clock+=minute
 await p.touch('timer')
 assert.equal(p.loads(),1)
})

test('coming back after hours away changes the page at once',async()=>{
 for(const [name,start] of Object.entries({'an untouched page':()=>{},...unfinished})){
   for(const type of ['focus','visibilitychange','pointerdown','keydown','scroll']){
     const p=page()
     p.serviceDay='2026-12-25'
     start(p)
     p.clock=8*60*minute
     p.touch(type)
     // The click that follows must not make the learner look busy.
     p.touch('pointerdown')
     await settle()
     assert.equal(p.loads(),1,name+' '+type)
   }
 }
})

test('an answer given at the moment of return is recorded before the page changes',async()=>{
 const p=page()
 p.serviceDay='2026-12-25'
 p.state={reveal:true}
 p.clock=8*60*minute
 p.touch('keydown')
 await p.commitRating('a',2)
 await settle()
 assert.equal(p.sent.k,'a')
 assert.equal(p.loads(),1)
})

test('learning more words from a page one day behind reloads and shows nothing as saved',async()=>{
 const p=page()
 Object.assign(p,{page:'today',activeListId:'',freePractice:false})
 p.P.course.tasks={focus:[],due:[],o:[],pick:[],fill:[],spell:[]}
 const plan=p.P.course
 p.serviceDay='2026-12-25'
 await assert.rejects(p.handle('moreWords'),{message:'It is a new day. Please reload.'})
 await settle()
 assert.deepEqual(p.calls,['save','load'])
 assert.equal(p.P.course,plan)
 assert.equal('extra' in plan,false)
 assert.equal(p.page,'today')
 assert.equal(p.locked,false)
 assert.deepEqual(p.toasts,[])
 // On the current day the same button saves and opens the words.
 plan.date='2026-12-25'
 await p.handle('moreWords')
 assert.equal(p.page,'vocab')
 assert.notEqual(p.P.course,plan)
 assert.equal(p.loads(),1)
})

test('a running focus period goes on when the study day changes',()=>{
 let tick
 const ctx=vm.createContext({
   P:{},S:{date:'2026-12-24'},running:false,elapsed:0,clock:0,$:()=>null,L:x=>x,toast(){},
   document:{addEventListener(){}},window:{addEventListener(){}},setInterval:run=>tick=run,
   Date:class extends Date{static now(){return ctx.clock}},
   save:(k,v)=>ctx.P[k]=v
 })
 vm.runInContext(read('focus.js')+'\nthis.focusTimer=focusTimer',ctx)
 const {focusTimer}=ctx
 const run=seconds=>{for(let i=0;i<seconds;i++){ctx.clock+=1000;tick()}}
 focusTimer.restore()
 focusTimer.toggle()
 run(600)
 ctx.S={date:'2026-12-25'}
 focusTimer.restore()
 assert.equal(ctx.running,true)
 run(300)
 focusTimer.toggle()
 assert.equal(ctx.P.clock.date,'2026-12-25')
 assert.equal(ctx.P.clock.session,900)
 // Opening the app again keeps it, and a paused period starts over with the next day.
 focusTimer.restore()
 focusTimer.saveClock()
 assert.equal(ctx.P.clock.session,900)
 ctx.S={date:'2026-12-26'}
 focusTimer.restore()
 focusTimer.saveClock()
 assert.equal(ctx.P.clock.session,0)
})

test('an answer given after the day changed loads the new plan and saves nothing old',async()=>{
 const p=page()
 p.serviceDay='2026-12-25'
 await p.commitRating('a',2)
 assert.equal(p.sent.date,'2026-12-24')
 assert.deepEqual(p.calls,['study','load'])
 assert.equal(p.locked,false)
 p.calls.length=0
 await p.commitRating('a',2)
 assert.equal(p.calls.includes('load'),false)
})

test('a missed answer keeps its exercise until it is rated',async()=>{
 const p=page()
 p.serviceDay='2026-12-25'
 p.state={guess:'wrong',answer:'right'}
 await p.recordMiss()
 assert.equal(p.S.date,'2026-12-24')
 p.clock=5*minute
 await p.touch('timer')
 assert.equal(p.loads(),0)
 await p.commitRating('a',0)
 assert.equal(p.sent.date,'2026-12-24')
 assert.equal(p.loads(),1)
})

test('a plan from the day before closes, reloads and asks to be opened again',async()=>{
 const p=page()
 p.serviceDay='2026-12-25'
 p.dialogs.push({open:true,close(){this.open=false}})
 await p.reopenPlan()
 assert.equal(p.dialogs[0].open,false)
 assert.equal(p.S.date,'2026-12-25')
 assert.equal(p.toasts.length,1)
})

const lesson=(id,added)=>({id,added,examples:[],quiz:[],words:[]})
test('an article dated after the study day neither replaces the plan nor reloads the page',async()=>{
 const p=page()
 p.P.course=null
 p.feed=p.reading=[lesson('next','2026-12-25'),lesson('now','2026-12-24'),lesson('old','2026-12-23')]
 await p.startCourse()
 assert.equal(p.P.course.article,'now')
 for(let i=0;i<3;i++){
   await p.handle('nav','read')
   await p.startCourse()
 }
 assert.equal(p.P.course.article,'now')
 assert.equal(p.loads(),0)
 p.S.date='2026-12-25'
 await p.startCourse()
 assert.equal(p.P.course.article,'next')
})

test('the article for the study day is still found when the next one is already there',async()=>{
 const p=page()
 p.P.course=null
 p.reading=[lesson('old','2026-12-23')]
 await p.startCourse()
 assert.equal(p.P.course.article,'old')
 p.feed=[lesson('next','2026-12-25'),lesson('now','2026-12-24'),lesson('old','2026-12-23')]
 await p.handle('nav','read')
 assert.equal(p.loads(),1)
 p.reading=p.feed
 await p.startCourse()
 assert.equal(p.P.course.article,'now')
 await p.handle('nav','read')
 assert.equal(p.loads(),1)
})

test('extra words do not carry into the next study day',async()=>{
 const p=page()
 Object.assign(p.P.course,{extra:20,locked:true})
 await p.startCourse()
 assert.equal(p.P.course.extra,20)
 p.S.date='2026-12-25'
 await p.startCourse()
 assert.equal(p.P.course.date,'2026-12-25')
 assert.equal('extra' in p.P.course,false)
})
