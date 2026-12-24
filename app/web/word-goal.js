'use strict'
function wordGoal(){
 const pack=activePack()
 const goal=P.wordGoal||{mode:'fixed',daily:pack?20:62,reviewLimit:120,total:P.target||pack?.length||15000,end:''}
 return {...goal,reviewLimit:goal.reviewLimit??goal.daily}
}

// Use the total at the start of today so the target stays stable as answers arrive.
// Both dates count, including a deadline of today.
function wordBudget(goal,stats){
 const seen=new Set(stats.newWordsToday)
 for(const [source,key] of stats.events||[]){
   if(source==='due'||source.startsWith('due/'))seen.add(key)
 }
 const done=seen.size
 const left=Math.max(0,goal.total-stats.vocabulary_tested)
 const days=goal.end?1+(Date.parse(goal.end)-Date.parse(stats.date))/86400000:0
 const pace=days>0?Math.ceil((left+stats.newWordsToday.length)/days):0
 const daily=goal.mode==='fixed'?goal.daily:pace
 const reviews=[]
 // Keep reviews available after the deadline or after reaching the lifetime goal.
 const reviewed=done-stats.newWordsToday.length
 const limit=goal.reviewLimit??goal.daily
 for(const [key,skill] of stats.due){
   if(reviewed+reviews.length>=limit)break
   if(seen.has(key))continue
   seen.add(key)
   reviews.push([key,skill])
 }
 const remaining=Math.min(left,Math.max(0,daily-stats.newWordsToday.length))
 return {done,reviewed,left,days,pace,daily,remaining,reviews,seen}
}
function goalDescription(){
 const goal=wordGoal()
 const {daily,left}=wordBudget(goal,S)
 if(!left)return L('Vocabulary goal reached')
 if(!daily)return L('End date passed. Choose a new date to continue.')
 const count=inChinese()?'每天新学 '+num(daily)+' 个，最多复习 '+num(goal.reviewLimit)+' 个':
   num(daily)+(daily===1?' new word':' new words')+' · up to '+num(goal.reviewLimit)+' reviews per day'
 return goal.end?count+(inChinese()?'，目标日期为 ':' · Target date ')+shortDate(goal.end):count
}
function goalSummary(){
 const {focus,due}=daily()
 const status=inChinese()?'今天还需复习 '+num(due.length)+' 个，学新词 '+num(focus.length)+' 个':
   num(due.length)+' reviews + '+num(focus.length)+' new words left today'
 return '<div class="plan-goal"><div><strong>'+goalDescription()+'</strong>'+
   '<small>'+status+'</small></div>'+btn(L('Edit plan'),'editWordGoal','edit-goal')+'</div>'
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
     <label>${L('New words per day')}<input id="goalDaily" type="number" min="1" max="20000" inputmode="numeric" value="${goal.daily}"></label>
     <label>${L('Daily review limit')}<input id="goalReviews" type="number" min="0" max="20000" inputmode="numeric" value="${goal.reviewLimit}"></label>
     <label><span id="endLabel"></span><input id="goalEnd" type="date" min="${S.date}" max="9999-12-31" value="${esc(goal.end)}"></label>
   </div>
   <div class="goal-preview" aria-live="polite"></div>
   <small>${L('Extra reviews carry over without reducing new words. Set zero to pause reviews.')}</small>
   <footer><button type="button" class="cancel">${L('Cancel')}</button><button class="solid" type="submit">${L('Save')}</button></footer>
 </form>`
 document.body.append(dialog)
 const form=dialog.querySelector('form'),preview=form.querySelector('.goal-preview')
 const total=$('#goalTotal'),daily=$('#goalDaily'),cap=$('#goalReviews'),end=$('#goalEnd')
 const modes=form.querySelectorAll('.goal-modes button')
 const submit=form.querySelector('[type=submit]')
 const candidates=newWordCandidates(todayArticle())
 let mode=goal.mode,fixed=goal.daily
 function update(){
   const auto=mode==='date'
   for(const b of modes)b.setAttribute('aria-pressed',b.value===mode)
   daily.readOnly=auto
   end.required=auto
   $('#endLabel').textContent=L(auto?'End date':'End date (optional)')
   if(!auto)fixed=daily.valueAsNumber
   const draft={mode,total:total.valueAsNumber,daily:fixed,reviewLimit:cap.valueAsNumber,end:end.value}
   const valid=n=>Number.isInteger(n)&&n>=1&&n<=20000
   let issue=''
   if(!valid(draft.total)||!valid(fixed))issue=L('Enter a whole number from 1 to 20,000.')
   else if(!Number.isInteger(draft.reviewLimit)||draft.reviewLimit<0||draft.reviewLimit>20000)issue=L('Enter a review limit from 0 to 20,000.')
   else if(!end.validity.valid||end.value&&end.value.length!==10)issue=L('Choose today or a later date.')
   submit.disabled=!!issue
   if(issue){
     preview.textContent=issue
     if(auto)daily.value=''
     return
   }
   const {reviewed,left,pace,remaining,reviews,seen}=wordBudget(draft,S)
   if(auto)daily.value=pace||fixed
   const available=candidates.filter(k=>!seen.has(k)).length
   const n=Math.min(available,remaining)
   const learned=num(S.newWordsToday.length)
   const lines=[cn?'今天已学新词 '+learned+' 个，复习 '+num(reviewed)+' 个。还需学新词 '+n+' 个，复习 '+reviews.length+' 个。':
     'Today you learned '+learned+' new and reviewed '+num(reviewed)+'. Remaining today · '+n+' new and '+reviews.length+' reviews.']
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
       end.value=dateKey(new Date(Date.parse(S.date)+Math.ceil((left-remaining)/fixed)*dayInMs))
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
