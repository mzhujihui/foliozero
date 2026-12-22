import { CATALOG_ID } from "./catalog.js";
import type { PrivacyPayload } from "./privacy-firewall.js";
import type { A2UIComponentNode } from "./protocol.js";
import type { ModelPlan } from "./provider.js";

export interface ProjectedSurface {
  surfaceId: string;
  dataUpdates: Array<{ path: string; value: unknown }>;
  components: A2UIComponentNode[];
  beginRendering: {
    surfaceId: string;
    root: "root";
    catalogId: typeof CATALOG_ID;
  };
}

function itemIdFromToken(token: string, index: number): string {
  const tail = token.split("/").pop();
  return tail && tail.length > 0 ? tail : `item_${index + 1}`;
}

/**
 * Deterministic A2UI 1.0 projector.
 * Maps validated structured inputs + model scoring plan onto strictly whitelisted catalog components.
 * Host Chrome components (PrivacyShieldHUD, DestructiveConfirmSheet, etc.) are never emitted here.
 */
export function projectSurface(
  surfaceId: string,
  payload: PrivacyPayload,
  plan: ModelPlan,
): ProjectedSurface {
  const scoring = {
    formula: "weighted_sum" as const,
    normalization: "min_max" as const,
    dimensions: plan.dimensions,
    hardFilters: plan.hardFilters,
  };

  const weights: Record<string, number> = {};
  for (const dim of plan.dimensions) {
    weights[dim.key] = dim.defaultWeight;
  }

  const items = payload.items.map((item, idx) => ({
    id: itemIdFromToken(item.assetToken, idx),
    assetToken: item.assetToken,
    label: item.label,
    eliminated: false,
    attributes: item.attributes,
    riskNotes: item.riskNotes ?? [],
  }));

  const dataUpdates: Array<{ path: string; value: unknown }> = [
    { path: "/scoring", value: scoring },
    { path: "/weights", value: weights },
    { path: "/items", value: items },
  ];

  if (plan.resolvedMode === "cull_burst_photos") {
    dataUpdates.push({
      path: "/selection",
      value: { eliminatedIds: plan.suggestedEliminateIds },
    });

    const components: A2UIComponentNode[] = [
      {
        id: "root",
        component: {
          Stack: {
            axis: "vertical",
            spacing: 14,
            children: ["summary_text", "photo_grid", "weight_sliders", "ranked_list"],
          },
        },
      },
      {
        id: "summary_text",
        component: {
          Text: {
            text: "原图全部留在本地相册，仅基于端侧指标重排；左滑淘汰后点击宿主确认条移入「最近删除」。",
            tone: "secondary",
          },
        },
      },
      {
        id: "photo_grid",
        component: {
          LocalAssetGrid: {
            itemsPath: "/items",
            selectionPath: "/selection",
            columns: 2,
            showQualityBadge: true,
          },
        },
      },
      {
        id: "weight_sliders",
        component: {
          WeightSliderGroup: {
            title: "调整选片偏好 · 端侧实时重排",
            weightsPath: "/weights",
            dimensionsPath: "/scoring/dimensions",
            scoringPath: "/scoring",
            hapticDetents: true,
          },
        },
      },
      {
        id: "ranked_list",
        component: {
          RankedSwipeList: {
            itemsPath: "/items",
            scoringPath: "/scoring",
            weightsPath: "/weights",
            allowSwipeEliminate: true,
            riskFlagsField: "riskNotes",
          },
        },
      },
    ];

    return {
      surfaceId,
      dataUpdates,
      components,
      beginRendering: { surfaceId, root: "root", catalogId: CATALOG_ID },
    };
  }

  const components: A2UIComponentNode[] = [
    {
      id: "root",
      component: {
        Stack: {
          axis: "vertical",
          spacing: 14,
          children: ["header_stack", "weight_sliders", "score_chart", "ranked_list", "action_bar"],
        },
      },
    },
    {
      id: "header_stack",
      component: {
        Stack: {
          axis: "horizontal",
          spacing: 10,
          children: ["top_metric", "risk_badge"],
        },
      },
    },
    {
      id: "top_metric",
      component: {
        Metric: {
          label: "当前首选",
          value: "/computed/topItemLabel",
          tone: "accent",
        },
      },
    },
    {
      id: "risk_badge",
      component: {
        Badge: {
          label: plan.riskBadgeLabel ?? "端侧实时对比就绪",
          severity: plan.riskSeverity ?? "info",
        },
      },
    },
    {
      id: "weight_sliders",
      component: {
        WeightSliderGroup: {
          title: "拖动权重 · 端侧实时重排",
          weightsPath: "/weights",
          dimensionsPath: "/scoring/dimensions",
          scoringPath: "/scoring",
          hapticDetents: true,
        },
      },
    },
    {
      id: "score_chart",
      component: {
        Chart: {
          title: "综合得分对比",
          chartType: "bar",
          itemsPath: "/items",
          scorePath: "/computed/scores",
          maxItems: Math.min(6, items.length),
        },
      },
    },
    {
      id: "ranked_list",
      component: {
        RankedSwipeList: {
          itemsPath: "/items",
          scoringPath: "/scoring",
          weightsPath: "/weights",
          allowSwipeEliminate: true,
          riskFlagsField: "riskNotes",
          emptyHint: "全部已淘汰，可点击撤销恢复",
        },
      },
    },
    {
      id: "action_bar",
      component: {
        ButtonBar: {
          alignment: "trailing",
          actions: [
            { label: "复制对比结论", actionId: "confirm_action", payload: { kind: "copy_summary" } },
            { label: "继续追问", actionId: "refine_prompt" },
          ],
        },
      },
    },
  ];

  return {
    surfaceId,
    dataUpdates,
    components,
    beginRendering: { surfaceId, root: "root", catalogId: CATALOG_ID },
  };
}
