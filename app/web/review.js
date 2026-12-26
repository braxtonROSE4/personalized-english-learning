const usageRatings=['I can use it','I needed a hint','I could not use it'], speakingRatings=['I said it on my own','I needed a hint','I could not say it']
const labelsBySkill={'听写':['I spelled it','I hesitated','I could not spell it'],'句式':usageRatings,'口语表达':speakingRatings,'提取':speakingRatings,'换景':speakingRatings}
// An answer to a due item is saved to that item and its skill, even when the word needs
// a different exercise. Otherwise the same item would come back every day.
const dueAnswer=()=>page==='vocab'&&stage==='due'&&kind==='正式'&&!isFreePractice()&&!studyingList()
function exerciseSkill(){
 const c=C[key]
 if(dueAnswer())return mode
 if(c.usageCard||state.line)return '句式'
 if(c.spoken)return '口语表达'
 return ({'Dictation':'听写','Recall':'提取','Dialogue':'提取'}[state.type]||mode||'识义')
}
function optionalWord(){
 const k=C[key].parent||key, word=C[k].w, mark=state.wordMark
 const last=S.skills[k]?.['识义'], meaning=last?levels[levels.indexOf(tr[last[1]])]:L('Not tested')
 return '<div class="wordbar"><div><span>'+L('Word')+'</span> <b>'+esc(word)+'</b><small>'+(mark?L('Saves with this answer. Click again to clear.'):meta(L('Rating optional'),L('Current rating')+(inChinese()?'（'+L(meaning)+'）':' ('+L(meaning)+')')))+'</small></div><div role="group" aria-label="'+L('Word familiarity')+'" class="wordbtns">'+levels.map((label,i)=>'<button type="button" class="switch r'+i+'" data-do="wordMark" data-v="'+i+'" aria-pressed="'+(levels[i]===mark)+'" title="Shift + '+(i+1)+'">' +L(label)+'</button>').join('')+'</div></div>'
}
function toggleWord(i){
 if(locked||!$('.wordbar')||!levels[i])return
 state.wordMark=state.wordMark==levels[i]?'':levels[i]
 $('.wordbar').outerHTML=optionalWord()
 const element=$('.wordbar small'), selected=state.wordMark
 if(selected){
   const k=C[key].parent||key
   send('preview',{k,mode:'识义'}).then(days=>{
     if(element?.isConnected)element.textContent=L('Review')+' '+days[i].slice(5)+(inChinese()?'，再点一次取消。':'. Click again to clear.')
   }).catch(()=>{})
 }
}
function ratingBar(k,skill,formal){
 const labels=labelsBySkill[skill]||levels
 const heading={'听写':L('Could you spell the word?'),'句式':L(formal&&!state.shown?'How well do you know this word?':'How well did you recall the word in this sentence?'),'提取':L('Did you say a full sentence using this word?'),'口语表达':L('How did you answer?'),'换景':L('Could you use it in the new situation?')}[skill]||L('How well do you know this word?')
 const optional=formal&&skill=='句式'&&(C[k].usageCard||!dueAnswer())&&C[C[k].parent||k]
 return '<div class="assess">'+(optional?optionalWord():'')+'<div class="split"><strong>'+heading+'</strong><small>'+L('Choose a rating to continue')+'</small></div><div class="ratings" data-word="'+esc(k)+'" data-skill="'+esc(skill)+'">'+labels.map((label,i)=>'<button type="button" class="rate r'+i+'" data-do="'+(formal?'grade':'mark')+'" data-v="'+i+'" title="'+L(levels[i])+'"><span>'+(formal?'<span class="key">'+(i+1)+'</span> ':'')+L(label)+'</span><small class="dueHint"></small></button>').join('')+'</div></div>'
}
function previewDates(root){
 const bar=root?.querySelector('.ratings[data-skill]')
 if(!bar)return
 const request={k:bar.dataset.word,mode:bar.dataset.skill}
 if(root.id=='exercise'){
   request.correct=state.correct
   request.line=state.line
 }
 send('preview',request).then(days=>{
   if(!bar.isConnected)return
   bar.querySelectorAll('.dueHint').forEach((el,i)=>{
     const gap=Math.round((Date.parse(days[i])-Date.parse(S.date))/86400000)
     el.textContent=gap<=0?L('Review today'):gap==1?L('Review tomorrow'):(inChinese()?gap+' 天后复习':'Review in '+gap+' days')
     el.title=days[i]
   })
 }).catch(()=>{})
}
function skillPanel(k){
 if(!isWord(k))return ''
 const all=[k,...sets().filter(id=>C[id]?.parent==k)]
 const result=(title,val,date)=>'<div><small>'+L(title)+'</small><b>'+esc(L(val)||L('Not tested'))+'</b><small>'+(date?L('Review')+' '+date.slice(5):'')+'</small></div>'
 const skill=(title,m)=>{
   const row=S.skills[k]?.[m]
   return result(title,row&&(labelsBySkill[m]||levels)[levels.indexOf(tr[row[1]])],row?.[2])
 }
 const last=t=>{
   const id=all.filter(id=>S.outcomes?.[id]?.[t]).sort((a,b)=>S.outcomes[b][t][0].localeCompare(S.outcomes[a][t][0]))[0]
   const row=S.outcomes?.[id]?.[t]
   return result(t=='pick'?'Multiple choice':'Fill in',row&&(!row[1]?'Incorrect':row[2]=='Familiar'?'Correct':'Correct but needs practice'),S.skills[id]?.['句式']?.[2])
 }
 return '<div class="skills">'+skill('Meaning','识义')+last('pick')+last('fill')+skill('Spelling','听写')+skill('Speaking','提取')+'</div><small>'+L('Multiple-choice and fill-in reviews use a different sentence when there is one. Meaning, spelling and speaking have separate review dates.')+'</small>'
}
function notebookModal(k,edit){
 const c=C[k], isPhrase=!isWord(k)
 dlg.dataset.k=k
 bookNext=bookOrder.includes(k)?bookOrder[bookOrder.indexOf(k)+1]||null:null
 const title=c.usageCard?c.ex[0]:c.w
 const example=isPhrase?'I can use this to give a colleague a quick heads-up.':'Assure someone that something is true. I can assure you that the tests passed.'
 const skill=c.usageCard?'句式':c.spoken?'口语表达':'识义'
 const controls=edit?'':skillPanel(k)+ratingBar(k,skill,false)+contextInfo(k)+detail(c)
 dlg.innerHTML='<div class="split"><small>'+(edit?(isPhrase?L('Sentence note'):L('Word note')):(isPhrase?L('Sentence notebook'):L('Word notebook')))+'</small>'+btn(L('Close'),'close','quiet')+'</div><h2 class="noteTitle">'+esc(title)+'</h2><label for="personalNote"><b>'+L('My note')+'</b> <small>'+L('Optional')+'</small></label><textarea id="personalNote" rows="3" maxlength="4000" placeholder="'+esc(example)+'">'+esc(P[k]?.note||'')+'</textarea><p class="small">'+L('Write down a usage you mix up or a sentence you want to say. Find it later under My notes in the Notebook.')+'</p><div class="row">'+btn(L('Save note'),'save','solid')+(edit?'':btn(isPhrase?L('Practice this expression'):L('Practice this word'),'one','border',k))+'</div>'+controls
 dlg.showModal();dlg.scrollTop=0
 if(edit)$('#personalNote').focus()
 else previewDates(dlg)
}
// A speaking answer is self-assessed. Replaying it never submits a rating.
function sentencePrompt(c,action='reveal',value=''){
 const cue=meaningCue(c)
 const example=c.ex?.[0]
 const label=example?L('Show word and example'):L('Show word')
 const hint=c.w.length>1?'<details class="letter-hint"><summary>'+L('Show first letter')+'</summary><b>'+esc(c.w[0])+'</b></details>':''
 return `<div class="prompt">
   <p class="sentence-task">${L('Which English word matches this meaning?')}</p>
   <h2>${cue?esc(cue):english(c)}</h2>
   <p class="aloud">${L('Say a full sentence out loud using that word.')}</p>
   <p class="self-check">${L('You don’t need to type. The app won’t record you. When you finish speaking, check your answer below.')}</p>
 </div>
 <div class="row">${btn(label+(action==='reveal'?' ↵':''),action,'solid',value)}${hint}</div>`
}
function sentenceAnswer(c,example=c.ex?.[0]){
 return `<div class="sentence-answer" aria-live="polite">
   <div class="row"><h2>${esc(c.w)}</h2>${say(c.w)}</div>
   <p class="answer-cue">${english(c)}</p>
   ${example?`<div class="spoken-example"><b>${L('One possible sentence')}</b>
     <p class="sentence">${esc(example)}${exampleSound(example)}</p></div>`:''}
 </div>`
}
function sentencePractice(c,label){
 const tools=previousButton()+(state.reveal&&!c.extra?favorite(key)+note(key):'')
 const answer=state.reveal
 if(answer)state.shown=otherSentence()||c.ex?.[0]
 const body=answer?sentenceAnswer(c,state.shown)+gradeControls(c)+
   '<details class="word-detail"><summary>'+L('More examples and notes')+'</summary>'+detail(c)+
   (P[key]?.note?'<p>'+esc(P[key].note)+'</p>':'')+'</details>':sentencePrompt(c)
 $('#exercise').innerHTML=`<div class="paper sentence-practice">
   <div class="split exercise-head"><div class="row"><span class="pill">${label}</span>
     <span class="small">${esc(topicLabel(c.t))}</span></div>
     <div class="row study-tools">${tools}</div></div>
   ${body}</div><div class="split hint"><span>${answer?L('Ratings save and advance automatically.'):''}</span>
   ${isFreePractice()?btn(L('New round'),'again','quiet'):btn(L('Notebook'),'nav','quiet','book')}</div>`
 voiceSettings.prepare(c)
 if(answer)previewDates($('#exercise'))
}
const repeatDialog=$('#repeatSpeak')
async function repeatSentence(index,answer=false){
 const words=P.course.tasks.o.filter(k=>C[k])
 const k=words[index], c=C[k]
 if(!c)return repeatDialog.close()
 // The answer shows a sentence the learner has not just seen. No rating is saved.
 let line
 if(answer){
  locked=true
  try{
   const shown=await send('repeat',{k})
   line=shown.line||undefined
   S.sentences={...S.sentences,[k]:shown.next}
  }finally{locked=false}
 }
 const next=index+1<words.length?btn(L('Next word'),'repeatNext','solid',index+1):btn(L('Finish'),'repeatClose','solid')
 repeatDialog.innerHTML=`<div class="sentence-practice">
   <div class="split"><strong id="repeatTitle">${L('Speak')}　${index+1}/${words.length}</strong>${btn(L('Close'),'repeatClose','quiet')}</div>
   <small>${L('Practicing again won’t change your ratings or review dates.')}</small>
   ${answer?sentenceAnswer(c,line)+next:sentencePrompt(c,'repeatAnswer',index)}
 </div>`
 if(!repeatDialog.open)repeatDialog.showModal()
 repeatDialog.scrollTop=0
 repeatDialog.querySelector('.solid').focus({preventScroll:true})
}
function speakTurn(c){
 const [definition,scenario,prompt,task,reply,usage]=c.sceneData||[c.usage,c.en[0],c.opener,c.en[0],c.ex[0],c.usage]
 const meaning=englishText(definition)||c.usage
 const setup=englishText(scenario)||c.en[0]
 const cue=englishText(task)||L('Answer the question using the expression from the example.')
 const tip=englishText(usage)||c.usage
 const phase=state.speaking||(S.skills[key]?.['口语表达']?'try':'learn')
 const learn=phase=='learn', check=phase=='check'
 voiceSettings.queue(learn?[c.opener,c.ex[0],prompt,reply]:[prompt,reply])
 const bubble=(who,text,own=false)=>'<section class="turn '+(own?'own':'')+'"><div class="split"><b>'+who+'</b>'+btn(ico('audio')+(own?L('Listen to the answer'):L('Listen to the question')),'say','listen',text)+'</div><p>'+esc(text)+'</p></section>'
 const counter=isFreePractice()?(drill.pos+1)+' / '+drill.keys.length:
   page==='us'?(spokenPos+1)+' / '+spokenList.length:L(stepNames[stage])
 let html='<div class="paper speaking phase-'+phase+'"><div class="split exercise-head"><div class="row"><span class="pill">'+counter+'</span><b>'+(learn?L('Listen to an example'):check?L('Compare your answer'):L('Your turn'))+'</b></div><div class="row study-tools">'+previousButton()+favorite(key)+(learn||check?note(key):'')+'</div></div>'
 if(learn){
   html+='<h2>'+esc(c.w)+'</h2><p class="spokenMeaning">'+esc(meaning)+'</p><p>'+esc(setup)+'</p>'+(!englishText(definition)?chineseHelp([definition,scenario].filter(Boolean).join(' ')):'')+bubble(L('Other speaker'),c.opener)+bubble(L('Example answer'),c.ex[0],true)+'<div class="row tight">'+btn(c.sceneData?L('Try a new situation →'):L('Try it yourself →'),'speakStep','solid','try')+'<small>'+L('Listen to the example, then repeat it.')+'</small></div>'
 }else{
   html+=bubble(L('Other speaker'),prompt)+'<p><b>'+L('Your task')+'</b>　'+esc(cue)+'</p>'+(!englishText(task)?chineseHelp(task):'')
   if(check){
     html+=(state.draft?'<p class="draft">'+L('Your answer')+'　'+esc(state.draft)+'</p>':'')+bubble(L('Example answer'),reply,true)+'<p class="spokenMeaning"><b>'+esc(c.w)+'</b><br>'+esc(tip)+'</p>'+(!englishText(usage)?chineseHelp(usage):'')+(P[key]?.note?'<p>'+esc(P[key].note)+'</p>':'')+ratingBar(key,'口语表达',true)+btn(L('Try again'),'speakStep','quiet','try')
   }else{
     html+='<p class="small">'+L('Answer aloud or type a draft. Compare it with the example when you are ready.')+'</p><textarea id="myReply" rows="2" maxlength="600" placeholder="'+L('Type your answer in English (optional)')+'">'+esc(state.draft||'')+'</textarea><div class="row tight">'+btn(L('Compare my answer'),'speakStep','solid','check')+btn(L('Show example'),'speakStep','border','check')+btn(L('Back to the first example'),'speakStep','quiet','learn')+'</div>'
   }
 }
 $('#exercise').innerHTML=html+'</div>'
 if(check)previewDates($('#exercise'))
}
function gradeControls(c){return ratingBar(key,exerciseSkill(),true)}
