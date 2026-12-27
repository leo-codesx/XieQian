# 撷签 XieQian · AI 协作规范（V1.3.0 基线）

本文件是 V1.3.0 之后的工程事实与协作约束，供后续会话自动继承。
旧版 V1.2.5/V1.2.6 的 AI、动态权重、`.bat`+`.ps1` 防还原启动体系均已按用户要求移除，不要再按旧文档恢复。
V1.3.0 的三份方案原文（只读附件）与团队契约在 `/tmp/xq-v130-contract.md`；本文件只记录已落地的工程事实。

## 0. 项目事实基线（V1.3.0 已核实，禁止凭猜测覆盖）

| 项 | 事实 |
|---|---|
| 定位 | Windows 离线抽签 / 祈愿工具；转盘、名单、历史、祈愿、教学工具全部离线，无 AI、无联网、无 API Key |
| 语言/UI | C++20 + Qt 6.8（Qt Quick / Quick Controls 2；最低 Qt 6.5）；Qt 模块：Quick/QuickControls2/Qml/Widgets/Multimedia/Sql/Concurrent，可选 Core5Compat |
| 目录 | QML 在 `ui/qml/`；UI C++ 在 `src/ui/`，入口 `src/ui/main.cpp`；core 在 `src/core` + `include/xieqian` |
| QML 注册 | 已迁移到 `qt_add_qml_module(XieQian URI qml VERSION 1.0 RESOURCE_PREFIX /ui)` + `qmlcachegen`；`ui/qml/*.qml` 与 `*.js` 由 CMake glob 自动纳入（`QT_RESOURCE_ALIAS` 保持 `qrc:/ui/qml/...`）；`Theme.qml` 用 `QT_QML_SINGLETON_TYPE TRUE`；生成的 qmldir 含全部类型。`ui/qml/qmldir` 仅供源码模式 qmllint/PySide 使用。**新增 QML/JS 无需登记 qrc；新增图标/音效等非 QML 资源要登记 `ui/resources.qrc`** |
| 资源与 qrc | `ui/resources.qrc`（prefix `/ui`）只含 3 个非 QML 资源：`assets/app-icon-512.png`、`audio/spin.wav`、`audio/win.wav`；`CMAKE_AUTORCC ON` 必须保留（Qt 6.4 的 `qt_standard_project_setup()` 不会自动打开；曾因此出现运行时 `qrc:/ui/assets/...` 找不到） |
| 主题 | `ui/qml/Theme.qml` 是唯一设计系统单例（V1.3.0「iOS 现代艺术 / Liquid Glass」）：浅色画布 + 玻璃材质 + 青玉/鎏金；V1.2.8 旧 token 名全部保留；新增 `canvas/canvasElevated/glassTint/glassTintStrong/glassTintSoft/glassBorder/glassHighlight/glassShadow/goldText/shadowSoft/shadowAmbient/accentJade/accentGold/cornerRadius` 等，以及 `springResponse*/springDamping*` 预设 |
| 动效 | `ui/qml/components/SpringValue.qml`：自实现半隐式欧拉阻尼弹簧（SwiftUI `response`/`dampingFraction` 语义），中途改 target 保留 value/velocity，`FrameAnimation` 空闲停表，`reduceMotion`/`enabled=false` 直接 snap。**不使用 MultiEffect / ShaderEffect / TrailEmitter**；玻璃与光效由静态渐变/柔影/Canvas 绘制；转盘旋转保留 OutQuart 角度动画 + 弹簧落定/指针，避免停错人 |
| 共享组件 | `SpringValue`、`GlassPanel`、`SegmentedControl`；既有 `IosSwitch`、`PageHeader/GroupedList/ListRow/PrimaryButton`、`MathKeypad/CountdownTab`、`WheelItem/ResultCard/WelcomeDialog/DrawSettingsDialog/AuroraBackground`、`AppScrollBar/CardShadow` 等均保留旧接口 |
| 页面/导航 | Main 导航映射：0 首页、1 添加、2 名单、3 历史、4 工具、5 关于、6 设置、7 开发者（隐藏）、8 祈愿；侧栏顺序：主页/添加/名单/历史/工具/祈愿 + 设置/关于；祈愿项受 `genshinModeEnabled` 控制，关闭时若在祈愿页自动回主页。页面转场为 iOS 推入 + 景深微缩，`reducedMotion` 时立即切换 |
| 版本点 | `CMakeLists.txt`、`src/ui/main.cpp` 兜底宏、`installer.iss` 三处硬编码 1.3.0；AboutPage 读 `Qt.application.version` |
| 抽奖核心 | 整数权重 `Weight = int64_t`，千分位（`1000 = 1.0`，`0.1–1000`）；`DrawStrategy` 策略对象 + `RandomSource`；前缀和 + `lower_bound`；拒绝采样消除取模偏差；`QRandomGenerator::system()` 由 `src/ui/backend_bridge.cpp` 的 `QtRandomSource` 注入；core 本身不依赖 Qt |
| 动态权重 | 已彻底移除（无 `dynamicWeight`、`drawCount/streak`、`dynamicWeights`、AI 成绩单调权）；加权策略只读静态权重；转盘使用同一份 `weight` |
| 祈愿核心 | `include/xieqian/core/draw/genshin_gacha.h` + `src/core/draw/genshin_gacha.cpp`；`GenshinGachaStrategy` 独立于转盘/名单/历史；5★ 基础 0.6%、第 74 抽起 +6%、90 硬保底；4★ 基础 5.1%、10 硬保底；大保底不掷 50/50、不改连歪计数；捕获明光：连歪 c>=2 时 50% 触发、c>=3 必触发，触发后 c=1；`demoForceRadiance` 仅作用于本次第一抽、不消耗随机数；`pullMany` 夹 1..10，汇总 `maxRarity/hasFeatured/hasCapturingRadiance` |
| 祈愿桥接 | `BackendBridge`：属性 `genshinModeEnabled/capturingRadianceEnabled/genshinDemoRadiance/genshinQuality/genshinFullTenPull/pity5/pity4/guaranteedUP/radianceCounter/genshinPulls/processMemoryMb/storageMaintenanceBusy`；方法 `pullGenshinSingle/pullGenshinTen/resetGenshinPity/genshinHistory/clearGenshinHistory/setWheelSpinning/runStorageMaintenance/walSizeBytes/requestHistory`；信号 `genshinResultReady/genshinStateChanged/genshinSettingsChanged/genshinHistoryChanged/historyReady/memoryUpdated/memoryPressure/storageMaintenanceChanged` |
| 祈愿 UI | `ui/qml/pages/GenshinPage.qml`（浅色 iOS 页 + 深色星空舞台、保底/记录/快捷设置/规则弹层、再祈愿联动、写冻结成对）与 `ui/qml/components/GenshinWishOverlay.qml`（`Overlay.overlay` 托管；公开 `opened/results/pullCount/quality/motionEnabled/fullTenPull/skippable/phase/open/close/skip/closed/againRequested`）；`ui/qml/components/genshin/` 下 12 个 QML + `GenshinStyle.js`（流星/光柱/明光球/boom/光晕/卡背/卡面/大卡/小卡/网格/按钮/背景）。时间轴由 `FrameAnimation` + 墙钟时间驱动纯函数 `applyAt(t)`；单抽 3★ ~2.3s、4★ ~2.7s、5★ ~4.5s，十连快速 ≤6s、全 3★ ≤3s；完整逐抽可跳过；quality 0 自动→高、1 高、2 中、3 低（低档无拖尾/光柱/boom，仅保留颜色与翻牌）；`motionEnabled=false` 或后端动效关闭直接落结果态。**不使用 TrailEmitter/ShaderEffect/MultiEffect** |
| 祈愿持久化 | schema `user_version = 4`；新增 `genshin_pity`（单行 id=1）与 `genshin_history`（AUTOINCREMENT，含 pity5/pity4 审计）；v1/v2/v3 原地迁移，旧数据保留；祈愿事务独立于 `history`/`round_state`，失败回滚内存并 `storageWriteFailed`；内存模式保留结果不落库；DB 保留最近 1000 条，`genshinHistory()` 返回最近 100 条倒序；`resetGenshinPity()` 只清保底/大保底/明光，保留累计与记录；`clearGenshinHistory()` 只清记录 |
| 防连抽 | `drawnIds_` 内存集合 + `round_state` 表持久化；抽奖事务内写入；`resetDrawStats()` 清空；重启后保持；全部抽过时回退到已抽中者 |
| 审计 | 每次抽奖记录 `draw_batch/pick_index/strategy/random_value/total_weight/picked_weight/weight_snapshot/pool_size/pool_digest/fallback` 于 `history` 表；名单 >1000 人只存 SHA-256 摘要；默认保留最近 10000 条 |
| 存储 | SQLite 单文件 `data.db` 业务数据；`config.json` 独立配置；`PRAGMA journal_mode=WAL` + `synchronous=NORMAL` + `wal_autocheckpoint=0` + `busy_timeout=5000` + `cache_size=-32000` + `temp_store=MEMORY` + `mmap_size=256MB` + `foreign_keys=ON`；写事务走 `BEGIN IMMEDIATE`；`storage_support.*` 提供 PRAGMA/事务/WAL helper；`beginHealthCheck()` 后台 `quick_check`、主线程最多等 80ms；`stateLoaded_` 完成首次 `readState` 前 `storageReady` 保持 false，`writeState/saveState/flushState` 与抽奖/祈愿/导入/清空全部拒绝或延迟，`finishHealthCheck` 加载后补写；损坏自动隔离重建；配置在构造时预读，欢迎页不依赖 quick_check 完成时间 |
| 配置 | `config.json`（version 1，`QSaveFile` 原子写）：soundEnabled/motionEnabled/drawCount/drawStrategy/activeWheel/lastSelectedWheel/customWheels/firstRunSeen + 祈愿 `genshinModeEnabled/capturingRadianceEnabled/genshinDemoRadiance/genshinQuality/genshinFullTenPull`；旧 `Config` 表仅在首次升级时读取迁移；AI/dynamic 键直接丢弃；V1.2.8 旧配置缺省时祈愿项取默认值 |
| 数据目录 | DataPath（安装器可选写入 HKCU）→ AppData → Home → Temp；**无** `dataPathWarning`、首页系统盘横幅、`.bat`/`.ps1` 脚本、防还原快捷方式 |
| 历史保留 | 转盘历史最近 10000 条；祈愿 DB 最近 1000 条 / 页面 100 条；抽奖/祈愿/启动时裁剪；导入后按保留策略裁剪 |
| 备份 | JSON 全量备份（名单、历史含审计、防连抽状态、设置、自定义转盘、祈愿保底与记录）；SQLite 备份只恢复业务数据；JSON 恢复失败会回滚 `config.json`；损坏库隔离为 `data_corrupted_<ts>.db` + `data.db.bak` |
| 流畅性 | 每 50 次写事务 / 每 5s 轮询（WAL 有增长）排队维护：WAL ≤8MB 用 `PASSIVE`，>8MB 先 `FULL`、仍 >8MB 再 `TRUNCATE`；动画/事务期间拒绝并记 pending；`setWheelSpinning(true)` 冻结 debounce 落盘与 checkpoint，false 后补做；历史转换/名单解析/quick_check 用 `QtConcurrent` 工作线程且不触碰主线程 SQLite；RSS 15s 轮询、>300MB 发 `memoryPressure`（<280MB 重新武装），main 收到后 `engine.trimComponentCache()` |
| 列表/渲染 | `RosterPage` / `HistoryPage` ListView：`cacheBuffer` 默认 500、flick/movement 时 2000、结束回落 500；`reuseItems: true`（DeveloperPage 权重输入行除外，避免输入串台）；`layer.enabled` 全项目 0 处；无 MultiEffect/ShaderEffect；转盘/祈愿/结果卡使用 Canvas 或变换动画；Main 默认 `QSG_RENDER_LOOP=threaded`、Windows 请求 D3D11；Release `-O2`/`-O3` + `QT_NO_DEBUG_OUTPUT` + 可用时 LTO |
| 单实例 | `QLockFile` + `QLocalServer/QLocalSocket` 激活通道；Windows `SW_RESTORE`/`SetForegroundWindow` 兜底 |
| 函数图像 | 固定画布（**禁止拖拽/缩放/重置视图**）；`plotBounds` 自动适配；分段 `plotPaths`；`MathKeypad`；生长动画 `plotProgress` 由 Canvas 读取（必须 NumberAnimation） |
| 倒计时 | 希沃白板风格：大环 + 大数字 + 预设 + 自定义；单调时钟差值；结束 `playWin()` |
| 抽奖/祈愿音效 | `ui/audio/spin.wav` / `win.wav`（44.1k/16bit，已重制）；Main 通过 `SoundEffect` 暴露 `playSpin()/playWin()` 并判断 `soundEnabled`；HomePage 抽签、GenshinPage 祈愿、GenshinWishOverlay 5★ boom / 3★·4★ 翻牌复用 |
| 结果贺卡 | `ResultCard` 暖白纸卡 + 多层缎带/纸屑/金箔（12/28/24 → 10/20/16 减量）；保留 `open/close/continueDrawing`、`opened`、`closeRequested/continueRequested`；无 AI 颁奖词 |
| 工具页 | 计算器按键底部 2px 内阴影横线已删除；函数画布固定；AI 生成函数已移除；AddPage/ToolsPage 未改视觉基线（沿用 Theme token，浅色下已离屏验证可读） |
| 测试 | `tests/core/*`（8 个 .cpp，149 cases）；`tests/storage/test_storage_support.cpp`（8 cases，含 WAL/事务）；`tests/backend/test_backend_draw.cpp`（15 cases，含 v2/v3 迁移、500 抽 WAL、写冻结、异步历史、慢启动数据安全、v4 缺表、配置/备份）；`tests/backend/test_backend_genshin.cpp`（13 cases，祈愿持久化/回滚/明光/演示/备份）；全量 CMake `xieqian_tests` = **185 cases / 922,677 assertions**（两次复跑一致）；慢启动测试用 `XIEQIAN_TEST_HEALTH_DELAY_MS` 注入延迟 |
| CI | `windows-latest`，`push main`/`pull_request main`/`tags v*`；Qt 6.8.3 + Catch2 v3.16.1 → CMake Release → ctest → windeployqt → Inno Setup |
| 署名 | README 版权与徽章指向 leo-codesx；不得擅自改 |

## 1. 协作硬约束

### 1.1 上下文纪律
- 未给出文件内容前，禁止编造代码引用；一次最多索取 3 个文件。
- 判断依据只允许：本事实表、当前文件原文、实际命令输出/CI 报错原文。
- 引用不在事实表内的符号，先读文件，不得凭记忆。

### 1.2 输出纪律
- 优先锚点式补丁；新文件或彻底重构可整文件输出，但须在报告中说明。
- 新增 QML/JS 由 `qt_add_qml_module` glob 自动纳入，**无需登记 qrc**；新增图片/音效等非 QML 资源必须同轮登记 `ui/resources.qrc`。
- 不得关闭 `CMAKE_AUTORCC`；不要恢复 `ui/qml.qrc` 全量 QML 清单（已由 QML 模块替代）。
- 改动必须编译闭合：改签名同轮给调用点；改后端字段同轮改 QML；删除文件同轮清 CMake/引用。

### 1.3 验证纪律
- 有工具链时优先真实编译/测试；本地无法验证的部分必须明确写“未验证”，不得声称已验证。
- 禁止为通过测试而弱化断言；测试自身缺陷（如错误期望值、重复构造 QCoreApplication）应修测试并说明理由。
- 最终交付前必须做：core 编译与 Catch2 测试（全量 `xieqian_tests` 更佳）、CMake Release + qmlcachegen 构建、QML lint、qrc 与磁盘一致性、构建产物资源冒烟（`qrc:/ui/assets` 与音频可加载）以及 AI/旧动态权重/bat+ps1 残留扫描。
- 本地验证环境（非仓库依赖）：Qt 6.4 在 `/tmp/qtroot/usr`、工具链在 `/tmp/xq-toolchain`、Catch2 在 `/tmp/xq-toolchain/usr`；PySide6 在 `/opt/python/bin/python3`。Qt 6.4 构建需临时把 `find_package(Qt6 6.5)` 降为 6.4；生产最低仍为 6.5，CI 用 6.8.3。

### 1.4 幻觉自查
- API 名必须能在仓库现有代码找到出处；不写 Qt5 风格（`QRegExp`、旧迭代）。
- 不造伪需求（不加 ORM、不换存储引擎）；不重复造轮子。
- 数据流改动同轮给 C++ 与 QML 两端补丁，并列出信号/NOTIFY/注册点。
- 禁止 rebase / force push / 删历史 / 改已推 tag；commit 尾缀 `[AI-generated]`（本轮工作区无 `.git`，未提交）。

## 2. 进度

- V1.3.0 已完成（代码、测试、文档；Windows/CI 实机验证待发布时执行）：
  - iOS 现代艺术 / Liquid Glass 视觉与弹簧动效：Theme 新 token、SpringValue、GlassPanel、SegmentedControl、Main 浅色玻璃壳与 0–8 导航、Home/Wheel/Result/弹窗/名单/历史/关于/设置/开发者页升级；Add/Tools 保持功能不变；
  - 撷光祈愿：独立 core 策略、schema v4 持久化、BackendBridge API、GenshinPage + GenshinWishOverlay + 13 个祈愿组件（流星/颜色/蓄力/明光/光柱/boom/翻转/收束/十连网格/完整逐抽/跳过/三档画质/减少动效）；
  - 流畅性与稳定性：QML 预编译、权重去逐人查询、动态列表缓存、WAL 分级 checkpoint、写冻结、异步历史/导入/quick_check（80ms）、RSS 监控与 QML 缓存回收、Release/LTO、线程化渲染与 D3D11、AUTORCC 修复；
  - 版本 1.3.0；构建与验证结果见 `V1.3.0-更新说明.md`；预览图在 `/sdcard/Download/DSH-Go/xq-v1.3.0-preview/`。
- V1.2.8 已完成（历史基线）：墨玉金签视觉、移除全部 AI/动态权重、整数权重/审计/事务、WAL/config.json 分离、防连抽持久化、工具页升级；详见 `V1.2.8-更新说明.md`。
- 本地验证（Qt 6.4 降级工具链 + PySide6 6.12 离屏，详见 `V1.3.0-更新说明.md`）：
  - 全量 CMake `xieqian_tests`：**185 cases / 922,677 assertions，exit 0**；其中 core 149、storage 8、backend 28；
  - CMake Release + `qt_add_qml_module` + qmlcachegen 全量构建成功；构建产物离屏启动成功，图标/音频 qrc 资源可加载（无音频设备告警）；`qmlcachegen` 编译 41 个 QML + 2 个 JS；
  - QML `pyside6-qmllint` 全量 0 Error；Home 整页 0 fail / 0 GUI warning；Genshin Page/Overlay、Settings/Developer 离屏用例与整壳用例见更新说明；
  - 未验证：Windows 10/11 Qt 6.8.3 + MSVC 实机、D3D11 实机帧率、真实音频设备试听、真实 GPU 高刷/低端机帧率曲线、系统级“减少动态效果”偏好（当前只读应用内 `motionEnabled`）。
- 已知限制 / 有意偏差（勿当 bug 重报）：
  - 未引入 MultiEffect / ShaderEffect / TrailEmitter：毛玻璃用半透明渐变+高光+柔影等效，光柱/流星/明光用 Canvas 解析绘制；这是为低端 GPU 与软件渲染可控而做的方案内 fallback；
  - 转盘旋转保留 `RotationAnimation`（OutQuart 5 圈精确落点）+ 弹簧落定/指针，不用纯弹簧驱动角度，避免结果落点漂移；
  - 首页抽签仍保持“历史+防连抽+审计”单事务，不拆成两个事务；用写冻结 + WAL 分级 checkpoint 降低卡顿，原子性优先；
  - 启动健康检查为 80ms 等待 + 后台 quick_check 收口；等待期间窗口先显示，但 `storageReady` 仍为 false，写操作/抽奖/祈愿被拒绝或延迟，首次加载完成后统一放行（不是只读模式启动，也不允许以空内存回写）；
  - iOS 方案的共享元素转场/弹窗从触发点生长、hover 高光跟手、系统级减弱动效未做；当前用页面推入+景深、弹窗弹簧缩放、应用内减少动效；
  - 祈愿画质“自动”当前等同高档（不按实时帧率自动降档）；低档需用户手动选；
  - 十连“完整逐抽”为可选设置，全 3★ 约 15.7s，可随时跳过；默认快速预览 ≤6s；
  - SQLite 备份不包含 `config.json`（设置用 JSON 备份迁移）；名单 >1000 人时审计只保存权重摘要；
  - 函数图像阶跃函数跳变阈值法在极端参数下仍可能漏断；固定画布下不提供缩放/平移。
