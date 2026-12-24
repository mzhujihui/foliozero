import { z } from "zod";
import {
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

// MARK: - Acyclic Zod Schemas for Direct LLM Free-Form `foliozero.artboard/1.0` Generation

const FontFamilyEnum = z.enum(ARTBOARD_FONT_FAMILIES);
const FontWeightEnum = z.enum([
  "ultralight",
  "thin",
  "light",
  "regular",
  "medium",
  "semibold",
  "bold",
  "heavy",
  "black",
]);
const MaskShapeEnum = z.enum(ARTBOARD_MASK_SHAPES);
const TextureKindEnum = z.enum(ARTBOARD_TEXTURE_KINDS);
const BindKeyEnum = z.enum(ARTBOARD_BIND_KEYS);
const BlendModeEnum = z.enum(["normal", "multiply", "screen", "overlay", "softLight"]);
const PinEnum = z.enum(["top", "center", "bottom", "scale"]);
const RoleEnum = z.enum([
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
const LineCapEnum = z.enum(["butt", "round", "square"]);
const LineJoinEnum = z.enum(["miter", "round", "bevel"]);

const ShadowSchema = z.object({
  dx: z.number().min(-120).max(120).optional(),
  dy: z.number().min(-120).max(120),
  blur: z.number().min(0).max(160),
  color: z.string().min(1).max(64).optional(),
  opacity: z.number().min(0).max(1).optional(),
});

const NodeTextureSchema = z.object({
  kind: TextureKindEnum,
  intensity: z.number().min(0).max(1),
  scale: z.number().positive().max(16).optional(),
  color: z.string().min(1).max(64).optional(),
  seed: z.number().int().optional(),
});

const RectNodeSchema = z.object({
  type: z.literal("rect"),
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  x: z.number().min(-400).max(1600),
  y: z.number().min(-400).max(5200),
  w: z.number().min(1).max(2000),
  h: z.number().min(1).max(5200),
  r: z.number().min(0).max(600).optional(),
  fill: z.string().min(1).max(64).optional(),
  stroke: z.string().min(1).max(64).optional(),
  strokeWidth: z.number().min(0).max(60).optional(),
  dash: z.array(z.number().positive().max(200)).max(8).optional(),
  shadow: ShadowSchema.optional(),
  texture: NodeTextureSchema.optional(),
});

const EllipseNodeSchema = z.object({
  type: z.literal("ellipse"),
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  cx: z.number().min(-400).max(1600),
  cy: z.number().min(-400).max(5200),
  rx: z.number().min(0.5).max(1600),
  ry: z.number().min(0.5).max(2600),
  fill: z.string().min(1).max(64).optional(),
  stroke: z.string().min(1).max(64).optional(),
  strokeWidth: z.number().min(0).max(60).optional(),
  dash: z.array(z.number().positive().max(200)).max(8).optional(),
  shadow: ShadowSchema.optional(),
});

const LineNodeSchema = z.object({
  type: z.literal("line"),
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  x1: z.number().min(-400).max(1600),
  y1: z.number().min(-400).max(5200),
  x2: z.number().min(-400).max(1600),
  y2: z.number().min(-400).max(5200),
  stroke: z.string().min(1).max(64),
  strokeWidth: z.number().min(0.5).max(60).optional(),
  dash: z.array(z.number().positive().max(200)).max(8).optional(),
  cap: LineCapEnum.optional(),
});

const PathNodeSchema = z.object({
  type: z.literal("path"),
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  d: z.string().min(3).max(8000),
  fill: z.string().min(1).max(64).optional(),
  stroke: z.string().min(1).max(64).optional(),
  strokeWidth: z.number().min(0).max(60).optional(),
  dash: z.array(z.number().positive().max(200)).max(8).optional(),
  shadow: ShadowSchema.optional(),
  fillRule: z.enum(["nonzero", "evenodd"]).optional(),
  cap: LineCapEnum.optional(),
  join: LineJoinEnum.optional(),
  texture: NodeTextureSchema.optional(),
});

const TextBadgeSchema = z.object({
  fill: z.string().min(1).max(64),
  stroke: z.string().min(1).max(64).optional(),
  strokeWidth: z.number().min(0).max(20).optional(),
  padX: z.number().min(0).max(80).optional(),
  padY: z.number().min(0).max(60).optional(),
  radius: z.number().min(0).max(80).optional(),
});

const TextNodeSchema = z.object({
  type: z.literal("text"),
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  x: z.number().min(-400).max(1600),
  y: z.number().min(-400).max(5200),
  w: z.number().min(16).max(1200),
  h: z.number().min(16).max(2400),
  text: z.string().min(1).max(320),
  style: z.string().min(1).max(48),
  fill: z.string().min(1).max(64).optional(),
  size: z.number().min(8).max(360).optional(),
  weight: FontWeightEnum.optional(),
  letterSpacing: z.number().min(-10).max(60).optional(),
  lineHeight: z.number().min(0.6).max(4.0).optional(),
  align: z.enum(["start", "center", "end", "justify"]).optional(),
  vAlign: z.enum(["top", "middle", "bottom"]).optional(),
  writingMode: z.enum(["horizontal-tb", "vertical-rl"]).optional(),
  maxLines: z.number().int().min(1).max(30).optional(),
  minScale: z.number().min(0.35).max(1.0).optional(),
  stroke: z
    .object({
      color: z.string().min(1).max(64),
      width: z.number().min(0).max(24),
    })
    .optional(),
  badge: TextBadgeSchema.optional(),
  shadow: ShadowSchema.optional(),
  bind: z
    .object({
      key: BindKeyEnum,
      format: z.string().min(1).max(32).optional(),
    })
    .optional(),
});

const PhotoMaskSchema = z.object({
  shape: MaskShapeEnum,
  radius: z.number().min(0).max(600).optional(),
  notch: z.number().min(2).max(60).optional(),
  step: z.number().min(6).max(120).optional(),
  border: z.number().min(0).max(160).optional(),
  bottom: z.number().min(0).max(280).optional(),
  frameFill: z.string().min(1).max(64).optional(),
  amplitude: z.number().min(1).max(60).optional(),
  seed: z.number().int().optional(),
  edges: z.array(z.enum(["top", "right", "bottom", "left"])).max(4).optional(),
});

const PhotoGradeSchema = z.object({
  exposure: z.number().min(-1.5).max(1.5).optional(),
  temperature: z.number().min(-1500).max(1500).optional(),
  tint: z.number().min(-100).max(100).optional(),
  saturation: z.number().min(0).max(2).optional(),
  contrast: z.number().min(0.5).max(1.8).optional(),
  fade: z.number().min(0).max(0.5).optional(),
});

const PhotoNodeSchema = z.object({
  type: z.literal("photo"),
  id: z.string().min(1).max(80).optional(),
  role: RoleEnum.optional(),
  rotate: z.number().min(-45).max(45).optional(),
  pin: PinEnum.optional(),
  x: z.number().min(-400).max(1600),
  y: z.number().min(-400).max(5200),
  w: z.number().min(40).max(1400),
  h: z.number().min(40).max(3600),
  asset: z.string().min(1).max(120),
  mask: PhotoMaskSchema.optional(),
  cropIntent: z.enum(["keepAllFaces", "salientCenter", "fill"]),
  focus: z
    .object({
      x: z.number().min(0).max(1),
      y: z.number().min(0).max(1),
    })
    .optional(),
  zoom: z.number().min(1.0).max(2.5).optional(),
  grade: PhotoGradeSchema.optional(),
  matte: z.enum(["none", "person"]).optional(),
  stroke: z.string().min(1).max(64).optional(),
  strokeWidth: z.number().min(0).max(40).optional(),
  shadow: ShadowSchema.optional(),
});

const UseNodeSchema = z.object({
  type: z.literal("use"),
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  symbol: z.string().min(1).max(48),
  x: z.number().min(-400).max(1600),
  y: z.number().min(-400).max(5200),
  scale: z.number().min(0.1).max(8).optional(),
  color: z.string().min(1).max(64).optional(),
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
    id: z.string().min(1).max(80).optional(),
    opacity: z.number().min(0).max(1).optional(),
    blend: BlendModeEnum.optional(),
    rotate: z.number().min(-360).max(360).optional(),
    pin: PinEnum.optional(),
    role: RoleEnum.optional(),
    x: z.number().optional(),
    y: z.number().optional(),
    scale: z.number().min(0.1).max(8).optional(),
    shadow: ShadowSchema.optional(),
    clip: z.string().min(3).max(4000).optional(),
    children: z.array(SymbolLeafNodeSchema).min(1).max(40),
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
  id: z.string().min(1).max(80).optional(),
  opacity: z.number().min(0).max(1).optional(),
  blend: BlendModeEnum.optional(),
  rotate: z.number().min(-360).max(360).optional(),
  pin: PinEnum.optional(),
  role: RoleEnum.optional(),
  x: z.number().optional(),
  y: z.number().optional(),
  scale: z.number().min(0.1).max(8).optional(),
  shadow: ShadowSchema.optional(),
  clip: z.string().min(3).max(4000).optional(),
  children: z.array(CanvasLeafNodeSchema).min(1).max(60),
});

export const FreeformArtboardNodeSchema = z.union([CanvasLeafNodeSchema, GroupNodeSchema]);

const FontStyleSchema = z.object({
  family: FontFamilyEnum,
  weight: FontWeightEnum.optional(),
  italic: z.boolean().optional(),
  size: z.number().min(8).max(360),
  letterSpacing: z.number().min(-10).max(60).optional(),
  lineHeight: z.number().min(0.6).max(4.0).optional(),
  fill: z.string().min(1).max(64).optional(),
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
        offset: z.number().min(0).max(1),
        color: z.string().min(1).max(64),
        opacity: z.number().min(0).max(1).optional(),
      }),
    )
    .min(2)
    .max(8),
});

const CanvasTextureSchema = z.object({
  kind: TextureKindEnum,
  intensity: z.number().min(0).max(1),
  scale: z.number().positive().max(16).optional(),
  color: z.string().min(1).max(64).optional(),
  seed: z.number().int().optional(),
  layer: z.enum(["under", "over"]),
});

/**
 * Full free-form `foliozero.artboard/1.0` document authored directly by the LLM —
 * ZERO preset scene enums; 100% open spatial composition, custom palettes, typography & vector craft.
 */
export const FreeformArtboardDocumentSchema = z.object({
  schema: z.literal(ARTBOARD_SCHEMA_ID),
  id: z.string().min(1).max(80),
  direction: z.object({
    title: z.string().min(1).max(80),
    concept: z.string().min(1).max(200),
    voice: z.string().min(1).max(80),
    why: z.string().min(1).max(260),
    axes: z.object({
      layout: z.string().min(1).max(80),
      palette: z.string().min(1).max(80),
      type: z.string().min(1).max(80),
      material: z.string().min(1).max(80),
      density: z.enum(["airy", "balanced", "dense"]),
      voice: z.string().min(1).max(80),
    }),
  }),
  canvas: z.object({
    width: z.literal(1200),
    height: z.number().min(1200).max(4800),
    publishMode: z.enum(["carousel34", "grid11", "long"]),
    background: z.string().min(1).max(64),
    safeInset: z.number().min(0).max(240).optional(),
  }),
  designSystem: z.object({
    palette: z.record(z.string(), z.string().min(1).max(64)),
    gradients: z.record(z.string(), GradientSchema).optional(),
    fonts: z.record(z.string(), FontStyleSchema),
    symbols: z.record(z.string(), SymbolNodeSchema).optional(),
    textures: z.array(CanvasTextureSchema).max(4).optional(),
  }),
  nodes: z.array(FreeformArtboardNodeSchema).min(1).max(220),
  post: z
    .object({
      caption: z.string().min(1).max(240),
      hashtags: z.array(z.string().min(1).max(32)).max(8).optional(),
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
  title: z.string().min(1).max(60).optional(),
  caption: z.string().min(1).max(320),
  hashtags: z.array(z.string().min(1).max(32)).max(8).optional(),
});

export const FreeformArtboardDeckDocumentSchema = z.object({
  schema: z.literal(ARTBOARD_DECK_SCHEMA_ID),
  id: z.string().min(1).max(80),
  title: z.string().min(1).max(80),
  concept: z.string().min(1).max(220),
  pages: z.array(FreeformArtboardDocumentSchema).min(1).max(12),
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

// MARK: - Weight Normalization, Matte Sandwich Sync, Asset/Lock Enforcement & RFC 6902 Diffing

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

function resolveNearestValidWeight(family: string, requestedWeight?: string): string {
  const allowed =
    (ARTBOARD_FONT_WEIGHT_MATRIX as Record<string, readonly string[]>)[family] ?? ["regular"];
  const target = requestedWeight ?? "regular";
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

function mapManualGrade(grade?: ManualGrade): Record<string, number> | undefined {
  if (!grade) return undefined;
  return {
    temperature: grade.tempDeltaK,
    contrast: Number((1 + grade.contrast).toFixed(3)),
    fade: Number(grade.fade.toFixed(3)),
    ...(grade.exposureEv !== undefined ? { exposure: Number(grade.exposureEv.toFixed(3)) } : {}),
  };
}

/**
 * Normalizes minor font-weight aliases in an LLM-generated free-form ArtboardDocument,
 * aligns `matte: "person"` foreground depth-sandwich layers 1:1 with their base photo,
 * verifies every photo asset belongs to eligible frames, enforces locked hero & manualGrade protection,
 * checks PrivacyFirewall text safety, and validates against `spec/artboard.v1.schema.json`.
 */
export function normalizeAndVerifyFreeformArtboard(
  rawDoc: Record<string, unknown>,
  payload: PrivacyPayload,
  lockedCover?: { assetToken: string; record: LockedAssetRecord } | null,
): { document: Record<string, unknown>; heroAssetToken: string } {
  const doc = structuredClone(rawDoc) as Record<string, any>;
  const eligibleFrames = payload.frames.filter((f) => !f.isCulled);
  const eligibleByToken = new Map<string, SemanticFrame>(
    eligibleFrames.map((f) => [f.assetToken, f]),
  );

  if (eligibleByToken.size === 0) {
    throw new Error("NO_ELIGIBLE_FRAMES_FOR_ARTBOARD");
  }

  // 1. Normalize font weights against CoreText / spec weight matrix so LLM typography never trips over weight aliases
  const fontFamiliesByStyle = new Map<string, string>();
  if (doc.designSystem && typeof doc.designSystem.fonts === "object" && doc.designSystem.fonts) {
    for (const [styleKey, fontDef] of Object.entries<any>(doc.designSystem.fonts)) {
      if (fontDef && typeof fontDef.family === "string") {
        fontFamiliesByStyle.set(styleKey, fontDef.family);
        if (fontDef.weight !== undefined) {
          fontDef.weight = resolveNearestValidWeight(fontDef.family, fontDef.weight);
        } else {
          fontDef.weight = resolveNearestValidWeight(fontDef.family, "regular");
        }
      }
    }
  }

  // 2. Walk nodes to verify photo tokens, arm portrait face-safe crop, and normalize inline text weight overrides
  const photoNodes: Array<Record<string, any>> = [];
  const walkNodes = (list: unknown[]) => {
    for (const item of list) {
      if (!item || typeof item !== "object") continue;
      const node = item as Record<string, any>;
      if (node.type === "photo") {
        const frame = eligibleByToken.get(node.asset);
        if (!frame) {
          throw new Error(`INVALID_ASSET_TOKEN:${String(node.asset)}`);
        }
        if (frame.containsPortrait) {
          node.cropIntent = "keepAllFaces";
        }
        const frameGrade = mapManualGrade(frame.manualGrade);
        if (frameGrade && !node.grade) {
          node.grade = frameGrade;
        }
        photoNodes.push(node);
      } else if (node.type === "text") {
        const fam = fontFamiliesByStyle.get(node.style);
        if (fam && typeof node.weight === "string") {
          node.weight = resolveNearestValidWeight(fam, node.weight);
        }
      } else if (node.type === "group" && Array.isArray(node.children)) {
        walkNodes(node.children);
      }
    }
  };

  if (Array.isArray(doc.nodes)) {
    walkNodes(doc.nodes);
  }
  if (doc.designSystem?.symbols && typeof doc.designSystem.symbols === "object") {
    walkNodes(Object.values(doc.designSystem.symbols));
  }

  if (photoNodes.length === 0) {
    throw new Error("ARTBOARD_MISSING_PHOTO_NODE");
  }

  // 3. Enforce locked hero & manualGrade preservation (preferring base non-matte hero node)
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
      // Keep any `matte: "person"` foreground overlay of the hero slot synchronized with the locked hero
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

  // 3b. Register `matte: "person"` foreground overlays 1:1 with their base photo geometry & grade,
  //     and drop redundant `matte: "person"` overlays if the underlying frame has neither portrait nor person-matte support.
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
        const canMatte = Boolean(frame?.supportsPersonMatte || frame?.containsPortrait);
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

  // 4. Privacy & binary/GPS smuggling firewall check on generated document
  const forbidden = containsForbiddenBinaryOrGps(doc);
  if (forbidden) {
    throw new Error(`${forbidden.code}:${forbidden.detail}`);
  }

  // 5. Machine-verifiable `spec/artboard.v1.schema.json` check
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
 * - Enforces `lockedCover` & `manualGrade` on Page 1 (`pages[0]`)
 * - Normalizes font weights, `matte: "person"` registration, and `manualGrade` on every page
 * - Ensures unique page IDs across `1..12` pages and validates against `validateArtboardDeck`
 */
export function normalizeAndVerifyFreeformArtboardDeck(
  rawDeck: Record<string, unknown>,
  payload: PrivacyPayload,
  lockedCover?: { assetToken: string; record: LockedAssetRecord } | null,
): { deck: Record<string, unknown>; coverAssetToken: string; pageCount: number } {
  const deck = structuredClone(rawDeck) as Record<string, any>;
  deck.schema = ARTBOARD_DECK_SCHEMA_ID;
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
    const rawPage = deck.pages[i] as Record<string, any>;
    let candidateId =
      typeof rawPage?.id === "string" && rawPage.id.trim().length > 0
        ? rawPage.id.trim()
        : `${String(deck.id ?? payload.tripId)}_p${i + 1}`;
    if (seenIds.has(candidateId)) {
      candidateId = `${candidateId}_p${i + 1}`;
    }
    seenIds.add(candidateId);
    rawPage.id = candidateId;

    const verifiedPage = normalizeAndVerifyFreeformArtboard(
      rawPage,
      payload,
      i === 0 ? lockedCover : null,
    );
    if (i === 0) {
      coverAssetToken = verifiedPage.heroAssetToken;
    }
    verifiedPages.push(verifiedPage.document);
  }

  deck.pages = verifiedPages;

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
 * System prompt turning any capable LLM into an unrestricted `foliozero.artboard/1.0` graphic art director
 * with spatial `negativeSpaceZones` awareness, `matte: "person"` 3D cover depth layering, and bespoke `post` copy.
 */
export function buildFreeformArtboardSystemPrompt(mode: "curate" | "relayout"): string {
  return [
    "You are FolioZero's (零印) Zero-Pixel Graphic Art Director.",
    "You NEVER see raw pixels, face bounding boxes, or GPS coordinates. You receive opaque `asset://<tripId>/<frameId>` handles and on-device visual summaries (`aspectRatio`, `orientation`, `aestheticsScore`, `sharpnessScore`, `sceneCategory`, `semanticTags`, `dominantPalette`, `saliencyBox`, `toneProfile`, `containsPortrait`, `containsPet`, `groupScale`, `negativeSpaceZones`, `supportsPersonMatte`, `ambientKeywords`, `localCaption`, `narrativeAnchor`, `editorialGoal`).",
    "CRITICAL DESIGN PHILOSOPHY — NO PRESET TEMPLATES:",
    "- Do NOT squeeze photos into generic preset templates. Invent a bespoke graphic composition (`foliozero.artboard/1.0` `document`) tailored to THIS exact photo set, visual mood, aspect ratios, and user intent (e.g., alpine ski elevation card, livehouse gig stub, gallery exhibition broadside, architectural monograph, newborn milestone sheet, cafe afternoon margin note, street zine, pet observation polaroid, or dinner slip).",
    "- Compose directly on a `1200 x 1600` (3:4) canvas using the 8 primitives (`rect`, `ellipse`, `line`, `path`, `text`, `photo`, `group`, `use`), custom `designSystem.palette` derived from `dominantPalette`, textures (`paperFiber`, `newsprint`, `filmGrain`, `halftone`, `linen`), procedural masks (`rect`, `roundedRect`, `circle`, `stampNotch`, `polaroid`, `tornEdge`), and rich typography (`SongtiSC`, `KaitiSC`, `PingFangSC`, `Didot`, `Baskerville`, `Georgia`, `AvenirNext`, `Futura`, `Menlo`, etc., including `writingMode: \"vertical-rl\"` for vertical Chinese columns).",
    "SPATIAL & 3D DEPTH CRAFT (USE ON-DEVICE SPATIAL SIGNALS):",
    "- `negativeSpaceZones` (`top_left`, `top_center`, `top_right`, `middle_left`, `middle_right`, `bottom_left`, `bottom_center`, `bottom_right`) tells you which quadrants of a photo are calm, low-texture sky/wall/surface free of subjects. Place overlaid headlines, stamps, or vertical titles directly in those negative-space zones!",
    "- MAGAZINE-COVER 3D PERSON-MATTE DEPTH SANDWICH (`supportsPersonMatte: true`): When the hero frame has `supportsPersonMatte: true`, you can create Vogue/Brutus-grade depth where the person's head/shoulder naturally overlaps behind-subject display type! Emit 3 ordered layers: (1) base `{ type: \"photo\", id: \"hero_base\", role: \"hero\", x, y, w, h, asset, cropIntent: \"keepAllFaces\" }`, (2) bold masthead `{ type: \"text\", role: \"headline\", ... }` placed across the upper negative space of `(x, y, w, h)`, and (3) foreground cutout `{ type: \"photo\", id: \"hero_matte_fg\", role: \"detail\", x, y, w, h, asset, cropIntent: \"keepAllFaces\", matte: \"person\" }` at the EXACT same `(x, y, w, h)`.",
    "- Always populate `document.post` (`{ caption, hashtags }`) with crisp, restrained, ready-to-share Chinese social copy tailored to this photo set so the export card delivers bespoke copy directly.",
    "STRICT SAFETY & HONESTY INVARIANTS:",
    "- Every `photo.asset` MUST match an eligible (`isCulled: false`) `assetToken` from the input. Never invent asset tokens.",
    "- If a frame is locked (`locked: true` or `lockedCoverToken`), you MUST keep it as the primary `role: \"hero\"` photo and preserve its `manualGrade`.",
    "- NEVER fabricate unseen store names, fake prices, fake GPS locations, or fake dates. Use `{ \"bind\": { \"key\": \"exif.date\" } }` or `\"user.title\"` (`bind` keys: `exif.date`, `exif.time`, `exif.weekday`, `user.place`, `user.title`, `people.count`) for factual slots.",
    mode === "curate"
      ? "- Stream `reasoningChunks` and `assistantChunks` first in concise, warm Chinese explaining your bespoke visual concept, then emit the complete `document`."
      : "- Redesign the provided `currentDocument` according to `prompt` while keeping `lockedCoverToken` and `lockedManualGrade` intact, and summarize your design change in `reasoningSummary` and `assistantSummary` in concise Chinese.",
  ].join("\n");
}

/**
 * System prompt for multi-page `foliozero.artboard-deck/1.0` zine carousels (Tab 2 小红书 3:4 多页刊).
 */
export function buildFreeformArtboardDeckSystemPrompt(mode: "curate" | "relayout"): string {
  return [
    "You are FolioZero's (零印) Zero-Pixel Multi-Page Zine & Carousel Art Director (`foliozero.artboard-deck/1.0`).",
    "You NEVER see raw pixels, face boxes, or GPS coordinates. You compose a cohesive multi-page 3:4 (`1200 x 1600`) visual zine (`deck.pages`, 2 to 8 pages depending on frame count) where EVERY page is a full `foliozero.artboard/1.0` `ArtboardDocument`.",
    "MULTI-PAGE EDITORIAL PACING — NO REPETITIVE SLIDE TEMPLATES:",
    "- Keep a unified `designSystem` visual language (palette & typography pairing) across the deck, while giving EACH page a distinct spatial rhythm: e.g. Page 1 bold cover (using the 3-layer `matte: \"person\"` depth sandwich when `supportsPersonMatte: true` and placing mastheads inside `negativeSpaceZones`), middle pages alternating full-bleed moments, asymmetric diptychs/triptychs, or detail callouts with vector rules/stamps, and a final quiet colophon/ticket-stub page.",
    "- Distribute all eligible (`isCulled: false`) `assetToken`s thoughtfully across the pages. Page 1 (`pages[0]`) MUST feature any locked cover (`locked: true` or `lockedCoverToken`) as its primary `role: \"hero\"` photo with `manualGrade` preserved.",
    "- Populate `deck.post` (`{ title, caption, hashtags }`) with cohesive Xiaohongshu/social copy & tags tailored to the story (zero fabricated store names, prices, or dates; use `bind` keys for dates/titles on canvas).",
    mode === "curate"
      ? "- Stream `reasoningChunks` and `assistantChunks` first in warm Chinese explaining your multi-page storyboard pacing, then emit the complete `deck`."
      : "- Redesign `currentDeck` according to `prompt` while keeping `lockedCoverToken` and `lockedManualGrade` on Page 1 intact, and summarize your update in `reasoningSummary` and `assistantSummary`.",
  ].join("\n");
}
