# FolioZero 项目级协作规则

本文件仅定义 **FolioZero（零印）** 专属工程红线与常用核验入口，不重复抄写全局规则。

## 1. 隐私与架构红线
- **原图 0 字节离机**：用户照片原图、缩略图、文件名、GPS、EXIF、本地路径、个人姓名等严禁进入任何出站载荷；所有出站数据必须经由 `PrivacyFirewall` / `OutboundPrivacyPayload` 校验。
- **iOS 17.0 最低部署目标**：`FolioZeroApp`（`IPHONEOS_DEPLOYMENT_TARGET = 17.0`）与 `FolioZeroKit`（`.iOS(.v17)`）保持 17.0 不变；凡使用 iOS 18+ 原生 API（`matchedTransitionSource`、`navigationTransition(.zoom)`、`onScrollGeometryChange`、`onScrollPhaseChange` 等）必须以 `#available(iOS 18.0, *)` 严格隔离并提供 iOS 17 降级路径。
- **离线优先与成片一致**：所有本地排版、调色、封面缓存与试翻均须在无网络状态下完整可用；封面与页数必须以确定性 `FolioOutputIdentity` 校验，严禁缓存演示态、临时预览或相册推荐缩略图。

## 2. MIT 开源洁净室红线
- 仓内代码、配置、脚本、文档、提交说明严禁出现：真实 Apple `DEVELOPMENT_TEAM` / 个人 Bundle ID、API Key / 私钥 / Token、局域网 IP、内部域名、本机绝对路径或 `.local/` 临时目录内容。
- 提交记录保持个人 Git 身份（`zhujihui <mzhujihui@163.com>`）、纯中文提交信息、无 `Co-Authored-By`、线性提交历史（合并前先 `rebase` 再 fast-forward）。

## 3. 全量验证命令
- Monorepo 合约与服务端门禁：`pnpm run verify`
- iOS Kit 全量单测（清理后 0 warnings）：`rm -rf apps/ios/FolioZeroKit/.build && swift test --package-path apps/ios/FolioZeroKit`
- iOS App 模拟器构建（0 errors 0 warnings）：
  `xcodebuild -project apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj -scheme FolioZeroApp -destination 'generic/platform=iOS Simulator' build`
- 动态交互/手势/形态切换/渲染刷新 15fps 防闪烁按需验收（改交互或刷新逻辑后执行并抽检连帧条）：`scripts/ios/verify-motion-flicker.sh`

## 4. 全局技能按需触发指针
- 涉及 iOS 界面、双色视觉、布局或动效验收时，按需加载全局 `mobile-ui-visual-loop` 执行分层 1:1 双色实拍核查。
- 涉及跨模块重构、端云职责划分或大型架构变更前，按需加载全局 `mobile-architecture-gate` 做只读架构体检。
