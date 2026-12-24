# 学习进度、历史与专注计时

## 从哪里进入

用户从「词汇」左上角查看进度、目标和下一次复习。用户从「词库」进入「历史记录」。

界面标识 `open-progress`、`edit-goal`、`history`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/ProgressPage.swift` | `ProgressPage` | ProgressPage 和 WeekActivity 展示目标与活动。 |
| `App/Focus.swift` | `FocusClock` | FocusClock 用结束时间或暂停余量计算剩余时间。应用已移除专注计时入口。 |

进度页从 Archive 和 Store 读取学习记录，Dashboard.swift 中的 Activity 计算连续学习天数。History 在 Main.swift。编辑目标进入 Settings，学习计划进入 CourseHub。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testReadingOnlyActivityAndFocus testWordsMenuAndCancel testCoachJourney
```

检查听读日是否延续连续学习、计时到期和暂停余量。界面测试检查词库菜单、取消设置和从进度页进入课程。

## 容易出错的地方

学习天数要包含只完成听读的日期。首次学习的词数和答题总次数分开统计。暂停时应冻结剩余时长。
