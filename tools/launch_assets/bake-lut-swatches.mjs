#!/usr/bin/env node
/**
 * Applies FolioZero's real 33^3 Display-P3 `.cube` 3D LUT files from
 * `apps/ios/FolioZeroKit/Sources/FolioZeroKit/Resources/LUTs/`
 * to a clean-room sample photo using exact trilinear interpolation.
 *
 * Zero external npm dependencies. Uses macOS `sips` (or pre-converted PNG) for JPEG decode.
 */

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import os from "node:os";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "../..");
const lutsDir = path.join(repoRoot, "apps/ios/FolioZeroKit/Sources/FolioZeroKit/Resources/LUTs");
const sampleJpg = path.join(repoRoot, "assets/samples/kyoto-alley-hero.jpg");
const outDir = path.join(__dirname, "sources/luts");

const FLAGSHIP_LUTS = [
  { id: "fz01", code: "FZ-01", zh: "清负", en: "Clean Neg", file: "fuji_classic_neg.cube", intensity: 0.90 },
  { id: "fz02", code: "FZ-02", zh: "暖肤", en: "Warm Skin", file: "kodak_portra_400.cube", intensity: 0.90 },
  { id: "fz03", code: "FZ-03", zh: "银盐", en: "Silver Halide", file: "cinema_2383_teal_amber.cube", intensity: 0.92 },
  { id: "fz04", code: "FZ-04", zh: "雾白", en: "Airy Mist", file: "kinfolk_airy_mist.cube", intensity: 0.88 },
  { id: "fzbw", code: "FZ-BW", zh: "黑白", en: "Darkroom Mono", file: "ilford_hp5_darkroom.cube", intensity: 0.95 },
  { id: "fz06", code: "FZ-06", zh: "日光", en: "Daylight", file: "daylight_porcelain.cube", intensity: 0.88 },
];

function parseCubeLUT(cubePath) {
  const lines = fs.readFileSync(cubePath, "utf8").split(/\r?\n/);
  let size = 33;
  const values = [];
  for (const raw of lines) {
    const line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    if (line.startsWith("LUT_3D_SIZE")) {
      size = Number(line.split(/\s+/)[1]);
      continue;
    }
    if (/^[A-Z_]/.test(line)) continue;
    const parts = line.split(/\s+/);
    if (parts.length >= 3) {
      values.push(Number(parts[0]), Number(parts[1]), Number(parts[2]));
    }
  }
  if (values.length !== size * size * size * 3) {
    throw new Error(`Unexpected LUT table size in ${path.basename(cubePath)}: got ${values.length / 3}, expected ${size ** 3}`);
  }
  return { size, data: Float32Array.from(values) };
}

function sampleLUT(lut, r, g, b) {
  const s = lut.size;
  const maxIdx = s - 1;
  const rf = Math.max(0, Math.min(1, r)) * maxIdx;
  const gf = Math.max(0, Math.min(1, g)) * maxIdx;
  const bf = Math.max(0, Math.min(1, b)) * maxIdx;

  const r0 = Math.floor(rf), r1 = Math.min(maxIdx, r0 + 1), dr = rf - r0;
  const g0 = Math.floor(gf), g1 = Math.min(maxIdx, g0 + 1), dg = gf - g0;
  const b0 = Math.floor(bf), b1 = Math.min(maxIdx, b0 + 1), db = bf - b0;

  // Standard .cube order: R varies fastest, then G, then B
  const idx = (ri, gi, bi) => ((bi * s + gi) * s + ri) * 3;
  const d = lut.data;
  const out = [0, 0, 0];

  const i000 = idx(r0, g0, b0), i100 = idx(r1, g0, b0);
  const i010 = idx(r0, g1, b0), i110 = idx(r1, g1, b0);
  const i001 = idx(r0, g0, b1), i101 = idx(r1, g0, b1);
  const i011 = idx(r0, g1, b1), i111 = idx(r1, g1, b1);

  for (let c = 0; c < 3; c++) {
    const c00 = d[i000 + c] * (1 - dr) + d[i100 + c] * dr;
    const c10 = d[i010 + c] * (1 - dr) + d[i110 + c] * dr;
    const c01 = d[i001 + c] * (1 - dr) + d[i101 + c] * dr;
    const c11 = d[i011 + c] * (1 - dr) + d[i111 + c] * dr;
    const c0 = c00 * (1 - dg) + c10 * dg;
    const c1 = c01 * (1 - dg) + c11 * dg;
    out[c] = c0 * (1 - db) + c1 * db;
  }
  return out;
}

function readPNG(filePath) {
  const buf = fs.readFileSync(filePath);
  let offset = 8, width = 0, height = 0, colorType = 0;
  const idat = [];
  while (offset < buf.length) {
    const len = buf.readUInt32BE(offset);
    const type = buf.toString("ascii", offset + 4, offset + 8);
    const data = buf.subarray(offset + 8, offset + 8 + len);
    if (type === "IHDR") {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      colorType = data[9];
    } else if (type === "IDAT") {
      idat.push(data);
    }
    offset += 12 + len;
  }
  const bpp = colorType === 6 ? 4 : 3;
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const stride = width * bpp;
  const pixels = Buffer.alloc(height * stride);
  const paeth = (a, b, c) => {
    const p = a + b - c;
    const pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
    return (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c);
  };
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    const rs = y * (stride + 1) + 1;
    const os = y * stride;
    for (let x = 0; x < stride; x++) {
      const val = raw[rs + x];
      const a = x >= bpp ? pixels[os + x - bpp] : 0;
      const b = y > 0 ? pixels[os - stride + x] : 0;
      const c = (x >= bpp && y > 0) ? pixels[os - stride + x - bpp] : 0;
      let out = val;
      if (filter === 1) out = (val + a) & 255;
      else if (filter === 2) out = (val + b) & 255;
      else if (filter === 3) out = (val + ((a + b) >> 1)) & 255;
      else if (filter === 4) out = (val + paeth(a, b, c)) & 255;
      pixels[os + x] = out;
    }
  }
  return { width, height, bpp, pixels };
}

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c ^= buf[i];
    for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1));
  }
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const t = Buffer.from(type, "ascii");
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([t, data])), 0);
  return Buffer.concat([len, t, data, crc]);
}

function writePNG(outPath, w, h, rgb) {
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8;
  ihdr[9] = 2;
  const raw = Buffer.alloc(h * (w * 3 + 1));
  for (let y = 0; y < h; y++) {
    raw[y * (w * 3 + 1)] = 0;
    rgb.copy(raw, y * (w * 3 + 1) + 1, y * w * 3, (y + 1) * w * 3);
  }
  const idat = zlib.deflateSync(raw, { level: 9 });
  fs.writeFileSync(outPath, Buffer.concat([sig, pngChunk("IHDR", ihdr), pngChunk("IDAT", idat), pngChunk("IEND", Buffer.alloc(0))]));
}

function main() {
  fs.mkdirSync(outDir, { recursive: true });
  const tmpPng = path.join(os.tmpdir(), `foliozero-lut-base-${process.pid}.png`);
  try {
    execFileSync("sips", ["-s", "format", "png", "-Z", "640", sampleJpg, "--out", tmpPng], { stdio: "ignore" });
    const src = readPNG(tmpPng);

    // Center-crop to clean 4:3 portrait swatch for film contact strip
    const targetW = Math.min(src.width, Math.round(src.height * 0.78));
    const targetH = src.height;
    const xOffset = Math.floor((src.width - targetW) / 2);

    for (const stock of FLAGSHIP_LUTS) {
      const lut = parseCubeLUT(path.join(lutsDir, stock.file));
      const out = Buffer.alloc(targetW * targetH * 3);
      for (let y = 0; y < targetH; y++) {
        for (let x = 0; x < targetW; x++) {
          const si = (y * src.width + (x + xOffset)) * src.bpp;
          const r = src.pixels[si] / 255;
          const g = src.pixels[si + 1] / 255;
          const b = src.pixels[si + 2] / 255;
          const [lr, lg, lb] = sampleLUT(lut, r, g, b);
          const t = stock.intensity;
          const fr = Math.max(0, Math.min(1, r * (1 - t) + lr * t));
          const fg = Math.max(0, Math.min(1, g * (1 - t) + lg * t));
          const fb = Math.max(0, Math.min(1, b * (1 - t) + lb * t));
          const di = (y * targetW + x) * 3;
          out[di] = Math.round(fr * 255);
          out[di + 1] = Math.round(fg * 255);
          out[di + 2] = Math.round(fb * 255);
        }
      }
      const dest = path.join(outDir, `lut-${stock.id}.png`);
      writePNG(dest, targetW, targetH, out);
      console.log(`[OK] Baked real 33^3 LUT swatch: ${path.relative(repoRoot, dest)} (${targetW}x${targetH})`);
    }
  } finally {
    if (fs.existsSync(tmpPng)) fs.unlinkSync(tmpPng);
  }
}

main();
