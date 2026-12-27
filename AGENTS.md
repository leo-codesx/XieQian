# 撷签 XieQian · AI 协作规范（V1.2.8 基线）

本文件是 V1.2.8 之后的工程事实与协作约束，供后续会话自动继承。
旧版 V1.2.5/V1.2.6 的 AI、动态权重、`.bat`+`.ps1` 防还原启动体系均已按用户要求移除，不要再按旧文档恢复。

## 0. 项目事实基线（V1.2.8 已核实，禁止凭猜测覆盖）

| 项 | 事实 |
|---|---|
| 定位 | Windows 离线抽签工具；抽奖、名单、历史、教学工具全部离线，无 AI、无联网、无 API Key |
| 语言/UI | C++20 + Qt 6.8（Qt Quick / Quick Controls 2）；Qt 模块：Quick/QuickControls2/Qml/Widgets/Multimedia/Sql/Concurrent，可选 Core5Compat |
| 目录 | QML 在 `ui/qml/`；UI C++ 在 `src/ui/`，入口 `src/ui/main.cpp`；core 在 `src/core` + `include/xieqian` |
| QML 注册 | 无 `qt_add_qml_module`；`ui/qml.qrc`（prefix `/ui`）+ `qmldir`（仅 `singleton Theme 1.0`）。新增 QML 必须同轮登记 qrc |
| 主题 | `ui/qml/Theme.qml` 为「墨玉金签」设计系统；旧 token 名全部保留，新增 `gold/goldBright/ink/onHero/heroGradient/sidebarGradient` 等 |
| 组件 | `IosSwitch`、`PageHeader/GroupedList/ListRow/PrimaryButton`、`MathKeypad/CountdownTab`、`WheelItem/ResultCard/WelcomeDialog/DrawSettingsDialog/AuroraBackground` 等 |
| 版本点 | `CMakeLists.txt`、`src/ui/main.cpp` 兜底宏、`installer.iss` 三处硬编码 1.2.8；AboutPage 读 `Qt.application.version` |
| 抽奖核心 | 整数权重 `Weight = int64_t`，千分位（`1000 = 1.0`，`0.1–1000`）；`DrawStrategy` 策略对象 + `RandomSource`；前缀和 + `lower_bound`；拒绝采样消除取模偏差；`QRandomGenerator::system()` 由 `src/ui/backend_bridge.cpp` 的 `QtRandomSource` 注入；core 本身不依赖 Qt |
| 动态权重 | 已彻底移除（无 `dynamicWeight`、`drawCount/streak`、`dynamicWeights`、AI 成绩单调权）；加权策略只读静态权重；转盘使用同一份 `weight` |
| 防连抽 | `drawnIds_` 内存集合 + `round_state` 表持久化；抽奖事务内写入；`resetDrawStats()` 清空；重启后保持；全部抽过时回退到已抽中者 |
| 审计 | 每次抽奖记录 `draw_batch/pick_index/strategy/random_value/total_weight/picked_weight/weight_snapshot/pool_size/pool_digest/fallback` 于 `history` 表；名单 >1000 人只存 SHA-256 摘要；默认保留最近 10000 条 |
| 存储 | SQLite 单文件 `data.db` 业务数据；`config.json` 独立配置；`PRAGMA journal_mode=WAL` + `synchronous=NORMAL` + `busy_timeout=5000` + `cache_size=-32000` + `temp_store=MEMORY` + `mmap_size=256MB` + `foreign_keys=ON`；写事务走 `BEGIN IMMEDIATE`；schema `user_version = 3`（v1/v2 原地加列迁移，旧 `weight REAL` → `weight_milli`）；`storage_support.*` 提供 PRAGMA/事务 helper |
| 配置 | `config.json`（version 1，`QSaveFile` 原子写）：soundEnabled/motionEnabled/drawCount/drawStrategy/activeWheel/lastSelectedWheel/customWheels/firstRunSeen；旧 `Config` 表仅在首次升级时读取迁移；AI/dynamic 键直接丢弃 |
| 数据目录 | DataPath（安装器可选写入 HKCU）→ AppData → Home → Temp；**无** `dataPathWarning`、首页系统盘横幅、`.bat`/`.ps1` 脚本、防还原快捷方式 |
| 历史保留 | 最近 10000 条；抽奖/启动时裁剪；导入后按保留策略裁剪 |
| 备份 | JSON 全量备份（名单、历史含审计、防连抽状态、设置、自定义转盘）；SQLite 备份只恢复业务数据；JSON 恢复失败会回滚 `config.json`；损坏库隔离为 `data_corrupted_<ts>.db` + `data.db.bak` |
| 单实例 | `QLockFile` + `QLocalServer/QLocalSocket` 激活通道；Windows `SW_RESTORE`/`SetForegroundWindow` 兜底 |
| 函数图像 | 固定画布（**禁止拖拽/缩放/重置视图**）；`plotBounds` 自动适配；分段 `plotPaths`；`MathKeypad`；生长动画 `plotProgress` 由 Canvas 读取（必须 NumberAnimation） |
| 倒计时 | 希沃白板风格重构：大环 + 大数字 + 预设 + 自定义；单调时钟差值；结束 `playWin()` |
| 抽奖音效 | `ui/audio/spin.wav` / `win.wav` 已重制（44.1k/16bit）；`Main.qml` 通过 `SoundEffect` 调用 `playSpin/playWin` |
| 结果贺卡 | `ResultCard` 多层缎带/金箔粒子 + 新文案；保留 `open/close/continueDrawing`、`opened` 与 `closeRequested/continueRequested`；无 AI 颁奖词 |
| 工具页 | 计算器按键底部 2px 内阴影横线已删除；函数画布固定；AI 生成函数已移除 |
| 测试 | `tests/core/*`（抽奖/名单/解析）、`tests/storage/test_storage_support.cpp`（PRAGMA/事务回滚）、`tests/backend/test_backend_draw.cpp`（抽奖落库/审计/防连抽重启/回滚/备份）；移除动态权重测试 |
| CI | `windows-latest`，`push main`/`pull_request main`/`tags v*`；Qt 6.8.3 + Catch2 v3.16.1 → CMake Release → ctest → windeployqt → Inno Setup |
| 署名 | README 版权与徽章指向 leo-codesx；不得擅自改 |

## 1. 协作硬约束

### 1.1 上下文纪律
- 未给出文件内容前，禁止编造代码引用；一次最多索取 3 个文件。
- 判断依据只允许：本事实表、当前文件原文、实际命令输出/CI 报错原文。
- 引用不在事实表内的符号，先读文件，不得凭记忆。

### 1.2 输出纪律
- 优先锚点式补丁；新文件或彻底重构可整文件输出，但须在报告中说明。
- 新增 QML 必须同轮登记 `ui/qml.qrc`。
- 改动必须编译闭合：改签名同轮给调用点；改后端字段同轮改 QML；删除文件同轮清 qrc/CMake/引用。

### 1.3 验证纪律
- 有工具链时优先真实编译/测试；本地无法验证的部分必须明确写“未验证”，不得声称已验证。
- 禁止为通过测试而弱化断言。
- 最终交付前必须做：core 编译与 Catch2 测试（可用工具链）、QML 静态扫描/括号配平、qrc 与磁盘一致性、AI/旧动态权重/bat+ps1 残留扫描。

### 1.4 幻觉自查
- API 名必须能在仓库现有代码找到出处；不写 Qt5 风格（`QRegExp`、旧迭代）。
- 不造伪需求（不加 ORM、不换存储引擎）；不重复造轮子。
- 数据流改动同轮给 C++ 与 QML 两端补丁，并列出信号/NOTIFY/注册点。
- 禁止 rebase / force push / 删历史 / 改已推 tag；commit 尾缀 `[AI-generated]`。

## 2. 进度

- V1.2.8（本轮）已完成（代码与文档；Windows/CI 实机验证待发布时执行）：
  - 视觉「墨玉金签」全面重构、新图标、新音效、新结果贺卡、名单/关于/工具/设置等升级；
  - 移除全部 AI（图片导入/OCR、API 设置、动态权重、颁奖词、函数生成、诊断弹窗）；
  - 抽奖核心整数权重/前缀和/策略模式/审计/事务重构；
  - 存储 WAL+NORMAL+PRAGMA、`config.json` 分离、`BEGIN IMMEDIATE`、防连抽持久化、历史保留策略；
  - 删除 `.bat` + `.ps1` 防还原脚本与首页系统盘警示；
  - 工具页计算器横线移除、函数固定画布、希沃风倒计时；
  - 版本 1.2.8；构建与验证结果见 `V1.2.8-更新说明.md`。
- 本地验证：core 110 cases / 618,481 assertions、storage 10 cases / 77 assertions、backend 6 cases / 169 assertions 全过；QML 24 个文件在 Qt 6.8.3 离屏整壳 0 运行时警告；qrc 29 条一致；详见 `V1.2.8-更新说明.md`。
- 已知限制：
  - 函数图像阶跃函数跳变阈值法在极端参数下仍可能漏断；固定画布下不提供缩放/平移；
  - 本地无 Qt 6.8 C++ 工具链，未执行 Windows/CMake 全量构建与实机试听/字体目检，最终以 CI 与 Windows 验收为准；
  - SQLite 备份不包含 `config.json`（设置用 JSON 备份迁移）；
  - 名单 >1000 人时审计只保存权重摘要，不保存完整权重快照。
