# FolioZero（零印）v1.0.0 App Store 提审预检清单与审核备注

> 基于 `main @ d9d3020` 只读源码核查生成，并在合入轨 A（`981736d` / 本分支 `a667e1f`）与轨 C 官方静态站后同步更新。原 P0 隐私清单项已补齐并加单测守门，包含全套 App Store 审核预检项与可直接粘贴给苹果审核员的中英双语审核备注（零账号开箱验证路径）。

---

## 一、提交前阻断级核查结果（实证只读审计）

### ✅ 已于轨 A 补齐并加单测守门（981736d）
- **`PrivacyInfo.xcprivacy` 已补齐 `NSPrivacyAccessedAPICategoryUserDefaults`（原因码 `CA92.1`）声明**
  - **源码实证**：`apps/ios/FolioZeroKit/Sources/FolioZeroKit/SurfaceStore.swift` 第 1359–1377 行调用了 `UserDefaults.standard`（读写 `foliozero.colophon.default_author.v1`，用于本机记住用户的末页藏书票署名）。
  - **现状**：**✅ 已于轨 A 补齐并加单测守门（`981736d`，本分支 `a667e1f`）**。`apps/ios/FolioZeroApp/PrivacyInfo.xcprivacy` 已同时声明 `NSPrivacyAccessedAPICategoryFileTimestamp`（`C617.1`）与 `NSPrivacyAccessedAPICategoryUserDefaults`（`CA92.1`），并由 `SimUXPolishRegressionTests.testPrivacyManifestDeclaresFileTimestampAndUserDefaultsCA92_1` 持续守门，防止 `ITMS-91053` 退包。

### 🟢 已确认通过的关键过审项
| 核查项 | 状态 | 源码 / 配置实证 |
| :--- | :---: | :--- |
| **Release / Debug `Info.plist` 隔离** | ✅ 通过 | Release `Info.plist` 已移除 `NSLocalNetworkUsageDescription`、`NSAllowsLocalNetworking` 与 `FolioZeroDefaultServerURL`（仅保留在 `Info-Debug.plist`），不会在商店版触发莫名其妙的局域网权限弹窗。 |
| **Release 版远端开发入口清理** | ✅ 通过 | `PrivacyAuditSheetView.swift` 开发者区已由 `#if DEBUG` 隔离，商店版无多余测试服务器表单，避免被审成“未完成开发菜单”。 |
| **加密出口合规声明** | ✅ 通过 | `Info.plist` 已设置 `ITSAppUsesNonExemptEncryption = false`。 |
| **全站中英双语本地化（zh-Hans + en · Guideline 2.3.3 闭环）** | ✅ 通过 | `FolioZeroKit` 与 `FolioZeroApp` 均已落地标准 `zh-Hans.lproj/Localizable.strings`、`en.lproj/Localizable.strings` 及双语 `InfoPlist.strings`（`project.pbxproj` 已注册 `zh-Hans` / `en` 变体组），全站书架、暗房主舞台、6 款 33³ LUT 胶片、样册拍同款胶囊、导出 2×2 面板、实播预览舞台、实体样机与隐私审计 100% 覆盖中英双语，英文 0 残留中文、0 第三方商标，由 `BilingualLocalizationGateTests` 持续守门，可直接提交中/美双区。 |
| **iOS 17.0 部署目标与无登录开箱** | ✅ 通过 | `CFBundleShortVersionString = 1.0.0`，`CFBundleVersion = 1`，支持仅竖屏（`UIInterfaceOrientationPortrait`），免注册免登录，飞行模式全功能可用。 |
| **隐私追踪与数据收集声明** | ✅ 通过 | `NSPrivacyTracking = false`，`NSPrivacyCollectedDataTypes = []`，零第三方 SDK，零广告，零内购。 |
| **FileTimestamp Required Reason API** | ✅ 通过 | `LocalAssetStore.swift` / `OutputIdentity.swift` 访问文件修改时间，`PrivacyInfo.xcprivacy` 已正确声明 `NSPrivacyAccessedAPICategoryFileTimestamp` + `C617.1`。 |
| **UserDefaults Required Reason API** | ✅ 已补齐 | **✅ 已于轨 A 补齐并加单测守门（`981736d`，本分支 `a667e1f`）**：`PrivacyInfo.xcprivacy` 已声明 `NSPrivacyAccessedAPICategoryUserDefaults` + `CA92.1`。 |

---

## 二、App Store 审核备注（App Review Notes · 直接复制粘贴）

### English Version (Recommended Primary for Apple Review Team)

```text
Thank you for reviewing FolioZero (零印).

1. No Sign-In / Offline-First Verification:
- FolioZero requires NO account, NO login, and NO network connection. You can test the entire app in Airplane Mode.
- No third-party analytics, ads, or cloud photo upload services exist in this release build. All Vision segmentation, 33³ Display-P3 LUT color grading, Metal GPU video rendering, and 300dpi A5 PDF generation run 100% on device.

2. Out-of-the-Box Walkthrough (2 Minutes):
- Step 1 (Zero-Permission Import): Tap the "+" button on the bookshelf and pick 3–9 photos via Apple's system PhotosPicker. No full Photo Library access prompt is required.
- Step 2 (Print Editions & Film LUTs): Switch between the 4 print editions (Warm Cotton, Daylight Press, Darkroom Noir, Silver Scope) in the "Edition" (版式) tab, then open the "Film" (胶片) tab to test the 6 built-in 33³ Display-P3 LUTs and the 0%–100% vernier intensity ruler.
- Step 3 (Ex Libris Colophon): Swipe to the final colophon page; tap the dedication or author signature to edit locally (stored strictly on device).
- Step 4 (4 Offline Endpoints): Open the "Export" (导出) tab to generate and preview:
  a) 5.8s Book-Flip Reveal Video (1080×1920 MP4 rendered on Metal GPU with toggleable Paper ASMR audio and Copper Micro-Stamp in the live preview stage);
  b) Seamless 2400×1600 wide cross-spread images;
  c) 1200×1600 0px-seam per-page save to Photos (triggers add-only Photos permission only when tapping Save);
  d) 300dpi A5 +3mm bleed print-ready PDF preview & export.

3. Optional Photo Library Permission Explanation:
- NSPhotoLibraryUsageDescription is ONLY requested if the user explicitly taps the optional "Recent Rolls" (自动发现待付印胶卷) card on the bookshelf to scan recent local photo groups on device. Declining it leaves all core features 100% usable via PhotosPicker.
- NSPhotoLibraryAddUsageDescription is ONLY requested when the user explicitly saves exported artwork or video to Photos.
```

### 简体中文对照版（供留档或中文备注补充）

```text
感谢审核零印（FolioZero）。

1. 零账号与纯离线核验：
- 本应用无需注册登录，不联网即可使用全部核心功能（可直接开启飞行模式核验）。
- Release 商店版不含任何云端照片上传、广告或第三方统计 SDK；所有主体分割、33³ Display-P3 胶片调色、Metal GPU 短片合成与 300dpi A5 PDF 排印均在 iPhone 本机离线完成。

2. 两分钟开箱验收路径：
- 第 1 步（免权限选片）：在书架页点击底部「+」，通过系统 PhotosPicker 任选 3–9 张照片，无需授予完整相册权限即可成刊。
- 第 2 步（刊格与胶片）：在底栏「版式」切换四套自有刊格（素棉日刊 / 日光画报 / 暗房黑刊 / 银盐宽幅），在「胶片」体验 6 款 33³ LUT 与游标尺浓度调节。
- 第 3 步（藏书票末页）：滑至末页版权页，轻点献词或署名可在本机直接编辑。
- 第 4 步（四终点导出）：进入「导出」面板，可依次预览并导出 5.8 秒翻书开箱短片（实播舞台支持原地切换纸声音轨与显影铜微戳）、微信跨页整图、小红书逐页存图及 A5 300dpi 带出血印刷 PDF。

3. 权限触发边界说明：
- 仅当用户主动点击书架上的「待付印胶卷」推荐卡片时，才会申请读取相册权限用于本机前台分组推荐；拒绝该权限不影响通过 PhotosPicker 使用全部功能。
- 仅当用户主动点击保存成片/短片到相册时，才会申请仅写入相册权限，绝不修改原照片。
```

---

## 三、提审上线最终检查清单（Pre-Submission Checklist）

- [x] **隐私清单补齐（P0）**：✅ 已于轨 A 补齐并加单测守门（`981736d`，本分支 `a667e1f`），已在 `apps/ios/FolioZeroApp/PrivacyInfo.xcprivacy` 补加 `NSPrivacyAccessedAPICategoryUserDefaults`（`CA92.1`）；提交前仍需 Archive 验证无 `ITMS-91053` 告警。
- [ ] **真机 Release 归档冒烟**：使用 Release 配置安装到真机，开启**飞行模式**完成一次「PhotosPicker 选 4 张 → 切 4 套刊格 → 调游标尺 → 导出 5.8s 短片（切纸声/微戳） → 预览 A5 PDF → 保存相册」。
- [ ] **Bundle ID / 签名核对**：本地私有 `.xcconfig`（不入开源仓）配置个人 Team ID 与正式 Bundle ID，确认 `CFBundleVersion` 递增。
- [x] **6.9" 宣传图上传（中/美双区语言一致性已闭环）**：v1.0 已原生支持全站中英双语（`zh-Hans` + `en`），真机/模拟器英文系统下全界面 0 残留中文，完全满足 App Store Guideline 2.3.3 要求，可直接同步提交中区（`docs/launch/appstore-screenshots/zh/`）与美区（`docs/launch/appstore-screenshots/en/`）各 5 张 `1320×2868` PNG。
- [ ] **6.5" 宣传图（如 App Store Connect 要求单独补传）**：运行 `node tools/launch_assets/render-assets.mjs --size 6.5 --only screenshots` 一键生成 `1284×2778` 中英双语套图并上传。
- [ ] **App Store Connect 隐私标签**：选择「否，我们不从此 App 收集数据（Data Not Collected）」，并填入隐私政策网址（对应仓内 `docs/site/privacy.html`，开启 GitHub Pages 即可用）与技术支持网址（对应仓内 `docs/site/support.html`，开启 GitHub Pages 即可用）。
- [ ] **App Icon 终检**：确认 `AppIcon-1024.png`（暖棉哑铜精修版）无透明通道（Alpha = false）且在浅/深主屏下清晰锐利。
- [ ] **MIT 开源洁净室复查**：确认提交至 GitHub 公开仓库前，无本机路径、无个人 Team ID、无私有证书或 `.local/` 临时文件。
