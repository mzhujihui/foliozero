import { createOpenAICompatible } from "@ai-sdk/openai-compatible";
import { streamObject } from "ai";
import { z } from "zod";
import {
  ArtboardPlanSchema,
  ArtboardRelayoutPlanSchema,
  detectRequestedArtboardArchetype,
  inferArtboardArchetype,
  inferPaperTheme,
  type ArtboardPlan,
  type ArtboardRelayoutPlan,
} from "./artboard-projector.js";
import type {
  ManualGrade,
  NarrativeStyle,
  PrivacyPayload,
  SemanticFrame,
  ToneKeyMood,
} from "./privacy-firewall.js";
import { NarrativeStyleSchema } from "./privacy-firewall.js";
import type { ArtboardArchetype, ArtboardPaperTheme } from "./protocol.js";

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
  currentArchetype: ArtboardArchetype;
  currentPaperTheme: ArtboardPaperTheme;
  narrativeAnchor?: string;
  lockedCoverToken: string | null;
  lockedManualGrade?: ManualGrade;
  eligibleFrames: SemanticFrame[];
}

export interface StreamChunkCallbacks {
  onReasoningChunk?: (chunk: string) => Promise<void> | void;
  onAssistantChunk?: (chunk: string) => Promise<void> | void;
}

export interface ProviderConfig {
  mode: "fake" | "openai-compatible";
  baseUrl?: string;
  apiKey?: string;
  modelId?: string;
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
  ): Promise<ArtboardPlan>;
  relayoutArtboard?(
    input: ArtboardRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardRelayoutPlan>;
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

function describeArchetypeZh(archetype: ArtboardArchetype): string {
  switch (archetype) {
    case "diningReceipt":
      return "小票单";
    case "petJournal":
      return "萌宠记";
    case "outingTicket":
      return "打卡券";
    case "fromStart":
      return "从头看";
    case "magazinePage":
      return "画刊页";
    case "thisMoment":
    default:
      return "这一刻";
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
  // While streaming partial arrays, element i is guaranteed complete once element i + 1 has started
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
 * Deterministic model-layer replacement for zero-key local demos, golden verification & CI.
 * Runs through the exact same firewall, A2UI v1.0 & Artboard v1.0 projectors, SSE stream & Patch-in-Place stack.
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

    // Honest empty state when every frame is culled: never fabricate a fake cover!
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
  ): Promise<ArtboardPlan> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const eligible = payload.frames.filter((f) => !f.isCulled);
    const archetype = inferArtboardArchetype(payload);
    const paperTheme = inferPaperTheme(payload, archetype);

    if (eligible.length === 0) {
      const emptyPlan: ArtboardPlan = {
        emptyState: true,
        emptyReason: `当前批次的 ${payload.frames.length} 帧均已标记为端侧淘汰，请先恢复至少 1 张照片后再生成画报。`,
        archetype,
        paperTheme,
        heroAssetToken: null,
        headline: "暂无可用样片",
        kicker: "EMPTY ARTBOARD · 0 RAW BYTES",
        deckNote: "零印不会将淘汰糊片强行凑成画报，请从清理篮恢复任意照片。",
        postCaption: "等待恢复照片后生成画报。",
        hashtags: ["#零印", "#FolioZero"],
        reasoningChunks: [
          `已审计 ${payload.frames.length} 帧端侧语义摘要（原图 0 字节外发），合格帧为 0，触发诚实空态。`,
        ],
        assistantChunks: [
          "当前照片均处于淘汰状态，恢复至少 1 张照片后即可生成画报。",
        ],
      };
      for (const c of emptyPlan.reasoningChunks) await callbacks.onReasoningChunk?.(c);
      for (const c of emptyPlan.assistantChunks) await callbacks.onAssistantChunk?.(c);
      return emptyPlan;
    }

    const cover = selectCoverFrame(eligible)!;
    const moodZh = describeToneMoodZh(resolveDominantMood(cover, eligible));
    const archetypeZh = describeArchetypeZh(archetype);
    const ambient = collectAmbientKeywords(eligible, 3);
    const anchor = payload.narrativeAnchor?.trim();

    const defaultHeadlineByArchetype: Record<ArtboardArchetype, string> = {
      diningReceipt: "这一桌很值",
      petJournal: "今日份毛孩子",
      outingTicket: "在场证明",
      fromStart: "把这一程从头看",
      magazinePage: "今日一页画刊",
      thisMoment: "把这一刻留住",
    };

    const stampByArchetype: Record<ArtboardArchetype, string> = {
      diningReceipt: "好胃口",
      petJournal: "蹭蹭好运",
      outingTicket: "已打卡",
      fromStart: "全程记录",
      magazinePage: "零印画刊",
      thisMoment: "此刻珍藏",
    };

    const headline = anchor || defaultHeadlineByArchetype[archetype];
    const kicker = `FOLIOZERO · ${archetypeZh.toUpperCase()} · ${eligible.length}P`;
    const clueText = ambient.length > 0 ? `现场线索：${ambient.join(" · ")}。` : "";
    const deckNote =
      cover.localCaption?.trim() ||
      `${clueText}${moodZh}光影节奏，交由本机 R1–R4 求解器精准避让人脸并锁定可读对比度。`;

    const plan: ArtboardPlan = {
      emptyState: false,
      archetype,
      paperTheme,
      heroAssetToken: cover.assetToken,
      headline,
      kicker,
      deckNote,
      stampText: stampByArchetype[archetype],
      postCaption: `${headline} · ${deckNote}`,
      hashtags: ["#零印", `#${archetypeZh}`, "#原图不出手机"],
      reasoningChunks: [
        `零原图审计通过（0 B 像素外发）：从 ${eligible.length} 帧语义标签与影调特征识别出「${archetypeZh}（${archetype}）」场景母版，匹配「${paperTheme}」纸感。`,
        `主角帧选定 ${cover.assetToken}，所有时间与标题槽位写入诚实 bind（exif.date / user.title），交由端侧 R1–R4 物理求解器绑定真图与人脸避让。`,
      ],
      assistantChunks: [
        `已按画面语义现画一页「${archetypeZh}」：《${headline}》（${moodZh}）。`,
        "日期与主题词已开启本机诚实绑定，端侧 R1–R4 求解器将自动保护主角笑脸与文字对比度。",
      ],
    };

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

  async relayoutArtboard(
    input: ArtboardRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardRelayoutPlan> {
    await waitWithAbort(this.simulatedDelayMs, signal);

    const detected = detectRequestedArtboardArchetype(input.prompt, input.currentArchetype);
    const nextArchetype = detected.archetype;
    const nextTheme = detected.paperTheme ?? input.currentPaperTheme;
    const archetypeZh = describeArchetypeZh(nextArchetype);
    const gradeHint = input.lockedManualGrade
      ? `及 ${input.lockedManualGrade.tempDeltaK}K 暗房调色`
      : "";
    const anchor = input.narrativeAnchor?.trim();
    const ambient = collectAmbientKeywords(input.eligibleFrames, 2);

    const headline = anchor
      ? `${anchor} · ${archetypeZh}`
      : `${archetypeZh} · 换一版现画`;
    const deckNote =
      ambient.length > 0
        ? `保留现场线索 ${ambient.join(" / ")}，已锁定主角与调色参数只读保护。`
        : "按新讲法原地切换画报版式，主角帧与暗房参数 100% 原样保留。";

    return {
      archetype: nextArchetype,
      paperTheme: nextTheme,
      headline,
      kicker: `FOLIOZERO · ${archetypeZh} PATCH`,
      deckNote,
      stampText: nextArchetype === "diningReceipt" ? "好胃口" : "已定格",
      reasoningSummary: `按指令「${input.prompt}」执行 RFC 6902 patchArtboard 增量重排为「${archetypeZh}」，锁定主角 ${input.lockedCoverToken ?? "无"}${gradeHint}只读保护。`,
      assistantSummary: `已切换为「${archetypeZh}」画报版式，锁定主角${gradeHint} 100% 保留。`,
    };
  }
}

/**
 * BYOK provider backed by Vercel AI SDK v5 `streamObject` (true incremental token streaming, zero silent cross-vendor fallback).
 */
export class OpenAICompatibleCurator implements FolioCurator {
  private readonly cfg: Required<Pick<ProviderConfig, "baseUrl" | "apiKey" | "modelId">>;

  constructor(cfg: ProviderConfig) {
    if (!cfg.baseUrl || !cfg.apiKey || !cfg.modelId) {
      throw new Error(
        "BYOK_CONFIG_INCOMPLETE: LLM_BASE_URL, LLM_API_KEY, and LLM_MODEL are all required when LLM_MODE=openai-compatible (no silent fallback).",
      );
    }
    this.cfg = { baseUrl: cfg.baseUrl, apiKey: cfg.apiKey, modelId: cfg.modelId };
  }

  private getModel() {
    const provider = createOpenAICompatible({
      name: "foliozero-byok",
      baseURL: this.cfg.baseUrl,
      apiKey: this.cfg.apiKey,
    });
    return provider.chatModel(this.cfg.modelId);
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
      abortSignal: signal,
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
      abortSignal: signal,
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
  ): Promise<ArtboardPlan> {
    const eligible = payload.frames.filter((f) => !f.isCulled);
    if (eligible.length === 0) {
      return new DeterministicFakeCurator().curateArtboardStream(payload, callbacks, signal);
    }

    const result = streamObject({
      model: this.getModel(),
      schema: ArtboardPlanSchema,
      abortSignal: signal,
      system: [
        "You are FolioZero's zero-raw-image Artboard Art Director (foliozero.artboard/1.0).",
        "You NEVER receive pixels, face coordinates, or GPS. Choose the best scene archetype (thisMoment, diningReceipt, petJournal, outingTicket, fromStart, magazinePage) and paperTheme (warmWashi, creamNewsprint, nightInk) strictly from observed semanticTags, ambientKeywords, localCaption, toneProfile, and narrativeAnchor.",
        "NEVER fabricate store names, dish prices, fake dates, or unseen objects.",
        "If a non-culled frame has locked=true, you MUST keep it as heroAssetToken.",
        "Populate reasoningChunks and assistantChunks in concise, natural Chinese.",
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

  async relayoutArtboard(
    input: ArtboardRelayoutInput,
    signal?: AbortSignal,
  ): Promise<ArtboardRelayoutPlan> {
    const result = streamObject({
      model: this.getModel(),
      schema: ArtboardRelayoutPlanSchema,
      abortSignal: signal,
      system: [
        "You are FolioZero's Artboard Patch-in-Place Relayout Director (foliozero.artboard/1.0).",
        "Switch archetype or paperTheme according to the user's prompt while strictly preserving lockedCoverToken and lockedManualGrade.",
        "Never fabricate unseen facts; output concise Chinese copy.",
      ].join(" "),
      prompt: JSON.stringify(input),
    });

    return await result.object;
  }
}

export function createCuratorFromEnv(env: NodeJS.ProcessEnv = process.env): FolioCurator {
  const mode = (env.LLM_MODE || "fake").trim();
  if (mode === "fake") {
    return new DeterministicFakeCurator();
  }
  if (mode === "openai-compatible") {
    return new OpenAICompatibleCurator({
      mode: "openai-compatible",
      baseUrl: env.LLM_BASE_URL?.trim(),
      apiKey: env.LLM_API_KEY?.trim(),
      modelId: env.LLM_MODEL?.trim(),
    });
  }
  throw new Error(`UNSUPPORTED_LLM_MODE: ${mode}`);
}
