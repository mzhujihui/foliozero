import { z } from "zod";
import { validateArtboardDocument } from "../../../scripts/checks/validate-spec.mjs";
import { ARTBOARD_SCHEMA_ID } from "./catalog.js";
import type { ManualGrade, PrivacyPayload, SemanticFrame } from "./privacy-firewall.js";
import type {
  ArtboardArchetype,
  ArtboardPaperTheme,
  JsonPatchOp,
  LockedAssetRecord,
} from "./protocol.js";

export const ArtboardArchetypeSchema = z.enum([
  "thisMoment",
  "diningReceipt",
  "petJournal",
  "outingTicket",
  "fromStart",
  "magazinePage",
]);

export const ArtboardPaperThemeSchema = z.enum([
  "warmWashi",
  "creamNewsprint",
  "nightInk",
]);

export const ArtboardPlanSchema = z.object({
  emptyState: z.boolean(),
  emptyReason: z.string().max(240).optional(),
  archetype: ArtboardArchetypeSchema,
  paperTheme: ArtboardPaperThemeSchema,
  heroAssetToken: z.string().nullable(),
  headline: z.string().min(1).max(48),
  kicker: z.string().min(1).max(48),
  deckNote: z.string().min(1).max(140),
  stampText: z.string().min(1).max(16).optional(),
  postCaption: z.string().min(1).max(200),
  hashtags: z.array(z.string().min(1).max(24)).min(1).max(5),
  reasoningChunks: z.array(z.string().min(1).max(260)).min(1).max(4),
  assistantChunks: z.array(z.string().min(1).max(240)).min(1).max(4),
});

export type ArtboardPlan = z.infer<typeof ArtboardPlanSchema>;

export const ArtboardRelayoutPlanSchema = z.object({
  archetype: ArtboardArchetypeSchema,
  paperTheme: ArtboardPaperThemeSchema,
  headline: z.string().min(1).max(48),
  kicker: z.string().min(1).max(48),
  deckNote: z.string().min(1).max(140),
  stampText: z.string().min(1).max(16).optional(),
  reasoningSummary: z.string().min(1).max(260),
  assistantSummary: z.string().min(1).max(240),
});

export type ArtboardRelayoutPlan = z.infer<typeof ArtboardRelayoutPlanSchema>;

const DINING_KEYWORDS = [
  "food",
  "meal",
  "dinner",
  "lunch",
  "breakfast",
  "cafe",
  "coffee",
  "drink",
  "beverage",
  "restaurant",
  "hotpot",
  "tableware",
  "dish",
  "dessert",
  "bakery",
  "火锅",
  "聚餐",
  "咖啡",
  "美食",
  "甜品",
  "晚餐",
];

const PET_KEYWORDS = [
  "dog",
  "cat",
  "pet",
  "puppy",
  "kitten",
  "canine",
  "feline",
  "animal",
  "corgi",
  "retriever",
  "小狗",
  "猫咪",
  "萌宠",
  "毛孩子",
];

const OUTING_KEYWORDS = [
  "park",
  "amusement",
  "museum",
  "gallery",
  "architecture",
  "landmark",
  "temple",
  "shrine",
  "alley",
  "street",
  "garden",
  "exhibition",
  "beach",
  "mountain",
  "游乐园",
  "展览",
  "散步",
  "打卡",
  "建筑",
  "美术馆",
];

export function inferArtboardArchetype(payload: PrivacyPayload): ArtboardArchetype {
  const eligible = payload.frames.filter((f) => !f.isCulled);
  if (eligible.length === 0) return "thisMoment";

  const bag = [
    payload.narrativeAnchor ?? "",
    payload.editorialGoal ?? "",
    ...eligible.flatMap((f) => [
      ...f.semanticTags,
      ...(f.ambientKeywords ?? []),
      f.localCaption ?? "",
    ]),
  ]
    .join(" ")
    .toLowerCase();

  const matchesAny = (list: string[]) => list.some((kw) => bag.includes(kw));
  if (matchesAny(PET_KEYWORDS)) return "petJournal";
  if (matchesAny(DINING_KEYWORDS)) return "diningReceipt";
  if (matchesAny(OUTING_KEYWORDS)) {
    return eligible.length >= 2 ? "outingTicket" : "magazinePage";
  }
  if (eligible.length >= 4) return "fromStart";
  if (eligible.length >= 2) return "magazinePage";
  return "thisMoment";
}

export function inferPaperTheme(payload: PrivacyPayload, archetype: ArtboardArchetype): ArtboardPaperTheme {
  const eligible = payload.frames.filter((f) => !f.isCulled);
  const nightCount = eligible.filter(
    (f) => f.sceneCategory === "night_scene" || f.toneProfile?.keyMood === "low_key",
  ).length;
  if (nightCount > eligible.length / 2 && archetype !== "diningReceipt") {
    return "nightInk";
  }
  if (archetype === "diningReceipt" || archetype === "magazinePage") {
    return "creamNewsprint";
  }
  return "warmWashi";
}

export function detectRequestedArtboardArchetype(
  prompt: string,
  fallback: ArtboardArchetype,
): { archetype: ArtboardArchetype; paperTheme?: ArtboardPaperTheme } {
  const p = prompt.toLowerCase();
  let paperTheme: ArtboardPaperTheme | undefined;
  if (p.includes("夜") || p.includes("暗调") || p.includes("night") || p.includes("dark")) {
    paperTheme = "nightInk";
  } else if (p.includes("报") || p.includes("newsprint") || p.includes("奶油")) {
    paperTheme = "creamNewsprint";
  } else if (p.includes("和纸") || p.includes("暖") || p.includes("washi")) {
    paperTheme = "warmWashi";
  }

  if (p.includes("小票") || p.includes("receipt") || p.includes("清单")) {
    return { archetype: "diningReceipt", paperTheme };
  }
  if (p.includes("萌宠") || p.includes("拍立得") || p.includes("pet") || p.includes("手账")) {
    return { archetype: "petJournal", paperTheme };
  }
  if (p.includes("打卡") || p.includes("票根") || p.includes("副券") || p.includes("ticket")) {
    return { archetype: "outingTicket", paperTheme };
  }
  if (p.includes("从头") || p.includes("时间线") || p.includes("timeline") || p.includes("sequence")) {
    return { archetype: "fromStart", paperTheme };
  }
  if (p.includes("画刊") || p.includes("杂志") || p.includes("magazine")) {
    return { archetype: "magazinePage", paperTheme };
  }
  if (p.includes("这一刻") || p.includes("留白") || p.includes("极简") || p.includes("minimal")) {
    return { archetype: "thisMoment", paperTheme };
  }
  const nextCycle: Record<ArtboardArchetype, ArtboardArchetype> = {
    thisMoment: "magazinePage",
    magazinePage: "outingTicket",
    outingTicket: "diningReceipt",
    diningReceipt: "petJournal",
    petJournal: "fromStart",
    fromStart: "thisMoment",
  };
  return { archetype: nextCycle[fallback], paperTheme };
}

function selectRankedFrames(
  eligible: SemanticFrame[],
  preferredHeroToken: string | null,
  lockedHeroToken: string | null,
): SemanticFrame[] {
  const heroToken = lockedHeroToken ?? preferredHeroToken;
  const sorted = [...eligible].sort((a, b) => {
    if (heroToken) {
      if (a.assetToken === heroToken && b.assetToken !== heroToken) return -1;
      if (b.assetToken === heroToken && a.assetToken !== heroToken) return 1;
    }
    if (a.locked && !b.locked) return -1;
    if (b.locked && !a.locked) return 1;
    const scoreA = a.aestheticsScore * 0.7 + a.sharpnessScore * 0.3;
    const scoreB = b.aestheticsScore * 0.7 + b.sharpnessScore * 0.3;
    if (scoreB !== scoreA) return scoreB - scoreA;
    return a.assetToken.localeCompare(b.assetToken);
  });
  return sorted;
}

function mapManualGradeToArtboardGrade(grade?: ManualGrade): Record<string, number> | undefined {
  if (!grade) return undefined;
  return {
    temperature: grade.tempDeltaK,
    contrast: Number((1 + grade.contrast).toFixed(3)),
    fade: Number(grade.fade.toFixed(3)),
    ...(grade.exposureEv !== undefined ? { exposure: Number(grade.exposureEv.toFixed(3)) } : {}),
  };
}

function buildPalette(theme: ArtboardPaperTheme, dominantHex?: string) {
  const accentFallback =
    dominantHex && /^#[0-9A-Fa-f]{6}$/.test(dominantHex) ? dominantHex : "#B84A39";
  if (theme === "nightInk") {
    return {
      bg: "#17181A",
      paper: "#222428",
      ink: "#F3EFE6",
      muted: "#A6A095",
      rule: "#3B3E45",
      accent: "color(display-p3 0.88 0.66 0.38)",
      swatch: accentFallback,
    };
  }
  if (theme === "creamNewsprint") {
    return {
      bg: "#EDE7DC",
      paper: "#F7F4EC",
      ink: "#23211E",
      muted: "#6E685F",
      rule: "#D6CEC0",
      accent: "color(display-p3 0.78 0.20 0.16)",
      swatch: accentFallback,
    };
  }
  return {
    bg: "#F3EEE4",
    paper: "#FBF8F2",
    ink: "#262320",
    muted: "#746C61",
    rule: "#DFD7C8",
    accent: "color(display-p3 0.76 0.28 0.20)",
    swatch: accentFallback,
  };
}

function buildReceiptZigzagPath(left: number, right: number, top: number, bottom: number, step = 24): string {
  const parts: string[] = [`M${left} ${top}`];
  for (let x = left + step; x <= right; x += step) {
    const y = ((x - left) / step) % 2 === 1 ? top + 12 : top;
    parts.push(`L${x} ${y}`);
  }
  parts.push(`L${right} ${bottom}`);
  for (let x = right - step; x >= left; x -= step) {
    const y = ((right - x) / step) % 2 === 1 ? bottom + 12 : bottom;
    parts.push(`L${x} ${y}`);
  }
  parts.push("Z");
  return parts.join(" ");
}

function honestObservedClues(frames: SemanticFrame[], maxItems = 4): Array<{ label: string; meta: string }> {
  const items: Array<{ label: string; meta: string }> = [];
  const seen = new Set<string>();
  for (const frame of frames) {
    const rawClue =
      frame.ambientKeywords?.[0] ??
      frame.localCaption?.slice(0, 14) ??
      frame.semanticTags[0] ??
      frame.relativeStopLabel;
    const label = rawClue.trim();
    if (!label || seen.has(label.toLowerCase())) continue;
    seen.add(label.toLowerCase());
    items.push({
      label,
      meta: frame.capturedTimeBucket,
    });
    if (items.length >= maxItems) break;
  }
  return items;
}

export interface ProjectedArtboardResult {
  emptyState: boolean;
  coverAssetToken: string | null;
  archetype: ArtboardArchetype;
  paperTheme: ArtboardPaperTheme;
  document: Record<string, unknown> | null;
}

export function projectArtboardDocument(
  payload: PrivacyPayload,
  plan: ArtboardPlan,
  lockedCover?: { assetToken: string; record: LockedAssetRecord } | null,
): ProjectedArtboardResult {
  const eligible = payload.frames.filter((f) => !f.isCulled);
  if (plan.emptyState || eligible.length === 0) {
    return {
      emptyState: true,
      coverAssetToken: null,
      archetype: plan.archetype,
      paperTheme: plan.paperTheme,
      document: null,
    };
  }

  const ranked = selectRankedFrames(
    eligible,
    plan.heroAssetToken,
    lockedCover?.assetToken ?? null,
  );
  const hero = ranked[0]!;
  const support = ranked[1] ?? null;
  const third = ranked[2] ?? null;

  const heroGrade =
    lockedCover && lockedCover.assetToken === hero.assetToken
      ? mapManualGradeToArtboardGrade(lockedCover.record.manualGrade ?? hero.manualGrade)
      : mapManualGradeToArtboardGrade(hero.manualGrade);

  const palette = buildPalette(plan.paperTheme, hero.dominantPalette[0]);
  const cropFor = (f: SemanticFrame) => (f.containsPortrait ? "keepAllFaces" : "salientCenter");

  const fonts = {
    headline: {
      family: plan.archetype === "petJournal" ? "KaitiSC" : "SongtiSC",
      weight: "bold",
      size: 58,
      letterSpacing: 3,
      fill: "ink",
    },
    sansBold: {
      family: "PingFangSC",
      weight: "semibold",
      size: 32,
      letterSpacing: 1,
      fill: "ink",
    },
    body: {
      family: "PingFangSC",
      weight: "regular",
      size: 26,
      lineHeight: 1.35,
      fill: "muted",
    },
    mono: {
      family: "Menlo",
      weight: "regular",
      size: 21,
      letterSpacing: 2,
      fill: "muted",
    },
    stamp: {
      family: "KaitiSC",
      weight: "bold",
      size: 34,
      fill: "accent",
    },
    mast: {
      family: "Didot",
      weight: "bold",
      size: 34,
      letterSpacing: 6,
      fill: "ink",
    },
  };

  const symbols: Record<string, unknown> = {
    seal: {
      type: "group",
      children: [
        {
          type: "ellipse",
          cx: 0,
          cy: 0,
          rx: 68,
          ry: 68,
          stroke: "accent",
          strokeWidth: 4,
          fill: "none",
        },
        {
          type: "ellipse",
          cx: 0,
          cy: 0,
          rx: 58,
          ry: 58,
          stroke: "accent",
          strokeWidth: 1.5,
          fill: "none",
          dash: [4, 4],
        },
        {
          type: "text",
          x: -54,
          y: -22,
          w: 108,
          h: 44,
          text: plan.stampText ?? "零印记",
          style: "stamp",
          align: "center",
          role: "decor",
        },
      ],
    },
    tape: {
      type: "rect",
      x: -78,
      y: -18,
      w: 156,
      h: 36,
      r: 3,
      fill: "currentColor",
      opacity: 0.72,
    },
  };

  const nodes: Array<Record<string, unknown>> = [];

  if (plan.archetype === "diningReceipt") {
    const clues = honestObservedClues(ranked, 4);
    nodes.push(
      {
        type: "path",
        id: "receipt_sheet",
        d: buildReceiptZigzagPath(156, 1044, 68, 1516, 24),
        fill: "paper",
        shadow: { dx: 0, dy: 18, blur: 36, color: "#000000", opacity: 0.18 },
        texture: { kind: "paperFiber", intensity: 0.28, seed: 7 },
      },
      {
        type: "text",
        id: "kicker",
        x: 216,
        y: 112,
        w: 768,
        h: 32,
        text: plan.kicker,
        style: "mono",
        align: "center",
        role: "label",
      },
      {
        type: "text",
        id: "headline",
        x: 216,
        y: 152,
        w: 768,
        h: 78,
        text: plan.headline,
        style: "headline",
        align: "center",
        role: "headline",
        bind: { key: "user.title" },
      },
      {
        type: "line",
        x1: 216,
        y1: 248,
        x2: 984,
        y2: 248,
        stroke: "rule",
        strokeWidth: 2,
        dash: [10, 8],
      },
      {
        type: "photo",
        id: "hero_photo",
        role: "hero",
        asset: hero.assetToken,
        x: 216,
        y: 272,
        w: 768,
        h: support ? 480 : 680,
        cropIntent: cropFor(hero),
        mask: { shape: "roundedRect", radius: 8 },
        ...(heroGrade ? { grade: heroGrade } : {}),
      },
    );

    let cursorY = support ? 780 : 980;
    for (const [idx, item] of clues.entries()) {
      nodes.push(
        {
          type: "text",
          id: `item_label_${idx}`,
          x: 216,
          y: cursorY,
          w: 480,
          h: 38,
          text: `0${idx + 1} · ${item.label}`,
          style: "body",
          fill: "ink",
        },
        {
          type: "text",
          id: `item_meta_${idx}`,
          x: 700,
          y: cursorY + 4,
          w: 284,
          h: 32,
          text: item.meta,
          style: "mono",
          align: "end",
        },
      );
      cursorY += 48;
    }

    if (support) {
      nodes.push(
        {
          type: "line",
          x1: 216,
          y1: cursorY + 8,
          x2: 984,
          y2: cursorY + 8,
          stroke: "rule",
          strokeWidth: 2,
          dash: [10, 8],
        },
        {
          type: "photo",
          id: "support_photo",
          role: "support",
          asset: support.assetToken,
          x: 216,
          y: cursorY + 28,
          w: 768,
          h: 280,
          cropIntent: cropFor(support),
          mask: { shape: "roundedRect", radius: 8 },
          ...(mapManualGradeToArtboardGrade(support.manualGrade)
            ? { grade: mapManualGradeToArtboardGrade(support.manualGrade) }
            : {}),
        },
      );
      cursorY += 328;
    }

    nodes.push(
      {
        type: "text",
        id: "deck_note",
        x: 216,
        y: Math.min(1380, cursorY + 14),
        w: 560,
        h: 64,
        text: plan.deckNote,
        style: "body",
        maxLines: 2,
        role: "caption",
      },
      {
        type: "text",
        id: "date_bind",
        x: 216,
        y: 1456,
        w: 440,
        h: 32,
        text: hero.capturedTimeBucket,
        style: "mono",
        role: "label",
        bind: { key: "exif.date" },
      },
      {
        type: "use",
        id: "receipt_seal",
        symbol: "seal",
        x: 892,
        y: 1412,
        rotate: -12,
      },
    );
  } else if (plan.archetype === "petJournal") {
    nodes.push(
      {
        type: "rect",
        id: "journal_card",
        x: 72,
        y: 72,
        w: 1056,
        h: 1456,
        r: 24,
        fill: "paper",
        stroke: "rule",
        strokeWidth: 2,
        texture: { kind: "paperFiber", intensity: 0.22, seed: 11 },
      },
      {
        type: "group",
        id: "polaroid_hero_group",
        x: 600,
        y: 590,
        rotate: -2.5,
        children: [
          {
            type: "photo",
            id: "hero_photo",
            role: "hero",
            asset: hero.assetToken,
            x: -420,
            y: -430,
            w: 840,
            h: 860,
            cropIntent: "keepAllFaces",
            mask: {
              shape: "polaroid",
              border: 34,
              bottom: 150,
              frameFill: "#FFFDF9",
            },
            shadow: { dx: 0, dy: 16, blur: 32, color: "#000000", opacity: 0.18 },
            ...(heroGrade ? { grade: heroGrade } : {}),
          },
          {
            type: "use",
            symbol: "tape",
            x: -340,
            y: -430,
            rotate: -28,
            color: "accent",
          },
          {
            type: "use",
            symbol: "tape",
            x: 340,
            y: -430,
            rotate: 26,
            color: "swatch",
          },
        ],
      },
      {
        type: "text",
        id: "headline",
        x: 120,
        y: 1110,
        w: 760,
        h: 84,
        text: plan.headline,
        style: "headline",
        role: "headline",
        bind: { key: "user.title" },
      },
      {
        type: "text",
        id: "deck_note",
        x: 120,
        y: 1208,
        w: 720,
        h: 96,
        text: plan.deckNote,
        style: "body",
        maxLines: 2,
        role: "caption",
      },
      {
        type: "text",
        id: "date_bind",
        x: 120,
        y: 1436,
        w: 420,
        h: 34,
        text: hero.capturedTimeBucket,
        style: "mono",
        role: "label",
        bind: { key: "exif.date" },
      },
    );
    if (support) {
      nodes.push({
        type: "photo",
        id: "support_photo",
        role: "support",
        asset: support.assetToken,
        x: 840,
        y: 1136,
        w: 236,
        h: 236,
        rotate: 4,
        cropIntent: "keepAllFaces",
        mask: { shape: "stampNotch", border: 16, notch: 8, step: 24, frameFill: "#FFFDF8" },
        shadow: { dx: 0, dy: 10, blur: 22, color: "#000000", opacity: 0.16 },
      });
    } else {
      nodes.push({
        type: "use",
        id: "pet_seal",
        symbol: "seal",
        x: 970,
        y: 1380,
        rotate: -10,
      });
    }
  } else if (plan.archetype === "outingTicket") {
    nodes.push(
      {
        type: "rect",
        id: "ticket_body",
        x: 84,
        y: 84,
        w: 1032,
        h: 1432,
        r: 26,
        fill: "paper",
        stroke: "rule",
        strokeWidth: 2,
        shadow: { dx: 0, dy: 16, blur: 34, color: "#000000", opacity: 0.14 },
      },
      {
        type: "text",
        id: "kicker",
        x: 136,
        y: 128,
        w: 620,
        h: 32,
        text: plan.kicker,
        style: "mono",
        role: "label",
      },
      {
        type: "text",
        id: "date_bind",
        x: 780,
        y: 128,
        w: 284,
        h: 32,
        text: hero.capturedTimeBucket,
        style: "mono",
        align: "end",
        role: "label",
        bind: { key: "exif.date" },
      },
      {
        type: "photo",
        id: "hero_photo",
        role: "hero",
        asset: hero.assetToken,
        x: 136,
        y: 184,
        w: 928,
        h: support ? 680 : 880,
        cropIntent: cropFor(hero),
        mask: { shape: "stampNotch", border: 20, notch: 9, step: 28, frameFill: "#FFFDF8" },
        ...(heroGrade ? { grade: heroGrade } : {}),
      },
    );
    if (support) {
      nodes.push({
        type: "photo",
        id: "support_photo",
        role: "support",
        asset: support.assetToken,
        x: 136,
        y: 896,
        w: 440,
        h: 280,
        cropIntent: cropFor(support),
        mask: { shape: "roundedRect", radius: 14 },
      });
    }
    nodes.push(
      {
        type: "line",
        x1: 112,
        y1: 1220,
        x2: 1088,
        y2: 1220,
        stroke: "rule",
        strokeWidth: 2,
        dash: [12, 10],
      },
      {
        type: "text",
        id: "headline",
        x: 136,
        y: 1258,
        w: 720,
        h: 82,
        text: plan.headline,
        style: "headline",
        role: "headline",
        bind: { key: "user.title" },
      },
      {
        type: "text",
        id: "deck_note",
        x: 136,
        y: 1352,
        w: 720,
        h: 84,
        text: plan.deckNote,
        style: "body",
        maxLines: 2,
        role: "caption",
      },
      {
        type: "use",
        id: "ticket_seal",
        symbol: "seal",
        x: 972,
        y: 1356,
        rotate: -8,
      },
    );
  } else if (plan.archetype === "fromStart") {
    nodes.push(
      {
        type: "rect",
        id: "sheet_bg",
        x: 64,
        y: 64,
        w: 1072,
        h: 1472,
        r: 16,
        fill: "paper",
        stroke: "rule",
        strokeWidth: 1.5,
      },
      {
        type: "text",
        id: "kicker",
        x: 112,
        y: 108,
        w: 620,
        h: 32,
        text: plan.kicker,
        style: "mono",
        role: "label",
      },
      {
        type: "text",
        id: "date_bind",
        x: 780,
        y: 108,
        w: 308,
        h: 32,
        text: hero.capturedTimeBucket,
        style: "mono",
        align: "end",
        role: "label",
        bind: { key: "exif.date" },
      },
      {
        type: "photo",
        id: "hero_photo",
        role: "hero",
        asset: hero.assetToken,
        x: 112,
        y: 164,
        w: 976,
        h: 640,
        cropIntent: cropFor(hero),
        mask: { shape: "roundedRect", radius: 12 },
        ...(heroGrade ? { grade: heroGrade } : {}),
      },
    );
    if (support) {
      nodes.push({
        type: "photo",
        id: "support_photo",
        role: "support",
        asset: support.assetToken,
        x: 112,
        y: 832,
        w: third ? 474 : 976,
        h: 340,
        cropIntent: cropFor(support),
        mask: { shape: "roundedRect", radius: 12 },
      });
    }
    if (third) {
      nodes.push({
        type: "photo",
        id: "detail_photo",
        role: "detail",
        asset: third.assetToken,
        x: 614,
        y: 832,
        w: 474,
        h: 340,
        cropIntent: cropFor(third),
        mask: { shape: "roundedRect", radius: 12 },
      });
    }
    nodes.push(
      {
        type: "text",
        id: "headline",
        x: 112,
        y: 1220,
        w: 820,
        h: 80,
        text: plan.headline,
        style: "headline",
        role: "headline",
        bind: { key: "user.title" },
      },
      {
        type: "text",
        id: "deck_note",
        x: 112,
        y: 1314,
        w: 820,
        h: 88,
        text: plan.deckNote,
        style: "body",
        maxLines: 2,
        role: "caption",
      },
    );
  } else if (plan.archetype === "magazinePage") {
    nodes.push(
      {
        type: "rect",
        id: "mag_frame",
        x: 56,
        y: 56,
        w: 1088,
        h: 1488,
        fill: "paper",
        stroke: "rule",
        strokeWidth: 1.5,
      },
      {
        type: "text",
        id: "masthead",
        x: 104,
        y: 96,
        w: 680,
        h: 44,
        text: "FOLIOZERO · EDITION",
        style: "mast",
        role: "label",
      },
      {
        type: "text",
        id: "date_bind",
        x: 800,
        y: 104,
        w: 296,
        h: 32,
        text: hero.capturedTimeBucket,
        style: "mono",
        align: "end",
        role: "label",
        bind: { key: "exif.date" },
      },
      {
        type: "line",
        x1: 104,
        y1: 154,
        x2: 1096,
        y2: 154,
        stroke: "ink",
        strokeWidth: 2,
      },
      {
        type: "photo",
        id: "hero_photo",
        role: "hero",
        asset: hero.assetToken,
        x: 104,
        y: 184,
        w: 992,
        h: support ? 760 : 980,
        cropIntent: cropFor(hero),
        ...(heroGrade ? { grade: heroGrade } : {}),
      },
    );
    if (support) {
      nodes.push({
        type: "photo",
        id: "support_photo",
        role: "support",
        asset: support.assetToken,
        x: 716,
        y: 980,
        w: 380,
        h: 460,
        cropIntent: cropFor(support),
        stroke: "paper",
        strokeWidth: 8,
      });
    }
    nodes.push(
      {
        type: "text",
        id: "kicker",
        x: 104,
        y: 986,
        w: 580,
        h: 32,
        text: plan.kicker,
        style: "mono",
        fill: "accent",
        role: "label",
      },
      {
        type: "text",
        id: "headline",
        x: 104,
        y: 1032,
        w: support ? 580 : 960,
        h: 152,
        text: plan.headline,
        style: "headline",
        maxLines: 2,
        role: "headline",
        bind: { key: "user.title" },
      },
      {
        type: "text",
        id: "deck_note",
        x: 104,
        y: 1204,
        w: support ? 580 : 920,
        h: 140,
        text: plan.deckNote,
        style: "body",
        maxLines: 3,
        role: "caption",
      },
    );
  } else {
    // thisMoment: airy gallery broadside
    nodes.push(
      {
        type: "rect",
        id: "broadside_sheet",
        x: 56,
        y: 56,
        w: 1088,
        h: 1488,
        r: 12,
        fill: "paper",
      },
      {
        type: "photo",
        id: "hero_photo",
        role: "hero",
        asset: hero.assetToken,
        x: 104,
        y: 108,
        w: 992,
        h: 1040,
        cropIntent: cropFor(hero),
        mask: { shape: "roundedRect", radius: 14 },
        ...(heroGrade ? { grade: heroGrade } : {}),
      },
      {
        type: "text",
        id: "kicker",
        x: 104,
        y: 1188,
        w: 640,
        h: 32,
        text: plan.kicker,
        style: "mono",
        role: "label",
      },
      {
        type: "text",
        id: "headline",
        x: 104,
        y: 1232,
        w: 840,
        h: 84,
        text: plan.headline,
        style: "headline",
        role: "headline",
        bind: { key: "user.title" },
      },
      {
        type: "text",
        id: "deck_note",
        x: 104,
        y: 1328,
        w: 860,
        h: 86,
        text: plan.deckNote,
        style: "body",
        maxLines: 2,
        role: "caption",
      },
      {
        type: "text",
        id: "date_bind",
        x: 104,
        y: 1452,
        w: 420,
        h: 32,
        text: hero.capturedTimeBucket,
        style: "mono",
        role: "label",
        bind: { key: "exif.date" },
      },
    );
  }

  const densityByArchetype: Record<ArtboardArchetype, "airy" | "balanced" | "dense"> = {
    thisMoment: "airy",
    petJournal: "balanced",
    outingTicket: "balanced",
    magazinePage: "balanced",
    fromStart: "balanced",
    diningReceipt: "dense",
  };

  const document: Record<string, unknown> = {
    schema: ARTBOARD_SCHEMA_ID,
    id: `${payload.tripId}-${plan.archetype}`,
    direction: {
      title: plan.headline,
      concept: plan.deckNote,
      voice: plan.kicker,
      why: `零原图端侧语义编排（母版 ${plan.archetype} · 纸感 ${plan.paperTheme}），所有日期与标题均支持端侧真实 EXIF 与用户主题词绑定。`,
      axes: {
        layout: plan.archetype,
        palette: plan.paperTheme,
        type: plan.archetype === "petJournal" ? "KaitiSC + PingFangSC" : "SongtiSC + PingFangSC",
        material: plan.paperTheme,
        density: densityByArchetype[plan.archetype],
        voice: plan.kicker,
      },
    },
    canvas: {
      width: 1200,
      height: 1600,
      publishMode: "carousel34",
      background: "bg",
      safeInset: 48,
    },
    designSystem: {
      palette,
      fonts,
      symbols,
      textures: [
        {
          kind: plan.paperTheme === "creamNewsprint" ? "newsprint" : "paperFiber",
          intensity: 0.18,
          layer: "under",
          seed: 5,
        },
      ],
    },
    nodes,
    post: {
      caption: plan.postCaption,
      hashtags: plan.hashtags,
    },
  };

  const validationErrors = validateArtboardDocument(document, { requireOpaqueAssetTokens: true });
  if (validationErrors.length > 0) {
    throw new Error(`ARTBOARD_PROJECTION_INVALID:${validationErrors.join(",")}`);
  }

  return {
    emptyState: false,
    coverAssetToken: hero.assetToken,
    archetype: plan.archetype,
    paperTheme: plan.paperTheme,
    document,
  };
}

export interface ProjectedArtboardRelayout {
  archetype: ArtboardArchetype;
  paperTheme: ArtboardPaperTheme;
  preservedCoverToken: string;
  preservedManualGrade: ManualGrade | null;
  document: Record<string, unknown>;
  patches: JsonPatchOp[];
}

export function projectArtboardRelayoutPatches(
  payload: PrivacyPayload,
  coverAssetToken: string,
  lockedCover: LockedAssetRecord | undefined,
  relayoutPlan: ArtboardRelayoutPlan,
): ProjectedArtboardRelayout {
  const fullPlan: ArtboardPlan = {
    emptyState: false,
    archetype: relayoutPlan.archetype,
    paperTheme: relayoutPlan.paperTheme,
    heroAssetToken: coverAssetToken,
    headline: relayoutPlan.headline,
    kicker: relayoutPlan.kicker,
    deckNote: relayoutPlan.deckNote,
    stampText: relayoutPlan.stampText,
    postCaption: relayoutPlan.deckNote,
    hashtags: ["#零印", "#FolioZero"],
    reasoningChunks: [relayoutPlan.reasoningSummary],
    assistantChunks: [relayoutPlan.assistantSummary],
  };

  const projected = projectArtboardDocument(
    payload,
    fullPlan,
    lockedCover ? { assetToken: coverAssetToken, record: lockedCover } : null,
  );
  if (!projected.document) {
    throw new Error("ARTBOARD_RELAYOUT_EMPTY_DOCUMENT");
  }

  const nextDoc = projected.document;
  const patches: JsonPatchOp[] = [
    { op: "replace", path: "/id", value: nextDoc.id },
    { op: "replace", path: "/direction", value: nextDoc.direction },
    { op: "replace", path: "/designSystem", value: nextDoc.designSystem },
    { op: "replace", path: "/nodes", value: nextDoc.nodes },
  ];

  return {
    archetype: relayoutPlan.archetype,
    paperTheme: relayoutPlan.paperTheme,
    preservedCoverToken: coverAssetToken,
    preservedManualGrade: lockedCover?.manualGrade ?? null,
    document: nextDoc,
    patches,
  };
}
