# 英语练习 iOS

这款应用在 iPhone 上独立运行。用户可以离线练习，联网后可以在应用内让 Agent 查资料、改学习计划、创建词库、阅读和听力。手机无需连接 Mac 上的助手。

## 第一次使用

1. 打开「进度」。有 Mac 学习记录的用户先点「导入进度」，选择个人导出文件。第一次保存学习活动或发送对话后，应用会关闭导入入口，防止覆盖新资料。两台设备之后分别保存，不自动同步。
2. 点右上角的设置选择中英文、英语口音、学习水平、兴趣、总词数和每天的目标。用户也可以指定截止日期。
3. 首页优先复习到期内容，每轮最多 10 题。用户可以在「练习」切换通用词库、雅思、托福、美式表达和自建内容。打开「书库」查词、逐句听写、朗读、做理解题或查看收藏、错题和笔记。
4. 在设置中填写自己的 DeepSeek 密钥。需要联网搜索时填写 Exa 密钥。应用把密钥保存在当前设备的钥匙串。另一台设备需要单独配置。查询使用对应账号的额度。

在「Agent」输入“帮我准备一段展会英语对话，带五个常用表达”，点发送。需要查近期事实时先点地球图标，可指定公开关键词，也可以由 Agent 从本条消息中选择连续的话题文字。点「查看修改」核对原文、新内容和题目，再点「应用」或「放弃」。应用后可以直接打开材料。在下一次编辑或学习之前可以撤销最近一批修改。

## 工程和构建

工程支持 iOS 17 及以上的 iPhone。在配置了 Xcode 和 iOS 模拟器的 Mac 上双击「打开英语练习.command」可以直接编译并打开模拟器版。完整本地工程已经生成资源，可以直接打开 EnglishPractice.xcodeproj，选择 EnglishPractice 和一台 iPhone 模拟器，点击运行。真机需要在 Xcode 的「Signing & Capabilities」选择有权限的开发团队，并连接已开启开发者模式的设备。

从 Git 新建工作目录时，在仓库根目录执行以下命令还原离线资源。Python 仅用于构建和可选的 Mac 数据迁移。XcodeGen 仅在变更工程结构后需要。

```sh
python3 -B ios/Tools/prepare.py
cd ios
xcodegen generate
xcodebuild -project EnglishPractice.xcodeproj -scheme EnglishPractice -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO test
```

在 Mac 上导出本人的学习数据时，先退出正在修改学习资料的操作，然后运行以下命令。导出工具以只读方式打开原数据库，拒绝覆盖已有输出文件。文件包含学习记录和个人笔记，请自行保管。

```sh
python3 -B Tools/export_study.py "$HOME/Documents/EnglishPractice-$(date +%Y%m%d-%H%M%S).json"
```

## Agent 可以访问什么

应用在 iOS 沙盒内运行 Swift 工具调用流程。它按 [DeepSeek 的工具调用协议](https://api-docs.deepseek.com/guides/tool_calls/)使用 deepseek-flash。搜索由 [Exa 搜索接口](https://exa.ai/docs/reference/search)提供。应用不会启动电脑上的 DeepSeek Harness 进程。每次任务最多调用模型 6 次、执行工具 12 次、发起搜索 1 次。每次网络请求最长 60 秒。

| 操作 | 数据范围 | 保护措施 |
|---|---|---|
| 提问 | 当前请求、最近 10 条对话、当前计划和用户引用的材料 | 用户主动发送时访问 DeepSeek |
| 查书库 | 按标题、主题或编号返回最多 5 条材料。按需查询最多 10 个待复习或曾答错的词 | 工具没有任意读文件、改成绩、执行脚本或读密钥的接口 |
| 联网 | Exa 只收到本次指定关键词或本条消息选出的搜索词 | 默认关闭。网页摘录作为参考资料，来源链接从实际搜索响应取得 |
| 改资料 | 单批最多 40 条材料和一份计划 | 校验草稿、核对当前修订号、用户确认、整批保存。停止后拒绝迟到的回复 |

测试默认跳过需要个人数据或在线额度的用例。可选的真实模型测试在测试宿主的 Documents 目录存在 live-test.json 时启用，已配置钥匙串时文件内容只需为空对象。真实界面测试在测试环境变量 RUN_AGENT_UI 为 1 时启用。迁移测试只读取名为 migration-test.json 的专用副本，测试结束会删除该副本。测试和调试资源不得打入发布包。
