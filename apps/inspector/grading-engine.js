// AUTO-SYNCED from scripts/checks/grading-engine.mjs by apps/inspector/build.mjs.
// Do not hand-edit; run `pnpm run build:inspector` to re-sync.

/**
 * FolioZero Deterministic On-Device Group Grading Engine
 * Mirrors spec/grading-math.schema.json with zero LLM arithmetic hallucination.
 */

export const GRADE_BOUNDS = Object.freeze({
  tempDeltaK: [-2000, 2000],
  contrast: [-1, 1],
  fade: [0, 1],
  grain: [0, 1],
  exposureEv: [-3, 3],
});

export const DEFAULT_ELIGIBLE_SCENES = Object.freeze(["daylight", "golden_hour"]);
export const DEFAULT_AUTO_EXCLUDE_SCENES = Object.freeze(["night_scene", "portrait"]);
export const DEFAULT_CROSS_LIGHTING_DAMPING = 0.85;

function roundAwayFromZero(value) {
  if (!Number.isFinite(value) || value === 0) return 0;
  return Math.sign(value) * Math.round(Math.abs(value));
}

function roundTo(value, decimals = 2) {
  if (!Number.isFinite(value) || value === 0) return 0;
  const scale = 10 ** decimals;
  return (Math.sign(value) * Math.round(Math.abs(value) * scale)) / scale;
}

function clamp(value, min, max) {
  if (!Number.isFinite(value)) return min;
  return Math.max(min, Math.min(max, value));
}

export function clampGrade(rawGrade) {
  if (!rawGrade || typeof rawGrade !== "object") {
    throw new Error("INVALID_GRADE_VECTOR");
  }
  const result = {
    tempDeltaK: roundAwayFromZero(
      clamp(Number(rawGrade.tempDeltaK ?? 0), GRADE_BOUNDS.tempDeltaK[0], GRADE_BOUNDS.tempDeltaK[1]),
    ),
    contrast: roundTo(
      clamp(Number(rawGrade.contrast ?? 0), GRADE_BOUNDS.contrast[0], GRADE_BOUNDS.contrast[1]),
      2,
    ),
    fade: roundTo(
      clamp(Number(rawGrade.fade ?? 0), GRADE_BOUNDS.fade[0], GRADE_BOUNDS.fade[1]),
      2,
    ),
    grain: roundTo(
      clamp(Number(rawGrade.grain ?? 0), GRADE_BOUNDS.grain[0], GRADE_BOUNDS.grain[1]),
      2,
    ),
  };
  if (rawGrade.exposureEv !== undefined && rawGrade.exposureEv !== null) {
    result.exposureEv = roundTo(
      clamp(Number(rawGrade.exposureEv), GRADE_BOUNDS.exposureEv[0], GRADE_BOUNDS.exposureEv[1]),
      2,
    );
  }
  return result;
}

function scaleGrade(grade, factor) {
  const scaled = {
    tempDeltaK: roundAwayFromZero(grade.tempDeltaK * factor),
    contrast: roundTo(grade.contrast * factor, 2),
    fade: roundTo(grade.fade * factor, 2),
    grain: roundTo(grade.grain * factor, 2),
  };
  if (grade.exposureEv !== undefined) {
    scaled.exposureEv = roundTo(grade.exposureEv * factor, 2);
  }
  return clampGrade(scaled);
}

export function computeGroupGradePlan(frames, referenceAssetToken, options = {}) {
  if (!Array.isArray(frames) || frames.length === 0) {
    throw new Error("EMPTY_FRAMES_LIST");
  }

  const refFrame = frames.find((f) => f.assetToken === referenceAssetToken);
  if (!refFrame) {
    throw new Error(`REFERENCE_FRAME_NOT_FOUND:${referenceAssetToken}`);
  }

  const rawRefGrade = options.referenceGrade ?? refFrame.manualGrade;
  if (!rawRefGrade) {
    throw new Error(`REFERENCE_GRADE_MISSING:${referenceAssetToken}`);
  }
  const referenceGrade = clampGrade(rawRefGrade);

  const includeIndoor = Boolean(options.includeIndoor);
  const excludeLockedFrames = options.excludeLockedFrames !== false;
  const excludeCulledFrames = options.excludeCulledFrames !== false;
  const crossLightingDamping = clamp(
    Number(options.crossLightingDamping ?? DEFAULT_CROSS_LIGHTING_DAMPING),
    0.1,
    1.0,
  );
  const userExcludedSet = new Set(options.userExcludedAssetTokens ?? []);

  const eligibleSceneCategories = includeIndoor
    ? ["daylight", "golden_hour", "indoor"]
    : ["daylight", "golden_hour"];
  const autoExcludeSceneCategories = includeIndoor
    ? ["night_scene", "portrait"]
    : ["night_scene", "portrait"];

  const targets = [];
  const excluded = [];

  for (const frame of frames) {
    if (frame.assetToken === referenceAssetToken) {
      continue;
    }

    if (excludeCulledFrames && frame.isCulled) {
      const detail = frame.cullReason ? `（${frame.cullReason}）` : "";
      excluded.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        reasonCode: "CULLED",
        reason: `已在端侧预筛淘汰${detail}`,
      });
      continue;
    }

    if (excludeLockedFrames && frame.locked) {
      excluded.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        reasonCode: "USER_LOCKED",
        reason: "用户已锁定该照片参数，自动排除以避免覆盖手调效果",
      });
      continue;
    }

    if (userExcludedSet.has(frame.assetToken)) {
      excluded.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        reasonCode: "USER_EXCLUDED",
        reason: "用户已手动取消该照片的同组调色同步",
      });
      continue;
    }

    if (frame.sceneCategory === "night_scene") {
      excluded.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        reasonCode: "AUTO_EXCLUDED_NIGHT_SCENE",
        reason: "夜景高光与暗部色温特征不同，自动排除以保护夜景氛围",
      });
      continue;
    }

    if (frame.sceneCategory === "portrait") {
      excluded.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        reasonCode: "AUTO_EXCLUDED_PORTRAIT",
        reason: "人像肤色对白平衡偏移敏感，自动排除以保护自然肤色",
      });
      continue;
    }

    if (frame.sceneCategory === "indoor" && !includeIndoor) {
      excluded.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        reasonCode: "AUTO_EXCLUDED_INDOOR",
        reason: "室内混合光源易偏色，默认排除自动同步",
      });
      continue;
    }

    if (eligibleSceneCategories.includes(frame.sceneCategory)) {
      const sameLighting = frame.sceneCategory === refFrame.sceneCategory;
      const dampingFactor = sameLighting ? 1 : crossLightingDamping;
      targets.push({
        assetToken: frame.assetToken,
        sceneCategory: frame.sceneCategory,
        dampingFactor,
        appliedGrade: scaleGrade(referenceGrade, dampingFactor),
      });
    }
  }

  return {
    algorithm: "deterministic_group_grade_sync",
    version: "1.0",
    referenceAssetToken,
    referenceSceneCategory: refFrame.sceneCategory,
    referenceGrade,
    eligibleSceneCategories,
    autoExcludeSceneCategories,
    crossLightingDamping,
    excludeLockedFrames,
    excludeCulledFrames,
    userExcludedAssetTokens: Array.from(userExcludedSet),
    supportsUndoSnapshot: true,
    targets,
    excluded,
  };
}

export function applyGradePlanWithUndo(frames, plan) {
  if (!Array.isArray(frames) || !plan || !Array.isArray(plan.targets)) {
    throw new Error("INVALID_APPLY_GRADE_INPUT");
  }
  const targetByToken = new Map(plan.targets.map((t) => [t.assetToken, t.appliedGrade]));
  const previousGrades = {};
  const nextFrames = frames.map((frame) => {
    const applied = targetByToken.get(frame.assetToken);
    if (!applied) return { ...frame };
    previousGrades[frame.assetToken] = frame.manualGrade ? { ...frame.manualGrade } : null;
    return {
      ...frame,
      manualGrade: { ...applied },
    };
  });

  const undoSnapshot = {
    snapshotId: `undo_${Date.now()}`,
    createdAt: Date.now(),
    referenceAssetToken: plan.referenceAssetToken,
    affectedTokens: Object.keys(previousGrades),
    previousGrades,
  };

  return { nextFrames, undoSnapshot };
}

export function undoGradePlan(frames, undoSnapshot) {
  if (!Array.isArray(frames) || !undoSnapshot || typeof undoSnapshot.previousGrades !== "object") {
    throw new Error("INVALID_UNDO_SNAPSHOT");
  }
  return frames.map((frame) => {
    if (!Object.prototype.hasOwnProperty.call(undoSnapshot.previousGrades, frame.assetToken)) {
      return { ...frame };
    }
    const prev = undoSnapshot.previousGrades[frame.assetToken];
    const restored = { ...frame };
    if (prev === null || prev === undefined) {
      delete restored.manualGrade;
    } else {
      restored.manualGrade = { ...prev };
    }
    return restored;
  });
}
