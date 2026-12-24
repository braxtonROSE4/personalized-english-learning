# 查词、词义与例句

## 从哪里进入

用户在「笔记本」打开词典，或在词卡和听读材料中点词、长按选择短语。词卡翻面后可进入完整释义。

词典搜索框为空时，「今日词汇」按作答记录从后往前显示今天练过的词条，包括从 Mac 同步的复习和手机自建词条。同一词条忽略大小写和多余空格，只保留最近一次。默认显示 5 个，点「查看全部」可搜索整份词单。没有作答时，词典用「待练词汇」显示接下来的词卡。

界面标识 `daily-examples`、`word-examples`、`dictionary-words-heading`、`dictionary-today-all`、`notebook-dictionary`、`lookup`、`full-entry`、`entry-translations`、`lookup-sentence`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/StudyText.swift` | `SelectableStudyLine` | StudyText 把点击与文本选择交给 UIKit，保留所选词和上下文。 |
| `App/WordDetail.swift` | `WordDeepDive` | WordNotes 组织义项，EntryTranslator 与 EntryPreparation 准备翻译，WordDeepDive 切换义项和例句。 |
| `App/VocabularyTools.swift` | `ExampleEditor` | DailyExamples 从本机选择当日例句，ExamplePool 按词义和话题复用模型结果、合并并发请求，Tutor.examples 补齐缺少的例句，WordVariation 校验返回值，Store.queueRelated 处理相关表达。 |
| `App/ExampleLibrary.swift` | `ExampleLibrary` | 向共用例句库请求例句和词义讲解。取例句时只发送单词、例句话题和等级，返回的句子和相关表达转成 WordVariation。取讲解时发送单词、词卡释义、正在读的句子和词卡的前两条例句，返回的用法说明、易错点、例句和易混表达转成 SenseLesson。 |

选词 → Library.swift 中的 DictionaryView 或 Reader.swift 中的 Lookup → 查看释义并决定是否保存。ExampleEditor 补例句时，设置里填了 ExampleLibrary 凭证就先向共用例句库取，取不到再用本机的 DeepSeek 密钥生成。共用例句库的服务端代码、表结构和提前生成脚本在 Tools/ExampleLibrary。Tools/word_details.py 将离线词义写入 Generated/word_details.sqlite，Store.prepareTranslations 管理翻译准备。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testDailyExampleSelection testExamplePoolReusesValidatedBatches testDailyExamplesOffline testExampleIntake testMeaningControlsStayIndependent
python3 -B Tools/verify.py testLibraryReplyBecomesReviewedVariation testLibraryReplyShortOfSentencesIsNotUsed testLibraryRequestSendsMeaningOnlyWhenAsked testLibraryTransportFailureIsReported testLibraryStudyNoteBecomesLesson testLibrarySharesOnlyCardSentences testLibraryTranslationsAndDeliveredToken testLibrarySharesOnlyPublicPageUnits
python3 -B Tools/verify.py testDictionaryTodayMacReviews testDictionaryTodayList testPairedMacProgress testDictionaryReading testWordDetailIndex testAddingRelatedDoesNotReplaceCurrentWord testEntryTranslationsFollowExactSentences
```

检查 Mac 复习、自建词条、同词重复作答、当天额度用完和跨天后的词单。用临时档案练习 6 个词，再从完整词单打开第一个词，清空搜索后核对词单。打开中文词典，搜索 session 并检查结果。单元测试核对离线索引、逐句翻译的对应关系和添加相关表达后当前词是否保留。此命令不验证在线生成质量。

## 容易出错的地方

DictionaryToday 从 Store.dictionaryWordsToday 读取当天词条。词典在前台显示空搜索页时，每 10 秒检查 Mac 发来的更新。它不改变首页词卡、首次学习日或复习日期。

每日例句优先保留原句，其他例句按本机日期轮换。跨天、重新打开应用或同步进度不会清空本机例句。仅打开内置词的例句页且本机不足 3 句时才自动补充，私人词条需主动点生成。例句缓存在应用支持目录，独立于学习存档。

共用例句库返回的句子已经在服务端按话题检查过，WordVariation.reviewed 为 true 时本机不再要求句子里出现 F1 字样，相关表达可以为空。本机仍然检查原词是否原样出现、长度和是否与已有例句重复。共用例句库不可用或句子不够时，按原来的路径用 DeepSeek 生成。自动补例句只发送单词、已保存的例句话题和等级，不发送词卡释义。

词条页点「让 Ask 补充例句和辨析」时，填了 ExampleLibrary 凭证就先向共用例句库取讲解，取不到再用本机的 DeepSeek 密钥生成。只有学习者正在读的句子为空，或者它就是内置词卡上印的例句时，这次请求才标记为可共用（ExampleLibrary.shareable），服务端只为这类请求保存译文。凭证不是 64 位十六进制时按没填凭证处理。

词条页的释义和例句翻译（EntryTranslator.fill）也先向共用例句库取，取不到的再用本机的 DeepSeek 密钥翻译。WordNotes.shareable 决定哪些翻译可以共用：词典释义、词典和课程例句、内置词卡上印的例句可以，学习者正在读的句子和自己词卡上的句子只翻译不保存；自己词卡上，借用了词卡话题和释义当上下文的词典例句也不保存。

凭证可以由配对的 Mac 用 Tools/ExampleLibrary/send_token.py 放进应用的 Application Support 目录（文件名 ExampleLibrary.token），应用启动时 ExampleLibrary.adopt 把它移进钥匙串并删除文件，不用在手机上手动粘贴。学习者自己导入或改过的词卡带 `custom` 标记，服务端按词卡自带的释义为这台设备生成例句和讲解，不存库，也不套用共用库里同一个单词的词义。学习者在别处读到的句子只用于当次判断词义和翻译，服务端不保存。

词义和译文要对应原句，不能仅按词头复用。换例句、收藏和加入待练需要分开处理，避免覆盖原文或误记成绩。
