#!/usr/bin/env node
/**
 * FolioZero Launch Asset Generator (App Store 6.9" / 6.5" ZH+EN & GitHub 2x Hero Banner)
 *
 * Composites real FolioZero output plates, real 33^3 Display-P3 LUT swatches, and bundled
 * editorial typography into publication-grade 2x PNG assets using local headless Chrome.
 *
 * Usage:
 *   node tools/launch_assets/render-assets.mjs                 # Default: 6.9" (1320x2868) ZH + EN + GitHub banner
 *   node tools/launch_assets/render-assets.mjs --size 6.5      # 6.5" (1284x2778) ZH + EN
 *   node tools/launch_assets/render-assets.mjs --lang zh       # Only Simplified Chinese set
 *   node tools/launch_assets/render-assets.mjs --only banner   # Only GitHub 2400x1200 hero banner
 */

import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { execFileSync } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "../..");
const sourcesDir = path.join(__dirname, "sources");
const fontsDir = path.join(repoRoot, "apps/ios/FolioZeroKit/Sources/FolioZeroKit/Resources/Fonts");
const appIconPath = path.join(repoRoot, "apps/ios/FolioZeroApp/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png");
const defaultOutRoot = path.join(repoRoot, "docs/launch/appstore-screenshots");
const defaultBannerOut = path.join(repoRoot, "docs/launch/github-hero-banner.png");

const SIZES = {
  "6.9": { width: 660, height: 1434, pixelWidth: 1320, pixelHeight: 2868, folder: "6.9" },
  "6.5": { width: 642, height: 1389, pixelWidth: 1284, pixelHeight: 2778, folder: "6.5" },
};

function parseArgs(argv) {
  const opts = { size: "6.9", lang: "all", only: "all" };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--size" && argv[i + 1]) opts.size = argv[++i];
    else if (argv[i] === "--lang" && argv[i + 1]) opts.lang = argv[++i];
    else if (argv[i] === "--only" && argv[i + 1]) opts.only = argv[++i];
  }
  if (!SIZES[opts.size]) {
    throw new Error(`Unsupported --size "${opts.size}". Use "6.9" (1320x2868) or "6.5" (1284x2778).`);
  }
  return opts;
}

function findChromeExecutable() {
  const candidates = [
    process.env.CHROME_BIN,
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
  ].filter(Boolean);
  for (const bin of candidates) {
    if (fs.existsSync(bin)) return bin;
  }
  throw new Error("Could not find Chrome/Chromium binary. Set CHROME_BIN to your Chrome executable.");
}

function fileURI(p) {
  return pathToFileURL(p).href;
}

function srcURI(rel) {
  return fileURI(path.join(sourcesDir, rel));
}

function fontURI(file) {
  return fileURI(path.join(fontsDir, file));
}

function baseCSS() {
  return `
    @font-face {
      font-family: 'FZInstrument';
      src: url('${fontURI("InstrumentSerif-Regular.ttf")}') format('truetype');
      font-weight: 400;
      font-style: normal;
    }
    @font-face {
      font-family: 'FZInstrument';
      src: url('${fontURI("InstrumentSerif-Italic.ttf")}') format('truetype');
      font-weight: 400;
      font-style: italic;
    }
    @font-face {
      font-family: 'FZMono';
      src: url('${fontURI("JetBrainsMono-Regular.ttf")}') format('truetype');
      font-weight: 400;
      font-style: normal;
    }
    @font-face {
      font-family: 'FZMono';
      src: url('${fontURI("JetBrainsMono-Medium.ttf")}') format('truetype');
      font-weight: 500;
      font-style: normal;
    }
    @font-face {
      font-family: 'FZMono';
      src: url('${fontURI("JetBrainsMono-Bold.ttf")}') format('truetype');
      font-weight: 700;
      font-style: normal;
    }

    * { box-sizing: border-box; margin: 0; padding: 0; -webkit-font-smoothing: antialiased; }
    html, body {
      width: 100%;
      height: 100%;
      overflow: hidden;
      font-family: -apple-system, 'PingFang SC', 'Helvetica Neue', sans-serif;
    }

    :root {
      --paper: #F3F0E9;
      --paper-card: #FAF8F3;
      --paper-ink: #1A1918;
      --paper-muted: #665F58;
      --paper-hairline: rgba(26, 25, 24, 0.12);
      --copper-light: #8A4E1A;
      --copper-light-soft: rgba(138, 78, 26, 0.10);
      --copper-light-stroke: rgba(138, 78, 26, 0.30);

      --dark: #0B0B0C;
      --dark-card: #141416;
      --dark-elev: #1A1A1E;
      --dark-ink: #F4F2ED;
      --dark-muted: #A8A49E;
      --dark-hairline: rgba(244, 242, 237, 0.12);
      --copper-dark: #D9A066;
      --copper-dark-soft: rgba(217, 160, 102, 0.13);
      --copper-dark-stroke: rgba(217, 160, 102, 0.36);
      --emerald-dark: #6EE7B7;
    }

    .canvas {
      position: relative;
      width: 100%;
      height: 100%;
      display: flex;
      flex-direction: column;
      padding: 58px 42px 46px;
      overflow: hidden;
    }
    .canvas.theme-paper {
      background:
        radial-gradient(ellipse 90% 45% at 50% 0%, rgba(255, 253, 247, 0.85), transparent 72%),
        linear-gradient(180deg, #F5F2EB 0%, #EFEBE2 100%);
      color: var(--paper-ink);
    }
    .canvas.theme-dark {
      background:
        radial-gradient(ellipse 85% 42% at 50% 0%, rgba(217, 160, 102, 0.085), transparent 68%),
        linear-gradient(180deg, #0D0D0F 0%, #09090A 100%);
      color: var(--dark-ink);
    }

    /* Subtle physical paper/darkroom grain */
    .canvas::before {
      content: "";
      position: absolute;
      inset: 0;
      pointer-events: none;
      opacity: 0.032;
      background-image: url("data:image/svg+xml,%3Csvg viewBox='0 0 180 180' xmlns='http://www.w3.org/2000/svg'%3E%3Cfilter id='n'%3E%3CfeTurbulence type='fractalNoise' baseFrequency='0.88' numOctaves='2' stitchTiles='stitch'/%3E%3C/filter%3E%3Crect width='100%25' height='100%25' filter='url(%23n)'/%3E%3C/svg%3E");
    }

    /* Corner editorial registration ticks */
    .canvas::after {
      content: "";
      position: absolute;
      inset: 22px;
      border: 1px solid currentColor;
      opacity: 0.055;
      pointer-events: none;
    }

    .header {
      position: relative;
      z-index: 2;
      text-align: center;
      margin-bottom: 30px;
    }
    .eyebrow {
      font-family: 'FZMono', monospace;
      font-size: 12.5px;
      font-weight: 500;
      letter-spacing: 0.16em;
      text-transform: uppercase;
      margin-bottom: 16px;
      display: inline-flex;
      align-items: center;
      gap: 10px;
    }
    .theme-paper .eyebrow { color: var(--copper-light); }
    .theme-dark .eyebrow { color: var(--copper-dark); }
    .eyebrow .rule {
      display: inline-block;
      width: 24px;
      height: 1px;
      background: currentColor;
      opacity: 0.55;
    }

    .headline {
      font-family: 'Songti SC', 'STSong', 'FZInstrument', Georgia, serif;
      font-weight: 600;
      line-height: 1.18;
      letter-spacing: -0.015em;
      margin-bottom: 16px;
    }
    .lang-zh .headline { font-size: 46px; }
    .lang-en .headline {
      font-family: 'FZInstrument', Georgia, serif;
      font-weight: 400;
      font-size: 56px;
      line-height: 1.04;
      letter-spacing: -0.01em;
    }

    .subhead {
      font-size: 17.5px;
      line-height: 1.5;
      font-weight: 400;
      max-width: 560px;
      margin: 0 auto;
    }
    .theme-paper .subhead { color: var(--paper-muted); }
    .theme-dark .subhead { color: var(--dark-muted); }

    .stage {
      position: relative;
      z-index: 2;
      flex: 1;
      display: flex;
      flex-direction: column;
      justify-content: center;
      align-items: center;
    }

    .footer {
      position: relative;
      z-index: 2;
      margin-top: 22px;
      padding-top: 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      font-family: 'FZMono', monospace;
      font-size: 11.5px;
      letter-spacing: 0.08em;
    }
    .theme-paper .footer {
      border-top: 1px solid var(--paper-hairline);
      color: var(--paper-muted);
    }
    .theme-dark .footer {
      border-top: 1px solid var(--dark-hairline);
      color: var(--dark-muted);
    }
    .footer .accent {
      font-weight: 500;
    }
    .theme-paper .footer .accent { color: var(--copper-light); }
    .theme-dark .footer .accent { color: var(--copper-dark); }

    /* Real FolioZero print plate shadow */
    .plate {
      display: block;
      border-radius: 8px;
      overflow: hidden;
      background: #141416;
    }
    .plate img {
      display: block;
      width: 100%;
      height: 100%;
      object-fit: cover;
    }
    .theme-paper .plate {
      box-shadow:
        0 26px 54px rgba(26, 22, 16, 0.16),
        0 6px 16px rgba(26, 22, 16, 0.08),
        0 0 0 1px rgba(26, 25, 24, 0.08);
    }
    .theme-dark .plate {
      box-shadow:
        0 28px 60px rgba(0, 0, 0, 0.65),
        0 8px 20px rgba(0, 0, 0, 0.45),
        0 0 0 1px rgba(244, 242, 237, 0.11);
    }

    /* Minimal titanium iPhone bezel */
    .iphone {
      position: relative;
      border-radius: 44px;
      padding: 11px;
      background: linear-gradient(155deg, #3A3835 0%, #191817 48%, #2E2C29 100%);
      box-shadow:
        0 34px 72px rgba(15, 13, 10, 0.34),
        0 10px 24px rgba(15, 13, 10, 0.18),
        inset 0 0 0 1.5px rgba(255, 252, 245, 0.20);
    }
    .theme-dark .iphone {
      box-shadow:
        0 36px 84px rgba(0, 0, 0, 0.80),
        0 0 0 1px rgba(217, 160, 102, 0.18),
        inset 0 0 0 1.5px rgba(255, 252, 245, 0.16);
    }
    .iphone-screen {
      position: relative;
      width: 100%;
      height: 100%;
      border-radius: 34px;
      overflow: hidden;
      background: #0B0B0C;
    }
    .dynamic-island {
      position: absolute;
      top: 11px;
      left: 50%;
      transform: translateX(-50%);
      width: 92px;
      height: 25px;
      border-radius: 14px;
      background: #050506;
      z-index: 10;
      box-shadow: inset 0 0 0 1px rgba(255,255,255,0.06);
    }
  `;
}

function wrapPage(lang, theme, bodyHtml, extraCss = "") {
  return `<!doctype html>
<html lang="${lang === "zh" ? "zh-CN" : "en"}">
<head>
<meta charset="utf-8" />
<style>${baseCSS()}${extraCss}</style>
</head>
<body class="lang-${lang}">
  <div class="canvas theme-${theme}">
    ${bodyHtml}
  </div>
</body>
</html>`;
}

/* ============================================================================
 * CARD 01: Hero — 2.5D Depth Cover × 4 Proprietary Print Editions
 * ============================================================================ */
function buildCard01(lang) {
  const isZh = lang === "zh";
  const css = `
    .hero-stage {
      position: relative;
      width: 100%;
      height: 100%;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 28px;
    }
    .hero-fan {
      position: relative;
      width: 100%;
      height: 760px;
      display: flex;
      align-items: center;
      justify-content: center;
    }
    .fan-left-back {
      position: absolute;
      left: -8px;
      top: 96px;
      width: 242px;
      height: 324px;
      transform: rotate(-7.5deg);
      z-index: 1;
    }
    .fan-right-back {
      position: absolute;
      right: -8px;
      top: 86px;
      width: 242px;
      height: 324px;
      transform: rotate(7.5deg);
      z-index: 1;
    }
    .fan-left-low {
      position: absolute;
      left: 6px;
      bottom: 36px;
      width: 226px;
      height: 302px;
      transform: rotate(-4.5deg);
      z-index: 2;
    }
    .fan-right-low {
      position: absolute;
      right: 6px;
      bottom: 36px;
      width: 226px;
      height: 302px;
      transform: rotate(4.5deg);
      z-index: 2;
    }
    .hero-phone {
      position: relative;
      z-index: 5;
      width: 348px;
      height: 720px;
    }
    .phone-ui {
      width: 100%;
      height: 100%;
      background: #F4F1EA;
      display: flex;
      flex-direction: column;
      padding: 46px 15px 18px;
    }
    .phone-topbar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 12px;
      padding: 0 4px;
      font-size: 11px;
      color: #665F58;
      font-family: 'FZMono', monospace;
      letter-spacing: 0.06em;
    }
    .phone-topbar .title-pill {
      color: #1A1918;
      font-family: -apple-system, 'PingFang SC', sans-serif;
      font-size: 13px;
      font-weight: 600;
      letter-spacing: 0.02em;
    }
    .phone-cover-wrap {
      flex: 1;
      border-radius: 6px;
      overflow: hidden;
      box-shadow: 0 12px 28px rgba(26, 22, 16, 0.16), 0 0 0 1px rgba(26,25,24,0.08);
    }
    .phone-cover-wrap img {
      width: 100%;
      height: 100%;
      object-fit: cover;
      display: block;
    }
    .phone-caption-row {
      margin-top: 12px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 9px 11px;
      border-radius: 12px;
      background: #FAF8F3;
      border: 1px solid rgba(26, 25, 24, 0.09);
      white-space: nowrap;
    }
    .phone-caption-row .tag {
      font-family: 'FZMono', monospace;
      font-size: 10px;
      color: #8A4E1A;
      font-weight: 600;
      letter-spacing: 0.04em;
      white-space: nowrap;
    }
    .phone-caption-row .meta {
      font-size: 10.5px;
      color: #665F58;
      white-space: nowrap;
    }
    .editions-bar {
      width: 100%;
      display: grid;
      grid-template-columns: repeat(4, 1fr);
      gap: 10px;
    }
    .edition-chip {
      padding: 12px 10px;
      border-radius: 10px;
      background: rgba(255, 254, 250, 0.78);
      border: 1px solid var(--paper-hairline);
      text-align: center;
    }
    .edition-chip .num {
      font-family: 'FZMono', monospace;
      font-size: 10px;
      color: var(--copper-light);
      letter-spacing: 0.1em;
      margin-bottom: 4px;
    }
    .edition-chip .name {
      font-size: 13.5px;
      font-weight: 600;
      color: var(--paper-ink);
      margin-bottom: 2px;
    }
    .edition-chip .tone {
      font-family: 'FZMono', monospace;
      font-size: 10px;
      color: var(--paper-muted);
    }
  `;

  const editions = isZh
    ? [
        { num: "01", name: "素棉日刊", tone: "FZ-01 清负" },
        { num: "02", name: "日光画报", tone: "FZ-06 日光" },
        { num: "03", name: "暗房黑刊", tone: "FZ-02 暖肤" },
        { num: "04", name: "银盐宽幅", tone: "FZ-03 银盐" },
      ]
    : [
        { num: "01", name: "Warm Cotton", tone: "FZ-01 Clean Neg" },
        { num: "02", name: "Daylight Press", tone: "FZ-06 Daylight" },
        { num: "03", name: "Darkroom Noir", tone: "FZ-02 Warm Skin" },
        { num: "04", name: "Silver Scope", tone: "FZ-03 Silver" },
      ];

  return wrapPage(
    lang,
    "paper",
    `
    <div class="header">
      <div class="eyebrow"><span class="rule"></span>${isZh ? "零印 · FOLIOZERO · 独立摄影刊" : "FOLIOZERO · INDEPENDENT PHOTO ZINES"}<span class="rule"></span></div>
      <h1 class="headline">${isZh ? "把日常随手拍，<br/>离线印成独立摄影刊" : "Everyday iPhone Photos,<br/>Printed as Private Zines"}</h1>
      <p class="subhead">${isZh ? "2.5D 主体穿字杂志封面 · 四套自有出版刊格 · 端侧一键出刊" : "2.5D depth covers · Four proprietary print editions · 100% offline"}</p>
    </div>

    <div class="stage">
      <div class="hero-stage">
        <div class="hero-fan">
          <div class="plate fan-left-back"><img src="${srcURI("edition-daylight-press.png")}" /></div>
          <div class="plate fan-right-back"><img src="${srcURI("edition-darkroom-noir.png")}" /></div>
          <div class="plate fan-left-low"><img src="${srcURI("edition-warm-cotton.png")}" /></div>
          <div class="plate fan-right-low"><img src="${srcURI("edition-silver-portrait.png")}" /></div>

          <div class="iphone hero-phone">
            <div class="iphone-screen">
              <div class="dynamic-island"></div>
              <div class="phone-ui">
                <div class="phone-topbar">
                  <span>NO.008</span>
                  <span class="title-pill">${isZh ? "多页刊 · 封面" : "MULTI-PAGE · COVER"}</span>
                  <span>P3</span>
                </div>
                <div class="phone-cover-wrap">
                  <img src="${srcURI("cover-25d-folio.png")}" />
                </div>
                <div class="phone-caption-row">
                  <span class="tag">${isZh ? "2.5D 穿字封面" : "2.5D DEPTH COVER"}</span>
                  <span class="meta">${isZh ? "画报 · 多页刊 · 短片 · PDF 同步" : "Zine · Reel · A5 PDF Synced"}</span>
                </div>
              </div>
            </div>
          </div>
        </div>

        <div class="editions-bar">
          ${editions
            .map(
              (e) => `
            <div class="edition-chip">
              <div class="num">EDITION ${e.num}</div>
              <div class="name">${e.name}</div>
              <div class="tone">${e.tone}</div>
            </div>`
            )
            .join("")}
        </div>
      </div>
    </div>

    <div class="footer">
      <span class="accent">${isZh ? "零印 FOLIOZERO" : "FOLIOZERO · iOS 17+"}</span>
      <span>${isZh ? "原图 0 字节离机 · 本地离线付印" : "0 BYTES OFF-DEVICE · LOCAL-FIRST"}</span>
    </div>
    `,
    css
  );
}

/* ============================================================================
 * CARD 02: Privacy — 0 Bytes Off-Device · Pure On-Device Offline Darkroom
 * ============================================================================ */
function buildCard02(lang) {
  const isZh = lang === "zh";
  const css = `
    .privacy-stage {
      width: 100%;
      height: 100%;
      display: flex;
      flex-direction: column;
      gap: 24px;
      justify-content: center;
    }
    .seal-card {
      position: relative;
      width: 100%;
      border-radius: 22px;
      padding: 36px 34px 30px;
      background:
        radial-gradient(ellipse 80% 70% at 50% 0%, rgba(217, 160, 102, 0.14), transparent 70%),
        #131316;
      border: 1px solid rgba(217, 160, 102, 0.34);
      box-shadow: 0 28px 64px rgba(0, 0, 0, 0.55);
      text-align: center;
    }
    .seal-badge {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 6px 14px;
      border-radius: 999px;
      background: rgba(110, 231, 183, 0.11);
      border: 1px solid rgba(110, 231, 183, 0.30);
      color: var(--emerald-dark);
      font-family: 'FZMono', monospace;
      font-size: 11.5px;
      letter-spacing: 0.08em;
      margin-bottom: 18px;
    }
    .seal-dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: var(--emerald-dark);
    }
    .zero-hero {
      font-family: 'FZInstrument', Georgia, serif;
      font-size: 118px;
      line-height: 0.92;
      color: var(--copper-dark);
      letter-spacing: -0.02em;
      margin-bottom: 10px;
    }
    .zero-label {
      font-size: 20px;
      font-weight: 500;
      color: var(--dark-ink);
      letter-spacing: 0.04em;
      margin-bottom: 26px;
    }
    .pillars {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 12px;
      margin-bottom: 22px;
    }
    .pillar {
      padding: 16px 12px;
      border-radius: 14px;
      background: rgba(255, 255, 255, 0.035);
      border: 1px solid rgba(244, 242, 237, 0.09);
    }
    .pillar .p-title {
      font-size: 15px;
      font-weight: 600;
      color: var(--dark-ink);
      margin-bottom: 5px;
    }
    .pillar .p-desc {
      font-size: 12px;
      color: var(--dark-muted);
      line-height: 1.4;
    }
    .audit-strip {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding: 12px 18px;
      border-radius: 12px;
      background: #0C0C0E;
      border: 1px solid rgba(244, 242, 237, 0.08);
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: var(--dark-muted);
    }
    .audit-strip strong { color: var(--copper-dark); font-weight: 500; }

    .light-table {
      width: 100%;
      padding: 20px;
      border-radius: 20px;
      background: #121215;
      border: 1px solid var(--dark-hairline);
    }
    .table-head {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 16px;
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: var(--dark-muted);
      letter-spacing: 0.08em;
    }
    .table-head .copper { color: var(--copper-dark); }
    .triptych {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 14px;
    }
    .triptych .plate {
      aspect-ratio: 3 / 4;
      border-radius: 6px;
    }
  `;

  return wrapPage(
    lang,
    "dark",
    `
    <div class="header">
      <div class="eyebrow"><span class="rule"></span>0 BYTES OFF-DEVICE · AIRPLANE MODE READY<span class="rule"></span></div>
      <h1 class="headline">${isZh ? "原图 0 字节离机，<br/>断网也能出整本刊" : "Zero Raw Pixels<br/>Ever Leave Your Phone"}</h1>
      <p class="subhead">${isZh ? "免注册零账号 · 默认免全相册权限 · 选片调色出刊全程纯端侧离线" : "No account, no cloud upload, no full-library permission"}</p>
    </div>

    <div class="stage">
      <div class="privacy-stage">
        <div class="seal-card">
          <div class="seal-badge"><span class="seal-dot"></span>${isZh ? "纯离线暗房 · 断网可用" : "OFFLINE DARKROOM · VERIFIED"}</div>
          <div class="zero-hero">0 B</div>
          <div class="zero-label">${isZh ? "原图像素永不离开你的 iPhone" : "Raw Photo Bytes Transmitted"}</div>

          <div class="pillars">
            <div class="pillar">
              <div class="p-title">${isZh ? "原图零上传" : "Zero Uploads"}</div>
              <div class="p-desc">${isZh ? "Vision / CoreImage<br/>100% 本机离线运行" : "Vision, Core Image &<br/>Metal run 100% locally"}</div>
            </div>
            <div class="pillar">
              <div class="p-title">${isZh ? "免全相册权限" : "Zero Full Access"}</div>
              <div class="p-desc">${isZh ? "系统 PhotosPicker<br/>选几张只读几张" : "PhotosPicker reads only<br/>the shots you pick"}</div>
            </div>
            <div class="pillar">
              <div class="p-title">${isZh ? "零账号零追踪" : "Zero Tracking"}</div>
              <div class="p-desc">${isZh ? "无登录无广告<br/>零第三方统计 SDK" : "No login, no ads,<br/>zero analytics SDKs"}</div>
            </div>
          </div>

          <div class="audit-strip">
            <span>EXIF GPS: <strong>0 B</strong></span>
            <span>RAW PIXELS: <strong>0 B</strong></span>
            <span>TRACKING: <strong>OFF</strong></span>
            <span>OPEN SOURCE: <strong>MIT</strong></span>
          </div>
        </div>

        <div class="light-table">
          <div class="table-head">
            <span>${isZh ? "ON-DEVICE PIPELINE · 端侧实出成片" : "ON-DEVICE PIPELINE · REAL LOCAL RENDERS"}</span>
            <span class="copper">VISION · P3 LUT · METAL</span>
          </div>
          <div class="triptych">
            <div class="plate"><img src="${srcURI("page-kyoto-gallery.png")}" /></div>
            <div class="plate"><img src="${srcURI("edition-darkroom-noir.png")}" /></div>
            <div class="plate"><img src="${srcURI("edition-silver-portrait.png")}" /></div>
          </div>
        </div>
      </div>
    </div>

    <div class="footer">
      <span class="accent">${isZh ? "隐私营养标签：不收集任何数据" : "APP PRIVACY · DATA NOT COLLECTED"}</span>
      <span>PRIVACYFIREWALL · ZERO CLOUD</span>
    </div>
    `,
    css
  );
}

/* ============================================================================
 * CARD 03: Color Science — 6× 33³ Display-P3 Film LUTs + Live Vernier Ruler
 * ============================================================================ */
function buildCard03(lang) {
  const isZh = lang === "zh";
  const css = `
    .lut-stage {
      width: 100%;
      height: 100%;
      display: flex;
      flex-direction: column;
      gap: 22px;
      justify-content: center;
    }
    .top-duo {
      display: grid;
      grid-template-columns: 1.05fr 0.95fr;
      gap: 18px;
      align-items: stretch;
    }
    .grid-card {
      background: #FAF8F3;
      border: 1px solid var(--paper-hairline);
      border-radius: 16px;
      padding: 14px;
      display: flex;
      flex-direction: column;
      gap: 10px;
      box-shadow: 0 18px 40px rgba(26, 22, 16, 0.09);
    }
    .grid-card .plate {
      flex: 1;
      border-radius: 6px;
    }
    .mini-cap {
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-family: 'FZMono', monospace;
      font-size: 10.5px;
      color: var(--paper-muted);
    }
    .mini-cap strong { color: var(--copper-light); font-weight: 600; }

    .swatch-stack {
      display: grid;
      grid-template-columns: repeat(2, 1fr);
      gap: 10px;
    }
    .swatch {
      background: #141416;
      border-radius: 11px;
      padding: 7px 7px 9px;
      border: 1px solid rgba(26, 25, 24, 0.14);
      box-shadow: 0 10px 24px rgba(26, 22, 16, 0.12);
    }
    .swatch.active {
      border: 1.5px solid #B87333;
      box-shadow: 0 12px 28px rgba(138, 78, 26, 0.22);
    }
    .swatch-img {
      width: 100%;
      aspect-ratio: 1.15 / 1;
      border-radius: 6px;
      overflow: hidden;
      margin-bottom: 7px;
    }
    .swatch-img img {
      width: 100%;
      height: 100%;
      object-fit: cover;
      display: block;
    }
    .swatch-meta {
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      gap: 4px;
      padding: 0 3px;
      white-space: nowrap;
    }
    .swatch-code {
      font-family: 'FZMono', monospace;
      font-size: 9.5px;
      color: #D9A066;
      font-weight: 600;
      white-space: nowrap;
    }
    .swatch-name {
      font-size: 11px;
      color: #F4F2ED;
      font-weight: 500;
      white-space: nowrap;
    }

    /* Darkroom Vernier Ruler Console */
    .vernier-console {
      width: 100%;
      border-radius: 20px;
      padding: 24px 26px 22px;
      background: linear-gradient(180deg, #17171A 0%, #111113 100%);
      border: 1px solid rgba(217, 160, 102, 0.28);
      box-shadow: 0 24px 48px rgba(26, 22, 16, 0.24);
      color: #F4F2ED;
    }
    .vernier-top {
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      margin-bottom: 18px;
    }
    .vernier-readout {
      font-family: 'FZMono', monospace;
      font-size: 22px;
      font-weight: 600;
      color: #D9A066;
      letter-spacing: 0.04em;
    }
    .vernier-readout span {
      color: #F4F2ED;
      font-weight: 400;
      font-size: 15px;
      margin-left: 10px;
      font-family: -apple-system, 'PingFang SC', sans-serif;
    }
    .vernier-pill {
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: #A8A49E;
      padding: 5px 11px;
      border-radius: 999px;
      border: 1px solid rgba(244, 242, 237, 0.14);
      background: rgba(255, 255, 255, 0.04);
    }
    .ruler-track {
      position: relative;
      height: 54px;
      border-radius: 12px;
      background: #0B0B0D;
      border: 1px solid rgba(244, 242, 237, 0.09);
      display: flex;
      align-items: flex-end;
      justify-content: space-between;
      padding: 0 22px 10px;
      overflow: hidden;
    }
    .tick {
      width: 1.5px;
      height: 14px;
      background: rgba(244, 242, 237, 0.24);
      border-radius: 1px;
    }
    .tick.major {
      height: 24px;
      background: rgba(244, 242, 237, 0.56);
    }
    .tick.lit {
      background: rgba(217, 160, 102, 0.72);
    }
    .needle {
      position: absolute;
      left: 84%;
      top: 6px;
      bottom: 6px;
      width: 2.5px;
      background: #D9A066;
      border-radius: 2px;
      box-shadow: 0 0 14px rgba(217, 160, 102, 0.75);
    }
    .needle::before {
      content: "";
      position: absolute;
      top: -1px;
      left: -4.5px;
      width: 11px;
      height: 7px;
      background: #D9A066;
      clip-path: polygon(0 0, 100% 0, 50% 100%);
    }
    .ruler-labels {
      display: flex;
      justify-content: space-between;
      margin-top: 10px;
      font-family: 'FZMono', monospace;
      font-size: 10.5px;
      color: #8A8680;
    }
    .ruler-labels .cur { color: #D9A066; font-weight: 600; }
    .optics-row {
      margin-top: 16px;
      padding-top: 14px;
      border-top: 1px solid rgba(244, 242, 237, 0.09);
      display: flex;
      justify-content: space-between;
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: #A8A49E;
    }
  `;

  const swatches = [
    { id: "fz01", code: "FZ-01", name: isZh ? "清负" : "Clean Neg", active: true },
    { id: "fz02", code: "FZ-02", name: isZh ? "暖肤" : "Warm Skin" },
    { id: "fz03", code: "FZ-03", name: isZh ? "银盐" : "Silver Halide" },
    { id: "fz04", code: "FZ-04", name: isZh ? "雾白" : "Airy Mist" },
    { id: "fzbw", code: "FZ-BW", name: isZh ? "黑白" : "Mono Film" },
    { id: "fz06", code: "FZ-06", name: isZh ? "日光" : "Daylight" },
  ];

  const ticks = Array.from({ length: 41 }, (_, i) => {
    const major = i % 5 === 0;
    const lit = i <= 36 && i >= 32;
    return `<div class="tick${major ? " major" : ""}${lit ? " lit" : ""}"></div>`;
  }).join("");

  return wrapPage(
    lang,
    "paper",
    `
    <div class="header">
      <div class="eyebrow"><span class="rule"></span>33³ DISPLAY-P3 LUT · DARKROOM OPTICS<span class="rule"></span></div>
      <h1 class="headline">${isZh ? '6 款 33<sup style="font-size:0.58em;vertical-align:0.34em;font-weight:500">3</sup> 胶片色准，<br/>游标尺微调显影浓度' : 'Six 33<sup style="font-size:0.54em;vertical-align:0.42em">3</sup> Display-P3 LUTs,<br/>Dialed on a Vernier Scale'}</h1>
      <p class="subhead">${isZh ? "AgX 高光柔滚 · 微妙红晕 · 九宫格、多页刊与 PDF 全链路同色" : "AgX highlight roll-off, halation & unified color across zines & PDF"}</p>
    </div>

    <div class="stage">
      <div class="lut-stage">
        <div class="top-duo">
          <div class="grid-card">
            <div class="plate"><img src="${srcURI("grid-9up-lut.png")}" /></div>
            <div class="mini-cap">
              <span>${isZh ? "九宫格实出 · 33³ LUT 统一显影" : "9-GRID · UNIFIED 33³ LUT"}</span>
              <strong>P3</strong>
            </div>
          </div>

          <div class="swatch-stack">
            ${swatches
              .map(
                (s) => `
              <div class="swatch${s.active ? " active" : ""}">
                <div class="swatch-img"><img src="${srcURI(`luts/lut-${s.id}.png`)}" /></div>
                <div class="swatch-meta">
                  <span class="swatch-code">${s.code}</span>
                  <span class="swatch-name">${s.name}</span>
                </div>
              </div>`
              )
              .join("")}
          </div>
        </div>

        <div class="vernier-console">
          <div class="vernier-top">
            <div class="vernier-readout">FZ-01 · 86%<span>${isZh ? "零印 01 · 清负" : "Clean Neg"}</span></div>
            <div class="vernier-pill">33×33×33 .CUBE · DISPLAY P3</div>
          </div>
          <div class="ruler-track">
            ${ticks}
            <div class="needle"></div>
          </div>
          <div class="ruler-labels">
            <span>0%</span><span>25%</span><span>50%</span><span>75%</span><span>100%</span>
          </div>
          <div class="optics-row">
            <span>AgX ROLL-OFF</span>
            <span>HALATION · PRO-MIST</span>
            <span>${isZh ? "本机记住常用胶片" : "LOCAL FAVORITE STOCK"}</span>
          </div>
        </div>
      </div>
    </div>

    <div class="footer">
      <span class="accent">${isZh ? "真实 .cube 3D LUT 离线渲染" : "REAL .CUBE 3D LUT ON-DEVICE"}</span>
      <span>0% – 100% VERNIER INTENSITY</span>
    </div>
    `,
    css
  );
}

/* ============================================================================
 * CARD 04: Motion — 1.5s Metal GPU Glassine-Unveil Flip Reel + Paper ASMR Stage
 * ============================================================================ */
function buildCard04(lang) {
  const isZh = lang === "zh";
  const css = `
    .motion-stage {
      width: 100%;
      height: 100%;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 20px;
    }
    .stage-preview-shell {
      width: 100%;
      border-radius: 24px;
      background: #101012;
      border: 1px solid rgba(217, 160, 102, 0.28);
      padding: 18px 20px 20px;
      box-shadow: 0 30px 72px rgba(0, 0, 0, 0.72);
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .stage-bar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: var(--dark-muted);
    }
    .stage-bar .live-pill {
      display: inline-flex;
      align-items: center;
      gap: 7px;
      color: var(--copper-dark);
      font-weight: 600;
    }
    .stage-bar .dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: var(--copper-dark);
    }
    .video-frame-box {
      position: relative;
      width: 100%;
      height: 368px;
      border-radius: 14px;
      overflow: hidden;
      background: #07080A;
      border: 1px solid rgba(244, 242, 237, 0.10);
      display: flex;
      align-items: center;
      justify-content: center;
    }
    .video-frame-box img {
      height: 100%;
      width: auto;
      max-width: 100%;
      object-fit: contain;
      transform: scale(1.28);
      display: block;
    }
    .time-rail {
      display: flex;
      align-items: center;
      gap: 12px;
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: var(--dark-muted);
    }
    .progress-bar {
      flex: 1;
      height: 3px;
      border-radius: 2px;
      background: rgba(244, 242, 237, 0.14);
      position: relative;
    }
    .progress-fill {
      width: 56%;
      height: 100%;
      border-radius: 2px;
      background: var(--copper-dark);
    }
    .toggle-row {
      display: flex;
      gap: 10px;
      justify-content: center;
    }
    .toggle-chip {
      padding: 8px 16px;
      border-radius: 999px;
      background: rgba(217, 160, 102, 0.13);
      border: 1px solid rgba(217, 160, 102, 0.36);
      color: var(--dark-ink);
      font-size: 12.5px;
      font-weight: 500;
      display: inline-flex;
      align-items: center;
      gap: 8px;
    }
    .toggle-chip .state {
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: var(--copper-dark);
    }
    .drawer-wrap {
      width: 100%;
      border-radius: 20px;
      overflow: hidden;
      border: 1px solid rgba(244, 242, 237, 0.13);
      box-shadow: 0 24px 56px rgba(0, 0, 0, 0.60);
    }
    .drawer-wrap img {
      width: 100%;
      display: block;
    }
    .en-storyboard {
      width: 100%;
      border-radius: 20px;
      padding: 18px 20px;
      background: #141417;
      border: 1px solid rgba(244, 242, 237, 0.11);
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .en-sb-head {
      display: flex;
      justify-content: space-between;
      font-family: 'FZMono', monospace;
      font-size: 11px;
      color: var(--dark-muted);
    }
    .en-sb-head strong { color: var(--copper-dark); }
    .en-sb-grid {
      display: grid;
      grid-template-columns: 0.9fr 1.25fr 0.9fr;
      gap: 12px;
      align-items: center;
    }
    .sb-step {
      display: flex;
      flex-direction: column;
      gap: 7px;
      text-align: center;
    }
    .sb-step .plate {
      height: 170px;
      border-radius: 7px;
    }
    .sb-step .label {
      font-family: 'FZMono', monospace;
      font-size: 10.5px;
      color: var(--dark-muted);
    }
    .spec-grid {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 10px;
    }
    .spec-cell {
      padding: 12px 10px;
      border-radius: 12px;
      background: rgba(255, 255, 255, 0.03);
      border: 1px solid rgba(244, 242, 237, 0.08);
      text-align: center;
    }
    .spec-cell .v {
      font-family: 'FZMono', monospace;
      font-size: 15px;
      font-weight: 600;
      color: var(--copper-dark);
      margin-bottom: 3px;
    }
    .spec-cell .k {
      font-size: 11.5px;
      color: var(--dark-muted);
    }
  `;

  const lowerBlock = isZh
    ? `
      <div class="drawer-wrap">
        <img src="${srcURI("ui-dark-export-panel.png")}" />
      </div>
    `
    : `
      <div class="en-storyboard">
        <div class="en-sb-head">
          <span>3-ACT DARKROOM STORYBOARD</span>
          <strong>ZERO-COPY METAL GPU</strong>
        </div>
        <div class="en-sb-grid">
          <div class="sb-step">
            <div class="plate"><img src="${srcURI("cover-25d-folio.png")}" /></div>
            <div class="label">0.4s · Glassine Unveil</div>
          </div>
          <div class="sb-step">
            <div class="plate"><img src="${srcURI("spread-clean-book.png")}" /></div>
            <div class="label">2.8s · Tactile Spread Flip</div>
          </div>
          <div class="sb-step">
            <div class="plate"><img src="${srcURI("page-kyoto-gallery.png")}" /></div>
            <div class="label">5.8s · Finale Hold</div>
          </div>
        </div>
        <div class="spec-grid">
          <div class="spec-cell"><div class="v">~1.5s</div><div class="k">Metal GPU Export</div></div>
          <div class="spec-cell"><div class="v">1080×1920</div><div class="k">30fps H.264 MP4</div></div>
          <div class="spec-cell"><div class="v">-18 LUFS</div><div class="k">Offline Paper ASMR</div></div>
        </div>
      </div>
    `;

  return wrapPage(
    lang,
    "dark",
    `
    <div class="header">
      <div class="eyebrow"><span class="rule"></span>METAL GPU · 5.8S REEL · PROCEDURAL PAPER ASMR<span class="rule"></span></div>
      <h1 class="headline">${isZh ? "1.5 秒翻书短片，<br/>听见纸页轻启的声音" : "5.8s Book-Flip Reels,<br/>Rendered in 1.5s on Metal"}</h1>
      <p class="subhead">${isZh ? "硫酸纸轻启显影 · 离线合成真实纸声 · 纸声与铜微戳原地切换" : "Glassine unveil, tactile spread turns & offline paper ASMR"}</p>
    </div>

    <div class="stage">
      <div class="motion-stage">
        <div class="stage-preview-shell">
          <div class="stage-bar">
            <span class="live-pill"><span class="dot"></span>${isZh ? "暗房实播舞台 · 翻书开箱短片" : "DARKROOM PREVIEW STAGE · LIVE LOOP"}</span>
            <span>1080×1920 · 30FPS · ~1.5S GPU</span>
          </div>
          <div class="video-frame-box">
            <img src="${srcURI("video-flip-spread.png")}" />
          </div>
          <div class="time-rail">
            <span>03.2s</span>
            <div class="progress-bar"><div class="progress-fill"></div></div>
            <span>05.8s</span>
          </div>
          <div class="toggle-row">
            <div class="toggle-chip">${isZh ? "纸声音轨" : "Paper ASMR"} <span class="state">${isZh ? "开" : "ON"}</span></div>
            <div class="toggle-chip">${isZh ? "显影铜微戳" : "Copper Micro-Stamp"} <span class="state">${isZh ? "开" : "ON"}</span></div>
          </div>
        </div>

        ${lowerBlock}
      </div>
    </div>

    <div class="footer">
      <span class="accent">${isZh ? "零软件广告 · 无损硬件编码" : "ZERO WATERMARK ADS · H.264 + AAC"}</span>
      <span>174 FRAMES · METAL ZERO-COPY</span>
    </div>
    `,
    css
  );
}

/* ============================================================================
 * CARD 05: Printmaking — Ex Libris Colophon + A5 300dpi Bleed PDF (3+ Photos)
 * ============================================================================ */
function buildCard05(lang) {
  const isZh = lang === "zh";
  const css = `
    .print-stage {
      width: 100%;
      height: 100%;
      display: flex;
      flex-direction: column;
      gap: 22px;
      justify-content: center;
    }
    .diptych {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 18px;
      align-items: center;
    }
    .sheet-col {
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .sheet-col .plate {
      aspect-ratio: 3 / 4;
      border-radius: 7px;
    }
    .sheet-label {
      display: flex;
      justify-content: space-between;
      font-family: 'FZMono', monospace;
      font-size: 10.5px;
      color: var(--paper-muted);
      padding: 0 2px;
    }
    .sheet-label strong { color: var(--copper-light); font-weight: 600; }

    /* Pre-press A5 Bleed Blueprint Frame */
    .prepress-box {
      position: relative;
      width: 100%;
      padding: 22px 24px 20px;
      border-radius: 18px;
      background: #FAF8F3;
      border: 1px solid var(--paper-hairline);
      box-shadow: 0 20px 44px rgba(26, 22, 16, 0.10);
    }
    .crop-wrap {
      position: relative;
      padding: 12px;
      border: 1px dashed rgba(138, 78, 26, 0.45);
      border-radius: 6px;
      margin-bottom: 14px;
    }
    .crop-tag {
      position: absolute;
      top: -9px;
      right: 12px;
      background: #FAF8F3;
      padding: 0 8px;
      font-family: 'FZMono', monospace;
      font-size: 10px;
      color: var(--copper-light);
      letter-spacing: 0.06em;
    }
    .crop-wrap .plate {
      width: 100%;
      aspect-ratio: 3 / 2;
      border-radius: 3px;
      box-shadow: 0 10px 24px rgba(26, 22, 16, 0.14);
    }
    .endpoints-4 {
      display: grid;
      grid-template-columns: repeat(4, 1fr);
      gap: 8px;
    }
    .ep {
      padding: 10px 8px;
      border-radius: 10px;
      background: #F3F0E9;
      border: 1px solid rgba(26, 25, 24, 0.08);
      text-align: center;
    }
    .ep .t {
      font-size: 12px;
      font-weight: 600;
      color: var(--paper-ink);
      margin-bottom: 3px;
    }
    .ep .s {
      font-family: 'FZMono', monospace;
      font-size: 9.5px;
      color: var(--copper-light);
    }
  `;

  const endpoints = isZh
    ? [
        { t: "翻书短片", s: "5.8s MP4" },
        { t: "微信跨页", s: "2400×1600" },
        { t: "小红书拆页", s: "0px 无缝" },
        { t: "A5 印刷 PDF", s: "300dpi +3mm" },
      ]
    : [
        { t: "Flip Reel", s: "5.8s MP4" },
        { t: "Wide Spread", s: "2400×1600" },
        { t: "Split Plates", s: "0px Seam" },
        { t: "A5 Print PDF", s: "300dpi +3mm" },
      ];

  return wrapPage(
    lang,
    "paper",
    `
    <div class="header">
      <div class="eyebrow"><span class="rule"></span>EX LIBRIS COLOPHON · A5 300DPI BLEED PDF<span class="rule"></span></div>
      <h1 class="headline">${isZh ? "3 张起排多页刊，<br/>末页落印藏书票铜章" : "From 3 Photos to Press,<br/>Sealed with an Ex Libris"}</h1>
      <p class="subhead">${isZh ? "活版刊号与矢量藏书票铜印 · 同步直出 300dpi A5 满出血 PDF" : "Letterpress colophon, copper seal & 300dpi A5 bleed PDF"}</p>
    </div>

    <div class="stage">
      <div class="print-stage">
        <div class="diptych">
          <div class="sheet-col">
            <div class="plate"><img src="${srcURI("colophon-bookplate.png")}" /></div>
            <div class="sheet-label">
              <span>${isZh ? "末页藏书票 · 零外发隔离" : "EX LIBRIS COLOPHON"}</span>
              <strong>NO.008</strong>
            </div>
          </div>
          <div class="sheet-col">
            <div class="plate"><img src="${srcURI("edition-daylight-press.png")}" /></div>
            <div class="sheet-label">
              <span>${isZh ? "3 张起解锁多页画刊" : "3+ PHOTOS MULTI-PAGE"}</span>
              <strong>DAYLIGHT</strong>
            </div>
          </div>
        </div>

        <div class="prepress-box">
          <div class="crop-wrap">
            <div class="crop-tag">MEDIABOX 154×216MM · TRIMBOX 148×210MM · +3MM BLEED</div>
            <div class="plate"><img src="${srcURI("spread-clean-book.png")}" /></div>
          </div>
          <div class="endpoints-4">
            ${endpoints.map((ep) => `<div class="ep"><div class="t">${ep.t}</div><div class="s">${ep.s}</div></div>`).join("")}
          </div>
        </div>
      </div>
    </div>

    <div class="footer">
      <span class="accent">${isZh ? "4 终点一键出片 · 装订零白缝" : "4 OFFLINE PUBLISHING ENDPOINTS"}</span>
      <span>148×210MM A5 · 300 DPI</span>
    </div>
    `,
    css
  );
}

/* ============================================================================
 * GITHUB HERO BANNER (2400×1200 @2x = 1200×600 CSS px)
 * ============================================================================ */
function buildGitHubBanner() {
  const css = `
    .banner {
      position: relative;
      width: 100%;
      height: 100%;
      background:
        radial-gradient(ellipse 70% 55% at 50% 0%, rgba(217, 160, 102, 0.11), transparent 72%),
        linear-gradient(180deg, #0E0E10 0%, #09090B 100%);
      color: #F4F2ED;
      padding: 36px 48px 30px;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
      overflow: hidden;
    }
    .banner::before {
      content: "";
      position: absolute;
      inset: 0;
      pointer-events: none;
      opacity: 0.035;
      background-image: url("data:image/svg+xml,%3Csvg viewBox='0 0 180 180' xmlns='http://www.w3.org/2000/svg'%3E%3Cfilter id='n'%3E%3CfeTurbulence type='fractalNoise' baseFrequency='0.88' numOctaves='2' stitchTiles='stitch'/%3E%3C/filter%3E%3Crect width='100%25' height='100%25' filter='url(%23n)'/%3E%3C/svg%3E");
    }
    .b-top {
      position: relative;
      z-index: 2;
      display: flex;
      justify-content: space-between;
      align-items: center;
    }
    .brand {
      display: flex;
      align-items: center;
      gap: 16px;
    }
    .brand-icon {
      width: 50px;
      height: 50px;
      border-radius: 12px;
      overflow: hidden;
      box-shadow: 0 8px 22px rgba(0,0,0,0.5), 0 0 0 1px rgba(244,242,237,0.16);
    }
    .brand-icon img { width: 100%; height: 100%; display: block; }
    .brand-title {
      display: flex;
      align-items: baseline;
      gap: 12px;
    }
    .brand-title .zh {
      font-family: 'Songti SC', 'STSong', serif;
      font-size: 32px;
      font-weight: 600;
      letter-spacing: 0.08em;
    }
    .brand-title .en {
      font-family: 'FZInstrument', Georgia, serif;
      font-style: italic;
      font-size: 34px;
      color: #D9A066;
    }
    .brand-sub {
      font-size: 13px;
      color: #A8A49E;
      margin-top: 2px;
    }
    .seal-pill {
      padding: 8px 16px;
      border-radius: 999px;
      border: 1px solid rgba(217, 160, 102, 0.42);
      background: rgba(217, 160, 102, 0.10);
      font-family: 'FZMono', monospace;
      font-size: 11px;
      letter-spacing: 0.11em;
      color: #D9A066;
    }

    .gallery-row {
      position: relative;
      z-index: 2;
      display: grid;
      grid-template-columns: repeat(5, 1fr);
      gap: 18px;
      align-items: end;
      margin: 8px 0;
    }
    .g-card {
      display: flex;
      flex-direction: column;
      gap: 9px;
      align-items: center;
    }
    .g-card .g-plate {
      width: 100%;
      aspect-ratio: 3 / 4;
      border-radius: 7px;
      overflow: hidden;
      box-shadow:
        0 20px 44px rgba(0, 0, 0, 0.65),
        0 0 0 1px rgba(244, 242, 237, 0.11);
    }
    .g-card.featured .g-plate {
      transform: translateY(-6px);
      box-shadow:
        0 26px 56px rgba(0, 0, 0, 0.78),
        0 0 0 1.5px rgba(217, 160, 102, 0.48);
    }
    .g-card .g-plate img {
      width: 100%;
      height: 100%;
      object-fit: cover;
      display: block;
    }
    .g-card .g-label {
      font-family: 'FZMono', monospace;
      font-size: 10.5px;
      letter-spacing: 0.06em;
      color: #A8A49E;
    }
    .g-card.featured .g-label { color: #D9A066; }

    .b-foot {
      position: relative;
      z-index: 2;
      padding-top: 14px;
      border-top: 1px solid rgba(244, 242, 237, 0.10);
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-family: 'FZMono', monospace;
      font-size: 11px;
      letter-spacing: 0.09em;
      color: #8E8A84;
    }
    .b-foot strong { color: #D9A066; font-weight: 500; }
  `;

  return `<!doctype html>
<html>
<head><meta charset="utf-8" /><style>${baseCSS()}${css}</style></head>
<body>
  <div class="banner">
    <div class="b-top">
      <div class="brand">
        <div class="brand-icon"><img src="${fileURI(appIconPath)}" /></div>
        <div>
          <div class="brand-title"><span class="zh">零印</span><span class="en">FolioZero</span></div>
          <div class="brand-sub">Offline-first iOS editorial darkroom · Turn everyday iPhone photos into private photography zines</div>
        </div>
      </div>
      <div class="seal-pill">0 BYTES OFF-DEVICE · MIT OPEN SOURCE</div>
    </div>

    <div class="gallery-row">
      <div class="g-card featured">
        <div class="g-plate"><img src="${srcURI("cover-25d-folio.png")}" /></div>
        <div class="g-label">2.5D DEPTH COVER</div>
      </div>
      <div class="g-card">
        <div class="g-plate"><img src="${srcURI("edition-daylight-press.png")}" /></div>
        <div class="g-label">DAYLIGHT PRESS · 3+</div>
      </div>
      <div class="g-card">
        <div class="g-plate"><img src="${srcURI("edition-darkroom-noir.png")}" /></div>
        <div class="g-label">DARKROOM NOIR · EXIF</div>
      </div>
      <div class="g-card">
        <div class="g-plate"><img src="${srcURI("edition-silver-portrait.png")}" /></div>
        <div class="g-label">SILVER SCOPE · 16:9</div>
      </div>
      <div class="g-card">
        <div class="g-plate"><img src="${srcURI("colophon-bookplate.png")}" /></div>
        <div class="g-label">EX LIBRIS COLOPHON</div>
      </div>
    </div>

    <div class="b-foot">
      <span><strong>4 PRINT EDITIONS</strong> · 6× 33³ P3 LUTS · 5.8S METAL FLIP REEL · A5 300DPI BLEED PDF</span>
      <span>IOS 17+ · SWIFT 6 · 342 AUTOMATED TESTS</span>
    </div>
  </div>
</body>
</html>`;
}

function renderHtmlToPng(chromeBin, html, outPath, cssWidth, cssHeight) {
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "foliozero-render-"));
  const htmlPath = path.join(tmpDir, "card.html");
  try {
    fs.writeFileSync(htmlPath, html, "utf8");
    execFileSync(
      chromeBin,
      [
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--hide-scrollbars",
        "--allow-file-access-from-files",
        "--force-device-scale-factor=2",
        `--window-size=${cssWidth},${cssHeight}`,
        "--virtual-time-budget=2500",
        `--screenshot=${outPath}`,
        fileURI(htmlPath),
      ],
      { stdio: "pipe" }
    );
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const chromeBin = findChromeExecutable();
  const spec = SIZES[opts.size];

  if (opts.only === "all" || opts.only === "screenshots") {
    const langs = opts.lang === "all" ? ["zh", "en"] : [opts.lang];
    const builders = [
      { slug: "01-hero-25d-editions", fn: buildCard01 },
      { slug: "02-privacy-offline-darkroom", fn: buildCard02 },
      { slug: "03-film-luts-vernier", fn: buildCard03 },
      { slug: "04-metal-flip-reel-asmr", fn: buildCard04 },
      { slug: "05-ex-libris-a5-pdf", fn: buildCard05 },
    ];

    for (const lang of langs) {
      const targetDir = opts.size === "6.9"
        ? path.join(defaultOutRoot, lang)
        : path.join(defaultOutRoot, `${lang}-${spec.folder}`);
      for (const card of builders) {
        const outPath = path.join(targetDir, `${card.slug}.png`);
        renderHtmlToPng(chromeBin, card.fn(lang), outPath, spec.width, spec.height);
        console.log(`[OK] Rendered ${path.relative(repoRoot, outPath)} (${spec.pixelWidth}x${spec.pixelHeight})`);
      }
    }
  }

  if (opts.only === "all" || opts.only === "banner") {
    renderHtmlToPng(chromeBin, buildGitHubBanner(), defaultBannerOut, 1200, 600);
    console.log(`[OK] Rendered ${path.relative(repoRoot, defaultBannerOut)} (2400x1200)`);
  }
}

main();
