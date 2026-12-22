/**
 * Server-side A2UI 1.0 Component Catalog Registry
 * Must stay 100% synchronized with spec/a2ui-catalog.v1.json (enforced by scripts/checks/validate-spec.mjs).
 */

export const CATALOG_ID = "rollmorph.catalog.v1" as const;

export const A2UI_PRIMITIVES = [
  "Stack",
  "Text",
  "Metric",
  "Badge",
  "ButtonBar",
  "Chart",
] as const;

export const A2UI_DOMAIN_COMPONENTS = [
  "WeightSliderGroup",
  "RankedSwipeList",
  "LocalAssetGrid",
] as const;

export const HOST_CHROME_EXCLUDED = [
  "PrivacyShieldHUD",
  "ReasoningDrawer",
  "SpeechSummaryBar",
  "DestructiveConfirmSheet",
  "FallbackErrorCard",
] as const;

export type A2UIPrimitiveName = (typeof A2UI_PRIMITIVES)[number];
export type A2UIDomainComponentName = (typeof A2UI_DOMAIN_COMPONENTS)[number];
export type A2UIComponentName = A2UIPrimitiveName | A2UIDomainComponentName;
