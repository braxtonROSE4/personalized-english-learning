# 学习 Agent 与每日计划

## 从哪里进入

用户在「Ask」要求调整词汇比例、临时缩短学习时间、补充词表或修改长期目标。用户可以点「词库」→「今天」，直接选择 5、10、15、30 或 60 分钟，也能点「恢复常规计划」。这两个操作都可以在离线时使用。

界面标识 `day-budget`、`day-restore`、`day-deferred`、`adjust-plan`、`undo`、`review`、`apply`、`word-more`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/AgentUI.swift` | `StudyDesk` | 展示学习建议、词表进度、话题听读和情景练习入口。 |
| `App/StudyTools.swift` | `StudyTools` | read 和 fetch 读取授权内容，stage 校验操作并形成待处理数据，run 组织工具调用。 |
| `App/Learner.swift` | `LearningState` | 计算配比、临时时间和选词，stageResult 处理修改，refreshTopic 与 restock 更新话题和词表。 |

AgentSession.send → StudyTools.run → Store.stageResult。可直接生效的修改返回撤销入口，需要确认的修改进入 PreviewChanges，再由 Store.apply 保存。

用户手动调整当天时长时，Store.setStudyMinutes 同步修改 LearningState 与已有课程的当天预算。Store.wordLimit 先给课程和复测预留时间，剩下的时间优先分给新词，再计算能复习多少个词。没有指定时长时，系统分别计算每日新词和复习上限，复习量不影响新词数。当天已经学过的词依旧计入用量。恢复常规计划或跨日后，长期目标、原有课表与已完成作答保留。分钟数只用于估算，系统不会在指定时间强制退出。

首页多次读取同一份复习顺序时，Learner.swift 中的 WordQueueCache 保留已学数、当天学习记录、待复习列表和首页词卡。Store 更换学习档案、跨日或重建索引后清空缓存，首次学习的索引更新后重新计算。切换当前保留词时，系统单独更新首页队列。缓存只在内存中使用，避免写入学习档案。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testAgentJourney testPartialBlendAndRestoration testMixedApprovalAndConflict testScopedAccessAndInjection
python3 -B Tools/verify.py testWorkerMeeting testWorkerLunch testWorkerTravel testStudentCommute testStudyDayBacklog
```

使用固定回复把新词改为七成赛车、三成雅思，再撤销并确认长期目标。单元测试覆盖权限范围、到期恢复与修改冲突。

## 容易出错的地方

调整当前词表和修改长期目标的确认方式不同。跨日、已有新学习记录或修订号不一致时检查旧操作能否安全应用。工具不能自行改分。
