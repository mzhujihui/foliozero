/**
 * FolioZero Artboard R1–R4 Deterministic Physical Layout Solver (Web Live X-Ray Engine)
 * Mirrors iOS Swift `ArtboardConstraintSolver.swift` + `ArtboardColor` OKLCH math:
 *   - R1: Aspect-preserving crop, zero upscaling, >=95% face/pet mask coverage (auto safe-rect / zoom relax)
 *   - R2: Separating Axis Theorem (SAT) collision + 8-direction 6-step binary-refined minimal push-off
 *   - R4: 16×16 pixel luminance mean/stdDev sampling + OKLCH hue-preserving lightness shift / paper badge plate
 * Zero external dependencies · Pure ES module shared by browser UI and Node test suite.
 */

export const CANVAS_WIDTH = 1200;
export const CANVAS_HEIGHT = 1600;
export const DEFAULT_SAFE_INSET = 44;

// Fixed 8 search directions matching ArtboardConstraintSolver.swift §7 R2
export const R2_DIRECTIONS = Object.freeze([
  { x: 0, y: -1, label: "↑ 上移避让" },
  { x: 1, y: 0, label: "→ 右移避让" },
  { x: -1, y: 0, label: "← 左移避让" },
  { x: 0, y: 1, label: "↓ 下移避让" },
  { x: Math.SQRT1_2, y: -Math.SQRT1_2, label: "↗ 右上避让" },
  { x: -Math.SQRT1_2, y: -Math.SQRT1_2, label: "↖ 左上避让" },
  { x: Math.SQRT1_2, y: Math.SQRT1_2, label: "↘ 右下避让" },
  { x: -Math.SQRT1_2, y: Math.SQRT1_2, label: "↙ 左下避让" },
]);

export const PHYSICS_SCENES = Object.freeze({
  pet_golden: {
    id: "pet_golden",
    tabLabel: "场景 A · 周末奔跑小金毛（宠物 + 远景微脸）",
    shortLabel: "周末萌宠 · 小金毛",
    assetToken: "asset://pet/park",
    sampleSrc: "./samples/scene-pet-park.jpg",
    pixelSize: [864, 1152],
    originalPixelSize: [3024, 4032],
    archetype: "petJournal",
    paperHex: "#F6F0E2",
    headlineText: "向你冲过来的那一秒",
    sublineText: "GOLDEN HOUR · 草坪 · 2026.12.23",
    defaultTextBox: { x: 245, y: 420, w: 710, h: 126 },
    safePresetBox: { x: 180, y: 1270, w: 840, h: 126 },
    inkPresets: [
      { id: "grass_clash", label: "草地撞色暖金", hex: "#B99958", role: "headline" },
      { id: "cream_light", label: "逆光浅奶油字", hex: "#EFE4C8", role: "headline" },
      { id: "espresso_ink", label: "深烘浓墨棕", hex: "#2A2118", role: "headline" },
    ],
    faces: [
      {
        id: "pet_hero",
        box: [0.3819, 0.2517, 0.3472, 0.1997],
        kind: "pet",
        minor: false,
        note: "金毛幼犬面部（含飞起双耳）",
      },
      {
        id: "picnic_1",
        box: [0.0231, 0.2587, 0.0463, 0.0347],
        kind: "human",
        minor: true,
        note: "远景野餐路人 A",
      },
      {
        id: "picnic_2",
        box: [0.0984, 0.2622, 0.0324, 0.026],
        kind: "human",
        minor: true,
        note: "远景野餐路人 B",
      },
      {
        id: "picnic_3",
        box: [0.7731, 0.2674, 0.0255, 0.0191],
        kind: "human",
        minor: true,
        note: "远景草坪行人",
      },
    ],
    outboundWirePayload: {
      protocolVersion: "foliozero.artboard.v1",
      schema: "foliozero.artboard/1.0",
      userConfirmedAudit: true,
      rawImageBytes: 0,
      rawGpsCoordinates: 0,
      faceCoordinatesOnWire: 0,
      frames: [
        {
          assetToken: "asset://pet/park",
          sceneCategory: "golden_hour",
          aspectRatio: 0.75,
          capturedTimeBucket: "afternoon",
          dominantPalette: ["#6B5B3E", "#C89B54", "#E9DFC6", "#4A6234", "#2A2118"],
          ambientKeywords: ["meadow", "golden_light", "coffee_cup"],
        },
      ],
      artboardBindKeys: ["exif.date", "user.title"],
    },
  },
  portrait_cafe: {
    id: "portrait_cafe",
    tabLabel: "场景 B · 窗边侧光人像（杂志封面避脸）",
    shortLabel: "窗边人像 · 封面",
    assetToken: "asset://checkin/portrait",
    sampleSrc: "./samples/scene-checkin-portrait.jpg",
    pixelSize: [864, 1152],
    originalPixelSize: [3024, 4032],
    archetype: "magazinePage",
    paperHex: "#FBF6EC",
    headlineText: "慢一点，也没关系",
    sublineText: "VOL.01 · 窗边斜阳与冰拿铁",
    defaultTextBox: { x: 290, y: 390, w: 660, h: 124 },
    safePresetBox: { x: 96, y: 1310, w: 680, h: 124 },
    inkPresets: [
      { id: "wall_clash", label: "米墙撞色亚麻金", hex: "#C8B698", role: "headline" },
      { id: "latte_mid", label: "拿铁中灰棕", hex: "#7D6957", role: "headline" },
      { id: "espresso_dark", label: "浓缩深咖字", hex: "#2F2118", role: "headline" },
    ],
    faces: [
      {
        id: "portrait_hero",
        box: [0.4144, 0.2274, 0.1968, 0.1823],
        kind: "human",
        minor: false,
        note: "窗边女生侧脸安全区",
      },
    ],
    outboundWirePayload: {
      protocolVersion: "foliozero.artboard.v1",
      schema: "foliozero.artboard/1.0",
      userConfirmedAudit: true,
      rawImageBytes: 0,
      rawGpsCoordinates: 0,
      faceCoordinatesOnWire: 0,
      frames: [
        {
          assetToken: "asset://checkin/portrait",
          sceneCategory: "portrait",
          aspectRatio: 0.75,
          capturedTimeBucket: "afternoon",
          dominantPalette: ["#DFD5C5", "#9B7B5C", "#FBF6EC", "#5C4636", "#2F2118"],
          ambientKeywords: ["window_light", "iced_latte", "croissant"],
        },
      ],
      artboardBindKeys: ["exif.time", "user.place"],
    },
  },
});

/* ==========================================================================
   Color & OKLCH Contrast Primitives (Matches ArtboardColor in Swift)
   ========================================================================== */

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v));
}

function linearizeChannel(c) {
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function unlinearizeChannel(c) {
  const cl = clamp(c, 0, 1);
  return cl <= 0.0031308 ? 12.92 * cl : 1.055 * Math.pow(cl, 1 / 2.4) - 0.055;
}

export function parseHexColor(hex) {
  const clean = String(hex || "#222222").trim().replace(/^#/, "");
  if (clean.length === 3) {
    return {
      r: parseInt(clean[0] + clean[0], 16) / 255,
      g: parseInt(clean[1] + clean[1], 16) / 255,
      b: parseInt(clean[2] + clean[2], 16) / 255,
    };
  }
  const val = parseInt(clean.slice(0, 6), 16);
  if (Number.isNaN(val)) return { r: 0.15, g: 0.13, b: 0.11 };
  return {
    r: ((val >> 16) & 0xff) / 255,
    g: ((val >> 8) & 0xff) / 255,
    b: (val & 0xff) / 255,
  };
}

export function rgbToHex({ r, g, b }) {
  const ri = Math.round(clamp(r, 0, 1) * 255);
  const gi = Math.round(clamp(g, 0, 1) * 255);
  const bi = Math.round(clamp(b, 0, 1) * 255);
  return `#${[ri, gi, bi].map((x) => x.toString(16).padStart(2, "0")).join("").toUpperCase()}`;
}

export function relativeLuminance({ r, g, b }) {
  const lr = linearizeChannel(r);
  const lg = linearizeChannel(g);
  const lb = linearizeChannel(b);
  return Math.max(0, 0.2126 * lr + 0.7152 * lg + 0.0722 * lb);
}

export function contrastRatio(l1, l2) {
  const hi = Math.max(l1, l2);
  const lo = Math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

export function rgbToOklch({ r, g, b }) {
  const lr = linearizeChannel(r);
  const lg = linearizeChannel(g);
  const lb = linearizeChannel(b);

  const lRaw = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb;
  const mRaw = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb;
  const sRaw = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb;

  const l = Math.cbrt(lRaw);
  const m = Math.cbrt(mRaw);
  const s = Math.cbrt(sRaw);

  const L = 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s;
  const a = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s;
  const bVal = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s;

  const C = Math.hypot(a, bVal);
  const H = Math.atan2(bVal, a);
  const hueDeg = ((H * 180) / Math.PI + 360) % 360;
  return { L, C, H, hueDeg };
}

function oklabToLinearSrgb(L, a, b) {
  const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3);
  const m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3);
  const s = Math.pow(L - 0.0894841775 * a - 1.291485548 * b, 3);
  return {
    r: 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    g: -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    b: -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
  };
}

/**
 * R4 OKLCH hue-preserving lightness solver:
 * Holds hue angle H constant, searches minimal |deltaL| in [-1, +1] until WCAG contrast >= targetRatio,
 * softly compressing chroma C when needed to stay inside sRGB/Display-P3 gamut.
 */
export function adjustColorOklchForContrast(fgHex, bgLuminance, targetRatio = 4.5) {
  const fgRgb = parseHexColor(fgHex);
  const fgLum = relativeLuminance(fgRgb);
  const initialRatio = contrastRatio(fgLum, bgLuminance);
  const startOklch = rgbToOklch(fgRgb);

  if (initialRatio >= targetRatio) {
    return {
      changed: false,
      hex: rgbToHex(fgRgb),
      deltaL: 0,
      hueDeg: startOklch.hueDeg,
      finalL: startOklch.L,
      contrast: initialRatio,
    };
  }

  let best = null;
  for (const dir of [-1, 1]) {
    let lo = 0;
    let hi = 1;
    for (let iter = 0; iter < 26; iter += 1) {
      const mid = (lo + hi) * 0.5;
      const L2 = clamp(startOklch.L + dir * mid, 0, 1);
      let c2 = startOklch.C;
      let lin = { r: 0, g: 0, b: 0 };
      for (let gIter = 0; gIter < 18; gIter += 1) {
        lin = oklabToLinearSrgb(L2, c2 * Math.cos(startOklch.H), c2 * Math.sin(startOklch.H));
        if (
          lin.r >= -1e-4 &&
          lin.r <= 1.0001 &&
          lin.g >= -1e-4 &&
          lin.g <= 1.0001 &&
          lin.b >= -1e-4 &&
          lin.b <= 1.0001
        ) {
          break;
        }
        c2 *= 0.9;
      }
      const lum = Math.max(0, 0.2126 * lin.r + 0.7152 * lin.g + 0.0722 * lin.b);
      if (contrastRatio(lum, bgLuminance) >= targetRatio) {
        hi = mid;
      } else {
        lo = mid;
      }
    }

    const Lfinal = clamp(startOklch.L + dir * hi, 0, 1);
    let cFinal = startOklch.C;
    let linFinal = { r: 0, g: 0, b: 0 };
    for (let gIter = 0; gIter < 18; gIter += 1) {
      linFinal = oklabToLinearSrgb(
        Lfinal,
        cFinal * Math.cos(startOklch.H),
        cFinal * Math.sin(startOklch.H),
      );
      if (
        linFinal.r >= -1e-4 &&
        linFinal.r <= 1.0001 &&
        linFinal.g >= -1e-4 &&
        linFinal.g <= 1.0001 &&
        linFinal.b >= -1e-4 &&
        linFinal.b <= 1.0001
      ) {
        break;
      }
      cFinal *= 0.9;
    }
    const finalLum = Math.max(0, 0.2126 * linFinal.r + 0.7152 * linFinal.g + 0.0722 * linFinal.b);
    const achieved = contrastRatio(finalLum, bgLuminance);
    if (achieved >= targetRatio - 0.02) {
      const candidateRgb = {
        r: unlinearizeChannel(linFinal.r),
        g: unlinearizeChannel(linFinal.g),
        b: unlinearizeChannel(linFinal.b),
      };
      if (!best || hi < Math.abs(best.deltaL)) {
        best = {
          changed: true,
          hex: rgbToHex(candidateRgb),
          deltaL: Lfinal - startOklch.L,
          hueDeg: startOklch.hueDeg,
          finalL: Lfinal,
          contrast: achieved,
        };
      }
    }
  }

  return best;
}

/* ==========================================================================
   Polygon & Separating Axis Theorem (SAT) Primitives
   ========================================================================== */

export function rectToPolygon(rect) {
  return [
    { x: rect.x, y: rect.y },
    { x: rect.x + rect.w, y: rect.y },
    { x: rect.x + rect.w, y: rect.y + rect.h },
    { x: rect.x, y: rect.y + rect.h },
  ];
}

export function polygonArea(poly) {
  if (!Array.isArray(poly) || poly.length < 3) return 0;
  let sum = 0;
  for (let i = 0; i < poly.length; i += 1) {
    const a = poly[i];
    const b = poly[(i + 1) % poly.length];
    sum += a.x * b.y - b.x * a.y;
  }
  return Math.abs(sum) * 0.5;
}

export function clipConvexPolygon(subject, clipper) {
  const isInside = (p, a, b) => (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) >= 0;
  const intersect = (p1, p2, a, b) => {
    const den = (p1.x - p2.x) * (a.y - b.y) - (p1.y - p2.y) * (a.x - b.x);
    const safeDen = Math.abs(den) < 1e-12 ? 1e-12 : den;
    const t = ((p1.x - a.x) * (a.y - b.y) - (p1.y - a.y) * (a.x - b.x)) / safeDen;
    return {
      x: p1.x + t * (p2.x - p1.x),
      y: p1.y + t * (p2.y - p1.y),
    };
  };

  let output = subject;
  for (let i = 0; i < clipper.length; i += 1) {
    const a = clipper[i];
    const b = clipper[(i + 1) % clipper.length];
    const input = output;
    output = [];
    if (!input.length) break;
    let s = input[input.length - 1];
    for (const e of input) {
      if (isInside(e, a, b)) {
        if (!isInside(s, a, b)) output.push(intersect(s, e, a, b));
        output.push(e);
      } else if (isInside(s, a, b)) {
        output.push(intersect(s, e, a, b));
      }
      s = e;
    }
  }
  return output;
}

export function satOverlap(polyA, polyB) {
  if (!polyA || !polyB || polyA.length < 3 || polyB.length < 3) return false;
  for (const poly of [polyA, polyB]) {
    for (let i = 0; i < poly.length; i += 1) {
      const p1 = poly[i];
      const p2 = poly[(i + 1) % poly.length];
      const ax = p1.y - p2.y;
      const ay = p2.x - p1.x;
      let aMin = Infinity;
      let aMax = -Infinity;
      for (const pt of polyA) {
        const proj = ax * pt.x + ay * pt.y;
        if (proj < aMin) aMin = proj;
        if (proj > aMax) aMax = proj;
      }
      let bMin = Infinity;
      let bMax = -Infinity;
      for (const pt of polyB) {
        const proj = ax * pt.x + ay * pt.y;
        if (proj < bMin) bMin = proj;
        if (proj > bMax) bMax = proj;
      }
      if (aMax <= bMin + 1e-4 || bMax <= aMin + 1e-4) {
        return false;
      }
    }
  }
  return true;
}

/* ==========================================================================
   R1 Pass: Safe Photo Crop, No-Upscale & >=95% Face Mask Coverage Audit
   ========================================================================== */

function computeCropForSlot(slot, assetMeta, zoom = 1.0) {
  const W = assetMeta.pixelSize[0];
  const H = assetMeta.pixelSize[1];
  const aspect = Math.max(0.05, slot.w / Math.max(1, slot.h));

  let cw;
  let ch;
  if (W / H > aspect) {
    ch = H;
    cw = H * aspect;
  } else {
    cw = W;
    ch = W / aspect;
  }

  const clampedZoom = clamp(zoom, 1.0, 4.5);
  cw /= clampedZoom;
  ch /= clampedZoom;

  const majorFaces = (assetMeta.faces || []).filter((f) => !f.minor);
  let center = { x: W * 0.5, y: H * 0.5 };
  let unionBox = null;
  let facesOverflowed = false;

  if (majorFaces.length > 0) {
    let minX = Infinity;
    let minY = Infinity;
    let maxX = -Infinity;
    let maxY = -Infinity;
    for (const f of majorFaces) {
      const [bx, by, bw, bh] = f.box;
      const fx = bx * W;
      const fy = by * H;
      const fw = bw * W;
      const fh = bh * H;
      minX = Math.min(minX, fx - 0.15 * fw);
      minY = Math.min(minY, fy - 0.15 * fh);
      maxX = Math.max(maxX, fx + 1.15 * fw);
      maxY = Math.max(maxY, fy + 1.15 * fh);
    }
    const u0x = Math.max(0, minX);
    const u0y = Math.max(0, minY);
    const u1x = Math.min(W, maxX);
    const u1y = Math.min(H, maxY);
    unionBox = {
      x: u0x,
      y: u0y,
      w: Math.max(1, u1x - u0x),
      h: Math.max(1, u1y - u0y),
    };
    if (unionBox.w > cw + 0.5 || unionBox.h > ch + 0.5) {
      facesOverflowed = true;
    }
    center = { x: unionBox.x + unionBox.w * 0.5, y: unionBox.y + unionBox.h * 0.5 };
  }

  let cx = clamp(center.x - cw * 0.5, 0, Math.max(0, W - cw));
  let cy = clamp(center.y - ch * 0.5, 0, Math.max(0, H - ch));

  if (unionBox) {
    if (unionBox.x < cx) cx = unionBox.x;
    if (unionBox.x + unionBox.w > cx + cw) cx = unionBox.x + unionBox.w - cw;
    if (unionBox.y < cy) cy = unionBox.y;
    if (unionBox.y + unionBox.h > cy + ch) cy = unionBox.y + unionBox.h - ch;
    cx = clamp(cx, 0, Math.max(0, W - cw));
    cy = clamp(cy, 0, Math.max(0, H - ch));
  }

  return {
    crop: { x: cx, y: cy, w: cw, h: ch },
    facesOverflowed,
  };
}

function buildMaskPolygon(shape, slot) {
  if (shape === "circle") {
    const cx = slot.x + slot.w * 0.5;
    const cy = slot.y + slot.h * 0.5;
    const rx = Math.min(slot.w, slot.h) * 0.44;
    const ry = rx;
    return Array.from({ length: 36 }, (_, k) => {
      const ang = (k * Math.PI * 2) / 36;
      return { x: cx + rx * Math.cos(ang), y: cy + ry * Math.sin(ang) };
    });
  }
  if (shape === "tornEdge") {
    const inset = 16;
    return rectToPolygon({
      x: slot.x + inset,
      y: slot.y + inset,
      w: Math.max(10, slot.w - inset * 2),
      h: Math.max(10, slot.h - inset * 2),
    });
  }
  return null;
}

export function solveR1PhotoSafety({
  slot = { x: 0, y: 0, w: CANVAS_WIDTH, h: CANVAS_HEIGHT },
  assetMeta,
  requestedMask = "rect",
  requestedZoom = 1.0,
  enabled = true,
}) {
  const changes = [];
  let effectiveZoom = clamp(Number(requestedZoom) || 1.0, 1.0, 4.5);
  let effectiveMask = requestedMask || "rect";

  let { crop, facesOverflowed } = computeCropForSlot(slot, assetMeta, effectiveZoom);

  if (enabled && facesOverflowed && effectiveZoom > 1.0) {
    const prevZoom = effectiveZoom;
    effectiveZoom = 1.0;
    ({ crop, facesOverflowed } = computeCropForSlot(slot, assetMeta, effectiveZoom));
    changes.push({
      rule: "R1",
      action: "zoomReset",
      detail: `缩放 ${prevZoom.toFixed(2)}x 导致主体面部超出裁切窗，已自动回退至 1.00x`,
      fromValue: prevZoom.toFixed(2),
      toValue: "1.00",
    });
  }

  const PW = assetMeta.pixelSize[0];
  const PH = assetMeta.pixelSize[1];
  const OW = (assetMeta.originalPixelSize ?? assetMeta.pixelSize)[0];
  const scaleRatio = (slot.w / Math.max(1, crop.w)) * (PW / Math.max(1, OW));
  const upscalePct = Math.max(0, (scaleRatio - 1) * 100);

  const scale = slot.w / Math.max(1, crop.w);
  const majorFaces = (assetMeta.faces || []).filter((f) => !f.minor);

  const evalCoverage = (maskShape) => {
    if (majorFaces.length === 0) return 1.0;
    const maskPoly = buildMaskPolygon(maskShape, slot);
    const winPoly = rectToPolygon(slot);
    let minCov = 1.0;
    for (const f of majorFaces) {
      const [bx, by, bw, bh] = f.box;
      const lx = slot.x + (bx * PW - crop.x) * scale;
      const ly = slot.y + (by * PH - crop.y) * scale;
      const lw = bw * PW * scale;
      const lh = bh * PH * scale;
      const faceArea = Math.max(1e-6, lw * lh);
      let poly = clipConvexPolygon(rectToPolygon({ x: lx, y: ly, w: lw, h: lh }), winPoly);
      if (maskPoly) {
        poly = clipConvexPolygon(poly, maskPoly);
      }
      minCov = Math.min(minCov, polygonArea(poly) / faceArea);
    }
    return minCov;
  };

  const rawCoverage = evalCoverage(effectiveMask);
  let finalCoverage = rawCoverage;

  if (enabled && rawCoverage < 0.95 && effectiveMask !== "rect") {
    const prevMask = effectiveMask;
    effectiveMask = "rect";
    finalCoverage = evalCoverage("rect");
    changes.push({
      rule: "R1",
      action: "maskDowngradedToSafeRect",
      detail: `异形遮罩 '${prevMask}' 裁切主体面部（完整度 ${(rawCoverage * 100).toFixed(0)}% < 95%），自动降级为安全矩形`,
      fromValue: prevMask,
      toValue: "rect",
    });
  }

  // Construct canvas-space protected safe zones with identical margin formula to Swift runR1Pass
  const protectedZones = [];
  for (const f of assetMeta.faces || []) {
    const [bx, by, bw, bh] = f.box;
    const fx = bx * PW;
    const fy = by * PH;
    const fw = bw * PW;
    const fh = bh * PH;
    if (Math.min(fx + fw, crop.x + crop.w) <= Math.max(fx, crop.x)) continue;
    if (Math.min(fy + fh, crop.y + crop.h) <= Math.max(fy, crop.y)) continue;

    const lx = slot.x + (fx - crop.x) * scale;
    const ly = slot.y + (fy - crop.y) * scale;
    const lw = fw * scale;
    const lh = fh * scale;

    const margin = f.minor ? 6.0 : 0.12 * Math.max(lw, lh) + 8.0;
    const edge = f.minor ? 8.0 : 0.0;
    const qx0 = Math.max(lx - margin, slot.x + edge);
    const qy0 = Math.max(ly - margin, slot.y + edge);
    const qx1 = Math.min(lx + lw + margin, slot.x + slot.w - edge);
    const qy1 = Math.min(ly + lh + margin, slot.y + slot.h - edge);
    if (qx1 <= qx0 || qy1 <= qy0) continue;

    const safeRect = { x: qx0, y: qy0, w: qx1 - qx0, h: qy1 - qy0 };
    protectedZones.push({
      id: f.id || f.note || "face",
      kind: f.kind,
      minor: Boolean(f.minor),
      note: f.note || (f.kind === "pet" ? "宠物面部安全区" : "人脸安全区"),
      rawFaceRect: { x: lx, y: ly, w: lw, h: lh },
      safeRect,
      polygon: rectToPolygon(safeRect),
    });
  }

  return {
    crop,
    effectiveMask,
    effectiveZoom,
    rawCoverage,
    finalCoverage,
    upscalePct,
    protectedZones,
    changes,
  };
}

/* ==========================================================================
   R2 Pass: SAT Face/Pet Safe-Zone Collision & 8-Direction Binary Push-Off
   ========================================================================== */

export function solveR2CollisionAvoidance({
  textBox,
  protectedZones,
  canvasWidth = CANVAS_WIDTH,
  canvasHeight = CANVAS_HEIGHT,
  safeInset = DEFAULT_SAFE_INSET,
  enabled = true,
}) {
  const clampedInput = {
    x: clamp(textBox.x, safeInset, canvasWidth - safeInset - textBox.w),
    y: clamp(textBox.y, safeInset, canvasHeight - safeInset - textBox.h),
    w: textBox.w,
    h: textBox.h,
  };
  const basePoly = rectToPolygon(clampedInput);
  const collidedZones = (protectedZones || []).filter((z) => satOverlap(basePoly, z.polygon));

  if (collidedZones.length === 0 || !enabled) {
    return {
      collided: collidedZones.length > 0,
      avoided: false,
      collidedZoneIds: collidedZones.map((z) => z.id),
      collidedNotes: collidedZones.map((z) => z.note),
      rawBox: clampedInput,
      solvedBox: clampedInput,
      dx: 0,
      dy: 0,
      distance: 0,
      directionLabel: collidedZones.length > 0 ? "已关闭 R2（发生压脸冲突）" : "无碰撞",
      scaleFactor: 1.0,
      change: null,
    };
  }

  const maxShift = canvasWidth * 0.34;
  const overlapsAny = (dx, dy) => {
    const candidate = rectToPolygon({
      x: clampedInput.x + dx,
      y: clampedInput.y + dy,
      w: clampedInput.w,
      h: clampedInput.h,
    });
    const inSafe = candidate.every(
      (pt) =>
        pt.x >= safeInset &&
        pt.x <= canvasWidth - safeInset &&
        pt.y >= safeInset &&
        pt.y <= canvasHeight - safeInset,
    );
    if (!inSafe) return true;
    return protectedZones.some((z) => satOverlap(candidate, z.polygon));
  };

  let bestShift = null;
  for (const dir of R2_DIRECTIONS) {
    let foundDist = null;
    for (let step = 8; step <= maxShift + 1; step += 8) {
      const dx = dir.x * step;
      const dy = dir.y * step;
      if (!overlapsAny(dx, dy)) {
        // 6-step binary search refinement between [step - 8, step]
        let lo = Math.max(0, step - 8);
        let hi = step;
        for (let i = 0; i < 6; i += 1) {
          const mid = (lo + hi) * 0.5;
          if (!overlapsAny(dir.x * mid, dir.y * mid)) {
            hi = mid;
          } else {
            lo = mid;
          }
        }
        foundDist = hi;
        break;
      }
    }

    if (foundDist !== null && foundDist <= maxShift) {
      let rx = Math.round(dir.x * foundDist);
      let ry = Math.round(dir.y * foundDist);
      // Guarantee integer rounding never steps 0.5px back inside the SAT boundary
      for (let pad = 1; pad <= 3 && overlapsAny(rx, ry); pad += 1) {
        rx = Math.round(dir.x * (foundDist + pad));
        ry = Math.round(dir.y * (foundDist + pad));
      }
      if (!overlapsAny(rx, ry) && (!bestShift || foundDist < bestShift.dist - 0.5)) {
        bestShift = {
          dist: foundDist,
          dx: rx,
          dy: ry,
          label: dir.label,
        };
      }
    }
  }

  if (bestShift) {
    const solvedBox = {
      x: clampedInput.x + bestShift.dx,
      y: clampedInput.y + bestShift.dy,
      w: clampedInput.w,
      h: clampedInput.h,
    };
    return {
      collided: true,
      avoided: true,
      collidedZoneIds: collidedZones.map((z) => z.id),
      collidedNotes: collidedZones.map((z) => z.note),
      rawBox: clampedInput,
      solvedBox,
      dx: bestShift.dx,
      dy: bestShift.dy,
      distance: Math.round(Math.hypot(bestShift.dx, bestShift.dy)),
      directionLabel: bestShift.label,
      scaleFactor: 1.0,
      change: {
        rule: "R2",
        action: "translate",
        dx: bestShift.dx,
        dy: bestShift.dy,
        detail: `${bestShift.label} Δ(${bestShift.dx >= 0 ? "+" : ""}${bestShift.dx}, ${bestShift.dy >= 0 ? "+" : ""}${bestShift.dy}) px 避开${collidedZones[0].note}`,
      },
    };
  }

  // Fallback Step 2: scale down about center down to 0.60
  for (let factor = 0.95; factor >= 0.599; factor -= 0.05) {
    const nw = clampedInput.w * factor;
    const nh = clampedInput.h * factor;
    const candidateRect = {
      x: clampedInput.x + (clampedInput.w - nw) * 0.5,
      y: clampedInput.y + (clampedInput.h - nh) * 0.5,
      w: nw,
      h: nh,
    };
    const poly = rectToPolygon(candidateRect);
    if (!protectedZones.some((z) => satOverlap(poly, z.polygon))) {
      return {
        collided: true,
        avoided: true,
        collidedZoneIds: collidedZones.map((z) => z.id),
        collidedNotes: collidedZones.map((z) => z.note),
        rawBox: clampedInput,
        solvedBox: candidateRect,
        dx: Math.round(candidateRect.x - clampedInput.x),
        dy: Math.round(candidateRect.y - clampedInput.y),
        distance: 0,
        directionLabel: `缩字退避 ×${factor.toFixed(2)}`,
        scaleFactor: Number(factor.toFixed(2)),
        change: {
          rule: "R2",
          action: "scale",
          detail: `平移空间受限，自动缩放至 ${(factor * 100).toFixed(0)}% 避开面部安全区`,
        },
      };
    }
  }

  return {
    collided: true,
    avoided: false,
    collidedZoneIds: collidedZones.map((z) => z.id),
    collidedNotes: collidedZones.map((z) => z.note),
    rawBox: clampedInput,
    solvedBox: clampedInput,
    dx: 0,
    dy: 0,
    distance: 0,
    directionLabel: "建议模型重绘（redrawRecommended）",
    scaleFactor: 1.0,
    change: null,
  };
}

/* ==========================================================================
   R4 Pass: 16×16 Luminance Mean/StdDev + OKLCH Shift / Paper Badge Fallback
   ========================================================================== */

/**
 * Computes deterministic 16×16 luminance statistics from RGBA pixel buffer (length = 16 * 16 * 4)
 * or from an already-computed 256-float luminance array.
 */
export function compute16x16LuminanceStats(rgbaOrLums) {
  const lums = [];
  const hexCells = [];

  if (rgbaOrLums && rgbaOrLums.length === 16 * 16 * 4) {
    for (let i = 0; i < rgbaOrLums.length; i += 4) {
      const rgb = {
        r: rgbaOrLums[i] / 255,
        g: rgbaOrLums[i + 1] / 255,
        b: rgbaOrLums[i + 2] / 255,
      };
      lums.push(relativeLuminance(rgb));
      hexCells.push(rgbToHex(rgb));
    }
  } else if (Array.isArray(rgbaOrLums) && rgbaOrLums.length > 0) {
    for (const v of rgbaOrLums) {
      const cl = clamp(Number(v) || 0, 0, 1);
      lums.push(cl);
      const ch = unlinearizeChannel(cl);
      hexCells.push(rgbToHex({ r: ch, g: ch, b: ch }));
    }
  } else {
    for (let i = 0; i < 256; i += 1) {
      lums.push(0.28);
      hexCells.push("#909090");
    }
  }

  const mean = lums.reduce((acc, v) => acc + v, 0) / Math.max(1, lums.length);
  const variance =
    lums.reduce((acc, v) => acc + (v - mean) * (v - mean), 0) / Math.max(1, lums.length);
  const stdDev = Math.sqrt(variance);

  return {
    mean,
    stdDev,
    lums,
    hexCells,
  };
}

export function solveR4ContrastFloor({
  fgHex,
  paperHex = "#F6F0E2",
  luminanceStats,
  isLargeHeadline = true,
  enabled = true,
}) {
  const targetRatio = isLargeHeadline ? 3.5 : 4.5;
  const fgRgb = parseHexColor(fgHex);
  const fgLum = relativeLuminance(fgRgb);
  const fgOklch = rgbToOklch(fgRgb);

  const meanLum = luminanceStats?.mean ?? 0.35;
  const stdLum = luminanceStats?.stdDev ?? 0.12;

  // Match ArtboardConstraintSolver.swift worst-case weighted background luminance:
  // extreme = fgLum < meanLum ? min(1, meanLum + stdLum * 0.6) : max(0, meanLum - stdLum * 0.6)
  const extremeHi = Math.min(1, meanLum + stdLum * 0.85);
  const extremeLo = Math.max(0, meanLum - stdLum * 0.85);
  const worstAgainstOriginal =
    fgLum < meanLum
      ? meanLum + (extremeHi - meanLum) * 0.65
      : meanLum + (extremeLo - meanLum) * 0.65;

  const rawContrast = contrastRatio(fgLum, worstAgainstOriginal);

  if (!enabled || rawContrast >= targetRatio) {
    return {
      action: !enabled && rawContrast < targetRatio ? "disabledViolation" : "pass",
      targetRatio,
      rawContrast,
      finalContrast: rawContrast,
      fgHexOriginal: rgbToHex(fgRgb),
      fgHexSolved: rgbToHex(fgRgb),
      badgeFill: null,
      hueDeg: fgOklch.hueDeg,
      deltaL: 0,
      meanLum,
      stdLum,
      detail: !enabled && rawContrast < targetRatio
        ? `R4 已关闭：当前对比度仅 ${rawContrast.toFixed(2)}:1（低于 ${targetRatio.toFixed(1)}:1），字色与背景粘连`
        : `原始对比度 ${rawContrast.toFixed(2)}:1 >= ${targetRatio.toFixed(1)}:1，无需修正`,
    };
  }

  // If background variance is very busy (high stdDev spanning midtones), verify any pure lightness fix
  // holds against BOTH dark and bright local texels [extremeLo, extremeHi]; otherwise inject paper badge!
  const oklchFix = adjustColorOklchForContrast(fgHex, worstAgainstOriginal, targetRatio + 0.35);
  if (oklchFix) {
    const fixedRgb = parseHexColor(oklchFix.hex);
    const fixedLum = relativeLuminance(fixedRgb);
    const dualSideWorst = Math.min(
      contrastRatio(fixedLum, extremeLo),
      contrastRatio(fixedLum, extremeHi),
    );

    if (stdLum < 0.22 && dualSideWorst >= targetRatio - 0.15) {
      return {
        action: "lightness",
        targetRatio,
        rawContrast,
        finalContrast: dualSideWorst,
        fgHexOriginal: rgbToHex(fgRgb),
        fgHexSolved: oklchFix.hex,
        badgeFill: null,
        hueDeg: oklchFix.hueDeg,
        deltaL: oklchFix.deltaL,
        meanLum,
        stdLum,
        detail: `OKLCH 等色相 (${Math.round(oklchFix.hueDeg)}°) 明度偏移 ΔL=${oklchFix.deltaL >= 0 ? "+" : ""}${oklchFix.deltaL.toFixed(2)}，对比度 ${rawContrast.toFixed(2)}:1 → ${dualSideWorst.toFixed(2)}:1`,
      };
    }
  }

  // Background texture crosses bright & dark extremes -> auto inject translucent warm-paper badge plate
  const paperRgb = parseHexColor(paperHex);
  const paperLum = relativeLuminance(paperRgb);
  let badgeTextHex = rgbToHex(fgRgb);
  let finalBadgeContrast = contrastRatio(fgLum, paperLum);

  if (finalBadgeContrast < 4.5) {
    const darkOnPaper = adjustColorOklchForContrast(fgHex, paperLum, 4.8);
    if (darkOnPaper) {
      badgeTextHex = darkOnPaper.hex;
      finalBadgeContrast = darkOnPaper.contrast;
    } else {
      badgeTextHex = "#231E18";
      finalBadgeContrast = contrastRatio(relativeLuminance(parseHexColor(badgeTextHex)), paperLum);
    }
  }

  return {
    action: "autoBadge",
    targetRatio,
    rawContrast,
    finalContrast: finalBadgeContrast,
    fgHexOriginal: rgbToHex(fgRgb),
    fgHexSolved: badgeTextHex,
    badgeFill: `${rgbToHex(paperRgb)}DD`,
    hueDeg: fgOklch.hueDeg,
    deltaL: rgbToOklch(parseHexColor(badgeTextHex)).L - fgOklch.L,
    meanLum,
    stdLum,
    detail: `底图高频明暗交错 (σ=${stdLum.toFixed(2)})，自动补 87% 半透纸感底托 + 等色相提对比 (${rawContrast.toFixed(2)}:1 → ${finalBadgeContrast.toFixed(2)}:1)`,
  };
}

/**
 * Full single-frame interactive R1 -> R2 -> R4 pipeline for the Web Live X-Ray stage.
 */
export function runInteractivePhysicsPass({
  scene,
  pointerTextBox,
  inkHex,
  requestedMask = "rect",
  requestedZoom = 1.0,
  enableR1 = true,
  enableR2 = true,
  enableR4 = true,
  sample16x16AtCanvasRect,
}) {
  const t0 = typeof performance !== "undefined" ? performance.now() : Date.now();

  const r1 = solveR1PhotoSafety({
    slot: { x: 0, y: 0, w: CANVAS_WIDTH, h: CANVAS_HEIGHT },
    assetMeta: scene,
    requestedMask,
    requestedZoom,
    enabled: enableR1,
  });

  const r2 = solveR2CollisionAvoidance({
    textBox: pointerTextBox,
    protectedZones: r1.protectedZones,
    canvasWidth: CANVAS_WIDTH,
    canvasHeight: CANVAS_HEIGHT,
    safeInset: DEFAULT_SAFE_INSET,
    enabled: enableR2,
  });

  const lumStats =
    typeof sample16x16AtCanvasRect === "function"
      ? sample16x16AtCanvasRect(r2.solvedBox, r1.crop)
      : compute16x16LuminanceStats(null);

  const r4 = solveR4ContrastFloor({
    fgHex: inkHex,
    paperHex: scene.paperHex,
    luminanceStats: lumStats,
    isLargeHeadline: true,
    enabled: enableR4,
  });

  const elapsedMs = Math.max(
    0.05,
    (typeof performance !== "undefined" ? performance.now() : Date.now()) - t0,
  );

  return {
    r1,
    r2,
    r4,
    luminanceStats: lumStats,
    elapsedMs,
  };
}
