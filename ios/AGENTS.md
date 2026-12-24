# 英语练习 iOS

本目录是原生 iPhone 应用。以下命令在 ios 目录运行。桌面端代码、已安装应用和个人学习库与这里分开管理。

- 开始前检查 Git 状态，按用户操作从 `Docs/Engineering/README.md` 找到对应地图，阅读 `Docs/Engineering/coding-standard.md`。先明确目标、范围和完成检查，再修改代码。
- 保留已有源码路径和他人未提交的内容。重构与功能更改分开进行。现有大文件的拆分边界记录在 `Docs/Engineering/tech-debt.md`。
- 保持旧档案可读。禁止把用户的数据库、密钥、录音、对话或私人素材写进测试和公共资源。验证使用临时数据，避免改动日常设备。
- 新增或移动源码后更新对应地图与索引，运行 `xcodegen generate`，不要手动改工程文件。缺少离线资源时运行 `python3 -B Tools/prepare.py`。
- 运行 `python3 -B Tools/check_features.py` 核对工程与地图。按地图调用 `python3 -B Tools/verify.py testGlobalAgent` 等测试。脚本单独创建设备，避免与其他开发任务共用模拟器。
- 保留现有测试断言。检查日志、截图和实际运行数量后再汇报结论，分开写清模拟器、真机和联网验证范围。
