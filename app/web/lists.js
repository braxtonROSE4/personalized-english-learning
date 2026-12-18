'use strict'
icons.lists='M2 7l10-5 10 5-10 5zM2 12l10 5 10-5M2 17l10 5 10-5'
let vocabularyLists=[], activeListId='',listSession=null
const currentList=()=>vocabularyLists.find(list=>list.id===activeListId)
const studyingList=()=>page==='vocab'&&!!currentList()&&!!listSession
function setVocabularyLists(lists){
 vocabularyLists=lists||[]
 if(!currentList())activeListId=''
 listSession=null
}
async function checkListChanges(){
 const [count,last]=await send('listRevision')
 if(count!==vocabularyLists.length||last!==Number(vocabularyLists.at(-1)?.id||0)){
   if(running)await timeSave()
   await load()
 }
}
function listCard(k){
 if(!studyingList())return null
 const entry=listSession.items[listSession.pos]
 if(entry?.key!==k)return null
 return {w:entry.word,en:[entry.meaning],ex:[entry.example],t:'Vocabulary Lists',z:'',src:'Vocabulary Lists',listTerm:true}
}
function selectVocabularyList(id){
 activeListId=id
 listSession=null
 listQuery=''
 listOffset=0
 reset()
}
let listQuery='',listOffset=0
function listToolbar(){
 const choose=btn(ico('lists')+L(packNames[P.builtin||'original'])+ico('down'),'choosePack','pack-picker','',L('Choose built-in vocabulary'))
 if(!vocabularyLists.length)return '<div class="list-toolbar">'+choose+'</div>'
 const options=vocabularyLists.map(l=>'<option value="'+l.id+'" '+(l.id===activeListId?'selected':'')+'>'+esc(l.name)+'</option>').join('')
 return '<div class="list-toolbar"><label for="listPicker">'+L('List')+'</label><select id="listPicker"><option value="">'+L('Daily vocabulary')+'</option>'+options+'</select>'+
   (listSession?btn(L('Back to list'),'vl-back','border'):choose)+'</div>'
}
const listReview=entry=>S.skills[entry.key]?.['识义']
function listQueue(list){
 const due=[],fresh=[]
 for(const entry of list.words){
   const review=listReview(entry)
   if(!review)fresh.push(entry)
   else if(review[2]<=S.date)due.push(entry)
 }
 return {due,fresh}
}
function renderVocabulary(){
 const list=currentList()
 if(!list)return lesson(listToolbar())
 const header=listToolbar()
 if(listSession){
   const {items,pos}=listSession
   if(pos>=items.length){
     listSession=null
     renderVocabulary()
     toast(L('Round complete. Your review dates are up to date.'))
     return
   }
   key=items[pos].key
   mode=listSession.dictation?'听写':'识义';kind='正式'
   $('#body').innerHTML=header+'<div class="list-round"><small>'+num(pos+1)+' / '+num(items.length)+'</small>'+track(pos,items.length)+'</div><div id="exercise"></div>'
   task()
   return
 }
 const {due,fresh}=listQueue(list)
 voiceSettings.queue((due.length?due:fresh.length?fresh:list.words).slice(0,10).map(e=>e.word))
 const n=list.words.length
 const totals=inChinese()?['已学 '+num(n-fresh.length),'待复习 '+num(due.length),'新词 '+num(fresh.length)]:
   [num(n-fresh.length)+' studied',num(due.length)+' due',num(fresh.length)+' new']
 const action=due.length?L('Start review'):fresh.length?L('Study new words'):L('Practice again')
 $('#body').innerHTML=header+'<section class="list-summary"><div class="split"><h2>'+esc(list.name)+'</h2>'+
   btn(L('Delete list'),'vl-delete','quiet',list.id)+'</div><div class="split"><div><b>'+num(n)+'</b> '+((inChinese()?'个词条':n===1?'entry':'entries'))+
   '<small class="list-totals">'+meta(...totals)+'</small></div>'+
   '<div class="row list-start">'+btn(L('Dictation'),'vl-spell','border')+btn(action,'vl-study','solid')+'</div></div>'+track(n-fresh.length,n)+
   '<small>'+L('Ratings and review dates are shared across lists.')+'</small></section>'+
   '<div class="list-search"><input id="listSearch" type="search" aria-label="'+L('Search this list')+'" placeholder="'+L('Search this list')+'" value="'+esc(listQuery)+'">'+
   '<small id="listMatches"></small></div><div id="listWords"></div>'
 $('#listSearch').oninput=e=>{listQuery=e.target.value;listOffset=0;renderListRows()}
 renderListRows()
}
function renderListRows(){
 const q=listQuery.toLowerCase().trim(), words=currentList().words
 const matches=words.filter(entry=>!q||[entry.word,entry.meaning,entry.example].join(' ').toLowerCase().includes(q))
 if(listOffset>=matches.length)listOffset=0
 const end=Math.min(matches.length,listOffset+20)
 $('#listMatches').textContent=matches.length?(inChinese()?(listOffset+1)+' 至 '+end+'，共 '+num(matches.length)+' 条':(listOffset+1)+' to '+end+' of '+num(matches.length)):L('No matches')
 const rows=matches.slice(listOffset,end).map(entry=>{
   const r=listReview(entry)
   const status=r?(r[2]<=S.date?L('Due today'):L('Review')+' '+shortDate(r[2])):L('New')
   const rating=statusOf(entry.key)
   return '<div class="list-word"><div><h3>'+esc(entry.word)+say(entry.word)+'</h3><p>'+esc(entry.meaning)+'</p><small>'+esc(entry.example)+exampleSound(entry.example)+'</small></div>'+
     '<div class="list-status"><b>'+esc(L(rating)||L('Unrated'))+'</b><small>'+status+'</small></div>'+
     btn(L('Practice'),'vl-one','border',entry.key)+'</div>'
 }).join('')
 $('#listWords').innerHTML=rows?rows+'<div class="split">'+(listOffset?btn(L('Previous'),'vl-page','quiet','-20'):'<span></span>')+
   (end<matches.length?btn(L('Next'),'vl-page','quiet','20'):'')+'</div>':'<p>'+L('Try another word or phrase.')+'</p>'
}
const listDialog=document.createElement('dialog')
listDialog.id='listDialog'
listDialog.setAttribute('aria-labelledby','listDialogTitle')
document.body.append(listDialog)
function openListDialog(list){
 listDialog.innerHTML='<h2 id="listDialogTitle">'+(inChinese()?'删除词库“':'Delete “')+esc(list.name)+(inChinese()?'”？':'”?')+'</h2>'+
   '<p>'+L('Your other lists, notes, ratings and review dates will stay intact.')+'</p>'+
   '<p role="alert"></p><div class="row">'+btn(L('Cancel'),'vl-cancel','border')+
   btn(L('Delete list'),'vl-confirm','list-remove',list.id)+'</div>'
 listDialog.showModal()
}
async function listAction(a,v){
 if(a==='vl-cancel')return listDialog.close()
 if(a==='vl-delete'&&currentList()?.id===v)return openListDialog(currentList())
 if(a==='vl-back'){listSession=null;reset();return}
 if(a==='vl-page'){listOffset+=Number(v);renderListRows();$('#listSearch').scrollIntoView({block:'center'});return}
 if(a==='vl-study'||a==='vl-one'||a==='vl-spell'){
   const list=currentList(),{due,fresh}=listQueue(list)
   const items=a==='vl-spell'?list.words:a==='vl-one'?list.words.filter(w=>w.key===v):due.length?due:fresh.length?fresh:list.words
   if(items.length){listSession={items,pos:0,dictation:a==='vl-spell'};reset()}
   return
 }
 if(!listDialog.open||a!=='vl-confirm'||currentList()?.id!==v)return
 locked=true
 try{
   await send('deleteList',{id:v})
   listDialog.close()
   activeListId='';listQuery='';listOffset=0
   if(running)await timeSave()
   await load()
   toast(L('List deleted. Learning history kept.'))
 }catch(err){
   if(listDialog.open)listDialog.querySelector('[role=alert]').textContent=err.message
   else error(err)
 }finally{locked=false}
}
