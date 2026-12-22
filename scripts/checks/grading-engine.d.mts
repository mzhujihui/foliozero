export type SceneCategory = "daylight" | "golden_hour" | "night_scene" | "indoor" | "portrait";

export interface GradeVector {
  tempDeltaK: number;
  contrast: number;
  fade: number;
  grain: number;
  exposureEv?: number;
}

export interface GradableFrame {
  assetToken: string;
  sceneCategory: SceneCategory;
  isCulled: boolean;
  cullReason?: string;
  locked: boolean;
  manualGrade?: GradeVector;
  [key: string]: unknown;
}

export interface GradeSyncOptions {
  referenceGrade?: GradeVector;
  includeIndoor?: boolean;
  excludeLockedFrames?: boolean;
  excludeCulledFrames?: boolean;
  crossLightingDamping?: number;
  userExcludedAssetTokens?: string[];
}

export interface GradeTarget {
  assetToken: string;
  sceneCategory: "daylight" | "golden_hour" | "indoor";
  dampingFactor: number;
  appliedGrade: GradeVector;
}

export type GradeExcludeReasonCode =
  | "AUTO_EXCLUDED_NIGHT_SCENE"
  | "AUTO_EXCLUDED_PORTRAIT"
  | "AUTO_EXCLUDED_INDOOR"
  | "USER_LOCKED"
  | "USER_EXCLUDED"
  | "CULLED";

export interface GradeExclusion {
  assetToken: string;
  sceneCategory: SceneCategory;
  reasonCode: GradeExcludeReasonCode;
  reason: string;
}

export interface GroupGradePlan {
  algorithm: "deterministic_group_grade_sync";
  version: "1.0";
  referenceAssetToken: string;
  referenceSceneCategory: SceneCategory;
  referenceGrade: GradeVector;
  eligibleSceneCategories: Array<"daylight" | "golden_hour" | "indoor">;
  autoExcludeSceneCategories: Array<"night_scene" | "portrait" | "indoor">;
  crossLightingDamping: number;
  excludeLockedFrames: boolean;
  excludeCulledFrames: boolean;
  userExcludedAssetTokens: string[];
  supportsUndoSnapshot: true;
  targets: GradeTarget[];
  excluded: GradeExclusion[];
}

export interface GradeUndoSnapshot {
  snapshotId: string;
  createdAt: number;
  referenceAssetToken: string;
  affectedTokens: string[];
  previousGrades: Record<string, GradeVector | null>;
}

export declare function clampGrade(rawGrade: Partial<GradeVector>): GradeVector;

export declare function computeGroupGradePlan(
  frames: GradableFrame[],
  referenceAssetToken: string,
  options?: GradeSyncOptions,
): GroupGradePlan;

export declare function applyGradePlanWithUndo<T extends GradableFrame>(
  frames: T[],
  plan: GroupGradePlan,
): { nextFrames: T[]; undoSnapshot: GradeUndoSnapshot };

export declare function undoGradePlan<T extends GradableFrame>(
  frames: T[],
  undoSnapshot: GradeUndoSnapshot,
): T[];
