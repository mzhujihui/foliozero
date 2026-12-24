# 零印 · FolioZero

**看得懂内容，摸不到像素（Understands Content, Never Touches Pixels）—— 不套死板模板、原图不出手机的 iOS SwiftUI 现画画报与多页画刊引擎（AG-UI 1.0 × A2UI 1.0）**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![Live Protocol Inspector](https://img.shields.io/badge/Live_Inspector-GitHub_Pages-0A0A0B?style=flat&logo=githubpages)](https://mzhujihui.github.io/foliozero/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

[在线协议回放台（Live Inspector）](https://mzhujihui.github.io/foliozero/) · [English](./README.md) · [ADR-001: 协议与隐私边界](./docs/ADR-001-protocol-and-privacy.md) · [ADR-002: Local-First 与原地重排](./docs/ADR-002-local-first-and-patch-in-place.md) · [ADR-003: 无预设原语与物理求解](./docs/ADR-003-freeform-primitives-and-physical-solver.md)

---

**零印（FolioZero）** 是一套零像素隐私优先的日常照片现画画报与多页画刊引擎：**在 0 字节原图、0 人脸/宠物坐标、0 精确 GPS 坐标离开设备的前提下**，由云端或端侧大模型不套预设模板、直接用矢量与排版原语自由创作有纸感温度的单页画报（`foliozero.artboard/1.0`，支持 3 层杂志封面级人像前景抠像景深叠字）、小红书 3:4 多页自由画刊（`foliozero.artboard-deck/1.0`）与朋友圈九宫格，并由端侧 R1–R4 物理排版约束求解器兜底防裁脸、碰撞退避与对比度可读性。

所有视觉美学评分、连拍/糊片预筛、主色调色卡与主体显著框提取均在端侧完成；云端或可插拔智能体仅接收经用户确认的脱敏语义 JSON 摘要（约 3.4 KB），通过标准 **AG-UI 1.0** 流式推送叙事与 **A2UI v1.0** 杂志排版描述；而高帧率交互调色、阻尼计算与夜景/人像保护则全部由端侧确定性引擎执行。

---

## 系统架构

```text
+-----------------------------------------------------------------------------------+
|                           iOS 客户端 / 本地环境（Local-First）                      |
|                                                                                   |
|  默认 0 相册读取权限（PhotosPicker）；开启可选本地推荐后，仅在前台本机分析元数据与缩略图，0 字节原图或图库标识离开设备 |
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
| **协议与契约** | 5 份 JSON Schema（`ag-ui-events`、`a2ui-catalog.v1`、`artboard.v1`、`privacy-payload`、`grading-math`） | **已实现（Implemented）** | 由 `pnpm run check:spec` 自动校验 |
| **黄金剧本与混沌门禁** | Kyoto 15 帧初次编排 + 10 帧原地重排 + 12 张内置画报 + 18 项混沌/防火墙反例 | **已实现（Implemented）** | 零依赖门禁 + `Spec ↔ Server ↔ Swift` 三方组件与画报图元双向差集校验 |
| **确定性调色引擎** | `scripts/checks/grading-engine.mjs` 与 Swift `GradingEngine.swift` 同组阻尼与原子撤销 | **已实现（Implemented）** | JS/Swift 双端 1:1 一致，自动排除 `night_scene` 与 `portrait`，零网络请求 |
| **参考服务端** | Hono SSE `/v1/runs/stream`、`/v1/artboards/stream`、`/v1/artboard-decks/stream`、`/v1/runs/:runId/actions`、`/mcp`（含 `curate_artboard` 与 `curate_artboard_deck`） | **已实现（Implemented）** | 无预设大模型直出单页 `foliozero.artboard/1.0` 与多页 `foliozero.artboard-deck/1.0`（支持 3 层 `matte: "person"` 景深叠字）、`streamObject` 真流式推送、页级 RFC 6902 `patchArtboard` / `patchArtboardDeck`、`RunStore` LRU/TTL 回收 |
| **Web 体验与物理透视台** | 零后端暗房主页、AG-UI 1.0 × A2UI v1.0 协议台与 **「R1–R4 物理避让透视实验室」**（`apps/inspector/`） | **已实现（Implemented）** | 60fps 拖拽标题碰撞退避、实时 `16×16` OKLCH 对比度求解、15s 自动巡航演示、零外部 CDN |
| **iOS 原生端（零印 · FolioZero）** | `apps/ios/FolioZeroKit` 与 `FolioZeroApp`（模块化 `SurfaceStore` 内核、8 方位空间留白提取与 3 层人像抠像景深叠字、单页与 3:4 多页自由画刊双通道 AI 现画 + 端侧 Apple `FoundationModels` 原语构图 + 离线无网速排兜底、AI 定制社交配文直通分享、R1–R4 物理排版约束求解器、Display P3 1200×1600 批量高清导出） | **已实现（Implemented）** | 87 项 SwiftPM 单元测试覆盖核心契约、空间景深叠字、多页自由画刊与物理渲染，已完成模拟器与真机实测 |
| **端侧小模型接缝（台阶 2）** | Swift `VisionCaptionProvider` 可插拔协议接口（对接 FastVLM / MLX Swift 本地眼睛） | **接缝就绪 / 规划中** | 协议与默认 `NoOpVisionCaptionProvider` 已落地；可选量化权重下载规划在 v1.1（详见 ADR-002） |
| **系统扩展与写回** | iOS Share Extension 系统分享扩展 | **规划中（Planned）** | Share Extension 规划中；当前通过 PhotoKit 仅追加写入 Display P3 高清成片并记录 `SelfExportLedger`，永不修改或删除系统相册原照片 |

---

## 目录结构

```text
foliozero/
├── spec/                  # 单一真相源：AG-UI 1.0、A2UI v1.0 目录、隐私防火墙与调色数学 Schema
├── fixtures/
│   ├── golden/            # Kyoto 语义摘要输入、15 帧初次编排与 10 帧 Patch-in-Place 重排剧本
│   └── chaos/             # 18 项隐私、A2UI 与 Artboard v1 违规混沌反例
├── assets/samples/        # 12 张洁净室 35mm 混合样片（9 张跨场景精选含人像与双夜景 + 3 张真运动模糊/连拍废片）
├── scripts/checks/        # 零依赖契约门禁、确定性调色引擎与 Spec↔Server↔Swift 三方注册表双向校验
├── apps/
│   ├── ios/               # 原生 SwiftUI：FolioZeroKit（87 项单测）+ FolioZeroApp（零印 · 无预设单页画报/多页画刊 & R1–R4 求解器）
│   ├── server/            # Hono SSE 服务端、无预设单页/多页 BYOK & Fake 策展器、隐私防火墙、原地重排与 /mcp
│   └── inspector/         # 零后端体验优先展示页与 R1–R4 物理避让透视台（已上线 GitHub Pages）
└── docs/
    ├── ADR-001-protocol-and-privacy.md
    ├── ADR-002-local-first-and-patch-in-place.md
    └── ADR-003-freeform-primitives-and-physical-solver.md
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
1. `check:spec`：校验 5 份官方 Schema（含单页 `foliozero.artboard/1.0` 与多页 `foliozero.artboard-deck/1.0`）、Kyoto 黄金剧本、12 张内置画报、18 项混沌反例与 `Spec ↔ Server ↔ Swift CatalogRegistry.swift` 三方注册表。
2. `check:inspector`：校验静态体验台的 `data/scenarios.js`、`grading-engine.js` 与 6 张实拍样片零漂移。
3. `test:checks`：确定性调色算法、空间留白隐私契约、原子撤销快照与 A2UI / Artboard / ArtboardDeck 校验器单测（12/12）。
4. `test:inspector`：回放状态机、Patch-in-Place 锁图保留、R1–R4 物理避让透视实验室、零外部 CDN 与混沌拦截单测（7/7）。
5. `test:server`：TypeScript 类型检查与无预设单页 `foliozero.artboard/1.0` / 多页 `foliozero.artboard-deck/1.0` 直出、7 阶流式容错自愈归一化（颜色/字体/框高/越界坐标自愈）、3 层 `matte: "person"` 景深叠字、`streamObject` 真流式 SSE、页级 RFC 6902 `relayout_artboard` / `relayout_artboard_deck`、`RunStore` LRU/TTL 与 `/mcp` 集成测试（16/16）。
6. `swift test`：原生 SwiftPM 单元测试，覆盖 8 方位空间留白提取、3 层人像抠像景深叠字与非人像换图自动剪枝、多页自由画刊流式渲染与 Display P3 1200×1600 批量导出、协作微调原地保留、R1–R4 物理约束求解器、模块化 `SurfaceStore` 子系统、百张流式导入 SHA-256 去重、字节绑定 `ConsentGrant` 与统一单一撤销（87/87）。

### 2. 运行原生 iOS App（零印 · FolioZero）

```bash
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# 选择 iOS 17+ 模拟器（如 iPhone 17 Pro）按 Cmd+R，零 API Key、零相册读取权限直接进入「活体原片 → 现画画报」首页（4 大日常场景 × 3 种气质自由变形），选入任意照片即可离线自动识别场景现画成片。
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
# GET  /v1/artboard-schema
# POST /v1/runs/stream
# POST /v1/artboards/stream
# POST /v1/artboard-decks/stream
# POST /v1/runs/:runId/actions
# GET  /v1/runs/:runId/replay.jsonl
# POST /mcp  （暴露 curate_folio、curate_artboard、curate_artboard_deck 与 inspect_privacy_payload 工具）
```

---

## 架构决策文档

- [ADR-001: AG-UI 1.0 × A2UI v1.0 官方协议对齐与「看得懂内容、摸不到像素」隐私边界](./docs/ADR-001-protocol-and-privacy.md)
- [ADR-002: Local-First 本地持久化、Patch-in-Place 锁图保护、原子回滚与端云智能体接缝](./docs/ADR-002-local-first-and-patch-in-place.md)
- [ADR-003: 无预设自由原语直出、零像素空间景深信号与端侧 R1–R4 物理排版约束求解](./docs/ADR-003-freeform-primitives-and-physical-solver.md)
- [Web 协议回放台使用说明](./apps/inspector/README.md)

## License

[MIT](./LICENSE)
