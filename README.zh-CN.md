# 零印 · FolioZero

**把手机里的日常照片，离线付印成属于自己的独立摄影刊 —— 原图 0 字节离开手机。**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0B0B0D?style=flat&logo=apple&logoColor=white)](./apps/ios/README.md)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat&logo=swift&logoColor=white)](./apps/ios/FolioZeroKit/Package.swift)
[![Zero Pixels Leave Device](https://img.shields.io/badge/Privacy-原图_0_字节不出手机-2E7D32?style=flat)](./docs/PRIVACY.zh-CN.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-6E7681?style=flat)](./LICENSE)

**[English](./README.md)** · **[隐私说明](./docs/PRIVACY.zh-CN.md)** · **[在线协议透视台（Live Inspector）](https://mzhujihui.github.io/foliozero/)** · **[iOS 端架构文档](./apps/ios/README.md)** · **[ADR 架构决策](./docs/ADR-001-protocol-and-privacy.md)**

<p align="center">
  <img src="./docs/media/hero-showcase.jpg" alt="零印 FolioZero — 三大自有出版刊格与末页 No.001 0 字节离机版权页" width="100%" />
</p>

---

## 属于私人的离线摄影刊

零印是一间装在 iPhone 里的私人暗房与独立出版台。不需要交出整本相册的读取权限，更不需要把私密原照上传到任何云端服务器 —— 挑出几张日常随手拍，本机按真实拍摄时段与场景自动分章成册，以自研 33³ Display P3 电影 3D LUT 显影调色，既能一键发朋友圈与小红书，也能直接输出 **4 秒暗房翻书短片** 与 **300dpi A5 带出血印刷 PDF**。

### 三套零印自有出版刊格

每套刊格都拥有独立的纸面纹理、中英排印秩序与暗房光学链路（AgX 高光柔滚、微妙红晕 Halation、黑柔滤镜 Pro-Mist 与仅采信真实拍摄时间的琥珀石英日期背印）：

- **素棉日刊 (`Warm Cotton`)** — 暖棉纸压纹、美术馆呼吸留白、清透日间清负影调（`FZ-01`）
- **暗房黑刊 (`Darkroom Noir`)** — 深炭雾面相纸、显影铜编目字标、真实 EXIF 石英发光日期
- **银盐宽幅 (`Silver Scope`)** — `2.35:1` 齐边宽银幕帧序、电影字幕节奏、银盐 2383 影调

<p align="center">
  <img src="./docs/media/three-editions.jpg" alt="零印三大自有出版刊格：素棉日刊、暗房黑刊、银盐宽幅实拍对比" width="100%" />
</p>

---

### 双终点破圈出片与连续刊号版权页

同一期刊物，在导出台直接打通「社交传播终点」与「实体印刷终点」，全程端侧离线完成：

- **微信跨页整图**：自动将相邻跨页合成为 `2400×1600` 完整书脊对开大图，发给好友或朋友圈绝不出现裁成两半的尴尬半页。
- **小红书无缝拆页**：逐页输出 `1200×1600` Display P3 高清成片并严守跨页 `0px` 接缝，一键顺序存入系统相册。
- **4 秒暗房显影翻书短片（MP4）**：纯端侧离线合成 `1080×1920`（9:16 竖屏、30fps、H.264）高定短片 —— 深暗房刊号浮现 → 封面显影 → 实感翻开画册扫阅跨页 → 定格于末页版权页与显影铜印章，直发视频号/朋友圈/小红书。
- **A5 带出血印刷级 PDF**：端侧离线生成标准印前 PDF —— `MediaBox` `154×216mm`（四边各含 `3mm` 满出血），`TrimBox` 精确标注 `148×210mm` 成品裁切框，300dpi 嵌入封面、内页、跨页与版权页；跨页书脊 `3mm` 出血自动承接对页真实画面，装订零白缝。
- **独立末页版权页（`No.00X`）**：每期自动递进连续刊号，忠实记录真实拍摄日期、收录帧数、纸面刊格与胶片影调，落印显影铜印章「**本刊原图 0 字节离机印制 · FolioZero**」。

<p align="center">
  <img src="./docs/media/multipage-spread.jpg" alt="2400x1600 书脊跨页整图、4 秒显影翻书短片关键帧、A5 3mm 出血印刷 PDF 与 No.001 版权页" width="100%" />
</p>

---

### 双面暗房 iOS 原生体验

围绕 **日间暖棉纸（`#F3F0E9`）** 与 **夜间深暗房（`#0B0B0C`）** 打造克制顺手的单手创作流：

- **真分章与诚实元数据**：一次选入 5–50+ 张照片，离线按时段与场景均衡分段编排 3–9 页画刊；标题与 EXIF 焦段/光圈/日期 100% 源自真实拍摄信息，绝不杜撰地名与时间。
- **印样总览与钉选主角照**：轻点页码或双指捏合拉出印样总览，跨页自动合并为整行联页卡；一键钉选 **主角封面** 或 **尾页** 并支持单步撤销，随时进入零缝隙横滑试翻。
- **暗房铜框构图与本机常用胶片**：舞台轻点照片亮起显影铜框，单指拖动焦点或一键「保全图」无裁切展示；可将顺手的内置胶片与精确浓度（0%–100%）记为本机常用，下次新刊一键复用。

<p align="center">
  <img src="./docs/media/app-screens-4up.jpg" alt="零印双面暗房 iOS 四大核心屏：暖棉书架、印样总览与浅/暗双色 4 终点出版面板" width="100%" />
</p>

<details>
<summary>展开查看 15 秒真机比例交互演示（GIF）</summary>
<p align="center">
  <img src="./docs/media/demo-walkthrough.gif" alt="零印 15 秒 iPhone 交互演示" width="300" />
</p>
</details>

---

### 原图 0 字节离开手机 · 零相册权限起手

- **默认零相册读取权限**：直接通过苹果系统级 `PhotosPicker` 选片起手，不索取全相册访问权；可选的「自动发现待付印胶卷」仅在前台本机扫描。
- **0 字节原图离机**：所有排版、3D LUT 冲洗、4 秒 MP4 编码与 300dpi A5 PDF 拼版 100% 离线运行于本机；即使主动开启云端 AI 自由编排（`AG-UI 1.0`），也必须人工逐项核对确认，且仅外发约 3.4 KB 脱敏语义摘要（不透明 `asset://` 句柄、画幅比、主色卡与留白信号），原图像素、Base64、人脸坐标、原始 GPS 与 PII 被端云双层防火墙直接拦死。
- 完整承诺见 **[`docs/PRIVACY.zh-CN.md`](./docs/PRIVACY.zh-CN.md)**（[English](./docs/PRIVACY.md)）。

> **TestFlight 公测预告 · 即将开放**
> 零印 Release 归档包与过审隐私清单均已就绪，待苹果公测审核通过后将第一时间在此挂出公开邀请链接。在此之前，可直接用 Xcode 零 API Key 编译运行全套离线暗房能力。

---

## 工程底座与可验证架构

在克制的纸面体验背后，零印以开放协议与确定性门禁守住排版下限与隐私红线：

- **0.5 秒首帧端侧渲染与内存护栏**：文件级流式导入（并发上限 `<= 2`）、0.5 秒首帧显影、逐帧 `autoreleasepool` 回收机制保护 1080p MP4 与 300dpi A5 PDF 导出零 OOM。
- **R1–R4 确定性物理排版约束求解器**：
  - **R1（画面与人脸安全框）**：保护检测出的人脸与宠物脸不被槽位裁切，并对低清压缩图自动限幅防模糊放大。
  - **R2（SAT 分离轴碰撞退避）**：保证标题、旁注与贴片绝不压脸、绝不遮挡主体。
  - **R3（CoreText 真字形测量）**：横排/竖排中英文真实字形测量，杜绝截断、重叠与乱码回退。
  - **R4（OKLCH / WCAG 对比度求解）**：在深炭暗房与暖棉纸上动态守住高对比可读性，拒绝在照片上糊廉价圆角胶囊贴片。
- **开放图形原语协议（`AG-UI 1.0` × `A2UI v1.0`）**：`foliozero.artboard/1.0` 与 `foliozero.artboard-deck/1.0` 由 5 份 JSON Schema 严格定义，并由三端注册表对称差集门禁确保 `spec/` ↔ TypeScript `apps/server/` ↔ Swift `CatalogRegistry.swift` 零漂移。
- **18 道混沌与隐私门禁**：覆盖 Base64 夹带、原始 GPS 泄露、PII/OCR 泄露、宿主外壳劫持、事件跳号与锁图覆盖等异常用例，全部确定性拦截。
- **225 项自动化测试全绿**：**189** 项 SwiftPM 原生单元测试（`FolioZeroKit` 0 警告，含 4 秒 MP4 真实视频轨道/尺寸/时长校验与 A5 PDF 页数/`MediaBox`/`TrimBox` 印前校验）+ **36** 项 Node/TypeScript 契约与服务测试（`checks` 12 + `inspector` 7 + `server` 17）。
- **零后端 Web 协议透视台**：直接在浏览器中体验 R1–R4 物理避让透视实验室与 AG-UI/A2UI 实时回放 👉 **[mzhujihui.github.io/foliozero](https://mzhujihui.github.io/foliozero/)**。

```text
iOS 设备端（Local-First · iOS 17+ · 默认 0 相册权限）
├── PhotosPicker / 可选前台本地胶卷推荐（文件级流式导入，并发上限 <= 2，内存压力自动驱逐）
├── 端侧 Vision & CoreImage 分析管线（1,303 类场景简报、美学清晰度、人脸/宠物安全框、真实 EXIF）
├── 33³ Display P3 电影 3D LUT 与暗房光学管线（AgX、Halation、Pro-Mist、真实 EXIF 石英日期）
├── R1–R4 物理约束求解器与原生渲染器（Display P3 1200×1600 单页与 2400×1600 跨页整图）
├── 端侧双终点出片引擎（4.2s 1080×1920 H.264 MP4 + A5 154×216mm/148×210mm 300dpi 带出血 PDF）
└── 可选 AG-UI 1.0 智能体接缝（PrivacyAuditSheet 人工确认 -> 仅外发 ~3.4 KB 语义摘要，0 字节原图）
        │
        ▼  SSE（AG-UI 1.0）+ CUSTOM（foliozero.a2ui.v1 / foliozero.artboard.v1）
参考服务端（apps/server —— 可选 BYOK 大模型 / 默认零 Key FakeCurator / POST /mcp）
```

---

## 项目目录

```text
foliozero/
├── spec/                  # 单一真相源：5 份 JSON Schema（AG-UI 1.0、A2UI v1.0、Artboard v1、隐私、调色）
├── fixtures/
│   ├── golden/            # Kyoto 15 帧初次编排与 10 帧 Patch-in-Place 原地重排黄金剧本
│   └── chaos/             # 18 项隐私防火墙、A2UI 与 Artboard v1 混沌拦截反例
├── assets/samples/        # 12 张洁净室 35mm 开源安全样片（含人像、夜景与连拍/糊片预筛样本）
├── scripts/checks/        # 零依赖契约门禁、确定性调色引擎与 Spec↔Server↔Swift 三方注册表校验
├── apps/
│   ├── ios/               # 原生 SwiftUI：FolioZeroKit（189 项单测）+ FolioZeroApp（零印）
│   ├── server/            # Hono SSE 服务端、BYOK & 零 Key 策展器、隐私防火墙与 /mcp（JSON-RPC 2.0）
│   └── inspector/         # 零后端暗房展示页与 R1–R4 物理避让透视实验室（已部署 GitHub Pages）
└── docs/
    ├── media/             # 三刊格成片、双终点出片展板与双面暗房 iOS 实拍图
    ├── PRIVACY.zh-CN.md   # 零像素隐私说明（中文）
    ├── PRIVACY.md         # 零像素隐私说明（English）
    ├── ADR-001-protocol-and-privacy.md
    ├── ADR-002-local-first-and-patch-in-place.md
    └── ADR-003-freeform-primitives-and-physical-solver.md
```

---

## 快速运行与全链路校验

### 1. 运行原生 iOS App（零 API Key、零相册权限）

```bash
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# 选择 iOS 17+ 模拟器（如 iPhone 17 Pro）按 Cmd+R 即可直接体验离线暗房冲洗、多页出刊与双终点导出。
```

### 2. 运行全仓门禁与自动化测试（225 项全绿 + 18 项混沌门禁）

```bash
pnpm install
pnpm run verify
swift test --package-path apps/ios/FolioZeroKit
```

- `pnpm run verify` 依次校验 `check:spec`（5 份 Schema、黄金剧本、18 项混沌拦截、三端注册表零漂移）、`check:inspector`、`test:checks`（12/12）、`test:inspector`（7/7）与 `test:server`（17/17）。
- `swift test` 运行 **189/189** 项 `FolioZeroKit` 原生 SwiftPM 单元测试（0 编译警告）。

### 3. 打开零后端 Web 协议透视台

直接访问在线版 **[https://mzhujihui.github.io/foliozero/](https://mzhujihui.github.io/foliozero/)**，或本地静态预览：

```bash
python3 -m http.server 4173 --directory apps/inspector
# 浏览器打开 http://127.0.0.1:4173
```

### 4. 启动可选参考服务端（默认零 Key 模式 + `/mcp`）

```bash
pnpm run dev:server
# 监听 http://127.0.0.1:8787（支持 AG-UI 1.0 SSE 与 POST /mcp JSON-RPC 2.0）
```

---

## 文档与架构决策（ADRs）

- [隐私说明（中文）](./docs/PRIVACY.zh-CN.md) · [Privacy Policy (English)](./docs/PRIVACY.md)
- [iOS 原生端与 FolioZeroKit 说明](./apps/ios/README.md)
- [Web 协议透视台说明](./apps/inspector/README.md)
- [ADR-001: AG-UI 1.0 × A2UI v1.0 协议对齐与零像素隐私边界](./docs/ADR-001-protocol-and-privacy.md)
- [ADR-002: Local-First 持久化、Patch-in-Place 锁图保护、原子回滚与智能体接缝](./docs/ADR-002-local-first-and-patch-in-place.md)
- [ADR-003: 无预设自由原语直出、零像素空间景深信号与端侧 R1–R4 物理约束求解](./docs/ADR-003-freeform-primitives-and-physical-solver.md)

## License

[MIT](./LICENSE)
