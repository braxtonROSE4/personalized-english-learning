# 本地学习记录与离线资源

## 从哪里进入

用户打开书库、完成一次自评或重新启动应用时都会读取本地记录。页面显示「书库不可用」时先检查启动和解码。

界面标识 `word-menu`、`home-meaning`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Models.swift` | `Archive` | Material、Attempt、Memory 和 Plan 分别描述材料、作答、记忆状态和计划。Archive 保存学习档案。 |
| `App/Store.swift` | `Store` | start 加载资料，rebuild 重建索引，record 写入评分，save 保存档案。apply 和 undo 处理批量修改及撤销。 |

Tools/prepare.py 读取公共课程和词典 → Generated 提供内置资源 → Store.start 合并个人材料与内置内容 → rebuild 计算索引和首次学习日。用户作答后从 Store.record 跟到 save。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testMigrationRetainsEditedBuiltin testBatchUndoAndInvalidation testSharedListsAndPlanBeforeImport testWordEvidence testAskHistoryRoundTrip
```

检查迁移后用户编辑过的内置材料、重启后待处理修改、重复应用、撤销失效和导入修订号。界面测试使用临时数据，不能证明旧版真实档案迁移成功。

## 容易出错的地方

内置词库和个人档案是两份数据。新增存档字段时检查旧数据解码和失败时的恢复。练习重做与 Mac 复习不能增加首次学习词数。不要用测试数据覆盖用户真实档案。

## 2026 年 12 月 23 日的阅读与对话记录

用户从文章里打开 Ask 时，系统按会话和材料区分对话。Message 的可选字段 passageID 只用来识别材料。旧消息缺少这个字段时仍保留在原会话中，系统不会按标题猜测它属于哪篇文章。用户复习同名材料时，系统不能把另一篇文章的提问当成本篇上下文。

学习进度同步继续排除 messages 和 askHistory。阅读位置只在本机保存，用户移动阅读位置不增加学习档案的修订号，也不改变已读标记、答题数或复习日期。
