# FolioZero (零印)

**Turn everyday iPhone photos into your own private photography zine — offline, tactile, and with zero raw pixels ever leaving your phone.**

[![FolioZero CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0B0B0D?style=flat&logo=apple&logoColor=white)](./apps/ios/README.md)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat&logo=swift&logoColor=white)](./apps/ios/FolioZeroKit/Package.swift)
[![Zero Pixels Leave Device](https://img.shields.io/badge/Privacy-Zero_Pixels_Leave_Device-2E7D32?style=flat)](./docs/PRIVACY.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-6E7681?style=flat)](./LICENSE)

**[简体中文](./README.zh-CN.md)** · **[Privacy Policy](./docs/PRIVACY.md)** · **[Live Protocol Inspector](https://mzhujihui.github.io/foliozero/)** · **[iOS Architecture](./apps/ios/README.md)** · **[ADRs](./docs/ADR-001-protocol-and-privacy.md)**

<p align="center">
  <img src="./docs/media/hero-showcase.jpg" alt="FolioZero — Three Proprietary Editions & Zero-Byte Off-Device Colophon" width="100%" />
</p>

---

## Private Photography Zines, Printed Locally

FolioZero is a local-first iOS editorial darkroom built for people who love photography but refuse to upload their private camera roll to cloud servers. Pick photos through Apple's zero-permission `PhotosPicker`, sequence them by authentic capture time and scene chapters, tune bespoke Display P3 3D film LUTs, and publish both **shareable digital reels** and **print-ready A5 books** directly from your iPhone.

### Three Proprietary Print Editions

Every edition pairs a distinct paper stock, typographic hierarchy, and hand-crafted 33³ Display P3 `.cube` 3D LUT with optical darkroom finishing (AgX highlight roll-off, subtle halation, Pro-Mist bloom, and authentic EXIF-only quartz date back-imprinting):

- **Warm Cotton (`素棉日刊`)** — Tactile warm cotton paper grain, generous gallery margins, clean Classic Neg rendering (`FZ-01`)
- **Darkroom Noir (`暗房黑刊`)** — Deep charcoal matte stock, developing copper catalog typography, authentic EXIF quartz date imprint
- **Silver Scope (`银盐宽幅`)** — Edge-aligned `2.35:1` widescreen film frames, cinema pacing, Cinema 2383 silver-halide tone

<p align="center">
  <img src="./docs/media/three-editions.jpg" alt="FolioZero Three Proprietary Print Editions: Warm Cotton, Darkroom Noir, Silver Scope" width="100%" />
</p>

---

### Dual-Endpoint Publishing & Archival Colophon

One issue, four clean offline publishing endpoints — designed for both instant social sharing and physical printmaking:

- **WeChat Wide Spread (`微信跨页整图`)** — Merges paired cross-spreads into seamless `2400×1600` wide spreads with subtle spine shading so chats never receive half-cut plates.
- **Xiaohongshu Zero-Seam Split (`小红书无缝拆页`)** — Exports individual `1200×1600` Display P3 plates with exact `0px` cross-spread seams straight to Photos.
- **4-Second Darkroom Reveal Reel (`4 秒翻书短片`)** — Pure on-device `1080×1920` (9:16, 30fps, H.264 `.mp4`) video: matte darkroom developing reveal → tactile book flip across core spreads → calm colophon & developing copper seal hold.
- **Print-Ready A5 PDF (`A5 印刷 PDF`)** — Offline 300dpi pre-press PDF with exact `154×216mm` `MediaBox` (`+3mm` full bleed on all four sides) and `148×210mm` `TrimBox`, carrying real opposite-page pixels across the 3mm spine bleed on cross-spreads.
- **Sequential Colophon (`No.00X` 版权页)** — Every multi-page issue closes with an archival colophon carrying its sequential issue number, authentic EXIF date span, edition/film record, and the developing copper seal: *Zero Bytes Off-Device · Printed Locally*.

<p align="center">
  <img src="./docs/media/multipage-spread.jpg" alt="FolioZero 2400x1600 Cross-Spread, 4s Reveal Video Keyframes, A5 Bleed PDF & No.001 Colophon" width="100%" />
</p>

---

### Dual-Mode Darkroom Craft on iPhone

Designed for quiet, one-handed creation across **Paper Day (`#F3F0E9`)** and **Gallery Night (`#0B0B0C`)**:

- **Authentic Time & Scene Chapters** — Groups 5 to 50+ photos into balanced 3–9 page zines by real capture timestamps and scene cohesion, with honest titles and EXIF-only focal/aperture/date metadata (zero fabricated locations or dates).
- **Contact Sheet & Hero Pinning** — Pinch or tap page count to inspect paired full-width spreads, pin your favorite **Hero Cover** or **Closing** frame with single-step undo, and open a zero-seam read-only horizontal flip preview.
- **Copper-Frame Framing & Local Favorite Film** — Tap any photo to adjust focus with single-finger dragging or one-tap **Fit-Whole** margins, and remember your go-to film stock + exact intensity (`0%–100%`) locally for atomic one-tap reuse.

<p align="center">
  <img src="./docs/media/app-screens-4up.jpg" alt="FolioZero Dual-Mode Native iOS Screens: Bookshelf, Contact Sheet, and Light/Dark 4-Endpoint Export Panels" width="100%" />
</p>

<details>
<summary>Watch 15-second iPhone interaction walkthrough (GIF)</summary>
<p align="center">
  <img src="./docs/media/demo-walkthrough.gif" alt="FolioZero 15-Second Simulator Walkthrough" width="300" />
</p>
</details>

---

### Zero Raw Pixels Leave Your Phone

- **Zero-permission start**: select photos via Apple's system `PhotosPicker` without granting full Photo Library access. Optional local roll suggestions run strictly in the foreground on device.
- **0 bytes of raw pixels uploaded**: all layout sequencing, 3D LUT grading, 4-second MP4 encoding, and 300dpi A5 PDF generation run 100% offline on device. Even if you opt into cloud AI layout direction (`AG-UI 1.0`), only a ~3.4 KB semantic summary (`asset://` opaque handles, aspect ratios, hex palettes, and saliency cues) leaves the phone after explicit user review.
- Read the plain-language commitment in **[`docs/PRIVACY.md`](./docs/PRIVACY.md)** ([中文隐私说明](./docs/PRIVACY.zh-CN.md)).

> **TestFlight Public Beta — Ready to Launch**
> The release archive is verified and TestFlight review metadata is ready. Until the public invite link lands here, you can build & run directly in Xcode with zero API keys.

---

## Verifiable Engineering Architecture

Beneath the quiet editorial surface, FolioZero is engineered with strict deterministic guarantees and open protocols:

- **Sub-Second On-Device Pipeline**: streaming file-backed import (`<= 2` concurrent), ~0.5s first-frame darkroom develop, bounded memory caches (`autoreleasepool` frame recycling across 300dpi PDF & 1080p MP4 export).
- **Deterministic R1–R4 Physical Layout Solver**:
  - **R1 (Photo & Face Framing)**: protects detected human and pet faces from cropping and prevents pixel upscaling on compressed shots.
  - **R2 (SAT Collision Avoidance)**: guarantees headlines, captions, and inset plates never overlap faces.
  - **R3 (CoreText Measurement)**: real glyph layout measurement for horizontal and vertical CJK/Latin typography with zero silent clipping.
  - **R4 (OKLCH / WCAG Contrast)**: dynamically preserves legible contrast across dark backdrops and warm cotton paper without pill badges over photos.
- **Open Graphic Primitive Protocol (`AG-UI 1.0` × `A2UI v1.0`)**: `foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0` backed by 5 JSON Schemas with automated 3-way symmetric registry diff (`spec/` ↔ TypeScript `apps/server/` ↔ Swift `CatalogRegistry.swift`).
- **18 Deterministic Chaos & Privacy Gates**: actively blocks Base64 smuggling, raw GPS leaks, PII/OCR leaks, Host Chrome hijacks, sequence gaps, and locked-hero overwrites.
- **225 Automated Tests Passing**: **189** SwiftPM native tests (`FolioZeroKit`, 0 warnings — including real AVAsset MP4 track/size/duration verification & CGPDFDocument MediaBox/TrimBox pre-press checks) + **36** Node/TypeScript tests (`checks` 12 + `inspector` 7 + `server` 17).
- **Zero-Backend Web Protocol Inspector**: inspect the R1–R4 Physical Solver X-Ray Lab and AG-UI/A2UI replay in your browser at **[mzhujihui.github.io/foliozero](https://mzhujihui.github.io/foliozero/)**.

```text
iOS Device (Local-First · iOS 17+ · 0 Photo Library Permission by Default)
├── PhotosPicker / Foreground-Only Local Roll Suggestions (Streaming Import, <= 2 concurrent)
├── On-Device Vision & CoreImage Analysis (1,303-class cues, aesthetics, faces/pets, palettes, real EXIF)
├── 33³ Display P3 3D LUTs & Darkroom Optics (AgX, halation, Pro-Mist, quartz EXIF date)
├── Deterministic R1–R4 Physical Solver & Native Renderer (Display P3 1200×1600 & 2400×1600 Spreads)
├── On-Device Publishing Engines (4.2s 1080×1920 H.264 MP4 + A5 154×216mm/148×210mm 300dpi Bleed PDF)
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
│   ├── ios/               # Native SwiftUI: FolioZeroKit (189 unit tests) + FolioZeroApp (零印)
│   ├── server/            # Hono SSE server, BYOK & zero-key curators, privacy firewall & /mcp (JSON-RPC 2.0)
│   └── inspector/         # Zero-backend Darkroom Showcase & R1–R4 Physical Solver X-Ray Lab (GitHub Pages)
└── docs/
    ├── media/             # Visual showcase plates & dual-theme iPhone captures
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
# Select an iOS 17+ Simulator (e.g. iPhone 17 Pro) and press Cmd+R.
```

### 2. Run the Full Cross-Stack Verification Gate (225 Tests + 18 Chaos Checks)

```bash
pnpm install
pnpm run verify
swift test --package-path apps/ios/FolioZeroKit
```

- `pnpm run verify` runs `check:spec` (5 schemas, golden sessions, 18 chaos blocks, 3-way registry diff), `check:inspector`, `test:checks` (12/12), `test:inspector` (7/7), and `test:server` (17/17).
- `swift test` runs all **189/189** `FolioZeroKit` native SwiftPM tests (0 warnings).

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
