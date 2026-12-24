# 书库与材料导入

## 从哪里进入

用户在「笔记本」打开「书库」，或从「练习」→「自由练习」进入。用户可以按类型和话题筛选、搜索、编辑或导入材料。

界面标识 `open-library`、`shelf-type`、`shelf-topic`、`shelf-search`、`shelf-reading-status`、`add`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Library.swift` | `Shelf` | Shelf 和 ShelfEntry 展示书目，MaterialView 按材料类型分流，Editor 编辑，DictionaryView 负责查词，DictionaryToday 显示当天练过的词条。 |
| `App/Import.swift` | `LessonFile` | FileLessonView 读取材料，LessonFile 解析词表、文章或听力，Store.importLessons 校验修订号后保存。 |

ShelfEntry 向 Store.readingStatus 取得段落或句子、手动标记和答题进度。综合书库按 Store.finishedReading 把已完成的材料排在最后。用户只标记已读但还有题目没有作答时，材料仍留在未完成的书目中。用户筛选类型或词表时保留原顺序。

文件进入 LessonFile → 解析并逐条校验 → importLessons 复核修订号和词库名 → 复用同词条的编号或建立材料 → Store.save 保存。导入整份学习进度走 Store.importStudy。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testFileImportAtomicity testSharedListsAndPlanBeforeImport testPracticeTabsAndDrafts testReaderQuizJourney
```

检查导入失败时原库不变、同词跨表共享及计划修订号。界面测试从自由练习和笔记本进入书库，检查标记已读、答题后返回和再次打开。测试不覆盖系统文件选择器。

## 容易出错的地方

同一单词可同时属于多个词表。预览期间书库变化、词表重名或文件中有重复词时，不能留下部分导入的记录。
