# 个人资料与设置

## 从哪里进入

用户从「词库」→「个人资料」编辑兴趣和学习目标，从「词库」→「设置」修改语言、口音和服务密钥。进度页也能打开目标设置。

界面标识 `profile-pages`、`profile-goal`、`profile-online`、`interest-input`、`profile-cancel`、`settings`、`profile`、`total-words`、`daily-words`、`progress-sync`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Settings.swift` | `Settings` | Settings 管理表单、保存和取消，StudyInterestGrid 展示话题。 |
| `App/ProfilePage.swift` | `ProfileSheet` | 用户从词库菜单打开个人资料，LearningProfile 展示资料和学习情况。 |
| `App/LearnerProfile.swift` | `LearnerProfile` | LearnerProfile 保存学习偏好，ProfileReport 汇总学习情况。 |

每日新词输入框使用 daily-words，复习上限使用 daily-reviews。新词目标为 1 到 20000，复习上限为 0 到 20000。截止日期仅影响新词目标。

用户修改表单中的计划副本 → 保存前核对打开时的修订号 → 保存有效计划。密钥通过 Harness.swift 的 Vault 读写。同步和图片偏好分别进入 SyncPanel 与 PhotoPreferences。

用户第一次打开全新档案时可以跳过目标、水平和兴趣。已有学习记录的用户直接使用原来的兴趣、目标和自评水平。词库菜单和设置页面共用一份资料。在设置里修改后返回上一级保存，直接从词库进入时点右上角保存。

「英语能力」按最近 28 天的作答汇总，词汇按每个词和题型的最后一次记录计算。口语和打字分别统计。修订过的转写、有争议的结果和当场重试不参与课程能力统计。跨天复测按上次练习的题型分组，每个词最多贡献一次结果。每次提交会在本机留下时间记录，系统仅保留最近 4096 次。相隔超过 5 分钟或跨日时分开估算学习时长。

「Ink 的观察」在同一能力有至少 3 次有效记录，且成功比例低于三分之二时给出练习建议。用户可以纠正、删除、恢复建议，原始记录保持不变。收藏相同话题的材料达到 3 份后，用户可以决定是否加入兴趣。阈值是应用的推荐规则，不能推算考试成绩。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testProfilePersistenceAndPrivacy testProfileProposalAndUndo testProfileEvidenceAndCorrections testProfileRequestScope testProfileHabitAndTopics testProfileJourney testProfileWelcome testProfileAdviceJourney
python3 -B Tools/verify.py testProfileAndPhotos testWordsMenuAndCancel testImportAfterPlanEdit
```

修改兴趣后检查首页选词，核对取消设置和导入后原表单的处理。测试使用样例进度。新建档案时核对三个问题和「跳过」按钮。使用带复习记录的档案检查纠正建议、保存后重新进入、删除建议和开始复练。

| 画像内容 | 计算依据 | 使用范围 |
|---|---|---|
| 词汇回忆 | 每个词每种题型取最近结果，答题对错优先，没有判题时使用自评 | 听写单独计入听力，口语自评不作为独立口述的证据 |
| 阅读与听力 | 书库里有日期的测验结果、课程理解题、听写 | 无法推断用户是否全程关闭字幕 |
| 口语与书面表达 | 个人课程和情景练习按输入方式分别统计 | 课程需要无提示答对才算独立成功，语音转写不用于给发音评分 |
| 语法与新场景应用 | 有明确判断的语法反馈、符合指定作答方式的课程复测 | 两个相邻的 28 天各有至少 3 次有效记录时，页面并排显示两期结果 |
| 跨天复测 | 最近 28 天每个词取最近一组符合条件的跨天记录，按前一次练习的题型比较 | 当天重复提交不能提高复测结果，按次数展示，不推断哪种方法导致提升 |
| 学习时间 | 用户在个人资料中选择常规分钟数和日期，也可以在今天页临时修改 | 未选择日期时每天使用，临时设置优先，恢复常规计划后读取个人资料 |

## 容易出错的地方

表单打开期间若导入了新进度，旧表单不能覆盖新计划。个人密钥只在设备上配置，不能写进示例、日志或截图。

补充资料、纠正说明和本机时间记录不随学习进度传给 Mac 或云盘。用户可以授权在线 Ink 使用补充资料，文章提问和网页搜索保持独立。普通对话提出的资料修改必须经过预览和确认，过期草稿无法应用。
