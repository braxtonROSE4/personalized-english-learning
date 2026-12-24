# 进度导入、iCloud 与 Mac 同步

## 从哪里进入

用户从「今日词汇」按条件导入进度，或在「设置」→「iCloud 云盘与学习进度」选择文件夹。配对 Mac 的数据交换由单独的工具发起。

界面标识 `progress-sync`、`choose-drive`、`import-mac`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/StudySync.swift` | `StudySync` | SyncPanel 管理连接与恢复，DriveFolder 读写版本，StudyVersion 判断分支。MacEnvelope、receiveMacStudy 和 publishForMac 处理配对交换。 |

一次性导入由 Main.swift 的 ImportStudy 调用 Store.importStudy。云盘由 StudySync.run 检查版本，恢复前核对本地修订号。Tools/PairedSync/sync.py 与 plan.cjs 处理 Mac 侧数据，手机读取 inbox 并将增量写入 outbox。

## 首次配对和恢复旧记录

首次配对时，Mac 先按练习编号核对手机历史。merge_history 只补缺少的练习和复习安排，保留 Mac 现有的复习日期、目标、笔记和当前练习位置。第一次导入前，手机仍会保存本机恢复副本。编号相同但评分或日期冲突时，停止合并，不发出覆盖包。

配对同步按字段分别合并新词目标 daily、复习上限 reviewLimit、累计目标 total 和截止日期 end。旧档案缺少复习上限时沿用原每日上限。两端同时修改同一个数字且结果不一致时保留原记录，等待处理。

register_terms 为练过的手机自建词条保留原始编号，paired_details 保留原题和作答字段。旧版手机仅发送编号时，同步程序在私有临时目录读取同一修订号的手机档案，只使用缺少的词条定义。不得将聊天和录音写进配对数据库。无法识别词条或修订号已变化时，保留原记录，等待重新核对。写入设备的操作仅允许传送单个同步收件文件，不能替换主档案或清理目录。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/PairedSync/test_recovery.py
python3 -B Tools/PairedSync/test_roundtrip.py
python3 -B Tools/verify.py testAskAndProgressSync testDriveRestoreAndConflict testDriveHistoryAndBranches testPairedMacProgress testImportAfterPlanEdit
```

打开云盘选择入口，使用测试目录检查版本冲突、恢复和重复包，使用固定数据导入计划。没有连接个人云盘或实际配对真机。

## 容易出错的地方

配对代码仍在开发。收到进度时检查父记录、修订号、未提交练习和当前对话。不要用真实设备、私人云盘或桌面学习库试写。出现 Google 登录接口声明不能据此判断服务已经接通。
