# ADR-001: 协议分层、零原图隐私边界与端侧计算分工

- **状态**：已定稿（v1.0）
- **日期**：2026-12-22

## 1. 背景

在移动端构建 AI 声明式交互界面时，常见的 4 个工程反模式是：
1. 把私人截图或相册原图直接上传至云端多模态模型，引发强烈隐私焦虑与高昂流量/Token 成本；
2. 把宿主安全外壳（隐私盾牌、危险删除确认）混入大模型可生成的组件目录，导致模型越权控制危险入口；
3. 将每次滑块拖动都发往服务端重算或全量回传 `dataModel`，导致交互卡顿与协议膨胀；
4. 在纯原生相册场景中强行塞入 WebView（如 MCP Apps `iframe`）渲染原图，破坏原生帧率与安全沙盒。

## 2. 核心决策

### 决策 A：下行 SSE + 上行 HTTP POST（官方 AG-UI 承载 A2UI 1.0）
- SSE 仅作单向服务端事件下行，使用 AG-UI 官方事件名（`RUN_STARTED` / `TEXT_MESSAGE_*` / `STATE_SNAPSHOT` / `STATE_DELTA` / `CUSTOM` / `RUN_FINISHED` / `RUN_ERROR`）。
- A2UI 1.0 界面消息（`surfaceUpdate` / `dataModelUpdate` / `beginRendering` / `deleteSurface`）封装于 `CUSTOM` 事件的 `name: "rollmorph.a2ui.v1"` 扩展命名空间下。
- 客户端交互（左滑淘汰、追问、停止、确认落地）统一通过独立 HTTP POST 发送精简 `userAction`，禁止使用全量 `sendDataModel` 回传。

### 决策 B：三层组件隔离（Host Chrome / Primitives / Domain）
- **Host Chrome（不进模型 Catalog）**：隐私盾牌 HUD、思考折叠流、手选语音条、危险操作确认框、畸形包兜底错误卡，全部由客户端写死控制。
- **通用原语（6 个）**：`Stack`, `Text`, `Metric`, `Badge`, `ButtonBar`, `Chart`。
- **领域积木（3 个）**：`WeightSliderGroup`, `RankedSwipeList`, `LocalAssetGrid`。
- 遇到未注册组件或残缺字段时，渲染器必须降级展示兜底错误卡，严禁白屏或闪退。

### 决策 C：协议层零原图防线（Opaque Asset Token + 最小结构化外发）
- 客户端与服务端之间只传递不透明图片 Token（`asset://<batch>/<item>`），服务端永远接触不到 `PHAsset` 原图或 `localIdentifier`。
- 禁止上传图片二进制（`base64` / `data:image/`）或未经用户确认的自由 OCR 原始长文本；外发载荷仅包含用户在端侧「隐私 X 光滑块」确认后的结构化属性键值对。

### 决策 D：模型负责结构，端侧负责交互（受限打分表达式）
- 大模型仅输出「候选项 × 数值/枚举属性矩阵」、默认权重与受限的 `weighted_sum` 打分表达式。
- 权重滑块通过 JSON Pointer 绑定本地 `/weights`，用户拖动滑块时由端侧评分引擎在本地 60fps 实时重排，零网络延迟。

### 决策 E：为什么 MVP 暂不在 iOS 端嵌入 MCP Apps WebView 宿主
- 涉原图渲染必须留在 SwiftUI 原生层直接绑定本地资产，避免 Web 容器内存开销与跨层桥接风险；
- MCP 生态协同优先在服务端提供标准 `/mcp` tools 出口，iOS 端专注把原生 A2UI 体验打磨到极致。
