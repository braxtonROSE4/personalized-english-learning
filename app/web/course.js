const stepNames={due:'Words',focus:'Words',pick:'Choose',fill:'Fill in',spell:'Listen',o:'Speak',read:'Read'}
const lessonSteps={vocab:['focus','due'],practice:['pick','fill','spell','o']}
const stepType={focus:'识义',pick:'Choose',fill:'Fill in',spell:'Dictation',o:'提取'}
const unique=a=>[...new Set(a)]
let quickWords
let builtins={}
const activePack=()=>builtins[P.builtin]
const packNames={general:'General English',ielts:'IELTS',toefl:'TOEFL',ai:'AI and LLMs',original:'Original plan'}
const todayArticle=()=>article(P.course?.article)
// The feed can already hold the next day's article.
const newestArticle=(list=reading)=>list.find(a=>a.added<=S.date)
function canGap(k){
 const c=C[k]
 return c&&!c.spoken&&!c.custom&&c.ex.some(t=>wordRx(c.w).test(t))
}
const wordRx=w=>new RegExp('\\b'+w.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')+'\\b','i')
const isWord=k=>C[k]?.builtIn||k.startsWith('单词/')||C[k]?.custom=='word'
const sets=()=>Object.keys(S.skills)
const recognised=()=>sets().filter(k=>isWord(k)&&S.skills[k]['识义']?.[3]>=2).length
const spokenCount=()=>sets().filter(k=>isWord(k)&&['提取','换景'].some(m=>S.skills[k][m]?.[3]>=2)).length
function arrange(){
 const a=reading.find(a=>a.examples&&a.added<=S.date)||reading[0]
 const speak=K.filter(k=>C[k].spoken&&C[k].article==a?.id&&!S.skills[k])
 const us=unique([...speak,...K.filter(k=>C[k].spoken&&!S.skills[k])]).slice(0,3)
 const tasks={due:[],focus:[],pick:[],fill:[],spell:[],o:activePack()?[]:S.o,read:a?[a.id]:[],us}
 return {date:S.date,article:a?.id,tasks,core:[],pos:{},before:{o:activePack()?0:S.studied.filter(x=>x[1]=='提取').length},locked:false}
}
function newWordCandidates(a,limit=Infinity,excluded=new Set()){
 const unseen=k=>!excluded.has(k)&&C[k]&&!S.skills[k]?.['识义']
 if(activePack())return activePack().filter(unseen).slice(0,limit)
 const priority=unique([...(a?linked(a):[]),...K.filter(k=>P[k]?.star&&canGap(k))])
   .filter(k=>unseen(k)&&isWord(k)&&!S.skills[k]&&!S.o.includes(k)).slice(0,Math.min(8,limit))
 const pool=new Set(priority)
 for(const k of quickWords){
   if(pool.size>=limit)break
   if(unseen(k))pool.add(k)
 }
 // Continue in the former extension pool once the main course runs out.
 if(pool.size<limit)for(const k of K){
   if(pool.size>=limit)break
   if(C[k].extended&&unseen(k))pool.add(k)
 }
 return [...pool]
}
function planWords(plan,goal=wordGoal()){
 const pack=activePack()
 const {extra=0,article:id}=plan
 let budget=wordBudget(goal,S,extra)
 let words=newWordCandidates(article(id),budget.remaining,budget.taken)
 // When the collection runs short, words due again fill the rest of the day.
 if(words.length<budget.remaining){
   budget=wordBudget(goal,S,extra,words.length)
   words=words.slice(0,budget.remaining)
 }
 const {reviews,reviewed}=budget
 plan.tasks.due=reviews
 plan.pos.due=0
 plan.before.due=reviewed
 plan.tasks.focus=words
 plan.pos.focus=0
 plan.before.focus=S.newWordsToday.length
 for(const field of [plan.tasks,plan.pos,plan.before,plan.overlap]){
   if(field){delete field.q;delete field.more}
 }
 if(plan.locked)return
 const due=reviews.map(x=>x[0])
 if(pack){
   const selected=new Set(pack)
   plan.core=unique([...due,...S.newWordsToday,...words].filter(k=>selected.has(k)))
 }else{
   plan.core=unique([...S.studied.map(x=>x[0]),...S.newWordsToday,...words,...S.o,...due]).filter(k=>canGap(k)&&!C[k].usageCard)
 }
 sequence(plan)
}
function sequence(plan){
 if(plan.locked)return
 const ordered=[...plan.core].filter(k=>C[k]&&canGap(k)).sort((a,b)=>rank(a)-rank(b)||Number(!!C[b].article)-Number(!!C[a].article))
 const chosen=unique([...ordered.filter(k=>rank(k)<=2).slice(0,4),...ordered.filter(k=>C[k].article==plan.article),...ordered]).slice(0,10)
 if(activePack()){
   const practice=plan.core.filter(k=>C[k]).slice(0,10)
   plan.tasks.pick=chosen
   plan.tasks.fill=chosen.slice(0,8)
   plan.tasks.spell=practice.slice(0,4)
   plan.tasks.o=practice.slice(0,2)
   plan.bonusSpeak=true
   return
 }
 plan.tasks.pick=chosen;plan.tasks.fill=chosen.slice(0,8);plan.tasks.spell=chosen.slice(0,4)
 if(!plan.before.o&&(!plan.tasks.o.length||plan.bonusSpeak)){plan.tasks.o=chosen.slice(0,2);plan.bonusSpeak=true}
}
function daily(){
 const p=P.course, result={}
 for(const [n,keys] of Object.entries(p.tasks)){
   result[n]=keys.slice(p.pos[n]||0).filter(x=>{
     if(n==='focus'&&S.skills[x]?.['识义'])return false
     if(n==='read')return article(x)&&answers(article(x)).length<article(x).quiz.length
     if(n==='due')return S.due.some(y=>x[0]===y[0]&&x[1]===y[1])
     // A review can also satisfy a first test after today's plan was saved.
     if(n==='o'&&!p.bonusSpeak)return C[x]&&S[n].includes(x)
     return C[x]
   })
 }
 return result
}
// Weave both queues into one, in proportion, so neither arrives as a block.
function wordQueue(remaining=daily()){
 const steps=lessonSteps.vocab.map(id=>({id,items:remaining[id],...stageProgress(id,remaining)}))
 const queue=[]
 for(let n=steps.reduce((sum,s)=>sum+s.items.length,0);n>0;n--){
   let next=null
   for(const s of steps){
     if(s.at===undefined)s.at=0
     if(s.at<s.items.length&&(!next||(s.done+s.at)*next.total<(next.done+next.at)*s.total))next=s
   }
   queue.push({stage:next.id,item:next.items[next.at++]})
 }
 return queue
}
function stageProgress(id,remaining){
 const total=P.course.tasks[id].length+(P.course.before[id]||0)
 return {id,total,done:total-remaining[id].length}
}
function dailyPlan(remaining){
 const sections=Object.entries(lessonSteps).map(([id,steps])=>{
   const active=steps.map(step=>stageProgress(step,remaining)).filter(s=>s.total>0)
   // Count each answered question only once.
   const overlap=steps.filter(n=>n==='o'&&!P.course.bonusSpeak).reduce((sum,n)=>
     sum+Math.max(0,P.course.tasks[n].length-(P.course.pos[n]||0)-remaining[n].length+(P.course.overlap?.[n]||0)),0)
   return {
     id,
     total:active.reduce((sum,s)=>sum+s.total,0)-overlap,
     done:active.reduce((sum,s)=>sum+s.done,0)-overlap,
     detail:id==='vocab'?L('Meaning, spelling and use'):active.map(s=>s.id==='spell'&&inChinese()?'听写':L(stepNames[s.id])).join(inChinese()?'、':', ')
   }
 })
 const article=todayArticle()
 if(article)sections.push({id:'read',total:article.quiz.length,done:answers(article).length,detail:article.title})
 return sections.filter(section=>section.total>0)
}
async function startCourse(){
 if(P.course?.date!=S.date||!P.course.tasks){P.course=arrange();spokenList=[];spokenPos=0}
 else if(!todayArticle()?.personal&&newestArticle()?.added==S.date&&newestArticle().examples&&P.course.article!==newestArticle().id){
   const fresh=arrange(), p=P.course
   p.article=fresh.article;p.tasks.read=fresh.tasks.read
   p.tasks.us=unique([...p.tasks.us.slice(0,p.pos.us||0),...fresh.tasks.us])
 }
 planWords(P.course)
 await save('course',P.course)
}
let weekOffset=0
const activityWeeks=15
const dayInMs=86400000
const dateKey=date=>date.toISOString().slice(0,10)
const shortDate=date=>new Date(date).toLocaleDateString(uiLanguage,{month:'short',day:'numeric',year:'numeric',timeZone:'UTC'})
function readingDates(record){
 return record.answerDates||Array(record.answers?.length||0).fill(record.date)
}
function studyActivity(){
 const counts={...S.activity}
 for(const [id,entry] of Object.entries(P)){
   if(!id.startsWith('reading-')||!entry?.answers?.length)continue
   for(const date of readingDates(entry))if(date)counts[date]=(counts[date]||0)+1
 }
 return counts
}
function studyStreak(days){
 let time=Date.parse(S.date)
 if(!days.has(S.date))time-=dayInMs
 let count=0
 while(days.has(dateKey(new Date(time)))){
   count++
   time-=dayInMs
 }
 return count
}
function renderActivity(counts=studyActivity()){
 const now=new Date(S.date)
 const first=now.getTime()-(now.getUTCDay()+7*(activityWeeks-1-weekOffset))*dayInMs
 const cells=[],months=[]
 let lastLabel=-3,active=0
 for(let i=0;i<activityWeeks*7;i++){
   const day=new Date(first+i*dayInMs)
   const date=dateKey(day)
   if(date>S.date)break
   const week=Math.floor(i/7)
   if((!i||day.getUTCDate()===1)&&week-lastLabel>=2&&week<activityWeeks-1){
     const month=day.toLocaleDateString(uiLanguage,{month:'short',timeZone:'UTC'})
     months.push('<span style="grid-column:'+(week+1)+'">'+month+'</span>')
     lastLabel=week
   }
   const n=counts[date]||0
   if(n)active++
   const level=n>=75?4:n>=30?3:n>=10?2:n?1:0
   const title=shortDate(date)+(inChinese()?'，完成 ':'  ')+num(n)+((inChinese()?' 题':n===1?' answer':' answers'))
   const current=date===S.date?' aria-current="date"':''
   cells.push('<time datetime="'+date+'" data-level="'+level+'"'+current+' aria-label="'+title+'" title="'+title+'"></time>')
 }
 const target=$('#studyActivity')
 const caption=inChinese()?activityWeeks+' 周内学习了 '+active+' 天':active+(active===1?' active day':' active days')+' in '+activityWeeks+' weeks'
 target.style.setProperty('--weeks',activityWeeks)
 target.innerHTML='<div class="activity-head"><small>'+caption+'</small><div>'+
   btn('‹','weeks','',-activityWeeks,L('Previous 15 weeks'))+btn('›','weeks','',activityWeeks,L('Next 15 weeks'))+
   '</div></div><div class="activity-months">'+months.join('')+'</div>'+
   '<div class="activity-grid" role="group" aria-label="'+L('Daily study activity, Sunday to Saturday')+'">'+cells.join('')+'</div>'
 target.querySelector('[data-v="'+activityWeeks+'"]').disabled=weekOffset===0
}
function studiedExpressions(){
 const expressions=new Set(),patterns=new Set()
 for(const k of sets()){
   const c=C[k]
   if(!c||isWord(k))continue
   const pattern=c.usageCard||k.startsWith('式/')||k.startsWith('句/')
   const text=c.usageCard?(c.pattern||c.ex[0]):c.w
   if(!text)continue
   const id=text.normalize('NFKC').trim().replace(/\s+/g,' ').replace(/’/g,"'").toLowerCase()
   if(pattern)patterns.add(id)
   else expressions.add(id)
 }
 for(const id of patterns)expressions.delete(id)
 return {expressions:expressions.size,patterns:patterns.size,total:expressions.size+patterns.size}
}
function today(){
 const pending=daily()
 const plan=dailyPlan(pending)
 const words=wordProgress(pending)
 const next=plan.find(section=>section.done<section.total)
 const percent=words.total?Math.floor(100*words.done/words.total):0
 const counts=studyActivity()
 const streak=studyStreak(new Set(Object.keys(counts)))
 const {expressions,patterns,total:studied}=studiedExpressions()
 const details=num(expressions)+((inChinese()?' 个表达':expressions===1?' expression':' expressions'))+(inChinese()?'，':' and ')+num(patterns)+((inChinese()?' 个句型':patterns===1?' pattern':' patterns'))
 const cards='<section class="study-streak"><div class="streak-line"><h2>'+L('Study Streak')+'</h2><b>'+streak+((inChinese()?' 天':streak===1?' day':' days'))+'</b></div>'+
   '<div id="studyActivity"></div></section>'+
   '<section class="metric words-total"><h2>'+L('Words Studied')+'</h2><b>'+num(S.vocabulary_tested)+'</b><small>'+(inChinese()?'目标 ':'of ')+num(wordGoal().total)+' '+L('words')+'</small></section>'+
   '<section class="metric expressions-total"><h2>'+L('Expressions &amp; Patterns')+'</h2><b>'+num(studied)+'</b><small>'+details+'</small></section>'
 const action=next?btn(next.done||words.done?L('Continue'):L('Start'),'lesson','',next.id):moreButton('')||btn(L('View stats'),'progressView','','stats')
 const progress='<section class="daily-total"><h2>'+L('Daily Progress')+'</h2>'+
   '<div class="progress-dial"><svg viewBox="0 0 100 100" aria-hidden="true"><circle cx="50" cy="50" r="46"/>'+
   (percent?'<circle class="finished-arc" cx="50" cy="50" r="46" pathLength="100" stroke-dasharray="'+percent+' 100"/>':'')+
   '</svg><b>'+percent+'%</b></div>'+
   '<span>'+wordCount(words)+'</span>'+action+'</section>'
 $('#body').innerHTML='<div class="dashboard">'+cards+progress+'</div>'+
   '<div class="progress-views" role="group" aria-label="'+L('My Progress')+'">'+
   btn(L('Today’s Learning Plan'),'progressView','','plan')+
   btn(L('Learning Stats'),'progressView','','stats')+
   btn(L('History'),'progressView','','history')+
   '</div><section id="progressDetails"></section>'
 renderActivity(counts)
 showProgress(progressView,plan)
}
let progressView='plan'
function showProgress(view,plan){
 const views={plan:learningPlan,stats:learningStats,history:studyHistory}
 if(!Object.hasOwn(views,view))return
 progressView=view
 const details=$('#progressDetails')
 for(const tab of document.querySelectorAll('.progress-views button')){
   const selected=tab.dataset.v===view
   tab.setAttribute('aria-pressed',selected)
   tab.setAttribute('aria-controls',details.id)
   if(selected)details.setAttribute('aria-label',tab.textContent)
 }
 details.innerHTML=views[view](plan)
}
function learningPlan(plan=dailyPlan(daily())){
 const rows=plan.map(section=>{
   const count=section.done+' / '+section.total
   const content='<span class="day-icon">'+ico(section.id)+'</span>'+
     '<span class="day-description"><strong>'+L(pages[section.id])+'</strong><small>'+esc(section.detail)+'</small></span>'+
     '<span class="day-count">'+count+track(section.done,section.total)+'</span>'+ico('next')
   return btn(content,'lesson','day-row',section.id)
 })

 const complete=plan.every(section=>section.done>=section.total)
 return goalSummary()+(complete?'<p class="plan-complete">'+L('All done for today')+'</p>':'')+'<div class="day-list">'+rows.join('')+'</div>'
}
function learningStats(){
 const goal=wordGoal().total
 const read=[...reading,...personalReading].filter(a=>a.quiz.length&&answers(a).length===a.quiz.length).length
 const ratings=new Map(levels.map(label=>[label,0]))
 for(const k of K){
   if(!isWord(k))continue
   const label=statusOf(k)
   if(ratings.has(label))ratings.set(label,ratings.get(label)+1)
 }
 const groups=levels.map((label,i)=>btn('<b>'+num(ratings.get(label))+'</b>'+L(label),'showLevel','r'+i,wordLevels[i])).join('')
 const row=(title,value)=>'<div class="stat-line"><span>'+title+'</span><b>'+value+'</b></div>'
 const link=(text,action,value='')=>btn(L(text)+ico('next'),action,'stat-link',value)
 return '<div class="stats-spread">'+
   '<section><div class="goal-line"><h2>'+L('Vocabulary goal')+'</h2>'+btn(L('Edit plan'),'editWordGoal','edit-goal')+'</div>'+
   '<small>'+goalDescription()+'</small>'+
   track(S.vocabulary_tested,goal)+
   row(L('Recognized on repeat review'),num(recognised()))+
   '<small class="ratings-label">'+L('All rated words')+'</small><div class="word-ratings" role="group" aria-label="'+L('Browse words by familiarity')+'">'+groups+'</div></section>'+
   '<section><h2>'+L('Speaking &amp; reading')+'</h2>'+
   row(L('Speaking tests completed'),num(S.ocount)+' / 252')+
   row(L('Words spoken from memory'),num(spokenCount()))+
   row(L('Readings completed'),num(read))+
   '<div class="stat-links">'+link('Sentence patterns','showLevel','Sentence patterns')+
   link(pages.us,'nav','us')+link('Missed questions','errors')+'</div></section></div>'
}
function studyHistory(){
 const days=Object.keys(S.days).sort().reverse().slice(0,14)
 const rows=days.map(d=>{
   const [total,independent]=S.days[d]
   const rate=total?(100*independent/total).toFixed(1):0
   return '<tr><th scope="row">'+shortDate(d)+'</th><td>'+num(total)+'</td><td>'+num(independent)+'</td>'+
     '<td><div class="review-rate">'+track(independent,total)+'<span>'+rate+'%</span></div></td></tr>'
 }).join('')
 const history=days.length?'<table><thead><tr><th scope="col">'+L('Date')+'</th><th scope="col">'+L('Formal answers')+'</th><th scope="col">'+L('Independent')+'</th><th scope="col">'+L('Independent %')+'</th></tr></thead><tbody>'+rows+'</tbody></table>':
   '<p class="small">'+L('Your results will appear here after your first formal answer.')+'</p>'
 return '<div class="review-history"><div class="history-title"><div><h2>'+L('Study history')+'</h2><small>'+L('The last 14 study days. Independent answers use no hints.')+'</small></div>'+
   btn(L('View missed questions'),'errors','border')+'</div>'+history+'</div>'
}
function lesson(header=''){
 const remaining=daily()
 const steps=lessonSteps[page]
 const queue=page==='vocab'?wordQueue(remaining):null
 const available=steps.filter(id=>remaining[id].length)
 const group=id=>steps.filter(s=>stepNames[s]===stepNames[id])
 // Inside a shared tab, start with the first step that still has questions.
 if(stage)stage=group(stage).find(id=>remaining[id].length)||stage
 if(!available.includes(stage))stage=available[0]
 if(queue)stage=queue[0]?.stage
 const tabs=unique(steps.map(id=>stepNames[id])).map(name=>{
   const ids=steps.filter(id=>stepNames[id]===name)
   const parts=ids.map(id=>stageProgress(id,remaining))
   const total=parts.reduce((sum,s)=>sum+s.total,0)
   const done=parts.reduce((sum,s)=>sum+s.done,0)
   if(!total)return ''
   const complete=done===total
   if(complete&&ids.includes('o')&&P.course.tasks.o.some(k=>C[k])){
     return '<button data-do="repeatSpeak" class="finished repeat-speak">'+L(name)+' <small>'+done+'/'+total+'</small><span>'+L('Practice again')+'</span></button>'
   }
   const style=ids.includes(stage)?'here':complete?'finished':''
   const target=ids.find(id=>remaining[id].length)||ids[0]
   return '<button data-do="stage" data-v="'+target+'" class="'+style+'" '+(complete?'disabled':'')+'>'+
     (name==='Listen'&&inChinese()?'听写':L(name))+' <small>'+done+'/'+total+'</small></button>'
 }).join('')
 const words=queue&&wordProgress(remaining)
 const steer=queue?(words.total?'<div class="list-round"><small>'+wordCount(words)+'</small>'+track(words.done,words.total)+'</div>':''):
   '<div class="journey" role="group" aria-label="'+L(pages[page])+'">'+tabs+'</div>'
 $('#body').innerHTML=header+steer+'<div id="exercise"></div>'
 if(!stage){
   const next=dailyPlan(remaining).find(section=>section.done<section.total)
   const action=next?btn(L('Go to')+' '+L(pages[next.id]),'lesson','solid',next.id):btn(L('Back to')+' '+L(pages.today),'continue','solid')
   $('#exercise').innerHTML='<div class="panel"><h2>'+L(pages[page])+' '+L('complete for today')+'</h2><div class="buttons">'+action+(queue?moreButton():'')+'</div></div>'
   return
 }
 const item=remaining[stage][0]
 if(stage==='due'){[key,mode]=item;kind='正式'}
 else{key=item;mode=stepType[stage];kind=['识义','提取'].includes(mode)?'正式':mode}
 task()
}
let spokenList=[],spokenPos=0
function usPage(){
 const all=K.filter(k=>C[k].spoken)
 if(!spokenList.length){
   const pending=unique([...all.filter(k=>S.due.some(x=>x[0]==k)),...(daily().us||[])])
   spokenList=pending.length?pending:all.filter(k=>!S.skills[k]).slice(0,3)
   if(!spokenList.length)spokenList=all.slice(0,3)
 }
 const k=spokenList[spokenPos]
 $('#body').innerHTML='<div id="exercise"></div><details class="panel"><summary>'+withCount(L('All expressions'),all.length)+'</summary><div class="buttons">'+all.map(id=>btn(esc(C[id].w),'phrase','border',id)).join('')+'</div></details>'
 if(!k){$('#exercise').innerHTML='<div class="panel"><h2>'+L('Round complete')+'</h2>'+btn(L('Practice again'),'restartUS','border')+btn(L('Back to')+' '+L(pages.today),'continue','solid')+'</div>';return}
 key=k;mode=kind='口语表达';task()
}
// A word that was answered before is asked with a sentence the learner has not seen for it.
// undefined: not answered yet, use the word's own sentence. null: there is no other sentence.
// The choice stays the same until the answer is saved, even after a wrong answer is recorded.
function otherSentence(){
 if(!('other' in state))state.other=studyingList()?listSentence(listSession.items[listSession.pos]):S.sentences?.[C[key].parent||key]
 return state.other
}
// A study list has its own meaning for each word, and it can differ from the meaning on the word's card.
// The sentences belong to the card's meaning, so they are used only when both definitions are the same.
function listSentence(entry){
 if(!listReview(entry))return undefined
 const other=S.sentences?.[entry.key], same=x=>(x||'').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim()
 return other&&other!==entry.example&&same(entry.meaning)===same(C[entry.key].en?.[0])?other:null
}
// Hide the word in its own definition, including forms such as "translating" for "translate".
function hideWord(word,text){
 const plain=word.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')
 const forms=/[a-z]{2}y$/i.test(word)?plain.slice(0,-1)+'[yi][a-z]*':word.length>4?plain.replace(/e$/i,'')+'[a-z]*':plain+'(?:s|es|d|ed|ing)?'
 return text.replace(new RegExp('\\b'+forms+'\\b','gi'),'…')
}
const meaningCue=c=>hideWord(c.w,englishText(c.en?.[0])||c.z||'')
const meanings=c=>(c.z||'').replace(/(^|[\s/])[a-z]{1,4}\./g,' ').split(/[，,、;；/\s]+/).filter(Boolean)
// A choice that means the same as the answer would also be right.
function sameMeaning(a,b){
 const terms=new Set(meanings(a))
 return meanings(b).some(t=>terms.has(t))||!!a.en?.[0]&&a.en[0]===b.en?.[0]
}
function formGap(c){
 let lines=c.ex.filter(l=>wordRx(c.w).test(l))
 let line=lines[kind=='Fill in'&&lines.length>1?1:0]
 if(!line)return ['<span class="blank">　</span>',c.w]
 // The answer is saved to the word's own sentence, so another sentence never adds a review.
 if(!dueAnswer())state.line=line
 const other=otherSentence()
 if(other===null&&meaningCue(c))return ['',c.w]
 state.shown=other||line
 let pieces=state.shown.split(wordRx(c.w))
 return [pieces.map(esc).join('<span class="blank">　</span>'),c.w]
}
function contextInfo(k){
 const c=C[k]
 const uses=sets().filter(id=>C[id]?.parent==k)
 return (c.usageCard&&C[c.parent]?'<div class="row"><small>'+meta(C[c.parent].w,L(statusOf(c.parent))||L('Unrated'))+'</small>'+btn(L('View word'),'related','quiet',c.parent)+'</div>':'')+(c.pattern?'<p class="sentence"><b>'+esc(c.pattern)+'</b></p>':'')+(c.usage?'<p>'+esc(c.usage)+'</p>':'')+
 (c.url?'<p><a href="'+esc(c.url)+'">'+esc(c.title)+' ↗</a> <small>'+L('Adapted practice')+'</small></p>':'')+
 Object.entries(S.skills[k]||{}).map(([skill,[d,g,n]])=>'<p class="small">'+meta(L(tr[skill]||skill),L(tr[g]),L('Next review')+' '+n)+'</p>').join('')+
 (uses.length?'<h3>'+L('Sentence practice')+'</h3>'+uses.map(id=>'<p>'+esc(C[id].ex[0])+' '+btn(L('Review sentence'),'related','quiet',id)+'<br><small>'+meta(L(statusOf(id)),L('Next review')+' '+S.last[id][3])+'</small></p>').join(''):'')
}
function uid(){return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g,c=>{const n=crypto.getRandomValues(new Uint8Array(1))[0]&15;return (c=='x'?n:n&3|8).toString(16)})}
async function commitRating(k,index,origin){
 if(locked||!levels[index])return
 locked=true
 try{
 const modal=dlg.open, inTask=!!$('#exercise')&&k==key
 const advance=inTask&&(!modal||state.reveal||mode=='识义')
 const practice=advance&&isFreePractice()
 const inList=advance&&studyingList()
 const schedule=advance&&!inList&&!practice&&!!lessonSteps[page]
 const spoken=advance&&page==='us'
 const item=C[k], plan=JSON.parse(JSON.stringify(P.course))
 let skill=advance?exerciseSkill():item.usageCard?'句式':item.spoken?'口语表达':'识义'
 let source=inList?'list':schedule?stage:spoken?'spoken':practice?'free':'library'
 if(source==='focus'){
   if(activePack())source='pack'
   else if(quickWords.has(k))source='q'
 }
 const x={date:S.date,k,mode:skill,source,mark:levels[index],uid:uid()}
 if(advance){
  x.label=tr[state.type]||state.type
  if(source==='pack'){
    x.label=L(packNames[P.builtin])
    x.example=item.ex[0]
    x.meaning=item.en[0]
  }
  if(inList){
    const card=listCard(k)
    x.example=card.ex[0]
    x.meaning=card.en[0]
    x.label=currentList().name
  }
  x.guess=state.guess??state.draft
  if(item.spoken){
    x.prompt=$('.turn:not(.own) p')?.textContent
    x.example=$('.turn.own p')?.textContent
  }else if(state.dialog)x.prompt=state.dialog[0]+(state.follow?' '+state.dialog[2]:'')
  else if(['提取','换景','Recall'].includes(state.type))x.prompt=$('.sentence-answer .answer-cue, .prompt h2')?.textContent
  x.task=({'Choose':'pick','Fill in':'fill','Dictation':'spell'})[state.type]
  if(state.correct!=null)x.correct=state.correct
  if(state.line&&!item.usageCard){x.sentence={line:state.line,answer:state.answer};x.wordMark=state.wordMark||''}
  if(state.shown)x.example=x.shown=state.shown
 }
 if(advance&&item.usageCard)x.wordMark=state.wordMark||''
 if(modal)x.note=dlg.querySelector('textarea').value.trim()
 if(practice)x.drill={...drill,pos:drill.pos+1}
 if(schedule&&stage!='due'){
   const start=plan.pos[stage]||0
   const position=plan.tasks[stage].indexOf(k,start)
   if(position>start&&stage==='o'&&!plan.bonusSpeak){
     plan.overlap=plan.overlap||{}
     plan.overlap[stage]=(plan.overlap[stage]||0)+position-start
   }
   if(position>=0)plan.pos[stage]=position+1
   if(['pick','fill','spell'].includes(stage)||stage=='o'&&plan.bonusSpeak)plan.locked=true
 }
 if(spoken&&plan.tasks.us.includes(k)){
   let at=plan.pos.us||0, idx=plan.tasks.us.indexOf(k)
   if(idx>=at){plan.tasks.us.splice(idx,1);plan.tasks.us.splice(at,0,k);plan.pos.us=at+1}
 }
 x.course=plan
 const res=await send('study',x)
 // The answer was given after midnight and is saved under the new day. Load that day's plan.
 if(res.stats.date!==x.date){
   if(modal)dlg.close()
   await load()
   return
 }
 S=res.stats;P=res.prefs
 if(P[res.updated]?.sentence){C[res.updated]=P[res.updated].sentence;if(!K.includes(res.updated))K.push(res.updated)}
 if(modal)dlg.close()
 if(res.rescheduled){
   reset()
   toast(L('Your daily plan has been updated. This answer was not counted.'))
   return
 }
 if(inList)listSession.pos++
 if(practice)drill=P.drill
 if((!schedule&&skill==='识义')||x.wordMark){
   planWords(P.course)
   await save('course',P.course)
 }else if(!P.course.locked)sequence(P.course)
 if(spoken)spokenPos++
 if(schedule&&item.spoken){spokenList=[];spokenPos=0}
 if(page=='book'&&modal){
   let next=bookNext;book()
   if(next&&C[next])notes(next)
   return
 }
 if(advance){reset();return}
 if(page=='book')book()
 if(page==='vocab'&&currentList()&&!listSession)renderVocabulary()
 }finally{locked=false}
}
let bookNext=null
let bookOrder=[]
function notebookBar(){
 const shelves=notebooks.map(name=>{
   const count=K.filter(k=>matches(k,name)).length
   return btn(withCount(L(name),count),'showLevel',name===filter?'here':'',name)
 }).join('')
 const canPractice=notebooks.includes(filter)&&K.some(k=>matches(k,filter))
 const practiceButton=canPractice?btn(L('Practice this notebook'),'notebookDrill','solid',filter):''
 const notesButton=btn(L('My notes'),'showLevel',filter==='Note'?'here':'','Note')
 $('#libraryLinks').insertAdjacentHTML('beforebegin','<div class="shelves">'+shelves+practiceButton+notesButton+'</div>')
}
async function recordMiss(){
 const c=C[key]
 const x={uid:uid(),k:key,date:S.date,mode:dueAnswer()?mode:c.usageCard?'句式':'听写',source:'miss',mark:'Unknown',correct:false,guess:String(state.guess||'').slice(0,500)}
 if(state.line&&!c.usageCard)x.sentence={line:state.line,answer:state.answer}
 if(state.shown)x.shown=state.shown
 const res=await send('study',x)
 // A new day began. The learner still rates this exercise, and that rating loads the new plan.
 if(res.stats.date!==x.date)return
 S=res.stats;P=res.prefs
 if(P[res.updated]?.sentence){C[res.updated]=P[res.updated].sentence;if(!K.includes(res.updated))K.push(res.updated)}
}
