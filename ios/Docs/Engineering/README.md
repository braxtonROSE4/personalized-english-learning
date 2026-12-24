# 英语练习 iOS 开发地图

**先按用户要完成的操作找功能，再沿着地图中的调用顺序找到负责保存结果的代码。** 每份地图都列出用户入口、Swift 类型或方法、界面标识、验证命令和容易出错的地方。表格里的源文件都在 `App/`，一个文件只登记一次。多个功能共用的代码在下方单独说明。

## 按功能找代码

| 功能地图 | 用户操作或系统行为 | 主要源文件 |
|---|---|---|
| [词汇与每日复习](feature-map/vocabulary.md) | 查看今日安排、调整当天时长、继续阅读、切换词库、查看词义、评分 | `Dashboard.swift`、`StudyDay.swift` |
| [每日题型与自由练习](feature-map/practice.md) | 切换题型、继续阅读、保留草稿、再练一次、整组作答 | `Practice.swift`、`PracticeTabs.swift` |
| [Live Chat 与录音](feature-map/live.md) | 暂停和恢复对话、录音、转写 | `LivePractice.swift`、`VoiceNote.swift` |
| [笔记本与摘录](feature-map/notebook.md) | 收藏、保存原句、搜索、复练 | `Notebook.swift` |
| [查词、词义与例句](feature-map/dictionary.md) | 选择短语、查词、换例句、逐句翻译 | `StudyText.swift`、`WordDetail.swift`、`VocabularyTools.swift`、`ExampleLibrary.swift` |
| [书库与材料导入](feature-map/library.md) | 筛选书目、编辑材料、导入词表 | `Library.swift`、`Import.swift` |
| [阅读、听力与逐句听写](feature-map/reader.md) | 恢复阅读位置、朗读、调速、逐句听写、继续答题 | `Reader.swift`、`ReadingProgress.swift` |
| [学习进度、历史与专注计时](feature-map/progress.md) | 活动天数、历史记录、计时逻辑 | `ProgressPage.swift`、`Focus.swift` |
| [个人资料与设置](feature-map/settings.md) | 学习画像、作答依据、纠正建议、语言、口音、密钥 | `Settings.swift`、`ProfilePage.swift`、`LearnerProfile.swift` |
| [Ask 对话、历史与授权](feature-map/ink.md) | 文章提问、草稿、再次引用、历史、单次授权 | `Assistant.swift`、`Harness.swift`、`PassageAsk.swift` |
| [学习 Agent 与每日计划](feature-map/planning.md) | 调用学习工具、调整学习配比、确认与撤销 | `AgentUI.swift`、`StudyTools.swift`、`Learner.swift` |
| [个人课程与延迟复测](feature-map/course.md) | 制定课表、准备课程、追问、复测 | `Course.swift`、`CourseUI.swift`、`LessonUI.swift`、`PersonalAgent.swift`、`CourseFixtures.swift` |
| [进度导入、iCloud 与 Mac 同步](feature-map/sync.md) | 导入进度、处理版本冲突、配对 Mac | `StudySync.swift` |
| [课程照片与单词配图](feature-map/photos.md) | 搜图授权、图片来源、按词隐藏 | `PhotoBrief.swift`、`PhotoSearch.swift`、`PhotoAgent.swift`、`WordPhotos.swift` |
| [原声例句、场景与本地素材](feature-map/scenes.md) | 选择来源、核对字幕时间、读取离线素材 | `SceneUI.swift`、`Scenes.swift`、`Spoken.swift`、`InkCache.swift`、`CardLookahead.swift` |
| [启动与页面导航](feature-map/navigation.md) | 启动、四个入口、跨日、共享样式 | `Main.swift`、`Editorial.swift` |
| [本地学习记录与离线资源](feature-map/archive.md) | 档案读写、学习计分、内置资源 | `Models.swift`、`Store.swift` |

## 一次修改可能影响哪些页面

| 用户发现的问题 | 先检查什么 | 还要验证什么 |
|---|---|---|
| 新词数量不对 | 先看 Learner 的选词和当日预算，再看 Store 的新词、到期词和首次学习索引 | 查看 Mac 当日任务、整组练习和进度页是否使用同一份作答记录 |
| 查词后原句丢失 | 先看 SelectableStudyLine 传出的选择范围，再看 Lookup 和 ClipEditor | 分别从词卡和听读原文保存，在笔记本打开并复练 |
| 口语练习计分异常 | 先区分每日口语自评、Live Chat 表现和个人课程复测 | 检查重练、纯打字和编辑过的转写，分别查看 Attempt、LiveSession 和 Evidence |
| 修改计划后旧内容又出现 | 从 StudyTools.stage 跟到 Store.stageResult、apply、undo 和 save | 检查设置页的修订号、跨日、进度导入和云盘恢复 |
| 关闭 Ask 后返回了错误页面 | 从 Root 和 Store.openPageAgent 检查页面上下文与显示状态 | 从四个底部入口、进度、书库和练习中分别返回，检查草稿和授权 |
| 单词没有图或原句不匹配 | 先核对权限、素材来源和词义，再检查 WordPhotoPlanner、InkShelf、WordFace | 区分离线词卡、联网配图、课程照片和已隐藏图片，避免把某一类授权套用到其他来源 |

## 开发与验证

[开发规范](coding-standard.md) 说明了修改范围、数据保护和交付要求。[大文件拆分顺序](tech-debt.md) 记录现有职责和验证重点。所有命令从 `ios` 目录运行。

```sh
python3 -B Tools/check_features.py
python3 -B Tools/verify.py testGlobalAgent
```

第一条命令只读检查地图和工程。第二条命令在一台临时 iPhone 17 模拟器里检查四个入口，保留构建日志、截图附件和测试结果。每份地图给出了更小范围的专项检查。可以在同一次调用中传入多条地图里的测试名，脚本会去重。

| 工作内容 | 代码与数据 | 使用条件 |
|---|---|---|
| 构建离线课程 | `Tools/prepare.py`、`Tools/word_details.py`、`Tools/listening.json`、`Tools/extra_examples.tsv` | 缺少离线资源时执行 `python3 -B Tools/prepare.py`。脚本会写入 Generated，运行前确认没有其他构建在读取它 |
| 应用工程与外观 | `project.yml`、`Assets.xcassets`、`Editorial/`、`Tools/Icon.swift` | 新增或移动源文件时运行 `xcodegen generate`，由 XcodeGen 更新工程 |
| 单元与界面测试 | `Tests/CardAccessTests.swift`、`Tests/ExampleLibraryTests.swift`、`Tests/PracticeTests.swift`、`UITests/PracticeUI.swift`、`UITests/CardLookaheadUI.swift`、`Tools/ui_review.py` | 地图用 verify.py 单独创建模拟器。已有界面验收工具使用名为 iPhone 17 的模拟器，运行前检查该设备是否空闲 |
| 一天内分次学习 | `Tests/StudyDayTests.swift`、`Tests/ReadingProgressTests.swift`、`Tests/PassageAskTests.swift`、`UITests/StudyDayUI.swift`、`UITests/ReadingJourneyUI.swift`、`UITests/PassageAskUI.swift` | 先核对当天调整和跨日恢复，再检查阅读、听力、答题与文章提问。测试使用临时学习档案和模拟回复。 |
| Mac 进度迁移 | `Tools/export_study.py`、`Tools/test_migration.py` | 测试迁移用 `python3 -B Tools/test_migration.py`，导出工具会读取桌面端个人记录 |
| Mac 配对 | `Tools/PairedSync/` | plan.cjs 计算计划，sync.py 交换数据，test_roundtrip.py 使用模拟连接。install.py 会改动本机后台任务，检查地图无需运行它 |
| 共用例句库 | `Tools/ExampleLibrary/` | 服务端代码、表结构、词义整理和提前生成脚本。部署和批量生成会使用 Cloudflare 账号和 DeepSeek 额度，检查地图无需运行 |
| 场景素材 | `Tools/InkCorpus/` | 此目录有独立的采集、制作、审核与测试工具。常规页面验证不需要联网采集或导入个人素材 |

## 地图如何更新

新增功能时，按现有地图的四个小标题写一份文件，并在上表登记。每条源文件记录写清相对路径、一个仍在源码中声明的符号和职责。共用文件由主要功能登记，其他功能在正文说明调用关系。界面标识使用静态的 accessibilityIdentifier，验证命令只选无需真实账号和私人数据的测试。更新后运行结构检查和受影响的流程，核对断言与截图后再记录验证结论。
