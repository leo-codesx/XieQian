# 撷签 XieQian · 全项目代码体检与重构方案报告

> **历史文档（V1.2.6 基线）**：其中涉及的 AI、动态权重、`.bat`+`.ps1` 防还原启动体系均已在 V1.2.8 按用户要求移除；当前事实以 `README.md`、`AGENTS.md` 与 `V1.2.8-更新说明.md` 为准。

> 版本基线：1.2.6（C++20 + Qt 6.8 / QML）
> 执行方式：只读体检 → 统一施工 → 静态自检。按红线要求**未执行任何编译、打包、Git 命令**，
> 所有结论均来自源码通读与脚本化静态检查（括号/引号平衡、qrc 完整性、跨文件引用扫描），
> 因此本报告不代表“已通过 CI”，最终仍需在你的构建机上跑一次 `cmake --build` + `ctest`。

---

## 0. 体检结论（先纠正三个前提）

现有仓库已经过 R0–R12 多轮治理，**并不是“满是坏代码”的初始状态**。逐项核对后：

| 用户判断 | 实际体检结果 | 处理 |
|---|---|---|
| `DrawSettingsDialog` 是弃用的旧弹窗 | **判断有误**。它是首页右上角「抽奖规则 · N 人 · 策略」按钮的唯一落点，承载 `updateDrawSettings()`，且配置持久化。删除会直接废掉抽奖人数/策略设置 | **保留**，只做视觉与死代码清理 |
| 动态权重不生效 | 核心公式 `core::dynamicWeight` 与 `DrawEngine` 已存在，但抽奖时是「改写副本 weight 再走 Weighted」的隐式路径，且权重数组没有显式传给引擎，属于“能跑但脆弱” | **重构为显式权重快照**（见 §2） |
| 网络请求卡死 | `AiManager` 已有 `QNetworkInformation` + `transferTimeout`，但检查点在 `postChat` 末段：OCR 会先读盘并做最多 12 MB 的 base64 才报断网；且 OCR 共享状态在重入检查之前被改写，存在“名单/成绩单串图”的真实 Bug | **前置拦截 + 入口闸门 + OCR 状态顺序修正**（见 §3） |
| 安装包失败 | `installer.iss` 已无 Win32 Hack，`WizardStyle=modern` 也已在。真正风险是：受限账户强制 admin 安装、运行中的旧 exe 占用文件、以及仓库里残留的定制向导 BMP 死资源 | **加固安装器 + 清理死资源**（见 §5） |

另外发现并修复的真实缺陷（审计阶段确认）：

1. `ToolsPage.qml` 尾部 `StackLayout`/`pageContent` 的花括号闭合已校正（缺一层闭合会导致整个页面无法解析）。
2. `CountdownTab.qml` 使用 `Window.window` 却没有 `import QtQuick.Window`，倒计时结束播放音效时可能 ReferenceError。
3. `ai_manager.cpp` 默认模型写死为 `deepseek-flash`，而默认 Base URL 指向 DeepSeek 官方接口（官方模型为 `deepseek-chat` / `deepseek-reasoner`），只填 Key 的用户必然 400。
4. 诊断窗内容可一键复制，但服务端 `error.message`、`errorString()` 未脱敏，存在 Key 回显风险。
5. 设置页 `MainButton` / 首页 `PrimaryDrawButton` 等多处主按钮按下缩放为 0.94/0.95/0.97，不统一。

---

## 1. 第一阶段：死代码清理与构建依赖

### 1.1 删除的死代码 / 死资源

| 对象 | 原因 |
|---|---|
| `src/core/placeholder.cpp` | 仅一句 `namespace xieqian::core {}`，注释还写着“抽签逻辑后续加入”，现已无意义 |
| `tests/placeholder_test.cpp` | 只断言 `__cplusplus >= 202002L` 的骨架测试，无业务价值 |
| `ui/qml/components/CardShadowBehind.qml` | 投影层改为 1px 描边后，仅 ResultCard/WelcomeDialog 在卡片背后各挂了一层完全被卡片遮住的同色描边层（纯冗余合成）。删除实例后组件成为孤儿，连同 `ui/qml.qrc` 登记一并移除 |
| `assets/ui/*.bmp`（8 个） | `btn-back/btn-close/btn-finish/btn-install/btn-next/logo-128/progress-fill/progress-track`，是早期“定制向导皮肤”遗留，安装器与 qrc 均未引用 |
| `assets/wizard-large*.bmp`、`assets/wizard-small*.bmp`（4 个） | 安装器未设置 `WizardImageFile`，这些图从未进入安装包 |
| `AiErrorInfo::failed()` | 全仓零调用的死接口 |
| `WheelItem.spinning` | 只读属性，全仓零引用 |
| `ToolsPage.modeTimer` | 未使用属性（模式索引由 `ToolSegment.selected` 驱动） |
| HomePage 按钮投影 Rectangle、`HistoryPage.cardMouse`、`AboutPage.CardShadowLight`、`ResultCard.rows`、`ResultCard.buttonShadowSource` | 投影层/无 handler 的 MouseArea/零引用属性，均为死代码 |
| `AddPage` 两处重复的输入框背景 Rectangle | 抽成 `component FieldBackground`，删掉 44 行重复实现 |

**明确保留**（都在被实例化，不是死代码）：
`DrawSettingsDialog`、`WelcomeDialog`、`DiagnosisDialog`、`AiKeyDialog`、`ResultCard`、`CardShadow`、
`IosSwitch`、`PageHeader`、`GroupedList`、`ListRow`、`PrimaryButton`、`MathKeypad`、`CountdownTab`。

### 1.2 CMake 依赖收口（`CMakeLists.txt`）

- 必需模块一次查全：`Quick / QuickControls2 / Qml / Widgets / Multimedia / Network / Sql / Concurrent`；
  `Core5Compat` 保持 `OPTIONAL_COMPONENTS`（有则启用 GBK 的 QTextCodec，无则回落 Win32 代码页）。
  逐项核对后**没有可再删的 Qt 模块**：Multimedia 用于 `Main.qml` 的 `SoundEffect`，Widgets 用于
  `QApplication/QFileDialog/QMessageBox`，Concurrent 用于名单解析与启动 quick_check，Sql/Network 为存储与 AI 必需。
- 关掉本项目不存在的 `AUTOUIC`（无 `.ui` 文件），保留 `AUTOMOC/AUTORCC`。
- `GLOB_RECURSE` 全部加 `CONFIGURE_DEPENDS`，增删源文件不再需要手动重跑 cmake。
- `find_package(Catch2 3 REQUIRED)` 移入 `if(BUILD_TESTING)`：**发布构建不再强制依赖 Catch2**，
  `include(CTest)` 统一管理测试开关。
- 版本号单点化：`project(XieQian VERSION 1.2.6)` → `XIEQIAN_APP_VERSION` 编译宏 → `main.cpp`
  调用 `setApplicationVersion()`，不再出现“CMake 改版本、main.cpp 忘改”的漂移。
- 无用的 `Qt6::Core5Compat` 分支保持“检测到才链接”，不影响无 qt5compat 的构建机。

---

## 2. 第二阶段：动态权重与抽奖「绝对闭环」

### 2.1 问题定位

旧实现两条路径（`drawWinner` / `drawMultipleWinners`）各自复制了一份逻辑：动态权重开着时，
把 `effectiveWeight` 写进 `Participant.weight` 副本，再交给 `DrawEngine::draw(..., Weighted)`，
依赖引擎“没有显式权重时读 participant.weight”的隐式约定。风险：

- 两条路径复制粘贴，任何一条改动都容易漏；
- 引擎侧 `dynamicWeights_` 若被误开，会二次衰减；
- “快照携带 effectiveWeight”只体现在被改写的字段里，无法独立验证权重数组。

### 2.2 修复后的唯一链路

```
drawWinner()/drawMultipleWinners()
  └─ buildDrawSnapshot(weights)            // 1. 复制 enabledParticipants()
       ├─ 动态权重关：原样返回
       └─ 动态权重开：遍历快照，effective = core::dynamicWeight(p)
                      （base * exp(-drawCount/3) * max(0.1, 1-streak*0.2)）
                      写回 p.weight（快照携带 effectiveWeight）
                      同时输出与快照一一对应的 weights[]（供引擎显式采样）
  └─ dynamicWeights ? DrawEngine::drawWithWeights(snapshot, N, weights)
                    : DrawEngine::draw(snapshot, N, drawStrategy_)
  └─ recordDraw(winners)
       ├─ Roster::recordWins(ids)：中签者 drawCount+1、streak+1；其余人 streak=0
       ├─ saveState()（220ms 防抖，退出时 flushState 兜底）
       └─ emit historyUpdated(); emit rosterUpdated();
```

- 公式只来自 `core::roster.cpp` 的 `dynamicWeight()` 一处，`BackendBridge::calculateEffectiveWeight()`
  只是代理，QML 与抽奖共用同一结果。
- `DrawEngine::drawWithWeights()` 内部会过滤非法/负权重，并对“总权重为 0”（全部衰减到 0）做等概率兜底，
  不会出现轮盘永远抽不出人。
- `applyScoreWeights()` 顺带修了一个静默 Bug：成绩单一个人都没匹配上时，旧代码会把全员权重改成最低档再返回 0；
  现在先算目标值、确认至少一人匹配后才整体落盘。

### 2.3 QML 端一致性

- `WheelItem.qml` 的扇区宽度继续**只**通过 `backendBridge.getEffectiveWeight(id)` 获取，
  不读原始 `weight`；快照缺失时才用传入权重兜底。
- `HomePage.qml` 监听 `rosterUpdated` → `refreshRosterOptions()`；抽奖进行中（转盘旋转）时设置
  `rosterRefreshPending`，等旋转结束再刷新，保证「指针落点」与「盘面几何」来自同一份开奖前快照；
  `finishDraw()` 结束后再强制 `wheelItem.requestWeightsRefresh()`，中奖者扇区立即变窄。
- `onDrawSettingsChanged` / `onDynamicWeightsChanged` 同样触发重绘，切策略后扇区马上变化。

---

## 3. 第三阶段：网络、单实例与稳定性

### 3.1 单实例防卡死（`main.cpp`）

原实现的三个隐患：激活通道在数据库初始化**之后**才 `listen`；唤醒只试一次；Windows 前台锁会让
`requestActivate()` 被系统降级。

修复：

1. **激活通道前移**：拿到 `QLockFile` 后立刻创建 `QLocalServer`，再初始化 `BackendBridge`。
   第二个实例在主实例建库的几百毫秒内启动也能连上，不再静默退出。
2. **重试唤醒**：次实例以 120ms 间隔最多尝试 5 次连接；先 `AllowSetForegroundWindow(ASFW_ANY)`
   放弃前台权，允许主实例真正抢焦点。
3. **窗口找回**：保留“最大化”状态（只摘 `Minimized` 位，不无脑 `showNormal`），`show → raise →
   requestActivate`，Windows 再走 `ShowWindow(SW_RESTORE)` + `SetWindowPos(HWND_TOP)` +
   `BringWindowToTop` + `SetForegroundWindow` 兜底，80ms 后补一次 raise。
4. **启动期请求排队**：窗口还没加载完时先记 `activationPending`，`engine.load()` 后补做，
   socket 回调只投递事件（`QTimer::singleShot(0, ...)`），不在回调里嵌套处理窗口事件。
5. **活进程但无响应**：不再静默 return，弹「撷签已在运行，但主窗口暂时没有响应」提示。

### 3.2 网络前置拦截（`main.cpp` + `AiManager`）

- `main.cpp` 启动即 `QNetworkInformation::loadDefaultBackend()`，把可达性后端装好，并连接
  `reachabilityChanged` 打日志（Online/Disconnected/Local/Site/Unknown），让 AI 请求在任何一次
  点击前都能同步读到状态。
- `AiManager` 四个入口（颁奖词、名单 OCR、成绩单 OCR、函数生成）统一顺序：
  **网络 → 是否已有在途请求 → Key → 读图/base64**。断网直接返回「当前无网络连接，请检查网络后重试」，
  连图片都不读，不再等 DNS / 60s 超时。
- `postChat()` 保留第二道网络检查（防御性），并继续使用 `setTransferTimeout`。
- OCR 共享状态顺序修正：`ocrImageUrl_ / ocrCategory_ / ocrFirstPass_ / ocrSecondPass_` **只在通过入口闸门后**
  才清空/改写，杜绝名单 OCR 三步链路中途被成绩单 OCR 覆盖图片。
- 诊断安全：新增 `sanitizeSensitiveText()`，对 `sk-*`、`Bearer <token>`、`api_key/token/authorization: xxx`
  统一掩码；`maskedBody` 改为“先脱敏再截断”；`errorString()` 与 200 响应里的 `error.message` 也过同一层，
  诊断窗复制出去不再带凭据。
- 默认模型改为 `deepseek-chat`（设置页占位符同步）；用户粘贴带 `Bearer ` 前缀或换行的 Key 会被清洗。
- `endpointUrl()` 改用 `QUrl` 操作 path，保留 `?api-version=...` 等查询参数，不再把
  `/v1/chat/completions` 拼进 query。

### 3.3 数据库防损坏（`BackendBridge` / `storage_recovery`）

现有链路（WAL + synchronous=FULL + 独立连接后台 `quick_check`、`user_version` 事务化迁移、
`wal_checkpoint(TRUNCATE)` 后时间戳隔离、数据目录四级回退）经体检确认可用，保持不动，新增：

- 损坏隔离时额外复制一份固定名 **`data.db.bak`**（在带时间戳的 `data_corrupted_<ts>.db` 之外），
  满足“打不开就留 .bak 再重建”的运维诉求；复制失败不阻断重建。
- 说明：隔离文件名仍保留时间戳，而不是只留单个 `.bak`——机房机器反复损坏时，单份 `.bak` 会被下一次覆盖，
  时间戳版本才留得住现场。

---

## 4. 第四阶段：视觉与流畅度

### 4.1 渲染减负

- 全局 `MultiEffect` 从 **18 处清零**（`grep -rn "MultiEffect" ui/qml` → 0）。所有卡片/弹窗/按钮投影改为
  **1px 发丝描边 + 纯色/渐变底**；`import QtQuick.Effects` 全部移除。
- `CardShadow.qml` 重写为“同色底 + 1px hairline 描边层”（保持组件名与调用方接口不变）；
  `CardShadowBehind.qml` 因两处实例均已改为卡片自绘描边而成为孤儿，已删除并从 qrc 注销。
- 3 个 `ListView`（名单/历史/开发者名单）全部带 `clip: true` + `cacheBuffer: 2000`；
  4 个 `Flickable` 全部 `clip: true`。
- 首页舞台、结果贺卡、欢迎卡、删除确认弹窗均不再叠合成层。

### 4.2 iOS 风格落地

- `Theme.radiusCard = 16`、纯白 `Theme.surface` 卡片：设置页、名单页、历史页、关于页、开发者页统一。
- 组内分割线统一 1px `Theme.separator`（`ListRow` 左侧留白统一到 `Theme.separatorInset = 18`）。
- 所有主按钮/对话框主操作按钮按下 `scale: 0.96` + `NumberAnimation(durationFast, OutCubic)`：
  首页「开始抽奖」、设置页主按钮、AddPage 的导入/图片导入/确定、ToolsPage 的绘制/AI 生成、ResultCard
  的关闭/继续抽奖、各弹窗确定按钮等。
- 计算器按键 0.94、分段标签 0.95 属于工具型控件手感，保留未强行统一（非“主按钮”）。

### 4.3 顺手修掉的 QML 缺陷

- `ToolsPage.qml` 补全缺失的 `StackLayout` 闭合花括号（原文件无法解析）。
- `CountdownTab.qml` 补 `import QtQuick.Window`（`Window.window.playWin()` 依赖）。
- `AddPage.qml` 抽出 `FieldBackground` 内联组件，删除两段完全重复的输入框背景。
- `WheelItem.spinning`、`ToolsPage.modeTimer` 等零引用声明删除。

---

## 5. 第五阶段：安装包修复（`installer.iss`）

- 确认并保持 **标准 `WizardStyle=modern`**，无任何窗口子类化/消息钩子/Win32 样式改写；
  纯白背景只通过 `WizardForm.*.Color := clWhite` 完成。
- 新增安装健壮性：
  - `PrivilegesRequiredOverridesAllowed=dialog`：默认管理员装到 Program Files，受限账户可在向导里
    改为“仅为我安装”，机房无管理员权限时不再直接失败；
  - `CloseApplications=yes` + `RestartApplications=no`：升级时先请求关闭正在运行的撷签，避免 exe 被占用；
  - `SetupLogging=yes`、`UsePreviousAppDir=yes`、`UninstallDisplayName`；
  - `[Files]` 加 `Excludes: "*.pdb,*.ilk,*.exp,*.lib"`，部署目录里混入调试文件也不会进安装包。
- 保留「选择数据存储位置」页与还原卡提示（写 `HKCU\Software\XieQian\DataPath`）；
  卸载仍不删除用户数据。
- 删除仓库中 12 个未引用的向导皮肤 BMP（见 §1.1）。

---

## 6. 修改文件清单

### 修改（26）

**构建 / 安装**
- `CMakeLists.txt`
- `installer.iss`
- `ui/qml.qrc`

**C++**
- `src/ui/main.cpp`
- `src/ui/backend_bridge.h`
- `src/ui/backend_bridge.cpp`
- `src/ui/ai_manager.h`
- `src/ui/ai_manager.cpp`

**QML 组件**
- `ui/qml/components/CardShadow.qml`
- `ui/qml/components/PrimaryButton.qml`
- `ui/qml/components/ResultCard.qml`
- `ui/qml/components/WelcomeDialog.qml`
- `ui/qml/components/AiKeyDialog.qml`
- `ui/qml/components/DrawSettingsDialog.qml`
- `ui/qml/components/IosSwitch.qml`
- `ui/qml/components/CountdownTab.qml`
- `ui/qml/components/ListRow.qml`
- `ui/qml/components/WheelItem.qml`

**QML 页面**
- `ui/qml/pages/HomePage.qml`
- `ui/qml/pages/SettingsPage.qml`
- `ui/qml/pages/RosterPage.qml`
- `ui/qml/pages/HistoryPage.qml`
- `ui/qml/pages/AboutPage.qml`
- `ui/qml/pages/DeveloperPage.qml`
- `ui/qml/pages/AddPage.qml`
- `ui/qml/pages/ToolsPage.qml`

### 删除（15）
- `src/core/placeholder.cpp`
- `tests/placeholder_test.cpp`
- `ui/qml/components/CardShadowBehind.qml`
- `assets/ui/btn-back.bmp`、`btn-close.bmp`、`btn-finish.bmp`、`btn-install.bmp`、`btn-next.bmp`、
  `logo-128.bmp`、`progress-fill.bmp`、`progress-track.bmp`
- `assets/wizard-large.bmp`、`wizard-large-2x.bmp`、`wizard-small.bmp`、`wizard-small-2x.bmp`

### 新增
- `REFACTOR_REPORT.md`（本报告）

---

## 7. 静态验收结果（未编译）

| 检查项 | 结果 |
|---|---|
| `grep -rn "MultiEffect\|QtQuick.Effects\|layer.effect\|layer.enabled" ui/qml` | 0 命中 |
| `grep -rn "sk-"`（排除脱敏正则） | 0 命中，无内置 Key |
| QML 全部文件 `{}` / `()` / `[]` 平衡（去字符串/注释后） | 通过 |
| C++ 改动文件 `{}` / `()` 平衡 | 通过 |
| `ui/qml.qrc` 登记项与磁盘文件一一对应 | 30 项，0 缺失、0 未登记 |
| 删除对象残留引用扫描 | 全部 0 引用 |
| `ListView` 的 `clip` / `cacheBuffer` | 3/3 全部具备 |
| 主按钮按压缩放 | 24 处 `0.96`，覆盖所有主操作 |

## 8. 已知未处理（建议下一轮）

1. **测试覆盖**：`tests/` 只编 `storage_recovery.cpp`，`text_decoder.cpp` 不在测试目标里；
   BOM/UTF-16/GBK/Latin-1 编码回退链零测试，`parseFile` 与生产实际使用的 `parseText` 也不同路径。
2. **OCR 图片体积**：12 MB 上限经 base64 后每步重建 ~16 MB JSON，峰值内存与 60s 超时风险仍在，
   建议降到 4–6 MB 或先 `QImage` 缩放重编码。
3. **AI 无取消**：OCR 三步最长 180s，期间其它 AI 入口只提示“请求进行中”，可考虑加 `abort()` 取消。
4. **备份一致性**：`exportData()` 只导出 JSON（不含 Key），但还原对话框宣称支持 `*.db`；
   直接还原 `data.db` 会把 Config 表里的 Key 一起带回，建议在 UI 上明确标注。
5. **统计型测试**依赖固定种子分布，换标准库/编译器可能翻车，建议放宽阈值或注入 RNG。
