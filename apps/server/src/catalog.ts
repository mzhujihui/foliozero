/**
 * Server-side A2UI v1.0 Editorial Component & Artboard v1.0 Catalog Registry
 * Must stay 100% synchronized with spec/a2ui-catalog.v1.json and spec/artboard.v1.schema.json
 * (enforced by scripts/checks/validate-spec.mjs).
 */

export const CATALOG_ID = "foliozero.editorial.v1" as const;
export const A2UI_NAMESPACE = "foliozero.a2ui.v1" as const;
export const ARTBOARD_SCHEMA_ID = "foliozero.artboard/1.0" as const;
export const ARTBOARD_DECK_SCHEMA_ID = "foliozero.artboard-deck/1.0" as const;
export const ARTBOARD_NAMESPACE = "foliozero.artboard.v1" as const;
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

export const ARTBOARD_ENVELOPE_MESSAGES = [
  "updateArtboard",
  "patchArtboard",
  "updateArtboardDeck",
  "patchArtboardDeck",
] as const;

export const ARTBOARD_NODE_TYPES = [
  "rect",
  "ellipse",
  "line",
  "path",
  "text",
  "photo",
  "group",
  "use",
] as const;

export const ARTBOARD_FONT_FAMILIES = [
  "PingFangSC",
  "SongtiSC",
  "KaitiSC",
  "SmileySans",
  "InstrumentSerif",
  "JetBrainsMono",
  "HelveticaNeue",
  "AvenirNext",
  "AvenirNextCondensed",
  "Georgia",
  "Didot",
  "Baskerville",
  "Futura",
  "AmericanTypewriter",
  "Copperplate",
  "Menlo",
  "CourierNew",
  "SnellRoundhand",
  "Noteworthy",
  "MarkerFelt",
  "ChalkboardSE",
] as const;

export const ARTBOARD_MASK_SHAPES = [
  "rect",
  "roundedRect",
  "circle",
  "stampNotch",
  "polaroid",
  "tornEdge",
] as const;

export const ARTBOARD_BIND_KEYS = [
  "exif.date",
  "exif.time",
  "exif.weekday",
  "user.place",
  "user.title",
  "people.count",
] as const;

export type A2UIEditorialComponentName = (typeof A2UI_EDITORIAL_COMPONENTS)[number];
export type HostChromeComponentName = (typeof HOST_CHROME_EXCLUDED)[number];
export type ArtboardEnvelopeMessageName = (typeof ARTBOARD_ENVELOPE_MESSAGES)[number];
export type ArtboardNodeTypeName = (typeof ARTBOARD_NODE_TYPES)[number];
export type ArtboardFontFamilyName = (typeof ARTBOARD_FONT_FAMILIES)[number];
export type ArtboardMaskShapeName = (typeof ARTBOARD_MASK_SHAPES)[number];
export type ArtboardBindKeyName = (typeof ARTBOARD_BIND_KEYS)[number];
