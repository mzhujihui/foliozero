# FolioZero

**看得懂内容，摸不到像素（Understands Content, Never Touches Pixels）—— 基于 AG-UI 1.0 与 A2UI 1.0 的隐私优先 iOS SwiftUI 暗房杂志相册参考实现**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![Live Protocol Inspector](https://img.shields.io/badge/Live_Inspector-GitHub_Pages-0A0A0B?style=flat&logo=githubpages)](https://mzhujihui.github.io/foliozero/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

[在线协议回放台（Live Inspector）](https://mzhujihui.github.io/foliozero/) · [English](./README.md) · [ADR-001: 协议与隐私边界](./docs/ADR-001-protocol-and-privacy.md) · [ADR-002: Local-First 与原地重排](./docs/ADR-002-local-first-and-patch-in-place.md)

---

FolioZero 是一套隐私优先的杂志画册策展与暗房协议参考实现：**在 0 字节原图、0 精确 GPS 坐标离开设备的前提下**，把一次城市漫步的照片整理成克制、有光影节奏的杂志画册，并提供可撤销的确定性同组调色同步。

所有视觉美学评分、连拍/糊片预筛、主色调色卡与主体显著框提取均在端侧完成；云端或可插拔智能体仅接收经用户确认的脱敏语义 JSON 摘要（约 3.4 KB），通过标准 **AG-UI 1.0** 流式推送叙事与 **A2UI v1.0** 杂志排版描述；而高帧率交互调色、阻尼计算与夜景/人像保护则全部由端侧确定性引擎执行。

---

## 系统架构

```text
+-----------------------------------------------------------------------------------+
|                           iOS 客户端 / 本地环境（Local-First）                      |
|                                                                                   |
|  PhotosPicker（用户主动挑选素材，不索取无边界全库后台权限）                             |
|        |                                                                          |
|        v                                                                          |
|  端侧 Vision / CoreImage 语义提取管线                                               |
|   - 美学与清晰度预筛（自动折叠连拍重复帧与运动模糊帧）                                  |
|   - 提取 5 色主色卡、显著主体框、场景分类（daylight / golden_hour / night_scene 等）  |
|   - 生成不透明句柄：asset://<tripId>/<frameId>（0 字节原图、0 精确 GPS）              |
|        |                                                                          |
|        v                                                                          |
|  宿主安全外壳：PrivacyAuditSheet（显式勾选 userConfirmedAudit: true）                |
|        |   仅外发脱敏语义摘要 JSON（~3.4 KB · 0 B 原图 · 0 精确经纬度）                |
+--------|--------------------------------------------------------------------------+
         |
         |  AG-UI 1.0 端云可互换智能体接缝（云端 BYOK / 离线回放 / 端侧小模型）
         |   - 下行 SSE：RUN_STARTED, TEXT_MESSAGE_*, STATE_SNAPSHOT,
         |               STATE_DELTA (RFC 6902), CUSTOM, RUN_FINISHED
         |   - 上行 POST：仅发离散 userAction（禁止全量 sendDataModel 回传）
         v
+-----------------------------------------------------------------------------------+
|                      策展智能体 / 参考服务端（apps/server）                          |
|   - 零原图隐私防火墙（拦截 Base64/原图、GPS 经纬度、PII/原始 OCR、本地文件路径）         |
|   - 杂志叙事与版式策展（默认零 Key FakeCurator，支持 BYOK 接入主流模型）                 |
|   - 确定性 A2UI v1.0 投影器（foliozero.editorial.v1，7 个杂志积木）                   |
|   - 标准 Streamable HTTP MCP 出口（POST /mcp，JSON-RPC 2.0）                        |
+--------|--------------------------------------------------------------------------+
         |
         |  CUSTOM ("foliozero.a2ui.v1"): createSurface / updateDataModel /
         |                                updateComponents / deleteSurface
         v
+-----------------------------------------------------------------------------------+
|                     A2UI v1.0 杂志画布 & 端侧暗房确定性引擎                          |
|   - 杂志排版积木（7 个）：HeroSpread, SplitSpread, FilmStrip, PaletteStrip,         |
|                          EditorialNote, GradeStrategyCard, SectionDivider         |
|   - 宿主独占外壳（5 个，严禁进入模型 Catalog）：PrivacyAuditSheet,                   |
|     DarkroomGradingDeck, StrategySuggestionBar, LocalCullBasket, FallbackErrorCard|
|   - 端侧确定性调色引擎（grading-engine.mjs / CoreImage）：                           |
|     60/120Hz ProMotion 实时预览、日景/黄金时刻阻尼同步（×0.85）、                      |
|     自动排除夜景与人像、原子撤销快照（Atomic Undo Snapshot）                          |
+-----------------------------------------------------------------------------------+
```

---

## 核心设计原则

1. **看得懂内容，摸不到像素（协议层零原图防火墙）**
   - 所有外发载荷严格受 [`spec/privacy-payload.schema.json`](./spec/privacy-payload.schema.json) 约束。
   - 协议层与发送/接收双端确定性拦截原始图片字节、`data:image/`、Base64 片段、原始 GPS 经纬度键（`lat`/`lng`/`latitude`/`longitude`/`gps`/`coordinates`）、敏感 PII / 原始 OCR 键及本地文件路径。
   - 外发仅允许不透明 `asset://<tripId>/<frameId>` 句柄、相对站点标签（如 `Stop 01 · Morning Stone Alley`）与粗粒度时间桶（`07:30-08:00`），且必须携带 `userConfirmedAudit: true`。

2. **严格对齐官方 AG-UI 1.0 × A2UI v1.0 契约**
   - 下行 SSE 采用官方 AG-UI 1.0 事件集（可选整型毫秒 `timestamp`、RFC 6902 `STATE_DELTA.delta`、严格 1-based 连续 `seq` 跳号检测 `SEQ_GAP_DETECTED`）。
   - A2UI v1.0 官方信封（`createSurface` / `updateComponents` / `updateDataModel` / `deleteSurface`）统一封装在 `CUSTOM` 事件的 `foliozero.a2ui.v1` 命名空间内，显式禁止废弃旧信封与全量 `sendDataModel` 回传。
   - **宿主外壳绝对隔离**：5 个安全与暗房交互外壳组件永久排除在模型 Catalog 之外，任何越权伪造或未知组件（如任意 HTML/WebView）立即触发确定性 `FallbackErrorCard`。

3. **云端只出策略，端侧确定性算像素（零 LLM 算术幻觉）**
   - 大模型只负责策展顺序、版式密度与编辑文案；绝不让大模型算像素或凭空捏造调色数值。
   - 同组调色对齐由端侧确定性引擎（[`scripts/checks/grading-engine.mjs`](./scripts/checks/grading-engine.mjs)）计算：同光影日景 `×1.00` 同步、跨光影黄金时刻 `×0.85` 阻尼衰减，**自动排除夜景（`night_scene`）与人像（`portrait`）** 以保护暗部氛围与肤色，并生成不可变撤销快照支持一键无损回滚。

4. **Patch-in-Place 原地重排与锁图保护**
   - 切换画册叙事风格（如 `editorial_classic → minimal_whitespace`）时仅下发增量补丁，不重建整个画布。
   - 用户锁定的封面主图与手调参数（如 `-650K`）在 `STATE_SNAPSHOT.lockedAssets`、服务端与客户端三重受保护，任何越权覆盖企图都会被 `LOCKED_FRAME_OVERWRITE_FORBIDDEN` 拦截。

---

## 当前状态与路线图（Status & Roadmap）

本仓库坚持 100% 诚实的工程披露，明确区分「已实现并通过 CI 验证」与「规划/进行中」的能力：

| 模块 | 能力与交付物 | 当前状态 | 说明 |
| --- | --- | --- | --- |
| **协议与契约** | 4 份 JSON Schema（`ag-ui-events`、`a2ui-catalog.v1`、`privacy-payload`、`grading-math`） | **已实现（Implemented）** | 由 `pnpm run check:spec` 自动校验 |
| **黄金剧本与混沌门禁** | Kyoto 15 帧初次编排 + 10 帧原地重排 + 13 项混沌/防火墙反例 | **已实现（Implemented）** | 零依赖门禁 + `Spec ↔ Server ↔ Swift` 三方组件注册表双向差集校验 |
| **确定性调色引擎** | `scripts/checks/grading-engine.mjs` 与 Swift `GradingEngine.swift` 同组阻尼与原子撤销 | **已实现（Implemented）** | JS/Swift 双端 1:1 一致，自动排除 `night_scene` 与 `portrait`，零网络请求 |
| **参考服务端** | Hono SSE `/v1/runs/stream`、离散动作 `/v1/runs/:runId/actions`、`/mcp` | **已实现（Implemented）** | 默认零 Key `FakeCurator`，兼容 BYOK 模型接入，支持 `stop_run` 真中断 |
| **Web 体验与协议台** | 零后端体验优先暗房主页与 AG-UI 1.0 × A2UI v1.0 协议透视台（`apps/inspector/`） | **已实现（Implemented）** | 暗房黑曜石/纸感画廊双色、交互式 `-1500K..+1500K` 色温游标刻度尺、13 项混沌自测，已上线 GitHub Pages |
| **iOS 原生端** | `apps/ios/FolioZeroKit` 与 `FolioZeroApp`（SwiftUI 暗房杂志、12 张真实混合样片含 3 张自动折叠废片、朋友圈九宫格 / 小红书 3:4 轮播 / 2048px 杂志长图三形态导出、真 `PhotosPicker`、ImageIO 三档下采样、Vision/CoreImage/`CIAreaHistogram` 台阶 1 影调特征与台阶 3 主题锚点、Metal 60/120Hz ProMotion 调色、Local-First 原子持久层） | **已实现（Implemented）** | 31 项 SwiftPM 单元测试已在 macOS CI 全绿通过，已完成模拟器与真机实测 |
| **端侧小模型接缝（台阶 2）** | Swift `VisionCaptionProvider` 可插拔协议接口（对接 FastVLM / MLX Swift 本地眼睛） | **接缝就绪 / 规划中** | 协议与默认 `NoOpVisionCaptionProvider` 已落地；可选量化权重下载规划在 v1.1（详见 ADR-002） |
| **系统扩展与写回** | iOS Share Extension 与无损 PhotoKit 相册写回 | **规划中（Planned）** | 当前尚未实现；FolioZero 导出全新 2048px 杂志成品图，永不静默删除用户系统相册照片 |

---

## 目录结构

```text
foliozero/
├── spec/                  # 单一真相源：AG-UI 1.0、A2UI v1.0 目录、隐私防火墙与调色数学 Schema
├── fixtures/
│   ├── golden/            # Kyoto 语义摘要输入、15 帧初次编排与 10 帧 Patch-in-Place 重排剧本
│   └── chaos/             # 13 项隐私、下行流与上行动作违规混沌反例
├── assets/samples/        # 12 张洁净室 35mm 混合样片（9 张跨场景精选含人像与双夜景 + 3 张真运动模糊/连拍废片）
├── scripts/checks/        # 零依赖契约门禁、确定性调色引擎与 Spec↔Server↔Swift 三方注册表双向校验
├── apps/
│   ├── ios/               # 原生 SwiftUI：FolioZeroKit（31 项单测）+ FolioZeroApp（九宫格 / 3:4 轮播 / 2048px 长图）
│   ├── server/            # Hono SSE 服务端、BYOK/Fake 策展器、隐私防火墙、原地重排与 /mcp
│   └── inspector/         # 零后端体验优先暗房主页与协议透视台（已上线 GitHub Pages）
└── docs/
    ├── ADR-001-protocol-and-privacy.md
    └── ADR-002-local-first-and-patch-in-place.md
```

---

## 快速体验与校验

### 1. 安装依赖并运行全链路门禁

```bash
pnpm install
pnpm run build:inspector
pnpm run verify
swift test --package-path apps/ios/FolioZeroKit
```

`pnpm run verify` 与 `swift test` 依次执行全仓 6 段校验：
1. `check:spec`：校验 4 份官方 Schema、Kyoto 黄金剧本、13 项混沌反例与 `Spec ↔ Server ↔ Swift CatalogRegistry.swift` 三方组件注册表。
2. `check:inspector`：校验静态体验台的 `data/scenarios.js`、`grading-engine.js` 与 4 张样片零漂移。
3. `test:checks`：确定性调色算法、原子撤销快照与协议校验器单测（10/10）。
4. `test:inspector`：回放状态机、Patch-in-Place 锁图保留、视图状态回归、零外部 CDN 与 13 项混沌拦截单测（6/6）。
5. `test:server`：TypeScript 类型检查与服务端 SSE、真实 `stop_run` 中断、原地重排与 `/mcp` 集成测试（9/9）。
6. `swift test`：原生 SwiftPM 单元测试，覆盖 12 张真实混合样片的 Vision/CoreImage/`CIAreaHistogram` 端侧分析、九宫格 / 3:4 轮播 / 2048px 长图导出、人像与双夜景自动保护、与 JS 1:1 调色对齐、`VisionCaptionProvider` 接缝与原子回滚（31/31）。

### 2. 运行原生 iOS 暗房杂志 App

```bash
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# 选择 iOS 17+ 模拟器（如 iPhone 17 Pro）按 Cmd+R，零 API Key 直接打开内置 12 张混合 35mm 样片（9 张精选 + 3 张真废片）体验。
```

### 3. 打开零后端 Web 协议回放台

直接访问在线版 **[https://mzhujihui.github.io/foliozero/](https://mzhujihui.github.io/foliozero/)**，或在本地静态预览：

```bash
python3 -m http.server 4173 --directory apps/inspector
# 浏览器打开 http://127.0.0.1:4173
```

### 4. 启动本地参考服务端（默认零 Key 模式 + `/mcp`）

```bash
pnpm run dev:server
# 默认监听 http://127.0.0.1:8787
# GET  /health
# GET  /v1/catalog
# POST /v1/runs/stream
# POST /v1/runs/:runId/actions
# GET  /v1/runs/:runId/replay.jsonl
# POST /mcp  （暴露 curate_folio 与 inspect_privacy_payload 工具）
```

---

## 架构决策文档

- [ADR-001: AG-UI 1.0 × A2UI v1.0 官方协议对齐与「看得懂内容、摸不到像素」隐私边界](./docs/ADR-001-protocol-and-privacy.md)
- [ADR-002: Local-First 本地持久化、Patch-in-Place 锁图保护、原子回滚与端云智能体接缝](./docs/ADR-002-local-first-and-patch-in-place.md)
- [Web 协议回放台使用说明](./apps/inspector/README.md)

## License

[MIT](./LICENSE)
