// Check what an exercise shows and saves. Run with node --test tests/study-sentences.cjs. No personal data or browser required.
const {test}=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const vm=require('node:vm')
const path=require('node:path')
const read=file=>fs.readFileSync(path.join(__dirname,'../app/web',file),'utf8')

const own='The tests ensure a clean start.', other='Please ensure the door is locked.', third='Good planning will ensure success.'
const word='单词/ensure', usage='usage/1'

// The exercise code with a stand-in for the page and the service.
function page(sentences={}){
 const exercise={innerHTML:'',append(){},querySelector:()=>null}
 const ctx=vm.createContext({
   sent:[],next:{},exercise,
   C:{[word]:{w:'ensure',z:'确保',en:['make certain that something happens, ensuring it'],ex:[own],t:'Work',builtIn:true},
     [usage]:{w:'ensure',z:'确保',en:['make certain that something happens, ensuring it'],ex:[own],t:'Sentence patterns',parent:word,usageCard:true},
     '单词/assure':{w:'assure',z:'v. 保证，确保',en:['promise something'],ex:[],t:'Work'},
     ...Object.fromEntries(['cook','plant','river','window'].map(w=>['单词/'+w,{w,z:w,en:[w+' meaning'],ex:[],t:'Work'}]))},
   S:{date:'2026-12-24',skills:{},sentences},P:{course:{date:'2026-12-24',tasks:{pick:[word],fill:[word]},pos:{},locked:true}},
   key:word,kind:'Choose',mode:'',state:{},page:'practice',stage:'pick',locked:false,running:false,drill:null,listSession:null,
   dlg:{open:false},pastDialog:{},levels:['Familiar','Unfamiliar','Unknown'],tr:{},
   L:x=>x,inChinese:()=>false,esc:x=>String(x),btn:(t,a,c,v)=>'<button data-do="'+a+'" data-v="'+(v??'')+'">'+t+'</button>',ico:()=>'',say:()=>'',
   topic:k=>ctx.C[k].t,topicLabel:x=>x,englishText:t=>t&&!/\p{Script=Han}/u.test(t)?t:'',english:c=>c.en?.[0]||c.ex[0],
   shuffle:a=>a,isFreePractice:()=>false,studyingList:()=>false,listCard:()=>null,
   exampleSound:()=>'',detail:c=>'<aside>'+c.ex.join(' ')+'</aside>',previousButton:()=>'',favorite:()=>'',note:()=>'',meta:()=>'',num:x=>x,
   dailyWordExamples:()=>ctx.exercise.others=true,voiceSettings:{prepare(){}},
   document:{createElement:()=>({})},crypto:{getRandomValues:a=>a},reset:()=>{ctx.state={}},checkListChanges:async()=>{},toast(){},
   $:q=>q==='#exercise'?exercise:q==='#exercise .prompt'?exercise:null,
   send:async(action,x)=>{ctx.sent.push(x);ctx.S={...ctx.S,sentences:ctx.next};return {stats:ctx.S,prefs:ctx.P}}
 })
 const html=read('index.html'), review=read('review.js')
 const part=(text,start,end)=>text.slice(text.indexOf(start),text.indexOf(end))
 const code=[read('course.js'),part(html,'function task(){','function book(){'),
   part(html,'async function handle(a,v){','// A new phone revision'),review.replace(/const repeatDialog=.*/,'var repeatDialog={}')]
 for(const text of code)vm.runInContext(text,ctx)
 vm.runInContext("quickWords=new Set();builtins={}",ctx)
 ctx.K=Object.keys(ctx.C)
 ctx.ask=(next={})=>{Object.assign(ctx,next);ctx.state={};ctx.exercise.others=false;ctx.task();return exercise.innerHTML}
 return ctx
}
const gap=line=>line.split(/ensure/i).join('<span class="blank">　</span>')
const before=html=>html.split('<aside>')[0]

test('the first question uses the sentence on the card',()=>{
 const p=page()
 assert.ok(p.ask().includes(gap(own)))
 assert.ok(p.ask({page:'vocab',stage:'focus',kind:'正式',mode:'识义'}).includes(own))
 assert.equal(p.exercise.others,true)
})

test('an answered word is asked with another sentence in every exercise',()=>{
 const p=page({[word]:other})
 for(const kind of ['Choose','Fill in']){
   const html=p.ask({kind})
   assert.ok(html.includes(gap(other)),kind)
   assert.ok(!html.includes(gap(own)),kind)
 }
 const due={page:'vocab',stage:'due',kind:'正式'}
 const html=p.ask({...due,mode:'识义'})
 assert.ok(html.includes(other)&&!html.includes(own))
 // Sentences from the dictionary wait for the answer.
 assert.equal(p.exercise.others,false)
 p.state.reveal=true
 p.task()
 assert.equal(p.exercise.others,true)
 assert.ok(p.ask({...due,mode:'句式',key:usage}).includes(gap(other)))
 assert.ok(!p.ask({...due,mode:'提取',key:word}).includes(other))
 p.state.reveal=true
 p.task()
 assert.ok(before(p.exercise.innerHTML).includes(other))
 assert.equal(p.state.shown,other)
})

test('a wrong answer keeps its sentence, and both answers save it under the card’s own sentence',async()=>{
 const p=page({[word]:other})
 p.next={[word]:third}
 p.ask({kind:'Fill in',stage:'fill'})
 await p.handle('answer','ensured')
 assert.equal(p.state.correct,false)
 assert.equal(p.state.answer,'ensure')
 assert.equal(p.S.sentences[word],third)
 assert.ok(p.exercise.innerHTML.includes(other.replace('ensure','<span class="blank">ensure</span>')))
 await p.commitRating(word,2,'exercise')
 assert.deepEqual(p.sent.map(x=>x.shown),[other,other])
 assert.deepEqual(p.sent.map(x=>x.sentence.line),[own,own])
 assert.equal(p.sent[1].example,other)
 assert.ok(p.ask({kind:'Fill in'}).includes(gap(third)))
})

test('without another sentence, the word stands alone or the meaning asks for it',async()=>{
 const p=page({[word]:null})
 const html=p.ask({page:'vocab',stage:'due',kind:'正式',mode:'识义'})
 assert.ok(html.includes('What does this word mean?')&&!html.includes(own))
 assert.equal(p.exercise.others,false)
 p.state.reveal=true
 p.task()
 assert.ok(before(p.exercise.innerHTML).includes(own))
 for(const kind of ['Choose','Fill in']){
   const question=p.ask({page:'practice',stage:kind==='Choose'?'pick':'fill',kind,mode:''}).split('<div class="options">')[0]
   assert.ok(question.includes('make certain that something happens'),kind)
   assert.ok(!/ensur/i.test(question),kind)
   if(kind==='Choose'){
     assert.equal(p.state.choices.filter(x=>x==='ensure').length,1)
     // "assure" shares the meaning 确保, so it cannot be a wrong choice.
     assert.ok(!p.state.choices.includes('assure'))
     assert.equal(p.state.choices.length,4)
   }
   await p.handle('answer','ensure')
   assert.equal(p.state.correct,true)
   assert.ok(before(p.exercise.innerHTML).includes(own),kind)
   await p.commitRating(word,0,'exercise')
   assert.equal(p.sent.at(-1).shown,undefined)
   assert.equal(p.sent.at(-1).sentence.line,own)
   p.S.sentences={[word]:null}
 }
})

test('practising a spoken word again shows another sentence and saves no answer',async()=>{
 const p=page({[word]:other})
 p.P.course.tasks.o=[word]
 const calls=[]
 p.send=async(action,x)=>{calls.push([action,x.k]);return {line:p.S.sentences[word],next:third}}
 const dialog=p.repeatDialog=Object.assign(p.repeatDialog,{innerHTML:'',open:true,close(){},querySelector:()=>({focus(){}})})
 await p.repeatSentence(0)
 assert.ok(!/ensur/i.test(dialog.innerHTML))
 await p.repeatSentence(0,true)
 assert.ok(dialog.innerHTML.includes(other)&&!dialog.innerHTML.includes(own))
 await p.repeatSentence(0,true)
 assert.ok(dialog.innerHTML.includes(third)&&!dialog.innerHTML.includes(own))
 assert.deepEqual(calls,[['repeat',word],['repeat',word]])
 assert.equal(p.sent.length,0)
})

test('a study list uses a checked sentence only when its meaning is the one on the card',()=>{
 const p=page({[word]:other})
 const entry={key:word,word:'ensure',meaning:'Make certain that something happens, ensuring it.',example:own}
 let answered=false
 p.listReview=()=>answered
 p.studyingList=()=>true
 p.listSession={items:[entry],pos:0}
 const cue=()=>{p.state={};return p.otherSentence()}
 assert.equal(cue(),undefined)
 answered=true
 assert.equal(cue(),other)
 assert.equal((entry.example=other,cue()),null)
 assert.equal((entry.example=own,entry.meaning='to promise something',cue()),null)
})

test('a definition never contains the word it asks for',()=>{
 const p=page()
 for(const [word,text,expected] of [
   ['supervise','the act of supervising a team','the act of … a team'],
   ['ensure','Ensures that it happens','… that it happens'],
   ['vary','become different, as it varied','become different, as it …'],
   ['act','the act of acting','the … of …'],
   ['act','an actual fact','an actual fact'],
   ['agent','Agent 运行框架','… 运行框架']
 ])assert.equal(p.hideWord(word,text),expected)
})
