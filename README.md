# FolioZero · 零印

**Turn everyday iPhone photos into your own private photography zine — offline, tactile, and with zero raw pixels ever leaving your phone.**

[![CI](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml/badge.svg)](https://github.com/mzhujihui/foliozero/actions/workflows/ci.yml)
[![iOS 17+ · Swift 6](https://img.shields.io/badge/iOS_17%2B-Swift_6-1A1918?style=flat)](./apps/ios/README.md)
[![0 Bytes Off-Device](https://img.shields.io/badge/Raw_Pixels_Uploaded-0_Bytes-8A4E1A?style=flat)](./docs/PRIVACY.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-665F58?style=flat)](./LICENSE)

**[简体中文](./README.zh-CN.md)** · **[Privacy Policy](./docs/PRIVACY.md)** · **[Live Protocol Inspector](https://mzhujihui.github.io/foliozero/)** · **[v1.0.0 Release Notes](./docs/launch/v1.0.0-release-notes.md)** · **[App Store Kit](./docs/launch/appstore-metadata-zh-en.md)**

**[Official Static Site](./docs/site/index.html)** · **[Site Privacy Policy](./docs/site/privacy.html)** · **[Support Page](./docs/site/support.html)**

<p align="center">
  <img src="./docs/launch/github-hero-banner.png" alt="FolioZero — 2.5D Depth Cover, Four Proprietary Print Editions & Ex Libris Colophon" width="100%" />
</p>

---

## Philosophy

Most photo-book and collage apps ask for your entire camera roll, upload your private moments to remote servers, and return generic sticker templates.

**FolioZero takes the opposite stance.** Your phone already has Apple Silicon, Vision, Core Image, Core Text, and Metal. From just **3 everyday photos**, FolioZero sequences, grades, typesets, animates, and pre-presses a finished photography zine **100% on device** — even in Airplane Mode, with zero accounts, zero tracking, and zero raw pixels ever leaving your iPhone.

---

## Four Proprietary Print Editions & Unified Darkroom Craft

Every edition pairs a distinct physical paper stock, typographic hierarchy, and hand-crafted **33³ Display-P3 `.cube` 3D LUT** with optical darkroom finishing (AgX highlight roll-off, subtle halation, Pro-Mist bloom, and authentic EXIF-only quartz date imprints):

| Edition | Paper & Aesthetic | Default 33³ P3 Film Stock |
| :--- | :--- | :--- |
| **Warm Cotton (`素棉日刊`)** | Tactile warm cotton grain, gallery margins, quiet book pacing | `FZ-01` Clean Neg |
| **Daylight Press (`日光画报`)** | Crisp porcelain stock, contemporary serif mastheads, 3+ photo zines | `FZ-06` Daylight Porcelain |
| **Darkroom Noir (`暗房黑刊`)** | Deep charcoal matte paper, developing copper catalog labels, EXIF quartz date | `FZ-02` Warm Skin |
| **Silver Scope (`银盐宽幅`)** | Edge-aligned `2.35:1` / breathing `16:9` widescreen frames with portrait headroom protection | `FZ-03` Silver Halide |

Additional built-in 33³ Display-P3 stocks (`FZ-04` Airy Mist, `FZ-BW` Darkroom Mono) and a **0%–100% tactile Vernier intensity dial** apply the exact same color science across **9-grids, single posters, multi-page zines, reveal reels, and print PDFs**.

- **2.5D Subject-Through-Type Covers**: On-device Vision person/subject matting places hair and silhouettes cleanly in front of cover titles under four deterministic safety guards (per-glyph occlusion `<= 36%`, zero face collision, low-halo edge gating, and 896px print-grade PDF masks) — synchronized identically across all four export endpoints.
- **Ex Libris Bookplate Colophon**: Multi-page issues close with a letterpress sequential issue number (`No.001`, `No.002`…), optional local-only personal dedication and author signature (strictly isolated from any outbound payload), and a native vector copper bookplate seal — with zero banner ads.

---

## One Issue, Four Consistent Offline Endpoints

Every issue compiles from a single deterministic `FolioOutputIdentity` into four lossless offline deliverables:

1. **5.8s Glassine-Unveil Book-Flip Reel (`.mp4`)** — Rendered in **~1.5s** via zero-copy Metal GPU compositing (`1080×1920`, 30fps, H.264, 174 frames) with a procedural offline paper-turn ASMR AAC track (`-18 LUFS`) and a toggleable copper micro-stamp, previewed live on the Darkroom Preview Stage.
2. **Seamless Wide Cross-Spreads** — Merges paired spreads into `2400×1600` wide plates with subtle spine shading so messaging shares never split a photograph in half.
3. **Zero-Seam Carousel Split Plates** — Exports ordered `1200×1600` Display-P3 plates with exact `0px` cross-spread seams directly to Photos.
4. **Print-Ready A5 Bleed PDF** — Offline `300dpi` pre-press PDF (`148×210mm` `TrimBox`, `154×216mm` `MediaBox` with `+3mm` full bleed on all four edges, `1819×2551px` per page), automatic verso/recto codex imposition, and continuous opposite-page pixels across the `3mm` spine bleed.

<p align="center">
  <img src="./docs/media/multipage-spread.jpg" alt="2400x1600 Seamless Cross-Spread, Darkroom Reveal Reel & A5 300dpi Bleed PDF" width="100%" />
</p>

<details>
<summary>Inspect App Store 6.9&quot; Showcase Gallery (5-Card Set) &amp; Native iOS Dual-Mode Screens</summary>
<p align="center">
  <img src="./docs/media/app-screens-4up.jpg" alt="FolioZero Dual-Mode Native iOS Screens: Paper Day & Gallery Night" width="100%" />
</p>
<p>
  Full 6.9&quot; (<code>1320×2868</code>) publication-grade store assets in <a href="./docs/launch/appstore-screenshots/en/">English</a> and <a href="./docs/launch/appstore-screenshots/zh/">Simplified Chinese</a>, reproducibly generated via <a href="./tools/launch_assets/README.md"><code>tools/launch_assets/</code></a>.
</p>
</details>

---

## Architecture: Local-First Darkroom & Zero-Pixel Privacy Firewall

```mermaid
flowchart TD
    A["iPhone Photos (Zero-Permission PhotosPicker)"] --> B["Streaming Local Import (<= 2 Concurrent · Private Sandbox)"]
    B --> C["On-Device Vision & Core Image (Faces, Headroom, Saliency, Palettes, EXIF)"]
    C --> D["4 Print Editions × 6× 33³ Display-P3 LUTs (AgX · Halation · Pro-Mist)"]
    D --> E["Deterministic R1–R4 Physical Solver (Face Safe · SAT · CoreText · OKLCH)"]
    E --> F1["5.8s Metal GPU Flip Reel (1080×1920 · Paper ASMR)"]
    E --> F2["2400×1600 Wide Cross-Spreads"]
    E --> F3["1200×1600 0px-Seam Split Plates"]
    E --> F4["A5 300dpi +3mm Bleed Print PDF"]

    C -. "Optional Debug / Self-Hosted AG-UI Seam Only" .-> G["PrivacyFirewall + SHA-256 ConsentGrant"]
    G -. "Blocks Raw Pixels, Base64, GPS, PII · Only ~3.4 KB Semantic JSON" .-> H["Optional Reference Server (apps/server · AG-UI 1.0 + /mcp)"]
```

### Verifiable Engineering Guarantees

- **R1–R4 Deterministic Physical Layout Solver**:
  - **R1 (Photo & Face Framing)**: Protects human and pet faces with asymmetrical headroom/chin buffers and caps upscaling on compressed shots.
  - **R2 (SAT Collision Avoidance)**: Ensures titles, captions, and insets never collide with faces or primary subjects.
  - **R3 (CoreText Glyph Measurement)**: Exact CJK/Latin horizontal & vertical measurement with zero silent truncation.
  - **R4 (OKLCH / WCAG Contrast)**: Preserves crisp typography across warm cotton paper (`#F3F0E9`) and darkroom obsidian (`#0B0B0C`) without pill stickers over photos.
- **Zero-Pixel Privacy Boundary**: Release App Store builds ship 100% offline (`NSPrivacyTracking = false`, `NSPrivacyCollectedDataTypes = []`, zero remote server UI). In open-source/debug protocol mode, `PrivacyFirewall` enforces SHA-256 byte-bound `ConsentGrant` and deterministically blocks all 18 chaos & leak vectors (Base64 smuggling, raw GPS, PII/OCR, Host Chrome hijacks, sequence gaps, locked-hero overwrites).
- **342 Automated Tests Passing**: **306** native SwiftPM tests in `FolioZeroKit` (0 warnings, covering real `AVAsset` MP4 tracks, `CGPDFDocument` `MediaBox`/`TrimBox` bleed math, 2.5D matte guards, and privacy isolation) + **36** Node/TypeScript tests (`checks` 12 + `inspector` 7 + `server` 17) + **3-way Spec ↔ TypeScript ↔ Swift registry diff**.

---

## 0-Key Quick Start

### 1. Run the Native iOS App (Zero API Keys, Zero Photo Library Permission)

```bash
git clone https://github.com/mzhujihui/foliozero.git
cd foliozero
open apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj
# Select any iOS 17+ Simulator and press Cmd+R.
```

### 2. Run the Full Cross-Stack Verification Gate

```bash
pnpm install
pnpm run verify
rm -rf apps/ios/FolioZeroKit/.build && swift test --package-path apps/ios/FolioZeroKit
```

### 3. Explore the Zero-Backend Web Protocol Inspector

Open **[mzhujihui.github.io/foliozero](https://mzhujihui.github.io/foliozero/)** or serve locally:

```bash
python3 -m http.server 4173 --directory apps/inspector
```

### 4. Start the Optional Reference Server (`AG-UI 1.0` SSE + `POST /mcp`)

```bash
pnpm run dev:server
# Runs locally on http://127.0.0.1:8787 with zero-key FakeCurator by default (BYOK optional)
```

---

## Repository Map

```text
foliozero/
├── apps/
│   ├── ios/               # Native SwiftUI App (零印) + FolioZeroKit (306 unit tests, iOS 17+)
│   ├── server/            # Optional Hono AG-UI 1.0 SSE & MCP reference server + privacy firewall
│   └── inspector/         # Zero-backend R1–R4 Physical Solver X-Ray Lab (GitHub Pages)
├── spec/                  # Single source of truth: 5 JSON Schemas (AG-UI, A2UI, Artboard, Privacy, Grading)
├── fixtures/              # Kyoto golden JSONL sessions & 18 deterministic chaos/privacy firewall cases
├── scripts/checks/        # Zero-dependency schema validator & 3-way Spec↔Server↔Swift registry diff
├── tools/launch_assets/   # Reproducible 2x App Store (6.9"/6.5") & GitHub banner generator
└── docs/
    ├── PRIVACY.md         # Zero-pixel privacy commitment (EN / ZH)
    ├── ADR-001..003       # Architecture Decision Records
    └── launch/            # App Store metadata, review checklist, 6.9" screenshots & v1.0.0 release notes
```

## License

Released under the **[MIT License](./LICENSE)**. Built as an open, inspectable clean-room codebase with zero proprietary keys or tracking SDKs.
