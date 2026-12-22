# ADR-002: Local-First Persistence, Patch-in-Place Protection, Atomic Undo & Agent Seam

- **Status**: Accepted (v1.0)
- **Date**: 2026-12-22
- **Scope**: `spec/`, `scripts/checks/grading-engine.mjs`, `apps/server/`, `apps/inspector/`, `apps/ios/`

## 1. Context

Editorial photo curation is iterative, tactile, and frequently happens offline (on flights, trains, or areas with weak reception). Users lock a favorite cover image, dial in a manual `-650K` film look in the darkroom, and then ask the curator to rethink the layout style — expecting their manual craft to survive intact and any batch operation to undo cleanly in one tap.

This ADR records five foundational engineering decisions that govern FolioZero's client architecture, protocol state mutations, and memory envelope.

## 2. Decisions

### Decision 1: Local-First Persistence as the Primary Source of Truth
- Every folio project (selected asset tokens, on-device semantic summaries, cover lock flags, per-frame `manualGrade` vectors, active A2UI surface snapshot, and undo stack) is persisted locally first (SwiftData / local sandbox JSON on iOS; in-memory/local state in the zero-backend Inspector).
- The server (`apps/server/`) is stateless across process restarts and acts solely as an optional curation/MCP collaborator. A user can reopen a curated folio, adjust Kelvin/contrast/fade/grain locally, undo batch syncs, and export completely offline.
- Bundled golden JSONL transcripts (`fixtures/golden/*.jsonl`) allow zero-key, zero-network verification and demo playback on any freshly installed build.

### Decision 2: Patch-in-Place Relayout with Triple-Enforced Lock & Manual-Grade Protection
When the user requests a narrative relayout (for example, `"改成极简留白风，保留封面"` transitioning `editorial_classic → minimal_whitespace`):
- The run starts with `STATE_SNAPSHOT` declaring `lockedAssets` (recording `locked: true`, `role: "cover"`, and the exact `manualGrade` vector such as `{ tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12 }`).
- The curator emits incremental `STATE_DELTA` (RFC 6902), `updateDataModel` (`/layoutMeta`), and `updateComponents` patches on the **existing `surfaceId`** — never tearing down the surface or resetting user darkroom edits.
- **Triple Enforcement**:
  1. **Spec & CI Gate** (`scripts/checks/validate-spec.mjs`): rejects any stream whose `HeroSpread`, `/frames`, or `/layoutMeta` attempts to replace a locked cover token, set `locked: false`, or mutate a locked frame's `manualGrade` (`LOCKED_FRAME_OVERWRITE_FORBIDDEN`).
  2. **Server Action Guard** (`apps/server/src/app.ts`): returns HTTP 400 `LOCKED_FRAME_OVERWRITE_FORBIDDEN` if an action requests overriding a locked cover, resetting its grade, or culling a locked asset.
  3. **Client Renderer Guard** (`apps/inspector/protocol-engine.js` & iOS `A2UISurfaceStore`): blocks violating patches before state commit and degrades safely to `FallbackErrorCard`.

### Decision 3: Atomic Undo Snapshots for Batch Darkroom Sync
- Before applying any group grading plan (`applyGradePlanWithUndo`), the local grading engine captures an immutable `undoSnapshot` containing:
  - `snapshotId`, `createdAt`, `referenceAssetToken`, `affectedTokens`, and `previousGrades` (mapping each affected token to its exact prior `manualGrade` object or `null` when previously ungraded).
- Applying a batch sync and pushing its `undoSnapshot` occur as one atomic state transition.
- Invoking `undoGradePlan` restores every affected frame to its exact prior state (including deleting `manualGrade` keys that did not exist before the sync), preventing partial writes or drift across repeated apply/undo cycles.

### Decision 4: ImageIO Tiered Thumbnail Decoding & Memory Budget (iOS Target)
Rendering high-resolution 12MP–48MP mobile photos in an editorial scroll view plus a live CoreImage darkroom preview will OOM if full-resolution bitmaps are decoded eagerly. The iOS architecture enforces a three-tier ImageIO (`CGImageSourceCreateThumbnailAtIndex`) decoding budget:

| Tier | Target Surface | Max Pixel Dimension | Caching Policy |
| --- | --- | --- | --- |
| **Tier 1 (Contact Sheet)** | `FilmStrip`, `GradeStrategyCard` mini-thumbs | `240–320 px` | Lightweight LRU memory cache |
| **Tier 2 (Editorial Canvas)** | `HeroSpread`, `SplitSpread` | `1200–1600 px` (display-scale matched) | Bounded LRU cache evicted under memory pressure |
| **Tier 3 (Darkroom Viewport / Export)** | `DarkroomGradingDeck` live Metal `CIContext` & final export | Screen-width proxy for 60/120Hz ProMotion scrubbing; full-res decode only on explicit export | Single active Metal texture; released immediately when leaving darkroom |

- `kCGImageSourceCreateThumbnailWithTransform: true` and `kCGImageSourceShouldCacheImmediately: true` prevent orientation bugs and main-thread decode stalls during scrolling.
- Real-time darkroom scrubbing evaluates `CIFilter` chains on the Tier-3 screen proxy via GPU-backed `CIContext`, targeting smooth 60/120Hz ProMotion feedback with zero network I/O.

### Decision 5: Swappable AG-UI 1.0 Agent Seam (Cloud BYOK ↔ Offline Replay ↔ On-Device LLM)
- The UI layer depends exclusively on an abstract AG-UI 1.0 event stream (`AsyncSequence<AgUiEvent>` on iOS / `replaySessionToFrame` in the Web Inspector) rather than any vendor SDK or HTTP transport detail.
- Three concrete backends sit behind the exact same seam without changing a single line of A2UI v1.0 rendering or darkroom code:
  1. **Offline Golden Replay**: streams local JSONL transcripts for deterministic QA and zero-key onboarding.
  2. **Reference Cloud / BYOK Server**: streams SSE from `apps/server/` (using zero-key `FakeCurator` or user-supplied API keys).
  3. **Planned On-Device Small Model**: plugs Apple Foundation Models or local CoreML/MLX models directly into the client-side AG-UI producer for 100% air-gapped curation.

## 3. On-Device Visual Understanding Upgrade Ladder（端侧视觉理解三阶演进路线）

### The Real Tradeoff: Coarse On-Device Labels vs. Cloud Multimodal Vision

Enforcing a hard **0 Bytes Raw Image** boundary creates a real, non-trivial editorial tradeoff that FolioZero explicitly confronts rather than hand-waving away:

- **Cloud Multimodal Vision (uploading photos / thumbnails)** gives a frontier LLM rich, nuanced reading of framing, micro-expressions, architectural texture, and storytelling continuity — **but** it inevitably ships user pixels off-device, breaks the zero-raw-image guarantee, increases upload latency/cost, and expands the privacy blast radius.
- **Pure Classical On-Device Classifiers (e.g., `VNClassifyImageRequest`)** cost zero extra bundle size and run in tens of milliseconds on-device — **but** coarse taxonomy tags (`"architecture"`, `"street"`, `"outdoor"`) alone under-describe lighting mood, tonal balance, subject prominence, and the photographer's narrative intent.

To close the editorial quality gap **without ever crossing the zero-pixel privacy boundary**, FolioZero adopts a three-rung **On-Device Visual Understanding Upgrade Ladder**:

| Rung | Status | Signal Added to Privacy-Safe Summary | Bundle & Runtime Cost |
| --- | --- | --- | --- |
| **Rung 1: Structured Photometric & Saliency Telemetry** | **Shipped (v1.0)** | `CIAreaHistogram` 3-band tonal distribution (shadows / midtones / highlights), attention saliency subject-area ratio, boolean portrait/person flag (`hasPeople`), and sanitized environment keywords | **0 MB** extra app size; `< 20 ms` on 512px proxy |
| **Rung 2: On-Device VLM as "Local Eyes" (`VisionCaptionProvider`)** | **Planned (v1.1 · Swift Seam Reserved)** | Optional on-device VLM (**FastVLM** / **SmolVLM2** / **MLX Swift Qwen2.5-VL-3B**) generates a ~25-word sanitized photographic caption per kept frame locally; cloud LLM stays strictly in the "Editorial Director" role | **1.2–2.0 GB** opt-in on-demand model download; **~2.5 GB** peak RAM; **0.6–1.5 s / frame** on Apple Silicon |
| **Rung 3: 3-Second Optional `narrativeAnchor`** | **Shipped (v1.0)** | User-provided short thematic anchor (e.g., `"京都雨后建筑散步"` or a one-tap mood chip) passed alongside sanitized frame metadata | **0 MB**; ~3 seconds of optional user intent with highest editorial leverage |

### Rung-by-Rung Architectural Details

1. **Rung 1 — Photometric & Compositional Signals (Shipped, 0 MB Bundle Cost)**
   - Beyond coarse Vision taxonomy tags and 5-color dominant palettes, on-device analysis extracts deterministic visual structure that directly drives editorial layout and grading:
     - **`CIAreaHistogram` three-band tonal histogram**: quantifies shadow / midtone / highlight energy so the curator distinguishes moody low-key alleys from high-key concrete minimalism without seeing pixels.
     - **Saliency subject-area ratio**: derived from `VNGenerateAttentionBasedSaliencyImageRequest` bounding-box coverage and offset to choose between full-bleed `HeroSpread` and asymmetric `SplitSpread` pairings.
     - **Boolean person/portrait presence flag**: detects human presence locally so both the curator and the deterministic `GradingEngine` protect skin tones and weight people-centric frames appropriately — without transmitting faces, bounding boxes of identities, or biometric embeddings.
     - **Sanitized environment vocabulary**: normalizes coarse Vision identifiers into clean, PII-free photographic atmosphere descriptors.
2. **Rung 2 — Local VLM Eyes + Cloud Editorial Brain (v1.1 Planned, Swift `VisionCaptionProvider` Seam Reserved)**
   - The iOS analysis pipeline reserves an async Swift protocol seam (`VisionCaptionProvider`) so Rung 2 plugs in cleanly without changing the Privacy Firewall, AG-UI transport, or A2UI renderer.
   - **Role split**: an opt-in local Vision-Language Model (evaluating **FastVLM**, **SmolVLM2**, and **MLX Swift Qwen2.5-VL-3B**) acts strictly as the **local eyes**, reading the Tier-2 local bitmap in-memory and emitting a compact ~25-word photographic caption (lighting direction, subject posture, architectural texture — passed through the same PII/OCR sanitizer). The cloud LLM remains the **editor-in-chief**, focusing on cross-frame pacing, spread rhythm, and editorial copywriting.
   - **Honest Resource Envelope**: we explicitly document the physical costs rather than marketing local VLMs as "free" — users opt into a **1.2–2.0 GB** on-demand model download, **~2.5 GB** peak unified memory footprint during inference, and **0.6–1.5 s per image** latency (subject to thermal throttling on older devices). Devices under memory pressure or without the optional pack degrade seamlessly to Rung 1.
3. **Rung 3 — 3-Second Optional `narrativeAnchor` (Shipped)**
   - Even a cloud multimodal model cannot read the photographer's personal backstory (why a rainy alley mattered, or whether the tone should feel melancholic vs. architectural).
   - Allowing the user to optionally enter or tap a short `narrativeAnchor` before curation bridges the largest semantic gap in under 3 seconds at zero privacy or compute cost, anchoring the cloud curator's headline voice, section pacing, and caption tone.

## 4. Verification Criteria

- `pnpm run check:spec` verifies `kyoto-relayout-patch.jsonl` preserves locked cover & `-650K` grade and blocks `reject_overwrite_locked_cover`.
- `pnpm run test:checks` & `pnpm run test:inspector` verify lossless `applyGradePlanWithUndo` + `undoGradePlan` round-trips and cross-lighting damping math.
- `pnpm run test:server` verifies HTTP 400 `LOCKED_FRAME_OVERWRITE_FORBIDDEN` enforcement, real `AbortController` `stop_run` cancellation, and discrete `undo_grade` restoration.
