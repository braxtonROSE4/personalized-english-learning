'use strict'
function wordGoal(){
 const pack=activePack()
 const goal=P.wordGoal||{mode:'fixed',daily:pack?20:62,reviewLimit:120,total:P.target||pack?.length||15000,end:''}
 return {...goal,reviewLimit:goal.reviewLimit??goal.daily}
}

// One daily target covers every word, whether it is new or due again. A word counts
// once a day. Due words fill the day first, but at least a quarter of it stays new
// so a backlog can never stop the learner from meeting new words.
// Totals use the start of today, so the target stays stable as answers arrive.
function wordBudget(goal,stats,extra=0,available=Infinity){
 const seen=new Set(stats.newWordsToday)
 for(const [source,key] of stats.events||[]){
   if(source==='due'||source.startsWith('due/'))seen.add(key)
 }
 const done=seen.size
 const learned=stats.newWordsToday.length
 const reviewed=done-learned
 const left=Math.max(0,goal.total-stats.vocabulary_tested)
 const days=goal.end?1+(Date.parse(goal.end)-Date.parse(stats.date))/86400000:0
 const pace=days>0?Math.ceil((left+learned)/days):0
 // Every due word is taken, even one that waits for tomorrow, so it is never offered as new.
 const due=[],taken=new Set(seen)
 for(const [key,skill] of stats.due){
   if(taken.has(key))continue
   taken.add(key)
   due.push([key,skill])
 }
 // An end date sets how many new words a day needs. Due words come on top of them.
 // Both dates count, including a deadline of today.
 const daily=goal.mode==='date'&&pace?pace+Math.min(reviewed+due.length,3*pace):goal.daily
 const expired=goal.mode==='date'&&days<=0
 const fresh=expired?0:Math.min(left,available)
 const target=daily+extra
 const slots=Math.max(0,target-done)
 const reserved=Math.min(Math.ceil(target/4),learned+fresh)
 const room=Math.max(0,target-reserved-reviewed)
 const remaining=Math.min(fresh,slots-Math.min(due.length,slots,room))
 const reviews=due.slice(0,slots-remaining)
 return {done,reviewed,left,days,pace,daily,target,expired,remaining,reviews,seen,taken}
}
function goalDescription(){
 const goal=wordGoal()
 const {daily,expired,left}=wordBudget(goal,S)
 if(expired&&left)return L('End date passed. Choose a new date to continue.')
 const count=inChinese()?'每天 '+num(daily)+' 个词':num(daily)+(daily===1?' word a day':' words a day')
 return goal.end?count+(inChinese()?'，目标日期为 ':' · Target date ')+shortDate(goal.end):count
}
function goalSummary(){
 const {left}=wordProgress()
 const status=left?(inChinese()?'今天还剩 '+num(left)+' 个':num(left)+' left today'):L('Done for today')
 return '<div class="plan-goal"><div><strong>'+goalDescription()+'</strong>'+
   '<small>'+status+phoneNote()+'</small></div>'+btn(L('Edit plan'),'editWordGoal','edit-goal')+'</div>'
}

// The one number the learner sees. Everything on screen reads it from here.
function wordProgress(remaining=daily()){
 const parts=lessonSteps.vocab.map(id=>stageProgress(id,remaining))
 const total=parts.reduce((sum,s)=>sum+s.total,0)
 const done=parts.reduce((sum,s)=>sum+s.done,0)
 return {done,total,left:total-done}
}
function wordCount({done,total,left}){
 if(!total)return L('No words today')
 if(!left)return inChinese()?'今天学了 '+num(done)+' 个词':num(done)+(done===1?' word today':' words today')
 return num(done)+' / '+num(total)+(inChinese()?' 个词':total===1?' word':' words')
}
// Progress made on the paired iPhone is already counted when the Mac opens.
function phoneNote(){
 const {seen}=wordBudget(wordGoal(),S)
 const n=(S.phoneWords||[]).filter(k=>seen.has(k)).length
 return n?(inChinese()?'，其中 iPhone 上学了 '+num(n)+' 个':' · '+num(n)+' done on your iPhone'):''
}
const moreCount=20
function morePlan(){
 const course=JSON.parse(JSON.stringify(P.course))
 const {done,daily}=wordBudget(wordGoal(),S)
 course.extra=Math.max(0,done+moreCount-daily)
 planWords(course)
 return course
}
function moreButton(style='border'){
 const {focus,due}=morePlan().tasks
 const n=focus.length+due.length
 return n?btn(inChinese()?'再学 '+num(n)+' 个词':'Learn '+num(n)+(n===1?' more word':' more words'),'moreWords',style):''
}
// Extra words last for this study day only. The daily goal itself never changes.
async function moreWords(){
 if(locked||wordProgress().left)return
 locked=true
 try{
   const course=morePlan()
   await send('save',{key:'course',val:course})
   P.course=course
   activeListId='';listSession=null
   page='vocab';stage='';freePractice=false
   reset()
 }finally{locked=false}
}

function editWordGoal(){
 const goal=wordGoal(), cn=inChinese(),revision=P.pairedRevision||null
 const dialog=document.createElement('dialog')
 dialog.id='wordGoalDialog'
 dialog.setAttribute('aria-labelledby','goalTitle')
 dialog.innerHTML=`<form novalidate>
   <h2 id="goalTitle">${L('Vocabulary plan')}</h2>
   <small>${cn?'所有词库累计已学 '+num(S.vocabulary_tested)+' 个词。':num(S.vocabulary_tested)+' words studied across all collections.'}</small>
   <div class="goal-modes" role="group" aria-label="${L('Schedule')}">
     <button type="button" value="fixed">${L('Fixed daily count')}</button>
     <button type="button" value="date">${L('By end date')}</button>
   </div>
   <div class="goal-fields">
     <label>${L('Total word goal')}<input id="goalTotal" type="number" min="1" max="20000" inputmode="numeric" value="${goal.total}"></label>
     <label>${L('Words per day')}<input id="goalDaily" type="number" min="1" max="20000" inputmode="numeric" value="${goal.daily}"></label>
     <label><span id="endLabel"></span><input id="goalEnd" type="date" min="${S.date}" max="9999-12-31" value="${esc(goal.end)}"></label>
   </div>
   <div class="goal-preview" aria-live="polite"></div>
   <small>${L('The app mixes new words with words you need to see again. At least one in four is new.')}</small>
   <footer><button type="button" class="cancel">${L('Cancel')}</button><button class="solid" type="submit">${L('Save')}</button></footer>
 </form>`
 document.body.append(dialog)
 const form=dialog.querySelector('form'),preview=form.querySelector('.goal-preview')
 const total=$('#goalTotal'),daily=$('#goalDaily'),end=$('#goalEnd')
 const modes=form.querySelectorAll('.goal-modes button')
 const submit=form.querySelector('[type=submit]')
 const candidates=newWordCandidates(todayArticle(),Infinity,wordBudget(goal,S).taken)
 let mode=goal.mode,fixed=goal.daily
 function update(){
   const auto=mode==='date'
   for(const b of modes)b.setAttribute('aria-pressed',b.value===mode)
   daily.readOnly=auto
   end.required=auto
   $('#endLabel').textContent=L(auto?'End date':'End date (optional)')
   if(!auto)fixed=daily.valueAsNumber
   const draft={mode,total:total.valueAsNumber,daily:fixed,reviewLimit:goal.reviewLimit,end:end.value}
   const valid=n=>Number.isInteger(n)&&n>=1&&n<=20000
   let issue=''
   if(!valid(draft.total)||!valid(fixed))issue=L('Enter a whole number from 1 to 20,000.')
   else if(!end.validity.valid||end.value&&end.value.length!==10)issue=L('Choose today or a later date.')
   submit.disabled=!!issue
   if(issue){
     preview.textContent=issue
     if(auto)daily.value=''
     return
   }
   const available=candidates.length
   const {done,left,daily:count,remaining,reviews}=wordBudget(draft,S,0,available)
   if(auto)daily.value=count
   const n=remaining+reviews.length
   const lines=[cn?'今天已学 '+num(done)+' 个词，还剩 '+num(n)+' 个。':
     'Today · '+num(done)+(done===1?' word':' words')+' done, '+num(n)+' to go.']
   if(!left)lines.push(L('Vocabulary goal reached'))
   if(left>available)lines.push(cn?'当前词库还剩 '+num(available)+' 个新词。学完后请切换词库。':
     'This collection has '+num(available)+' new words left. Switch collections when you finish it.')
   preview.textContent=lines.join(cn?'':' ')
   return draft
 }
 for(const b of modes)b.onclick=()=>{
   if(mode===b.value)return
   mode=b.value
   if(mode==='fixed'){
     daily.value=fixed
     if(end.value<S.date)end.value=''
   }
   else{
     if(!(Number.isInteger(fixed)&&fixed>=1&&fixed<=20000))fixed=goal.daily
     if(!end.value){
       const target=Math.min(20000,total.valueAsNumber||goal.total)
       const {left,remaining}=wordBudget({mode:'fixed',daily:fixed,total:target},S)
       end.value=dateKey(new Date(Date.parse(S.date)+Math.ceil(Math.max(0,left-remaining)/Math.ceil(fixed/4))*dayInMs))
     }
   }
   update()
 }
 form.oninput=update
 form.querySelector('.cancel').onclick=()=>dialog.close()
 dialog.onclose=()=>dialog.remove()
 dialog.oncancel=e=>{if(locked)e.preventDefault()}
 form.onsubmit=async e=>{
   e.preventDefault()
   if(locked)return
   const draft=update()
   if(!draft)return
   locked=true
   try{
     const course=JSON.parse(JSON.stringify(P.course))
     delete course.extra
     planWords(course,draft)
     await send('saveWordGoal',{date:S.date,goal:draft,course,revision})
     P.wordGoal=draft
     P.course=course
     dialog.close()
     today()
     $('[data-do="editWordGoal"]')?.focus({preventScroll:true})
     toast(L('Vocabulary plan saved.'))
   }catch(err){preview.textContent=err.message}
   finally{locked=false}
 }
 update()
 dialog.showModal()
}
