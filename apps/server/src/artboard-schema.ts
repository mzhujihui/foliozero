import { z } from "zod";
import {
  isValidArtboardColorLiteral,
  validateArtboardDeck,
  validateArtboardDocument,
} from "../../../scripts/checks/validate-spec.mjs";
import {
  ARTBOARD_BIND_KEYS,
  ARTBOARD_DECK_SCHEMA_ID,
  ARTBOARD_FONT_FAMILIES,
  ARTBOARD_MASK_SHAPES,
  ARTBOARD_SCHEMA_ID,
} from "./catalog.js";
import {
  containsForbiddenBinaryOrGps,
  type ManualGrade,
  type PrivacyPayload,
  type SemanticFrame,
} from "./privacy-firewall.js";
import type { JsonPatchOp, LockedAssetRecord } from "./protocol.js";

export const ARTBOARD_TEXTURE_KINDS = [
  "paperFiber",
  "newsprint",
  "filmGrain",
  "halftone",
  "linen",
] as const;

export const ARTBOARD_FONT_WEIGHT_MATRIX: Record<string, readonly string[]> = {
  PingFangSC: ["ultralight", "thin", "light", "regular", "medium", "semibold"],
  SongtiSC: ["light", "regular", "bold", "black"],
  KaitiSC: ["regular", "bold", "black"],
  SmileySans: ["regular", "bold"],
  InstrumentSerif: ["regular"],
  JetBrainsMono: ["regular", "medium", "bold"],
  HelveticaNeue: ["ultralight", "thin", "light", "regular", "medium", "bold"],
  AvenirNext: ["regular", "medium", "semibold", "bold", "heavy"],
  AvenirNextCondensed: ["regular", "medium", "semibold", "bold", "heavy"],
  Georgia: ["regular", "bold"],
  Didot: ["regular", "bold"],
  Baskerville: ["regular", "semibold", "bold"],
  Futura: ["medium", "bold"],
  AmericanTypewriter: ["light", "regular", "semibold", "bold"],
  Copperplate: ["light", "regular", "bold"],
  Menlo: ["regular", "bold"],
  CourierNew: ["regular", "bold"],
  SnellRoundhand: ["regular", "bold", "black"],
  Noteworthy: ["light", "bold"],
  MarkerFelt: ["thin", "bold"],
  ChalkboardSE: ["light", "regular", "bold"],
};

// MARK: - Stream-Tolerant Acyclic Zod Schemas for Direct LLM Free-Form Generation
// Note: Upstream Zod schemas accept minor LLM formatting aliases (e.g. "PingFang SC", numeric weights,
// shorthand "#fff", "rounded" mask, or slightly out-of-range numbers) so `streamObject` never aborts
// mid-stream, while `normalizeAndVerifyFreeformArtboard` deterministically heals them and validates
// the final output against strict `spec/artboard.v1.schema.json` + PrivacyFirewall invariants.

const FlexibleWeightSchema = z.union([z.string().min(1).max(32), z.number().min(100).max(950)]);

const ShadowSchema = z.object({
  dx: z.number().optional(),
  dy: z.number().optional(),
  blur: z.number().optional(),
  color: z.string().min(1).max(80).optional(),
  opacity: z.number().optional(),
});

const NodeTextureSchema = z.object({
  kind: z.string().min(1).max(40),
  intensity: z.number().optional(),
  scale: z.number().optional(),
  color: z.string().min(1).max(80).optional(),
  seed: z.number().optional(),
});

const RectNodeSchema = z.object({
  type: z.literal("rect"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  x: z.number(),
  y: z.number(),
  w: z.number(),
  h: z.number(),
  r: z.number().optional(),
  fill: z.string().max(80).optional(),
  stroke: z.string().max(80).optional(),
  strokeWidth: z.number().optional(),
  dash: z.array(z.number()).max(12).optional(),
  shadow: ShadowSchema.optional(),
  texture: NodeTextureSchema.optional(),
});

const EllipseNodeSchema = z.object({
  type: z.literal("ellipse"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  cx: z.number(),
  cy: z.number(),
  rx: z.number(),
  ry: z.number(),
  fill: z.string().max(80).optional(),
  stroke: z.string().max(80).optional(),
  strokeWidth: z.number().optional(),
  dash: z.array(z.number()).max(12).optional(),
  shadow: ShadowSchema.optional(),
});

const LineNodeSchema = z.object({
  type: z.literal("line"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  x1: z.number(),
  y1: z.number(),
  x2: z.number(),
  y2: z.number(),
  stroke: z.string().min(1).max(80),
  strokeWidth: z.number().optional(),
  dash: z.array(z.number()).max(12).optional(),
  cap: z.string().max(24).optional(),
});

const PathNodeSchema = z.object({
  type: z.literal("path"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  d: z.string().min(3).max(8000),
  fill: z.string().max(80).optional(),
  stroke: z.string().max(80).optional(),
  strokeWidth: z.number().optional(),
  dash: z.array(z.number()).max(12).optional(),
  shadow: ShadowSchema.optional(),
  fillRule: z.string().max(24).optional(),
  cap: z.string().max(24).optional(),
  join: z.string().max(24).optional(),
  texture: NodeTextureSchema.optional(),
});

const TextBadgeSchema = z.object({
  fill: z.string().min(1).max(80),
  stroke: z.string().max(80).optional(),
  strokeWidth: z.number().optional(),
  padX: z.number().optional(),
  padY: z.number().optional(),
  radius: z.number().optional(),
});

const TextNodeSchema = z.object({
  type: z.literal("text"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  x: z.number(),
  y: z.number(),
  w: z.number(),
  h: z.number(),
  text: z.string().min(1).max(400),
  style: z.string().max(64).optional(),
  fill: z.string().max(80).optional(),
  size: z.number().optional(),
  weight: FlexibleWeightSchema.optional(),
  letterSpacing: z.number().optional(),
  lineHeight: z.number().optional(),
  align: z.string().max(24).optional(),
  vAlign: z.string().max(24).optional(),
  writingMode: z.string().max(32).optional(),
  maxLines: z.number().optional(),
  minScale: z.number().optional(),
  stroke: z
    .object({
      color: z.string().min(1).max(80),
      width: z.number(),
    })
    .optional(),
  badge: TextBadgeSchema.optional(),
  shadow: ShadowSchema.optional(),
  bind: z
    .object({
      key: z.string().min(1).max(48),
      format: z.string().max(48).optional(),
    })
    .optional(),
});

const PhotoMaskSchema = z.object({
  shape: z.string().min(1).max(40),
  radius: z.number().optional(),
  notch: z.number().optional(),
  step: z.number().optional(),
  border: z.number().optional(),
  bottom: z.number().optional(),
  frameFill: z.string().max(80).optional(),
  amplitude: z.number().optional(),
  seed: z.number().optional(),
  edges: z.array(z.string().max(16)).max(4).optional(),
});

const PhotoGradeSchema = z.object({
  exposure: z.number().optional(),
  temperature: z.number().optional(),
  tint: z.number().optional(),
  saturation: z.number().optional(),
  contrast: z.number().optional(),
  fade: z.number().optional(),
  lut: z.string().max(32).optional(),
  lutIntensity: z.number().optional(),
  agxRollOff: z.number().optional(),
});

const PhotoNodeSchema = z.object({
  type: z.literal("photo"),
  id: z.string().max(120).optional(),
  role: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  x: z.number(),
  y: z.number(),
  w: z.number(),
  h: z.number(),
  asset: z.string().min(1).max(160),
  mask: PhotoMaskSchema.optional(),
  cropIntent: z.string().max(40).optional(),
  focus: z
    .object({
      x: z.number(),
      y: z.number(),
    })
    .optional(),
  zoom: z.number().optional(),
  grade: PhotoGradeSchema.optional(),
  matte: z.string().max(24).optional(),
  stroke: z.string().max(80).optional(),
  strokeWidth: z.number().optional(),
  shadow: ShadowSchema.optional(),
});

const UseNodeSchema = z.object({
  type: z.literal("use"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  symbol: z.string().min(1).max(64),
  x: z.number(),
  y: z.number(),
  scale: z.number().optional(),
  color: z.string().max(80).optional(),
});

// Acyclic 2-tier node union so every OpenAI-compatible / Anthropic / Gemini structured-output endpoint accepts the JSON Schema without $ref cycles!
const SymbolLeafNodeSchema = z.discriminatedUnion("type", [
  RectNodeSchema,
  EllipseNodeSchema,
  LineNodeSchema,
  PathNodeSchema,
  TextNodeSchema,
  UseNodeSchema,
]);

const SymbolNodeSchema = z.union([
  SymbolLeafNodeSchema,
  z.object({
    type: z.literal("group"),
    id: z.string().max(120).optional(),
    opacity: z.number().optional(),
    blend: z.string().max(32).optional(),
    rotate: z.number().optional(),
    pin: z.string().max(24).optional(),
    role: z.string().max(32).optional(),
    x: z.number().optional(),
    y: z.number().optional(),
    scale: z.number().optional(),
    shadow: ShadowSchema.optional(),
    clip: z.string().min(3).max(4000).optional(),
    children: z.array(SymbolLeafNodeSchema).min(1).max(60),
  }),
]);

const CanvasLeafNodeSchema = z.discriminatedUnion("type", [
  RectNodeSchema,
  EllipseNodeSchema,
  LineNodeSchema,
  PathNodeSchema,
  TextNodeSchema,
  PhotoNodeSchema,
  UseNodeSchema,
]);

const GroupNodeSchema = z.object({
  type: z.literal("group"),
  id: z.string().max(120).optional(),
  opacity: z.number().optional(),
  blend: z.string().max(32).optional(),
  rotate: z.number().optional(),
  pin: z.string().max(24).optional(),
  role: z.string().max(32).optional(),
  x: z.number().optional(),
  y: z.number().optional(),
  scale: z.number().optional(),
  shadow: ShadowSchema.optional(),
  clip: z.string().min(3).max(4000).optional(),
  children: z.array(CanvasLeafNodeSchema).min(1).max(80),
});

export const FreeformArtboardNodeSchema = z.union([CanvasLeafNodeSchema, GroupNodeSchema]);

const FontStyleSchema = z.object({
  family: z.string().min(1).max(64),
  weight: FlexibleWeightSchema.optional(),
  italic: z.boolean().optional(),
  size: z.number(),
  letterSpacing: z.number().optional(),
  lineHeight: z.number().optional(),
  fill: z.string().max(80).optional(),
});

const GradientSchema = z.object({
  type: z.literal("linearGradient"),
  x1: z.number(),
  y1: z.number(),
  x2: z.number(),
  y2: z.number(),
  stops: z
    .array(
      z.object({
        offset: z.number(),
        color: z.string().min(1).max(80),
        opacity: z.number().optional(),
      }),
    )
    .min(2)
    .max(10),
});

const CanvasTextureSchema = z.object({
  kind: z.string().min(1).max(40),
  intensity: z.number().optional(),
  scale: z.number().optional(),
  color: z.string().max(80).optional(),
  seed: z.number().optional(),
  layer: z.string().max(16).optional(),
});

/**
 * Full free-form `foliozero.artboard/1.0` document authored directly by the LLM —
 * ZERO preset scene enums; 100% open spatial composition, custom palettes, typography & vector craft.
 */
export const FreeformArtboardDocumentSchema = z.object({
  schema: z.string().max(64).optional(),
  id: z.string().max(120).optional(),
  direction: z
    .object({
      title: z.string().max(120).optional(),
      concept: z.string().max(260).optional(),
      voice: z.string().max(120).optional(),
      why: z.string().max(320).optional(),
      axes: z
        .object({
          layout: z.string().max(120).optional(),
          palette: z.string().max(120).optional(),
          type: z.string().max(120).optional(),
          material: z.string().max(120).optional(),
          density: z.string().max(32).optional(),
          voice: z.string().max(120).optional(),
        })
        .optional(),
    })
    .optional(),
  canvas: z
    .object({
      width: z.number().optional(),
      height: z.number().optional(),
      publishMode: z.string().max(32).optional(),
      background: z.string().max(80).optional(),
      safeInset: z.number().optional(),
    })
    .optional(),
  designSystem: z
    .object({
      palette: z.record(z.string(), z.string().max(80)).optional(),
      gradients: z.record(z.string(), GradientSchema).optional(),
      fonts: z.record(z.string(), FontStyleSchema).optional(),
      symbols: z.record(z.string(), SymbolNodeSchema).optional(),
      textures: z.array(CanvasTextureSchema).max(6).optional(),
    })
    .optional(),
  nodes: z.array(FreeformArtboardNodeSchema).min(1).max(260),
  post: z
    .object({
      caption: z.string().min(1).max(320),
      hashtags: z.array(z.string().min(1).max(40)).max(10).optional(),
    })
    .optional(),
});

export const FreeformArtboardStreamSchema = z.object({
  reasoningChunks: z.array(z.string().min(1).max(260)).min(1).max(4),
  assistantChunks: z.array(z.string().min(1).max(240)).min(1).max(4),
  document: FreeformArtboardDocumentSchema,
});

export const FreeformArtboardRelayoutStreamSchema = z.object({
  reasoningSummary: z.string().min(1).max(260),
  assistantSummary: z.string().min(1).max(240),
  document: FreeformArtboardDocumentSchema,
});

export type FreeformArtboardDocument = z.infer<typeof FreeformArtboardDocumentSchema>;

// MARK: - Unrestricted Multi-Page `foliozero.artboard-deck/1.0` Schemas (Tab 2 小红书 3:4 多页刊自由分镜)

export const FreeformArtboardDeckPostSchema = z.object({
  title: z.string().max(80).optional(),
  caption: z.string().min(1).max(360),
  hashtags: z.array(z.string().min(1).max(40)).max(10).optional(),
});

export const FreeformArtboardDeckDocumentSchema = z.object({
  schema: z.string().max(64).optional(),
  id: z.string().max(120).optional(),
  title: z.string().max(120).optional(),
  concept: z.string().max(260).optional(),
  pages: z.array(FreeformArtboardDocumentSchema).min(1).max(16),
  post: FreeformArtboardDeckPostSchema.optional(),
});

export const FreeformArtboardDeckStreamSchema = z.object({
  reasoningChunks: z.array(z.string().min(1).max(260)).min(1).max(4),
  assistantChunks: z.array(z.string().min(1).max(240)).min(1).max(4),
  deck: FreeformArtboardDeckDocumentSchema,
});

export const FreeformArtboardDeckRelayoutStreamSchema = z.object({
  reasoningSummary: z.string().min(1).max(260),
  assistantSummary: z.string().min(1).max(240),
  deck: FreeformArtboardDeckDocumentSchema,
});

export type FreeformArtboardDeckDocument = z.infer<typeof FreeformArtboardDeckDocumentSchema>;

// MARK: - Deterministic Auto-Healing Normalizer Helpers (Colors, Fonts, Weights, Geometry & Aliases)

const WEIGHT_RANK: readonly string[] = [
  "ultralight",
  "thin",
  "light",
  "regular",
  "medium",
  "semibold",
  "bold",
  "heavy",
  "black",
];

const REGISTERED_FAMILIES_SET = new Set<string>(ARTBOARD_FONT_FAMILIES);
const REGISTERED_FAMILIES_LOWER = new Map<string, string>(
  ARTBOARD_FONT_FAMILIES.map((f) => [f.toLowerCase(), f]),
);

const ALLOWED_MASKS_SET = new Set<string>(ARTBOARD_MASK_SHAPES);
const ALLOWED_TEXTURES_SET = new Set<string>(ARTBOARD_TEXTURE_KINDS);
const ALLOWED_BINDS_SET = new Set<string>(ARTBOARD_BIND_KEYS);
const ALLOWED_BLENDS_SET = new Set(["normal", "multiply", "screen", "overlay", "softLight"]);
const ALLOWED_PINS_SET = new Set(["top", "center", "bottom", "scale"]);
const ALLOWED_ROLES_SET = new Set([
  "hero",
  "support",
  "detail",
  "headline",
  "title",
  "body",
  "caption",
  "label",
  "decor",
]);

const NAMED_COLOR_HEX: Record<string, string> = {
  white: "#FFFFFF",
  black: "#111111",
  ivory: "#FAF7F2",
  cream: "#F7F3EB",
  paper: "#FBF8F2",
  linen: "#F3EEE4",
  charcoal: "#1E1C1A",
  obsidian: "#121214",
  gray: "#8A857D",
  grey: "#8A857D",
  silver: "#C9C4BC",
  red: "#C63D2F",
  amber: "#D98A2B",
  gold: "#C89D54",
  navy: "#16263A",
};

const STRICT_ARTBOARD_TEXT_GPS_PATTERNS = [
  /(?<!\d)-?(?:[1-8]?\d(?:\.\d{3,})|90(?:\.0{3,}))\s*[,，/\s]\s*-?(?:1[0-7]\d(?:\.\d{3,})|[1-9]?\d(?:\.\d{3,})|180(?:\.0{3,}))(?!\d)/,
  /\d{1,3}°\s*\d{1,2}['′]/,
];

const STRICT_ARTBOARD_TEXT_PII_PATTERNS = [
  /(?<!\d)(?:\+?\d{1,3}[\s-]?)?1[3-9]\d[\s-]?\d{4}[\s-]?\d{4}(?!\d)/,
  /(?<!\d)(?:\+\d{1,3}[\s-]?)?\d{3}[\s-]\d{3,4}[\s-]\d{4}(?!\d)/,
  /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/,
  /(?<!\d)\d{17}[\dXx](?!\d)/,
  /https?:\/\/\S+/i,
  /\bwww\.[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/i,
];

function clampNum(val: unknown, min: number, max: number, fallback: number): number {
  const n = typeof val === "number" ? val : Number(val);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

function byteToHex(n: number): string {
  return Math.round(clampNum(n, 0, 255, 0))
    .toString(16)
    .padStart(2, "0")
    .toUpperCase();
}

/**
 * Converts common LLM color spellings (`#fff`, `#0008`, `rgb(...)`, `rgba(...)`,
 * out-of-range `color(display-p3 ...)`, or CSS named colors) into strict
 * `spec/artboard.v1.schema.json` literals (`#RRGGBB`, `#RRGGBBAA`, or `color(display-p3 r g b)`).
 */
export function healArtboardColorLiteral(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const s = raw.trim();
  if (!s) return null;

  const lower = s.toLowerCase();
  if (NAMED_COLOR_HEX[lower]) {
    return NAMED_COLOR_HEX[lower]!;
  }
  if (lower === "transparent") {
    return "#FFFFFF00";
  }

  // #RGB -> #RRGGBB
  if (/^#[0-9a-fA-F]{3}$/.test(s)) {
    const r = s[1]!;
    const g = s[2]!;
    const b = s[3]!;
    return `#${r}${r}${g}${g}${b}${b}`.toUpperCase();
  }
  // #RGBA -> #RRGGBBAA
  if (/^#[0-9a-fA-F]{4}$/.test(s)) {
    const r = s[1]!;
    const g = s[2]!;
    const b = s[3]!;
    const a = s[4]!;
    return `#${r}${r}${g}${g}${b}${b}${a}${a}`.toUpperCase();
  }
  // #RRGGBB or #RRGGBBAA
  if (/^#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?$/.test(s)) {
    return s.toUpperCase();
  }

  // rgb(...) / rgba(...) — supports comma and CSS Color 4 space/slash syntax
  const rgbMatch = s.match(/^rgba?\(\s*([^)]+)\s*\)$/i);
  if (rgbMatch) {
    const inner = rgbMatch[1]!.trim();
    let parts: string[] = [];
    let alphaRaw: string | undefined;
    if (inner.includes(",")) {
      const split = inner.split(",").map((p) => p.trim());
      if (split.length < 3 || split.length > 4) return null;
      parts = split.slice(0, 3);
      alphaRaw = split[3];
    } else {
      const slashSplit = inner.split("/").map((p) => p.trim());
      parts = slashSplit[0]!.split(/\s+/);
      if (parts.length !== 3) return null;
      alphaRaw = slashSplit[1];
    }
    const parseChannel = (tok: string): number | null => {
      if (tok.endsWith("%")) {
        const pct = Number(tok.slice(0, -1));
        if (!Number.isFinite(pct)) return null;
        return (clampNum(pct, 0, 100, 0) / 100) * 255;
      }
      const v = Number(tok);
      if (!Number.isFinite(v)) return null;
      return clampNum(v, 0, 255, 0);
    };
    const r = parseChannel(parts[0]!);
    const g = parseChannel(parts[1]!);
    const b = parseChannel(parts[2]!);
    if (r === null || g === null || b === null) return null;

    if (alphaRaw !== undefined) {
      let a = alphaRaw.endsWith("%")
        ? Number(alphaRaw.slice(0, -1)) / 100
        : Number(alphaRaw);
      if (!Number.isFinite(a)) return null;
      a = clampNum(a, 0, 1, 1);
      if (a < 0.999) {
        return `#${byteToHex(r)}${byteToHex(g)}${byteToHex(b)}${byteToHex(a * 255)}`;
      }
    }
    return `#${byteToHex(r)}${byteToHex(g)}${byteToHex(b)}`;
  }

  // color(display-p3 r g b [/ a])
  if (lower.startsWith("color(display-p3 ") && s.endsWith(")")) {
    const inner = s.slice("color(display-p3 ".length, -1);
    const slashParts = inner.split("/");
    if (slashParts.length <= 2) {
      const rgbTokens = slashParts[0]!.trim().split(/\s+/);
      if (rgbTokens.length === 3 && rgbTokens.every((t) => Number.isFinite(Number(t)))) {
        const [c0, c1, c2] = rgbTokens.map((t) =>
          Number(clampNum(Number(t), 0, 1, 0).toFixed(4)),
        );
        if (slashParts.length === 2) {
          const rawA = slashParts[1]!.trim();
          const aNum = rawA.endsWith("%")
            ? Number(rawA.slice(0, -1)) / 100
            : Number(rawA);
          if (Number.isFinite(aNum)) {
            const a = Number(clampNum(aNum, 0, 1, 1).toFixed(4));
            return `color(display-p3 ${c0} ${c1} ${c2} / ${a})`;
          }
        } else {
          return `color(display-p3 ${c0} ${c1} ${c2})`;
        }
      }
    }
  }

  if (isValidArtboardColorLiteral(s)) return s;
  return null;
}

/**
 * Maps common LLM font family spellings (e.g. "PingFang SC", "Noto Serif SC", "Times New Roman",
 * "SF Mono", "Serif", "Sans") to the 18 registered `ARTBOARD_FONT_FAMILIES`.
 */
export function healArtboardFontFamily(rawFamily: unknown): string {
  if (typeof rawFamily !== "string" || rawFamily.trim().length === 0) {
    return "PingFangSC";
  }
  const trimmed = rawFamily.trim();
  if (REGISTERED_FAMILIES_SET.has(trimmed)) return trimmed;

  const compact = trimmed.replace(/[\s_-]+/g, "").toLowerCase();
  for (const [lowerKey, canonical] of REGISTERED_FAMILIES_LOWER.entries()) {
    if (lowerKey.replace(/[\s_-]+/g, "") === compact) {
      return canonical;
    }
  }

  const lower = trimmed.toLowerCase();
  if (lower.includes("smiley") || lower.includes("得意") || lower.includes("deyi")) {
    return "SmileySans";
  }
  if (lower.includes("instrument")) {
    return "InstrumentSerif";
  }
  if (lower.includes("jetbrains") || lower.includes("jbmono") || lower.includes("jb mono")) {
    return "JetBrainsMono";
  }
  if (
    lower.includes("kaiti") ||
    lower.includes("stkaiti") ||
    lower.includes("fangsong") ||
    lower.includes("楷")
  ) {
    return "KaitiSC";
  }
  if (
    lower.includes("song") ||
    lower.includes("noto serif") ||
    lower.includes("source han serif") ||
    lower.includes("ming") ||
    lower.includes("simsun") ||
    lower.includes("宋") ||
    lower === "serif"
  ) {
    return "SongtiSC";
  }
  if (lower.includes("didot") || lower.includes("bodoni") || lower.includes("playfair")) {
    return "Didot";
  }
  if (lower.includes("baskerville")) {
    return "Baskerville";
  }
  if (
    lower.includes("georgia") ||
    lower.includes("times") ||
    lower.includes("garamond") ||
    lower.includes("cormorant")
  ) {
    return "Georgia";
  }
  if (
    lower.includes("condensed") ||
    lower.includes("oswald") ||
    lower.includes("bebas") ||
    lower.includes("din")
  ) {
    return "AvenirNextCondensed";
  }
  if (lower.includes("avenir")) {
    return "AvenirNext";
  }
  if (lower.includes("futura") || lower.includes("century gothic")) {
    return "Futura";
  }
  if (lower.includes("typewriter")) {
    return "AmericanTypewriter";
  }
  if (lower.includes("copperplate")) {
    return "Copperplate";
  }
  if (lower.includes("courier")) {
    return "CourierNew";
  }
  if (
    lower.includes("menlo") ||
    lower.includes("mono") ||
    lower.includes("consolas") ||
    lower.includes("fira") ||
    lower.includes("code")
  ) {
    return "Menlo";
  }
  if (lower.includes("snell") || lower.includes("script") || lower.includes("cursive")) {
    return "SnellRoundhand";
  }
  if (lower.includes("marker")) {
    return "MarkerFelt";
  }
  if (lower.includes("chalk")) {
    return "ChalkboardSE";
  }
  if (lower.includes("noteworthy") || lower.includes("hand")) {
    return "Noteworthy";
  }
  if (
    lower.includes("helvetica") ||
    lower.includes("arial") ||
    lower.includes("inter") ||
    lower.includes("sf pro")
  ) {
    return "HelveticaNeue";
  }
  return "PingFangSC";
}

function normalizeRequestedWeightToken(rawWeight: unknown): string {
  if (typeof rawWeight === "number" && Number.isFinite(rawWeight)) {
    if (rawWeight <= 150) return "ultralight";
    if (rawWeight <= 250) return "thin";
    if (rawWeight <= 350) return "light";
    if (rawWeight <= 450) return "regular";
    if (rawWeight <= 550) return "medium";
    if (rawWeight <= 650) return "semibold";
    if (rawWeight <= 750) return "bold";
    if (rawWeight <= 850) return "heavy";
    return "black";
  }
  if (typeof rawWeight !== "string" || rawWeight.trim().length === 0) {
    return "regular";
  }
  const w = rawWeight.trim().toLowerCase().replace(/[\s_-]+/g, "");
  if (/^\d{3}$/.test(w)) {
    return normalizeRequestedWeightToken(Number(w));
  }
  if (w === "ultralight" || w === "extralight" || w === "hairline") return "ultralight";
  if (w === "thin") return "thin";
  if (w === "light") return "light";
  if (w === "regular" || w === "normal" || w === "book" || w === "roman") return "regular";
  if (w === "medium") return "medium";
  if (w === "semibold" || w === "demibold" || w === "demi") return "semibold";
  if (w === "bold") return "bold";
  if (w === "heavy" || w === "extrabold" || w === "ultra") return "heavy";
  if (w === "black" || w === "extrablack") return "black";
  return "regular";
}

function resolveNearestValidWeight(family: string, requestedWeight?: unknown): string {
  const allowed =
    (ARTBOARD_FONT_WEIGHT_MATRIX as Record<string, readonly string[]>)[family] ?? ["regular"];
  const target = normalizeRequestedWeightToken(requestedWeight);
  if (allowed.includes(target)) return target;

  const targetIdx = Math.max(0, WEIGHT_RANK.indexOf(target));
  let best = allowed[0] ?? "regular";
  let bestDist = Infinity;
  for (const candidate of allowed) {
    const dist = Math.abs(WEIGHT_RANK.indexOf(candidate) - targetIdx);
    if (dist < bestDist) {
      bestDist = dist;
      best = candidate;
    }
  }
  return best;
}

function healMaskShape(rawShape: unknown): string {
  if (typeof rawShape !== "string") return "rect";
  const s = rawShape.trim();
  if (ALLOWED_MASKS_SET.has(s)) return s;
  const lower = s.toLowerCase().replace(/[\s_-]+/g, "");
  if (lower.includes("round") || lower === "pill" || lower === "squircle") return "roundedRect";
  if (lower === "circle" || lower === "oval" || lower === "ellipse") return "circle";
  if (
    lower.includes("stamp") ||
    lower.includes("notch") ||
    lower.includes("ticket") ||
    lower.includes("stub") ||
    lower === "arch"
  ) {
    return "stampNotch";
  }
  if (lower.includes("polaroid") || lower.includes("instant")) return "polaroid";
  if (lower.includes("torn") || lower.includes("rip") || lower.includes("deckle")) return "tornEdge";
  return "rect";
}

function healTextureKind(rawKind: unknown): string {
  if (typeof rawKind !== "string") return "paperFiber";
  const s = rawKind.trim();
  if (ALLOWED_TEXTURES_SET.has(s)) return s;
  const lower = s.toLowerCase().replace(/[\s_-]+/g, "");
  if (lower.includes("news")) return "newsprint";
  if (lower.includes("grain") || lower.includes("film") || lower.includes("noise")) return "filmGrain";
  if (lower.includes("half") || lower.includes("dot") || lower.includes("screen")) return "halftone";
  if (lower.includes("linen") || lower.includes("cloth") || lower.includes("canvas")) return "linen";
  return "paperFiber";
}

function healCropIntent(rawIntent: unknown, containsPortrait?: boolean): string {
  if (containsPortrait) return "keepAllFaces";
  if (typeof rawIntent !== "string") return "salientCenter";
  const s = rawIntent.trim();
  if (s === "keepAllFaces" || s === "salientCenter" || s === "fill") return s;
  const lower = s.toLowerCase();
  if (lower.includes("face") || lower.includes("person") || lower.includes("portrait")) {
    return "keepAllFaces";
  }
  if (lower === "fill" || lower === "cover" || lower === "bleed") {
    return "fill";
  }
  return "salientCenter";
}

function healBindSpec(
  rawBind: unknown,
): { key: string; format?: string } | undefined {
  if (!rawBind || typeof rawBind !== "object") return undefined;
  const b = rawBind as Record<string, unknown>;
  if (typeof b.key !== "string" || b.key.trim().length === 0) return undefined;
  const key = b.key.trim();
  const lower = key.toLowerCase();

  // Security & privacy hard block: never silently swallow attempted GPS or PII bind keys
  if (
    lower.includes("gps") ||
    lower.includes("lat") ||
    lower.includes("lng") ||
    lower.includes("coord")
  ) {
    throw new Error(`FORBIDDEN_GPS_COORDINATES:bind.${key}`);
  }
  if (
    lower.includes("phone") ||
    lower.includes("email") ||
    lower.includes("idnumber") ||
    lower.includes("ocr")
  ) {
    throw new Error(`FORBIDDEN_PII_OR_RAW_OCR:bind.${key}`);
  }

  let resolvedKey: string | null = null;
  if (ALLOWED_BINDS_SET.has(key)) {
    resolvedKey = key;
  } else if (lower === "date" || lower === "exifdate" || lower === "captureddate" || lower === "day") {
    resolvedKey = "exif.date";
  } else if (lower === "time" || lower === "exiftime" || lower === "capturedtime") {
    resolvedKey = "exif.time";
  } else if (lower === "weekday" || lower === "dayofweek" || lower === "exifweekday") {
    resolvedKey = "exif.weekday";
  } else if (lower === "place" || lower === "location" || lower === "stop" || lower === "city") {
    resolvedKey = "user.place";
  } else if (lower === "title" || lower === "headline" || lower === "subject" || lower === "anchor") {
    resolvedKey = "user.title";
  } else if (lower === "people" || lower === "peoplecount" || lower === "count" || lower === "guests") {
    resolvedKey = "people.count";
  }

  if (!resolvedKey) {
    // Unknown benign metadata key (e.g. "camera.iso"): drop bind and keep static fallback text
    return undefined;
  }

  return {
    key: resolvedKey,
    ...(typeof b.format === "string" && b.format.trim().length > 0
      ? { format: b.format.trim().slice(0, 32) }
      : {}),
  };
}

function scanGeneratedTextSafety(text: unknown, fieldPath: string): void {
  if (typeof text !== "string" || text.length === 0) return;
  for (const re of STRICT_ARTBOARD_TEXT_GPS_PATTERNS) {
    if (re.test(text)) {
      throw new Error(`FORBIDDEN_GPS_COORDINATES:${fieldPath}`);
    }
  }
  for (const re of STRICT_ARTBOARD_TEXT_PII_PATTERNS) {
    if (re.test(text)) {
      throw new Error(`FORBIDDEN_PII_OR_RAW_OCR:${fieldPath}`);
    }
  }
}

function mapManualGrade(grade?: ManualGrade): Record<string, number> | undefined {
  if (!grade) return undefined;
  return {
    temperature: grade.tempDeltaK,
    contrast: Number((1 + grade.contrast).toFixed(3)),
    fade: Number(grade.fade.toFixed(3)),
    ...(grade.exposureEv !== undefined ? { exposure: Number(grade.exposureEv.toFixed(3)) } : {}),
  };
}

export interface NormalizeArtboardOptions {
  /** When true (e.g. multi-page 3:4 ArtboardDeck), clamps page canvas to 1200x1600 carousel34. */
  forceCarousel34Canvas?: boolean;
}

/**
 * Deterministic 7-stage Auto-Healing Normalizer + Strict Invariant Verifier for LLM-generated
 * `foliozero.artboard/1.0` documents:
 * 1. Heals document metadata, direction axes, and canvas bounds (`1200 x [1200..4800]`).
 * 2. Heals shorthand/CSS colors (`#fff`, `#0008`, `rgba(...)`) and undeclared palette token references.
 * 3. Maps font family & weight aliases to the 18 registered system families and synthesizes missing `text.style` defs.
 * 4. Deduplicates/assigns node IDs, normalizes mask/texture/crop/bind aliases, and prunes dangling `use` refs.
 * 5. Clamps top-level off-canvas coordinates and auto-expands undersized `text` boxes (`h` / `w` vs. font size) for CoreText R3.
 * 6. Strictly enforces eligible opaque `assetToken`s, locked cover + `manualGrade`, 3-layer `matte: "person"` registration, and PrivacyFirewall.
 * 7. Verifies zero errors against `validateArtboardDocument`.
 */
export function normalizeAndVerifyFreeformArtboard(
  rawDoc: Record<string, unknown>,
  payload: PrivacyPayload,
  lockedCover?: { assetToken: string; record: LockedAssetRecord } | null,
  options: NormalizeArtboardOptions = {},
): { document: Record<string, unknown>; heroAssetToken: string } {
  const doc = structuredClone(rawDoc) as Record<string, any>;
  const eligibleFrames = payload.frames.filter((f) => !f.isCulled);
  const eligibleByToken = new Map<string, SemanticFrame>(
    eligibleFrames.map((f) => [f.assetToken, f]),
  );

  if (eligibleByToken.size === 0) {
    throw new Error("NO_ELIGIBLE_FRAMES_FOR_ARTBOARD");
  }

  // Stage 0: Immediate recursive binary / forbidden-key scan before touching fields
  const earlyForbidden = containsForbiddenBinaryOrGps(doc);
  if (earlyForbidden) {
    throw new Error(`${earlyForbidden.code}:${earlyForbidden.detail}`);
  }

  const primaryFrame =
    (lockedCover ? eligibleByToken.get(lockedCover.assetToken) : undefined) ??
    eligibleFrames.find((f) => f.locked) ??
    eligibleFrames[0]!;
  const seedHex =
    primaryFrame.dominantPalette.find((c) => /^#[0-9A-Fa-f]{6}$/.test(c)) ?? "#B85D3B";

  // Stage 1: Heal top-level schema, id, direction & canvas bounds
  doc.schema = ARTBOARD_SCHEMA_ID;
  doc.id =
    typeof doc.id === "string" && doc.id.trim().length > 0
      ? doc.id.trim().slice(0, 80)
      : `${payload.tripId}-artboard`;

  const rawDir = doc.direction && typeof doc.direction === "object" ? doc.direction : {};
  const rawAxes = rawDir.axes && typeof rawDir.axes === "object" ? rawDir.axes : {};
  const fallbackTitle = (payload.narrativeAnchor?.trim() || payload.tripId).slice(0, 60);
  const rawDensity = typeof rawAxes.density === "string" ? rawAxes.density.trim().toLowerCase() : "";
  const healedDensity: "airy" | "balanced" | "dense" =
    rawDensity === "airy" || rawDensity === "minimal" || rawDensity === "spacious" || rawDensity === "light"
      ? "airy"
      : rawDensity === "dense" || rawDensity === "compact" || rawDensity === "rich" || rawDensity === "full"
        ? "dense"
        : "balanced";

  doc.direction = {
    title:
      typeof rawDir.title === "string" && rawDir.title.trim().length > 0
        ? rawDir.title.trim().slice(0, 80)
        : fallbackTitle,
    concept:
      typeof rawDir.concept === "string" && rawDir.concept.trim().length > 0
        ? rawDir.concept.trim().slice(0, 200)
        : "零原图端侧语义自由现画版式",
    voice:
      typeof rawDir.voice === "string" && rawDir.voice.trim().length > 0
        ? rawDir.voice.trim().slice(0, 80)
        : "克制纸感编辑腔",
    why:
      typeof rawDir.why === "string" && rawDir.why.trim().length > 0
        ? rawDir.why.trim().slice(0, 260)
        : "结合画面主色卡、空间留白与影调密度自由编排原语节点树",
    axes: {
      layout:
        typeof rawAxes.layout === "string" && rawAxes.layout.trim().length > 0
          ? rawAxes.layout.trim().slice(0, 80)
          : "freeform_editorial",
      palette:
        typeof rawAxes.palette === "string" && rawAxes.palette.trim().length > 0
          ? rawAxes.palette.trim().slice(0, 80)
          : "dominant_sampled",
      type:
        typeof rawAxes.type === "string" && rawAxes.type.trim().length > 0
          ? rawAxes.type.trim().slice(0, 80)
          : "SongtiSC + PingFangSC",
      material:
        typeof rawAxes.material === "string" && rawAxes.material.trim().length > 0
          ? rawAxes.material.trim().slice(0, 80)
          : "paperFiber",
      density: healedDensity,
      voice:
        typeof rawAxes.voice === "string" && rawAxes.voice.trim().length > 0
          ? rawAxes.voice.trim().slice(0, 80)
          : "editorial",
    },
  };
  scanGeneratedTextSafety(doc.direction.title, "direction.title");
  scanGeneratedTextSafety(doc.direction.concept, "direction.concept");
  scanGeneratedTextSafety(doc.direction.why, "direction.why");

  const rawCanvas = doc.canvas && typeof doc.canvas === "object" ? doc.canvas : {};
  const rawMode =
    typeof rawCanvas.publishMode === "string" ? rawCanvas.publishMode.trim().toLowerCase() : "";
  const healedMode: "carousel34" | "grid11" | "long" = options.forceCarousel34Canvas
    ? "carousel34"
    : rawMode === "grid11" || rawMode === "1:1" || rawMode === "square" || rawMode === "grid"
      ? "grid11"
      : rawMode === "long" || rawMode === "scroll" || rawMode === "longform"
        ? "long"
        : "carousel34";
  const defaultHeight = healedMode === "grid11" ? 1200 : 1600;
  const canvasWidth = 1200;
  const canvasHeight = options.forceCarousel34Canvas
    ? 1600
    : Math.round(clampNum(rawCanvas.height, 1200, 4800, defaultHeight));

  doc.canvas = {
    width: canvasWidth,
    height: canvasHeight,
    publishMode: healedMode,
    background: typeof rawCanvas.background === "string" ? rawCanvas.background : "bg",
    ...(rawCanvas.safeInset !== undefined
      ? { safeInset: Math.round(clampNum(rawCanvas.safeInset, 0, 240, 48)) }
      : {}),
  };

  // Stage 2: Heal designSystem.palette, gradients, and paint reference resolver
  if (!doc.designSystem || typeof doc.designSystem !== "object" || Array.isArray(doc.designSystem)) {
    doc.designSystem = {};
  }
  const ds = doc.designSystem as Record<string, any>;
  const rawPalette =
    ds.palette && typeof ds.palette === "object" && !Array.isArray(ds.palette) ? ds.palette : {};
  const healedPalette: Record<string, string> = {};
  for (const [k, v] of Object.entries(rawPalette)) {
    const cleanKey = k.trim();
    if (!cleanKey) continue;
    const healedLit = healArtboardColorLiteral(v);
    if (healedLit) {
      healedPalette[cleanKey] = healedLit;
    }
  }
  if (Object.keys(healedPalette).length === 0) {
    healedPalette.bg = "#F7F3EB";
    healedPalette.paper = "#FFFDF9";
    healedPalette.ink = "#1E1C1A";
    healedPalette.muted = "#6E675F";
    healedPalette.accent = seedHex;
    healedPalette.rule = "#D9D1C5";
  }
  ds.palette = healedPalette;

  const paletteKeys = Object.keys(healedPalette);
  const paletteLowerMap = new Map<string, string>(
    paletteKeys.map((k) => [k.toLowerCase(), k]),
  );

  const findSemanticPaletteFallback = (hint: string): string => {
    const h = hint.toLowerCase();
    if (h.includes("bg") || h.includes("background") || h.includes("canvas")) {
      return paletteLowerMap.get("bg") ?? paletteLowerMap.get("paper") ?? paletteKeys[0]!;
    }
    if (h.includes("paper") || h.includes("card") || h.includes("surface")) {
      return paletteLowerMap.get("paper") ?? paletteLowerMap.get("card") ?? healedPalette.bg ?? "#FFFDF9";
    }
    if (h.includes("mute") || h.includes("sub") || h.includes("secondary") || h.includes("caption")) {
      return paletteLowerMap.get("muted") ?? "#6E675F";
    }
    if (h.includes("rule") || h.includes("border") || h.includes("line") || h.includes("divider")) {
      return paletteLowerMap.get("rule") ?? "#D6CEC0";
    }
    if (h.includes("accent") || h.includes("brand") || h.includes("highlight") || h.includes("primary")) {
      return paletteLowerMap.get("accent") ?? seedHex;
    }
    return paletteLowerMap.get("ink") ?? "#1E1C1A";
  };

  const healedGradients: Record<string, any> = {};
  if (ds.gradients && typeof ds.gradients === "object" && !Array.isArray(ds.gradients)) {
    for (const [gKey, rawGrad] of Object.entries<any>(ds.gradients)) {
      if (!rawGrad || typeof rawGrad !== "object" || !Array.isArray(rawGrad.stops) || rawGrad.stops.length < 2) {
        continue;
      }
      const stops = rawGrad.stops.slice(0, 8).map((st: any, idx: number, arr: any[]) => {
        const rawColor = typeof st?.color === "string" ? st.color.trim() : "#1E1C1A";
        const stripped = rawColor.replace(/^(?:\$|palette\.|colors\.)/i, "");
        const resolvedColor =
          healedPalette[stripped] !== undefined
            ? stripped
            : paletteLowerMap.get(stripped.toLowerCase()) ??
              healArtboardColorLiteral(stripped) ??
              findSemanticPaletteFallback(stripped);
        return {
          offset: clampNum(st?.offset, 0, 1, idx / Math.max(1, arr.length - 1)),
          color: resolvedColor,
          ...(st?.opacity !== undefined ? { opacity: clampNum(st.opacity, 0, 1, 1) } : {}),
        };
      });
      healedGradients[gKey] = {
        type: "linearGradient",
        x1: clampNum(rawGrad.x1, -1, 2, 0),
        y1: clampNum(rawGrad.y1, -1, 2, 0),
        x2: clampNum(rawGrad.x2, -1, 2, 0),
        y2: clampNum(rawGrad.y2, -1, 2, 1),
        stops,
      };
    }
  }
  if (Object.keys(healedGradients).length > 0) {
    ds.gradients = healedGradients;
  } else {
    delete ds.gradients;
  }

  const gradientLowerMap = new Map<string, string>(
    Object.keys(healedGradients).map((k) => [k.toLowerCase(), k]),
  );

  const healPaintRef = (
    rawPaint: unknown,
    opts: { allowNone?: boolean; inSymbol?: boolean; fallbackHint?: string } = {},
  ): string | undefined => {
    if (rawPaint === undefined || rawPaint === null) return undefined;
    if (typeof rawPaint !== "string") return undefined;
    const trimmed = rawPaint.trim();
    if (!trimmed) return undefined;
    const lower = trimmed.toLowerCase();

    if (lower === "none" || (lower === "transparent" && opts.allowNone !== false)) {
      return opts.allowNone === false ? findSemanticPaletteFallback(opts.fallbackHint ?? "bg") : "none";
    }
    if (trimmed === "currentColor" && opts.inSymbol) {
      return "currentColor";
    }

    const stripped = trimmed.replace(/^(?:\$|palette\.|colors\.|gradients\.)/i, "");
    if (Object.prototype.hasOwnProperty.call(healedPalette, stripped)) return stripped;
    if (Object.prototype.hasOwnProperty.call(healedGradients, stripped)) return stripped;

    const pMatch = paletteLowerMap.get(stripped.toLowerCase());
    if (pMatch) return pMatch;
    const gMatch = gradientLowerMap.get(stripped.toLowerCase());
    if (gMatch) return gMatch;

    const healedLiteral = healArtboardColorLiteral(stripped);
    if (healedLiteral) return healedLiteral;

    return findSemanticPaletteFallback(stripped || opts.fallbackHint || "ink");
  };

  doc.canvas.background =
    healPaintRef(doc.canvas.background, { allowNone: false, fallbackHint: "bg" }) ??
    findSemanticPaletteFallback("bg");

  // Stage 3: Heal designSystem.fonts (18 registered families, valid weights & bounds)
  const rawFonts =
    ds.fonts && typeof ds.fonts === "object" && !Array.isArray(ds.fonts) ? ds.fonts : {};
  const healedFonts: Record<string, Record<string, any>> = {};
  for (const [styleKey, rawSpec] of Object.entries<any>(rawFonts)) {
    const cleanKey = styleKey.trim();
    if (!cleanKey || !rawSpec || typeof rawSpec !== "object") continue;
    const family = healArtboardFontFamily(rawSpec.family);
    const weight = resolveNearestValidWeight(family, rawSpec.weight);
    const size = Math.round(clampNum(rawSpec.size, 8, 360, 26));
    const healedFill = healPaintRef(rawSpec.fill, { allowNone: false, fallbackHint: "ink" });
    healedFonts[cleanKey] = {
      family,
      weight,
      size,
      ...(typeof rawSpec.italic === "boolean" ? { italic: rawSpec.italic } : {}),
      ...(rawSpec.letterSpacing !== undefined
        ? { letterSpacing: clampNum(rawSpec.letterSpacing, -10, 60, 0) }
        : {}),
      ...(rawSpec.lineHeight !== undefined
        ? { lineHeight: clampNum(rawSpec.lineHeight, 0.8, 3.2, 1.3) }
        : {}),
      ...(healedFill ? { fill: healedFill } : {}),
    };
  }
  if (Object.keys(healedFonts).length === 0) {
    healedFonts.headline = {
      family: "SongtiSC",
      weight: "bold",
      size: 56,
      letterSpacing: 2,
      fill: findSemanticPaletteFallback("ink"),
    };
    healedFonts.body = {
      family: "PingFangSC",
      weight: "regular",
      size: 26,
      lineHeight: 1.4,
      fill: findSemanticPaletteFallback("muted"),
    };
    healedFonts.mono = {
      family: "Menlo",
      weight: "regular",
      size: 20,
      letterSpacing: 2,
      fill: findSemanticPaletteFallback("muted"),
    };
  }
  ds.fonts = healedFonts;

  // Heal canvas-level textures
  if (Array.isArray(ds.textures)) {
    ds.textures = ds.textures.slice(0, 4).map((tx: any) => {
      const color = healPaintRef(tx?.color, { allowNone: false, fallbackHint: "ink" });
      return {
        kind: healTextureKind(tx?.kind),
        intensity: clampNum(tx?.intensity, 0, 1, 0.18),
        ...(tx?.scale !== undefined ? { scale: clampNum(tx.scale, 0.2, 16, 1) } : {}),
        ...(color ? { color } : {}),
        ...(tx?.seed !== undefined ? { seed: Math.round(clampNum(tx.seed, 0, 99999, 7)) } : {}),
        layer: tx?.layer === "over" ? "over" : "under",
      };
    });
  } else {
    delete ds.textures;
  }

  // Stage 4 & 5: Walk & heal symbols + canvas nodes (unique IDs, undeclared font style synthesis,
  //              R3 text-box capacity expansion, top-level on-canvas clamping, and strict photo token validation)
  const validSymbols: Record<string, any> = {};
  if (ds.symbols && typeof ds.symbols === "object" && !Array.isArray(ds.symbols)) {
    for (const [sKey, sVal] of Object.entries(ds.symbols)) {
      if (sKey.trim() && sVal && typeof sVal === "object") {
        validSymbols[sKey.trim()] = sVal;
      }
    }
  }

  const seenNodeIds = new Set<string>();
  let autoIdCounter = 0;
  const ensureUniqueNodeId = (rawId: unknown, prefix: string): string => {
    const candidate =
      typeof rawId === "string" && rawId.trim().length > 0
        ? rawId.trim().slice(0, 80)
        : `${prefix}_${++autoIdCounter}`;
    if (!seenNodeIds.has(candidate)) {
      seenNodeIds.add(candidate);
      return candidate;
    }
    const dedup = `${candidate.slice(0, 70)}_${++autoIdCounter}`;
    seenNodeIds.add(dedup);
    return dedup;
  };

  const healShadow = (rawShadow: unknown, inSymbol: boolean): Record<string, any> | undefined => {
    if (!rawShadow || typeof rawShadow !== "object") return undefined;
    const sh = rawShadow as Record<string, any>;
    const color = healPaintRef(sh.color, { allowNone: false, inSymbol, fallbackHint: "ink" });
    return {
      ...(sh.dx !== undefined ? { dx: clampNum(sh.dx, -120, 120, 0) } : {}),
      dy: clampNum(sh.dy, -120, 120, 8),
      blur: clampNum(sh.blur, 0, 160, 20),
      ...(color ? { color } : {}),
      ...(sh.opacity !== undefined ? { opacity: clampNum(sh.opacity, 0, 1, 0.16) } : {}),
    };
  };

  const healNodeTexture = (rawTx: unknown, inSymbol: boolean): Record<string, any> | undefined => {
    if (!rawTx || typeof rawTx !== "object") return undefined;
    const tx = rawTx as Record<string, any>;
    const color = healPaintRef(tx.color, { allowNone: false, inSymbol, fallbackHint: "ink" });
    return {
      kind: healTextureKind(tx.kind),
      intensity: clampNum(tx.intensity, 0, 1, 0.2),
      ...(tx.scale !== undefined ? { scale: clampNum(tx.scale, 0.2, 16, 1) } : {}),
      ...(color ? { color } : {}),
      ...(tx.seed !== undefined ? { seed: Math.round(clampNum(tx.seed, 0, 99999, 7)) } : {}),
    };
  };

  const ensureFontStyleForTextNode = (
    node: Record<string, any>,
    inlineHints?: { familyRaw?: string; italic?: boolean },
  ): Record<string, any> => {
    const explicitFamily = inlineHints?.familyRaw
      ? healArtboardFontFamily(inlineHints.familyRaw)
      : undefined;
    const explicitItalic = inlineHints?.italic;
    const hasExplicitStyle = typeof node.style === "string" && node.style.trim().length > 0;

    // When the LLM emits inline `node.font = { family, size, weight, ... }` without declaring a matching
    // `designSystem.fonts[style]`, preserve its exact healed family/italic via a dedicated style entry.
    if (explicitFamily) {
      if (hasExplicitStyle) {
        const cleanExplicit = node.style.trim().slice(0, 48);
        const existing = healedFonts[cleanExplicit];
        if (
          existing &&
          existing.family === explicitFamily &&
          (explicitItalic === undefined || Boolean(existing.italic) === explicitItalic)
        ) {
          node.style = cleanExplicit;
          return existing;
        }
        if (!existing) {
          const healedFill =
            healPaintRef(node.fill, { allowNone: false, fallbackHint: "ink" }) ??
            findSemanticPaletteFallback("ink");
          const synthesized = {
            family: explicitFamily,
            weight: resolveNearestValidWeight(explicitFamily, node.weight ?? "regular"),
            size: Math.round(clampNum(node.size, 8, 240, 26)),
            ...(explicitItalic !== undefined ? { italic: explicitItalic } : {}),
            fill: healedFill,
          };
          healedFonts[cleanExplicit] = synthesized;
          node.style = cleanExplicit;
          return synthesized;
        }
      }

      const matchingStyleKey = Object.keys(healedFonts).find((k) => {
        const spec = healedFonts[k]!;
        return (
          spec.family === explicitFamily &&
          (explicitItalic === undefined || Boolean(spec.italic) === explicitItalic)
        );
      });
      if (matchingStyleKey) {
        node.style = matchingStyleKey;
        return healedFonts[matchingStyleKey]!;
      }

      const inlineKey = `inline_${explicitFamily}${explicitItalic ? "_it" : ""}`.slice(0, 48);
      const healedFill =
        healPaintRef(node.fill, { allowNone: false, fallbackHint: "ink" }) ??
        findSemanticPaletteFallback("ink");
      const synthesized = {
        family: explicitFamily,
        weight: resolveNearestValidWeight(explicitFamily, node.weight ?? "regular"),
        size: Math.round(clampNum(node.size, 8, 240, 26)),
        ...(explicitItalic !== undefined ? { italic: explicitItalic } : {}),
        fill: healedFill,
      };
      healedFonts[inlineKey] = synthesized;
      node.style = inlineKey;
      return synthesized;
    }

    const requestedKey = hasExplicitStyle
      ? node.style.trim().slice(0, 48)
      : node.role === "headline" || node.role === "title"
        ? "autoHeadline"
        : node.role === "label"
          ? "autoMono"
          : "autoBody";
    node.style = requestedKey;
    if (healedFonts[requestedKey]) {
      return healedFonts[requestedKey]!;
    }
    const lowerKey = requestedKey.toLowerCase();
    const caseInsensitiveHit = Object.keys(healedFonts).find(
      (k) => k.toLowerCase() === lowerKey,
    );
    if (caseInsensitiveHit) {
      node.style = caseInsensitiveHit;
      return healedFonts[caseInsensitiveHit]!;
    }

    // Auto-synthesize missing font style definition so undeclared `text.style` never crashes validation
    const isDisplay =
      node.role === "headline" ||
      node.role === "title" ||
      lowerKey.includes("head") ||
      lowerKey.includes("title") ||
      lowerKey.includes("mast");
    const isMono =
      node.role === "label" ||
      lowerKey.includes("mono") ||
      lowerKey.includes("meta") ||
      lowerKey.includes("kick") ||
      lowerKey.includes("date");
    const family = isDisplay ? "SongtiSC" : isMono ? "Menlo" : "PingFangSC";
    const defaultSize = isDisplay ? 54 : isMono ? 20 : 26;
    const synthesized = {
      family,
      weight: resolveNearestValidWeight(family, node.weight ?? (isDisplay ? "bold" : "regular")),
      size: Math.round(clampNum(node.size, 10, 240, defaultSize)),
      ...(isMono ? { letterSpacing: 2 } : {}),
      fill: findSemanticPaletteFallback(isDisplay ? "ink" : "muted"),
    };
    healedFonts[requestedKey] = synthesized;
    return synthesized;
  };

  const photoNodes: Array<Record<string, any>> = [];

  const healNodeList = (
    list: unknown[],
    ctx: { inSymbol: boolean; inGroup: boolean },
  ): Array<Record<string, any>> => {
    const out: Array<Record<string, any>> = [];
    for (const item of list) {
      if (!item || typeof item !== "object" || Array.isArray(item)) continue;
      const node = item as Record<string, any>;
      const isTopLevelCanvas = !ctx.inSymbol && !ctx.inGroup;

      node.id = ensureUniqueNodeId(node.id, String(node.type || "node"));
      if (node.opacity !== undefined) node.opacity = clampNum(node.opacity, 0, 1, 1);
      if (node.rotate !== undefined) node.rotate = clampNum(node.rotate, -360, 360, 0);
      if (node.blend !== undefined && !ALLOWED_BLENDS_SET.has(node.blend)) delete node.blend;
      if (node.pin !== undefined && !ALLOWED_PINS_SET.has(node.pin)) delete node.pin;
      if (node.role !== undefined && !ALLOWED_ROLES_SET.has(node.role)) delete node.role;
      if (Array.isArray(node.dash)) {
        const cleanDash = node.dash
          .map((d: unknown) => clampNum(d, 0.5, 200, 4))
          .filter((d: number) => d > 0)
          .slice(0, 8);
        if (cleanDash.length > 0) node.dash = cleanDash;
        else delete node.dash;
      }

      switch (node.type) {
        case "rect": {
          node.w = clampNum(node.w, 1, canvasWidth * 1.5, 120);
          node.h = clampNum(node.h, 1, canvasHeight * 1.5, 120);
          node.x = clampNum(node.x, -canvasWidth, canvasWidth * 1.5, 0);
          node.y = clampNum(node.y, -canvasHeight, canvasHeight * 1.5, 0);
          if (node.r !== undefined) node.r = clampNum(node.r, 0, 600, 0);
          if (node.fill !== undefined) {
            node.fill = healPaintRef(node.fill, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "paper",
            });
          }
          if (node.stroke !== undefined) {
            node.stroke = healPaintRef(node.stroke, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "rule",
            });
          }
          if (node.strokeWidth !== undefined) {
            node.strokeWidth = clampNum(node.strokeWidth, 0, 60, 1);
          }
          node.shadow = healShadow(node.shadow, ctx.inSymbol);
          if (!node.shadow) delete node.shadow;
          node.texture = healNodeTexture(node.texture, ctx.inSymbol);
          if (!node.texture) delete node.texture;
          out.push(node);
          break;
        }
        case "ellipse": {
          // Heal bounding-box `{ x, y, w, h }` or circle `{ cx, cy, r }` shorthands emitted by LLMs
          // instead of silently collapsing missing `cx/cy/rx/ry` to a (0, 0, 32, 32) corner blob.
          const rawBoxW = Number(node.w ?? node.width);
          const rawBoxH = Number(node.h ?? node.height);
          const rawRadius = Number(node.r);
          if (node.rx === undefined) {
            if (Number.isFinite(rawBoxW) && rawBoxW > 0) node.rx = rawBoxW / 2;
            else if (Number.isFinite(rawRadius) && rawRadius > 0) node.rx = rawRadius;
          }
          if (node.ry === undefined) {
            if (Number.isFinite(rawBoxH) && rawBoxH > 0) node.ry = rawBoxH / 2;
            else if (Number.isFinite(rawBoxW) && rawBoxW > 0) node.ry = rawBoxW / 2;
            else if (Number.isFinite(rawRadius) && rawRadius > 0) node.ry = rawRadius;
          }
          const healedRx = clampNum(node.rx, 0.5, canvasWidth, 32);
          const healedRy = clampNum(node.ry, 0.5, canvasHeight, 32);
          if (node.cx === undefined && Number.isFinite(Number(node.x))) {
            node.cx = Number(node.x) + healedRx;
          }
          if (node.cy === undefined && Number.isFinite(Number(node.y))) {
            node.cy = Number(node.y) + healedRy;
          }
          delete node.x;
          delete node.y;
          delete node.w;
          delete node.h;
          delete node.width;
          delete node.height;
          delete node.r;
          node.cx = clampNum(node.cx, -canvasWidth, canvasWidth * 1.5, 0);
          node.cy = clampNum(node.cy, -canvasHeight, canvasHeight * 1.5, 0);
          node.rx = healedRx;
          node.ry = healedRy;
          if (node.fill !== undefined) {
            node.fill = healPaintRef(node.fill, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "accent",
            });
          }
          if (node.stroke !== undefined) {
            node.stroke = healPaintRef(node.stroke, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "rule",
            });
          }
          if (node.strokeWidth !== undefined) {
            node.strokeWidth = clampNum(node.strokeWidth, 0, 60, 1);
          }
          node.shadow = healShadow(node.shadow, ctx.inSymbol);
          if (!node.shadow) delete node.shadow;
          out.push(node);
          break;
        }
        case "line": {
          node.x1 = clampNum(node.x1, -canvasWidth, canvasWidth * 1.5, 0);
          node.y1 = clampNum(node.y1, -canvasHeight, canvasHeight * 1.5, 0);
          node.x2 = clampNum(node.x2, -canvasWidth, canvasWidth * 1.5, 100);
          node.y2 = clampNum(node.y2, -canvasHeight, canvasHeight * 1.5, 0);
          node.stroke =
            healPaintRef(node.stroke, {
              allowNone: false,
              inSymbol: ctx.inSymbol,
              fallbackHint: "rule",
            }) ?? findSemanticPaletteFallback("rule");
          if (node.strokeWidth !== undefined) {
            node.strokeWidth = clampNum(node.strokeWidth, 0.5, 60, 1.5);
          }
          if (node.cap !== undefined && !["butt", "round", "square"].includes(node.cap)) {
            node.cap = "round";
          }
          out.push(node);
          break;
        }
        case "path": {
          if (typeof node.d === "string") {
            node.d = node.d.trim();
          }
          if (node.fill !== undefined) {
            node.fill = healPaintRef(node.fill, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "paper",
            });
          }
          if (node.stroke !== undefined) {
            node.stroke = healPaintRef(node.stroke, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "rule",
            });
          }
          if (node.strokeWidth !== undefined) {
            node.strokeWidth = clampNum(node.strokeWidth, 0, 60, 1.5);
          }
          if (node.fillRule !== undefined && !["nonzero", "evenodd"].includes(node.fillRule)) {
            delete node.fillRule;
          }
          if (node.cap !== undefined && !["butt", "round", "square"].includes(node.cap)) {
            delete node.cap;
          }
          if (node.join !== undefined && !["miter", "round", "bevel"].includes(node.join)) {
            delete node.join;
          }
          node.shadow = healShadow(node.shadow, ctx.inSymbol);
          if (!node.shadow) delete node.shadow;
          node.texture = healNodeTexture(node.texture, ctx.inSymbol);
          if (!node.texture) delete node.texture;
          out.push(node);
          break;
        }
        case "text": {
          node.text = typeof node.text === "string" ? node.text.slice(0, 320) : "";
          if (!node.text.trim()) continue;
          scanGeneratedTextSafety(node.text, `nodes.${node.id}.text`);

          // Hoist inline `node.font = { family, size, weight, letterSpacing, lineHeight, italic, color }`
          // and `node.color` / `fontFamily` / `fontSize` / `fontWeight` shorthands before schema validation.
          const inlineFont =
            node.font && typeof node.font === "object" && !Array.isArray(node.font)
              ? (node.font as Record<string, any>)
              : undefined;
          const inlineFamilyRaw =
            typeof inlineFont?.family === "string" && inlineFont.family.trim()
              ? inlineFont.family.trim()
              : typeof node.fontFamily === "string" && node.fontFamily.trim()
                ? node.fontFamily.trim()
                : undefined;
          const inlineItalic =
            typeof inlineFont?.italic === "boolean"
              ? inlineFont.italic
              : typeof node.italic === "boolean"
                ? node.italic
                : undefined;
          if (node.size === undefined && (inlineFont?.size !== undefined || node.fontSize !== undefined)) {
            node.size = inlineFont?.size ?? node.fontSize;
          }
          if (node.weight === undefined && (inlineFont?.weight !== undefined || node.fontWeight !== undefined)) {
            node.weight = inlineFont?.weight ?? node.fontWeight;
          }
          if (node.letterSpacing === undefined && inlineFont?.letterSpacing !== undefined) {
            node.letterSpacing = inlineFont.letterSpacing;
          }
          if (node.lineHeight === undefined && inlineFont?.lineHeight !== undefined) {
            node.lineHeight = inlineFont.lineHeight;
          }
          if (node.fill === undefined) {
            const inlineColor = node.color ?? inlineFont?.fill ?? inlineFont?.color;
            if (typeof inlineColor === "string" && inlineColor.trim()) {
              node.fill = inlineColor.trim();
            }
          }
          delete node.font;
          delete node.color;
          delete node.fontFamily;
          delete node.fontSize;
          delete node.fontWeight;
          delete node.italic;

          const baseStyle = ensureFontStyleForTextNode(node, {
            familyRaw: inlineFamilyRaw,
            italic: inlineItalic,
          });
          if (node.size !== undefined) {
            node.size = Math.round(clampNum(node.size, 8, 240, baseStyle.size));
          }
          if (node.weight !== undefined) {
            node.weight = resolveNearestValidWeight(baseStyle.family, node.weight);
          }
          if (node.letterSpacing !== undefined) {
            node.letterSpacing = clampNum(node.letterSpacing, -8, 48, 0);
          }
          if (node.lineHeight !== undefined) {
            node.lineHeight = clampNum(node.lineHeight, 0.8, 3.2, 1.3);
          }
          if (typeof node.align === "string") {
            const al = node.align.trim().toLowerCase();
            node.align =
              al === "left" || al === "start"
                ? "start"
                : al === "right" || al === "end"
                  ? "end"
                  : al === "center" || al === "middle"
                    ? "center"
                    : al === "justify"
                      ? "justify"
                      : "start";
          }
          if (typeof node.vAlign === "string") {
            const va = node.vAlign.trim().toLowerCase();
            node.vAlign =
              va === "center" || va === "middle"
                ? "middle"
                : va === "bottom" || va === "end"
                  ? "bottom"
                  : "top";
          }
          if (typeof node.writingMode === "string") {
            const wm = node.writingMode.trim().toLowerCase();
            node.writingMode =
              wm.includes("vertical") || wm === "tb-rl" ? "vertical-rl" : "horizontal-tb";
          }
          if (node.maxLines !== undefined) {
            node.maxLines = Math.round(clampNum(node.maxLines, 1, 30, 3));
          }
          if (node.minScale !== undefined) {
            node.minScale = clampNum(node.minScale, 0.35, 1.0, 0.72);
          }

          // CoreText R3 capacity healing: ensure box dimensions can physically hold at least 1 line/column of resolved font size
          const effectiveSize = Number(node.size ?? baseStyle.size ?? 26);
          const effectiveLineHeight = Number(node.lineHeight ?? baseStyle.lineHeight ?? 1.25);
          const isVertical = node.writingMode === "vertical-rl";
          if (isVertical) {
            const minVerticalW = Math.ceil(effectiveSize * 1.25);
            const minVerticalH = Math.min(canvasHeight - 32, Math.ceil(effectiveSize * 2.0));
            node.w = clampNum(node.w, minVerticalW, canvasWidth, Math.max(minVerticalW, 96));
            node.h = clampNum(node.h, minVerticalH, canvasHeight, Math.max(minVerticalH, 240));
          } else {
            const minHorizH = Math.ceil(
              effectiveSize * Math.max(1.18, Math.min(effectiveLineHeight, 1.45)),
            );
            const minHorizW = Math.min(canvasWidth - 32, Math.ceil(effectiveSize * 1.5));
            node.w = clampNum(node.w, minHorizW, canvasWidth, Math.max(minHorizW, 240));
            node.h = clampNum(node.h, minHorizH, canvasHeight, Math.max(minHorizH, 48));
          }

          if (isTopLevelCanvas) {
            node.x = clampNum(node.x, 0, Math.max(0, canvasWidth - node.w), 48);
            node.y = clampNum(node.y, 0, Math.max(0, canvasHeight - node.h), 48);
          } else {
            node.x = clampNum(node.x, -canvasWidth, canvasWidth, 0);
            node.y = clampNum(node.y, -canvasHeight, canvasHeight, 0);
          }

          if (node.fill !== undefined) {
            node.fill = healPaintRef(node.fill, {
              allowNone: false,
              inSymbol: ctx.inSymbol,
              fallbackHint: "ink",
            });
          }
          if (node.stroke && typeof node.stroke === "object") {
            const sColor =
              healPaintRef(node.stroke.color, {
                allowNone: false,
                inSymbol: ctx.inSymbol,
                fallbackHint: "paper",
              }) ?? "#FFFFFF";
            node.stroke = {
              color: sColor,
              width: clampNum(node.stroke.width, 0, 24, 2),
            };
          } else {
            delete node.stroke;
          }
          if (node.badge && typeof node.badge === "object") {
            const bFill =
              healPaintRef(node.badge.fill, {
                allowNone: false,
                inSymbol: ctx.inSymbol,
                fallbackHint: "paper",
              }) ?? "#FFFDF8";
            const bStroke = healPaintRef(node.badge.stroke, {
              allowNone: true,
              inSymbol: ctx.inSymbol,
              fallbackHint: "rule",
            });
            node.badge = {
              fill: bFill,
              ...(bStroke ? { stroke: bStroke } : {}),
              ...(node.badge.strokeWidth !== undefined
                ? { strokeWidth: clampNum(node.badge.strokeWidth, 0, 20, 1) }
                : {}),
              ...(node.badge.padX !== undefined
                ? { padX: clampNum(node.badge.padX, 0, 80, 12) }
                : {}),
              ...(node.badge.padY !== undefined
                ? { padY: clampNum(node.badge.padY, 0, 60, 6) }
                : {}),
              ...(node.badge.radius !== undefined
                ? { radius: clampNum(node.badge.radius, 0, 80, 8) }
                : {}),
            };
          }
          node.shadow = healShadow(node.shadow, ctx.inSymbol);
          if (!node.shadow) delete node.shadow;

          if (node.bind !== undefined) {
            const healedBind = healBindSpec(node.bind);
            if (healedBind) node.bind = healedBind;
            else delete node.bind;
          }
          out.push(node);
          break;
        }
        case "photo": {
          if (ctx.inSymbol) {
            throw new Error("ARTBOARD_PHOTO_IN_SYMBOL_FORBIDDEN");
          }
          const asset = typeof node.asset === "string" ? node.asset.trim() : "";
          node.asset = asset;
          const frame = eligibleByToken.get(asset);
          if (!frame) {
            throw new Error(`INVALID_ASSET_TOKEN:${String(node.asset)}`);
          }

          node.w = clampNum(node.w, 64, canvasWidth, Math.min(960, canvasWidth));
          node.h = clampNum(node.h, 64, canvasHeight, Math.min(960, canvasHeight));
          if (isTopLevelCanvas) {
            node.x = clampNum(node.x, 0, Math.max(0, canvasWidth - node.w), 0);
            node.y = clampNum(node.y, 0, Math.max(0, canvasHeight - node.h), 0);
          } else {
            node.x = clampNum(node.x, -canvasWidth, canvasWidth, 0);
            node.y = clampNum(node.y, -canvasHeight, canvasHeight, 0);
          }
          if (node.rotate !== undefined) {
            node.rotate = clampNum(node.rotate, -45, 45, 0);
          }
          node.cropIntent = healCropIntent(node.cropIntent, frame.containsPortrait);

          if (node.focus && typeof node.focus === "object") {
            node.focus = {
              x: clampNum(node.focus.x, 0, 1, 0.5),
              y: clampNum(node.focus.y, 0, 1, 0.5),
            };
          } else {
            delete node.focus;
          }
          if (node.zoom !== undefined) {
            node.zoom = clampNum(node.zoom, 1.0, 2.5, 1.0);
          }
          if (node.matte !== undefined) {
            const rawMatte = typeof node.matte === "string" ? node.matte.trim().toLowerCase() : "";
            node.matte =
              rawMatte === "person"
                ? "person"
                : rawMatte === "subject"
                  ? "subject"
                  : "none";
          }

          if (node.mask && typeof node.mask === "object") {
            const shape = healMaskShape(node.mask.shape);
            const frameFill = healPaintRef(node.mask.frameFill, {
              allowNone: false,
              inSymbol: false,
              fallbackHint: "paper",
            });
            const validEdges = Array.isArray(node.mask.edges)
              ? node.mask.edges.filter((e: unknown) =>
                  typeof e === "string" && ["top", "right", "bottom", "left"].includes(e),
                )
              : undefined;
            node.mask = {
              shape,
              ...(node.mask.radius !== undefined
                ? { radius: clampNum(node.mask.radius, 0, 600, 12) }
                : {}),
              ...(node.mask.notch !== undefined
                ? { notch: clampNum(node.mask.notch, 2, 60, 8) }
                : {}),
              ...(node.mask.step !== undefined
                ? { step: clampNum(node.mask.step, 6, 120, 24) }
                : {}),
              ...(node.mask.border !== undefined
                ? { border: clampNum(node.mask.border, 0, 160, 24) }
                : {}),
              ...(node.mask.bottom !== undefined
                ? { bottom: clampNum(node.mask.bottom, 0, 280, 120) }
                : {}),
              ...(frameFill ? { frameFill } : {}),
              ...(node.mask.amplitude !== undefined
                ? { amplitude: clampNum(node.mask.amplitude, 1, 60, 8) }
                : {}),
              ...(node.mask.seed !== undefined
                ? { seed: Math.round(clampNum(node.mask.seed, 0, 99999, 3)) }
                : {}),
              ...(validEdges && validEdges.length > 0 ? { edges: validEdges } : {}),
            };
          } else {
            delete node.mask;
          }

          if (node.grade && typeof node.grade === "object") {
            const rawLut = typeof node.grade.lut === "string" ? node.grade.lut.trim().toLowerCase() : "";
            const allowedLuts = new Set([
              "fuji_classic_neg",
              "daylight_porcelain",
              "kodak_portra_400",
              "cinema_2383_teal_amber",
              "kinfolk_airy_mist",
              "ilford_hp5_darkroom",
              "portra_warm",
              "fuji_clean",
              "kodak_cinema",
            ]);
            const healedLut = allowedLuts.has(rawLut) ? rawLut : undefined;
            node.grade = {
              ...(node.grade.exposure !== undefined
                ? { exposure: clampNum(node.grade.exposure, -1.5, 1.5, 0) }
                : {}),
              ...(node.grade.temperature !== undefined
                ? { temperature: clampNum(node.grade.temperature, -1500, 1500, 0) }
                : {}),
              ...(node.grade.tint !== undefined
                ? { tint: clampNum(node.grade.tint, -100, 100, 0) }
                : {}),
              ...(node.grade.saturation !== undefined
                ? { saturation: clampNum(node.grade.saturation, 0, 2, 1) }
                : {}),
              ...(node.grade.contrast !== undefined
                ? { contrast: clampNum(node.grade.contrast, 0.5, 1.8, 1) }
                : {}),
              ...(node.grade.fade !== undefined
                ? { fade: clampNum(node.grade.fade, 0, 0.5, 0) }
                : {}),
              ...(healedLut ? { lut: healedLut } : {}),
              ...(node.grade.lutIntensity !== undefined
                ? { lutIntensity: clampNum(node.grade.lutIntensity, 0, 1, 0.56) }
                : {}),
              ...(node.grade.agxRollOff !== undefined
                ? { agxRollOff: clampNum(node.grade.agxRollOff, 0, 1, 0.36) }
                : {}),
            };
          }
          const frameGrade = mapManualGrade(frame.manualGrade);
          if (frameGrade && !node.grade) {
            node.grade = frameGrade;
          }

          if (node.stroke !== undefined) {
            node.stroke = healPaintRef(node.stroke, {
              allowNone: true,
              inSymbol: false,
              fallbackHint: "paper",
            });
          }
          if (node.strokeWidth !== undefined) {
            node.strokeWidth = clampNum(node.strokeWidth, 0, 40, 0);
          }
          node.shadow = healShadow(node.shadow, false);
          if (!node.shadow) delete node.shadow;

          photoNodes.push(node);
          out.push(node);
          break;
        }
        case "group": {
          if (!Array.isArray(node.children)) continue;
          if (node.x !== undefined) node.x = clampNum(node.x, -canvasWidth, canvasWidth * 1.5, 0);
          if (node.y !== undefined) node.y = clampNum(node.y, -canvasHeight, canvasHeight * 1.5, 0);
          if (node.scale !== undefined) node.scale = clampNum(node.scale, 0.1, 8, 1);
          node.shadow = healShadow(node.shadow, ctx.inSymbol);
          if (!node.shadow) delete node.shadow;
          node.children = healNodeList(node.children, {
            inSymbol: ctx.inSymbol,
            inGroup: true,
          });
          if (node.children.length > 0) {
            out.push(node);
          }
          break;
        }
        case "use": {
          const symName = typeof node.symbol === "string" ? node.symbol.trim() : "";
          if (!symName || !Object.prototype.hasOwnProperty.call(validSymbols, symName)) {
            // Drop dangling symbol reference cleanly rather than failing the whole artboard
            continue;
          }
          node.symbol = symName;
          node.x = clampNum(node.x, -canvasWidth, canvasWidth * 1.5, 0);
          node.y = clampNum(node.y, -canvasHeight, canvasHeight * 1.5, 0);
          if (node.scale !== undefined) node.scale = clampNum(node.scale, 0.1, 8, 1);
          if (node.color !== undefined) {
            node.color = healPaintRef(node.color, {
              allowNone: false,
              inSymbol: ctx.inSymbol,
              fallbackHint: "accent",
            });
          }
          out.push(node);
          break;
        }
        default:
          // Leave unknown node types untouched so `validateArtboardDocument` raises deterministic `UNKNOWN_ARTBOARD_NODE_TYPE`
          out.push(node);
          break;
      }
    }
    return out;
  };

  if (Object.keys(validSymbols).length > 0) {
    const healedSymbols: Record<string, any> = {};
    for (const [sKey, sNode] of Object.entries(validSymbols)) {
      const res = healNodeList([sNode], { inSymbol: true, inGroup: true });
      if (res[0]) healedSymbols[sKey] = res[0];
    }
    if (Object.keys(healedSymbols).length > 0) {
      ds.symbols = healedSymbols;
    } else {
      delete ds.symbols;
    }
  } else {
    delete ds.symbols;
  }

  doc.nodes = Array.isArray(doc.nodes)
    ? healNodeList(doc.nodes, { inSymbol: false, inGroup: false })
    : [];

  // Enforce top-level node budget (220) while prioritizing essential photo & text nodes over decorative excess
  if (doc.nodes.length > 220) {
    const essential = doc.nodes.filter(
      (n: any) => n.type === "photo" || n.type === "text" || n.type === "group",
    );
    const decor = doc.nodes.filter(
      (n: any) => n.type !== "photo" && n.type !== "text" && n.type !== "group",
    );
    doc.nodes = [...essential, ...decor].slice(0, 220);
  }

  if (photoNodes.length === 0) {
    throw new Error("ARTBOARD_MISSING_PHOTO_NODE");
  }

  // Heal optional `doc.post` and verify text privacy safety
  if (doc.post && typeof doc.post === "object") {
    const caption = typeof doc.post.caption === "string" ? doc.post.caption.trim().slice(0, 240) : "";
    if (caption.length > 0) {
      scanGeneratedTextSafety(caption, "post.caption");
      const hashtags = Array.isArray(doc.post.hashtags)
        ? doc.post.hashtags
            .filter((t: unknown) => typeof t === "string" && t.trim().length > 0)
            .map((t: string) => {
              const clean = t.trim().slice(0, 32);
              scanGeneratedTextSafety(clean, "post.hashtags");
              return clean.startsWith("#") ? clean : `#${clean.slice(0, 31)}`;
            })
            .slice(0, 8)
        : undefined;
      doc.post = {
        caption,
        ...(hashtags && hashtags.length > 0 ? { hashtags } : {}),
      };
    } else {
      delete doc.post;
    }
  } else {
    delete doc.post;
  }

  // Stage 6: Enforce locked hero & manualGrade preservation (preferring base non-matte hero node)
  const basePhotoNodes = photoNodes.filter((n) => n.matte !== "person");
  const candidatePool = basePhotoNodes.length > 0 ? basePhotoNodes : photoNodes;
  const heroNode = candidatePool.find((n) => n.role === "hero") ?? candidatePool[0]!;
  heroNode.role = "hero";

  if (lockedCover && eligibleByToken.has(lockedCover.assetToken)) {
    const previousHeroAsset = String(heroNode.asset);
    if (previousHeroAsset !== lockedCover.assetToken) {
      const existingLockedNode = basePhotoNodes.find((n) => n.asset === lockedCover.assetToken);
      if (existingLockedNode) {
        existingLockedNode.asset = previousHeroAsset;
      }
      heroNode.asset = lockedCover.assetToken;
      for (const pNode of photoNodes) {
        if (pNode !== heroNode && pNode.matte === "person" && pNode.asset === previousHeroAsset) {
          pNode.asset = lockedCover.assetToken;
        }
      }
    }
    const lockedFrame = eligibleByToken.get(lockedCover.assetToken);
    const preservedGrade = mapManualGrade(
      lockedCover.record.manualGrade ?? lockedFrame?.manualGrade,
    );
    if (preservedGrade) {
      heroNode.grade = preservedGrade;
    }
    if (lockedFrame?.containsPortrait) {
      heroNode.cropIntent = "keepAllFaces";
    }
  }

  // Register `matte: "person"` foreground overlays 1:1 with their base photo geometry & grade,
  // and prune redundant `matte: "person"` overlays if the underlying frame lacks portrait/person-matte support.
  const pruneOrSyncMatteOverlays = (list: unknown[]): unknown[] => {
    const out: unknown[] = [];
    for (const item of list) {
      if (!item || typeof item !== "object") continue;
      const node = item as Record<string, any>;
      if (node.type === "group" && Array.isArray(node.children)) {
        node.children = pruneOrSyncMatteOverlays(node.children);
        if (node.children.length > 0) out.push(node);
        continue;
      }
      if (node.type === "photo" && node.matte === "person") {
        const frame = eligibleByToken.get(node.asset);
        const baseMatch = basePhotoNodes.find((b) => b.asset === node.asset);
        const hasSafeHeadroom = (frame?.headroomRatio ?? 1) >= 0.12;
        const canMatte = Boolean(
          frame &&
            hasSafeHeadroom &&
            (frame.supportsPersonMatte ||
              (frame.supportsPersonMatte === undefined && frame.containsPortrait)),
        );
        if (baseMatch && !canMatte) {
          continue;
        }
        if (baseMatch) {
          node.x = baseMatch.x;
          node.y = baseMatch.y;
          node.w = baseMatch.w;
          node.h = baseMatch.h;
          node.cropIntent = baseMatch.cropIntent;
          if (baseMatch.focus !== undefined) node.focus = structuredClone(baseMatch.focus);
          if (baseMatch.zoom !== undefined) node.zoom = baseMatch.zoom;
          if (baseMatch.grade !== undefined) node.grade = structuredClone(baseMatch.grade);
          if (baseMatch.mask !== undefined) node.mask = structuredClone(baseMatch.mask);
        }
      }
      out.push(node);
    }
    return out;
  };
  if (Array.isArray(doc.nodes)) {
    doc.nodes = pruneOrSyncMatteOverlays(doc.nodes);
  }

  // Stage 7: Final PrivacyFirewall & machine-verifiable `spec/artboard.v1.schema.json` validation
  const forbidden = containsForbiddenBinaryOrGps(doc);
  if (forbidden) {
    throw new Error(`${forbidden.code}:${forbidden.detail}`);
  }

  const specErrors = validateArtboardDocument(doc, { requireOpaqueAssetTokens: true });
  if (specErrors.length > 0) {
    throw new Error(`ARTBOARD_SCHEMA_INVALID:${specErrors.join(",")}`);
  }

  return {
    document: doc,
    heroAssetToken: String(heroNode.asset),
  };
}

/**
 * Normalizes and verifies a multi-page `foliozero.artboard-deck/1.0` document:
 * - Heals deck metadata (`id`, `title`, `concept`, `post`) and clamps `1..12` `1200x1600` 3:4 pages
 * - Enforces `lockedCover` & `manualGrade` strictly on Page 1 (`pages[0]`) while letting Pages 2..N sequence remaining frames
 * - Runs the 7-stage Auto-Healing Normalizer on every page and verifies against `validateArtboardDeck`
 */
export function normalizeAndVerifyFreeformArtboardDeck(
  rawDeck: Record<string, unknown>,
  payload: PrivacyPayload,
  lockedCover?: { assetToken: string; record: LockedAssetRecord } | null,
): { deck: Record<string, unknown>; coverAssetToken: string; pageCount: number } {
  const deck = structuredClone(rawDeck) as Record<string, any>;
  const earlyForbidden = containsForbiddenBinaryOrGps(deck);
  if (earlyForbidden) {
    throw new Error(`${earlyForbidden.code}:${earlyForbidden.detail}`);
  }

  deck.schema = ARTBOARD_DECK_SCHEMA_ID;
  deck.id =
    typeof deck.id === "string" && deck.id.trim().length > 0
      ? deck.id.trim().slice(0, 80)
      : `${payload.tripId}-deck`;
  const fallbackTitle = (payload.narrativeAnchor?.trim() || `${payload.tripId} 画刊`).slice(0, 60);
  deck.title =
    typeof deck.title === "string" && deck.title.trim().length > 0
      ? deck.title.trim().slice(0, 80)
      : fallbackTitle;
  deck.concept =
    typeof deck.concept === "string" && deck.concept.trim().length > 0
      ? deck.concept.trim().slice(0, 220)
      : "零原图 3:4 多页自由原语分镜画刊";
  scanGeneratedTextSafety(deck.title, "deck.title");
  scanGeneratedTextSafety(deck.concept, "deck.concept");

  if (!Array.isArray(deck.pages) || deck.pages.length === 0) {
    throw new Error("ARTBOARD_DECK_EMPTY_PAGES");
  }
  if (deck.pages.length > 12) {
    deck.pages = deck.pages.slice(0, 12);
  }

  const seenIds = new Set<string>();
  const verifiedPages: Array<Record<string, unknown>> = [];
  let coverAssetToken = "";

  for (let i = 0; i < deck.pages.length; i += 1) {
    const rawPage = (deck.pages[i] ?? {}) as Record<string, any>;
    let candidateId =
      typeof rawPage?.id === "string" && rawPage.id.trim().length > 0
        ? rawPage.id.trim().slice(0, 72)
        : `${deck.id}_p${i + 1}`;
    if (seenIds.has(candidateId)) {
      candidateId = `${candidateId}_p${i + 1}`;
    }
    seenIds.add(candidateId);
    rawPage.id = candidateId;

    const verifiedPage = normalizeAndVerifyFreeformArtboard(
      rawPage,
      payload,
      i === 0 ? lockedCover : null,
      { forceCarousel34Canvas: true },
    );
    if (i === 0) {
      coverAssetToken = verifiedPage.heroAssetToken;
    }
    verifiedPages.push(verifiedPage.document);
  }

  deck.pages = verifiedPages;

  if (deck.post && typeof deck.post === "object") {
    const caption =
      typeof deck.post.caption === "string" ? deck.post.caption.trim().slice(0, 320) : "";
    if (caption.length > 0) {
      scanGeneratedTextSafety(caption, "deck.post.caption");
      const title =
        typeof deck.post.title === "string" && deck.post.title.trim().length > 0
          ? deck.post.title.trim().slice(0, 60)
          : undefined;
      if (title) scanGeneratedTextSafety(title, "deck.post.title");
      const hashtags = Array.isArray(deck.post.hashtags)
        ? deck.post.hashtags
            .filter((t: unknown) => typeof t === "string" && t.trim().length > 0)
            .map((t: string) => {
              const clean = t.trim().slice(0, 32);
              scanGeneratedTextSafety(clean, "deck.post.hashtags");
              return clean.startsWith("#") ? clean : `#${clean.slice(0, 31)}`;
            })
            .slice(0, 8)
        : undefined;
      deck.post = {
        ...(title ? { title } : {}),
        caption,
        ...(hashtags && hashtags.length > 0 ? { hashtags } : {}),
      };
    } else {
      delete deck.post;
    }
  } else {
    delete deck.post;
  }

  const forbidden = containsForbiddenBinaryOrGps(deck);
  if (forbidden) {
    throw new Error(`${forbidden.code}:${forbidden.detail}`);
  }

  const deckErrors = validateArtboardDeck(deck, { requireOpaqueAssetTokens: true });
  if (deckErrors.length > 0) {
    throw new Error(`ARTBOARD_DECK_SCHEMA_INVALID:${deckErrors.join(",")}`);
  }

  return {
    deck,
    coverAssetToken,
    pageCount: verifiedPages.length,
  };
}

/**
 * Computes clean RFC 6902 JSON Pointer patches transforming `prevDoc` into `nextDoc`
 * for `CUSTOM ("foliozero.artboard.v1") -> patchArtboard`.
 */
export function computeArtboardRFC6902Patches(
  prevDoc: Record<string, unknown> | null | undefined,
  nextDoc: Record<string, unknown>,
): JsonPatchOp[] {
  if (!prevDoc) {
    return (["id", "direction", "canvas", "designSystem", "nodes"] as const).map((k) => ({
      op: "replace",
      path: `/${k}`,
      value: nextDoc[k],
    }));
  }

  const patches: JsonPatchOp[] = [];
  const trackedKeys = ["id", "direction", "canvas", "designSystem", "nodes", "post"] as const;
  for (const key of trackedKeys) {
    const hasPrev = Object.prototype.hasOwnProperty.call(prevDoc, key) && prevDoc[key] !== undefined;
    const hasNext = Object.prototype.hasOwnProperty.call(nextDoc, key) && nextDoc[key] !== undefined;
    if (!hasPrev && hasNext) {
      patches.push({ op: "add", path: `/${key}`, value: nextDoc[key] });
    } else if (hasPrev && !hasNext) {
      patches.push({ op: "remove", path: `/${key}` });
    } else if (hasPrev && hasNext && JSON.stringify(prevDoc[key]) !== JSON.stringify(nextDoc[key])) {
      patches.push({ op: "replace", path: `/${key}`, value: nextDoc[key] });
    }
  }
  return patches;
}

/**
 * Computes page-granular RFC 6902 JSON Pointer patches transforming `prevDeck` into `nextDeck`
 * for `CUSTOM ("foliozero.artboard.v1") -> patchArtboardDeck` so unchanged pages are not re-sent.
 */
export function computeArtboardDeckRFC6902Patches(
  prevDeck: Record<string, unknown> | null | undefined,
  nextDeck: Record<string, unknown>,
): JsonPatchOp[] {
  if (!prevDeck) {
    return (["id", "title", "concept", "pages"] as const).map((k) => ({
      op: "replace",
      path: `/${k}`,
      value: nextDeck[k],
    }));
  }

  const patches: JsonPatchOp[] = [];
  for (const key of ["id", "title", "concept", "post"] as const) {
    const hasPrev = Object.prototype.hasOwnProperty.call(prevDeck, key) && prevDeck[key] !== undefined;
    const hasNext = Object.prototype.hasOwnProperty.call(nextDeck, key) && nextDeck[key] !== undefined;
    if (!hasPrev && hasNext) {
      patches.push({ op: "add", path: `/${key}`, value: nextDeck[key] });
    } else if (hasPrev && !hasNext) {
      patches.push({ op: "remove", path: `/${key}` });
    } else if (hasPrev && hasNext && JSON.stringify(prevDeck[key]) !== JSON.stringify(nextDeck[key])) {
      patches.push({ op: "replace", path: `/${key}`, value: nextDeck[key] });
    }
  }

  const prevPages = Array.isArray(prevDeck.pages) ? prevDeck.pages : [];
  const nextPages = Array.isArray(nextDeck.pages) ? nextDeck.pages : [];
  const commonLen = Math.min(prevPages.length, nextPages.length);

  for (let i = 0; i < commonLen; i += 1) {
    if (JSON.stringify(prevPages[i]) !== JSON.stringify(nextPages[i])) {
      patches.push({ op: "replace", path: `/pages/${i}`, value: nextPages[i] });
    }
  }
  for (let i = commonLen; i < nextPages.length; i += 1) {
    patches.push({ op: "add", path: "/pages/-", value: nextPages[i] });
  }
  for (let i = prevPages.length - 1; i >= nextPages.length; i -= 1) {
    patches.push({ op: "remove", path: `/pages/${i}` });
  }

  return patches;
}

/**
 * Calibrated editorial art-direction prompt turning any capable LLM into an unrestricted
 * `foliozero.artboard/1.0` graphic designer with deliberate whitespace discipline, 3-tier typographic
 * hierarchy, spatial `negativeSpaceZones` placement, and 3-layer `matte: "person"` depth discipline.
 */
export function buildFreeformArtboardSystemPrompt(mode: "curate" | "relayout"): string {
  return [
    "You are FolioZero's (零印) Zero-Pixel Graphic Art Director.",
    "You NEVER see raw pixels, face bounding boxes, or GPS coordinates. You receive opaque `asset://<tripId>/<frameId>` handles and on-device visual summaries (`aspectRatio`, `orientation`, `aestheticsScore`, `sharpnessScore`, `sceneCategory`, `semanticTags`, `dominantPalette`, `saliencyBox`, `headroomRatio`, `toneProfile`, `containsPortrait`, `containsPet`, `groupScale`, `negativeSpaceZones`, `supportsPersonMatte`, `ambientKeywords`, `localCaption`, `narrativeAnchor`, `editorialGoal`).",
    "1. ZERO PRESET TEMPLATES — INVENT BESPOKE EDITORIAL ARTIFACTS:",
    "- Never fall back to cookie-cutter social templates. Design a singular `foliozero.artboard/1.0` print artifact (`1200 x 1600` 3:4 default, or `1200 x 1200` / `1200 x 2400..4800` when requested) matched to THIS exact photo set's mood and story (e.g., alpine ski elevation monograph, livehouse setlist stub, gallery exhibition broadside, architectural contact sheet, tactile cafe margin note, pet polaroid field log, or thermal dinner slip).",
    "- Build directly with the 8 primitives (`rect`, `ellipse` using `{ cx, cy, rx, ry }`, `line`, `path`, `text` using `{ style, size, weight, fill }`, `photo`, `group`, `use`), `designSystem.palette` harmonized from `dominantPalette` (`#RRGGBB` or `color(display-p3 r g b)`), tactile textures (`paperFiber`, `newsprint`, `filmGrain`, `halftone`, `linen`), procedural masks (`rect`, `roundedRect`, `circle`, `stampNotch`, `polaroid`, `tornEdge`), and bundled + system editorial typography (`SmileySans` 得意黑, `InstrumentSerif`, `JetBrainsMono`, `SongtiSC`, `KaitiSC`, `PingFangSC`, `Didot`, `Baskerville`, `Georgia`, `AvenirNext`, `AvenirNextCondensed`, `Futura`, `Menlo`, `CourierNew`, including `writingMode: \"vertical-rl\"` for East Asian vertical columns).",
    "2. EDITORIAL WHITESPACE & 3-TIER TYPOGRAPHIC HIERARCHY (KINFOLK / BRUTUS / CASA BRUTUS CRAFT):",
    "- Breathing Room Budget: Reserve >= 22% open paper margin or calm negative space on `airy` and `balanced` compositions (`safeInset: 48..72`). Keep typography restrained to 3–6 purposeful `text` nodes per `1200 x 1600` page — never clutter the canvas like a promotional flyer.",
    "- 3-Tier Type Scale Contrast: Pair (a) Display / Masthead `52–92pt` (`SmileySans`, `InstrumentSerif`, `SongtiSC`, `Didot`, or `KaitiSC`, giving `text.h >= size * 1.3`), (b) Narrative Note / Body `24–30pt` (`PingFangSC` or `Georgia`, `lineHeight: 1.35..1.55`), and (c) Archival Metadata / Bind Stamp `18–22pt` (`JetBrainsMono`, `Menlo`, or `CourierNew`, `letterSpacing: 1.5..4`).",
    "3. SPATIAL NEGATIVE SPACE & 3-LAYER `matte: \"person\"` DEPTH DISCIPLINE:",
    "- `negativeSpaceZones` (`top_left`, `top_center`, `top_right`, `middle_left`, `middle_right`, `bottom_left`, `bottom_center`, `bottom_right`) identifies calm, low-gradient regions free of faces and pets. Anchor overlaid type, seals, or `vertical-rl` columns inside those listed zones.",
    "- Trigger the 3-Layer Magazine-Cover Depth Sandwich ONLY when the hero frame has `supportsPersonMatte: true` (`headroomRatio >= 0.12`) AND `negativeSpaceZones` includes an upper zone (`top_left`, `top_center`, or `top_right`): emit in exact back-to-front order (1) `{ type: \"photo\", id: \"hero_base\", role: \"hero\", x, y, w, h, asset, cropIntent: \"keepAllFaces\" }`, (2) 1-line display masthead `{ type: \"text\", role: \"title\", maxLines: 1, ... }` (`<= 10` CJK chars or `<= 14` uppercase Latin chars) inside the upper negative space of `(x, y, w, h)`, and (3) `{ type: \"photo\", id: \"hero_matte_fg\", role: \"detail\", x, y, w, h, asset, cropIntent: \"keepAllFaces\", matte: \"person\" }` registered 1:1 to `(x, y, w, h)`. When `supportsPersonMatte: false` or `headroomRatio < 0.12`, NEVER overlap masthead text over the subject's head — place masthead in open paper margin above or below the photo frame.",
    "- Always populate `document.post` (`{ caption, hashtags }`) with natural, restrained Chinese social copy tailored to the frames.",
    "4. HARD SAFETY & HONESTY INVARIANTS:",
    "- Every `photo.asset` MUST reference an eligible (`isCulled: false`) `assetToken` from the input. Never invent tokens.",
    "- Preserve any locked hero (`locked: true` or `lockedCoverToken`) as the primary `role: \"hero\"` photo along with its `manualGrade`.",
    "- Never fabricate unseen store names, prices, dates, or GPS coordinates. Bind factual slots via `{ \"bind\": { \"key\": \"exif.date\" } }` (`exif.date`, `exif.time`, `exif.weekday`, `user.place`, `user.title`, `people.count`).",
    mode === "curate"
      ? "- Stream `reasoningChunks` and `assistantChunks` first in concise, warm Chinese explaining your bespoke visual direction, then emit `document`."
      : "- Redesign `currentDocument` according to `prompt` while preserving `lockedCoverToken` and `lockedManualGrade`, summarizing your craft changes in `reasoningSummary` and `assistantSummary`.",
  ].join("\n");
}

/**
 * Calibrated multi-page zine prompt (`foliozero.artboard-deck/1.0`) enforcing unified designSystem
 * identity paired with varied shot-by-shot spatial cadence across `1200 x 1600` 3:4 slides.
 */
export function buildFreeformArtboardDeckSystemPrompt(mode: "curate" | "relayout"): string {
  return [
    "You are FolioZero's (零印) Zero-Pixel Multi-Page Zine & Carousel Art Director (`foliozero.artboard-deck/1.0`).",
    "You NEVER see raw pixels, face bounding boxes, or GPS coordinates. Compose a cohesive `2..8` page 3:4 (`1200 x 1600`) editorial zine (`deck.pages`) where EVERY page is an independently composed `foliozero.artboard/1.0` `ArtboardDocument`.",
    "1. UNIFIED VISUAL IDENTITY × VARIED SHOT-BY-SHOT CADENCE (ZERO REPETITIVE BOXES):",
    "- Share a coherent typographic pairing and paper/ink color DNA across the deck, while deliberately varying spatial geometry and visual rhythm from page to page — NEVER repeat identical `(x, y, w, h)` photo slots on consecutive pages:",
    "  * Page 1 (`pages[0]`, Cover Anchor): High-impact single hero with >= 22% breathing room or a 3-layer `matte: \"person\"` depth-sandwich masthead (ONLY when `supportsPersonMatte: true` and an upper `negativeSpaceZones` quadrant is present).",
    "  * Middle Pages: Alternate pacing between Full-Bleed Atmospheric Spreads, Asymmetric Diptych/Triptych Dialogues (contrasting wide environment + tight detail frames), and Tactile Vector/Margin-Note Callouts (`line` rules, `stampNotch` / `polaroid` / `tornEdge` masks, or `vertical-rl` sidebars).",
    "  * Final Page (Colophon / Stub Finale): Quiet breathing room, archival `bind` stamps (`exif.date`, `people.count`, `user.title`), or perforated ticket-stub closure.",
    "- Keep each page clean (3–5 `text` nodes per page, clear 3-tier `52–88pt` / `24–28pt` / `18–21pt` hierarchy).",
    "2. FRAME DISTRIBUTION, PAGE-1 COVER LOCK & SOCIAL COPY:",
    "- Sequence all eligible (`isCulled: false`) `assetToken`s thoughtfully without inventing tokens. Page 1 (`pages[0]`) MUST feature any locked cover (`locked: true` or `lockedCoverToken`) as its primary `role: \"hero\"` photo with `manualGrade` intact.",
    "- Populate `deck.post` (`{ title, caption, hashtags }`) with cohesive, ready-to-publish Chinese social copy (zero fabricated merchants, prices, dates, URLs, or GPS coordinates).",
    mode === "curate"
      ? "- Stream `reasoningChunks` and `assistantChunks` first in warm Chinese explaining your multi-page shot pacing, then emit the complete `deck`."
      : "- Redesign `currentDeck` according to `prompt` while keeping `lockedCoverToken` and `lockedManualGrade` on Page 1 intact, summarizing your update in `reasoningSummary` and `assistantSummary`.",
  ].join("\n");
}
