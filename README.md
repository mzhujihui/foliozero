# RollMorph

**Camera Roll as Ephemeral Native UI** — 把你刚截的一组比价图或刚拍的一批连拍，在 **0 字节原图出手机** 的前提下，通过 **AG-UI + A2UI 1.0** 协议实时“长”成可滑动重排、可左滑淘汰的原生 SwiftUI 决策微应用。

> 截完比价图别再丢群里问了：分享给 RollMorph，隐私打码后现场长出专属原生对比台，原图一字节不出手机。

---

## 核心特性与设计原则

1. **单一交互语法，多场景无缝复用**
   - `选定一批图 → 端侧隐私核验 → 权重滑块重排 → 左滑淘汰 → 落地行动`
   - **场景 1（核心主角）**：截屏比价决策台（酒店 / 数码 / 租房 / 报价单），拖滑块在端侧 60fps 实时重算排位，不走网络请求。
   - **场景 2（跨场景验证）**：连拍废片淘汰，**100% 复用同一套 A2UI 积木**，以不透明图片 Token 本地直连高清照片。
2. **协议层锁死隐私（Zero-Raw-Image by Protocol）**
   - 主入口采用 iOS 系统分享扩展与前台 `PhotosPicker`，**零全库相册权限起步**。
   - 服务端与大模型只接收不透明图片 Token（`asset://batch/1`）与经用户在「隐私 X 光滑块」确认后的最小结构化字段，协议层与发送层双重拒绝原图二进制和未审核长文本。
3. **严格对齐公开协议标准（AG-UI × A2UI 1.0）**
   - **下行 SSE + 上行 HTTP POST**：标准 AG-UI 运行事件 + 扩展命名空间 `rollmorph.a2ui.v1` 承载标准 A2UI 1.0 扁平组件树与按路径增量更新。
   - **三层组件隔离**：App 写死的 **Host Chrome 宿主外壳**（隐私盾牌、思考折叠流、危险删除确认、兜底错误卡）与模型可组合的 **6 个通用原语 + 3 个领域积木** 严格解耦，绝不让模型控制危险操作入口。
4. **BYOK 模型无关 + 零 Key 离线秒开**
   - 通过锁版 Vercel AI SDK Core 兼容 OpenAI / Claude / Gemini / DeepSeek / Ollama；内置脱敏样例与 JSONL 回放剧本，无需配置 API Key、无需授权私人相册即可体验完整闭环。

---

## 目录结构

```text
rollmorph/
├── spec/                 # 单一真相源：AG-UI 事件、A2UI 1.0 Catalog、端侧打分表达式、隐私外发 Schema
├── fixtures/             # 双场景黄金 JSONL 回放剧本 + 畸形/越权混沌安全反例
├── scripts/checks/       # 零依赖契约门禁、Spec ↔ Server ↔ iOS 三方注册表双向差集门禁、端侧打分单测
├── docs/                 # 架构决策记录（ADR-001）
├── apps/server/          # Hono 轻服务端 + 锁版 AI SDK Core BYOK + 确定性 A2UI 投影器 + /mcp JSON-RPC 2.0 出口
├── apps/ios/             # 原生 iOS SwiftUI（RollMorphKit + RollMorphApp）：三层 A2UI 渲染器、隐私 X 光、60fps 本地重排、零 Key 回放
└── apps/inspector/       # 零后端静态 AG-UI × A2UI 1.0 协议时间轴回放与交互预览台（支持浅/暗双色与混沌测试）
```

## 快速体验与校验

### 1. 一键跑全仓契约、三方注册表与服务端单测

```bash
pnpm install
pnpm run verify
```

`pnpm run verify` 会依次执行：
- `check:spec`：校验 4 份 JSON Schema、黄金剧本、混沌反例，以及 **Spec ↔ Server ↔ iOS (`CatalogRegistry.swift`) 三方组件注册表双向差集门禁**
- `check:inspector`：校验静态协议回放台内嵌数据与 `spec/` / `fixtures/` 同步
- `test:checks` / `test:inspector` / `test:server`：打分引擎跨端一致性、协议回放器、隐私防火墙与 `/mcp` 全量集成测试

### 2. 运行 iOS 原生引擎单测与 Simulator App（零 Key 可体验）

```bash
# 运行 RollMorphKit 全部 19 项 Swift 单元测试（含与 JS 引擎 1:1 对齐的打分校验）
swift test --package-path apps/ios/RollMorphKit

# 在 Xcode 中打开即跑 iOS 模拟器（内置零 Key 离线回放与隐私 X 光）
open apps/ios/RollMorphApp/RollMorphApp.xcodeproj
```

### 3. 本地启动服务端（SSE + `/mcp`）与静态协议回放台

```bash
# 启动轻服务端（默认 Fake Analyzer 零 Key 模式，监听 http://127.0.0.1:8787）
pnpm run dev:server

# 启动零后端静态协议回放网页（浏览器访问 http://127.0.0.1:4173）
python3 -m http.server 4173 --directory apps/inspector
```

### 4. MCP 工具出口（`/mcp` JSON-RPC 2.0）

服务端在 `POST /mcp` 暴露标准 MCP 工具（支持 `initialize`、`tools/list`、`tools/call`）：
- `compare_options`：接收经隐私防火墙校验的脱敏结构化字段，返回确定性 A2UI 1.0 Surface 与排位结果
- `inspect_privacy_payload`：对候选请求体执行零原图隐私审计并返回拦截原因或安全载荷字节数

## 架构决策文档

- [ADR-001: 协议分层、隐私边界与端侧计算分工](./docs/ADR-001-protocol-and-privacy.md)
- [apps/ios/README.md](./apps/ios/README.md) · [apps/inspector/README.md](./apps/inspector/README.md)

## License

MIT
