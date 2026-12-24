# Live Chat 与录音

## 从哪里进入

用户从「Live Chat」选情景，可以先听、看翻译，再用语音或文字回答。用户也可以从词卡或笔记本带入材料。

界面标识 `live-scenes`、`live-mic`、`live-input`、`live-end`、`live-resume`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/LivePractice.swift` | `LiveSession` | LivePractice 管理输入和暂停，LiveSession 接收回答并区分任务完成、目标表达和提示使用。 |
| `App/VoiceNote.swift` | `VoiceNote` | 录音、回放、转写和临时文件清理由课程与情景练习共用。 |

用户确认文本 → LivePractice 判断输入来源 → Tutor 获取对话回复 → LiveSession.accept 记录表现。录音保留在本机，发送的文字和情景可以进入模型请求。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testLiveStates testVoiceFallback testLiveEvidenceAndClipRestore
```

输入后暂停再恢复，核对原文仍在。模拟拒绝麦克风并切换情景。单元测试区分对话证据与摘录恢复。真实收音和语音识别需要真机。

## 容易出错的地方

修改过的转写、纯打字和无提示口述要分开记录。不能把用户的私人批注拼进情景。拒绝麦克风权限后要能改用文字。
