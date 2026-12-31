# FolioZero Launch Assets Generator

Reproducible, zero-dependency generator for FolioZero's App Store showcase screenshots (`6.9"` `1320×2868` & `6.5"` `1284×2778`, Simplified Chinese + English) and GitHub Hero Banner (`2400×1200`).

All visual plates are composited from real FolioZero rendered outputs (`sources/`) and real 33³ Display-P3 `.cube` LUT files from `apps/ios/FolioZeroKit/Sources/FolioZeroKit/Resources/LUTs/` using local headless Chrome.

## Commands

```bash
# 1. (Optional) Re-bake the 6 real 33^3 Display-P3 LUT swatches from repo .cube files
node tools/launch_assets/bake-lut-swatches.mjs

# 2. Generate default 6.9" (1320x2868) ZH + EN App Store screenshots & 2400x1200 GitHub Hero Banner
node tools/launch_assets/render-assets.mjs

# 3. Generate 6.5" (1284x2778) App Store screenshots (one-command switch)
node tools/launch_assets/render-assets.mjs --size 6.5 --only screenshots

# 4. Generate a single language or banner only
node tools/launch_assets/render-assets.mjs --lang zh --only screenshots
node tools/launch_assets/render-assets.mjs --only banner
```

## Requirements

- Node.js 20+
- Local Google Chrome / Chromium (override path via `CHROME_BIN=/path/to/chrome` if installed in a non-default location)
- `sips` (built into macOS) if re-running `bake-lut-swatches.mjs`
