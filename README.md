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
├── scripts/checks/       # 零外部依赖契约门禁、跨端注册表差集扫描与端侧打分引擎单测
├── docs/                 # 架构决策记录（ADR）
├── apps/server/          # (Day 2) 轻量 TS (Hono) + AI SDK Core BYOK + Fake Provider
└── apps/ios/             # (Day 3+) 原生 SwiftUI A2UI 渲染器 + 端侧脱敏与隐私 X 光 + 分享扩展
```

## 快速校验（Day 1 契约与单测）

```bash
pnpm run verify:day1
```

## 架构决策文档

- [ADR-001: 协议分层、隐私边界与端侧计算分工](./docs/ADR-001-protocol-and-privacy.md)

## License

MIT
