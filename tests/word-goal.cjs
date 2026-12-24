// Run with node --test tests/word-goal.cjs. No personal data or browser required.
const {test}=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const vm=require('node:vm')
const path=require('node:path')

function planner(){
 const ctx=vm.createContext({
   num:n=>n.toLocaleString("en-US"),C:{a:{},b:{extended:true},c:{},d:{}},K:['a','b','c','d'],
   P:{},S:{skills:{},o:[],due:[],studied:[],date:'2026-12-31',newWordsToday:[],vocabulary_tested:100},
   inChinese:()=>false,L:x=>x,linked:()=>['单词/test'],article:()=>null
 })
 for(const file of ['word-goal.js','course.js']){
   vm.runInContext(fs.readFileSync(path.join(__dirname,'../app/web',file),'utf8'),ctx)
 }
 vm.runInContext("quickWords=new Set(['a','c','d']);builtins={general:['a','c','d']}",ctx)
 return ctx
}
const fixed={mode:'fixed',reviewLimit:3,daily:3,end:'',total:110}
const auto={...fixed,mode:'date',end:'2027-01-02'}

const rows=(n,prefix='r')=>Array.from({length:n},(_,i)=>[prefix+i,'识义'])
const left=b=>b.remaining+b.reviews.length

test('one daily target counts new and due words together',()=>{
 const {S,wordBudget}=planner()
 const goal={...fixed,total:15000,daily:120}
 S.due=rows(45)
 let b=wordBudget(goal,S)
 assert.equal(b.target,120)
 assert.equal(b.reviews.length,45)
 assert.equal(b.remaining,75)
 // Words answered on either device count the same, whatever kind they are.
 S.events=S.due.splice(0,20).map(row=>['due',...row])
 S.newWordsToday=['a','b']
 b=wordBudget(goal,S)
 assert.equal(b.done,22)
 assert.equal(left(b),98)
})

test('a review backlog leaves a quarter of the day for new words',()=>{
 const {S,wordBudget}=planner()
 const goal={...fixed,total:15000,daily:120}
 S.due=rows(400)
 let b=wordBudget(goal,S)
 assert.equal(b.reviews.length,90)
 assert.equal(b.remaining,30)
 S.events=S.due.splice(0,90).map(row=>['due',...row])
 b=wordBudget(goal,S)
 assert.equal(b.reviews.length,0)
 assert.equal(b.remaining,30)
 // Without new words the due ones fill the whole day.
 S.events=[];S.due=rows(400)
 b=wordBudget(goal,S,0,0)
 assert.equal(b.reviews.length,120)
 assert.equal(b.remaining,0)
})

test('every answer lowers the words left by exactly one, in any order',()=>{
 let seed=7
 const random=n=>(seed=(seed*1103515245+12345)%2147483648)%n
 for(let round=0;round<300;round++){
   const {S,wordBudget}=planner()
   const goal={...fixed,total:100+random(80),daily:1+random(40)}
   if(round%3===0)Object.assign(goal,{mode:'date',end:'2027-01-0'+(1+random(5))})
   const extra=random(2)*random(25)
   let available=random(60)
   S.due=rows(random(90))
   let b=wordBudget(goal,S,extra,available)
   const day=left(b),target=b.target
   assert.ok(day<=target)
   for(let n=day;n>0;n--){
     assert.equal(left(b),n)
     assert.equal(b.target,target)
     const review=b.reviews.length&&(!b.remaining||random(2))
     if(review){
       const [key,skill]=b.reviews[0]
       S.due=S.due.filter(row=>row[0]!==key)
       S.events=[...(S.events||[]),['due',key,skill]]
     }else{
       S.newWordsToday=[...S.newWordsToday,'n'+n]
       S.vocabulary_tested++
       available--
     }
     b=wordBudget(goal,S,extra,available)
   }
   assert.equal(left(b),0)
   assert.equal(b.done,day)
 }
})

test('an end date sets the new-word pace and stays stable while studying',()=>{
 const {wordBudget,S}=planner()
 assert.equal(wordBudget(auto,S).daily,4)
 S.newWordsToday=['a','c']
 S.vocabulary_tested+=2
 assert.equal(wordBudget(auto,S).remaining,2)
 assert.equal(wordBudget(fixed,S).remaining,1)
 assert.equal(wordBudget({...fixed,daily:1},S).remaining,0)
 S.newWordsToday=[]
 S.date='2027-01-01'
 assert.equal(wordBudget(auto,S).daily,4)
 S.due=rows(50)
 assert.equal(wordBudget(auto,S).daily,16)
 assert.equal(wordBudget(auto,S).remaining,4)
 S.due=[]
 S.date=auto.end
 assert.equal(wordBudget(auto,S).remaining,8)
 S.date='2027-01-03'
 assert.equal(wordBudget(auto,S).remaining,0)
 assert.equal(wordBudget({...fixed,end:auto.end},S).remaining,3)
 S.vocabulary_tested=109
 assert.equal(wordBudget(fixed,S).remaining,1)
 S.vocabulary_tested=110
 assert.equal(wordBudget(fixed,S).remaining,0)
})

test('replace the legacy queues without discarding in-progress practice',()=>{
 const {planWords,S,P}=planner()
 const plan={tasks:{q:['a'],more:['b'],focus:['c'],due:[['a','听写']],pick:['d']},
   pos:{q:1,more:0,pick:1},before:{q:12},locked:true}
 S.skills.a={'识义':[]}
 S.newWordsToday=['a']
 planWords(plan,fixed)
 assert.deepEqual(Array.from(plan.tasks.focus),['c','d'])
 assert.equal(plan.before.focus,1)
 assert.equal(plan.tasks.q,undefined)
 assert.equal(plan.tasks.more,undefined)
 assert.equal(plan.tasks.due.length,0)
 assert.equal(plan.pos.pick,1)
 assert.deepEqual(plan.tasks.pick,['d'])
 planWords(plan,{...fixed,daily:4})
 assert.deepEqual(Array.from(plan.tasks.focus),['c','d','b'])
 P.builtin='general'
 planWords(plan,{...fixed,daily:2})
 assert.deepEqual(Array.from(plan.tasks.focus),['c'])
})

test('a word counts once across skills, and a waiting due word is never offered as new',()=>{
 const {S,wordBudget,planWords}=planner()
 S.due=[['a','听写'],['a','识义'],['b','识义']]
 const budget=wordBudget(fixed,S)
 assert.equal(budget.reviews.length,2)
 assert.equal(budget.remaining,1)
 S.events=[['due/spell','a'],['due','a']]
 S.due=[['c','听写'],['d','听写']]
 const plan={tasks:{},pos:{},before:{},locked:true}
 planWords(plan,{...fixed,daily:2})
 assert.equal(wordBudget({...fixed,daily:2},S).done,1)
 assert.deepEqual(Array.from(plan.tasks.focus),['b'])
 assert.equal(plan.tasks.due.length,0)
})

test('new and due words arrive as one mixed queue',()=>{
 const {S,P,planWords,wordQueue,wordProgress}=planner()
 P.course={tasks:{pick:[],fill:[],spell:[],o:[]},pos:{},before:{},locked:true}
 P.wordGoal=fixed
 S.due=[['c','识义'],['d','识义']]
 for(const [k] of S.due)S.skills[k]={'识义':[]}
 planWords(P.course,fixed)
 const queue=wordQueue()
 assert.equal(queue.length,3)
 assert.deepEqual(new Set(queue.map(x=>x.stage)),new Set(['due','focus']))
 assert.deepEqual({...wordProgress()},{done:0,total:3,left:3})
})

test('a full day stays complete after reopening, and extra words last one plan only',()=>{
 const {S,P,planWords,daily,dailyPlan,wordProgress,wordCount,morePlan}=planner()
 P.course={tasks:{pick:[],fill:[],spell:[],o:[]},pos:{},before:{},locked:true}
 P.wordGoal=fixed
 S.due=['a','b','c','d'].map(k=>[k,'识义'])
 for(const [k] of S.due)S.skills[k]={'识义':[]}
 planWords(P.course,fixed)
 assert.equal(daily().due.length,3)
 assert.equal(daily().focus.length,0)
 S.events=S.due.splice(0,3).map(row=>['due',...row])
 planWords(P.course,fixed)
 const [vocab]=dailyPlan(daily())
 assert.equal(vocab.total,3)
 assert.equal(vocab.done,3)
 assert.equal(S.due.length,1)
 assert.equal(wordProgress().left,0)
 assert.equal(wordCount(wordProgress()),'3 words today')
 const more=morePlan()
 assert.equal(more.extra,20)
 assert.equal(more.tasks.due.length,1)
 assert.equal(P.course.extra,undefined)
})

test('the iPhone note counts only words that count today',()=>{
 const {S,P,phoneNote}=planner()
 P.wordGoal=fixed
 assert.equal(phoneNote(),'')
 S.newWordsToday=['a','b']
 S.phoneWords=['a','d']
 assert.equal(phoneNote(),' · 1 done on your iPhone')
})
