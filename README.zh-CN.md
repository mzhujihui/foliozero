# 零印 · FolioZero

**随手拍的日常原片，0.5 秒在手机本机暗房冲洗成电影画报与多页画刊 —— 原图 0 字节离开手机。**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0B0B0D?style=flat&logo=apple&logoColor=white)](./apps/ios/README.md)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat&logo=swift&logoColor=white)](./apps/ios/FolioZeroKit/Package.swift)
[![Zero Pixels Leave Device](https://img.shields.io/badge/Privacy-原图_0_字节不出手机-2E7D32?style=flat)](./docs/PRIVACY.zh-CN.md)
[![Tests: 189 Passing](https://img.shields.io/badge/Tests-189_Passing_(153_SwiftPM)-1F6FEB?style=flat)](#快速运行与全链路校验)
[![License: MIT](https://img.shields.io/badge/License-MIT-6E7681?style=flat)](./LICENSE)

**[English](./README.md)** · **[在线协议透视台（Live Inspector）](https://mzhujihui.github.io/foliozero/)** · **[隐私说明](./docs/PRIVACY.zh-CN.md)** · **[iOS 端架构文档](./apps/ios/README.md)** · **[ADR 架构决策](./docs/ADR-001-protocol-and-privacy.md)**

> **TestFlight 公测预告 · 即将开放**
> 零印 Release 归档包与过审隐私清单均已就绪，待苹果公测审核通过后将第一时间在此挂出公开 TestFlight 邀请链接。在此之前，你也可以直接用 Xcode 零 API Key 编译运行全套离线暗房能力。

---

<p align="center">
  <img src="./docs/media/hero-showcase.jpg" alt="零印 FolioZero — 随手原片 0.5 秒端侧暗房冲洗成五大电影流派画报" width="100%" />
</p>

## 15 秒真机比例流畅交互实录

从画廊墙点开作品、横滑切换五大电影流派、拖动胶片浓度游标尺并点亮真实 EXIF 石英发光日期，再到切出三档人话配文一键分享 —— **全程离线在手机本机实时渲染**。

<p align="center">
  <img src="./docs/media/demo-walkthrough.gif" alt="零印 15 秒 iPhone 17 Pro Max 交互演示" width="300" />
</p>

<p align="center">
  <img src="./docs/media/app-screens-4up.jpg" alt="零印 iOS 原生四大核心界面实拍" width="100%" />
</p>

---

## 四大硬核优势

### 1. 原图 0 字节离开手机，0 相册权限即可起手
市面上的 AI 修图与拼图工具，往往先要把你的私密原照上传到云端服务器才能预览。零印把隐私写死在架构底座上：
- **默认零相册读取权限**：直接通过苹果系统级 `PhotosPicker` 选片起手，不索取全相册访问权；可选的「自动发现可冲洗胶卷」也仅在前台本机本地扫描。
- **0 字节原图出站**：即使主动开启云端 AI 自由编排（`AG-UI 1.0`），也必须经过人工逐项核对确认，且只外发约 3.4 KB 的脱敏语义摘要（不透明 `asset://` 句柄、画幅比、主色卡与留白信号）；任何原图像素、Base64、人脸框坐标、原始 GPS 经纬度与 PII 都会被端云双层防火墙直接拦死。
- 完整承诺见 **[`docs/PRIVACY.zh-CN.md`](./docs/PRIVACY.zh-CN.md)**（[English](./docs/PRIVACY.md)）。

### 2. 5 套自研 33³ Display P3 电影 3D LUT + 暗房光学管线
拒绝廉价滤镜叠色。零印内置 5 套自研 33³ Display P3 `.cube` 电影级 3D LUT，配合完整暗房光学链路（AgX 高光柔滚、微妙红晕 Halation、黑柔滤镜 Pro-Mist、Vision 主体局部追光、35mm 片门框与仅采信真实拍摄时间的琥珀石英日期背印）：
- **富士封面刊**：Classic Neg 负片质感 + 满版电影封面 + 三层中西混排杂志刊头
- **弥散光影集**：Kodak Portra 400 + 主图色度阻尼高斯弥散光晕底 + 悬浮厚白边相纸
- **撞色独立志**：从照片实采主色素构建撞色场 + 竖横排刊头构成
- **王家卫暗房**：电影 2383 青橙胶片 + 35mm 片门 + 避人脸微漏光 + 角落石英发光日期
- **日系棉纸册**：空气感清透影调 + 棉纸纤维纹理 + 美术馆留白画廊装帧
- **本机常用胶片一键复用**：在画报与离线多页胶片面板可将当前内置胶片与精确浓度（0%–100%）记住为本机常用，下次新作品一键原子套用并支持单步撤销，绝不改动原稿版式、标题、焦点、选片与单图微调。

<p align="center">
  <img src="./docs/media/five-style-packs.jpg" alt="同一组日常照片秒出 5 套电影流派对比矩阵" width="100%" />
</p>

### 3. 大卷分段选 18 张离线多页画刊 · 独立跨页试翻、铜框救裁切与物理约束求解器
一次丢进 5 到 50+ 张日常照片，新建大卷离线自动**按段均衡选出 18 张**（单一有序入册名单、普通内页保段排版、备选换入绝不回流），0.5 秒编排成 **3–9 页 3:4 独立画刊** —— 相邻页零版式重复、自动生成跨页无缝出血大跨页；双指捏合或轻点页码拉出的 **印样总览** 自动将跨页左右半幅合并为占满整行的横向跨页联页卡（带 1px 书脊折痕），支持随时**设为封面 / 设为尾页**与单步撤销，并可一键打开**独立只读零缝隙横滑试翻**（逐页严格渲染核验、缺页明确标注、不改动原稿）；舞台轻点任意照片亮起暗房铜框，点击「构图」即可**单指拖动焦点**（经过自动护脸中心轻触觉吸附）或一键切换**保全图**无裁切完整展示，预览、画廊与 1200×1600 导出 100% 同源一致。每一页都经过确定性 **R1–R4 物理排版约束求解器** 兜底：
- **R1（画面与人脸安全框）**：确保所有检测到的人脸与宠物脸完整落在裁切安全区内，并对微信转发低清图自动限幅防模糊放大。
- **R2（SAT 分离轴碰撞退避）**：保证标题、旁注与画中画贴片绝不压脸、绝不糊主体。
- **R3（CoreText 真字形测量）**：横排/竖排中英文真实字形测量，杜绝截断、重叠与乱码回退。
- **R4（OKLCH / WCAG 对比度求解）**：在深炭弥散底或明亮棉纸上自动守住高对比可读性，绝不在照片上糊廉价圆角胶囊贴片。

<p align="center">
  <img src="./docs/media/multipage-spread.jpg" alt="5 到 18 张照片离线原生多页画刊与跨页无缝出血总览" width="100%" />
</p>

### 4. 可验证的工程护城河 —— 开放协议，拒绝黑盒玄学
- **开放图形原语协议**：`foliozero.artboard/1.0` 与 `foliozero.artboard-deck/1.0` 由 5 份 JSON Schema 严格定义，完整对齐 **AG-UI 1.0 × A2UI v1.0**。
- **三端注册表对称校验**：`spec/` ↔ TypeScript `apps/server/` ↔ Swift `CatalogRegistry.swift` 双向差集门禁，确保零漂移。
- **18 项混沌与隐私门禁**：覆盖 Base64 夹带、原始 GPS 泄露、PII/OCR 泄露、宿主外壳劫持、事件跳号、锁图覆盖等恶意/异常用例全部确定性拦截。
- **189 项自动化测试全绿**：**153** 项 SwiftPM 原生单元测试（`FolioZeroKit` 零警告）+ **36** 项 Node/TypeScript 契约与服务测试（`checks` 12 + `inspector` 7 + `server` 17）。
- **零后端 Web 协议透视台**：直接在浏览器里拖拽体验 R1–R4 物理避让透视实验室与 AG-UI/A2UI 实时回放 👉 **[mzhujihui.github.io/foliozero](https://mzhujihui.github.io/foliozero/)**。

---

## 系统架构总览

```text
iOS 设备端（Local-First · 默认 0 相册权限）
├── PhotosPicker / 可选前台本地胶卷推荐（文件级流式导入，并发上限 <= 2，支持内存压力自动驱逐）
├── 端侧 Vision & CoreImage 分析管线（1,303 类场景简报、美学清晰度、人脸/宠物安全框、5 色主色卡）
├── 5 套 33³ Display P3 电影 3D LUT 与暗房光学管线（AgX、Halation、Pro-Mist、真实 EXIF 石英日期）
├── R1–R4 物理约束求解器与原生渲染器（Display P3 1200×1600 高清导出 + 三档人话配文直通分享）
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
│   ├── ios/               # 原生 SwiftUI：FolioZeroKit（153 项单测）+ FolioZeroApp（零印）
│   ├── server/            # Hono SSE 服务端、BYOK & 零 Key 策展器、隐私防火墙与 /mcp（JSON-RPC 2.0）
│   └── inspector/         # 零后端暗房展示页与 R1–R4 物理避让透视实验室（已部署 GitHub Pages）
└── docs/
    ├── media/             # README 视觉资产包与 15 秒实机交互动图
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
# 选择 iOS 17+ 模拟器（如 iPhone 17 Pro / Pro Max）按 Cmd+R 即可直接体验离线暗房冲洗与多页出刊。
```

### 2. 运行全仓门禁与自动化测试（189 项全绿 + 18 项混沌门禁）

```bash
pnpm install
pnpm run verify
swift test --package-path apps/ios/FolioZeroKit
```

- `pnpm run verify` 依次校验 `check:spec`（5 份 Schema、黄金剧本、18 项混沌拦截、三端注册表零漂移）、`check:inspector`、`test:checks`（12/12）、`test:inspector`（7/7）与 `test:server`（17/17）。
- `swift test` 运行 **153/153** 项 `FolioZeroKit` 原生 SwiftPM 单元测试（零编译警告）。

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
