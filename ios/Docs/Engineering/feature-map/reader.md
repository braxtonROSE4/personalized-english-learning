# 阅读、听力与逐句听写

## 从哪里进入

用户点「练习」→「阅读」可直接打开文章，也可以从「词库」→「今天」、书库或自由练习进入材料。阅读页会回到上次浏览的段落，听力页会显示上次播放的句子。点击播放才会继续朗读。播放文章时底部显示播放控件，Ask 入口移至右上角。用户可以查词、打开 Ask、逐句听写、手动标记已读或已听，也可以直接跳到下一道未答题。

界面标识 `reader-status`、`reader-audio-ask`、`reader-mark`、`reader-quiz`、`reader-exit`、`play`、`speed`、`position`、`stop`、`dictation-input`、`dictation-check`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Reader.swift` | `ReaderControls` | Reader 根据页面上方的段落或当前播放的句子保存位置，ReaderControls 调整播放，SentenceDictation 检查听写，Questions 展示选项、反馈和成绩。 |
| `App/ReadingProgress.swift` | `ReadingBookmark` | Store 按材料保存本机位置，选择最近未完成的材料，校验并记录手动标记和作答，向书库及「今天」提供统一进度。 |

Reader 按段落拆句 → Speaker 播放 → Reader 记录句子编号和所在段落。书库、阅读和听力共用每分钟 150 词的时间估算。系统仅在本机偏好设置里保存材料编号、正文摘要值、位置和手动标记日期。每种材料用最近打开的 64 条记录查找下一个未完成的材料。正文变更后旧位置失效。

阅读页首次加载时，段落列表和滚动目标必须使用同一编号，否则列表尚未绘制的段落可能无法定位。恢复操作只滚动一次。恢复时尚未加载的封面在用户回到顶部时展示，避免图片改变正文的显示位置。没有封面的文章不预留图片高度。

用户手动标记 → Store.markReading 写入原档案的 completed。用户选择答案 → Store.answerReading 校验当前材料、题号和选项 → Store.edit 保存答案、答题日期和当天作答次数。两条路径相互独立。有题时，用户提交全部答案即完成，正确题数单独展示。没有题时，用户手动标记即完成。历史手动标记缺少日期时，系统不会把它计入今天。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testReadingResumeAndIsolation testReadingCompletionRules testReaderParagraphReturn testReaderQuizJourney testListeningResumeJourney testPlaybackControls testSelectInTranscript
```

单元测试核对档案重开、材料替换、日期变化、重复提交和越界选项。界面测试核对滚动后返回、标记已读后补做理解题、答错后完成、打开 Ask、切到后台和主动停止播放。检查截图里的段落、播放位置、书库状态和正确题数。用小屏、深色和大字号复查滚动恢复时，还要确认标题已经滚出视口，不能只看保存的段落编号。

## 容易出错的地方

- 用户离开、打开 Ask、查词或切到后台时停止播放，保留句子位置。只有主动按「停止」才回到第一句。调速后暂停状态应保持不变。
- 调试参数 `-silent-study-test` 会让 Speaker 在设置播放状态之前返回。testPlaybackControls 和 testSelectInTranscript 通过 `freshApp(silent: false)` 启动，检查真实的播放控件状态。testListeningResumeJourney 使用静音参数，只检查选句和恢复位置。模拟器界面测试无法确认真机音质。
- 手动标记不可增加答题次数。用户返回材料时，已提交的题目必须保留原答案，再答题应定位到下一道题。
