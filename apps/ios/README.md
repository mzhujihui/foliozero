# FolioZero iOS（FolioZeroKit + FolioZeroApp）

FolioZero 是一套面向 iOS 17+ / iOS 18+ 的暗房杂志引擎与原生 App，遵循「看得懂内容，摸不到像素（0 Bytes Raw Image）」与 AG-UI 1.0 / A2UI v1.0 协议单一真相源。

## 目录结构

- `apps/ios/FolioZeroKit/` — Swift Package（支持 iOS 17+ 与 macOS 14+ 单元测试）
  - `CatalogRegistry.swift` — 与 `spec/a2ui-catalog.v1.json` 三方双向差集校验的 7 个杂志积木与 5 个排除 Host Chrome
  - `GradingEngine.swift` — 与 `scripts/checks/grading-engine.mjs` 1:1 数学等价的端侧确定性同组调色算法（自动排除 `night_scene` 与 `portrait`）
  - `PrivacyFirewall.swift` — 零像素外发防火墙（拦截 Base64/原图、原始 GPS、PII/OCR、非不透明 Token 与整包 `sendDataModel` 回传）
  - `LocalAssetStore.swift` — ImageIO 三档下采样管线（分析 512px / 展示 1024px / 导出 2048px）与跨次追加稳定资产 ID 持久化
  - `OnDevicePhotoAnalyzer.swift` — 真实端侧 Vision（显著性裁切框、图像分类、FeaturePrint 重复聚类、iOS 18+ 美学评分与 iOS 17 降级）+ Laplacian 清晰度 + 5 色主色板提取
  - `DarkroomRenderer.swift` — 全 App 单实例 Metal `CIContext` 60fps 实时调色管线与 2048px 杂志成品长图离线合成器
  - `SurfaceStore.swift` — Local-First 磁盘持久化、Patch-in-Place 原子事务校验、锁定封面与手调参数保护、单步撤销与混沌安全自测
  - `AgUiClient.swift` — 可选连接本地 `:8787` 服务端的 AG-UI SSE 与离散 Action 客户端（离线零 Key 同样全链路可用）
  - `UI/` — 双色暗房杂志界面（暗房黑曜石 `#0A0A0B` + 展馆暖白棉纸 `#F6F4EF`），收敛为 3 个核心界面：杂志主画布、Halide 暗房触觉调色台、零像素外发透视与本地废片篮
  - `Resources/` — 内置 4 张洁净室 35mm 样片 JPG，首次打开零 Key 零权限即刻呈现完整画册
- `apps/ios/FolioZeroApp/` — 原生 iOS Xcode 工程（引用本地 `../FolioZeroKit`）

## 本地验证命令

```bash
# 1. 协议与三方注册表双向差集门禁
node scripts/checks/validate-spec.mjs

# 2. FolioZeroKit SwiftPM 全套单元测试（含真实 35mm 样片 Vision/CoreImage 分析与 2048px 导出）
swift test --package-path apps/ios/FolioZeroKit

# 3. FolioZeroApp iOS 模拟器构建
xcodebuild -project apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj \
  -scheme FolioZeroApp \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  build
```
