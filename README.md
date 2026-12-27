# 撷签（XieQian）

![Windows Build](https://github.com/leo-codesx/XieQian/actions/workflows/build.yml/badge.svg?branch=main)

面向教育场景的现代离线抽奖系统，基于 C++20 与 Qt 6 构建，适用于课堂提问、活动抽签与名单管理等场景。

## 项目简介

撷签取“撷取签文”之意。抽奖、名单、历史、祈愿与教学工具全部离线运行，不包含任何 AI 或联网功能。v1.3.0 在「墨玉金签」的信任感之上，升级为 **iOS 现代艺术 / Liquid Glass** 视觉与物理弹簧动效，并新增独立的 **「撷光祈愿」原神式抽卡模式**；同时对渲染、SQLite 写入与启动链路做了系统性优化。

## 核心特性

- **大转盘抽签**：支持一次抽 1–10 人，等概率、防连抽（NoRepeat）与加权三种策略。转盘扇区宽度与后端抽奖共用同一份整数权重，所见概率即真实概率。
- **概率自洽**：权重以 64 位整数（千分位，`1000 = 1.0`）存储和计算；抽奖先构建前缀和，再用 `lower_bound` 定位随机区间，全程无浮点累加与取模偏差。随机数来自操作系统熵源（`QRandomGenerator::system()`），每次抽样记录随机值、总权重与权重快照/摘要，可追溯、可复现。
- **策略与事务**：等概率、防连抽、加权实现为可插拔策略对象；一次抽奖的**中奖历史 + 防连抽状态 + 审计字段**在同一个 `BEGIN IMMEDIATE` 事务内提交，失败整体回滚。防连抽的已中签集合持久化在 `round_state` 表中，重启后语义不漂移。
- **撷光祈愿（原神式抽卡）**：独立于转盘 / 名单 / 历史的祈愿模式。5★ 基础 0.6%、第 74 抽起软保底每抽 +6%、90 抽硬保底；4★ 基础 5.1%、10 抽硬保底；大保底与捕获明光（连歪两次概率触发、三次必触发）独立计数。保底状态与记录持久化在 `genshin_pity` / `genshin_history`，重启不丢；支持单抽、十连快速预览、十连完整逐抽、捕获明光专属演出、跳过、三档画质与减少动效。
- **名单管理**：CSV / TXT 批量导入（自动识别 UTF-8 / UTF-16 / GBK 等编码）、启用/停用、权重显示与概览、搜索筛选、删除确认；同名同（或缺失）学号自动去重；超大名单使用动态列表缓存。
- **自定义转盘**：手动创建 2–200 个选项的专属转盘，可持久化切换、右键/长按删除；抽取同样由后端系统随机源完成并写入历史。
- **历史与审计**：历史记录按时间倒序展示，支持异步加载与清空；每条记录保存策略、随机值、总权重、中奖权重与权重快照（名单超过 1000 人时只存 SHA-256 摘要，避免库体积膨胀），默认保留最近 10000 条。
- **教学工具**：高级计算器（括号、乘方、三角与对数，精确分数 + 近似值）、函数图像（直角坐标 / 参数方程 / 隐式方程，极点断线、自动适配、固定画布防止拖丢）、倒计时（大号环形进度、预设与自定义时长，仿希沃白板风格；单调时钟计时，切页/最小化不漂移，结束播放提示音）。
- **数据存储**：业务数据存于单文件 SQLite `data.db`（WAL + `synchronous=NORMAL` + `busy_timeout=5000` + 页缓存/内存临时表/内存映射）；设置独立存于 `config.json`（原子写入）；启动自检数据库，损坏时隔离旧库并重建；支持 JSON 全量备份与 SQLite 备份恢复。Schema v4 新增祈愿表并支持 v1/v2/v3 原地迁移。
- **流畅性与稳定性**：QML 通过 `qt_add_qml_module` + `qmlcachegen` 预编译；转盘 / 祈愿动画期间冻结非必要落盘与 WAL checkpoint；按 50 次写事务与 8MB 阈值分级执行 `PASSIVE` / `FULL` / `TRUNCATE`；历史转换、名单解析与启动 `quick_check` 放入工作线程；列表动态 `cacheBuffer`；RSS 监控与 QML 组件缓存回收；Release 启用 O2/O3、`QT_NO_DEBUG_OUTPUT` 与 LTO；Windows 优先 Direct3D 11、线程化渲染循环。
- **视觉与交互**：v1.3.0 采用浅色画布 + 悬浮玻璃层 + 青玉/鎏金品牌色；自定义物理弹簧 `SpringValue`（可中断、保留动量）驱动按钮、开关、分段控件、导航与页面转场；新增 `GlassPanel`、`SegmentedControl` 与整套祈愿舞台 / 签卡 / 流星 / 光柱 / 明光组件；保留深色「签运舞台」作为内容层，音效/动效可关闭，重复启动会唤醒已运行窗口。

## 技术栈

| 层面 | 选型 |
| --- | --- |
| 语言 | C++20 |
| UI | Qt 6.8（Qt Quick / Quick Controls 2；最低 Qt 6.5），QML 预编译 |
| 构建 | CMake 3.20+（`qt_add_qml_module` + `qmlcachegen` + `AUTORCC`） |
| 存储 | Qt SQL（SQLite，WAL 事务存储）+ JSON 配置 |
| 测试 | Catch2 v3（core / storage / backend） |
| 持续集成 | GitHub Actions（windows-latest） |
| 安装包 | Inno Setup |

## 数据与备份说明

- 业务数据：`data.db`（名单、历史、防连抽状态、审计字段、祈愿保底与记录）；设置：`config.json`（含祈愿模式、画质、捕获明光、十连完整演出等偏好）。
- 设置 → 数据管理 → **备份数据** 导出 JSON 全量备份（含名单、历史、审计字段、设置、自定义转盘、祈愿保底与记录）；**恢复数据** 支持 JSON 备份（数据 + 设置）或 SQLite 备份（仅业务数据，设置以当前 `config.json` 为准）。
- 恢复 JSON 备份失败时会自动把旧 `config.json` 放回原位，不会出现“数据回滚、设置却被覆盖”的半恢复状态。
- 转盘历史保留最近 10000 条；祈愿记录数据库保留最近 1000 条、页面展示最近 100 条；超出部分自动裁剪，无需手动维护。
- 旧版 V1.2.8 的 JSON 备份仍可恢复；缺少祈愿字段时使用默认值（祈愿模式开启、明光开启、保底清零）。

## 构建与运行

云端构建由 GitHub Actions 完成：安装 Qt 6.8.3（MSVC 2022 64 位）与 Catch2，执行 CMake Release 配置与编译，运行 ctest，随后用 windeployqt 收集运行时依赖，最后通过 Inno Setup 生成安装包并上传构建产物。

在本机构建需要 CMake 3.20+、Qt 6.8（含 Multimedia、Sql、Concurrent 模块；安装 qt5compat 可使用 QTextCodec 的 GBK 解码，缺失时自动回退 Windows 代码页）、MSVC 2022 与 Catch2 v3：

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
ctest -C Release --test-dir build --output-on-failure
```

QML 文件无需再逐条登记 qrc：`ui/` 下全部 `*.qml` / `*.js` 由 `qt_add_qml_module` 自动收集并预编译，`ui/resources.qrc` 只保留图标、音效等非 QML 资源。新增 QML 后重新配置（或让 `CONFIGURE_DEPENDS` 触发）即可。

推送 `v*` 格式的 tag 会触发自动发布，GitHub Release 附带安装包 `XieQian-Setup-<version>.exe` 与免安装压缩包 `XieQian-Windows.zip`。

## 开源协议

本项目采用 [MIT License](LICENSE) 发布，Copyright (c) 2026 leo-codesx。
