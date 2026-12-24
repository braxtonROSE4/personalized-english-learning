// Run with node --test tests/word-goal.cjs. No personal data or browser required.
const {test}=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const vm=require('node:vm')
const path=require('node:path')

function planner(){
 const ctx=vm.createContext({
   C:{a:{},b:{extended:true},c:{},d:{}},K:['a','b','c','d'],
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

test('automatic pace includes today and the end date, and stays stable while studying',()=>{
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

test('replace the legacy queues without discarding reviews or in-progress practice',()=>{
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

test('reviews share their own limit across skills, restarts and edits',()=>{
 const {S,wordBudget}=planner()
 S.due=[['a','听写'],['a','识义'],['b','识义']]
 for(const goal of [fixed,auto]){
   const budget=wordBudget(goal,S)
   assert.equal(budget.reviews.length,2)
   assert.equal(budget.remaining,budget.daily)
 }
 S.events=[['due/spell','a'],['due','a']]
 S.newWordsToday=['c']
 S.due.push(['d','识义'])
 const budget=wordBudget({...fixed,reviewLimit:2},S)
 assert.equal(budget.reviews[0][0],'b')
 assert.equal(budget.reviews.length,1)
 assert.equal(budget.remaining,2)
 assert.equal(wordBudget({...fixed,daily:1},S).reviews.length,2)
 assert.equal(wordBudget({...fixed,reviewLimit:0},S).reviews.length,0)
})

test('a full review day stays complete after reopening',()=>{
 const {S,P,planWords,daily,dailyPlan}=planner()
 P.course={tasks:{pick:[],fill:[],spell:[],o:[]},pos:{},before:{},locked:true}
 S.due=['a','b','c','d'].map(k=>[k,'识义'])
 for(const [k] of S.due) S.skills[k]={'识义':[] }
 planWords(P.course,fixed)
 assert.equal(daily().due.length,3)
 assert.equal(daily().focus.length,0)
 S.events=S.due.splice(0,3).map(row=>['due',...row])
 planWords(P.course,fixed)
 const [vocab]=dailyPlan(daily())
 assert.equal(vocab.total,3)
 assert.equal(vocab.done,3)
 assert.equal(S.due.length,1)
})

test('a full 120 reviews leave 27 of 30 new words after three first answers',()=>{
 const {S,wordBudget}=planner()
 const goal={...fixed,total:15000,daily:30,reviewLimit:120}
 S.due=Array.from({length:151},(_,i)=>['r'+i,'识义'])
 let b=wordBudget(goal,S)
 assert.equal(b.remaining,30)
 assert.equal(b.reviews.length,120)
 S.events=S.due.slice(0,120).map(([k])=>['due',k])
 S.newWordsToday=['a','b','c']
 b=wordBudget(goal,S)
 assert.equal(b.done,123)
 assert.equal(b.remaining,27)
 assert.equal(b.reviews.length,0)
 assert.equal(wordBudget({...goal,reviewLimit:10},S).remaining,27)
 assert.equal(wordBudget({...goal,reviewLimit:125},S).reviews.length,5)
})
