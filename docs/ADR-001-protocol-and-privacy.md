# ADR-001: AG-UI 1.0 × A2UI v1.0 Protocol Alignment & Zero-Pixel Privacy Boundary

- **Status**: Accepted (v1.0)
- **Date**: 2026-12-22
- **Scope**: `spec/`, `scripts/checks/`, `apps/server/`, `apps/inspector/`, `apps/ios/`

## 1. Context

When building an AI-assisted editorial photo curation and darkroom application on mobile, four engineering anti-patterns repeatedly undermine user trust, performance, and protocol longevity:

1. **Uploading raw private photos or GPS metadata to cloud vision models**, causing severe privacy risk, slow cellular uploads, and high token costs.
2. **Allowing the model to emit security-critical host UI** (privacy confirmations, destructive delete dialogs, or native darkroom sliders), creating prompt-injection and UX-hijack surfaces.
3. **Shipping custom ad-hoc streaming formats or echoing full `dataModel` snapshots on every interaction**, breaking interoperability and bloating network round-trips.
4. **Delegating pixel-level color math or interactive slider recalculation to LLMs**, introducing arithmetic hallucination and ruining 60/120Hz ProMotion responsiveness.

FolioZero adopts the **"Understands Content, Never Touches Pixels"** principle and locks these boundaries directly into machine-checked JSON Schemas.

## 2. Decisions

### Decision A: Official AG-UI 1.0 Downstream SSE + Discrete Upstream HTTP POST
- Downstream SSE streams strictly conform to [`spec/ag-ui-events.schema.json`](../spec/ag-ui-events.schema.json) using official AG-UI 1.0 event names:
  `RUN_STARTED`, `TEXT_MESSAGE_START`, `TEXT_MESSAGE_CONTENT`, `TEXT_MESSAGE_END`, `STATE_SNAPSHOT`, `STATE_DELTA`, `CUSTOM`, `RUN_FINISHED`, `RUN_ERROR`.
- `timestamp` is an optional non-negative integer epoch in milliseconds (ISO date strings are rejected).
- `STATE_DELTA` uses standard RFC 6902 JSON Patch arrays under `delta` (legacy `patches` keys are forbidden).
- Every event carries a strictly contiguous 1-based `seq` (`1, 2, 3, ...`). Any gap (e.g., dropping frame 2 so `seq` jumps `1 → 3`) triggers `SEQ_GAP_DETECTED` and aborts surface rendering.
- Upstream interactions (`POST /v1/runs/:runId/actions`) transmit only discrete `userAction` intents (`lock_cover`, `unlock_cover`, `apply_manual_grade`, `relayout_narrative`, `grade_strategy`, `cull_frame`, `restore_frame`, `stop_run`, `undo_grade`). Full `sendDataModel` round-trips are forbidden on both `createSurface` and upstream actions (`FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN`).

### Decision B: Official A2UI v1.0 Envelopes Inside `foliozero.a2ui.v1`
- Declarative editorial surfaces travel inside AG-UI `CUSTOM` events with `name: "foliozero.a2ui.v1"` (reasoning traces travel separately under `foliozero.reasoning.v1`).
- Only official A2UI v1.0 top-level envelope commands are accepted: `createSurface`, `updateComponents`, `updateDataModel`, `deleteSurface`. Legacy envelope names (`beginRendering`, `surfaceUpdate`, `dataModelUpdate`) are deterministically rejected.
- Every `createSurface` must declare `catalogId: "foliozero.editorial.v1"` and an explicit `rootComponentId`. Missing roots or dangling `children` references fail closed into `FallbackErrorCard`.

### Decision C: Strict Boundary Between Host Chrome (5) and Editorial Catalog (7)
Defined in [`spec/a2ui-catalog.v1.json`](../spec/a2ui-catalog.v1.json) and enforced across `spec/`, `apps/server/src/catalog.ts`, `apps/inspector/`, and `apps/ios/FolioZeroKit` via bidirectional set-diff checks:

- **Host Chrome Excluded from Model Catalog (5 native-only components)**:
  1. `PrivacyAuditSheet` — sole owner of outbound payload inspection and explicit `userConfirmedAudit: true` consent.
  2. `DarkroomGradingDeck` — native CoreImage/Metal interactive darkroom vernier controls.
  3. `StrategySuggestionBar` — host-level approval bar gating batch grading or relayout execution.
  4. `LocalCullBasket` — destructive/culling confirmation boundary; models may never fabricate delete UI.
  5. `FallbackErrorCard` — deterministic safety card rendered on any protocol violation, hijack attempt, or unknown component.
- **Model-Composable Editorial Catalog (7 components)**:
  `HeroSpread`, `SplitSpread`, `FilmStrip`, `PaletteStrip`, `EditorialNote`, `GradeStrategyCard`, `SectionDivider`.

### Decision D: Zero-Raw-Image & Zero-Raw-GPS Outbound Semantic Contract
Enforced by [`spec/privacy-payload.schema.json`](../spec/privacy-payload.schema.json) on both client pre-flight and server ingress:
- **Zero library read permission by default**: cold launch never prompts for photo library read access; if a user explicitly opts in to local album recommendations, metadata and thumbnail clustering execute strictly on-device in the foreground only (ephemeral location distances are discarded immediately in memory), with 0 bytes of raw pixels or `PHAsset.localIdentifier` ever leaving the device.
- Photos are referenced solely via opaque `asset://<tripId>/<frameId>` tokens; local filesystem paths and `PHAsset.localIdentifier` values never leave the device.
- `additionalProperties: false` blocks undeclared fields. Recursive scanners reject image binary signatures (`data:image/`, `;base64,`, JPEG/PNG magic prefixes), image keys (`rawImage`, `imageBytes`, `imageBase64`, `base64`, `pixelBuffer`), raw GPS keys (`lat`, `lng`, `latitude`, `longitude`, `gps`, `coordinates`, `exactLocation`), and PII/raw OCR keys (`phone`, `email`, `idNumber`, `rawOcrText`).
- Spatial and temporal context is coarsened on device to human-readable `relativeStopLabel` (e.g., `Stop 01 · Morning Stone Alley`) and `capturedTimeBucket` (e.g., `07:30-08:00`).

### Decision E: Cloud Plans Narrative; Device Computes Grading Deterministically
- Cloud/agent models propose editorial narrative order, whitespace density, and group-alignment strategy suggestions.
- All color math follows [`spec/grading-math.schema.json`](../spec/grading-math.schema.json) and executes locally in deterministic code (`scripts/checks/grading-engine.mjs` and its native Swift counterpart):
  - Same-lighting `daylight` targets sync at `1.0×`; cross-lighting `golden_hour` targets apply deterministic `0.85×` damping.
  - `night_scene` and `portrait` frames are automatically excluded (`AUTO_EXCLUDED_NIGHT_SCENE`, `AUTO_EXCLUDED_PORTRAIT`) to protect shadow warmth and natural skin tones.
  - Culled, locked, and user-excluded frames are never modified.

## 3. Consequences

- **Positive**: Privacy guarantees are auditable in bytes (`0 B` raw pixels, ~3–4 KB semantic JSON) and verified by 11 automated chaos tests in CI.
- **Positive**: Native 60/120Hz ProMotion darkroom interaction works completely offline with 0 network requests during slider drags.
- **Trade-off**: Because the cloud never sees raw pixels, semantic caption nuance depends on the quality of on-device Vision/CoreImage tags and color clusters. This is an intentional privacy-first trade-off and improves automatically as on-device Apple Vision / Foundation Models evolve.
