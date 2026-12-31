# 零印 · FolioZero

**把手机里的日常随手拍，离线付印成属于自己的独立摄影刊 —— 原图 0 字节离开手机。**

[![CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![iOS 17+ · Swift 6](https://img.shields.io/badge/iOS_17%2B-Swift_6-1A1918?style=flat)](./apps/ios/README.md)
[![原图 0 字节离机](https://img.shields.io/badge/原图离机-0_字节-8A4E1A?style=flat)](./docs/PRIVACY.zh-CN.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-665F58?style=flat)](./LICENSE)

**[English](./README.md)** · **[隐私说明](./docs/PRIVACY.zh-CN.md)** · **[在线协议透视台](https://mzhujihui.github.io/foliozero/)** · **[v1.0.0 发布说明](./docs/launch/v1.0.0-release-notes.md)** · **[App Store 上架物料](./docs/launch/appstore-metadata-zh-en.md)**

**[官方静态展厅](./docs/site/index.html)** · **[隐私政策页](./docs/site/privacy.html)** · **[技术支持页](./docs/site/support.html)**

<p align="center">
  <img src="./docs/launch/github-hero-banner.png" alt="零印 FolioZero — 2.5D 主体穿字封面、四套自有出版刊格与藏书票末页" width="100%" />
</p>

---

## 产品哲学

大多数拼图与画册工具会先索要你的完整相册权限、把私人原照上传到云端服务器，再吐出一堆同质化的贴纸模板。

**零印走完全相反的路。** 你的 iPhone 已经拥有 Apple Silicon、Vision、Core Image、Core Text 与 Metal。只需选出 **3 张以上日常照片**，零印就能在**纯离线端侧**完成分章编排、33³ 胶片显影、2.5D 主体穿字封面、翻书短片编码与 300dpi A5 印刷 PDF 拼版 —— 即使开启飞行模式也全链路可用，免注册零账号、零追踪、原图 0 字节离机。

---

## 四套自有出版刊格与统一暗房色准

每套刊格都配有独立的纸面压纹、中英排印秩序与手工精调的 **33³ Display-P3 `.cube` 3D LUT**，叠加 AgX 高光柔滚、微妙红晕（Halation）、黑柔滤镜（Pro-Mist）与仅采信真实 EXIF 拍摄时间的琥珀石英日期背印：

| 出版刊格 | 纸面气质与排版秩序 | 默认 33³ P3 胶片 |
| :--- | :--- | :--- |
| **素棉日刊 (`Warm Cotton`)** | 暖棉纸压纹、美术馆呼吸留白、温润日刊节奏 | `FZ-01` 清负 |
| **日光画报 (`Daylight Press`)** | 白瓷画报纸、现代衬线大标、3 张起解锁多页刊 | `FZ-06` 日光 |
| **暗房黑刊 (`Darkroom Noir`)** | 深炭雾面相纸、显影铜编目字标、真实 EXIF 石英日期 | `FZ-02` 暖肤 |
| **银盐宽幅 (`Silver Scope`)** | `2.35:1` 齐边宽银幕与呼吸感 `16:9` 人像防切头构图 | `FZ-03` 银盐 |

同时内置 `FZ-04 雾白`、`FZ-BW 黑白` 共 **6 款 33³ 胶片色准**，配合 **0%–100% 暗房游标尺** 实时微调显影浓度，在**九宫格、单张画报、多页刊、翻书短片与印刷 PDF** 全链路保持 100% 统一色准。

- **2.5D 主体穿字封面**：端侧 Vision 人像/主体分割让发丝自然压在刊名大字前方，并由四重护栏（单字遮挡 `<= 36%`、零撞脸、低光晕门槛、PDF 896px 精细蒙版）守住下限，四端成片完全同步。
- **活版印刷藏书票末页**：多页刊末页自动递进连续活版刊号（`No.001`, `No.002`…），支持直点编辑仅留本机的私人献词与摄影署名（严格零外发隔离），并落印原生矢量暗房藏书票铜印，零软件硬广。

---

## 一期刊物，四终点一致离线出片

同一份作品经由确定性 `FolioOutputIdentity` 校验，在导出台直接打通社交传播与实体印刷四条纯离线终点：

1. **5.8 秒硫酸纸翻书开箱短片（`.mp4`）**：Metal GPU 零拷贝硬件合成（约 **1.5 秒**成片，`1080×1920` 竖屏、30fps、H.264、174 帧），内置离线合成真实纸声 ASMR 音轨（`-18 LUFS`）与显影铜微戳，在暗房实播舞台即切即听。
2. **微信跨页整图**：自动拼合相邻跨页为 `2400×1600` 带书脊微影的对开大图，发朋友圈与聊天不割裂。
3. **小红书无缝拆页**：按顺序输出 `1200×1600` Display-P3 高清单页，严守跨页 `0px` 接缝一键存入相册。
4. **A5 300dpi 带出血印刷级 PDF**：纯端侧生成标准印前 PDF（`148×210mm` 成品 `TrimBox`、`154×216mm` `MediaBox` 四边含 `3mm` 满出血，`1819×2551px/页`），自动执行单双页跨页拼版与书脊跨页承接出血，装订零白缝。

<p align="center">
  <img src="./docs/media/multipage-spread.jpg" alt="2400x1600 微信跨页整图、暗房翻书短片与 A5 300dpi 带出血印刷 PDF" width="100%" />
</p>

<details>
<summary>展开查看双面暗房 iOS 实拍屏与 App Store 6.9&quot; 画报套图入口</summary>
<p align="center">
  <img src="./docs/media/app-screens-4up.jpg" alt="零印双面暗房 iOS 原生界面：暖棉纸书架、印样总览与日夜双色导出面板" width="100%" />
</p>
<p>
  完整 6.9&quot;（<code>1320×2868</code>）App Store 旗舰画报宣传图见 <a href="./docs/launch/appstore-screenshots/zh/">简体中文套图</a> 与 <a href="./docs/launch/appstore-screenshots/en/">英文套图</a>，均由 <a href="./tools/launch_assets/README.md"><code>tools/launch_assets/</code></a> 一键复现生成。
</p>
</details>

---

## 端侧离线引擎与零离机隐私防火墙架构

```mermaid
flowchart TD
    A["iPhone 照片（默认免权限 PhotosPicker）"] --> B["文件级流式导入（并发 <= 2 · 私有沙盒）"]
    B --> C["端侧 Vision 与 Core Image（人脸/构图/色调/真实 EXIF）"]
    C --> D["4 套出版刊格 × 6 款 33³ Display-P3 胶片 LUT（AgX · Halation · Pro-Mist）"]
    D --> E["确定性 R1–R4 物理约束求解器（人脸防裁 · SAT 避让 · CoreText · OKLCH）"]
    E --> F1["5.8 秒 Metal GPU 翻书短片（1080×1920 · 纸声 ASMR）"]
    E --> F2["2400×1600 微信跨页整图"]
    E --> F3["1200×1600 小红书 0px 无缝拆页"]
    E --> F4["A5 300dpi +3mm 满出血印刷 PDF"]

    C -. "仅开源调试 / 自建模式可选接缝" .-> G["PrivacyFirewall + SHA-256 字节绑定授权"]
    G -. "拦死原图 / Base64 / GPS / PII · 仅 ~3.4 KB 脱敏摘要" .-> H["可选参考服务端（apps/server · AG-UI 1.0 + /mcp）"]
```

### 可验证的工程底座

- **R1–R4 确定性物理排版求解器**：人脸/宠物头顶与下巴防裁安全框（R1）、SAT 分离轴避让防文字压脸（R2）、CoreText 中英真字形测高防截断（R3）、OKLCH / WCAG 动态对比度守门（R4）。
- **零像素隐私边界**：Release 商店版 100% 纯离线（`NSPrivacyTracking = false`、`NSPrivacyCollectedDataTypes = []`，零远端配置入口）；开源协议调试态下由 `PrivacyFirewall` 与 SHA-256 字节绑定 `ConsentGrant` 确定性拦截 18 项隐私与协议混沌攻击用例。
- **342 项自动化测试全绿**：**306** 项 `FolioZeroKit` 原生 SwiftPM 单测（0 警告，覆盖真实 `AVAsset` 短片轨道校验、`CGPDFDocument` `MediaBox`/`TrimBox` 出血校验、2.5D 蒙版护栏与零外发隔离）+ **36** 项 Node/TypeScript 测试（`checks` 12 + `inspector` 7 + `server` 17）+ **Spec ↔ Server ↔ Swift 三端注册表零漂移门禁**。

---

## 0-Key 极速本地跑起

### 1. 运行原生 iOS App（零 API Key、零相册权限）

```bash
git clone https://github.com/mzhujihui/foliozero.git
cd foliozero
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# 选择任意 iOS 17+ 模拟器，按 Cmd+R 直接运行。
```

### 2. 运行全仓门禁与自动化测试

```bash
pnpm install
pnpm run verify
rm -rf apps/ios/FolioZeroKit/.build && swift test --package-path apps/ios/FolioZeroKit
```

### 3. 打开零后端 Web 协议透视台

直接访问 **[mzhujihui.github.io/foliozero](https://mzhujihui.github.io/foliozero/)**，或本地静态启动：

```bash
python3 -m http.server 4173 --directory apps/inspector
```

### 4. 启动可选参考服务端（默认零 Key 模式 + `/mcp`）

```bash
pnpm run dev:server
# 默认监听 http://127.0.0.1:8787（零 Key FakeCurator 开箱即用，支持 BYOK）
```

---

## 目录一览

```text
foliozero/
├── apps/
│   ├── ios/               # 原生 SwiftUI App（零印）+ FolioZeroKit（306 项单测，iOS 17+）
│   ├── server/            # 可选 Hono AG-UI 1.0 SSE & MCP 参考服务端与隐私防火墙
│   └── inspector/         # 零后端 R1–R4 物理避让透视实验室（GitHub Pages）
├── spec/                  # 单一真相源：5 份 JSON Schema（AG-UI / A2UI / Artboard / 隐私 / 调色）
├── fixtures/              # 京都黄金 JSONL 剧本与 18 项混沌/隐私拦截用例
├── scripts/checks/        # 零依赖契约门禁与 Spec↔Server↔Swift 三端注册表校验
├── tools/launch_assets/   # App Store 6.9"/6.5" 双语宣传图与 GitHub 头图可复现生成脚本
└── docs/
    ├── PRIVACY.zh-CN.md   # 零像素隐私说明（中/英）
    ├── ADR-001..003       # 架构决策记录
    └── launch/            # App Store 元数据、提审检查单、6.9" 商店宣传图与 v1.0.0 发布说明
```

## 开源协议

本项目基于 **[MIT License](./LICENSE)** 开源。全仓按洁净室规范维护，零密钥、零私有签名配置、零第三方追踪 SDK。
