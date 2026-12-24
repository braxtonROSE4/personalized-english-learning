# 笔记本与摘录

## 从哪里进入

用户从例句或听读原文查词后保存原句和批注，也可以在「笔记本」里筛选、搜索、复练或转入情景对话。

界面标识 `clip-save`、`notebook-filter`、`notebook-practice`、`clip-practice`、`clip-live`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Notebook.swift` | `StudyClip` | ClipEditor 编辑摘录，Store.keepClip 保存原句和批注，Notebook 组织材料与复练入口。 |

收藏整份材料走 Store.bookmark，保存原句走 Store.keepClip。笔记本按当前筛选展示结果，复练进入 Drill，情景练习进入 LivePractice。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testNotebookHeaderActions testNotebookRound testLookUpAndSave testEncounterDoesNotGrade
```

在整组练习中收藏词条，再从笔记本开始复练，检查题面。再从例句查词，保存带批注的原句并复练。单元测试检查遇到生词不会直接记分。

## 容易出错的地方

收藏、加入待练、完成复习分别改变不同数据。修改筛选时检查收藏词和句子都能回到原材料。

查词测试按例句内的相对坐标点击 fresh。字号、屏宽或例句排版变化时，先核对实际选中的单词，再判断释义是否错误。只看到查词面板打开，不能证明点中了目标词。
