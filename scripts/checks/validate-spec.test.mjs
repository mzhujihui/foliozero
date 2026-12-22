import test from "node:test";
import assert from "node:assert/strict";
import { validateSwiftCatalogRegistry } from "./validate-spec.mjs";

const VALID_SWIFT_REGISTRY = `
public enum CatalogRegistry {
  // Primitives synchronized with spec/a2ui-catalog.v1.json
  public static let a2uiPrimitives: Set<String> = [
    "Stack", "Text", "Metric", "Badge", "ButtonBar", "Chart"
  ]

  /* Domain components */
  public static let a2uiDomainComponents: [String] = [
    "WeightSliderGroup",
    "RankedSwipeList",
    "LocalAssetGrid"
  ]

  public static let hostChromeExcluded: Set<String> = Set([
    "PrivacyShieldHUD",
    "ReasoningDrawer",
    "SpeechSummaryBar",
    "DestructiveConfirmSheet",
    "FallbackErrorCard"
  ])
}
`;

test("Swift CatalogRegistry matching spec produces zero diff errors", () => {
  const errors = validateSwiftCatalogRegistry(VALID_SWIFT_REGISTRY);
  assert.deepEqual(errors, []);
});

test("Swift CatalogRegistry flags missing and extra components symmetrically", () => {
  const drifted = VALID_SWIFT_REGISTRY
    .replace('"Chart"', '"LegacyCard"')
    .replace('"FallbackErrorCard"', "");
  const errors = validateSwiftCatalogRegistry(drifted);
  assert.ok(errors.some((e) => e.includes("a2uiPrimitives missing spec item: Chart")));
  assert.ok(errors.some((e) => e.includes("a2uiPrimitives has undeclared extra item: LegacyCard")));
  assert.ok(errors.some((e) => e.includes("hostChromeExcluded missing spec item: FallbackErrorCard")));
});

test("Swift CatalogRegistry flags missing constant declarations", () => {
  const incomplete = `public enum CatalogRegistry { public static let a2uiPrimitives = ["Stack"] }`;
  const errors = validateSwiftCatalogRegistry(incomplete);
  assert.ok(errors.some((e) => e.includes("missing constant: a2uiDomainComponents")));
  assert.ok(errors.some((e) => e.includes("missing constant: hostChromeExcluded")));
});
