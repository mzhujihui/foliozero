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

## 3. Verification Criteria

- `pnpm run check:spec` verifies `kyoto-relayout-patch.jsonl` preserves locked cover & `-650K` grade and blocks `reject_overwrite_locked_cover`.
- `pnpm run test:checks` & `pnpm run test:inspector` verify lossless `applyGradePlanWithUndo` + `undoGradePlan` round-trips and cross-lighting damping math.
- `pnpm run test:server` verifies HTTP 400 `LOCKED_FRAME_OVERWRITE_FORBIDDEN` enforcement, real `AbortController` `stop_run` cancellation, and discrete `undo_grade` restoration.
