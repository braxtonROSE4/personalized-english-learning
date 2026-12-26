# Personalized English Learning 个性化英语学习

用自己的词库和文章练英语。English Practice 是一款 Mac 应用，支持离线查词、听写、阅读和间隔复习。

> **仅限个人免费学习和自用。** 你可以修改源码供自己使用，也可以分享官方链接。未经事先书面授权，禁止以商业为目的下载或使用、提供付费下载、转售、二次分发和组织内部部署。[查看完整许可](LICENSE)

[下载 Apple Silicon 版（arm64）](https://github.com/braxtonROSE4/personalized-english-learning/releases/download/v1.8.0/English-Practice-1.8.0-macos-arm64.zip)　[下载 Intel 版（x86_64）](https://github.com/braxtonROSE4/personalized-english-learning/releases/download/v1.8.0/English-Practice-1.8.0-macos-x86_64.zip)　[查看发布说明](https://github.com/braxtonROSE4/personalized-english-learning/releases/latest)　[从源码构建](#从源码构建)

假设你能用英语演示产品，却不知道怎么回答客户的一个问题。

> 如果我今天升级套餐，剩下半个月的费用怎么算？

把这个问题交给 AI，让它帮你整理一份解释订阅费用的词库。导入后就能听例句、练听写，记住 *prorated*（按比例计算的）在这句话里怎么用。

![导入自建词库后，练习用英语解释月中升级的费用](docs/images/study.png)

## 安装

打开苹果菜单 →「关于本机」，查看「芯片」或「处理器」。当前版本需要 macOS 13 或更高版本，暂不支持 Windows。

| Mac 机型 | 架构 | 安装包 |
| --- | --- | --- |
| Apple Silicon（M 系列） | `arm64` | [English-Practice-1.8.0-macos-arm64.zip](https://github.com/braxtonROSE4/personalized-english-learning/releases/download/v1.8.0/English-Practice-1.8.0-macos-arm64.zip) |
| Intel | `x86_64` | [English-Practice-1.8.0-macos-x86_64.zip](https://github.com/braxtonROSE4/personalized-english-learning/releases/download/v1.8.0/English-Practice-1.8.0-macos-x86_64.zip) |

1. 下载并解压对应的安装包，阅读「个人使用许可.txt」，再把「英语练习」拖入「应用程序」。
2. 在「应用程序」中双击「英语练习」。如果看到欢迎页，直接跳到[第一次使用](#第一次使用)。

### 首次打开时提示无法验证怎么办

当前安装包使用本地签名，尚未经过 Apple 公证。请先确认安装包来自本仓库的[发布页](https://github.com/braxtonROSE4/personalized-english-learning/releases/latest)。只有在信任来源并确认文件未经篡改时才继续。 **如果系统提示应用已损坏或会损害电脑，请停止安装。**

以下两张截图来自 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。图中的「示例 App」对应你下载的「英语练习」。

**第一步**　如果提示「未打开」且 Apple 无法验证应用，点左下角的「完成」（Done）。

<img src="https://cdsassets.apple.com/live/7WUAS350/images/macos/sequoia/locale/zh-cn/macos-sequoia-app-not-opened-could-not-verify-free-from-malware.png" alt="macOS 无法验证应用的提示，左下角是「完成」" width="300">

**第二步**　打开苹果菜单 →「系统设置」→「隐私与安全性」，向下滚动到「安全性」。核对被阻止的应用名称，点击它右侧的「仍要打开」（Open Anyway）。

<img src="https://cdsassets.apple.com/live/7WUAS350/images/macos/sequoia/locale/zh-cn/macos-sequoia-system-settings-privacy-and-security-open-app-anyway.png" alt="「隐私与安全性」面板中，被阻止的应用右侧有「仍要打开」按钮" width="710">

**第三步**　系统再次询问时，核对应用名称，点击「打开」（Open）。如果系统要求验证身份，按提示完成即可。以后双击就能打开，无需更改其他应用的安全设置。

找不到「仍要打开」？这个按钮只在[尝试打开应用后的一小时内](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)显示。可以重新双击「英语练习」，再回到「隐私与安全性」查看。如果公司设备限制了安装权限，请联系管理员。

### 第一次使用

在欢迎页右上角点击「简体中文」。以后也可以在「Settings」的「Interface language」里切换。你可以直接导入词库或文章，也可以先点「选择内置词库」试一轮，无需配置 AI。

<img src="docs/images/welcome.png" alt="英语练习中文欢迎页，可导入词库、导入文章或选择内置词库" width="710">

## 按自己的场景建词库

打开「帮助」→「词库」→「导入」，点击「复制指令」。把指令粘贴给 Codex、Claude 或其他 AI 助手，再说说你要跟谁交流，哪些话听不懂或说不出来。

比如，准备给海外客户做演示时，你可以这样说。

> 我下周要用英语向客户演示产品。客户可能会问，按月付费能不能随时取消？升级后之前付的钱怎么算？我听得懂问题，但经常不知道怎么开口。请先问清楚我的情况，再帮我整理 20 个能用在这段对话里的单词和短语。

等 AI 问清楚你的需求，下载它生成的 JSON 文件。回到导入窗口，选择「新建词库」或已有词库，拖入文件，核对预览后点击「导入」。同一个词出现在不同词库里，也会共享笔记和复习记录。

![复制建词库的指令，或直接导入已有文件](docs/images/vocabulary.png)

也可以自己整理词库。把下面的内容保存为 UTF-8 编码的 `pricing.md` 文件，就能导入这份包含三个词条的示例词库。

```markdown
# 向客户解释订阅费用

| 单词 | 释义 | 例句 |
| --- | --- | --- |
| prorated | adjusted to cover only part of a billing period | If you upgrade today, the extra charge will be prorated for the rest of the month. |
| billing cycle | the period covered by one bill | Your next billing cycle starts on June 1. |
| cancel at any time | to end a subscription whenever you choose | You can cancel at any time and keep access until the end of the month. |
```

## 用一篇文章练阅读和听力

在「阅读」里点击「导入」，拖入 Markdown 文章。第一行写 `# 英文标题`，下面分段放入英文正文。导入后可以听全文，遇到生词时选中它，按 ⌘K 查词，或右键保存到笔记本。在词条里选中单词、短语或整句，点「查找」或按 ⌘K 可以继续查，按 ⌘[ 返回上一个词。

想做阅读理解，可以把原文和「制作阅读课」里的指令交给 AI。拿到 JSON 文件后，点击「导入课程 (.json)」。每篇阅读课包含重点词和 3 道题。

## 每天怎么练

- 在「我的进度」里点击「调整计划」，设置每天学多少个词，也可以填写累计目标和结束日期，由应用算出每天的词数。
- 应用会把新词和到期要再看的词混在一起，每个词一天只计一次，并根据你的回答安排下次复习。提前学完后还可以再学 20 个词，每日目标不变。
- 同一个词再次出现时会换一句没见过的例句。目前约 10,300 个词有别的例句，四个学习计划里的词覆盖了 97%。其余的词复习时先只显示单词，选择和填空改为看释义选词或拼写，答完再显示原来的例句。
- 新的一天从零点开始，零点后学的内容算在新的一天。
- 在「练习」里做选择、填空、听写或口语练习。口语练习时先自己回答，再对照示例自评，应用不会录音。
- 点击右上角的时间，按整分钟设置专注时长。默认 30 分钟，到点停止。

## 内置词库仅供参考

如果还没想好学什么，可以先试一套。以后在「词汇」里点击词库名称就能切换。

| 词库 | 词条数 | 示例 |
| --- | ---: | --- |
| 通用英语 | 3,000 | breakfast、weekend、ticket |
| 雅思 | 4,042 | accommodation、transport、pollution |
| 托福 | 4,870 | campus、tuition、scholarship |
| AI 与大语言模型 | 3,504 | harness、memory、context |

雅思和托福词库按 [ECDICT](https://github.com/skywind3000/ECDICT) 标签整理，非官方词表。AI 词库的前 100 个核心词配有中英文释义和例句，其余 3,404 个词条来自 [GIST](https://huggingface.co/datasets/Jerry999/multilingual-terminology)，提供中英对照。

## 语音、AI 和学习数据

- 两个版本都默认使用 macOS 系统语音。使用 Apple Silicon 且运行 macOS 14 或更高版本的 Mac，还可以在「设置」里选择「自然语音」。如果本机没有可用模型，确认后才会下载约 4.03 GB 的文件。
- 日常学习、查词和复习可以离线使用。词典也能用中文查英文单词。整句、长段落和词典没有收录的新词由在线翻译服务翻译，需要联网和服务凭证。没有凭证时，应用不会发送任何文字，页面上仍会逐词列出释义。
- 通过「设置」里的「AI 助手」可连接已安装并登录的 Codex、Claude Code 或 DeepSeek Harness。使用「询问 Agent」时，所选文字和问题会交给你选择的工具，可能消耗账号额度。
- 词库、笔记和学习记录保存在当前 Mac 用户的本地目录，不会自动同步到其他设备。更新时只需替换应用。需要备份时，请先退出应用，再复制 `~/Library/Application Support/SikaiEnglish/` 目录。

## 从源码构建

[下载完整源码 ZIP](https://github.com/braxtonROSE4/personalized-english-learning/archive/refs/heads/main.zip)，或用 Git 克隆仓库。只想使用应用的用户可以直接下载页面顶部的 Mac 安装包。

在 Mac 上准备好 Xcode 命令行工具和 Python 3.9 或更高版本。首次构建需要联网下载对应架构的 CPython 3.13.11，脚本会校验 SHA-256 并把运行库打进应用。无需预装英语练习、配置 AI 或下载语音模型。

```bash
git clone https://github.com/braxtonROSE4/personalized-english-learning.git
cd personalized-english-learning
python3 -B scripts/build.py
python3 -B tests/smoke.py dist/*.zip
```

使用源码 ZIP 时，在解压后的目录里执行最后两行。默认构建当前终端的架构，完成后在 `dist/` 目录里可以找到安装包和 `SHA256SUMS.txt`。构建脚本只在仓库的 `build/` 和 `dist/` 下生成文件，不会安装应用或改动学习记录。

| 目标平台 | 构建命令 |
| --- | --- |
| Apple Silicon | `python3 -B scripts/build.py arm64` |
| Intel | `python3 -B scripts/build.py x86_64` |
| 同时生成两个安装包 | `python3 -B scripts/build.py all` |

测试脚本会解压指定的本地安装包，检查签名和架构，并在临时用户目录中验证离线查词、词库切换、共享复习记录、文章导入和默认语音。测试需要能运行目标架构。比如，在 Apple Silicon 上测试 Intel 版需要 Rosetta。只测 Intel 版可运行 `python3 -B tests/smoke.py dist/*-x86_64.zip`。

### 代码和数据

| 路径 | 内容 |
| --- | --- |
| `app/macos/` | Swift 窗口、WebKit 消息处理、系统语音和文章播放 |
| `app/web/` | HTML、CSS、JavaScript 页面和中文界面文案 |
| `app/service/` | Python 学习服务、复习调度、导入、查词、AI 助手和语音管理 |
| `resources/` | 内置词库、示例文章、字体、图片、语音下载清单和数据来源 |
| `data/dictionary/` | 离线词典的七张表，每张表保存为一个 gzip 压缩的 JSON Lines 文件 |
| `data/chinese-index.jsonl.gz` | 中文查英文的索引，由 `scripts/chinese_data.py` 用 CC-CEDICT 和 ECDICT 生成 |
| `scripts/` 和 `tests/` | 双架构构建、词典转换和安装包测试 |

构建时会自动还原词典。单独查看词典可运行 `python3 -B scripts/dictionary_data.py restore dictionary.sqlite`。修改词典后，用 `python3 -B scripts/dictionary_data.py export dictionary.sqlite` 重新生成七个压缩文件。导出会覆盖仓库里的词典数据。

## 使用许可

从 1.7.1 起，项目自有内容采用[个人使用许可](LICENSE)。源码公开供个人学习和修改。分享时请发送本仓库或[发布页](https://github.com/braxtonROSE4/personalized-english-learning/releases/latest)的链接。未经事先书面授权，请勿将安装包或修改版上传到网盘、下载站或应用商店，即使免费提供也不可以。

新许可不撤销[此前按 Apache License 2.0 发布的内容](https://github.com/braxtonROSE4/personalized-english-learning/blob/2eb1f5274d188c930cda2e1a681879ec7ad4292c/LICENSE)已经授予的权利，也不限制 GitHub 服务条款允许的站内查看和 Fork。你自己导入的词库、文章和学习记录不受本项目许可限制。

第三方代码、词典语料和字体各自保留原许可。具体来源和授权说明收录在 [NOTICE](NOTICE)、[词典数据说明](resources/Dictionary-Sources.txt) 和[词库数据说明](resources/Vocabulary-Sources.txt) 中。
