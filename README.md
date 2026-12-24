# FolioZero (零印)

**Understands Content, Never Touches Pixels — Zero-Pixel AI Art Director & Native Layout Solver for Everyday Photos on AG-UI 1.0 & A2UI 1.0**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![Live Protocol Inspector](https://img.shields.io/badge/Live_Inspector-GitHub_Pages-0A0A0B?style=flat&logo=githubpages)](https://mzhujihui.github.io/foliozero/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

[Live Protocol Inspector](https://mzhujihui.github.io/foliozero/) · [简体中文](./README.zh-CN.md) · [ADR-001: Protocol & Privacy](./docs/ADR-001-protocol-and-privacy.md) · [ADR-002: Local-First & Patch-in-Place](./docs/ADR-002-local-first-and-patch-in-place.md) · [ADR-003: Free-Form Primitives & Physical Solver](./docs/ADR-003-freeform-primitives-and-physical-solver.md)

---

FolioZero (**零印**) turns everyday camera-roll moments — dinner with friends, weekend pets, alpine ski runs, livehouse gigs, and city walks — into tactile, paper-crafted single-canvas artboards (`foliozero.artboard/1.0`, including 3-layer magazine-cover `matte: "person"` depth typography) and multi-page 3:4 zine carousels (`foliozero.artboard-deck/1.0`) **without fixed scene templates and without ever uploading a single raw image pixel, face bounding box, or raw GPS coordinate**.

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
| **Protocol & Spec** | 5 JSON Schemas (`ag-ui-events`, `a2ui-catalog.v1`, `artboard.v1`, `privacy-payload`, `grading-math`) | **Implemented** | Verified by `pnpm run check:spec` |
| **Golden & Chaos Gate** | Kyoto 15-frame curation + 10-frame Patch-in-Place + 12 bundled artboards + 18 chaos/firewall cases | **Implemented** | Zero-dependency validator + 3-way `Spec <-> Server <-> Swift` registry diff |
| **Grading Math** | Deterministic on-device group grading engine & atomic undo snapshot | **Implemented** | 1:1 parity across `scripts/checks/grading-engine.mjs` and Swift `GradingEngine.swift` (auto-excludes `night_scene` & `portrait`) |
| **Reference Server** | Hono SSE `/v1/runs/stream`, `/v1/artboards/stream`, `/v1/artboard-decks/stream`, `/v1/runs/:runId/actions`, `/mcp` JSON-RPC 2.0 (`curate_artboard`, `curate_artboard_deck`) | **Implemented** | Zero-preset LLM free-form `foliozero.artboard/1.0` & multi-page `foliozero.artboard-deck/1.0` composer (with 3-layer `matte: "person"` depth sandwich), incremental `streamObject`, page-granular RFC 6902 `patchArtboard` / `patchArtboardDeck`, bounded LRU/TTL `RunStore` |
| **Web Experience & Inspector** | Zero-backend Darkroom Showcase, AG-UI 1.0 × A2UI v1.0 Inspector & **R1–R4 Physical Solver X-Ray Lab** (`apps/inspector/`) | **Implemented** | Interactive 60fps headline drag vs face/pet safe zones, live `16×16` OKLCH contrast solver, 15s auto-demo cruise, zero external CDN |
| **iOS Native Kit & App** | `apps/ios/FolioZeroKit` & `FolioZeroApp` (`零印 · FolioZero`: modularized `SurfaceStore` kernel, 8-zone spatial negative-space cues & 3-layer `matte: .person` depth sandwich, free-form single-page & 3:4 multi-page zine deck AI directors + on-device Apple `FoundationModels` synthesis + airplane-mode fallbacks, tailored `post` share captions, R1–R4 physics constraint solver, Display P3 1200×1600 batch export) | **Implemented** | 87 SwiftPM unit tests passing + verified on iOS Simulator & real iPhone hardware |
| **On-Device VLM Seam (Tier 2)** | `VisionCaptionProvider` Swift protocol for optional local FastVLM / MLX Swift captioner | **Interface Ready / Planned** | Protocol seam & `NoOpVisionCaptionProvider` implemented; optional quantized model download planned for v1.1 (see ADR-002) |
| **System Extensions** | iOS Share Extension & PhotoKit album write-back | **Planned** | Share Extension planned; FolioZero saves Display P3 exports via add-only PhotoKit with `SelfExportLedger` loop prevention and never deletes original photos |

---

## Repository Structure

```text
foliozero/
├── spec/                  # Single source of truth: AG-UI 1.0, A2UI v1.0 catalog, privacy & grading schemas
├── fixtures/
│   ├── golden/            # Kyoto Citywalk semantic input, 15-frame curation & 10-frame Patch-in-Place JSONL
│   └── chaos/             # 18 deterministic privacy, A2UI & Artboard v1 violation fixtures
├── assets/samples/        # 12 clean-room 35mm mixed samples (9 curated incl. portrait & 2 night scenes + 3 cull frames)
├── scripts/checks/        # Zero-dependency spec/chaos gate, grading engine & 3-way Spec<->Server<->Swift registry diff
├── apps/
│   ├── ios/               # Native SwiftUI FolioZeroKit (87 tests) + FolioZeroApp (零印 · Free-Form Artboards, Multi-Page Zine Decks & R1–R4 Solver)
│   ├── server/            # Hono SSE server, zero-preset single/multi-page BYOK & Fake curators, privacy firewall, Patch-in-Place & /mcp
│   └── inspector/         # Zero-backend Experience-First Showcase & R1–R4 Physical X-Ray Lab (GitHub Pages)
└── docs/
    ├── ADR-001-protocol-and-privacy.md
    ├── ADR-002-local-first-and-patch-in-place.md
    └── ADR-003-freeform-primitives-and-physical-solver.md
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
1. `check:spec` — validates all 5 schemas (incl. `foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0`), Kyoto golden sessions, 12 bundled artboard documents, all 18 chaos cases, and 3-way `Spec <-> Server <-> Swift CatalogRegistry.swift` registry parity.
2. `check:inspector` — verifies zero drift across `apps/inspector/data/scenarios.js`, `grading-engine.js`, and 6 `samples/*.jpg`.
3. `test:checks` — unit tests for deterministic grading math, spatial negative-space privacy payload signals, undo snapshots, and A2UI / Artboard / ArtboardDeck validators (12/12).
4. `test:inspector` — unit tests for Inspector replay, Patch-in-Place preservation, R1–R4 Physical Solver X-Ray Lab, zero-CDN invariant, and chaos cases (7/7).
5. `test:server` — TypeScript typecheck and integration tests for zero-preset `foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0` generation, 7-stage LLM Auto-Healing Normalizer, 3-layer `matte: "person"` depth sandwich, incremental `streamObject` SSE, page-granular RFC 6902 `relayout_artboard` / `relayout_artboard_deck`, bounded LRU/TTL `RunStore`, and `/mcp` JSON-RPC 2.0 tools (16/16).
6. `swift test` — native SwiftPM unit tests covering 8-zone spatial negative-space extraction, 3-layer `matte: .person` depth sandwich & non-portrait swap pruning, multi-page `ArtboardDeck` live R1–R4 rendering & Display P3 1200×1600 batch export, in-place cooperative edit preservation, modularized `SurfaceStore` subsystems, 100-photo streaming SHA-256 dedup, byte-bound `ConsentGrant`, and unified single undo (87/87).

### 2. Run the Native iOS App (零印 · FolioZero)

```bash
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# Select an iOS 17+ Simulator (e.g. iPhone 17 Pro) and press Cmd+R — launches zero-key and zero-permission into the Live Raw-Input → Morphing Artboard Home (4 scenes × 3 moods), ready to pick real photos offline.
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
# GET  /v1/artboard-schema
# POST /v1/runs/stream
# POST /v1/artboards/stream
# POST /v1/artboard-decks/stream
# POST /v1/runs/:runId/actions
# GET  /v1/runs/:runId/replay.jsonl
# POST /mcp  (tools: curate_folio, curate_artboard, curate_artboard_deck, inspect_privacy_payload)
```

---

## Architecture Decision Records

- [ADR-001: AG-UI 1.0 × A2UI v1.0 Protocol Alignment & Zero-Pixel Privacy Boundary](./docs/ADR-001-protocol-and-privacy.md)
- [ADR-002: Local-First Persistence, Patch-in-Place Protection, Atomic Undo & Agent Seam](./docs/ADR-002-local-first-and-patch-in-place.md)
- [ADR-003: Zero-Preset Free-Form Graphic Primitives, Zero-Pixel Spatial Depth Cues & On-Device R1–R4 Physical Layout Solver](./docs/ADR-003-freeform-primitives-and-physical-solver.md)
- [Web Protocol Inspector Guide](./apps/inspector/README.md)

## License

[MIT](./LICENSE)
