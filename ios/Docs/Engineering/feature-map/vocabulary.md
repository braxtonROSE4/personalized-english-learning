# 词汇与每日复习

## 从哪里进入

用户打开应用后直接看到词卡。点「词库」→「今天」可查看待复习的词、当天新词、阅读测验和听力，已有个人课程时也能进入当日课程或处理到期复测。用户也可以点「练习」→「阅读」继续上次的文章。用户可以从顶部的「词库」切换词表、开启「先听发音」，有到期词时可以直接复习。要集中练习新词，点「练习」→「自由练习」→「学习新词」。

界面标识 `study-day`、`day-review`、`day-words`、`day-course`、`day-library`、`day-complete`、`word-menu`、`home-meaning`、`listen-first`、`menu-due`、`meaning-swipe-hint`、`hide-meaning`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Dashboard.swift` | `TodayFeature` | Home 显示菜单，TodayFeature 取当天词卡、切换词义并接收自评。Activity 和 Heatmap 也在这里，进度页会复用。 |
| `App/StudyDay.swift` | `StudyDayView` | Home 从词库菜单打开当天计划。Store.studyDay 读取当天进度，StudyDayView 展示安排并处理用户选择，Store.dayMaterial 为当天计划和自由练习选择材料。 |

Store.todayCards 选词 → TodayFeature 展示当前词 → 用户自评 → Store.record 写入作答和复习日期。词卡外观和朗读在 Practice.swift，配比和限额在 Learner.swift。

常规计划分别计算每日新词和复习的剩余数量，首页交替出现两类词卡。已到上限的复习顺延，用户可继续学新词。用户也可以直接进入阅读或主动选择一组新词。常规计划每天最多要求完成一篇阅读，听力可选。用户临时指定分钟数后，系统仅按词汇和课程估算任务量，阅读和听力留作自选。Mac 已分配的未完成阅读仍会显示在当天任务里。

用户答完一篇文章的全部题目后，系统记录当天已完成一篇。没有测验的文章按手动标记日期判断。继续读第二篇时，当天计划显示第二篇的位置，第一篇的完成记录保留。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testWordRatingAfterInterruptedReveal testWordQueueAfterRatingAndDayChange testRateAfterScrollAndAsk testStableWordReveal testVocabularyActionsAboveTabs
python3 -B Tools/verify.py testIndependentDailyGoals testFullReviewDayLeavesNewWords testCombinedDailyBudget testLookupsAndReviewsShareOneLimit testThreeDayProjection
python3 -B Tools/verify.py testWordEvidence testSchedulerMatchesDesktop testMeaningGestures testMeaningControlsStayIndependent
python3 -B Tools/verify.py testVocabularyHeaderLayout testStudyDayJourney testStudyDayBacklog testWordsMenuAndCancel testChineseWordsMenu
python3 -B Tools/verify.py testStudentBreak testStudentLibrary testStudentEvening testStudentCommute testStudentQuiz testStudentExam
python3 -B Tools/verify.py testWorkerLunch testWorkerMeeting testWorkerNotebook testWorkerCall testWorkerOvertime testWorkerTravel
```

在有积压复习的测试档案里打开释义，上滑后从复习提醒进入 Ask，返回后依次选择三个不同的评分。每次评分后剩余数量必须恰好减少一个，否则可能遗漏或重复记录。检查动画时观察切换前后的连续画面，检查顶部、底部位置和单词是否短暂消失。打开「减少动态效果」后检查词卡是否只淡入淡出。

用固定的三个词依次翻面、评分并进入下一个词。检查滑动只提示操作、点空白显示释义，收藏与播放不触发翻面。调度测试另行比对复习日期。

中英文菜单测试检查「专注计时」和「开始整组练习」不再显示，并检查有到期词时仍可进入复习。当天计划测试检查词卡上方不再显示当天计划和阅读按钮，再分别检查英文阅读与中文积压复习，并保留首页、计划、调整时长和答题后的截图。十二条单元测试用临时档案模拟分次学习、来电中断后读取位置、跨日复习、先读后测和时间变化。测试没有接入真实电话、课程服务或个人设备。

## 容易出错的地方

用户展开释义后，系统只在最初 230 毫秒内拦截重复点击，避免把双击当成评分。评分需要匹配当前词卡和队首，不能依赖动画结束通知，否则动画被打断后用户可能无法继续。系统成功保存后才切换单词，评分失败时保留当前释义。

查看释义、点词和切换词库都不能代替答题。调整选词时要分别检查新词、到期复习和 Mac 已完成的任务，避免同一个词被重复计数。
