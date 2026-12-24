# 原声例句、场景与本地素材

## 从哪里进入

用户在「设置」启用图片与词图后选择原声来源。词卡有匹配内容时可查看画面、原句和出处。

界面标识 `spoken-picker`、`open-scene`、`scene-quote`、`scene-original`、`close-scene`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/SceneUI.swift` | `SceneStrip` | SpokenPicker 选择来源，SceneStrip 显示原句与画面，ImageZoom 和 WordImageDetail 展示细节。 |
| `App/Scenes.swift` | `Scenes` | 按公开来源选择场景，ProductFigure 解析产品截图，WordPhotoPlanner 的扩展核对候选画面。 |
| `App/Spoken.swift` | `SpokenArchive` | SpokenLine 保存原句、出处和时间，SpokenVideo 组织来源，prepareLines 选择对应语境。 |
| `App/CardLookahead.swift` | `CardLookahead` | 按今日词汇或整组练习的实际顺序准备当前词和后续三张词卡。 |
| `App/InkCache.swift` | `InkShelf` | 读取本机素材包与已审核素材库，检查词条匹配情况，提供导入与选择界面。CardService 管理按需读取的单张词图。 |

Tools/InkCorpus 维护独立的素材制作和检查工具。应用通过 InkCache 或 InkShelf 读取已有素材，也有在线准备路径。WordPhotoPlanner 核对语境和出处，WordFace 将匹配内容交给 SceneStrip。

配置了词图服务地址后，设置页才显示对应的「单词配图」开关。Dashboard 和 Practice 读取用户选择，CardService.picture 按词义请求图片，再检查返回内容是否匹配当前材料。Tools/InkCorpus/card_server.py 是配套工具。验证开关和本机缓存不需要启动服务，服务端实际返回仍需单独核对。

手机首次配置时，CardService.provision 校验 Mac 发来的签名文件，将设备凭证按服务器域名存入钥匙串并删除临时文件。CardService.verifyConnection 只有成功解码一条云端图文后才会删除旧的整包缓存。原创示意图只显示教学解释，不能作为影视台词或外部照片引用。私有服务通过 Tools/InkCorpus/cloud/worker.mjs 校验凭证，按词义编号从私有 R2 读取一份图文。手机使用签名配置指定的 braxli-english-cards.pages.dev。旧版 Worker 也绑定同一存储桶，两个域名各用独立凭证。请求失败时继续文字学习。

TodayFeature 和 Drill 把当前顺序交给 CardLookahead。只检查当前词和后面三张，排除非词义题、隐藏的图和已有原声画面的词。切题时复用同一服务器、词义和来源下的下载，离开队列且无人查看时取消下载。切换练习页面时，旧页面的退出事件不能取消新页面的请求。关闭服务会取消全部请求并清空缓存。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testCardOrigins testCardLookaheadUsesQueueOrder testCardFlightPromotion testCardWindowStopsAndClears testReadyCardCacheLimits testCardAccessRejectsUnsignedSettings testIllustrationsCannotClaimExternalProvenance testSpokenPermission testCardMemoryBoundAndExpiry testTimedGrounding testScreenAndClipProvenance testInkPackIsolation
```

切换单个来源，核对其他来源的开关。单元测试验证字幕时间、出处、素材包隔离、缓存上限和过期处理。没有抓取新素材或读取私人素材库。

网络延迟专项验收使用单独的模拟器，设置 TEST_RUNNER_RUN_CARD_WINDOW=1。仅在模拟器缓存目录里预置临时服务的 test.token 和 EntryAudit/window.json。按 chicane、grip、ablation、workflow、workspace、resolution 排列，使用本机 8784 端口的测试服务，每次请求延迟 1.5 秒。testCardWindowLatency 在第一张加载后每 600 毫秒取下一张，检查缓存命中耗时。testFastCardPictures 在界面上逐张评分，核对图片、词头和截图。两个测试均不依赖个人手机凭证或用户学习数据。

## 容易出错的地方

允许一个来源不等于允许其他来源。词头相同也要核对词义、原句和时间，不能把个人素材库、截图和授权文件放进应用公共资源。


## 如何在真机上测速

使用独立的测试应用标识、临时档案及短期凭证，按固定时间切换已确认有图的词条。记录词头首次出现、对应图片出现和下一次切换的时间。只统计切换前出现的对应图片，冷启动、首词停留和重复查看分别计算。测试不触发评分。测试结束仅卸载独立测试应用，禁止在正式应用容器内清理目录。更新正式应用前把学习文件独立备份到受限目录，核对原文件及更新后的回读结果。
