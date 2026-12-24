# 课程照片与单词配图

## 从哪里进入

用户从「词库」→「设置」管理照片和单词配图权限。词卡有图时可以按词隐藏或恢复。

界面标识 `auto-photos`、`ink-word-photos`、`word-photo-toggle`、`cloud-word-pictures`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/PhotoBrief.swift` | `PhotoBrief` | 根据主题与课程生成候选条件，Editions 和 PhotoCredit 维护内置图片及来源。 |
| `App/PhotoSearch.swift` | `PhotoSearch` | 构造公开搜索请求，解析候选并通过 PhotoAnalysis 检查图片。 |
| `App/PhotoAgent.swift` | `PhotoAgent` | 管理课程图片、缓存、权限、来源和屏蔽，PhotoPreferences 提供设置。 |
| `App/WordPhotos.swift` | `WordPhotoPlanner` | 按词义、例句和学习窗口筛选候选，管理词图记录及预算。 |

课程照片由 Store.prepareLessonPhotos 触发。词图按学习窗口交给 WordPhotoPlanner。Editorial.swift 的 PhotoPlate 展示图片，Practice.swift 的 WordFace 决定词卡如何呈现。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testWordPhotoPermission testPhotoControl testPhotoSeasonPrivacyAndCrop testConfirmedGalleryOnly testEditorialCatalogueAndSubjects
```

检查两层开关、单词隐藏与恢复、检索参数、图片来源和已确认图片筛选。测试使用固定材料，不能证明新搜索结果都合适。

## 容易出错的地方

课程照片和单词配图分别授权。搜索只应使用公开主题，不能把笔记和私人文字带出去。图集入口受审核开关限制，普通用户不一定能看到。
