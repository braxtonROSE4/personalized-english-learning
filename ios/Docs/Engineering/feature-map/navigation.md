# 启动与页面导航

## 从哪里进入

用户启动应用后进入「词汇」。底部另有「练习」「Live Chat」「笔记本」。用户点「词库」→「今天」调整当天安排，也可以从「练习」→「阅读」打开文章。用户从词汇进入进度，从笔记本进入书库，也可以从当前页打开「Ask」。

界面标识 `global-agent`、`agent-close`、`open-progress`、`open-library`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Main.swift` | `Root` | EnglishApp 创建 Store 和 Speaker，Root 组织底部导航、二级页面与全屏练习。这里还处理回到前台、跨日和音频中断。 |
| `App/Editorial.swift` | `InkAgentButton` | headerPill 和 headerIcon 统一顶部按钮的外观和点击范围。这里也管理共享字体、Ask 按钮、纸张样式和图片裁切。 |

EnglishApp 等待 Store.start → 根据 ready 和 locked 显示主页、加载或不可用提示 → Root 绑定 activeTab。LearningPage 在 Store.swift 定义了六种页面上下文，只有四个底部入口。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testVocabularyHeaderLayout testNotebookHeaderActions testGlobalAgent testAgentTakesPageAtSendAndDiscardsLateGrants
```

在词汇页检查「进度」「词库」和 Ask 是否等宽、等高，左右间距各为 12 点。「词库」中心与屏幕中心的偏差必须在 1 点以内，避免文字长度变化导致位置偏移。字号变大时优先保留文字和菜单箭头。再检查「例句」「更多」和笔记本、书库顶部按钮的点击区域至少为 44 × 44 点。打开书库搜索框后，检查键盘弹出和收起时能否返回笔记本。

依次从四个页面打开再关闭 Ink，检查选中的入口、草稿和一次性授权。重启后检查默认入口。

## 容易出错的地方

打开 Ink 或整组练习时检查底栏是否隐藏，关闭后要回到原页。改动语言切换或前后台逻辑时检查导航重建、播放停止和跨日刷新。

## 2026 年 12 月 23 日的跨页约定

首页保留词卡和原来的四个入口。用户在「今天」修改时长后，系统只调整当天的词汇和课程安排，下一天恢复常规计划。正文时长按篇幅估计，用户查词、答题和提问所花的时间因人而异。系统不会因为用户打开文章就增加答题数，也不会从阅读页自动启动 Live Chat。

Mac 当天指定的阅读还有题目待答时，当天计划和自由练习优先提供该材料。没有这类任务时，用户可以继续之前中断的文章。用户标记已读后仍能继续做题，答完所有题后系统单独显示正确题数。用户完成当天的阅读后再打开另一篇文章，系统保留第一次完成的记录。
