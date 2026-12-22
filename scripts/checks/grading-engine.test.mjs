import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  applyGradePlanWithUndo,
  clampGrade,
  computeGroupGradePlan,
  undoGradePlan,
} from "./grading-engine.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "../..");

function loadKyotoFrames() {
  return JSON.parse(
    fs.readFileSync(path.join(ROOT, "fixtures/golden/kyoto-citywalk-input.json"), "utf8"),
  ).frames;
}

test("kyoto golden batch syncs daylight/golden_hour and auto-excludes night_scene & culled frames", () => {
  const frames = loadKyotoFrames();
  const plan = computeGroupGradePlan(frames, "asset://kyoto_citywalk_01/kyoto_alley_hero");

  assert.equal(plan.algorithm, "deterministic_group_grade_sync");
  assert.equal(plan.supportsUndoSnapshot, true);
  assert.equal(plan.targets.length, 2);

  const museum = plan.targets.find((t) => t.assetToken.endsWith("/museum_concrete_sky"));
  assert.ok(museum);
  assert.equal(museum.dampingFactor, 1);
  assert.deepEqual(museum.appliedGrade, {
    tempDeltaK: -650,
    contrast: 0.16,
    fade: 0.08,
    grain: 0.12,
  });

  const cafe = plan.targets.find((t) => t.assetToken.endsWith("/cafe_travertine_sun"));
  assert.ok(cafe);
  assert.equal(cafe.dampingFactor, 0.85);
  assert.deepEqual(cafe.appliedGrade, {
    tempDeltaK: -553,
    contrast: 0.14,
    fade: 0.07,
    grain: 0.1,
  });

  const night = plan.excluded.find((e) => e.assetToken.endsWith("/lantern_rain_night"));
  assert.ok(night);
  assert.equal(night.reasonCode, "AUTO_EXCLUDED_NIGHT_SCENE");

  const culled = plan.excluded.filter((e) => e.reasonCode === "CULLED");
  assert.equal(culled.length, 2);
});

test("auto-excludes portrait and indoor by default, and protects locked or user-excluded frames", () => {
  const frames = [
    {
      assetToken: "asset://trip_02/ref_day",
      sceneCategory: "daylight",
      isCulled: false,
      locked: false,
      manualGrade: { tempDeltaK: -400, contrast: 0.2, fade: 0.05, grain: 0.1 },
    },
    {
      assetToken: "asset://trip_02/portrait_01",
      sceneCategory: "portrait",
      isCulled: false,
      locked: false,
    },
    {
      assetToken: "asset://trip_02/indoor_01",
      sceneCategory: "indoor",
      isCulled: false,
      locked: false,
    },
    {
      assetToken: "asset://trip_02/locked_day",
      sceneCategory: "daylight",
      isCulled: false,
      locked: true,
      manualGrade: { tempDeltaK: 300, contrast: 0.05, fade: 0.0, grain: 0.0 },
    },
    {
      assetToken: "asset://trip_02/manual_skip_day",
      sceneCategory: "daylight",
      isCulled: false,
      locked: false,
    },
  ];

  const plan = computeGroupGradePlan(frames, "asset://trip_02/ref_day", {
    userExcludedAssetTokens: ["asset://trip_02/manual_skip_day"],
  });

  assert.equal(plan.targets.length, 0);
  const codesByToken = Object.fromEntries(
    plan.excluded.map((e) => [e.assetToken.split("/").pop(), e.reasonCode]),
  );
  assert.deepEqual(codesByToken, {
    portrait_01: "AUTO_EXCLUDED_PORTRAIT",
    indoor_01: "AUTO_EXCLUDED_INDOOR",
    locked_day: "USER_LOCKED",
    manual_skip_day: "USER_EXCLUDED",
  });
});

test("applyGradePlanWithUndo and undoGradePlan restore previous manual grades losslessly", () => {
  const frames = loadKyotoFrames();
  // Give museum_concrete_sky a pre-existing manual grade to prove lossless restore
  frames[1].manualGrade = { tempDeltaK: 150, contrast: 0.05, fade: 0.02, grain: 0.04 };

  const plan = computeGroupGradePlan(frames, "asset://kyoto_citywalk_01/kyoto_alley_hero");
  const { nextFrames, undoSnapshot } = applyGradePlanWithUndo(frames, plan);

  assert.equal(nextFrames[1].manualGrade.tempDeltaK, -650);
  assert.equal(nextFrames[2].manualGrade.tempDeltaK, -553);
  assert.equal(nextFrames[3].manualGrade, undefined); // night_scene untouched

  const restored = undoGradePlan(nextFrames, undoSnapshot);
  assert.deepEqual(restored[1].manualGrade, { tempDeltaK: 150, contrast: 0.05, fade: 0.02, grain: 0.04 });
  assert.equal(restored[2].manualGrade, undefined);
  assert.equal(restored[3].manualGrade, undefined);
});

test("clampGrade enforces schema bounds without NaN or overflow", () => {
  const clamped = clampGrade({
    tempDeltaK: -9999,
    contrast: 5,
    fade: -0.4,
    grain: 2.5,
    exposureEv: 9,
  });
  assert.deepEqual(clamped, {
    tempDeltaK: -2000,
    contrast: 1,
    fade: 0,
    grain: 1,
    exposureEv: 3,
  });
});
