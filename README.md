# FolioZero

**Understands Content, Never Touches Pixels — Privacy-first iOS SwiftUI Editorial Photo Folio powered by AG-UI 1.0 & A2UI 1.0**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![Live Protocol Inspector](https://img.shields.io/badge/Live_Inspector-GitHub_Pages-0A0A0B?style=flat&logo=githubpages)](https://mzhujihui.github.io/foliozero/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

[Live Protocol Inspector](https://mzhujihui.github.io/foliozero/) · [简体中文](./README.zh-CN.md) · [ADR-001: Protocol & Privacy](./docs/ADR-001-protocol-and-privacy.md) · [ADR-002: Local-First & Patch-in-Place](./docs/ADR-002-local-first-and-patch-in-place.md)

---

FolioZero is a reference architecture and protocol implementation for turning a day of travel photos into a restrained, magazine-grade editorial folio **without ever uploading a single raw image pixel or raw GPS coordinate**.

On-device vision and color pipelines extract compact semantic summaries (opaque `asset://` tokens, aspect ratio, aesthetics/sharpness scores, scene category, dominant hex palette, saliency box, and relative stop labels). A swappable AG-UI 1.0 agent streams narrative curation and official A2UI v1.0 layout envelopes, while all interactive darkroom color grading and batch alignment math run deterministically on device.

---

## Architecture

```text
+-----------------------------------------------------------------------------------+
|                        iOS Device / Local Client (Local-First)                    |
|                                                                                   |
|  PhotosPicker (0-Permission Default) / Optional Foreground On-Device Album Feed    |
|   - 0 library read permission by default; opt-in local feed runs foreground-only  |
|        |                                                                          |
|        v                                                                          |
|  On-Device Vision & CoreImage Pipeline                                            |
|   - Aesthetics / sharpness pre-cull (burst duplicates & motion blur folded)       |
|   - Dominant 5-color hex palette, saliency box, scene category                    |
|   - Opaque handles: asset://<tripId>/<frameId>  (0 raw pixels, 0 raw GPS)         |
|        |                                                                          |
|        v                                                                          |
|  Host Chrome: PrivacyAuditSheet (explicit userConfirmedAudit: true)               |
|        |   Outbound JSON (~3.4 KB semantic summary · 0 B raw image · 0 GPS)       |
+--------|--------------------------------------------------------------------------+
         |
         |  AG-UI 1.0 Swappable Agent Seam (Cloud BYOK / Offline Replay / On-Device)
         |   - Downstream SSE: RUN_STARTED, TEXT_MESSAGE_*, STATE_SNAPSHOT,
         |                     STATE_DELTA (RFC 6902), CUSTOM, RUN_FINISHED
         |   - Upstream POST:  discrete userAction only (full sendDataModel banned)
         v
+-----------------------------------------------------------------------------------+
|                    Curator Agent / Reference Server (apps/server)                 |
|   - Zero-Raw-Image Privacy Firewall (rejects base64, GPS, PII, file:// paths)     |
|   - Editorial narrative & layout planner (BYOK LLM or zero-key FakeCurator)       |
|   - Deterministic A2UI v1.0 projector (`foliozero.editorial.v1`, 7 components)    |
|   - Streamable HTTP MCP endpoint (`POST /mcp`, JSON-RPC 2.0)                      |
+--------|--------------------------------------------------------------------------+
         |
         |  CUSTOM ("foliozero.a2ui.v1"): createSurface / updateDataModel /
         |                                updateComponents / deleteSurface
         v
+-----------------------------------------------------------------------------------+
|                   A2UI v1.0 Editorial Canvas & Native Darkroom                    |
|   - Editorial Catalog (7): HeroSpread, SplitSpread, FilmStrip, PaletteStrip,      |
|                            EditorialNote, GradeStrategyCard, SectionDivider       |
|   - Host Chrome (5, excluded from model catalog): PrivacyAuditSheet,              |
|     DarkroomGradingDeck, StrategySuggestionBar, LocalCullBasket, FallbackErrorCard|
|   - Deterministic On-Device Grading Engine (`grading-engine.mjs` / CoreImage):    |
|     60/120Hz ProMotion local preview, daylight/golden_hour damping (x0.85),       |
|     automatic night_scene & portrait protection, atomic undo snapshot             |
+-----------------------------------------------------------------------------------+
```

---

## Core Design Principles

1. **Understands Content, Never Touches Pixels (Protocol-Level Privacy Firewall)**
   - Outbound payloads are strictly validated against [`spec/privacy-payload.schema.json`](./spec/privacy-payload.schema.json).
   - Raw image bytes, `data:image/` URIs, Base64 blobs, raw GPS keys (`lat`/`lng`/`latitude`/`longitude`/`gps`/`coordinates`), raw OCR/PII keys (`phone`/`email`/`idNumber`/`rawOcrText`), and local filesystem paths are deterministically rejected before leaving the client and again at the server firewall.
   - Only opaque `asset://<tripId>/<frameId>` tokens, relative stop labels (e.g., `Stop 01 · Morning Stone Alley`), and coarse time buckets (`07:30-08:00`) cross the wire, gated by explicit `userConfirmedAudit: true`.

2. **Strict AG-UI 1.0 × A2UI v1.0 Alignment**
   - Downstream SSE uses official AG-UI 1.0 event types (`RUN_STARTED`, `TEXT_MESSAGE_*`, `STATE_SNAPSHOT`, RFC 6902 `STATE_DELTA`, `CUSTOM`, `RUN_FINISHED`, `RUN_ERROR`) with optional integer epoch-ms `timestamp` and strictly contiguous 1-based `seq` for gap detection (`SEQ_GAP_DETECTED`).
   - A2UI v1.0 envelopes (`createSurface`, `updateComponents`, `updateDataModel`, `deleteSurface`) ride inside `CUSTOM` events under namespace `foliozero.a2ui.v1`. Legacy envelopes and full `sendDataModel` round-trips are forbidden.
   - **Host Chrome Isolation**: 5 security- and pixel-critical native shells (`PrivacyAuditSheet`, `DarkroomGradingDeck`, `StrategySuggestionBar`, `LocalCullBasket`, `FallbackErrorCard`) are permanently excluded from the model catalog. Any hijack attempt or unregistered component triggers `FallbackErrorCard`.

3. **Deterministic On-Device Darkroom vs. Cloud Editorial Curation**
   - The agent proposes editorial sequence, typography tone, and group-grading strategy — it never performs interactive pixel math or LLM arithmetic.
   - Local group grading (`scripts/checks/grading-engine.mjs`) deterministically syncs `daylight` (`×1.00`) and `golden_hour` (`×0.85` cross-lighting damping), automatically excludes `night_scene`, `portrait`, locked, and culled frames, and records an atomic `undoSnapshot` for lossless one-tap rollback.

4. **Patch-in-Place Relayout with Lock Protection**
   - Asking the curator to switch narrative style (e.g., `editorial_classic` → `minimal_whitespace`) emits incremental `STATE_DELTA` + `updateDataModel` + `updateComponents` patches.
   - Locked cover frames and user-tuned `manualGrade` vectors (such as `-650K`) are enforced in `STATE_SNAPSHOT.lockedAssets`, server validation, and client replay (`LOCKED_FRAME_OVERWRITE_FORBIDDEN`).

---

## Status & Roadmap

FolioZero commits to transparent engineering status — distinguishing what is implemented and CI-verified today from what is planned next.

| Area | Component / Capability | Status | Notes |
| --- | --- | --- | --- |
| **Protocol & Spec** | 4 JSON Schemas (`ag-ui-events`, `a2ui-catalog.v1`, `privacy-payload`, `grading-math`) | **Implemented** | Verified by `pnpm run check:spec` |
| **Golden & Chaos Gate** | Kyoto 15-frame curation + 10-frame Patch-in-Place + 13 chaos/firewall cases | **Implemented** | Zero-dependency validator + 3-way `Spec <-> Server <-> Swift` registry diff |
| **Grading Math** | Deterministic on-device group grading engine & atomic undo snapshot | **Implemented** | 1:1 parity across `scripts/checks/grading-engine.mjs` and Swift `GradingEngine.swift` (auto-excludes `night_scene` & `portrait`) |
| **Reference Server** | Hono SSE `/v1/runs/stream`, `/v1/runs/:runId/actions`, `/mcp` JSON-RPC 2.0 | **Implemented** | Zero-key `FakeCurator` default + BYOK model adapter + real `stop_run` abort |
| **Web Experience & Inspector** | Zero-backend Experience-First Darkroom Showcase & AG-UI 1.0 × A2UI v1.0 Inspector (`apps/inspector/`) | **Implemented** | Darkroom Obsidian & Gallery Warm Paper themes, live Kelvin vernier dial (`-1500K..+1500K`), 13 chaos cases, live on GitHub Pages |
| **iOS Native Kit & App** | `apps/ios/FolioZeroKit` & `FolioZeroApp` (3-step Private Curation Editor, adaptive presentation engine with `PageSpec` WYSIWYG parity & ambient paper tinting, 3 contrasting built-in showcases, 3-tier opt-in foreground album recommendations + iOS 17 inline picker, 100-photo streaming import, multi-project dual-format editing, Display P3 page-by-page export, SHA-256 byte-bound `ConsentGrant`) | **Implemented** | 58 SwiftPM unit tests passing in macOS CI + verified on iOS Simulator & real iPhone hardware |
| **On-Device VLM Seam (Tier 2)** | `VisionCaptionProvider` Swift protocol for optional local FastVLM / MLX Swift captioner | **Interface Ready / Planned** | Protocol seam & `NoOpVisionCaptionProvider` implemented; optional quantized model download planned for v1.1 (see ADR-002) |
| **System Extensions** | iOS Share Extension & PhotoKit album write-back | **Planned** | Not implemented yet; FolioZero exports a brand-new 2048px poster and never silently auto-deletes library photos |

---

## Repository Structure

```text
foliozero/
├── spec/                  # Single source of truth: AG-UI 1.0, A2UI v1.0 catalog, privacy & grading schemas
├── fixtures/
│   ├── golden/            # Kyoto Citywalk semantic input, 15-frame curation & 10-frame Patch-in-Place JSONL
│   └── chaos/             # 13 deterministic privacy, stream & upstream-action violation fixtures
├── assets/samples/        # 12 clean-room 35mm mixed samples (9 curated incl. portrait & 2 night scenes + 3 cull frames)
├── scripts/checks/        # Zero-dependency spec/chaos gate, grading engine & 3-way Spec<->Server<->Swift registry diff
├── apps/
│   ├── ios/               # Native SwiftUI FolioZeroKit (58 tests) + FolioZeroApp (Adaptive Layouts / Auto-Recommendations)
│   ├── server/            # Hono SSE server, BYOK/Fake curator, privacy firewall, Patch-in-Place & /mcp
│   └── inspector/         # Zero-backend Experience-First Darkroom Showcase & Protocol Inspector (GitHub Pages)
└── docs/
    ├── ADR-001-protocol-and-privacy.md
    └── ADR-002-local-first-and-patch-in-place.md
```

---

## Quick Start

### 1. Install dependencies & run the full verification gate

```bash
pnpm install
pnpm run build:inspector
pnpm run verify
swift test --package-path apps/ios/FolioZeroKit
```

`pnpm run verify` + `swift test` verify the complete cross-stack contract:
1. `check:spec` — validates all 4 schemas, Kyoto golden sessions, all 13 chaos cases, and 3-way `Spec <-> Server <-> Swift CatalogRegistry.swift` registry parity.
2. `check:inspector` — verifies zero drift across `apps/inspector/data/scenarios.js`, `grading-engine.js`, and `samples/*.jpg`.
3. `test:checks` — unit tests for deterministic grading math, undo snapshots, and spec validators (10/10).
4. `test:inspector` — unit tests for Inspector replay, Patch-in-Place preservation, grading parity, view-state regressions, zero-CDN invariant, and 13 chaos cases (6/6).
5. `test:server` — TypeScript typecheck and integration tests for SSE streaming, real `stop_run` abort, Patch-in-Place lock enforcement, and `/mcp` JSON-RPC 2.0 tools (9/9).
6. `swift test` — native SwiftPM unit tests covering adaptive presentation & `PageSpec` parity, foreground metadata-first album recommendation & permission state machine, real EXIF timeline & saliency analysis, 100-photo streaming SHA-256 dedup, multi-project dual-format editing, Display P3 page-by-page export, byte-bound `ConsentGrant`, and unified single undo (58/58).

### 2. Run the Native iOS Darkroom App

```bash
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# Select an iOS 17+ Simulator (e.g. iPhone 17 Pro) and press Cmd+R — launches zero-key with 12 bundled mixed 35mm samples (9 curated + 3 auto-culled).
```

### 3. Launch the Zero-Backend Web Protocol Inspector

Open the hosted build at **[https://mzhujihui.github.io/foliozero/](https://mzhujihui.github.io/foliozero/)** or serve locally:

```bash
python3 -m http.server 4173 --directory apps/inspector
# Open http://127.0.0.1:4173
```

### 4. Run the Reference Server (Zero-Key Default + `/mcp`)

```bash
pnpm run dev:server
# Listening on http://127.0.0.1:8787
# GET  /health
# GET  /v1/catalog
# POST /v1/runs/stream
# POST /v1/runs/:runId/actions
# GET  /v1/runs/:runId/replay.jsonl
# POST /mcp  (tools: curate_folio, inspect_privacy_payload)
```

---

## Architecture Decision Records

- [ADR-001: AG-UI 1.0 × A2UI v1.0 Protocol Alignment & Zero-Pixel Privacy Boundary](./docs/ADR-001-protocol-and-privacy.md)
- [ADR-002: Local-First Persistence, Patch-in-Place Protection, Atomic Undo & Agent Seam](./docs/ADR-002-local-first-and-patch-in-place.md)
- [Web Protocol Inspector Guide](./apps/inspector/README.md)

## License

[MIT](./LICENSE)
