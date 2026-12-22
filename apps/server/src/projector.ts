import {
  computeGroupGradePlan,
  type GradeVector,
  type GroupGradePlan,
} from "../../../scripts/checks/grading-engine.mjs";
import { CATALOG_ID } from "./catalog.js";
import type {
  ManualGrade,
  PrivacyPayload,
  SemanticFrame,
  ToneKeyMood,
} from "./privacy-firewall.js";
import type { A2UIComponentNode, LockedAssetRecord } from "./protocol.js";
import type { EditorialPlan, RelayoutPlan } from "./provider.js";

const NEUTRAL_GRADE: GradeVector = {
  tempDeltaK: 0,
  contrast: 0,
  fade: 0,
  grain: 0,
};

export interface CreateSurfaceMessage {
  surfaceId: string;
  catalogId: typeof CATALOG_ID;
  rootComponentId: string;
  theme: string;
  title: string;
}

export interface DataModelPatch {
  path: string;
  op: "add" | "replace" | "remove";
  value: unknown;
}

export interface ProjectedEditorialSurface {
  surfaceId: string;
  emptyState: boolean;
  emptyReason: string | null;
  coverAssetToken: string | null;
  gradeStrategy: GroupGradePlan | null;
  createSurface: CreateSurfaceMessage;
  dataUpdates: DataModelPatch[];
  components: A2UIComponentNode[];
}

export interface ProjectedRelayoutPatch {
  surfaceId: string;
  preservedCoverToken: string;
  preservedManualGrade: ManualGrade | null;
  dataUpdates: DataModelPatch[];
  components: A2UIComponentNode[];
}

function toneMoodBadge(mood: ToneKeyMood | undefined): string | null {
  switch (mood) {
    case "high_key":
      return "明净高调";
    case "low_key":
      return "暗调微光";
    case "high_contrast":
      return "高反差";
    case "balanced":
      return "均衡影调";
    default:
      return null;
  }
}

function formatFrameFootnote(frame: SemanticFrame): string {
  const parts: string[] = [frame.relativeStopLabel];
  const mood = toneMoodBadge(frame.toneProfile?.keyMood);
  if (mood) parts.push(mood);
  const firstKeyword = frame.ambientKeywords?.[0]?.trim();
  if (firstKeyword) parts.push(firstKeyword);
  return parts.join(" · ");
}

function summarizeVisualToneLine(frames: SemanticFrame[], narrativeAnchor?: string): string {
  const moods = Array.from(
    new Set(frames.map((f) => toneMoodBadge(f.toneProfile?.keyMood)).filter((m): m is string => Boolean(m))),
  );
  const keywords = Array.from(
    new Set(frames.flatMap((f) => f.ambientKeywords ?? []).map((k) => k.trim()).filter(Boolean)),
  ).slice(0, 3);

  const segments: string[] = ["原图 0 字节外发"];
  if (narrativeAnchor?.trim()) segments.push(`主题：${narrativeAnchor.trim()}`);
  if (moods.length > 0) segments.push(`影调：${moods.slice(0, 2).join(" / ")}`);
  if (keywords.length > 0) segments.push(`线索：${keywords.join(" · ")}`);
  return segments.join(" · ");
}

function collectCompositePalette(frames: SemanticFrame[]): string[] {
  const seen = new Set<string>();
  const palette: string[] = [];
  for (const frame of frames) {
    for (const hex of frame.dominantPalette) {
      const upper = hex.toUpperCase();
      if (!seen.has(upper)) {
        seen.add(upper);
        palette.push(upper);
        if (palette.length >= 6) return palette;
      }
    }
  }
  return palette.length > 0 ? palette : ["#2D3236", "#9AA7B2", "#DECBB5"];
}

function resolveCoverFrame(
  eligibleFrames: SemanticFrame[],
  requestedToken: string | null,
): SemanticFrame {
  const lockedFrame = eligibleFrames.find((f) => f.locked);
  if (lockedFrame) return lockedFrame;

  if (requestedToken) {
    const matched = eligibleFrames.find((f) => f.assetToken === requestedToken);
    if (matched) return matched;
  }

  return [...eligibleFrames].sort((a, b) => {
    const sa = a.aestheticsScore * 0.7 + a.sharpnessScore * 0.3;
    const sb = b.aestheticsScore * 0.7 + b.sharpnessScore * 0.3;
    return sb - sa;
  })[0];
}

/**
 * Deterministic A2UI v1.0 editorial projector.
 * Emits strictly whitelisted foliozero.editorial.v1 components; Host Chrome is never emitted.
 */
export function projectEditorialSurface(
  surfaceId: string,
  payload: PrivacyPayload,
  plan: EditorialPlan,
): ProjectedEditorialSurface {
  const eligible = payload.frames.filter((f) => !f.isCulled);
  const culledCount = payload.frames.length - eligible.length;

  // Honest empty-state projection: never fabricate a cover when all frames are culled.
  if (plan.emptyState || eligible.length === 0) {
    const emptyReason =
      plan.emptyReason ??
      `当前 ${payload.frames.length} 帧均已标记为端侧淘汰，无合格样片可排封面；请先在本地清理篮恢复至少 1 帧。`;

    const components: A2UIComponentNode[] = [
      {
        id: "empty_notice",
        component: {
          EditorialNote: {
            kicker: "EMPTY FOLIO · ZERO FABRICATION",
            headline: plan.openingHeadline,
            body: emptyReason,
            tone: "warning",
            align: "center",
            children: ["empty_divider", "empty_filmstrip"],
          },
        },
      },
      {
        id: "empty_divider",
        component: {
          SectionDivider: {
            label: "00 / NO ELIGIBLE FRAMES",
            chapterIndex: 0,
            style: "hairline",
          },
        },
      },
      {
        id: "empty_filmstrip",
        component: {
          FilmStrip: {
            title: "待恢复序列",
            itemsPath: "/frames",
            emptyHint: "请在宿主 LocalCullBasket 中恢复至少 1 帧照片后再重新策展",
            showExposureBadges: false,
            highlightLocked: false,
            maxVisible: 0,
          },
        },
      },
    ];

    return {
      surfaceId,
      emptyState: true,
      emptyReason,
      coverAssetToken: null,
      gradeStrategy: null,
      createSurface: {
        surfaceId,
        catalogId: CATALOG_ID,
        rootComponentId: "empty_notice",
        theme: plan.narrativeStyle,
        title: plan.issueTitle,
      },
      dataUpdates: [
        { path: "/frames", op: "replace", value: [] },
        {
          path: "/emptyState",
          op: "replace",
          value: {
            empty: true,
            hasEligibleFrames: false,
            coverAssetToken: null,
            culledCount,
            reason: emptyReason,
          },
        },
      ],
      components,
    };
  }

  const cover = resolveCoverFrame(eligible, plan.coverAssetToken);
  const orderedEligible = [cover, ...eligible.filter((f) => f.assetToken !== cover.assetToken)];
  const palette = collectCompositePalette(orderedEligible);
  const gradeStrategy = computeGroupGradePlan(payload.frames, cover.assetToken, {
    referenceGrade: cover.manualGrade ?? NEUTRAL_GRADE,
  });

  const secondaryFrames = orderedEligible.slice(1, 3);
  const splitItems = (secondaryFrames.length > 0 ? secondaryFrames : [cover]).map((f) => ({
    assetToken: f.assetToken,
    caption: formatFrameFootnote(f),
  }));
  const anchor = payload.narrativeAnchor?.trim();
  const coverMoodEn = cover.toneProfile?.keyMood ? cover.toneProfile.keyMood.toUpperCase() : "DAYLIGHT";
  const filmstripCaption = summarizeVisualToneLine(orderedEligible, anchor);

  const components: A2UIComponentNode[] = [
    {
      id: "folio_root",
      component: {
        HeroSpread: {
          title: plan.issueTitle,
          subtitle: plan.issueSubtitle,
          issueLabel: plan.issueLabel,
          assetToken: cover.assetToken,
          aspectRatio: cover.aspectRatio,
          locked: cover.locked,
          gradeBindingPath: "/frames/0/manualGrade",
          layoutDensity: plan.narrativeStyle,
          children: [
            "note_opening",
            "divider_daylight",
            "split_midday",
            "divider_night",
            "filmstrip_sequence",
            "palette_strip",
            "grade_strategy_card",
          ],
        },
      },
    },
    {
      id: "note_opening",
      component: {
        EditorialNote: {
          kicker: anchor ? `ANCHOR · ${anchor}` : "CURATOR NOTE",
          headline: plan.openingHeadline,
          body: plan.openingNote,
          tone: "editorial",
          align: "leading",
        },
      },
    },
    {
      id: "divider_daylight",
      component: {
        SectionDivider: {
          label: `ACT I · ${coverMoodEn} & GEOMETRY`,
          chapterIndex: 1,
          timeBucket: orderedEligible[0].capturedTimeBucket,
          style: "hairline",
        },
      },
    },
    {
      id: "split_midday",
      component: {
        SplitSpread: {
          layout: "asymmetric_60_40",
          title: plan.splitTitle,
          caption: plan.splitCaption,
          ratio: "3:2",
          spacing: 16,
          items: splitItems,
        },
      },
    },
    {
      id: "divider_night",
      component: {
        SectionDivider: {
          label: "ACT II · SEQUENCE & TONE",
          chapterIndex: 2,
          timeBucket: orderedEligible.at(-1)?.capturedTimeBucket ?? "20:00-20:30",
          style: "hairline",
        },
      },
    },
    {
      id: "filmstrip_sequence",
      component: {
        FilmStrip: {
          title: "完整接触印相序列",
          caption: filmstripCaption,
          itemsPath: "/frames",
          showExposureBadges: true,
          highlightLocked: true,
          maxVisible: Math.min(8, orderedEligible.length),
        },
      },
    },
    {
      id: "palette_strip",
      component: {
        PaletteStrip: {
          title: "整组视觉色卡",
          caption: "来自端侧 CoreImage 主色调聚类",
          palettePath: "/palette",
          showHexLabels: true,
        },
      },
    },
    {
      id: "grade_strategy_card",
      component: {
        GradeStrategyCard: {
          title: "同组调色对齐建议",
          strategyPath: "/gradeStrategy",
          actionId: "grade_strategy",
          showExcludedReasons: true,
        },
      },
    },
  ];

  return {
    surfaceId,
    emptyState: false,
    emptyReason: null,
    coverAssetToken: cover.assetToken,
    gradeStrategy,
    createSurface: {
      surfaceId,
      catalogId: CATALOG_ID,
      rootComponentId: "folio_root",
      theme: plan.narrativeStyle,
      title: plan.issueTitle,
    },
    dataUpdates: [
      { path: "/frames", op: "replace", value: orderedEligible },
      { path: "/palette", op: "replace", value: palette },
      { path: "/gradeStrategy", op: "replace", value: gradeStrategy },
    ],
    components,
  };
}

/**
 * Patch-in-Place relayout projector.
 * Preserves locked cover assetToken and manualGrade 100% untouched while re-composing interior spreads.
 */
export function projectRelayoutPatch(
  surfaceId: string,
  payload: PrivacyPayload,
  coverAssetToken: string,
  lockedCover: LockedAssetRecord | undefined,
  relayoutPlan: RelayoutPlan,
): ProjectedRelayoutPatch {
  const eligible = payload.frames.filter((f) => !f.isCulled);
  const coverFrame =
    eligible.find((f) => f.assetToken === coverAssetToken) ?? eligible[0];
  if (!coverFrame) {
    throw new Error("NO_ELIGIBLE_FRAMES_FOR_RELAYOUT");
  }

  const preservedCoverToken = lockedCover ? coverAssetToken : coverFrame.assetToken;
  const preservedManualGrade = lockedCover?.manualGrade ?? coverFrame.manualGrade ?? null;
  const secondaryFrames = eligible
    .filter((f) => f.assetToken !== preservedCoverToken)
    .slice(0, 2);
  const splitItems = (secondaryFrames.length > 0 ? secondaryFrames : [coverFrame]).map((f) => ({
    assetToken: f.assetToken,
    caption: formatFrameFootnote(f),
  }));

  const isMinimal = relayoutPlan.narrativeStyle === "minimal_whitespace";

  const components: A2UIComponentNode[] = [
    {
      id: "folio_root",
      component: {
        HeroSpread: {
          title: relayoutPlan.issueTitle,
          subtitle: relayoutPlan.issueSubtitle,
          issueLabel: relayoutPlan.issueLabel,
          assetToken: preservedCoverToken,
          aspectRatio: coverFrame.aspectRatio,
          locked: Boolean(lockedCover || coverFrame.locked),
          gradeBindingPath: "/frames/0/manualGrade",
          layoutDensity: relayoutPlan.narrativeStyle,
          children: [
            "divider_minimal",
            "note_opening",
            "split_midday",
            "palette_strip",
            "filmstrip_sequence",
            "grade_strategy_card",
          ],
        },
      },
    },
    {
      id: "divider_minimal",
      component: {
        SectionDivider: {
          label: relayoutPlan.dividerLabel,
          chapterIndex: 1,
          timeBucket: coverFrame.capturedTimeBucket,
          style: isMinimal ? "spacious" : "hairline",
          whitespaceScale: relayoutPlan.whitespaceScale,
        },
      },
    },
    {
      id: "note_opening",
      component: {
        EditorialNote: {
          kicker: relayoutPlan.openingKicker,
          headline: relayoutPlan.openingHeadline,
          body: relayoutPlan.openingNote,
          tone: isMinimal ? "minimal" : "editorial",
          align: isMinimal ? "center" : "leading",
        },
      },
    },
    {
      id: "split_midday",
      component: {
        SplitSpread: {
          layout: relayoutPlan.splitLayout,
          title: relayoutPlan.splitTitle,
          caption: relayoutPlan.splitCaption,
          ratio: isMinimal ? "1:1" : "3:2",
          spacing: isMinimal ? 32 : 16,
          whitespaceScale: relayoutPlan.whitespaceScale,
          items: splitItems,
        },
      },
    },
    {
      id: "palette_strip",
      component: {
        PaletteStrip: {
          title: isMinimal ? "克制色阶" : "整组视觉色卡",
          palettePath: "/palette",
          showHexLabels: !isMinimal,
        },
      },
    },
    {
      id: "filmstrip_sequence",
      component: {
        FilmStrip: {
          title: isMinimal ? "序列索引" : "完整接触印相序列",
          itemsPath: "/frames",
          showExposureBadges: !isMinimal,
          highlightLocked: true,
          maxVisible: Math.min(6, eligible.length),
        },
      },
    },
    {
      id: "grade_strategy_card",
      component: {
        GradeStrategyCard: {
          title: "同组调色对齐建议",
          strategyPath: "/gradeStrategy",
          actionId: "grade_strategy",
          showExcludedReasons: true,
        },
      },
    },
  ];

  const dataUpdates: DataModelPatch[] = [
    {
      path: "/layoutMeta",
      op: "replace",
      value: {
        narrativeStyle: relayoutPlan.narrativeStyle,
        whitespaceScale: relayoutPlan.whitespaceScale,
        preservedCoverToken,
        ...(payload.narrativeAnchor ? { narrativeAnchor: payload.narrativeAnchor } : {}),
        ...(preservedManualGrade ? { preservedManualGrade } : {}),
      },
    },
  ];

  return {
    surfaceId,
    preservedCoverToken,
    preservedManualGrade,
    dataUpdates,
    components,
  };
}
