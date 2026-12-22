import test from "node:test";
import assert from "node:assert/strict";
import {
  validatePrivacyPayload,
  validateStreamEvents,
  validateSwiftCatalogRegistry,
  validateUpstreamAction,
} from "./validate-spec.mjs";

const VALID_SWIFT_REGISTRY = `
public enum CatalogRegistry {
  // Editorial components synchronized with spec/a2ui-catalog.v1.json
  public static let a2uiEditorialComponents: Set<String> = [
    "HeroSpread",
    "SplitSpread",
    "FilmStrip",
    "PaletteStrip",
    "EditorialNote",
    "GradeStrategyCard",
    "SectionDivider"
  ]

  public static let hostChromeExcluded: Set<String> = Set([
    "PrivacyAuditSheet",
    "DarkroomGradingDeck",
    "StrategySuggestionBar",
    "LocalCullBasket",
    "FallbackErrorCard"
  ])
}
`;

test("Swift CatalogRegistry matching FolioZero spec produces zero diff errors", () => {
  const errors = validateSwiftCatalogRegistry(VALID_SWIFT_REGISTRY);
  assert.deepEqual(errors, []);
});

test("Swift CatalogRegistry flags missing and extra components symmetrically", () => {
  const drifted = VALID_SWIFT_REGISTRY
    .replace('"SectionDivider"', '"LegacyCard"')
    .replace('"FallbackErrorCard"', "");
  const errors = validateSwiftCatalogRegistry(drifted);
  assert.ok(errors.some((e) => e.includes("a2uiEditorialComponents missing spec item: SectionDivider")));
  assert.ok(errors.some((e) => e.includes("a2uiEditorialComponents has undeclared extra item: LegacyCard")));
  assert.ok(errors.some((e) => e.includes("hostChromeExcluded missing spec item: FallbackErrorCard")));
});

test("validateStreamEvents catches seq gap when frame 2 is removed, ISO timestamp, and legacy patches", () => {
  const gapErrors = validateStreamEvents([
    { type: "RUN_STARTED", seq: 1, timestamp: 1766390400000 },
    { type: "RUN_FINISHED", seq: 3, timestamp: 1766390400100 },
  ]);
  assert.ok(gapErrors.some((e) => e.startsWith("SEQ_GAP_DETECTED")));

  const isoErrors = validateStreamEvents([
    { type: "RUN_STARTED", seq: 1, timestamp: "2026-12-22T08:00:00.000Z" },
  ]);
  assert.ok(isoErrors.some((e) => e.startsWith("INVALID_TIMESTAMP_FORMAT")));

  const legacyPatchErrors = validateStreamEvents([
    { type: "RUN_STARTED", seq: 1 },
    { type: "STATE_DELTA", seq: 2, patches: [{ op: "replace", path: "/status", value: "ready" }] },
  ]);
  assert.ok(legacyPatchErrors.includes("LEGACY_STATE_DELTA_PATCHES_FORBIDDEN"));
});

test("validatePrivacyPayload rejects PII fields and raw GPS coordinates", () => {
  const errs = validatePrivacyPayload({
    tripId: "trip_pii",
    userConfirmedAudit: true,
    frames: [
      {
        assetToken: "asset://trip_pii/f1",
        aspectRatio: 1.5,
        orientation: "landscape",
        aestheticsScore: 0.9,
        sharpnessScore: 0.9,
        sceneCategory: "daylight",
        semanticTags: ["street"],
        dominantPalette: ["#112233"],
        saliencyBox: { x: 0.1, y: 0.1, width: 0.5, height: 0.5 },
        clusterId: "c1",
        isCulled: false,
        relativeStopLabel: "Stop 01",
        capturedTimeBucket: "09:00-09:30",
        locked: false,
        rawOcrText: "Phone: 13800138000",
      },
    ],
  });
  assert.ok(errs.some((e) => e.startsWith("FORBIDDEN_PII_OR_RAW_OCR")));
});

test("validateUpstreamAction blocks full sendDataModel round-trip", () => {
  const errs = validateUpstreamAction({
    threadId: "t1",
    surfaceId: "s1",
    actionId: "relayout_narrative",
    sendDataModel: { frames: [] },
  });
  assert.ok(errs.includes("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN"));
});

test("validatePrivacyPayload accepts valid visual feature fields and blocks PII/URL/GPS in ambientKeywords and narrativeAnchor", () => {
  const validErrs = validatePrivacyPayload({
    tripId: "trip_visual_ok",
    userConfirmedAudit: true,
    narrativeAnchor: "京都雨后半日建筑散步",
    frames: [
      {
        assetToken: "asset://trip_visual_ok/f1",
        aspectRatio: 1.5,
        orientation: "landscape",
        aestheticsScore: 0.91,
        sharpnessScore: 0.89,
        sceneCategory: "daylight",
        semanticTags: ["architecture", "rain"],
        dominantPalette: ["#2D3236", "#C9B99F"],
        saliencyBox: { x: 0.2, y: 0.2, width: 0.5, height: 0.6 },
        clusterId: "c1",
        isCulled: false,
        relativeStopLabel: "Stop 01",
        capturedTimeBucket: "09:00-09:30",
        locked: false,
        toneProfile: {
          highlightRatio: 0.32,
          midtoneRatio: 0.42,
          shadowRatio: 0.26,
          keyMood: "balanced",
        },
        subjectCoverage: 0.3,
        containsPortrait: false,
        ambientKeywords: ["Coffee", "Gallery"],
        localCaption: "雨后清水混凝土墙面与湿润石阶",
      },
    ],
  });
  assert.deepEqual(validErrs, []);

  const piiErrs = validatePrivacyPayload({
    tripId: "trip_visual_pii",
    userConfirmedAudit: true,
    narrativeAnchor: "联系 test@example.com 散步",
    frames: [
      {
        assetToken: "asset://trip_visual_pii/f1",
        aspectRatio: 1.5,
        orientation: "landscape",
        aestheticsScore: 0.9,
        sharpnessScore: 0.9,
        sceneCategory: "daylight",
        semanticTags: ["cafe"],
        dominantPalette: ["#112233"],
        saliencyBox: { x: 0.1, y: 0.1, width: 0.5, height: 0.5 },
        clusterId: "c1",
        isCulled: false,
        relativeStopLabel: "Stop 01",
        capturedTimeBucket: "09:00-09:30",
        locked: false,
        ambientKeywords: ["Coffee", "https://secret.example.com"],
      },
    ],
  });
  assert.ok(piiErrs.some((e) => e.startsWith("FORBIDDEN_PII_OR_RAW_OCR:narrativeAnchor")));
  assert.ok(piiErrs.some((e) => e.startsWith("FORBIDDEN_PII_OR_RAW_OCR:ambientKeywords")));

  const gpsErrs = validatePrivacyPayload({
    tripId: "trip_visual_gps",
    userConfirmedAudit: true,
    narrativeAnchor: "散步坐标 35.0037, 135.7785",
    frames: [
      {
        assetToken: "asset://trip_visual_gps/f1",
        aspectRatio: 1.5,
        orientation: "landscape",
        aestheticsScore: 0.9,
        sharpnessScore: 0.9,
        sceneCategory: "daylight",
        semanticTags: ["alley"],
        dominantPalette: ["#112233"],
        saliencyBox: { x: 0.1, y: 0.1, width: 0.5, height: 0.5 },
        clusterId: "c1",
        isCulled: false,
        relativeStopLabel: "Stop 01",
        capturedTimeBucket: "09:00-09:30",
        locked: false,
      },
    ],
  });
  assert.ok(gpsErrs.some((e) => e.startsWith("FORBIDDEN_GPS_COORDINATES:narrativeAnchor")));
});
