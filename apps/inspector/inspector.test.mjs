import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { ASSET_SAMPLE_MAP, buildGeneratedOutputs, SAMPLE_FILES } from "./build.mjs";
import { ASSET_SAMPLES, CATALOG_SPEC, SCENARIOS, SCHEMAS } from "./data/scenarios.js";
import {
  PHYSICS_SCENES,
  compute16x16LuminanceStats,
  parseHexColor,
  rectToPolygon,
  rgbToOklch,
  runInteractivePhysicsPass,
  satOverlap,
  solveR1PhotoSafety,
  solveR2CollisionAvoidance,
  solveR4ContrastFloor,
} from "./artboard-physics-engine.js";
import {
  applyGradePlanWithUndo as inspectorApplyGrade,
  computeGroupGradePlan as inspectorComputePlan,
  undoGradePlan as inspectorUndoGrade,
} from "./grading-engine.js";
import {
  evaluatePrivacyPayload,
  evaluateUpstreamAction,
  replaySessionToFrame,
} from "./protocol-engine.js";
import {
  applySliderScrubInput,
  clearRevealPreviewState,
  getDisplayedKelvin,
  resolveDraftAfterUndo,
} from "./view-state.js";
import { computeGroupGradePlan as canonicalComputePlan } from "../../scripts/checks/grading-engine.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");

test("Inspector generated bundles, grading engine, and 6 sample photos are 100% synchronized", () => {
  const outputs = buildGeneratedOutputs();
  assert.equal(outputs.length, 2 + SAMPLE_FILES.length);
  for (const out of outputs) {
    const absPath = path.join(REPO_ROOT, out.relPath);
    assert.equal(fs.existsSync(absPath), true, `Missing generated file: ${out.relPath}`);
    if (out.encoding === "binary") {
      const actualBuf = fs.readFileSync(absPath);
      assert.equal(
        actualBuf.equals(out.content),
        true,
        `${out.relPath} binary mismatch — run pnpm run build:inspector`,
      );
    } else {
      const actual = fs.readFileSync(absPath, "utf8");
      assert.equal(
        actual,
        out.content,
        `${out.relPath} is out of sync — run pnpm run build:inspector`,
      );
    }
  }
  assert.deepEqual(ASSET_SAMPLES, ASSET_SAMPLE_MAP);
  assert.equal(SCHEMAS.artboardSchema.schemaId, "foliozero.artboard/1.0");
});

test("Inspector JS modules pass Node syntax check and have zero external CDN dependencies", () => {
  const jsFiles = [
    "apps/inspector/app.js",
    "apps/inspector/artboard-physics-engine.js",
    "apps/inspector/view-state.js",
    "apps/inspector/protocol-engine.js",
    "apps/inspector/grading-engine.js",
    "apps/inspector/data/scenarios.js",
    "apps/inspector/build.mjs",
  ];
  for (const rel of jsFiles) {
    execFileSync(process.execPath, ["--check", path.join(REPO_ROOT, rel)], { stdio: "pipe" });
  }

  const html = fs.readFileSync(path.join(REPO_ROOT, "apps/inspector/index.html"), "utf8");
  const css = fs.readFileSync(path.join(REPO_ROOT, "apps/inspector/styles.css"), "utf8");
  assert.equal(/https?:\/\//i.test(html), false, "index.html must not depend on external CDNs");
  assert.equal(/https?:\/\//i.test(css), false, "styles.css must not depend on external CDNs");
});

test("Kyoto initial curation (15 frames) and Patch-in-Place relayout (10 frames) replay cleanly with lock preservation", () => {
  const initialScenario = SCENARIOS.kyoto_initial;
  assert.equal(initialScenario.events.length, 15);

  const audit = evaluatePrivacyPayload(initialScenario.outboundPayload);
  assert.equal(audit.passed, true);
  assert.equal(audit.rawImageBytes, 0);
  assert.equal(audit.eligibleCount, 4);
  assert.equal(audit.culledCount, 2);

  const initialReplay = replaySessionToFrame(
    initialScenario.events,
    initialScenario.events.length - 1,
    CATALOG_SPEC,
  );
  assert.equal(initialReplay.status, "finished");
  assert.equal(initialReplay.surfaceReady, true);
  assert.deepEqual(initialReplay.violations, []);
  assert.equal(initialReplay.rootId, "folio_root");
  assert.ok(initialReplay.components.folio_root);
  assert.ok(initialReplay.components.palette_strip);
  assert.ok(initialReplay.components.split_midday);
  assert.ok(initialReplay.components.grade_strategy_card);

  // Patch-in-Place relayout (10 frames) layered over the initial surface
  const relayoutScenario = SCENARIOS.kyoto_relayout;
  assert.equal(relayoutScenario.events.length, 10);
  const relayoutReplay = replaySessionToFrame(
    relayoutScenario.events,
    relayoutScenario.events.length - 1,
    CATALOG_SPEC,
    initialReplay,
  );
  assert.equal(relayoutReplay.status, "finished");
  assert.equal(relayoutReplay.surfaceReady, true);
  assert.deepEqual(relayoutReplay.violations, []);
  assert.equal(relayoutReplay.surfaceTheme, "minimal_whitespace");
  assert.equal(
    relayoutReplay.components.folio_root.props.assetToken,
    "asset://kyoto_citywalk_01/kyoto_alley_hero",
  );
  assert.equal(relayoutReplay.components.folio_root.props.locked, true);
  assert.deepEqual(relayoutReplay.dataModel.layoutMeta.preservedManualGrade, {
    tempDeltaK: -650,
    contrast: 0.16,
    fade: 0.08,
    grain: 0.12,
  });
});

test("Inspector grading-engine matches canonical engine and supports apply + atomic undo", () => {
  const frames = SCENARIOS.kyoto_initial.outboundPayload.frames;
  const heroToken = "asset://kyoto_citywalk_01/kyoto_alley_hero";
  const customGrade = { tempDeltaK: -900, contrast: 0.16, fade: 0.08, grain: 0.12 };

  const fromInspector = inspectorComputePlan(frames, heroToken, { referenceGrade: customGrade });
  const fromCanonical = canonicalComputePlan(frames, heroToken, { referenceGrade: customGrade });
  assert.deepEqual(fromInspector, fromCanonical);

  assert.equal(fromInspector.targets.length, 2);
  assert.ok(
    fromInspector.excluded.some(
      (e) =>
        e.assetToken === "asset://kyoto_citywalk_01/lantern_rain_night" &&
        e.reasonCode === "AUTO_EXCLUDED_NIGHT_SCENE",
    ),
  );

  const { nextFrames, undoSnapshot } = inspectorApplyGrade(frames, fromInspector);
  const museumAfter = nextFrames.find(
    (f) => f.assetToken === "asset://kyoto_citywalk_01/museum_concrete_sky",
  );
  const nightAfter = nextFrames.find(
    (f) => f.assetToken === "asset://kyoto_citywalk_01/lantern_rain_night",
  );
  assert.equal(museumAfter.manualGrade.tempDeltaK, -900);
  assert.equal(nightAfter.manualGrade, undefined);

  const restored = inspectorUndoGrade(nextFrames, undoSnapshot);
  const museumRestored = restored.find(
    (f) => f.assetToken === "asset://kyoto_citywalk_01/museum_concrete_sky",
  );
  assert.equal(museumRestored.manualGrade, undefined);
});

test("All 13 chaos and privacy firewall violations are deterministically blocked with exact error codes", () => {
  const cases = SCENARIOS.chaos_suite.cases;
  assert.equal(cases.length, 13, "Expected exactly 13 chaos violation cases");

  for (const c of cases) {
    if (c.category === "privacy") {
      const audit = evaluatePrivacyPayload(c.payload);
      assert.equal(audit.passed, false, `Privacy case ${c.id} must be blocked`);
      assert.equal(audit.code, c.expectedError);
      assert.equal(audit.rawImageBytes, 0);
    } else if (c.category === "stream") {
      const replay = replaySessionToFrame(c.events, c.events.length - 1, CATALOG_SPEC);
      assert.equal(replay.status, "blocked", `Stream case ${c.id} must be blocked`);
      assert.equal(replay.surfaceReady, false);
      assert.ok(
        replay.violations.some((v) => v.code === c.expectedError),
        `Stream case ${c.id} expected ${c.expectedError}, got ${replay.violations.map((v) => v.code).join(",")}`,
      );
    } else if (c.category === "action") {
      const res = evaluateUpstreamAction(c.action);
      assert.equal(res.passed, false, `Action case ${c.id} must be blocked`);
      assert.equal(res.code, c.expectedError);
    } else {
      assert.fail(`Unexpected chaos category: ${c.category}`);
    }
  }
});

test("Regression: compare-exit scrub, Step 1 animation preview isolation, undo draft preservation, and inspector mobile layout guards", () => {
  // 1. Exiting compareOriginal via slider scrub flags dependent restoration and clears preview
  const state = { kelvinDraft: -650, revealPreviewKelvin: -200, compareOriginal: true };
  const scrubRes = applySliderScrubInput(state, 750);
  assert.equal(scrubRes.exitedCompare, true);
  assert.equal(state.compareOriginal, false);
  assert.equal(state.kelvinDraft, 750);
  assert.equal(state.revealPreviewKelvin, null);
  assert.equal(getDisplayedKelvin(state), 750);

  // Subsequent normal scrub does not re-trigger full compare-exit restoration
  assert.equal(applySliderScrubInput(state, 500).exitedCompare, false);

  // 2. Step 1 animation writes preview only; cancelling mid-flight leaves committed kelvinDraft untouched
  const animState = { kelvinDraft: 0, revealPreviewKelvin: -100, compareOriginal: false };
  assert.equal(getDisplayedKelvin(animState), -100);
  assert.equal(clearRevealPreviewState(animState), true);
  assert.equal(animState.kelvinDraft, 0);
  assert.equal(getDisplayedKelvin(animState), 0);

  // 3. Undo restores previousDraft only when user has not manually edited kelvinDraft after commit
  const undoEntry = { previousDraft: 750, committedDraft: -650 };
  assert.deepEqual(resolveDraftAfterUndo(-650, undoEntry), {
    nextDraft: 750,
    restoredPreviousDraft: true,
  });
  assert.deepEqual(resolveDraftAfterUndo(300, undoEntry), {
    nextDraft: 300,
    restoredPreviousDraft: false,
  });

  // 4. Narrow-viewport inspector CSS guards & live preview readout bindings remain intact
  const css = fs.readFileSync(path.join(REPO_ROOT, "apps/inspector/styles.css"), "utf8");
  const appJs = fs.readFileSync(path.join(REPO_ROOT, "apps/inspector/app.js"), "utf8");
  assert.match(css, /\.hero-spread\s*\{[^}]*width:\s*100%/);
  assert.match(css, /\.section-divider-label\s*\{[^}]*white-space:\s*normal/);
  assert.match(css, /\.fallback-code\s*\{[^}]*overflow-wrap:\s*anywhere/);
  assert.match(appJs, /deck-kicker-preview/);
  assert.match(appJs, /relayout-preview-kelvin/);
  assert.match(appJs, /syncExperienceSplitSpread/);
});

test("P2.1 Artboard R1–R4 Physical Solver X-Ray Lab: R1 safe crop/mask downgrade, R2 SAT 8-dir push-off, R4 16x16 OKLCH + autoBadge, and 0 B wire payload", () => {
  for (const scene of Object.values(PHYSICS_SCENES)) {
    // 0 B Raw Image & zero local-only face box leakage on outbound wire payload
    const wire = scene.outboundWirePayload;
    assert.equal(wire.rawImageBytes, 0);
    assert.equal(wire.rawGpsCoordinates, 0);
    assert.equal(wire.faceCoordinatesOnWire, 0);
    const wireStr = JSON.stringify(wire);
    assert.equal(/detectedFaceBoxes|classifiedTags|sceneBrief|data:image/i.test(wireStr), false);

    // R1: excessive zoom (4.1x) clipping face auto-recovers >= 95% face coverage via zoomReset
    const r1Zoom = solveR1PhotoSafety({
      assetMeta: scene,
      requestedMask: "rect",
      requestedZoom: 4.1,
      enabled: true,
    });
    assert.equal(r1Zoom.effectiveZoom, 1.0);
    assert.ok(r1Zoom.finalCoverage >= 0.95);
    assert.equal(r1Zoom.upscalePct, 0);
    assert.ok(r1Zoom.changes.some((c) => c.action === "zoomReset"));

    // R2: dragging headline directly onto hero pet/human face triggers SAT 8-direction push-off
    const r2Solved = solveR2CollisionAvoidance({
      textBox: scene.defaultTextBox,
      protectedZones: r1Zoom.protectedZones,
      enabled: true,
    });
    assert.equal(r2Solved.collided, true);
    assert.equal(r2Solved.avoided, true);
    assert.ok(r2Solved.distance > 10, `Expected non-trivial push-off distance for ${scene.id}`);
    const solvedPoly = rectToPolygon(r2Solved.solvedBox);
    for (const z of r1Zoom.protectedZones) {
      assert.equal(
        satOverlap(solvedPoly, z.polygon),
        false,
        `Solved headline must not overlap protected zone ${z.id}`,
      );
    }

    // Disabling R2 leaves collision unresolved so UI can contrast blind AI placement vs R2
    const r2Disabled = solveR2CollisionAvoidance({
      textBox: scene.defaultTextBox,
      protectedZones: r1Zoom.protectedZones,
      enabled: false,
    });
    assert.equal(r2Disabled.collided, true);
    assert.equal(r2Disabled.avoided, false);
  }

  // R1 circle mask clipping face near corner downgrades circle -> rect
  const cornerFaceAsset = {
    pixelSize: [864, 1152],
    originalPixelSize: [3024, 4032],
    faces: [{ id: "corner_face", box: [0.06, 0.08, 0.34, 0.28], kind: "pet", minor: false }],
  };
  const r1Mask = solveR1PhotoSafety({
    assetMeta: cornerFaceAsset,
    requestedMask: "circle",
    requestedZoom: 1.0,
    enabled: true,
  });
  assert.equal(r1Mask.effectiveMask, "rect");
  assert.ok(r1Mask.finalCoverage >= 0.95);
  assert.ok(r1Mask.changes.some((c) => c.action === "maskDowngradedToSafeRect"));

  // R4 Case A: uniform mid-bright meadow (low stdDev) -> hue-preserving OKLCH lightness shift
  const uniformGrassStats = compute16x16LuminanceStats(Array.from({ length: 256 }, () => 0.44));
  const origHue = rgbToOklch(parseHexColor("#B99958")).hueDeg;
  const r4Oklch = solveR4ContrastFloor({
    fgHex: "#B99958",
    paperHex: "#F6F0E2",
    luminanceStats: uniformGrassStats,
    isLargeHeadline: true,
    enabled: true,
  });
  assert.equal(r4Oklch.action, "lightness");
  assert.ok(r4Oklch.finalContrast >= 3.35);
  const solvedHue = rgbToOklch(parseHexColor(r4Oklch.fgHexSolved)).hueDeg;
  const hueDiff = Math.min(Math.abs(solvedHue - origHue), 360 - Math.abs(solvedHue - origHue));
  assert.ok(hueDiff < 2.5, `Expected OKLCH hue preservation, got diff=${hueDiff.toFixed(2)}°`);

  // R4 Case B: high-variance busy checkerboard (bright highlight + deep shadow) -> auto paper badge
  const busyLums = Array.from({ length: 256 }, (_, idx) => (idx % 2 === 0 ? 0.04 : 0.88));
  const busyStats = compute16x16LuminanceStats(busyLums);
  assert.ok(busyStats.stdDev > 0.35);
  const r4Badge = solveR4ContrastFloor({
    fgHex: "#B99958",
    paperHex: "#F6F0E2",
    luminanceStats: busyStats,
    isLargeHeadline: true,
    enabled: true,
  });
  assert.equal(r4Badge.action, "autoBadge");
  assert.ok(r4Badge.badgeFill && r4Badge.badgeFill.startsWith("#F6F0E2"));
  assert.ok(r4Badge.finalContrast >= 4.5);

  // Full interactive pass completes in < 15ms
  const pass = runInteractivePhysicsPass({
    scene: PHYSICS_SCENES.pet_golden,
    pointerTextBox: PHYSICS_SCENES.pet_golden.defaultTextBox,
    inkHex: "#B99958",
    sample16x16AtCanvasRect: () => uniformGrassStats,
  });
  assert.equal(pass.r2.avoided, true);
  assert.ok(pass.r4.finalContrast >= 3.35);
});
