import { createOpenAICompatible } from "@ai-sdk/openai-compatible";
import { streamObject, streamText } from "ai";
import { z } from "zod";
import {
  detectRequestedArtboardArchetype,
  inferArtboardArchetype,
  inferPaperTheme,
  projectArtboardDocument,
  type ArtboardPlan,
} from "./artboard-projector.js";
import {
  buildFreeformArtboardDeckSystemPrompt,
  buildFreeformArtboardSystemPrompt,
} from "./artboard-schema.js";
import { ARTBOARD_DECK_SCHEMA_ID } from "./catalog.js";
import type {
  ManualGrade,
  NarrativeStyle,
  NegativeSpaceZone,
  PrivacyPayload,
  SemanticFrame,
  ToneKeyMood,
} from "./privacy-firewall.js";
import { NarrativeStyleSchema } from "./privacy-firewall.js";
import type { ArtboardArchetype } from "./protocol.js";

export const EditorialPlanSchema = z.object({
  emptyState: z.boolean(),
  emptyReason: z.string().max(240).optional(),
  narrativeStyle: NarrativeStyleSchema,
  issueTitle: z.string().min(1).max(80),
  issueSubtitle: z.string().min(1).max(120),
  issueLabel: z.string().min(1).max(60),
  coverAssetToken: z.string().nullable(),
  openingHeadline: z.string().min(1).max(60),
  openingNote: z.string().min(1).max(260),
  splitTitle: z.string().min(1).max(60),
  splitCaption: z.string().min(1).max(160),
  reasoningChunks: z.array(z.string().min(1).max(260)).min(1).max(4),
  assistantChunks: z.array(z.string().min(1).max(240)).min(1).max(4),
});

export type EditorialPlan = z.infer<typeof EditorialPlanSchema>;

export const RelayoutPlanSchema = z.object({
  narrativeStyle: NarrativeStyleSchema,
  whitespaceScale: z.number().min(1).max(2.4),
  issueTitle: z.string().min(1).max(80),
  issueSubtitle: z.string().min(1).max(120),
  issueLabel: z.string().min(1).max(60),
  dividerLabel: z.string().min(1).max(60),
  openingKicker: z.string().min(1).max(40),
  openingHeadline: z.string().min(1).max(60),
  openingNote: z.string().min(1).max(240),
  splitLayout: z.string().min(1).max(40),
  splitTitle: z.string().min(1).max(60),
  splitCaption: z.string().min(1).max(160),
  reasoningSummary: z.string().min(1).max(260),
  assistantSummary: z.string().min(1).max(240),
});

export type RelayoutPlan = z.infer<typeof RelayoutPlanSchema>;

export interface RelayoutInput {
  tripId: string;
  prompt: string;
  currentStyle: NarrativeStyle;
  narrativeAnchor?: string;
  lockedCoverToken: string | null;
  lockedManualGrade?: ManualGrade;
  eligibleFrames: SemanticFrame[];
}

export interface ArtboardRelayoutInput {
  tripId: string;
  prompt: string;
  currentDocument: Record<string, unknown> | null;
  narrativeAnchor?: string;
  lockedCoverToken: string | null;
  lockedManualGrade?: ManualGrade;
  eligibleFrames: SemanticFrame[];
}

export interface ArtboardDeckRelayoutInput {
  tripId: string;
  prompt: string;
  currentDeck: Record<string, unknown> | null;
  narrativeAnchor?: string;
  lockedCoverToken: string | null;
  lockedManualGrade?: ManualGrade;
  eligibleFrames: SemanticFrame[];
}

/**
 * Scene-agnostic free-form `foliozero.artboard/1.0` generation result.
 * No preset archetype enums: `rawDocument` is an unrestricted `ArtboardDocument` node tree.
 */
export interface ArtboardCurateOutcome {
  emptyState: boolean;
  emptyReason?: string;
  rawDocument: Record<string, unknown> | null;
  reasoningChunks: string[];
  assistantChunks: string[];
}

export interface ArtboardRelayoutOutcome {
  rawDocument: Record<string, unknown>;
  reasoningSummary: string;
  assistantSummary: string;
}

/**
 * Multi-page free-form `foliozero.artboard-deck/1.0` generation result (Tab 2 小红书 3:4 多页刊).
 */
export interface ArtboardDeckCurateOutcome {
  emptyState: boolean;
  emptyReason?: string;
  rawDeck: Record<string, unknown> | null;
  reasoningChunks: string[];
  assistantChunks: string[];
}

export interface ArtboardDeckRelayoutOutcome {
  rawDeck: Record<string, unknown>;
  reasoningSummary: string;
  assistantSummary: string;
}

export interface StreamChunkCallbacks {
  onReasoningChunk?: (chunk: string) => Promise<void> | void;
  onAssistantChunk?: (chunk: string) => Promise<void> | void;
}

export type ReasoningEffortLevel = "low" | "medium" | "high" | "off";

export interface ProviderConfig {
  mode: "fake" | "openai-compatible";
  baseUrl?: string;
  apiKey?: string;
  modelId?: string;
  reasoningEffort?: ReasoningEffortLevel;
}

export interface FolioCurator {
  curate(payload: PrivacyPayload, signal?: AbortSignal): Promise<EditorialPlan>;
  curateStream?(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<EditorialPlan>;
  relayout(input: RelayoutInput, signal?: AbortSignal): Promise<RelayoutPlan>;
  curateArtboardStream?(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<ArtboardCurateOutcome>;
  relayoutArtboard?(
    input: ArtboardRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardRelayoutOutcome>;
  curateArtboardDeckStream?(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<ArtboardDeckCurateOutcome>;
  relayoutArtboardDeck?(
    input: ArtboardDeckRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardDeckRelayoutOutcome>;
}

function createAbortError(reason?: unknown): Error {
  const err = new Error(
    reason instanceof Error ? reason.message : "Operation aborted by AbortSignal",
  );
  err.name = "AbortError";
  return err;
}

function waitWithAbort(ms: number, signal?: AbortSignal): Promise<void> {
  if (signal?.aborted) {
    return Promise.reject(createAbortError(signal.reason));
  }
  if (ms <= 0) return Promise.resolve();

  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      signal?.removeEventListener("abort", onAbort);
      resolve();
    }, ms);

    const onAbort = () => {
      clearTimeout(timer);
      reject(createAbortError(signal?.reason));
    };

    signal?.addEventListener("abort", onAbort, { once: true });
  });
}

function selectCoverFrame(eligibleFrames: SemanticFrame[]): SemanticFrame | null {
  if (eligibleFrames.length === 0) return null;
  const lockedCover = eligibleFrames.find((f) => f.locked);
  if (lockedCover) return lockedCover;

  return [...eligibleFrames].sort((a, b) => {
    const scoreA = a.aestheticsScore * 0.7 + a.sharpnessScore * 0.3;
    const scoreB = b.aestheticsScore * 0.7 + b.sharpnessScore * 0.3;
    if (scoreB !== scoreA) return scoreB - scoreA;
    return a.assetToken.localeCompare(b.assetToken);
  })[0];
}

function describeToneMoodZh(mood: ToneKeyMood | undefined): string {
  switch (mood) {
    case "high_key":
      return "明净高调";
    case "low_key":
      return "暗调微光";
    case "high_contrast":
      return "高反差影调";
    case "balanced":
      return "均衡影调";
    default:
      return "自然光影";
  }
}

function describeToneMoodEn(mood: ToneKeyMood | undefined): string {
  switch (mood) {
    case "high_key":
      return "HIGH-KEY";
    case "low_key":
      return "LOW-KEY";
    case "high_contrast":
      return "HIGH-CONTRAST";
    case "balanced":
      return "BALANCED";
    default:
      return "ZERO-PIXEL";
  }
}

function describeFallbackConceptZh(archetype: ArtboardArchetype): string {
  switch (archetype) {
    case "diningReceipt":
      return "热敏纸带实拍清单";
    case "petJournal":
      return "活页拍立得手账";
    case "outingTicket":
      return "齿孔漫游票根";
    case "fromStart":
      return "连续时间分镜";
    case "magazinePage":
      return "独立画刊印张";
    case "thisMoment":
    default:
      return "大留白纪念单页";
  }
}

function collectAmbientKeywords(frames: SemanticFrame[], limit = 4): string[] {
  const seen = new Set<string>();
  const collected: string[] = [];
  for (const f of frames) {
    for (const raw of f.ambientKeywords ?? []) {
      const kw = raw.trim();
      const key = kw.toLowerCase();
      if (kw && !seen.has(key)) {
        seen.add(key);
        collected.push(kw);
        if (collected.length >= limit) return collected;
      }
    }
  }
  return collected;
}

function resolveDominantMood(cover: SemanticFrame, eligible: SemanticFrame[]): ToneKeyMood | undefined {
  if (cover.toneProfile?.keyMood) return cover.toneProfile.keyMood;
  return eligible.find((f) => f.toneProfile?.keyMood)?.toneProfile?.keyMood;
}

/**
 * Computes calm masthead coordinates inside a hero photo's `negativeSpaceZones`
 * and upgrades top-level hero photos to the 3-layer Magazine-Cover `matte: "person"` Depth Sandwich
 * (`hero_photo` base -> behind-subject `cover_depth_masthead` text -> `hero_matte_fg` cutout)
 * whenever `heroFrame.supportsPersonMatte === true`.
 */
function upgradeDocumentWithSpatialDepthSandwich(
  rawDoc: Record<string, unknown> | null,
  heroFrame: SemanticFrame,
  mastheadLabel: string,
): Record<string, unknown> | null {
  if (!rawDoc || !heroFrame.supportsPersonMatte) return rawDoc;
  if (heroFrame.headroomRatio !== undefined && heroFrame.headroomRatio < 0.12) return rawDoc;
  const zones: NegativeSpaceZone[] = heroFrame.negativeSpaceZones ?? ["top_center"];
  const upperZone = zones.find(
    (z) => z === "top_center" || z === "top_left" || z === "top_right",
  );
  if (!upperZone) return rawDoc;

  const doc = structuredClone(rawDoc) as Record<string, any>;
  if (!Array.isArray(doc.nodes)) return doc;

  const heroIdx = doc.nodes.findIndex(
    (n: any) =>
      n &&
      typeof n === "object" &&
      n.type === "photo" &&
      n.asset === heroFrame.assetToken &&
      n.matte !== "person",
  );
  if (heroIdx < 0) return doc;

  const heroNode = doc.nodes[heroIdx] as Record<string, any>;
  const preferredZone = upperZone;

  const hx = Number(heroNode.x ?? 104);
  const hy = Number(heroNode.y ?? 184);
  const hw = Number(heroNode.w ?? 992);
  const hh = Number(heroNode.h ?? 800);

  let align: "start" | "center" | "end" = "center";
  let textX = hx + 32;
  let textW = Math.max(160, hw - 64);
  if (preferredZone.endsWith("left")) {
    align = "start";
    textW = Math.max(160, Math.round(hw * 0.62));
  } else if (preferredZone.endsWith("right")) {
    align = "end";
    textW = Math.max(160, Math.round(hw * 0.62));
    textX = hx + hw - 32 - textW;
  }

  let textY = hy + 28;
  if (preferredZone.startsWith("middle")) {
    textY = hy + Math.round(hh * 0.34);
  } else if (preferredZone.startsWith("bottom")) {
    textY = hy + Math.max(32, hh - 160);
  }

  if (doc.designSystem && typeof doc.designSystem === "object") {
    doc.designSystem.fonts = {
      ...(doc.designSystem.fonts ?? {}),
      coverDepthMast: {
        family: "Didot",
        weight: "bold",
        size: 88,
        letterSpacing: 8,
        fill: "#FFFDF8",
      },
    };
  }

  const behindSubjectText: Record<string, unknown> = {
    type: "text",
    id: "cover_depth_masthead",
    role: "title",
    x: textX,
    y: textY,
    w: textW,
    h: 112,
    text: mastheadLabel.slice(0, 18),
    style: "coverDepthMast",
    align,
    maxLines: 1,
    opacity: 0.94,
  };

  const matteForegroundNode: Record<string, unknown> = {
    type: "photo",
    id: `${String(heroNode.id ?? "hero_photo")}_matte_fg`,
    role: "detail",
    asset: heroNode.asset,
    x: hx,
    y: hy,
    w: hw,
    h: hh,
    cropIntent: "keepAllFaces",
    matte: "person",
    ...(heroNode.focus ? { focus: structuredClone(heroNode.focus) } : {}),
    ...(heroNode.zoom !== undefined ? { zoom: heroNode.zoom } : {}),
    ...(heroNode.grade ? { grade: structuredClone(heroNode.grade) } : {}),
    ...(heroNode.mask ? { mask: structuredClone(heroNode.mask) } : {}),
  };

  doc.nodes.splice(heroIdx + 1, 0, behindSubjectText, matteForegroundNode);
  if (doc.direction && typeof doc.direction === "object") {
    doc.direction.why = `${String(doc.direction.why ?? "")} · 已启用 3 层人物前景抠像景深叠字（负空间区域 ${preferredZone}）。`;
  }
  return doc;
}

function detectRequestedStyle(prompt: string, fallback: NarrativeStyle): NarrativeStyle {
  const normalized = prompt.toLowerCase();
  if (
    normalized.includes("极简") ||
    normalized.includes("留白") ||
    normalized.includes("minimal") ||
    normalized.includes("whitespace")
  ) {
    return "minimal_whitespace";
  }
  if (
    normalized.includes("胶片") ||
    normalized.includes("接触印相") ||
    normalized.includes("cinematic") ||
    normalized.includes("contact")
  ) {
    return "cinematic_contact";
  }
  if (
    normalized.includes("建筑") ||
    normalized.includes("画报") ||
    normalized.includes("architectural") ||
    normalized.includes("zine")
  ) {
    return "architectural_zine";
  }
  return fallback === "editorial_classic" ? "minimal_whitespace" : fallback;
}

async function emitCompletedArrayElements(
  items: ReadonlyArray<string | undefined> | undefined,
  alreadyEmitted: number,
  finalizeAll: boolean,
  onChunk?: (chunk: string) => Promise<void> | void,
): Promise<number> {
  if (!items || !onChunk) return alreadyEmitted;
  const upperBound = finalizeAll ? items.length : Math.max(0, items.length - 1);
  let cursor = alreadyEmitted;
  while (cursor < upperBound) {
    const text = items[cursor]?.trim();
    if (text) {
      await onChunk(text);
    }
    cursor += 1;
  }
  return cursor;
}

export interface FakeCuratorOptions {
  simulatedDelayMs?: number;
}

/**
 * Deterministic zero-key test double (`LLM_MODE=fake`) for CI & offline verification.
 * Produces full `foliozero.artboard/1.0` & `foliozero.artboard-deck/1.0` node trees through
 * the exact same free-form contracts as real BYOK LLMs, including 3-layer `matte: "person"` depth sandwiches.
 */
export class DeterministicFakeCurator implements FolioCurator {
  private readonly simulatedDelayMs: number;

  constructor(options: FakeCuratorOptions = {}) {
    this.simulatedDelayMs = options.simulatedDelayMs ?? 0;
  }

  async curate(payload: PrivacyPayload, signal?: AbortSignal): Promise<EditorialPlan> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const eligible = payload.frames.filter((f) => !f.isCulled);
    const culledCount = payload.frames.length - eligible.length;
    const style: NarrativeStyle = payload.narrativeStyle ?? "editorial_classic";

    if (eligible.length === 0) {
      return {
        emptyState: true,
        emptyReason: `当前批次的 ${payload.frames.length} 帧均已在端侧标记为淘汰（重复或模糊），暂无合格样片可排封面；请在本地清理篮中恢复至少 1 帧后重试。`,
        narrativeStyle: style,
        issueTitle: "暂无合格样片",
        issueSubtitle: "诚实空态 · 严禁伪造封面主图",
        issueLabel: "EMPTY FOLIO · ZERO FABRICATION",
        coverAssetToken: null,
        openingHeadline: "本批照片全部被端侧预筛淘汰",
        openingNote: `本次共审计 ${payload.frames.length} 帧端侧语义摘要（原图 0 字节外发），全部处于已淘汰状态。FolioZero 不会把模糊或重复废片硬塞成封面，请先在宿主本地清理篮恢复满意的照片。`,
        splitTitle: "待恢复样片",
        splitCaption: "恢复任意合格帧后将即时生成杂志双栏。",
        reasoningChunks: [
          `已接收 ${payload.frames.length} 帧端侧语义摘要（原图 0 字节外发），其中合格帧数为 0，淘汰帧数为 ${culledCount}。`,
          "触发诚实空态守卫：拒绝将 isCulled=true 照片伪造为封面主图，输出空态引导说明。",
        ],
        assistantChunks: [
          `当前提交的 ${payload.frames.length} 张照片均已标记为端侧淘汰，没有可用合格样片。`,
          "为避免强行凑版或伪造首选图，画册已进入空态，请先从本地清理篮恢复至少 1 张照片。",
        ],
      };
    }

    const cover = selectCoverFrame(eligible)!;
    const hasNight = eligible.some((f) => f.sceneCategory === "night_scene");
    const daylightAndGolden = eligible.filter(
      (f) => f.sceneCategory === "daylight" || f.sceneCategory === "golden_hour",
    );

    const anchor = payload.narrativeAnchor?.trim();
    const dominantMood = resolveDominantMood(cover, eligible);
    const moodZh = describeToneMoodZh(dominantMood);
    const moodEn = describeToneMoodEn(dominantMood);
    const ambientKeywords = collectAmbientKeywords(eligible, 4);
    const ambientInline = ambientKeywords.length > 0 ? ambientKeywords.slice(0, 3).join(" / ") : null;

    const isKyoto = payload.tripId.includes("kyoto");
    const issueTitle = anchor
      ? anchor
      : isKyoto
        ? "KYOTO AFTER RAIN"
        : `${payload.tripId.toUpperCase()} FOLIO`;

    const issueSubtitle = anchor
      ? [
          `${moodZh}节奏`,
          ambientInline ? `沿途线索：${ambientInline}` : `精选 ${eligible.length} 帧零原图样片`,
        ].join(" · ")
      : isKyoto
        ? `从清晨湿润石板巷到灯笼雨夜 · ${moodZh}${ambientInline ? `（${ambientInline}）` : ""}`
        : `精选 ${eligible.length} 帧端侧高美学样片 · ${moodZh}${ambientInline ? ` · ${ambientInline}` : ""}`;

    const issueLabel = `ISSUE 01 · ${moodEn} FOLIO`;
    const toneSummaryText = dominantMood
      ? `封面影调判定为「${moodZh}」`
      : "端侧光影节奏已自动对齐";
    const ambientNoteSuffix = ambientInline ? `，沿途招牌线索 ${ambientInline} 自然串联章节注脚` : "";
    const portraitCount = eligible.filter((f) => f.containsPortrait === true).length;
    const portraitHint = portraitCount > 0 ? `（含 ${portraitCount} 帧人像保护）` : "";

    const openingHeadline = anchor ? `${moodZh} · 主题序曲` : "克制的光影序曲";
    const openingNote = `端侧已自动折叠 ${culledCount} 张重复与糊片，以 ${eligible.length} 帧样片呈现${toneSummaryText}${ambientNoteSuffix}${portraitHint}。`;

    const splitTitle = ambientInline ? `光影与现场 · ${ambientKeywords[0]}` : "光影与空间对位";
    const splitCaption = cover.localCaption
      ? `${cover.localCaption} · ${moodZh}零裁切构图`
      : `端侧美学、${moodZh}直方图与主体占比协同排版，不裁切画面主体`;

    return {
      emptyState: false,
      narrativeStyle: style,
      issueTitle,
      issueSubtitle,
      issueLabel,
      coverAssetToken: cover.assetToken,
      openingHeadline,
      openingNote,
      splitTitle,
      splitCaption,
      reasoningChunks: [
        `已收到 ${payload.frames.length} 帧端侧语义摘要（原图 0 字节外发、0 原始 GPS）；${anchor ? `主题锚点「${anchor}」，` : ""}端侧折叠 ${culledCount} 帧废片，保留 ${eligible.length} 帧合格样片（主影调 ${moodEn}${ambientInline ? `，安全环境词 ${ambientInline}` : ""}）。`,
        hasNight
          ? `主图锁定 ${cover.assetToken}；同组调色同步覆盖 ${Math.max(0, daylightAndGolden.length - (cover.sceneCategory === "daylight" || cover.sceneCategory === "golden_hour" ? 1 : 0))} 帧日光/黄金时刻样片，自动排除夜景保护暗部高光。`
          : `主图选定 ${cover.assetToken}，按时间桶、影调层次与色温节奏编排跨页顺序。`,
      ],
      assistantChunks: [
        `已为你将 ${eligible.length} 张精选样片排成《${issueTitle}》杂志画册，封面优先采用美学与清晰度兼优的 ${cover.relativeStopLabel}（${moodZh}）。`,
        hasNight
          ? "同组调色对齐策略已由端侧数学引擎生成：夜景帧已自动排除以保护灯火与暗部氛围。"
          : "同组调色对齐策略已就绪，可随时锁定封面或输入指令原地重排。",
      ],
    };
  }

  async curateStream(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<EditorialPlan> {
    const plan = await this.curate(payload, signal);
    const stepDelay = this.simulatedDelayMs > 0 ? Math.max(1, Math.floor(this.simulatedDelayMs / 4)) : 0;
    for (const chunk of plan.reasoningChunks) {
      await waitWithAbort(stepDelay, signal);
      await callbacks.onReasoningChunk?.(chunk);
    }
    for (const chunk of plan.assistantChunks) {
      await waitWithAbort(stepDelay, signal);
      await callbacks.onAssistantChunk?.(chunk);
    }
    return plan;
  }

  async relayout(input: RelayoutInput, signal?: AbortSignal): Promise<RelayoutPlan> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const nextStyle = detectRequestedStyle(input.prompt, input.currentStyle);
    const gradeHint = input.lockedManualGrade
      ? `与 ${input.lockedManualGrade.tempDeltaK}K 暗房调色`
      : "";
    const anchor = input.narrativeAnchor?.trim();
    const coverFrame =
      input.eligibleFrames.find((f) => f.assetToken === input.lockedCoverToken) ??
      input.eligibleFrames[0];
    const moodZh = describeToneMoodZh(coverFrame?.toneProfile?.keyMood);
    const ambientKeywords = collectAmbientKeywords(input.eligibleFrames, 3);
    const ambientSuffix = ambientKeywords.length > 0 ? ` · ${ambientKeywords.join(" / ")}` : "";

    if (nextStyle === "minimal_whitespace") {
      return {
        narrativeStyle: "minimal_whitespace",
        whitespaceScale: 1.6,
        issueTitle: anchor
          ? `${anchor} · 留白版`
          : input.tripId.includes("kyoto")
            ? "KYOTO · SILENCE"
            : `${input.tripId.toUpperCase()} · MINIMAL`,
        issueSubtitle: `极简留白版 · ${moodZh} · 已锁定封面${gradeHint}`,
        issueLabel: "ISSUE 01 · MINIMAL EDITION",
        dividerLabel: "01 / NEGATIVE SPACE",
        openingKicker: "MINIMAL EDIT",
        openingHeadline: "留白即呼吸",
        openingNote: `收束旁白并拉大页边距，让${moodZh}画面${ambientSuffix}在更克制的留白比例中独立发声。`,
        splitLayout: "minimal_framed",
        splitTitle: ambientKeywords[0] ? `光影对位 · ${ambientKeywords[0]}` : "光影对位",
        splitCaption: `大留白装裱 · ${moodZh}零裁切`,
        reasoningSummary: `检测到锁定封面 ${input.lockedCoverToken ?? "无"}${gradeHint ? `（含 ${gradeHint}）` : ""}；执行 Patch-in-Place 增量重排，仅调整内页留白节奏，绝不覆盖主图与暗房参数。`,
        assistantSummary: `已切换为「极简留白风」：锁定封面${gradeHint}已 100% 原样保留，内页切换为大留白装裱构图。`,
      };
    }

    return {
      narrativeStyle: nextStyle,
      whitespaceScale: 1.25,
      issueTitle: anchor ? `${anchor} · 重排版` : `${input.tripId.toUpperCase()} · REMIX`,
      issueSubtitle: `${nextStyle} 叙事重排 · ${moodZh} · 已保留锁定封面${gradeHint}`,
      issueLabel: `ISSUE 01 · ${nextStyle.toUpperCase()}`,
      dividerLabel: "01 / REORDERED SEQUENCE",
      openingKicker: "CURATOR PATCH",
      openingHeadline: "原地叙事重排",
      openingNote: `按新叙事节奏重组章节顺序${ambientSuffix}，同时保持锁定封面与端侧手调参数 100% 不变。`,
      splitLayout: "asymmetric_60_40",
      splitTitle: "节奏重组",
      splitCaption: `增量 Patch-in-Place 更新 · ${moodZh}零闪烁`,
      reasoningSummary: `按指令「${input.prompt}」执行原地重排，锁定资产与手调暗房参数全部只读保护。`,
      assistantSummary: `已完成「${nextStyle}」叙事重排，已锁定封面${gradeHint}完好保留。`,
    };
  }

  async curateArtboardStream(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<ArtboardCurateOutcome> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const eligible = payload.frames.filter((f) => !f.isCulled);
    if (eligible.length === 0) {
      const reasoningChunks = [
        `已审计 ${payload.frames.length} 帧端侧语义摘要（原图 0 字节外发），合格帧为 0，触发诚实空态。`,
      ];
      const assistantChunks = [
        "当前照片均处于淘汰状态，恢复至少 1 张照片后即可生成画报。",
      ];
      for (const c of reasoningChunks) await callbacks.onReasoningChunk?.(c);
      for (const c of assistantChunks) await callbacks.onAssistantChunk?.(c);
      return {
        emptyState: true,
        emptyReason: `当前批次的 ${payload.frames.length} 帧均已标记为端侧淘汰，请先恢复至少 1 张照片后再生成画报。`,
        rawDocument: null,
        reasoningChunks,
        assistantChunks,
      };
    }

    const cover = selectCoverFrame(eligible)!;
    const archetype = inferArtboardArchetype(payload);
    const paperTheme = inferPaperTheme(payload, archetype);
    const moodZh = describeToneMoodZh(resolveDominantMood(cover, eligible));
    const conceptZh = describeFallbackConceptZh(archetype);
    const ambient = collectAmbientKeywords(eligible, 3);
    const anchor = payload.narrativeAnchor?.trim() || payload.editorialGoal?.trim();

    const headline = anchor ? anchor.slice(0, 28) : "把这一刻留住";
    const clueText = ambient.length > 0 ? `现场线索：${ambient.join(" · ")}。` : "";
    const deckNote =
      cover.localCaption?.trim() ||
      `${clueText}${moodZh}光影节奏，交由本机 R1–R4 求解器精准避让人脸并锁定可读对比度。`;
    const depthHint = cover.supportsPersonMatte
      ? `检测到主角帧支持人物前景抠像与负空间（${(cover.negativeSpaceZones ?? ["top_center"]).join("/")}），启用 3 层杂志封面景深穿插叠字。`
      : "所有时间与标题槽位写入诚实 bind（exif.date / user.title），交由端侧 R1–R4 物理求解器兜底防压脸与对比度。";

    const internalPlan: ArtboardPlan = {
      emptyState: false,
      archetype,
      paperTheme,
      heroAssetToken: cover.assetToken,
      headline,
      kicker: `FOLIOZERO · FREEFORM CANVAS · ${eligible.length}P`,
      deckNote,
      stampText: "零印记",
      postCaption: `${headline} · ${deckNote}`,
      hashtags: ["#零印", "#FolioZero", "#原图不出手机"],
      reasoningChunks: [
        `零原图审计通过（0 B 像素外发）：基于 ${eligible.length} 帧构图比例、主色卡与现场语义，自由编排「${conceptZh}」画报节点树。`,
        `主角帧选定 ${cover.assetToken}；${depthHint}`,
      ],
      assistantChunks: [
        `已按画面语义为你现画一版《${headline}》（${conceptZh} · ${moodZh}）。`,
        cover.supportsPersonMatte
          ? "已结合画面留白区域启用「人物前景穿插景深叠字」，并生成可直接复制的定制配文。"
          : "日期与主题词已开启本机诚实绑定，端侧 R1–R4 求解器将自动保护主角笑脸与文字对比度。",
      ],
    };

    const stepDelay = this.simulatedDelayMs > 0 ? Math.max(1, Math.floor(this.simulatedDelayMs / 4)) : 0;
    for (const chunk of internalPlan.reasoningChunks) {
      await waitWithAbort(stepDelay, signal);
      await callbacks.onReasoningChunk?.(chunk);
    }
    for (const chunk of internalPlan.assistantChunks) {
      await waitWithAbort(stepDelay, signal);
      await callbacks.onAssistantChunk?.(chunk);
    }

    const projected = projectArtboardDocument(payload, internalPlan, null);
    const enhancedDoc = upgradeDocumentWithSpatialDepthSandwich(
      projected.document,
      cover,
      anchor ? anchor.toUpperCase() : "FOLIOZERO",
    );
    return {
      emptyState: false,
      rawDocument: enhancedDoc,
      reasoningChunks: internalPlan.reasoningChunks,
      assistantChunks: internalPlan.assistantChunks,
    };
  }

  async relayoutArtboard(
    input: ArtboardRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardRelayoutOutcome> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const detected = detectRequestedArtboardArchetype(input.prompt, "thisMoment");
    const nextTheme = detected.paperTheme ?? "warmWashi";
    const conceptZh = describeFallbackConceptZh(detected.archetype);
    const gradeHint = input.lockedManualGrade
      ? `及 ${input.lockedManualGrade.tempDeltaK}K 暗房调色`
      : "";
    const anchor = input.narrativeAnchor?.trim();
    const ambient = collectAmbientKeywords(input.eligibleFrames, 2);

    const headline = anchor
      ? `${anchor} · 现画新排`
      : `${input.prompt.slice(0, 18)} · 现画`;
    const deckNote =
      ambient.length > 0
        ? `保留现场线索 ${ambient.join(" / ")}，已锁定主角与调色参数只读保护。`
        : "按你的想法自由重构画报图元树，主角帧与暗房参数 100% 原样保留。";

    const synthPayload: PrivacyPayload = {
      tripId: input.tripId,
      userConfirmedAudit: true,
      editorialGoal: input.prompt,
      narrativeAnchor: input.narrativeAnchor,
      frames: input.eligibleFrames,
    };
    const heroToken = input.lockedCoverToken ?? input.eligibleFrames[0]?.assetToken ?? null;
    const internalPlan: ArtboardPlan = {
      emptyState: false,
      archetype: detected.archetype,
      paperTheme: nextTheme,
      heroAssetToken: heroToken,
      headline,
      kicker: "FOLIOZERO · FREEFORM PATCH",
      deckNote,
      stampText: "已定格",
      postCaption: `${headline} · ${deckNote}`,
      hashtags: ["#零印", "#FolioZero"],
      reasoningChunks: [deckNote],
      assistantChunks: [deckNote],
    };
    const projected = projectArtboardDocument(
      synthPayload,
      internalPlan,
      input.lockedCoverToken
        ? {
            assetToken: input.lockedCoverToken,
            record: {
              locked: true,
              role: "cover",
              ...(input.lockedManualGrade ? { manualGrade: input.lockedManualGrade } : {}),
            },
          }
        : null,
    );
    if (!projected.document) {
      throw new Error("ARTBOARD_RELAYOUT_EMPTY_DOCUMENT");
    }

    const heroFrame =
      input.eligibleFrames.find((f) => f.assetToken === heroToken) ?? input.eligibleFrames[0]!;
    const doc = (upgradeDocumentWithSpatialDepthSandwich(
      projected.document,
      heroFrame,
      anchor ? anchor.toUpperCase() : "EDITION",
    ) ?? projected.document) as Record<string, any>;
    doc.id = `${input.tripId}-freeform-${Date.now() % 100000}`;
    doc.direction = {
      ...doc.direction,
      title: headline,
      concept: `按「${input.prompt}」重构自由画报布局（${conceptZh}）`,
      axes: {
        ...doc.direction.axes,
        layout: input.prompt.slice(0, 40),
      },
    };

    return {
      rawDocument: doc,
      reasoningSummary: `按指令「${input.prompt}」自由重绘 foliozero.artboard/1.0 图元树并计算 RFC 6902 patchArtboard 差分，锁定主角 ${input.lockedCoverToken ?? "无"}${gradeHint}只读保护。`,
      assistantSummary: `已按「${input.prompt}」为你重新设计画报版式，锁定主角${gradeHint} 100% 保留。`,
    };
  }

  async curateArtboardDeckStream(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<ArtboardDeckCurateOutcome> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const eligible = payload.frames.filter((f) => !f.isCulled);
    if (eligible.length === 0) {
      const reasoningChunks = [
        `已审计 ${payload.frames.length} 帧端侧语义摘要（0 B 原图外发），合格帧为 0，多页刊进入诚实空态。`,
      ];
      const assistantChunks = ["当前没有合格样片，请先从清理篮恢复至少 1 张照片后再生成多页刊。"];
      for (const c of reasoningChunks) await callbacks.onReasoningChunk?.(c);
      for (const c of assistantChunks) await callbacks.onAssistantChunk?.(c);
      return {
        emptyState: true,
        emptyReason: `当前批次的 ${payload.frames.length} 帧均已标记为端侧淘汰，请恢复至少 1 张照片后再生成多页刊。`,
        rawDeck: null,
        reasoningChunks,
        assistantChunks,
      };
    }

    const cover = selectCoverFrame(eligible)!;
    const baseArchetype = inferArtboardArchetype(payload);
    const paperTheme = inferPaperTheme(payload, baseArchetype);
    const moodZh = describeToneMoodZh(resolveDominantMood(cover, eligible));
    const ambient = collectAmbientKeywords(eligible, 4);
    const anchor = payload.narrativeAnchor?.trim() || payload.editorialGoal?.trim();
    const deckTitle = anchor ? anchor.slice(0, 28) : "把这一程排成小刊";

    const remaining = eligible.filter((f) => f.assetToken !== cover.assetToken);
    const frameSlices: SemanticFrame[][] = [[cover]];
    let cursor = 0;
    while (cursor < remaining.length && frameSlices.length < 6) {
      const rem = remaining.length - cursor;
      const take = rem >= 3 && frameSlices.length < 4 ? 2 : 1;
      frameSlices.push(remaining.slice(cursor, cursor + take));
      cursor += take;
    }

    const pageRhythm: ArtboardArchetype[] = [
      "magazinePage",
      "fromStart",
      baseArchetype === "magazinePage" ? "petJournal" : baseArchetype,
      "thisMoment",
      "diningReceipt",
      "outingTicket",
    ];

    const pages: Array<Record<string, unknown>> = [];
    for (let i = 0; i < frameSlices.length; i += 1) {
      const slice = frameSlices[i]!;
      const hero = slice[0]!;
      const isFirst = i === 0;
      const isLast = i === frameSlices.length - 1 && frameSlices.length > 1;
      const pageArchetype: ArtboardArchetype = isFirst
        ? "magazinePage"
        : isLast
          ? "outingTicket"
          : pageRhythm[i % pageRhythm.length]!;
      const pageHeadline = isFirst
        ? deckTitle
        : isLast
          ? `${deckTitle} · 尾章票根`
          : `${hero.relativeStopLabel} · 第 0${i + 1} 页`;
      const pageNote =
        hero.localCaption?.trim() ||
        `${moodZh}分镜 · 第 ${i + 1}/${frameSlices.length} 页自由原语画板`;

      const pagePayload: PrivacyPayload = {
        ...payload,
        frames: slice,
      };
      const pagePlan: ArtboardPlan = {
        emptyState: false,
        archetype: pageArchetype,
        paperTheme,
        heroAssetToken: hero.assetToken,
        headline: pageHeadline,
        kicker: `ISSUE DECK · P0${i + 1}/0${frameSlices.length}`,
        deckNote: pageNote,
        stampText: isLast ? "完刊印" : "零印记",
        postCaption: pageNote,
        hashtags: ["#零印", "#多页画刊"],
        reasoningChunks: [pageNote],
        assistantChunks: [pageNote],
      };
      const projected = projectArtboardDocument(pagePayload, pagePlan, null);
      if (projected.document) {
        const doc = (isFirst
          ? upgradeDocumentWithSpatialDepthSandwich(
              projected.document,
              hero,
              anchor ? anchor.toUpperCase() : "FOLIOZERO",
            )
          : projected.document) as Record<string, any>;
        doc.id = `${payload.tripId}-deck-p${i + 1}`;
        pages.push(doc);
      }
    }

    const clueLine = ambient.length > 0 ? `沿途线索：${ambient.join(" / ")}。` : "";
    const reasoningChunks = [
      `零原图审计通过（0 B 像素外发）：将 ${eligible.length} 帧合格样片自由编排为 ${pages.length} 页 3:4 独立画刊（foliozero.artboard-deck/1.0），彻底告别同质化预设模板。`,
      `第 1 页锁定封面 ${cover.assetToken}${cover.supportsPersonMatte ? "（启用 3 层人物前景抠像景深叠字）" : ""}，内页按开篇封面、叙事对页与收尾票根交替铺排节奏。`,
    ];
    const assistantChunks = [
      `已为你现画一套 ${pages.length} 页《${deckTitle}》3:4 多页自由画刊（${moodZh}）。`,
      "每一页均为独立自由图元节点树并经本机 R1–R4 防压脸求解，配套小红书文案已同步就绪。",
    ];

    const stepDelay = this.simulatedDelayMs > 0 ? Math.max(1, Math.floor(this.simulatedDelayMs / 4)) : 0;
    for (const chunk of reasoningChunks) {
      await waitWithAbort(stepDelay, signal);
      await callbacks.onReasoningChunk?.(chunk);
    }
    for (const chunk of assistantChunks) {
      await waitWithAbort(stepDelay, signal);
      await callbacks.onAssistantChunk?.(chunk);
    }

    const rawDeck: Record<string, unknown> = {
      schema: ARTBOARD_DECK_SCHEMA_ID,
      id: `${payload.tripId}-deck`,
      title: deckTitle,
      concept: `${moodZh} · ${pages.length} 页自由分镜画刊`,
      pages,
      post: {
        title: deckTitle,
        caption: `${deckTitle}｜${clueLine}用 ${pages.length} 页 3:4 独立印张记下这一程的${moodZh}，原图 0 字节离开手机。`,
        hashtags: ["#零印", "#FolioZero", "#多页画刊", "#原图不出手机"],
      },
    };

    return {
      emptyState: false,
      rawDeck,
      reasoningChunks,
      assistantChunks,
    };
  }

  async relayoutArtboardDeck(
    input: ArtboardDeckRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardDeckRelayoutOutcome> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const detected = detectRequestedArtboardArchetype(input.prompt, "magazinePage");
    const nextTheme = detected.paperTheme ?? "nightInk";
    const gradeHint = input.lockedManualGrade
      ? `及 ${input.lockedManualGrade.tempDeltaK}K 暗房调色`
      : "";
    const anchor = input.narrativeAnchor?.trim();
    const deckTitle = anchor ? `${anchor} · 新排刊` : `${input.prompt.slice(0, 16)} · 多页刊`;

    const coverToken = input.lockedCoverToken ?? input.eligibleFrames[0]?.assetToken ?? null;
    const cover =
      input.eligibleFrames.find((f) => f.assetToken === coverToken) ?? input.eligibleFrames[0]!;
    const remaining = input.eligibleFrames.filter((f) => f.assetToken !== cover.assetToken);

    const frameSlices: SemanticFrame[][] = [[cover]];
    let cursor = 0;
    while (cursor < remaining.length && frameSlices.length < 6) {
      const take = remaining.length - cursor >= 3 ? 2 : 1;
      frameSlices.push(remaining.slice(cursor, cursor + take));
      cursor += take;
    }

    const pages: Array<Record<string, unknown>> = [];
    for (let i = 0; i < frameSlices.length; i += 1) {
      const slice = frameSlices[i]!;
      const hero = slice[0]!;
      const isFirst = i === 0;
      const pageArchetype: ArtboardArchetype = isFirst
        ? detected.archetype
        : i === frameSlices.length - 1
          ? "thisMoment"
          : "fromStart";
      const pagePlan: ArtboardPlan = {
        emptyState: false,
        archetype: pageArchetype,
        paperTheme: nextTheme,
        heroAssetToken: hero.assetToken,
        headline: isFirst ? deckTitle : `${deckTitle} · P0${i + 1}`,
        kicker: `DECK PATCH · P0${i + 1}`,
        deckNote: `按「${input.prompt}」重排第 ${i + 1} 页分镜`,
        stampText: "新排印",
        postCaption: deckTitle,
        hashtags: ["#零印", "#FolioZero"],
        reasoningChunks: [deckTitle],
        assistantChunks: [deckTitle],
      };
      const projected = projectArtboardDocument(
        {
          tripId: input.tripId,
          userConfirmedAudit: true,
          editorialGoal: input.prompt,
          narrativeAnchor: input.narrativeAnchor,
          frames: slice,
        },
        pagePlan,
        isFirst && input.lockedCoverToken
          ? {
              assetToken: input.lockedCoverToken,
              record: {
                locked: true,
                role: "cover",
                ...(input.lockedManualGrade ? { manualGrade: input.lockedManualGrade } : {}),
              },
            }
          : null,
      );
      if (projected.document) {
        const doc = (isFirst
          ? upgradeDocumentWithSpatialDepthSandwich(projected.document, hero, "EDITION")
          : projected.document) as Record<string, any>;
        doc.id = `${input.tripId}-deck-p${i + 1}`;
        pages.push(doc);
      }
    }

    const rawDeck: Record<string, unknown> = {
      schema: ARTBOARD_DECK_SCHEMA_ID,
      id: `${input.tripId}-deck-remix`,
      title: deckTitle,
      concept: `按「${input.prompt}」重构 ${pages.length} 页多页画刊（纸感 ${nextTheme}）`,
      pages,
      post: {
        title: deckTitle,
        caption: `${deckTitle}｜按「${input.prompt}」焕新整套 ${pages.length} 页 3:4 画刊节奏，封面与暗房调色原样保留。`,
        hashtags: ["#零印", "#FolioZero", "#多页画刊"],
      },
    };

    return {
      rawDeck,
      reasoningSummary: `按指令「${input.prompt}」重绘 ${pages.length} 页 foliozero.artboard-deck/1.0 并输出页面级 RFC 6902 patchArtboardDeck 差分，第 1 页锁定封面 ${input.lockedCoverToken ?? "无"}${gradeHint}只读保护。`,
      assistantSummary: `已按「${input.prompt}」重排整套 ${pages.length} 页画刊，第 1 页锁定封面${gradeHint} 100% 保留。`,
    };
  }
}

function extractJsonObjectFromLLMText(raw: string): Record<string, unknown> {
  const cleaned = raw
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/i, "")
    .trim();
  try {
    const direct = JSON.parse(cleaned);
    if (direct && typeof direct === "object" && !Array.isArray(direct)) {
      return direct as Record<string, unknown>;
    }
  } catch {
    // Fall through to balanced brace slice
  }
  const firstBrace = cleaned.indexOf("{");
  const lastBrace = cleaned.lastIndexOf("}");
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    const sliced = cleaned.slice(firstBrace, lastBrace + 1);
    const parsed = JSON.parse(sliced);
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      return parsed as Record<string, unknown>;
    }
  }
  throw new Error("LLM_JSON_PARSE_FAILED: response did not contain a valid JSON object.");
}

function extractCompletedStringArrayElements(partialJson: string, key: string): string[] {
  const marker = new RegExp(`"${key}"\\s*:\\s*\\[`);
  const match = marker.exec(partialJson);
  if (!match) return [];
  let i = match.index + match[0].length;
  const results: string[] = [];
  while (i < partialJson.length) {
    while (i < partialJson.length && /[\s,]/.test(partialJson[i])) i++;
    if (i >= partialJson.length || partialJson[i] === "]") break;
    if (partialJson[i] !== "\"") break;
    let j = i + 1;
    let escaped = false;
    let closed = false;
    while (j < partialJson.length) {
      const ch = partialJson[j];
      if (escaped) {
        escaped = false;
      } else if (ch === "\\") {
        escaped = true;
      } else if (ch === "\"") {
        closed = true;
        break;
      }
      j++;
    }
    if (!closed) break;
    try {
      const val = JSON.parse(partialJson.slice(i, j + 1));
      if (typeof val === "string" && val.trim().length > 0) {
        results.push(val.trim());
      }
    } catch {
      // Ignore incomplete escape
    }
    i = j + 1;
  }
  return results;
}

function toStringList(value: unknown, fallback: string[]): string[] {
  if (Array.isArray(value)) {
    const cleaned = value
      .filter((x): x is string => typeof x === "string" && x.trim().length > 0)
      .map((x) => x.trim());
    if (cleaned.length > 0) return cleaned;
  } else if (typeof value === "string" && value.trim().length > 0) {
    return [value.trim()];
  }
  return fallback;
}

/**
 * BYOK provider backed by Vercel AI SDK v5.
 * Free-form Artboards (`curateArtboardStream` & `relayoutArtboard`) and multi-page Zine Decks
 * (`curateArtboardDeckStream` & `relayoutArtboardDeck`) stream raw JSON directly into the 7-stage
 * Auto-Healing Normalizer so minor LLM formatting drift never aborts generation prematurely.
 */
export class OpenAICompatibleCurator implements FolioCurator {
  private readonly cfg: Required<Pick<ProviderConfig, "baseUrl" | "apiKey" | "modelId">> & {
    reasoningEffort: ReasoningEffortLevel;
  };

  constructor(cfg: ProviderConfig) {
    if (!cfg.baseUrl || !cfg.apiKey || !cfg.modelId) {
      throw new Error(
        "BYOK_CONFIG_INCOMPLETE: LLM_BASE_URL, LLM_API_KEY, and LLM_MODEL are all required when LLM_MODE=openai-compatible (no silent fallback).",
      );
    }
    this.cfg = {
      baseUrl: cfg.baseUrl,
      apiKey: cfg.apiKey,
      modelId: cfg.modelId,
      reasoningEffort: cfg.reasoningEffort ?? "off",
    };
  }

  private getModel() {
    const provider = createOpenAICompatible({
      name: "foliozero-byok",
      baseURL: this.cfg.baseUrl,
      apiKey: this.cfg.apiKey,
    });
    return provider.chatModel(this.cfg.modelId);
  }

  private getProviderOptions(
    omitReasoningOverride = false,
  ): Record<string, Record<string, string>> | undefined {
    if (omitReasoningOverride) return undefined;
    // Explicitly pass `reasoningEffort: "none"` when `off` so Gemini/OpenAI thinking endpoints
    // disable 16s+ internal CoT latency instead of silently falling back to dynamic thinking.
    const wireEffort = this.cfg.reasoningEffort === "off" ? "none" : this.cfg.reasoningEffort;
    return {
      "foliozero-byok": {
        reasoningEffort: wireEffort,
      },
    };
  }

  private async consumeJsonTextStream(
    system: string,
    prompt: string,
    callbacks: StreamChunkCallbacks,
    omitReasoningOverride: boolean,
    signal?: AbortSignal,
    progress = { emittedReasoning: 0, emittedAssistant: 0 },
  ): Promise<string> {
    const result = streamText({
      model: this.getModel(),
      maxRetries: 0,
      abortSignal: signal,
      providerOptions: this.getProviderOptions(omitReasoningOverride),
      system,
      prompt,
    });

    let accumulated = "";
    for await (const delta of result.textStream) {
      if (!delta) continue;
      accumulated += delta;
      if (callbacks.onReasoningChunk) {
        const rList = extractCompletedStringArrayElements(accumulated, "reasoningChunks");
        while (progress.emittedReasoning < rList.length) {
          await callbacks.onReasoningChunk(rList[progress.emittedReasoning]);
          progress.emittedReasoning += 1;
        }
      }
      if (callbacks.onAssistantChunk) {
        const aList = extractCompletedStringArrayElements(accumulated, "assistantChunks");
        while (progress.emittedAssistant < aList.length) {
          await callbacks.onAssistantChunk(aList[progress.emittedAssistant]);
          progress.emittedAssistant += 1;
        }
      }
    }
    return accumulated;
  }

  private async streamJsonObject(
    system: string,
    prompt: string,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<Record<string, unknown>> {
    const progress = { emittedReasoning: 0, emittedAssistant: 0 };
    let accumulated = "";
    try {
      accumulated = await this.consumeJsonTextStream(system, prompt, callbacks, false, signal, progress);
    } catch (err) {
      if (
        this.cfg.reasoningEffort === "off" &&
        !signal?.aborted &&
        progress.emittedReasoning === 0 &&
        progress.emittedAssistant === 0
      ) {
        accumulated = await this.consumeJsonTextStream(system, prompt, callbacks, true, signal, progress);
      } else {
        throw err;
      }
    }

    const parsed = extractJsonObjectFromLLMText(accumulated);
    if (callbacks.onReasoningChunk) {
      const rList = toStringList(parsed.reasoningChunks, []);
      while (progress.emittedReasoning < rList.length) {
        await callbacks.onReasoningChunk(rList[progress.emittedReasoning]);
        progress.emittedReasoning += 1;
      }
    }
    if (callbacks.onAssistantChunk) {
      const aList = toStringList(parsed.assistantChunks, []);
      while (progress.emittedAssistant < aList.length) {
        await callbacks.onAssistantChunk(aList[progress.emittedAssistant]);
        progress.emittedAssistant += 1;
      }
    }
    return parsed;
  }

  async curateStream(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<EditorialPlan> {
    const eligible = payload.frames.filter((f) => !f.isCulled);
    if (eligible.length === 0) {
      return new DeterministicFakeCurator().curateStream(payload, callbacks, signal);
    }

    const result = streamObject({
      model: this.getModel(),
      schema: EditorialPlanSchema,
      maxRetries: 0,
      abortSignal: signal,
      providerOptions: this.getProviderOptions(),
      system: [
        "You are FolioZero's zero-raw-image editorial photo curator.",
        "You NEVER see pixels or GPS coordinates. You ONLY receive opaque asset://<tripId>/<frameId> tokens and on-device Vision/CoreImage summaries.",
        "Populate reasoningChunks and assistantChunks first so live SSE commentary streams to the user immediately.",
        "Honor narrativeAnchor, toneProfile, subjectCoverage, containsPortrait, ambientKeywords, and localCaption when crafting restrained editorial titles and captions.",
        "Never choose an isCulled=true frame as coverAssetToken. If a non-culled frame has locked=true, you MUST keep it as coverAssetToken.",
        "Output concise Chinese editorial copy.",
      ].join(" "),
      prompt: JSON.stringify(payload),
    });

    let emittedReasoning = 0;
    let emittedAssistant = 0;
    for await (const partial of result.partialObjectStream) {
      emittedReasoning = await emitCompletedArrayElements(
        partial.reasoningChunks,
        emittedReasoning,
        false,
        callbacks.onReasoningChunk,
      );
      emittedAssistant = await emitCompletedArrayElements(
        partial.assistantChunks,
        emittedAssistant,
        false,
        callbacks.onAssistantChunk,
      );
    }

    const finalPlan = await result.object;
    await emitCompletedArrayElements(
      finalPlan.reasoningChunks,
      emittedReasoning,
      true,
      callbacks.onReasoningChunk,
    );
    await emitCompletedArrayElements(
      finalPlan.assistantChunks,
      emittedAssistant,
      true,
      callbacks.onAssistantChunk,
    );
    return finalPlan;
  }

  async curate(payload: PrivacyPayload, signal?: AbortSignal): Promise<EditorialPlan> {
    return this.curateStream(payload, {}, signal);
  }

  async relayout(input: RelayoutInput, signal?: AbortSignal): Promise<RelayoutPlan> {
    const result = streamObject({
      model: this.getModel(),
      schema: RelayoutPlanSchema,
      maxRetries: 0,
      abortSignal: signal,
      providerOptions: this.getProviderOptions(),
      system: [
        "You are FolioZero's Patch-in-Place editorial relayout director.",
        "You MUST preserve the user's locked cover assetToken and manualGrade untouched.",
        "Only update typography, whitespaceScale, and interior spread layout rhythm in concise Chinese.",
      ].join(" "),
      prompt: JSON.stringify(input),
    });

    return await result.object;
  }

  async curateArtboardStream(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<ArtboardCurateOutcome> {
    const eligible = payload.frames.filter((f) => !f.isCulled);
    if (eligible.length === 0) {
      return new DeterministicFakeCurator().curateArtboardStream(payload, callbacks, signal);
    }

    const system =
      buildFreeformArtboardSystemPrompt("curate") +
      '\n\nLATENCY BUDGET: Keep `reasoningChunks` to 1-2 short clauses (<= 24 chars each), `assistantChunks` to 1 short sentence (<= 28 chars), and `nodes` lean (6-11 purposeful nodes total; zero decorative filler dots).' +
      '\nOutput ONLY one raw JSON object (no markdown fences) with keys in this exact order: {"reasoningChunks": ["..."], "assistantChunks": ["..."], "document": { "id": string, "direction": { "title": string, "concept": string, "voice": string, "why": string, "axes": { "layout": string, "palette": string, "type": string, "material": string, "density": "airy"|"balanced"|"dense", "voice": string } }, "canvas": { "width": 1200, "height": 1600, "publishMode": "carousel_3_4", "background": string, "safeInset": 48 }, "designSystem": { "palette": Record<string,string>, "fonts": Record<string, any>, "textures": any[] }, "nodes": any[] }}.';
    const prompt = JSON.stringify({
      tripId: payload.tripId,
      editorialGoal: payload.editorialGoal,
      narrativeAnchor: payload.narrativeAnchor,
      eligibleFrames: eligible,
    });

    const parsed = await this.streamJsonObject(system, prompt, callbacks, signal);
    const rawDoc =
      parsed.document && typeof parsed.document === "object" && !Array.isArray(parsed.document)
        ? (parsed.document as Record<string, unknown>)
        : parsed;

    return {
      emptyState: false,
      rawDocument: rawDoc,
      reasoningChunks: toStringList(parsed.reasoningChunks, ["已完成自由构图策划。"]),
      assistantChunks: toStringList(parsed.assistantChunks, ["已为你自由现画一版画报。"]),
    };
  }

  async relayoutArtboard(
    input: ArtboardRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardRelayoutOutcome> {
    const system =
      buildFreeformArtboardSystemPrompt("relayout") +
      '\n\nOutput ONLY one raw JSON object (no markdown fences) with keys: {"reasoningSummary": string, "assistantSummary": string, "document": { "id": string, "direction": object, "canvas": object, "designSystem": object, "nodes": any[] }}.';
    const prompt = JSON.stringify({
      tripId: input.tripId,
      prompt: input.prompt,
      narrativeAnchor: input.narrativeAnchor,
      lockedCoverToken: input.lockedCoverToken,
      lockedManualGrade: input.lockedManualGrade,
      eligibleFrames: input.eligibleFrames,
      currentDocument: input.currentDocument,
    });

    const parsed = await this.streamJsonObject(system, prompt, {}, signal);
    const rawDoc =
      parsed.document && typeof parsed.document === "object" && !Array.isArray(parsed.document)
        ? (parsed.document as Record<string, unknown>)
        : parsed;

    return {
      rawDocument: rawDoc,
      reasoningSummary:
        typeof parsed.reasoningSummary === "string" && parsed.reasoningSummary.trim()
          ? parsed.reasoningSummary.trim()
          : `已按「${input.prompt}」重排自由画报。`,
      assistantSummary:
        typeof parsed.assistantSummary === "string" && parsed.assistantSummary.trim()
          ? parsed.assistantSummary.trim()
          : `已按「${input.prompt}」更新画报版式。`,
    };
  }

  async curateArtboardDeckStream(
    payload: PrivacyPayload,
    callbacks: StreamChunkCallbacks,
    signal?: AbortSignal,
  ): Promise<ArtboardDeckCurateOutcome> {
    const eligible = payload.frames.filter((f) => !f.isCulled);
    if (eligible.length === 0) {
      return new DeterministicFakeCurator().curateArtboardDeckStream(payload, callbacks, signal);
    }

    const system =
      buildFreeformArtboardDeckSystemPrompt("curate") +
      '\n\nLATENCY BUDGET: Keep `reasoningChunks` to 1-2 short clauses (<= 24 chars each), `assistantChunks` to 1 short sentence (<= 28 chars), and each page `nodes` lean (5-10 purposeful nodes per page).' +
      '\nOutput ONLY one raw JSON object (no markdown fences) with keys in this exact order: {"reasoningChunks": ["..."], "assistantChunks": ["..."], "deck": { "schema": "foliozero.artboard-deck/1.0", "id": string, "title": string, "concept": string, "pages": [ ...ArtboardDocument ], "post": { "title": string, "caption": string, "hashtags": string[] } }}.';
    const prompt = JSON.stringify({
      tripId: payload.tripId,
      editorialGoal: payload.editorialGoal,
      narrativeAnchor: payload.narrativeAnchor,
      eligibleFrames: eligible,
    });

    const parsed = await this.streamJsonObject(system, prompt, callbacks, signal);
    const rawDeck =
      parsed.deck && typeof parsed.deck === "object" && !Array.isArray(parsed.deck)
        ? (parsed.deck as Record<string, unknown>)
        : parsed;

    return {
      emptyState: false,
      rawDeck,
      reasoningChunks: toStringList(parsed.reasoningChunks, ["已完成多页自由画刊策划。"]),
      assistantChunks: toStringList(parsed.assistantChunks, ["已为你自由现画一套多页画刊。"]),
    };
  }

  async relayoutArtboardDeck(
    input: ArtboardDeckRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardDeckRelayoutOutcome> {
    const system =
      buildFreeformArtboardDeckSystemPrompt("relayout") +
      '\n\nOutput ONLY one raw JSON object (no markdown fences) with keys: {"reasoningSummary": string, "assistantSummary": string, "deck": { "schema": "foliozero.artboard-deck/1.0", "id": string, "title": string, "concept": string, "pages": [ ...ArtboardDocument ], "post": { "title": string, "caption": string, "hashtags": string[] } }}.';
    const prompt = JSON.stringify({
      tripId: input.tripId,
      prompt: input.prompt,
      narrativeAnchor: input.narrativeAnchor,
      lockedCoverToken: input.lockedCoverToken,
      lockedManualGrade: input.lockedManualGrade,
      eligibleFrames: input.eligibleFrames,
      currentDeck: input.currentDeck,
    });

    const parsed = await this.streamJsonObject(system, prompt, {}, signal);
    const rawDeck =
      parsed.deck && typeof parsed.deck === "object" && !Array.isArray(parsed.deck)
        ? (parsed.deck as Record<string, unknown>)
        : parsed;

    return {
      rawDeck,
      reasoningSummary:
        typeof parsed.reasoningSummary === "string" && parsed.reasoningSummary.trim()
          ? parsed.reasoningSummary.trim()
          : `已按「${input.prompt}」重排多页自由画刊。`,
      assistantSummary:
        typeof parsed.assistantSummary === "string" && parsed.assistantSummary.trim()
          ? parsed.assistantSummary.trim()
          : `已按「${input.prompt}」更新多页画刊。`,
    };
  }
}

export function createCuratorFromEnv(env: NodeJS.ProcessEnv = process.env): FolioCurator {
  const mode = (env.LLM_MODE || "fake").trim();
  if (mode === "fake") {
    return new DeterministicFakeCurator();
  }
  if (mode === "openai-compatible") {
    const rawEffort = (env.LLM_REASONING_EFFORT || "off").trim().toLowerCase();
    const reasoningEffort: ReasoningEffortLevel =
      rawEffort === "low" || rawEffort === "medium" || rawEffort === "high" || rawEffort === "off"
        ? rawEffort
        : "off";
    return new OpenAICompatibleCurator({
      mode: "openai-compatible",
      baseUrl: env.LLM_BASE_URL?.trim(),
      apiKey: env.LLM_API_KEY?.trim(),
      modelId: env.LLM_MODEL?.trim(),
      reasoningEffort,
    });
  }
  throw new Error(`UNSUPPORTED_LLM_MODE: ${mode}`);
}
