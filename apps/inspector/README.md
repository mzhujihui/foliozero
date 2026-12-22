# FolioZero Protocol Inspector

零后端依赖、零外部 CDN 的静态 **AG-UI 1.0 × A2UI v1.0 暗房杂志协议回放台**，可直接部署至 GitHub Pages。

## 核心能力

- **暗房黑曜石 & 画廊纸感双色切换**：默认 Darkroom Obsidian (`#0A0A0B`)，一键切换 Gallery Warm Paper (`#F6F4EF`)。
- **Host Chrome 零原图隐私审计条**：常驻展示 `0 Bytes Raw Image`、`0 Raw GPS` 与脱敏语义 JSON 精确字节数，支持一键展开/复制完整外发载荷。
- **AG-UI 1.0 连续帧时间轴**：支持播放、暂停、单步、重置、终态、倍速与帧级语法高亮 JSON 审阅。
- **3 大协议模式一键切换**：
  1. **Kyoto 初次编排（15 帧）**：真实 4 张 35mm 样片渲染 `HeroSpread`、`PaletteStrip`、`SplitSpread`、`EditorialNote`、`FilmStrip`、`GradeStrategyCard`。
  2. **Patch-in-Place 叙事重排（10 帧）**：原地切换 `editorial_classic → minimal_whitespace`，直观验证锁定封面与 `-650K` 手调参数 100% 保留。
  3. **11 项混沌与防火墙反例自测**：涵盖原图偷渡、原始 GPS 泄露、删第 2 帧跳号（`SEQ_GAP_DETECTED`）、Host Chrome 劫持、越权覆盖锁图与全量 `sendDataModel` 回传拦截，全部触发确定性 `FallbackErrorCard` 或隐私阻断。
- **交互式色温游标刻度尺（`-1500K .. +1500K`）**：拖动实时 CSS filter 预览主图冷暖变化、毫秒级调用真实 `grading-engine.js` 计算同步目标与自动排除雨夜灯笼图，支持「应用到日景」与「一键撤销」。

## 本地预览与同步

```bash
# 同步 spec/、fixtures/、scripts/checks/grading-engine.mjs 与 assets/samples/*.jpg
pnpm run build:inspector

# 校验零漂移
pnpm run check:inspector

# 运行 Inspector 自动化单测
pnpm run test:inspector

# 启动本地静态服务预览（访问 http://127.0.0.1:4173）
python3 -m http.server 4173 --directory apps/inspector
```

## 部署至 GitHub Pages

直接将 `apps/inspector/` 作为静态站点发布目录即可，无构建器、无外部 CDN、无服务端依赖。
