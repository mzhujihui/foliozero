# ADR-003: Zero-Preset Free-Form Graphic Primitives, Zero-Pixel Spatial Depth Cues & On-Device R1–R4 Physical Layout Solver

- **Status**: Accepted (v1.0)
- **Date**: 2026-12-23
- **Scope**: `spec/artboard.v1.schema.json`, `spec/privacy-payload.schema.json`, `spec/ag-ui-events.schema.json`, `scripts/checks/validate-spec.mjs`, `apps/server/`, `apps/inspector/`, `apps/ios/FolioZeroKit/`

## 1. Context

Early consumer photo-layout tools — and early iterations of FolioZero's real-photo engine — route user photos into a fixed enum of pre-built scene or slide templates (for example, 6 single-canvas styles or 5 rigid carousel slide archetypes such as `Cover` / `Hero` / `Diptych` / `Quote` / `Colophon`).

While fixed template enums guarantee predictable geometry, they impose an **artificial quality ceiling**:
1. **Model-capability decoupling**: When foundation models improve in spatial reasoning, typography, and editorial taste, a 6-template router only gets slightly better at picking `1 of 6` boxes. Visual output never transcends the hardcoded slots.
2. **Long-tail lifestyle blindness**: Real camera rolls span alpine skiing, livehouse gigs, pottery workshops, night markets, baby milestones, and exhibition tickets. Forcing every memory into a fixed preset produces repetitive "template fatigue."
3. **Blind zero-pixel composition**: Under FolioZero's strict **0 Bytes Raw Image / 0 Face Bounding Boxes on Wire** privacy invariant ([ADR-001](./ADR-001-protocol-and-privacy.md)), an agent without coarse spatial cues cannot tell where calm sky/wall negative space sits or whether a portrait supports magazine-cover subject foreground layering.

This ADR establishes FolioZero's core generative layout architecture: **unconstrained LLM composition over expressive graphic primitives (`foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0`), guided by privacy-safe spatial signals and guaranteed safe by an on-device R1–R4 physical constraint solver.**

## 2. Decisions

### Decision 1: Eliminate Preset Scene & Slide Ceilings in Favor of Expressive Graphic Primitives
- Foundation models (both cloud BYOK via `OpenAICompatibleCurator` and air-gapped on-device Apple `FoundationModels` via `OnDeviceFoundationModelArtboardDirector`) directly author full `foliozero.artboard/1.0` (`1200×1600` to `1200×4800`) and multi-page `foliozero.artboard-deck/1.0` (`1–12` `1200×1600` 3:4 pages) node trees rather than selecting from preset layout enums.
- The primitive vocabulary in [`spec/artboard.v1.schema.json`](../spec/artboard.v1.schema.json) acts like vector paper, ink, and darkroom masks rather than rigid templates:
  - **8 vector, typographic & photographic primitives**: `rect`, `circle`, `ellipse`, `line`, `path` (bounded SVG subset), `punch` (destination-out ticket perforations and notches), `photo` (6 procedural masks: `rect`, `rounded`, `arch`, `circle`, `ellipse`, `polaroid`, plus `matte: "none" | "person"`), and `text` (`horizontal-tb` & East Asian `vertical-rl`, 18 registered font families with validated weight matrices, and 6 honest `bind` keys).
  - **5 tactile paper substrates**: `none`, `thermal`, `newsprint`, `kraft`, and `washi`, paired with frame-sampled 5-color palettes and custom `designSystem` tokens.
  - **Authored social copy (`post`)**: Both single-canvas documents and multi-page decks carry LLM-authored `post` (`title`, `caption`, `tags`), wired directly into native export and share sheets without generic boilerplate fallback overwriting them.
- Procedural heuristics (`RealPhotoArtboardEngine` 6-archetype offline layouts and offline multi-page fallback) remain strictly as **zero-network / airplane-mode instant fallbacks** and never constrain AI-curated output.
- Subsequent light user edits on iOS (editing headline/caption text, switching paper grain, swapping frames, locking cover) **hydrate and preserve the live AI node tree in place** rather than collapsing back to procedural templates.

### Decision 2: Zero-Pixel Spatial & Depth Signals (`negativeSpaceZones` & `supportsPersonMatte`)
To let an art-director LLM compose daring editorial layouts without ever seeing pixels or biometric coordinates, [`spec/privacy-payload.schema.json`](../spec/privacy-payload.schema.json) extends each `SemanticFrame` with four coarse, non-identifying spatial cues computed locally on the 512px proxy:

| Field | Type & Domain | Privacy & Editorial Semantics |
| --- | --- | --- |
| `negativeSpaceZones` | Up to 8 outer `3×3` grid tokens (`top_left`, `top_center`, `top_right`, `mid_left`, `mid_right`, `bottom_left`, `bottom_center`, `bottom_right`) | Sampled locally from low-gradient luminance variance (`std < 0.125`) strictly outside expanded face, pet, and primary saliency boxes. Tells the LLM where calm sky, wall, or table space exists for clean typography — exposing **zero** pixel bitmaps or face coordinates. |
| `supportsPersonMatte` | `boolean` | `true` only when local portrait segmentation (`VNGeneratePersonSegmentationRequest` / foreground portrait isolation) confirms a clean foreground human silhouette suitable for magazine-cover depth layering. |
| `containsPet` | `boolean` | Coarse boolean flag from local `VNRecognizeAnimalsRequest` so copy, motifs, and safe-crop expectations acknowledge pets without transmitting animal bounding boxes. |
| `groupScale` | `"none" \| "solo" \| "duo_trio" \| "group"` | Coarse cardinality bucket replacing exact face counts on the wire (`detectedFaceCount` and `peopleCountBucket` remain strictly banned on outbound JSON). |

### Decision 3: 3-Layer Magazine-Cover `matte: "person"` Depth Sandwich
When `supportsPersonMatte: true` and upper `negativeSpaceZones` (`top_left` / `top_center` / `top_right`) are available on a hero portrait, the LLM can author a 3-layer **Depth Sandwich** inside `nodes` (ordered back-to-front):
1. **Layer 1 — Full Photo Base**: `{ type: "photo", assetToken: T, x, y, w, h, matte: "none" }` rendering the natural background and lighting context.
2. **Layer 2 — Behind-Subject Masthead**: `{ type: "text", ... }` positioned inside the frame's `negativeSpaceZones` so display typography tucks naturally behind the subject's shoulders or crown while remaining clear of the face.
3. **Layer 3 — Registered Foreground Cutout**: `{ type: "photo", assetToken: T, x, y, w, h, matte: "person" }` aligned 1:1 with Layer 1's `(x, y, w, h)`, rendered on-device via `VNGeneratePersonSegmentationRequest` alpha compositing.
- **Graceful Degradation & Swap Safety**: If a device runs in simulator/fallback mode without segmentation masks, or if the user swaps `assetToken` onto a non-portrait photo (`supportsPersonMatte == false`), the renderer and `SurfaceStore` automatically prune redundant `matte: "person"` overlay clones so the masthead remains legible and never renders double-stacked opaque photos.

### Decision 4: Multi-Page Free-Form Zine Protocol (`foliozero.artboard-deck/1.0`)
- Multi-page carousels (such as 3:4 social zine posts) use `schemaVersion: "foliozero.artboard-deck/1.0"`, carrying `deckId`, `aspectRatio` (`"3:4"` -> `1200×1600`), `1–12` full free-form `ArtboardDocument` pages (`pages[]`), and deck-level `post`.
- **AG-UI 1.0 Transport & Page-Granular Patching**:
  - Initial streaming uses `CUSTOM` namespace `"foliozero.artboard.v1"` with envelope `updateArtboardDeck` over `POST /v1/artboard-decks/stream` (and MCP tool `curate_artboard_deck`).
  - Iterative restyling (`relayout_artboard_deck`) emits `patchArtboardDeck` containing RFC 6902 JSON Patch operations (`replace` / `add` / `remove` on `/pages/<index>/...` or `/post`), avoiding full-deck re-transmission when only individual slides or copy change.
- **Scoped Locked-Cover Invariant**: When the user locks a cover (`userLockedCoverToken`), `validateArtboardDeck` and iOS `A2UITransactionValidator` enforce `LOCKED_FRAME_OVERWRITE_FORBIDDEN` on **Page 1 (`pages[0]`)**'s primary hero photo, while allowing **Pages 2..N (`pages[1...]`)** to freely sequence the remaining kept frames across spreads, diptychs, detail callouts, and colophons.

### Decision 5: Division of Labor — Unconstrained Cloud Creativity × Deterministic On-Device R1–R4 Physics
Removing preset templates does **not** mean trusting raw LLM coordinates blindly. FolioZero pairs unconstrained primitive generation with deterministic client-side guardrails:

| Layer | Responsibility | Guarantee |
| --- | --- | --- |
| **Upstream LLM & Server Normalizer** (`apps/server/src/artboard-schema.ts`) | Composes editorial narrative, visual metaphors, typography hierarchy, vector accents, and multi-page shot pacing; normalizes minor LLM formatting quirks before emission. | Creative ceiling scales directly with frontier and on-device model capability. |
| **Protocol & Transaction Firewall** (`validate-spec.mjs` & `A2UITransactionValidator.swift`) | Verifies `Spec <-> Server <-> Swift` primitive parity, honest `bind` keys, eligible `assetToken` references, node/path budgets, and Page-1 locked-cover preservation (`LOCKED_FRAME_OVERWRITE_FORBIDDEN`). | Zero hallucinated facts, zero unauthorized cover overwrites, atomic rollback on malformed patches. |
| **On-Device R1–R4 Physical Constraint Solver** (`ArtboardConstraintSolver.swift`) | Binds local full-res bitmaps + local-only face/pet boxes in `< 30 ms`: **R1** safe crop & `<95%` shaped-mask fallback without upscaling; **R2** 8-direction SAT push-off away from faces/pets; **R3** CoreText horizontal & `vertical-rl` glyph fitting; **R4** `16×16` pixel luminance sampling + OKLCH lightness shift / frosted `autoBadge` for WCAG 4.5:1 (3.0:1 large display) contrast. | Every exported `1200×1600` Display P3 single page or multi-page deck protects every smile and guarantees crisp legibility — without a single pixel ever leaving the phone. |

## 3. Verification Criteria

- `node scripts/checks/validate-spec.mjs` validates `spec/artboard.v1.schema.json` (`foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0`), `spec/privacy-payload.schema.json` spatial cues, all 18 chaos fixtures, and 3-way `Spec <-> Server <-> Swift CatalogRegistry.swift` parity.
- `apps/server/test/server.test.ts` verifies zero-preset free-form single-canvas and multi-page SSE streaming (`/v1/artboards/stream`, `/v1/artboard-decks/stream`), 3-layer `matte: "person"` generation, page-granular RFC 6902 `patchArtboardDeck`, and MCP `curate_artboard` / `curate_artboard_deck`.
- `RealPhotoArtboardPlanCTests.swift` verifies 8-zone negative-space extraction avoiding face boxes, zero local-only L1 substrings on outbound wire JSON, 3-layer `matte: .person` sandwich rendering & non-portrait swap pruning, Page-1 locked-cover hijack rollback, and `1200×1600` Display P3 batch export.
