// Execute the installed desktop planner against a private database snapshot.
// Only trusted app source is compiled. The learner's JSON stays in the context.
const fs = require('node:fs'), vm = require('node:vm')
const read = name => fs.readFileSync(process.argv[2] + '/' + name, 'utf8')
const d = JSON.parse(fs.readFileSync(0, 'utf8')).ok
function part(file, start, end) {
  const text = read(file), a = text.indexOf(start), b = text.indexOf(end,a)
  if (a < 0 || b < 0) throw Error('Unrecognized desktop planner')
  return text.slice(a,b)
}
const source = [
  part('index.html', 'const levels=', 'function english('),
  part('index.html', 'const answers=a=>', 'const linked=a=>').split('\n').filter(l=>/^const (answers|article)=/.test(l)).join('\n'),
  read('index.html').split('\n').find(l=>l.startsWith('const linked=a=>')),
  part('word-goal.js','function wordGoal()', 'function goalDescription()'),
  part('course.js','const stepNames=', 'let weekOffset='),
  `quickWords=new Set(d.quickWords);builtins=d.packs
  ;(async()=>{await startCourse()
    return {course:P.course,goal:wordGoal(),budget:wordBudget(wordGoal(),S),sections:dailyPlan(daily())}
  })()`
].join('\n')
vm.runInNewContext(source, {d,C:d.cards,K:Object.keys(d.cards).filter(k=>!d.cards[k].extra),
  S:d.stats,P:d.prefs,reading:d.reading.articles,personalReading:d.personalReading,
  save:async()=>{},L:x=>x,inChinese:()=>false,pages:{},tr:{}},
  {timeout:5000}).then(result => process.stdout.write(JSON.stringify(result)))
