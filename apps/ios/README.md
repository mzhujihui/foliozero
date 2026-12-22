# RollMorph iOS（SwiftUI + RollMorphKit）

原图 0 字节出手机的原生 SwiftUI A2UI 1.0 决策台与隐私 X 光核验端。

## 模块结构

- `RollMorphKit/`（SwiftPM 包，支持 iOS 17+ / macOS 14+）：
  - `CatalogRegistry.swift`：与 `spec/a2ui-catalog.v1.json` 1:1 对齐的三层组件白名单（6 通用原语 + 3 领域积木 + 5 排除在 Catalog 外的 Host Chrome）。
  - `ScoringEngine.swift`：端侧确定性 `weighted_sum` 打分与硬过滤引擎（拖动滑块 60fps 实时重排，0 网络请求）。
  - `PrivacyFirewall.swift`：协议层与发送层双重零原图硬断言 + Vision OCR 抽象 + 正则脱敏 + 手动补打码坐标模型。
  - `AgUiClient.swift`：下行 SSE 解析器 + 上行离散 `userAction`（显式禁止 `sendDataModel` 全量回传）+ 内置离线 JSONL 回放器。
  - `A2UISurfaceStore.swift` & `A2UIRendererView.swift`：A2UI 1.0 扁平组件表状态机、JSON Pointer 数据绑定与原生 SwiftUI 渲染器。
  - `HostChromeViews.swift`：宿主硬编码安全外壳（`PrivacyShieldHUD`、`ReasoningDrawer`、`SpeechSummaryBar`、`DestructiveConfirmSheet`、`FallbackErrorCard`）。
  - `PrivacyXRaySliderView.swift`：左右对比「隐私 X 光透视」滑块，支持点击画面手动补打码。
  - `RollMorphRootView.swift` & `RollMorphIntents.swift`：双黄金场景、零全库相册权限 `PhotosPicker`、混沌安全自测抽屉与 `OpenRollMorphIntent`。
- `RollMorphApp/`：最小化可运行 iOS App Xcode 工程，引用本地 `../RollMorphKit`。

## 快速运行与验证

### 1. 运行全套 SwiftPM 单元测试（无需模拟器，秒跑）

```bash
cd apps/ios/RollMorphKit
swift test
```

### 2. 构建 iOS 模拟器包

```bash
xcodebuild -project apps/ios/RollMorphApp/RollMorphApp.xcodeproj \
  -scheme RollMorphApp \
  -destination 'generic/platform=iOS Simulator' \
  build
```

### 3. 在 Xcode 中打开体验（零 API Key、零相册权限）

打开 `apps/ios/RollMorphApp/RollMorphApp.xcodeproj`，选择任意 iOS 17+ 模拟器运行即可默认进入「零 Key 离线回放」；若本地已启动 `pnpm run dev:server`（`http://127.0.0.1:8787`），可在顶部切换到「连接本地服务端」实时拉流。
