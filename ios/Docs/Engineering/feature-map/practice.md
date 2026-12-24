# 每日题型与自由练习

## 从哪里进入

「练习」页顶部有五个入口，分别是「选择」「填空」「听写」「口语」和「阅读」。用户点「阅读」直接打开文章，返回时继续之前的题目。点「自由练习」可以打开书库或开始一轮练习。

界面标识 `practice-reading`、`practice-free`、`skill-reading`、`skill-listening`、`daily-input`、`daily-check`、`speak-letter`、`speak-again`、`repeat-done`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/PracticeTabs.swift` | `PracticeTabs` | PracticeLayout 根据页面可用宽高和系统字号调整布局。PracticeTabs 显示五个入口和当天进度。用户点「阅读」时，系统保留当前题型和草稿，打开文章。 |
| `App/Practice.swift` | `PracticeDay` | Practice 和 DailyQuestion 显示每日题目，PracticeDraft 保存临时输入。FreePractice 组织自选入口，Drill 和 Exercise 处理整组作答。 |

PracticeDay 按题型提供进度 → 用户在 DailyQuestion 作答 → Store.record 保存结果。整组练习共用 Store.round。Speaker 负责播放，录音由 VoiceNote 管理。

「阅读」、自由练习和词库菜单中的「今天」共用 Store.dayMaterial。系统优先打开 Mac 当天未做完的阅读，再选最近没有读完或听完的材料。旧档案没有位置时，系统也会查找已读但还没答完的题。用完所有材料后，用户可以从书库选取旧文章。正文的预计时长由 Material.readingDuration 计算，题目数量单独展示。

「阅读」下的 0/1 和 1/1 表示今天是否完成过一篇文章。系统按阅读页的规则判断完成状态，打开文章不会增加完成数。完成后再点「阅读」可开始下一篇，没有新文章时打开书库。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testPracticeChoiceLayout testPracticeReadingEntry testPracticeTabsAndDrafts testMinutesAreNotResetPerRound testStudentExam testStudentQuiz testStudyDayJourney testPlaybackControls testSelectInTranscript
```

在 iPhone SE（第三代）和 iPhone 17 上检查固定的第一道选择题。常规字号下五个入口应在同一行，四个选项应完整显示在底部导航上方，每个选项至少高 44 点。辅助功能字号或可用宽度不足 350 点时，入口分两行，长题目和选项可以滚动查看。

填入草稿后分别切到阅读和听写再返回，检查草稿、首字母提示、再次练习和书库入口。单元测试检查当天时长用完与跨日恢复。重复评分仍需对照学习记录。

## 容易出错的地方

切换题型或短暂打开 Ink 后要能找回草稿。口语自评后再次练习应保留第一次评分与复习日期。临时时长按当天累计，重新开一轮不能重置。

Speaker 优先使用试听中的声音，其次使用用户选定的声音。未选声音时直接按口音查找，避免在主线程用空标识符向系统请求声音。检查首句播放、跳句、暂停调速和查词返回时的位置。
