import test from "node:test";
import assert from "node:assert/strict";
import {
  validateArtboardDeck,
  validateArtboardDocument,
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

  public static let artboardEnvelopeMessages: Set<String> = [
    "updateArtboard",
    "patchArtboard",
    "updateArtboardDeck",
    "patchArtboardDeck"
  ]

  public static let artboardNodeTypes: Set<String> = [
    "rect",
    "ellipse",
    "line",
    "path",
    "text",
    "photo",
    "group",
    "use"
  ]

  public static let artboardFontFamilies: Set<String> = [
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
    "ChalkboardSE"
  ]

  public static let artboardMaskShapes: Set<String> = [
    "rect",
    "roundedRect",
    "circle",
    "stampNotch",
    "polaroid",
    "tornEdge"
  ]

  public static let artboardBindKeys: Set<String> = [
    "exif.date",
    "exif.time",
    "exif.weekday",
    "user.place",
    "user.title",
    "people.count"
  ]
}
`;

test("Swift CatalogRegistry matching FolioZero A2UI & Artboard specs produces zero diff errors", () => {
  const errors = validateSwiftCatalogRegistry(VALID_SWIFT_REGISTRY);
  assert.deepEqual(errors, []);
});

test("Swift CatalogRegistry flags missing and extra components and artboard primitives symmetrically", () => {
  const drifted = VALID_SWIFT_REGISTRY
    .replace('"SectionDivider"', '"LegacyCard"')
    .replace('"FallbackErrorCard"', "")
    .replace('"tornEdge"', '"hexagonalClip"');
  const errors = validateSwiftCatalogRegistry(drifted);
  assert.ok(errors.some((e) => e.includes("a2uiEditorialComponents missing spec item: SectionDivider")));
  assert.ok(errors.some((e) => e.includes("a2uiEditorialComponents has undeclared extra item: LegacyCard")));
  assert.ok(errors.some((e) => e.includes("hostChromeExcluded missing spec item: FallbackErrorCard")));
  assert.ok(errors.some((e) => e.includes("artboardMaskShapes missing spec item: tornEdge")));
  assert.ok(errors.some((e) => e.includes("artboardMaskShapes has undeclared extra item: hexagonalClip")));
});

test("validateArtboardDocument and validateStreamEvents validate updateArtboard + patchArtboard and block locked hero hijack", () => {
  const validDoc = {
    schema: "foliozero.artboard/1.0",
    id: "this-moment-01",
    direction: {
      title: "这一刻",
      concept: "留白画报",
      voice: "克制",
      why: "人像主体突出",
      axes: {
        layout: "单图留白",
        palette: "米白纸感",
        type: "宋体 + 苹方",
        material: "特种纸纤维",
        density: "airy",
        voice: "平静",
      },
    },
    canvas: {
      width: 1200,
      height: 1600,
      publishMode: "carousel34",
      background: "paper",
    },
    designSystem: {
      palette: {
        paper: "#FAF7F1",
        ink: "#23211E",
        accent: "color(display-p3 0.82 0.24 0.18)",
      },
      fonts: {
        title: { family: "SongtiSC", weight: "bold", size: 58, fill: "ink" },
        meta: { family: "Menlo", weight: "regular", size: 22, fill: "ink" },
      },
    },
    nodes: [
      {
        type: "photo",
        id: "hero",
        role: "hero",
        asset: "asset://trip_01/f1",
        x: 76,
        y: 112,
        w: 1048,
        h: 1040,
        cropIntent: "keepAllFaces",
        mask: { shape: "roundedRect", radius: 18 },
      },
      {
        type: "text",
        id: "headline",
        role: "headline",
        x: 76,
        y: 1210,
        w: 920,
        h: 84,
        text: "这一刻",
        style: "title",
        bind: { key: "user.title" },
      },
      {
        type: "text",
        id: "date",
        role: "label",
        x: 76,
        y: 1320,
        w: 420,
        h: 36,
        text: "2026.12.23",
        style: "meta",
        bind: { key: "exif.date" },
      },
    ],
  };

  assert.deepEqual(validateArtboardDocument(validDoc), []);

  const streamOk = validateStreamEvents([
    { type: "RUN_STARTED", seq: 1, timestamp: 1766390400000 },
    {
      type: "STATE_SNAPSHOT",
      seq: 2,
      timestamp: 1766390400010,
      snapshot: {
        surfaceId: "folio_main",
        lockedAssets: {
          "asset://trip_01/f1": { locked: true, role: "cover" },
        },
      },
    },
    {
      type: "CUSTOM",
      seq: 3,
      timestamp: 1766390400020,
      name: "foliozero.artboard.v1",
      value: {
        updateArtboard: {
          surfaceId: "folio_main",
          document: validDoc,
        },
      },
    },
    {
      type: "CUSTOM",
      seq: 4,
      timestamp: 1766390400030,
      name: "foliozero.artboard.v1",
      value: {
        patchArtboard: {
          surfaceId: "folio_main",
          patches: [{ op: "replace", path: "/nodes/1/text", value: "把这一刻留住" }],
        },
      },
    },
    { type: "RUN_FINISHED", seq: 5, timestamp: 1766390400040 },
  ]);
  assert.deepEqual(streamOk, []);

  const streamHijack = validateStreamEvents([
    { type: "RUN_STARTED", seq: 1 },
    {
      type: "STATE_SNAPSHOT",
      seq: 2,
      snapshot: {
        surfaceId: "folio_main",
        lockedAssets: {
          "asset://trip_01/f1": { locked: true, role: "cover" },
        },
      },
    },
    {
      type: "CUSTOM",
      seq: 3,
      name: "foliozero.artboard.v1",
      value: {
        updateArtboard: {
          surfaceId: "folio_main",
          document: validDoc,
        },
      },
    },
    {
      type: "CUSTOM",
      seq: 4,
      name: "foliozero.artboard.v1",
      value: {
        patchArtboard: {
          surfaceId: "folio_main",
          patches: [{ op: "replace", path: "/nodes/0/asset", value: "asset://trip_01/f2" }],
        },
      },
    },
    { type: "RUN_FINISHED", seq: 5 },
  ]);
  assert.ok(streamHijack.some((e) => e.startsWith("LOCKED_FRAME_OVERWRITE_FORBIDDEN")));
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

test("validateUpstreamAction blocks full sendDataModel round-trip and accepts relayout_artboard", () => {
  const errs = validateUpstreamAction({
    threadId: "t1",
    surfaceId: "s1",
    actionId: "relayout_narrative",
    sendDataModel: { frames: [] },
  });
  assert.ok(errs.includes("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN"));

  const artboardActionErrs = validateUpstreamAction({
    threadId: "t1",
    surfaceId: "s1",
    actionId: "relayout_artboard",
    payload: { prompt: "换成小票单风格" },
  });
  assert.deepEqual(artboardActionErrs, []);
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
        ambientKeywords: ["Coffee", "www.secret-domain.io"],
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

test("validatePrivacyPayload accepts spatial signals and validateArtboardDeck + stream events verify multi-page decks", () => {
  const spatialPayloadErrs = validatePrivacyPayload({
    tripId: "trip_spatial_deck",
    userConfirmedAudit: true,
    frames: [
      {
        assetToken: "asset://trip_spatial_deck/f1",
        aspectRatio: 0.75,
        orientation: "portrait",
        aestheticsScore: 0.92,
        sharpnessScore: 0.88,
        sceneCategory: "portrait",
        semanticTags: ["portrait", "rooftop"],
        dominantPalette: ["#243547"],
        saliencyBox: { x: 0.2, y: 0.25, width: 0.6, height: 0.65 },
        clusterId: "c1",
        isCulled: false,
        relativeStopLabel: "Stop 01",
        capturedTimeBucket: "16:00-17:00",
        locked: true,
        containsPortrait: true,
        negativeSpaceZones: ["top_left", "top_center"],
        supportsPersonMatte: true,
        containsPet: false,
        groupScale: "solo",
      },
    ],
  });
  assert.deepEqual(spatialPayloadErrs, []);

  const badZoneErrs = validatePrivacyPayload({
    tripId: "trip_spatial_bad",
    userConfirmedAudit: true,
    frames: [
      {
        assetToken: "asset://trip_spatial_bad/f1",
        aspectRatio: 0.75,
        orientation: "portrait",
        aestheticsScore: 0.9,
        sharpnessScore: 0.8,
        sceneCategory: "portrait",
        semanticTags: ["portrait"],
        dominantPalette: ["#243547"],
        saliencyBox: { x: 0.2, y: 0.25, width: 0.6, height: 0.65 },
        clusterId: "c1",
        isCulled: false,
        relativeStopLabel: "Stop 01",
        capturedTimeBucket: "16:00-17:00",
        locked: false,
        negativeSpaceZones: ["center_face_box"],
      },
    ],
  });
  assert.ok(badZoneErrs.includes("INVALID_NEGATIVE_SPACE_ZONES"));

  assert.deepEqual(
    validateUpstreamAction({
      threadId: "thread_spatial",
      surfaceId: "surf_spatial",
      actionId: "relayout_artboard_deck",
      payload: { prompt: "换成暗调多页刊" },
    }),
    [],
  );

  const makePage = (id, asset) => ({
    schema: "foliozero.artboard/1.0",
    id,
    direction: {
      title: "Page",
      concept: "Freeform",
      voice: "Calm",
      why: "Test",
      axes: {
        layout: "freeform",
        palette: "warm",
        type: "SongtiSC",
        material: "paper",
        density: "airy",
        voice: "zine",
      },
    },
    canvas: { width: 1200, height: 1600, publishMode: "carousel34", background: "#F5F0E6" },
    designSystem: {
      palette: { ink: "#22201E" },
      fonts: { h: { family: "SongtiSC", weight: "bold", size: 48, fill: "ink" } },
    },
    nodes: [
      { type: "photo", id: "p1", role: "hero", x: 80, y: 120, w: 1040, h: 1100, asset, cropIntent: "keepAllFaces" },
      { type: "text", id: "t1", role: "headline", x: 80, y: 1280, w: 900, h: 90, text: "标题", style: "h" },
    ],
  });

  const validDeck = {
    schema: "foliozero.artboard-deck/1.0",
    id: "deck_1",
    title: "天台人像小刊",
    concept: "双页自由分镜",
    pages: [
      makePage("p1", "asset://trip_spatial_deck/f1"),
      makePage("p2", "asset://trip_spatial_deck/f2"),
    ],
    post: { title: "天台人像小刊", caption: "双页记录", hashtags: ["#零印"] },
  };
  assert.deepEqual(validateArtboardDeck(validDeck, { requireOpaqueAssetTokens: true }), []);

  const streamErrs = validateStreamEvents([
    { type: "RUN_STARTED", seq: 1, timestamp: 1, threadId: "th", runId: "r1" },
    {
      type: "STATE_SNAPSHOT",
      seq: 2,
      timestamp: 2,
      threadId: "th",
      runId: "r1",
      snapshot: {
        lockedAssets: {
          "asset://trip_spatial_deck/f1": { locked: true, role: "cover" },
        },
      },
    },
    {
      type: "CUSTOM",
      seq: 3,
      timestamp: 3,
      threadId: "th",
      runId: "r1",
      name: "foliozero.artboard.v1",
      value: { updateArtboardDeck: { surfaceId: "surf_1", deck: validDeck } },
    },
    {
      type: "CUSTOM",
      seq: 4,
      timestamp: 4,
      threadId: "th",
      runId: "r1",
      name: "foliozero.artboard.v1",
      value: {
        patchArtboardDeck: {
          surfaceId: "surf_1",
          patches: [{ op: "replace", path: "/title", value: "天台人像新刊" }],
        },
      },
    },
    { type: "RUN_FINISHED", seq: 5, timestamp: 5, threadId: "th", runId: "r1" },
  ]);
  assert.deepEqual(streamErrs, []);
});
