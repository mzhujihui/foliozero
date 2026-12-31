# FolioZero（零印）App Store Connect 元数据与隐私营养标签包（ZH / EN）

> 本文件面向 **FolioZero v1.0.0**（iOS 17.0+），所有字段均可直接复制粘贴至 App Store Connect，字符数已按 Apple 审核硬上限逐项核算；隐私营养标签与权限说明已基于源码（`Info.plist`、`PrivacyInfo.xcprivacy`、`PrivacyFirewall.swift`、`PrivacyAuditSheetView.swift`）只读核查，做到 **0 误填**。

---

## 一、简体中文（`zh-Hans`）上架元数据

| 字段 | 直接粘贴内容 | 字符数 / 上限 |
| :--- | :--- | :---: |
| **App 名称** | `零印：独立摄影刊与离线胶片暗房` | 15 / 30 |
| **副标题** | `原图零上传，离线排印胶片画册` | 14 / 30 |
| **宣传文本** | `3 张照片即可排成多页独立摄影刊。2.5D 主体穿字封面、6 款 33³ Display-P3 胶片色准、1.5 秒翻书短片与 300dpi A5 印刷 PDF，全程纯离线、原图 0 字节离机。` | 97 / 170 |
| **关键词（ASO）** | `摄影画册,杂志排版,胶片滤镜,LUT调色,拼图,小红书配图,朋友圈九宫格,翻书视频,离线修图,隐私相册,摄影集,A5印刷,PDF排版,日系胶片,清负色调,人像摄影,独立出版,手账画报` | 91 / 100 |
| **首要类别** | `摄影与录像`（Photo & Video） | — |
| **次要类别** | `图形与设计`（Graphics & Design） | — |
| **年龄分级** | `4+`（无暴力、无成人内容、无广告、无内购、无社交广场） | — |
| **版权** | `© 2026 FolioZero Contributors (MIT License)` | — |
| **支持网址** | `https://github.com/mzhujihui/foliozero/issues` | — |
| **营销网址** | `https://mzhujihui.github.io/foliozero/` | — |
| **隐私政策网址** | `https://github.com/mzhujihui/foliozero/blob/main/docs/PRIVACY.zh-CN.md` | — |

### 简体中文完整介绍（可直接粘贴）

```text
把手机里的日常随手拍，离线付印成属于自己的独立摄影刊 —— 原图 0 字节离开手机。

零印（FolioZero）是一间装在 iPhone 里的私人暗房与独立出版台。不需要注册账号，不需要交出整本相册的访问权限，更不需要把私密照片上传到任何云端服务器。打开飞行模式，依然可以完成从选片、胶片显影、多页编排到导出翻书短片与印刷级 PDF 的全部流程。

【四套自有出版刊格 × 2.5D 主体穿字封面】
- 素棉日刊：暖棉纸压纹、呼吸感美术馆留白与日间清负影调。
- 日光画报：白瓷画报纸、现代衬线大标与自然清透显影。
- 暗房黑刊：深炭雾面相纸、显影铜编目与真实 EXIF 石英日期背印。
- 银盐宽幅：2.35:1 齐边宽银幕帧序、电影字幕节奏与银盐影调。
- 2.5D 穿字封面：端侧 Vision 主体分割，让发丝与人物轮廓自然压在刊名大字前方，并配备四重护栏（防撞脸、防重度遮字、低光晕边缘），画报、多页刊、翻书短片与 A5 PDF 四端一致。

【6 款 33³ Display-P3 胶片色准与游标尺调色】
- 内置 6 款 33×33×33 Display-P3 3D LUT（零印 01 清负、02 暖肤、03 银盐、04 雾白、05 黑白、06 日光），配合 AgX 高光柔滚、微妙红晕（Halation）与黑柔滤镜（Pro-Mist）。
- 暗房游标尺支持 0%–100% 连续微调显影浓度，九宫格、画报、多页刊、短片与 PDF 全链路保持统一色准；可将常用胶片与浓度记在本地，下次新刊一键复用。

【3 张起排多页刊 × 活版藏书票末页】
- 选入 3 张以上照片即可自动编排多页独立画刊，按真实拍摄时间与场景分章，保护人脸与宠物不被误裁。
- 每期多页刊自带连续活版刊号（No.001, No.002…）、仅存于本机的私人献词与摄影署名，以及原生矢量暗房藏书票铜印，不附任何软件硬广。

【四终点一键离线出片】
- 翻书开箱短片：Metal GPU 硬件零拷贝合成 5.8 秒竖屏 1080×1920 30fps MP4（约 1.5 秒成片），支持硫酸纸微透显影、离线合成纸声音轨（ASMR）与可开关的显影铜微戳，在暗房实播舞台即切即看。
- 微信跨页整图：将跨页自动拼合为 2400×1600 带书脊微影的对开整图，发朋友圈与好友不割裂。
- 小红书逐页存图：逐页输出 1200×1600 Display-P3 高清成片，跨页 0px 无缝接续，按顺序一键存入相册。
- A5 印刷级 PDF：端侧离线生成 300dpi 印前 PDF（148×210mm 成品 TrimBox + 四边 3mm 满出血 = 154×216mm MediaBox），自动执行单双页跨页拼版与书脊跨页承接出血，直接交付印厂装订零白缝。

【原图 0 字节离机 · 开放源代码】
- 默认通过系统 PhotosPicker 选片，零全相册权限即可使用；可选的「待付印胶卷」推荐仅在前台本机计算。
- 无账号、无广告、无第三方统计 SDK、无云端上传。
- 项目基于 MIT 协议开源，欢迎在 GitHub 查阅全部端侧渲染与隐私防火墙实现。
```

### 此版本的新增内容（`v1.0.0`）

```text
零印 v1.0.0 正式发布：
- 四套自有出版刊格（素棉日刊、日光画报、暗房黑刊、银盐宽幅）与 2.5D 主体穿字封面。
- 6 款 33³ Display-P3 胶片 3D LUT 与 0%–100% 暗房游标尺，九宫格与多页刊全链路同色。
- 3 张起解锁多页画刊，末页落印活版刊号与暗房藏书票铜印。
- Metal GPU 5.8 秒翻书开箱短片（支持纸声音轨与显影铜微戳实播切换）、微信跨页整图、小红书无缝拆页与 300dpi A5 满出血印刷 PDF。
- 全程端侧离线运行，原图 0 字节离机。
```

---

## 二、English (`en-US`) App Store Metadata

| Field | Copy-Paste Value | Chars / Limit |
| :--- | :--- | :---: |
| **App Name** | `FolioZero: Private Photo Zines` | 30 / 30 |
| **Subtitle** | `Offline Film Darkroom & Print` | 29 / 30 |
| **Promotional Text** | `Turn 3+ iPhone photos into a private zine: 2.5D depth covers, six 33³ P3 film LUTs, 5.8s Metal flip reels & 300dpi A5 bleed PDFs. 100% offline—zero pixels leave iPhone.` | 168 / 170 |
| **Keywords (ASO)** | `photobook,magazine,layout,film,lut,35mm,collage,print,pdf,a5,bleed,zine,editorial,analog,darkroom,p3` | 100 / 100 |
| **Primary Category** | `Photo & Video` | — |
| **Secondary Category** | `Graphics & Design` | — |
| **Age Rating** | `4+` | — |
| **Copyright** | `© 2026 FolioZero Contributors (MIT License)` | — |
| **Support URL** | `https://github.com/mzhujihui/foliozero/issues` | — |
| **Marketing URL** | `https://mzhujihui.github.io/foliozero/` | — |
| **Privacy Policy URL** | `https://github.com/mzhujihui/foliozero/blob/main/docs/PRIVACY.md` | — |

### English Full Description (Copy-Paste Ready)

```text
Turn everyday iPhone photos into your own private photography zine — offline, tactile, and with zero raw pixels ever leaving your phone.

FolioZero is a local-first editorial darkroom designed for people who love photography and printmaking, yet refuse to upload their personal camera roll to cloud servers. No account, no full Photo Library permission required, and no internet connection needed—everything works even in Airplane Mode.

FOUR PROPRIETARY PRINT EDITIONS & 2.5D DEPTH COVERS
- Warm Cotton: Tactile warm cotton paper grain, gallery margins, and crisp Clean Neg rendering (FZ-01).
- Daylight Press: Crisp porcelain editorial stock, contemporary serif titling, and natural daylight tone (FZ-06).
- Darkroom Noir: Deep charcoal matte stock, developing copper catalog typography, and authentic EXIF-only quartz date imprints (FZ-02).
- Silver Scope: Edge-aligned 2.35:1 widescreen film frames, cinema pacing, and silver-halide color science (FZ-03).
- 2.5D Subject-Through-Type Covers: On-device Vision matte segmentation places hair and silhouettes cleanly in front of cover mastheads with face-safety guards—synchronized across posters, multi-page zines, flip reels, and print PDFs.

SIX 33³ DISPLAY-P3 FILM LUTS & VERNIER DIAL
- Six hand-crafted 33×33×33 Display-P3 .cube 3D LUTs (Clean Neg, Warm Skin, Silver Halide, Airy Mist, Darkroom Mono, and Daylight Porcelain), paired with AgX highlight roll-off, subtle halation, and optical Pro-Mist bloom.
- Dial film intensity continuously from 0% to 100% on a tactile darkroom vernier ruler with unified color science across 9-grids, zines, reels, and print PDFs.

MULTI-PAGE ZINES FROM 3 PHOTOS & EX LIBRIS COLOPHON
- Select just 3 or more photos to sequence a balanced multi-page photography zine by authentic capture time and scene chapters, with automatic face and pet framing protection.
- Every multi-page issue closes with a letterpress sequential issue number (No.001, No.002…), optional local-only dedication and author credit, and a native vector copper Ex Libris bookplate seal—with zero banner ads.

FOUR OFFLINE PUBLISHING ENDPOINTS
- 5.8s Book-Flip Reveal Reel (MP4): Synthesized in ~1.5s via zero-copy Metal GPU rendering (1080×1920, 30fps, H.264) featuring a glassine-paper unveil, tactile spread turns, procedural offline paper-turn ASMR audio, and a toggleable copper micro-stamp—previewed live before saving.
- Seamless Wide Cross-Spreads: Merges paired pages into 2400×1600 wide spreads with subtle spine shading for crisp messaging shares.
- Zero-Seam Carousel Plates: Exports individual 1200×1600 Display-P3 plates with exact 0px cross-spread seams directly to Photos in reading order.
- Print-Ready A5 Bleed PDF: Offline 300dpi pre-press PDF with exact 148×210mm TrimBox and 154×216mm MediaBox (+3mm full bleed on all four edges), automatic verso/recto imposition, and continuous cross-spread spine bleed.

ZERO BYTES OFF-DEVICE · MIT OPEN SOURCE
- Start with zero Photo Library permission using Apple's system PhotosPicker. Optional local roll suggestions run strictly on device in the foreground.
- Zero accounts, zero ads, zero third-party analytics SDKs, and zero cloud uploads.
- Fully open-source under the MIT License so anyone can inspect the entire on-device pipeline.
```

### What's New (`v1.0.0`)

```text
FolioZero 1.0.0 initial release:
- Four proprietary print editions (Warm Cotton, Daylight Press, Darkroom Noir, Silver Scope) with 2.5D depth-masked covers.
- Six 33³ Display-P3 film LUTs and a real-time 0%–100% darkroom vernier dial across 9-grids, zines, reels, and PDFs.
- Multi-page zines unlocked from 3+ photos, closed with a letterpress Ex Libris bookplate colophon.
- ~1.5s Metal GPU 5.8s book-flip reels with procedural paper ASMR & live preview toggles, 2400×1600 wide spreads, 0px-seam split plates, and 300dpi A5 +3mm bleed print PDFs.
- 100% offline on-device architecture with zero raw pixels leaving your iPhone.
```

---

## 三、App Store 隐私营养标签逐项对照表（0 误填源码核验）

> 核验依据（只读审计 `main @ d9d3020`）：
> - Release `apps/ios/FolioZeroApp/Info.plist`：仅声明 `NSPhotoLibraryAddUsageDescription`、`NSPhotoLibraryUsageDescription`、`PHPhotoLibraryPreventAutomaticLimitedAccessAlert = true`、`ITSAppUsesNonExemptEncryption = false`；**不含** `NSLocalNetworkUsageDescription`、**不含** `NSAllowsLocalNetworking`、**不含** `FolioZeroDefaultServerURL`。
> - `apps/ios/FolioZeroApp/PrivacyInfo.xcprivacy`：`NSPrivacyTracking = false`、`NSPrivacyTrackingDomains = []`、`NSPrivacyCollectedDataTypes = []`、`NSPrivacyAccessedAPITypes` 已含 `FileTimestamp (C617.1)`（另见提审检查单关于 `UserDefaults / CA92.1` 的 P0 必查提示）。
> - `apps/ios/FolioZeroKit/Sources/FolioZeroKit/UI/PrivacyAuditSheetView.swift`：远端服务调试区已由 `#if DEBUG` 隔离，Release 商店版默认纯离线、无远端服务入口，且 `PrivacyFirewall.swift` 强制拦截原图/Base64/GPS/PII 外发。

| App Store Connect 问卷项 | 准确填写选项 | 源码实证依据 |
| :--- | :--- | :--- |
| **你或你的第三方合作伙伴是否从此 App 收集数据？** | **否，我们不从此 App 收集数据**（`Data Not Collected`） | `PrivacyInfo.xcprivacy` 中 `NSPrivacyCollectedDataTypes` 为空数组；Release 版纯端侧离线运行，无登录、无埋点、无崩溃上传、无广告 SDK；照片与草稿均停留在 App 私有沙盒内，不回传开发者或第三方服务器。 |
| **跨 App 追踪（Tracking）** | **否** | `NSPrivacyTracking = false`，无 IDFA / ATT 请求，无任何第三方广告或分析 SDK。 |
| **照片或视频（Photos or Videos）** | **不收集（Not Collected）** | 根据 Apple 隐私标签定义，「仅停留在设备本机、不离开设备的处理」不属于“收集（Collect）”。选片默认走系统零权限 `PhotosPicker`；可选本地胶卷推荐与导出存相册均在 iPhone 本机完成，原图 0 字节离机。 |
| **位置信息（Location）** | **不收集（Not Collected）** | 未引入 CoreLocation，且 `PrivacyFirewall.swift` 显式阻断所有经纬度/GPS 字段。 |
| **诊断与使用数据（Diagnostics / Usage Data）** | **不收集（Not Collected）** | 无 Firebase / Sentry / Umeng / Telemetry SDK；无任何统计上报请求。 |
| **用户标识与联系方式（Contact Info / Identifiers）** | **不收集（Not Collected）** | 零账号免登录；用户可选填写的末页藏书票私人献词与署名仅保存在本机沙盒/`UserDefaults`，零外发。 |
| **出口合规证明（Export Compliance）** | **否（不使用非豁免加密）** | `Info.plist` 已配置 `ITSAppUsesNonExemptEncryption = false`；仅使用系统 `CryptoKit` SHA-256 做本地缓存指纹与一致性校验（属于标准免申报范围）。 |
