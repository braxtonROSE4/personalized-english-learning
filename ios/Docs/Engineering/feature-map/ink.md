# Ask 对话、历史与授权

## 从哪里进入

用户在当前页面点「Ask」，可以使用推荐问题、编辑草稿、选择本次授权、发送或回看历史。

用户在阅读或听力材料中点「Ask」，可以让 Ink 引用原文解释主旨，也可以让它先出一道理解题。点推荐问题或「降低难度」只会填写空白输入框。用户可以修改问题，再点「发送」。

界面标识 `global-agent`、`agent-close`、`agent-tools`、`agent-history`、`agent-pending`、`passage-attach`、`passage-remove-reply`、`passage-restore`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Assistant.swift` | `Assistant` | 展示对话、待确认的修改、修改预览和计划编辑器。 |
| `App/PassageAsk.swift` | `Ask` | 处理材料页的进入和退出，展示输入框、原文引用、阅读提问和会话历史。 |
| `App/Harness.swift` | `AgentSession` | AgentSession 管理发送和停止，Harness 处理请求和返回值，Client 与 Vault 负责服务访问与密钥。 |

Store.openPageAgent 打开对话 → AgentSession.send 按发送时的页面组织请求 → 需要操作学习数据时调用 StudyTools。Store.openAsk、renameAsk、deleteAsk 维护本机历史。

Reader 打开 Ask → AgentSession.beginAsk 根据会话编号和材料编号恢复未发送的草稿 → visibleMessages 筛选本篇问答。用户主动切换历史后，系统取消原文引用并展示目标会话。旧消息没有材料编号，仍能在完整历史中查看。

用户从材料页点「调整计划」时，系统保留本篇草稿，取消引用，再打开普通会话的计划编辑器。空会话不会出现在历史中，用户新建或切换会话前，系统会检查这个空会话里的普通草稿和各篇材料的草稿。如果其中有未发送的内容，系统先询问用户是否放弃。

阅读提问只发送本次输入和用户选择的附件。StudyTools 只在用户明确要求降低难度时开放简化材料的工具。普通理解题不附带学习计划、个人兴趣、测验题库、答案或历史消息，也不调用网页搜索。用户可单独勾选本次分享复习词。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testInkReturn testHistoryOptions testAskHistoryGuards testAskHistoryRoundTrip testAgentTakesPageAtSendAndDiscardsLateGrants
python3 -B Tools/verify.py testPassageDraftIsolation testPassageRequestPrivacy testPassageFollowUp testPassageAskJourney testReferenceDismissal testDismissedReferenceDoesNotReturnOnFailure
```

从翻面的词卡进入 Ask，输入后返回并核对原页与草稿。再用测试会话检查改名、新建、切换与删除。单元测试检查历史读写和迟到的授权。

阅读测试打开书库内置文章，点推荐问题后先离开，再恢复草稿并发送。测试用本地 Client 核对第二条消息是否带有用户选中的原文和上一条 Ink 提问。测试不联网，不评价真实模型的回答质量。

## 容易出错的地方

点推荐问题只填入草稿。关闭后草稿可保留，一次性授权应清除。停止后晚到的响应不能覆盖新会话。用户历史不能作为已授权的修改重新执行。

首次从材料打开 Ask 时，输入框显示本次引用的原文。发送或离开后，用户需要重新选择附件。点「本次附上原文和 Ink 上条回复」只会附上当前会话中同篇材料的最后一条 Ink 回复，用户可以单独移除该回复。系统不会自动附上用户上一条消息。分享过复习词、用过工具或带有来源的回复不可再次引用。应用退出后，未发送的草稿和允许引用的回复编号会消失。

阅读页收到中断提示后，用户可以恢复提问并手动发送。其他文章的中断提示不会跟过来。如果当前会话有待确认的修改，用户需要先处理才能发送。清空会话会删除该会话的全部消息和草稿，包括其他材料的问答。
