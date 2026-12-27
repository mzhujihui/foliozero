# 零印 · FolioZero iOS（FolioZeroKit + FolioZeroApp）

零印（FolioZero）是一套面向 iOS 17+ / Swift 6 的原生端侧电影暗房、物理排版约束求解与多页画刊引擎，严格遵循「原图 0 字节离开手机」与 AG-UI 1.0 / A2UI v1.0 协议单一真相源。

## 目录结构与核心能力

- `apps/ios/FolioZeroKit/` — Swift Package（支持 iOS 17+ 与 macOS 14+ 单元测试，共 **146 项全绿单测**，零编译警告）
  - `ArtboardDocument.swift` / `ArtboardConstraintSolver.swift` / `ArtboardNativeRenderer.swift` — `foliozero.artboard/1.0` 原生图形原语 DSL、5 套自研 33³ Display P3 `.cube` 电影 3D LUT 与暗房光学管线（AgX、Halation、Pro-Mist、Vision 主体追光、35mm 片门、仅采信真实 EXIF 的石英发光日期、弥散色度阻尼与内存警告缓存驱逐），以及 R1–R4 物理约束求解器（防裁脸/防低清放大、SAT 碰撞退避、CoreText 横竖排真字形测量、OKLCH / WCAG 暗底亮字高对比保护）+ Display P3 1200×1600 高清渲染器
  - `RealPhotoArtboardEngine.swift` / `OfflineArtboardDeckEngine.swift` / `ArtboardDirectorSeam.swift` — 5 大旗舰电影流派（富士封面刊、弥散光影集、撞色独立志、王家卫暗房、日系棉纸册）、50 张新建大卷自动分段选 18 张与单一有序入册名单、离线自动编排 3–9 页跨页无缝出血画刊（普通内页保段排版、零相邻重复、支持封面与尾页锁定、印样总览跨页联页卡与独立只读零缝隙横滑试翻、单图保全图/铜框自定焦点同源渲染）与无预设自由画报艺术总监接缝
  - `OnDevicePhotoAnalyzer.swift` — 端侧 Vision 1,303 类场景简报、主体清晰度评分、闭眼筛除、截图/文档过滤、影调直方图与 5 色主色板提取
  - `PhotoLibraryRecommendationEngine.swift` / `StreamingImportCoordinator.swift` / `LocalAssetStore.swift` — 默认零权限 `PhotosPicker` + 可选前台本地时空聚类胶卷推荐、文件级低内存流式导入（并发上限 <= 2）、iCloud 缺图明确提示、24 小时过期导出目录自动清理与 `SelfExportLedger` 导出防回环账本
  - `SocialPublishingEngine.swift` — 自然 / 克制 / 轻快三档人话配文生成（彻底去除工具说明书黑话），一键直通分享
  - `CatalogRegistry.swift` — 与 `spec/a2ui-catalog.v1.json` 及 `spec/artboard.v1.schema.json` 三方双向差集校验的组件与画报图元注册表
  - `GradingEngine.swift` / `DarkroomRenderer.swift` — 与 JS 端 1:1 数学等价的确定性同组调色同步（自动保护夜景与人像肤色）及单实例 Metal `CIContext` 导出管线
  - `PrivacyFirewall.swift` — 零像素外发防火墙与单次 SHA-256 字节绑定 `ConsentGrant`
  - `SurfaceStore.swift` / `ProjectArchiveStore.swift` / `A2UITransactionValidator.swift` / `ExportSessionGuard.swift` — 模块化状态内核、多作品原子持久化与损坏存档只读保护、本机常用胶片与精确浓度（0–100%）单槽持久化及跨作品原子套用/单步撤销、RFC 6902 原子事务校验与防跨项目串图及防重复保存统一 `ExportBindingKey`
  - `UI/`（`FolioZeroRootView.swift` / `FolioGalleryWallView.swift` / `RealPhotoArtboardStageView.swift` / `EditorialCarouselView.swift` / `DeckSeamlessFlipPreviewView.swift` / `FolioDialRail.swift` / `FolioWorkspaceChromeViews.swift` / `FolioExportAndImportActions.swift` / `PrivacyAuditSheetView.swift` 等）— 画廊墙首页（含外露快捷分享键与唯一 64pt 圆形快门键）、0.5 秒低清显影首帧、全屏暗房舞台（铜框单指拖焦点与保全图救裁切、印样跨页联页预览、独立只读横滑跨页试翻与设封面/设尾页）与 4 档磨砂拨盘轨（流派 / 胶片游标尺与常用胶片一键复用 / 文字 / 导出）
- `apps/ios/FolioZeroApp/` — 原生 iOS Xcode 工程（中文本地化桌面名 **「零印」**，英文名 **「FolioZero」**，内含 Apple 过审 `PrivacyInfo.xcprivacy` 隐私清单与 Release/Debug 双配置）

## 本地验证命令

```bash
# 1. 协议与三方注册表双向差集门禁（含 18 项混沌拦截）
pnpm run verify

# 2. FolioZeroKit SwiftPM 全套单元测试（146 项）
swift test --package-path apps/ios/FolioZeroKit

# 3. FolioZeroApp iOS 模拟器构建（零错误零警告）
xcodebuild -project apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj \
  -scheme FolioZeroApp \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro Max" \
  build
```
