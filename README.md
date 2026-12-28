# FolioZero (零印)

**Drop everyday photos in. Get film-grade editorial artboards & multi-page zines out in 0.5 seconds — with zero raw pixels ever leaving your iPhone.**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0B0B0D?style=flat&logo=apple&logoColor=white)](./apps/ios/README.md)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat&logo=swift&logoColor=white)](./apps/ios/FolioZeroKit/Package.swift)
[![Zero Pixels Leave Device](https://img.shields.io/badge/Privacy-Zero_Pixels_Leave_Device-2E7D32?style=flat)](./docs/PRIVACY.md)
[![Tests: 208 Passing](https://img.shields.io/badge/Tests-208_Passing_(172_SwiftPM)-1F6FEB?style=flat)](#quick-start--verification)
[![License: MIT](https://img.shields.io/badge/License-MIT-6E7681?style=flat)](./LICENSE)

**[简体中文](./README.zh-CN.md)** · **[Live Protocol Inspector](https://mzhujihui.github.io/foliozero/)** · **[Privacy Policy](./docs/PRIVACY.md)** · **[iOS Architecture](./apps/ios/README.md)** · **[ADRs](./docs/ADR-001-protocol-and-privacy.md)**

> **TestFlight Public Beta — Ready to Launch**
> The release archive is verified and TestFlight review metadata is ready. The public invite link will drop right here once Apple completes beta review. Until then, you can build & run directly in Xcode with zero API keys.

---

<p align="center">
  <img src="./docs/media/hero-showcase.jpg" alt="FolioZero — From Everyday Raw Photos to 0.5s On-Device Film Darkroom Prints" width="100%" />
</p>

## See It in Action (15-Second iPhone Walkthrough)

From the Gallery Wall to a full-screen darkroom stage, swiping across film packs, tuning 3D LUT intensity on a vernier ruler, lighting up authentic EXIF quartz date imprints, and switching human-sounding captions before sharing — **all running offline on device**.

<p align="center">
  <img src="./docs/media/demo-walkthrough.gif" alt="FolioZero 15-Second Simulator Walkthrough" width="300" />
</p>

<p align="center">
  <img src="./docs/media/app-screens-4up.jpg" alt="FolioZero 4 Key Native iOS Screens" width="100%" />
</p>

---

## Why FolioZero

### 1. Zero Raw Pixels Leave Your Phone — Starts with Zero Photo Library Permission
Most AI photo apps upload your camera roll to the cloud before they can even show a preview. FolioZero flips the architecture:
- **Zero-permission start**: pick photos via Apple's system `PhotosPicker` without granting full library access. Optional local roll suggestions run strictly in the foreground on device.
- **0 bytes of raw pixels uploaded**: even when you opt into cloud AI layout curation (`AG-UI 1.0`), only a ~3.4 KB semantic summary (`asset://` opaque tokens, aspect ratios, hex palettes, and saliency cues) crosses the wire after explicit confirmation. Raw image bytes, Base64 payloads, face coordinates, raw GPS, and PII are deterministically blocked by a dual-end firewall.
- Read the plain-language commitment in **[`docs/PRIVACY.md`](./docs/PRIVACY.md)** (and [中文隐私说明](./docs/PRIVACY.zh-CN.md)).

### 2. Five Hand-Crafted 33³ Display P3 Film 3D LUTs + Darkroom Optics
Instead of cheap flat filters, FolioZero ships five bespoke 33³ Display P3 `.cube` 3D LUTs paired with an optical darkroom pipeline (AgX highlight roll-off, subtle halation, Pro-Mist bloom, Vision subject relighting, 35mm film gate framing, and authentic EXIF-only quartz date back-imprinting):
- **Fuji Cover (`富士封面刊`)** — Classic Neg film tone, full-bleed cover plates, editorial serif lockup
- **Atmospheric Plate (`弥散光影集`)** — Kodak Portra 400 over chroma-damped Gaussian diffused light beds with floating white-bordered prints
- **Color Field Zine (`撞色独立志`)** — Real pigment-sampled editorial color blocks with vertical/horizontal Chinese-Latin typography
- **Wong Kar-wai Darkroom (`王家卫暗房`)** — Cinema 2383 teal-amber stock, 35mm gate, face-safe subtle light leak & quartz date imprint
- **Kinfolk Cotton Book (`日系棉纸册`)** — Airy matte cotton paper texture, restrained gallery margins
- **Local Favorite Film Reuse** — Remember one built-in film stock and exact intensity (`0%–100%`) locally in the poster/multi-page film dial, then atomically apply it to future works in one tap with single-step undo — leaving layout, titles, framing, roster, and per-photo manual grades untouched.

<p align="center">
  <img src="./docs/media/five-style-packs.jpg" alt="Same Everyday Photos Rendered Across 5 Film Style Packs" width="100%" />
</p>

### 3. Segmented 50→18 Multi-Page Zines, Zero-Seam Flip Preview, Copper-Frame Control & Physical Solver
Drop 5 to 50+ everyday photos and FolioZero automatically segments large rolls into **18 representative photos** (single ordered roster, segment-preserving interior pacing, lossless replacement pool) and sequences a **3–9 page 3:4 editorial zine** offline — complete with zero adjacent layout repeats, seamless cross-spread double-page bleeds, and an interactive pinch-to-overview **Contact Sheet** that merges cross-spread halves into full-width paired spread cards, lets you pin **Cover / Closing** pages with single-step undo, and opens a dedicated **read-only zero-seam horizontal flip preview** backed by per-page strict render audits. Tap any photo on stage to light up its copper frame and rescue any crop with single-finger **focus dragging** or one-tap **Fit-Whole** paper-margin framing (100% unified between preview and 1200×1600 export). Every single page is protected by a deterministic **R1–R4 physical constraint solver**:
- **R1 (Photo & Face Framing)**: protects all detected human and pet faces from slot cropping and prevents pixel upscaling on compressed photos.
- **R2 (SAT Collision Avoidance)**: guarantees headlines, captions, and inset cards never sit on top of a face.
- **R3 (CoreText Measurement)**: real glyph layout measurement for both horizontal and vertical CJK/Latin typography with zero silent clipping.
- **R4 (OKLCH / WCAG Contrast)**: dynamically ensures legible contrast across dark diffused backdrops and bright paper without slapping ugly pill badges over photos.

<p align="center">
  <img src="./docs/media/multipage-spread.jpg" alt="Offline Native Multi-Page Zine Spreads with Cross-Page Bleeds" width="100%" />
</p>

### 4. Verifiable Engineering Moat — Open Specs, Not Black-Box Magic
- **Open Graphic Primitive Protocol**: `foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0` backed by 5 JSON Schemas, aligned with **AG-UI 1.0** & **A2UI v1.0**.
- **3-Way Cross-Stack Registry Parity**: automated symmetric diff guarantees `spec/` ↔ TypeScript `apps/server/` ↔ Swift `CatalogRegistry.swift` never drift.
- **18 Deterministic Chaos Gates**: actively tests and blocks Base64 smuggling, raw GPS leaks, PII/OCR leaks, Host Chrome hijacks, sequence gaps, and locked-hero overwrites.
- **208 Automated Tests Passing**: **172** SwiftPM unit tests (`FolioZeroKit`) + **36** Node/TypeScript tests (`checks` 12 + `inspector` 7 + `server` 17).
- **Zero-Backend Web Protocol Inspector**: explore the R1–R4 Physical Solver X-Ray Lab and AG-UI/A2UI replay directly in your browser at **[mzhujihui.github.io/foliozero](https://mzhujihui.github.io/foliozero/)**.

---

## Architecture Overview

```text
iOS Device (Local-First · 0 Photo Library Permission by Default)
├── PhotosPicker / Foreground-Only Local Roll Suggestions (Streaming Import, <= 2 concurrent)
├── On-Device Vision & CoreImage Pipeline (1,303-class cues, aesthetics, faces/pets, 5-color palette)
├── 33³ Display P3 3D LUTs & Darkroom Optics (AgX, halation, Pro-Mist, quartz EXIF date)
├── Deterministic R1–R4 Physical Layout Solver & Native Renderer (1200×1600 Display P3)
└── Optional AG-UI 1.0 Seam (PrivacyAuditSheet -> ~3.4 KB semantic JSON · 0 B raw pixels)
        │
        ▼  SSE (AG-UI 1.0) + CUSTOM ("foliozero.a2ui.v1" / "foliozero.artboard.v1")
Reference Server (apps/server — Optional BYOK / Zero-Key FakeCurator / POST /mcp)
```

---

## Repository Structure

```text
foliozero/
├── spec/                  # Single source of truth: 5 JSON Schemas (AG-UI 1.0, A2UI v1.0, Artboard v1, Privacy, Grading)
├── fixtures/
│   ├── golden/            # Kyoto Citywalk 15-frame curation & 10-frame Patch-in-Place JSONL sessions
│   └── chaos/             # 18 deterministic privacy, A2UI & Artboard v1 chaos firewall cases
├── assets/samples/        # 12 clean-room 35mm mixed sample photos (incl. portraits, night scenes & cull frames)
├── scripts/checks/        # Zero-dependency spec/chaos gate, grading engine & 3-way Spec↔Server↔Swift diff
├── apps/
│   ├── ios/               # Native SwiftUI: FolioZeroKit (172 unit tests) + FolioZeroApp (零印)
│   ├── server/            # Hono SSE server, BYOK & zero-key curators, privacy firewall & /mcp (JSON-RPC 2.0)
│   └── inspector/         # Zero-backend Darkroom Showcase & R1–R4 Physical Solver X-Ray Lab (GitHub Pages)
└── docs/
    ├── media/             # Visual showcase assets & walkthrough GIF
    ├── PRIVACY.md         # Zero-pixel privacy commitment (EN)
    ├── PRIVACY.zh-CN.md   # Zero-pixel privacy commitment (ZH)
    ├── ADR-001-protocol-and-privacy.md
    ├── ADR-002-local-first-and-patch-in-place.md
    └── ADR-003-freeform-primitives-and-physical-solver.md
```

---

## Quick Start & Verification

### 1. Run the Native iOS App (Zero API Key, Zero Permission)

```bash
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# Select an iOS 17+ Simulator (e.g. iPhone 17 Pro / Pro Max) and press Cmd+R.
```

### 2. Run the Full Cross-Stack Verification Gate (208 Tests + 18 Chaos Checks)

```bash
pnpm install
pnpm run verify
swift test --package-path apps/ios/FolioZeroKit
```

- `pnpm run verify` executes `check:spec` (5 schemas, golden sessions, 18 chaos blocks, 3-way registry diff), `check:inspector`, `test:checks` (12/12), `test:inspector` (7/7), and `test:server` (17/17).
- `swift test` executes all **172/172** `FolioZeroKit` native SwiftPM tests (zero warnings).

### 3. Open the Zero-Backend Web Protocol Inspector

Visit **[https://mzhujihui.github.io/foliozero/](https://mzhujihui.github.io/foliozero/)** or run locally:

```bash
python3 -m http.server 4173 --directory apps/inspector
# Open http://127.0.0.1:4173
```

### 4. Start the Optional Reference Server (`POST /mcp` & AG-UI SSE)

```bash
pnpm run dev:server
# Listening on http://127.0.0.1:8787 (zero-key FakeCurator by default; BYOK supported)
```

---

## Documentation & ADRs

- [Privacy Policy (English)](./docs/PRIVACY.md) · [隐私说明（中文）](./docs/PRIVACY.zh-CN.md)
- [iOS Native Kit & App Guide](./apps/ios/README.md)
- [Web Protocol Inspector Guide](./apps/inspector/README.md)
- [ADR-001: AG-UI 1.0 × A2UI v1.0 Protocol Alignment & Zero-Pixel Privacy Boundary](./docs/ADR-001-protocol-and-privacy.md)
- [ADR-002: Local-First Persistence, Patch-in-Place Protection, Atomic Undo & Agent Seam](./docs/ADR-002-local-first-and-patch-in-place.md)
- [ADR-003: Zero-Preset Free-Form Graphic Primitives & On-Device R1–R4 Physical Layout Solver](./docs/ADR-003-freeform-primitives-and-physical-solver.md)

## License

[MIT](./LICENSE)
