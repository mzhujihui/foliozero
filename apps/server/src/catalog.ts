/**
 * Server-side A2UI v1.0 Editorial Component Catalog Registry
 * Must stay 100% synchronized with spec/a2ui-catalog.v1.json (enforced by scripts/checks/validate-spec.mjs).
 */

export const CATALOG_ID = "foliozero.editorial.v1" as const;
export const A2UI_NAMESPACE = "foliozero.a2ui.v1" as const;
export const REASONING_NAMESPACE = "foliozero.reasoning.v1" as const;

export const A2UI_EDITORIAL_COMPONENTS = [
  "HeroSpread",
  "SplitSpread",
  "FilmStrip",
  "PaletteStrip",
  "EditorialNote",
  "GradeStrategyCard",
  "SectionDivider",
] as const;

export const HOST_CHROME_EXCLUDED = [
  "PrivacyAuditSheet",
  "DarkroomGradingDeck",
  "StrategySuggestionBar",
  "LocalCullBasket",
  "FallbackErrorCard",
] as const;

export type A2UIEditorialComponentName = (typeof A2UI_EDITORIAL_COMPONENTS)[number];
export type HostChromeComponentName = (typeof HOST_CHROME_EXCLUDED)[number];
