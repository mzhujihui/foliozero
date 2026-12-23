# 零印 · FolioZero iOS（FolioZeroKit + FolioZeroApp）

零印（FolioZero）是一套面向 iOS 17+ / iOS 18+ 的端侧现画画报、物理排版约束求解与多页画刊引擎，遵循「看得懂内容，摸不到像素（0 Bytes Raw Image）」与 AG-UI 1.0 / A2UI v1.0 协议单一真相源。

## 目录结构

- `apps/ios/FolioZeroKit/` — Swift Package（支持 iOS 17+ 与 macOS 14+ 单元测试，共 85 项单测）
  - `ArtboardDocument.swift` / `ArtboardConstraintSolver.swift` / `ArtboardNativeRenderer.swift` — `foliozero.artboard/1.0` 原生画报 DSL 与 R1–R4 四道物理约束求解器（人脸/宠物防裁与防放大、SAT 分离轴碰撞退避、CoreText 横竖排真字形测量、OKLCH 对比度兜底）+ Display P3 1200×1600 高清渲染器
  - `ArtboardDirectorSeam.swift` / `RealPhotoArtboardEngine.swift` — 统一艺术总监协议接缝（100% 离线场景简报 / 端侧 Apple `FoundationModels` 0 字节离机 / 云端 BYOK 流），消费端侧 1,303 类 Vision `CollectionSceneBrief`、动物/人脸检测框与真实 EXIF 时间段，自动路由并排印 6 种纸感母版（「这一刻 / 小票单 / 萌宠记 / 打卡券 / 从头看 / 画刊页」），零捏造文案
  - `OnDevicePhotoAnalyzer.swift` — 端侧 Vision 1,303 类场景简报、512px 主体 ROI 拉普拉斯清晰度、EAR 闭眼筛除、截图/文档过滤、3 段影调直方图与 5 色主色板提取
  - `PhotoLibraryRecommendationEngine.swift` — 三档渐进相册权限、前台元数据优先时空聚类推荐与 `SelfExportLedger` 导出防回环账本
  - `CatalogRegistry.swift` — 与 `spec/a2ui-catalog.v1.json` 及 `spec/artboard.v1.schema.json` 三方双向差集校验的组件与画报图元注册表
  - `GradingEngine.swift` / `DarkroomRenderer.swift` — 与 JS 端 1:1 数学等价的确定性同组调色同步（自动保护夜景与人像肤色）及单实例 Metal `CIContext` 导出管线
  - `PrivacyFirewall.swift` — 零像素外发防火墙与单次 SHA-256 字节绑定 `ConsentGrant`
  - `SurfaceStore.swift` / `ProjectArchiveStore.swift` / `StreamingImportCoordinator.swift` / `A2UITransactionValidator.swift` / `ExportSessionGuard.swift` — 模块化状态内核：多作品原子持久化与迁移、百张流式导入与 Epoch 孤儿文件回滚、A2UI v1.0 与 `foliozero.artboard.v1` RFC 6902 原子事务校验、防跨项目串图 `ExportBindingKey`
  - `UI/`（`FolioZeroRootView.swift` / `FolioWorkspaceChromeViews.swift` / `FolioExportAndImportActions.swift` 等）— 零权限「活体原片 → 现画画报」首页、聚焦三大主格式（「画报 · 多页刊 · 九宫格」+ 二级「长图」）的自适应工作台（含按住「原片」X 光透视、护脸琥珀呼吸光晕与暖铜主角小钉）
- `apps/ios/FolioZeroApp/` — 原生 iOS Xcode 工程（中文本地化桌面名 **「零印」**，英文名 **「FolioZero」**，引用本地 `../FolioZeroKit`）

## 本地验证命令

```bash
# 1. 协议与三方注册表双向差集门禁
node scripts/checks/validate-spec.mjs

# 2. FolioZeroKit SwiftPM 全套单元测试（85 项）
swift test --package-path apps/ios/FolioZeroKit

# 3. FolioZeroApp iOS 模拟器构建
xcodebuild -project apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj \
  -scheme FolioZeroApp \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  build
```
