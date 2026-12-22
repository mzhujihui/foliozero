import { createOpenAICompatible } from "@ai-sdk/openai-compatible";
import { generateObject } from "ai";
import { z } from "zod";
import type { PrivacyPayload } from "./privacy-firewall.js";

export const ScoringDimensionSchema = z.object({
  key: z.string().regex(/^[a-z][a-z0-9_]{0,31}$/),
  label: z.string().min(1).max(24),
  direction: z.enum(["higher_is_better", "lower_is_better"]),
  defaultWeight: z.number().min(0).max(1),
  unit: z.string().max(12).optional(),
});

export const HardFilterSchema = z.object({
  key: z.string().regex(/^[a-z][a-z0-9_]{0,31}$/),
  op: z.enum(["lte", "gte", "eq"]),
  value: z.union([z.number(), z.boolean(), z.string()]),
});

export const ModelPlanSchema = z.object({
  resolvedMode: z.enum(["compare_screenshots", "cull_burst_photos"]),
  reasoningSummary: z.string().min(1).max(400),
  assistantSummary: z.string().min(1).max(240),
  riskBadgeLabel: z.string().min(1).max(48).optional(),
  riskSeverity: z.enum(["info", "warning", "danger"]).optional(),
  dimensions: z.array(ScoringDimensionSchema).min(1).max(6),
  hardFilters: z.array(HardFilterSchema).default([]),
  suggestedEliminateIds: z.array(z.string()).default([]),
});

export type ModelPlan = z.infer<typeof ModelPlanSchema>;

export interface ProviderConfig {
  mode: "fake" | "openai-compatible";
  baseUrl?: string;
  apiKey?: string;
  modelId?: string;
}

export interface PlanAnalyzer {
  analyze(payload: PrivacyPayload, signal?: AbortSignal): Promise<ModelPlan>;
}

const KNOWN_DIMENSION_LABELS: Record<
  string,
  { label: string; direction: "higher_is_better" | "lower_is_better"; unit?: string }
> = {
  price_cny: { label: "价格", direction: "lower_is_better", unit: "元" },
  price: { label: "价格", direction: "lower_is_better", unit: "元" },
  distance_km: { label: "距景区", direction: "lower_is_better", unit: "km" },
  rating: { label: "口碑评分", direction: "higher_is_better", unit: "分" },
  quiet_score: { label: "安静度", direction: "higher_is_better", unit: "分" },
  sharpness: { label: "清晰度", direction: "higher_is_better" },
  composition: { label: "构图分", direction: "higher_is_better" },
  uniqueness: { label: "差异度", direction: "higher_is_better" },
};

/**
 * Deterministic model-layer replacement for zero-key local demos & tests.
 * Runs through the exact same firewall, projector, SSE stream and POST action stack.
 */
export class DeterministicFakeAnalyzer implements PlanAnalyzer {
  async analyze(payload: PrivacyPayload): Promise<ModelPlan> {
    const numericKeys = new Set<string>();
    for (const item of payload.items) {
      for (const [k, v] of Object.entries(item.attributes)) {
        if (typeof v === "number" && Number.isFinite(v)) {
          numericKeys.add(k);
        }
      }
    }

    const keys = Array.from(numericKeys).slice(0, 4);
    const isCull =
      payload.modeHint === "cull_burst_photos" ||
      (payload.modeHint === "auto" && keys.some((k) => k === "sharpness" || k === "composition"));

    const weightStep = keys.length > 0 ? Math.round((1 / keys.length) * 100) / 100 : 1;
    const dimensions = (keys.length > 0 ? keys : ["score"]).map((key, idx) => {
      const preset = KNOWN_DIMENSION_LABELS[key];
      const fallbackDir: "higher_is_better" | "lower_is_better" =
        key.includes("price") || key.includes("cost") || key.includes("distance")
          ? "lower_is_better"
          : "higher_is_better";
      return {
        key,
        label: preset?.label ?? key,
        direction: preset?.direction ?? fallbackDir,
        defaultWeight: idx === 0 ? Math.min(1, Number((1 - weightStep * (keys.length - 1)).toFixed(2))) : weightStep,
        ...(preset?.unit ? { unit: preset.unit } : {}),
      };
    });

    const riskItems = payload.items.filter((i) => (i.riskNotes?.length ?? 0) > 0);
    const suggestedEliminateIds = payload.items
      .filter((i) => (i.riskNotes?.length ?? 0) >= 2)
      .map((i) => i.assetToken.split("/").pop() ?? i.label);

    if (isCull) {
      return {
        resolvedMode: "cull_burst_photos",
        reasoningSummary: `已接收 ${payload.items.length} 张照片的脱敏端侧特征（原图 0 字节外发），按 ${dimensions.map((d) => d.label).join("、")} 构建端侧重排模型。`,
        assistantSummary: `已按端侧质量指标完成排位，检测到 ${riskItems.length} 张含模糊/重复或曝光提示的照片，可在下方左滑加入待清理列表。`,
        riskBadgeLabel: riskItems.length > 0 ? `发现 ${riskItems.length} 张可疑废片` : "整体画质良好",
        riskSeverity: riskItems.length > 0 ? "warning" : "info",
        dimensions,
        hardFilters: [],
        suggestedEliminateIds,
      };
    }

    return {
      resolvedMode: "compare_screenshots",
      reasoningSummary: `已接收 ${payload.items.length} 项经用户确认的脱敏结构化指标（原图 0 字节外发），按 ${dimensions.map((d) => d.label).join("、")} 构建端侧实时加权模型。`,
      assistantSummary: `已为你生成专属对比面板：拖动权重滑块将在端侧 60fps 实时重排，${riskItems.length} 项存在风险提示可左滑淘汰。`,
      riskBadgeLabel: riskItems.length > 0 ? `发现 ${riskItems.length} 项风险提示` : "暂未发现明显风险",
      riskSeverity: riskItems.length > 0 ? "warning" : "info",
      dimensions,
      hardFilters: [],
      suggestedEliminateIds,
    };
  }
}

/**
 * BYOK provider backed by Vercel AI SDK Core (strictly no silent cross-vendor fallback).
 */
export class OpenAICompatibleAnalyzer implements PlanAnalyzer {
  private readonly cfg: Required<Pick<ProviderConfig, "baseUrl" | "apiKey" | "modelId">>;

  constructor(cfg: ProviderConfig) {
    if (!cfg.baseUrl || !cfg.apiKey || !cfg.modelId) {
      throw new Error(
        "BYOK_CONFIG_INCOMPLETE: LLM_BASE_URL, LLM_API_KEY, and LLM_MODEL are all required when LLM_MODE=openai-compatible (no silent fallback).",
      );
    }
    this.cfg = { baseUrl: cfg.baseUrl, apiKey: cfg.apiKey, modelId: cfg.modelId };
  }

  async analyze(payload: PrivacyPayload, signal?: AbortSignal): Promise<ModelPlan> {
    const provider = createOpenAICompatible({
      name: "rollmorph-byok",
      baseURL: this.cfg.baseUrl,
      apiKey: this.cfg.apiKey,
    });

    const { object } = await generateObject({
      model: provider.chatModel(this.cfg.modelId),
      schema: ModelPlanSchema,
      abortSignal: signal,
      system: [
        "You are RollMorph's structured decision planner.",
        "You NEVER see raw images. You ONLY receive opaque asset:// tokens and user-confirmed structured attributes.",
        "Output concise Chinese labels and a deterministic weighted_sum dimension plan using ONLY numeric attribute keys present in the input items.",
      ].join(" "),
      prompt: JSON.stringify(payload),
    });

    return object;
  }
}

export function createAnalyzerFromEnv(env: NodeJS.ProcessEnv = process.env): PlanAnalyzer {
  const mode = (env.LLM_MODE || "fake").trim();
  if (mode === "fake") {
    return new DeterministicFakeAnalyzer();
  }
  if (mode === "openai-compatible") {
    return new OpenAICompatibleAnalyzer({
      mode: "openai-compatible",
      baseUrl: env.LLM_BASE_URL?.trim(),
      apiKey: env.LLM_API_KEY?.trim(),
      modelId: env.LLM_MODEL?.trim(),
    });
  }
  throw new Error(`UNSUPPORTED_LLM_MODE: ${mode}`);
}
