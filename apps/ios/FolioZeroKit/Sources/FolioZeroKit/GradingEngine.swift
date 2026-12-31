import Foundation

/// Deterministic On-Device Group Grading Engine.
/// Mathematically 1:1 aligned with scripts/checks/grading-engine.mjs and spec/grading-math.schema.json.
public enum GradingEngine {
    public enum EngineError: Error, Equatable, LocalizedError {
        case emptyFramesList
        case referenceFrameNotFound(String)
        case referenceGradeMissing(String)

        public var errorDescription: String? {
            switch self {
            case .emptyFramesList: return "EMPTY_FRAMES_LIST"
            case .referenceFrameNotFound(let token): return "REFERENCE_FRAME_NOT_FOUND:\(token)"
            case .referenceGradeMissing(let token): return "REFERENCE_GRADE_MISSING:\(token)"
            }
        }
    }

    public struct Options: Sendable, Equatable {
        public var referenceGrade: ManualGrade?
        public var includeIndoor: Bool
        public var excludeLockedFrames: Bool
        public var excludeCulledFrames: Bool
        public var crossLightingDamping: Double
        public var userExcludedAssetTokens: [String]

        public init(
            referenceGrade: ManualGrade? = nil,
            includeIndoor: Bool = false,
            excludeLockedFrames: Bool = true,
            excludeCulledFrames: Bool = true,
            crossLightingDamping: Double = 0.85,
            userExcludedAssetTokens: [String] = []
        ) {
            self.referenceGrade = referenceGrade
            self.includeIndoor = includeIndoor
            self.excludeLockedFrames = excludeLockedFrames
            self.excludeCulledFrames = excludeCulledFrames
            self.crossLightingDamping = crossLightingDamping
            self.userExcludedAssetTokens = userExcludedAssetTokens
        }
    }

    public static let tempBounds: ClosedRange<Double> = -2000...2000
    public static let contrastBounds: ClosedRange<Double> = -1...1
    public static let fadeBounds: ClosedRange<Double> = 0...1
    public static let grainBounds: ClosedRange<Double> = 0...1
    public static let exposureBounds: ClosedRange<Double> = -3...3
    public static let defaultCrossLightingDamping: Double = 0.85

    /// Mirrors JS: `Math.sign(value) * Math.round(Math.abs(value))`
    public static func roundAwayFromZero(_ value: Double) -> Int {
        guard value.isFinite, value != 0 else { return 0 }
        let sign = value < 0 ? -1.0 : 1.0
        let rounded = abs(value).rounded(.toNearestOrAwayFromZero)
        return Int(sign * rounded)
    }

    /// Mirrors JS: `(Math.sign(value) * Math.round(Math.abs(value) * scale)) / scale`
    public static func roundTo(_ value: Double, decimals: Int = 2) -> Double {
        guard value.isFinite, value != 0 else { return 0 }
        let scale = pow(10.0, Double(decimals))
        let sign = value < 0 ? -1.0 : 1.0
        let rounded = (abs(value) * scale).rounded(.toNearestOrAwayFromZero)
        let result = (sign * rounded) / scale
        return result == 0 ? 0 : result
    }

    public static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    public static func clampGrade(_ raw: ManualGrade) -> ManualGrade {
        let clampedTemp = roundAwayFromZero(clamp(Double(raw.tempDeltaK), to: tempBounds))
        let clampedContrast = roundTo(clamp(raw.contrast, to: contrastBounds), decimals: 2)
        let clampedFade = roundTo(clamp(raw.fade, to: fadeBounds), decimals: 2)
        let clampedGrain = roundTo(clamp(raw.grain, to: grainBounds), decimals: 2)
        let clampedExposure: Double? = raw.exposureEv.map {
            roundTo(clamp($0, to: exposureBounds), decimals: 2)
        }
        return ManualGrade(
            tempDeltaK: clampedTemp,
            contrast: clampedContrast,
            fade: clampedFade,
            grain: clampedGrain,
            exposureEv: clampedExposure
        )
    }

    public static func scaleGrade(_ grade: ManualGrade, factor: Double) -> ManualGrade {
        let scaled = ManualGrade(
            tempDeltaK: roundAwayFromZero(Double(grade.tempDeltaK) * factor),
            contrast: roundTo(grade.contrast * factor, decimals: 2),
            fade: roundTo(grade.fade * factor, decimals: 2),
            grain: roundTo(grade.grain * factor, decimals: 2),
            exposureEv: grade.exposureEv.map { roundTo($0 * factor, decimals: 2) }
        )
        return clampGrade(scaled)
    }

    public static func computeGroupGradePlan(
        frames: [SemanticFrame],
        referenceAssetToken: String,
        options: Options = Options()
    ) throws -> GroupGradePlan {
        guard !frames.isEmpty else {
            throw EngineError.emptyFramesList
        }
        guard let refFrame = frames.first(where: { $0.assetToken == referenceAssetToken }) else {
            throw EngineError.referenceFrameNotFound(referenceAssetToken)
        }
        guard let rawRefGrade = options.referenceGrade ?? refFrame.manualGrade else {
            throw EngineError.referenceGradeMissing(referenceAssetToken)
        }

        let referenceGrade = clampGrade(rawRefGrade)
        let crossLightingDamping = clamp(options.crossLightingDamping, to: 0.1...1.0)
        let userExcludedSet = Set(options.userExcludedAssetTokens)

        let eligibleSceneCategories: [SceneCategory] = options.includeIndoor
            ? [.daylight, .goldenHour, .indoor]
            : [.daylight, .goldenHour]
        let autoExcludeSceneCategories: [SceneCategory] = [.nightScene, .portrait]

        var targets: [GroupGradeTarget] = []
        var excluded: [GroupGradeExcluded] = []

        for frame in frames {
            if frame.assetToken == referenceAssetToken {
                continue
            }

            if options.excludeCulledFrames && frame.isCulled {
                let detail = frame.cullReason.map { FolioL10n.isEnglish ? " (\($0))" : "（\($0)）" } ?? ""
                excluded.append(GroupGradeExcluded(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    reasonCode: .culled,
                    reason: fzL("grading_engine.culled", detail)
                ))
                continue
            }

            if options.excludeLockedFrames && frame.locked {
                excluded.append(GroupGradeExcluded(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    reasonCode: .userLocked,
                    reason: fzL("grading_engine.locked")
                ))
                continue
            }

            if userExcludedSet.contains(frame.assetToken) {
                excluded.append(GroupGradeExcluded(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    reasonCode: .userExcluded,
                    reason: fzL("grading_engine.user_excluded")
                ))
                continue
            }

            if frame.sceneCategory == .nightScene {
                excluded.append(GroupGradeExcluded(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    reasonCode: .autoExcludedNightScene,
                    reason: fzL("grading_engine.night")
                ))
                continue
            }

            if frame.sceneCategory == .portrait {
                excluded.append(GroupGradeExcluded(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    reasonCode: .autoExcludedPortrait,
                    reason: fzL("grading_engine.portrait")
                ))
                continue
            }

            if frame.sceneCategory == .indoor && !options.includeIndoor {
                excluded.append(GroupGradeExcluded(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    reasonCode: .autoExcludedIndoor,
                    reason: fzL("grading_engine.indoor")
                ))
                continue
            }

            if eligibleSceneCategories.contains(frame.sceneCategory) {
                let sameLighting = frame.sceneCategory == refFrame.sceneCategory
                let dampingFactor = sameLighting ? 1.0 : crossLightingDamping
                targets.append(GroupGradeTarget(
                    assetToken: frame.assetToken,
                    sceneCategory: frame.sceneCategory,
                    dampingFactor: dampingFactor,
                    appliedGrade: scaleGrade(referenceGrade, factor: dampingFactor)
                ))
            }
        }

        return GroupGradePlan(
            algorithm: "deterministic_group_grade_sync",
            version: "1.0",
            referenceAssetToken: referenceAssetToken,
            referenceSceneCategory: refFrame.sceneCategory,
            referenceGrade: referenceGrade,
            eligibleSceneCategories: eligibleSceneCategories,
            autoExcludeSceneCategories: autoExcludeSceneCategories,
            crossLightingDamping: crossLightingDamping,
            excludeLockedFrames: options.excludeLockedFrames,
            excludeCulledFrames: options.excludeCulledFrames,
            userExcludedAssetTokens: options.userExcludedAssetTokens,
            supportsUndoSnapshot: true,
            targets: targets,
            excluded: excluded
        )
    }

    public static func applyGradePlanWithUndo(
        frames: [SemanticFrame],
        plan: GroupGradePlan
    ) -> (nextFrames: [SemanticFrame], undoSnapshot: GradeUndoSnapshot) {
        let targetByToken = Dictionary(uniqueKeysWithValues: plan.targets.map { ($0.assetToken, $0.appliedGrade) })
        var previousGrades: [String: ManualGrade?] = [:]
        var affectedTokens: [String] = []

        let nextFrames: [SemanticFrame] = frames.map { frame in
            guard let applied = targetByToken[frame.assetToken] else {
                return frame
            }
            previousGrades[frame.assetToken] = frame.manualGrade
            affectedTokens.append(frame.assetToken)
            var updated = frame
            updated.manualGrade = applied
            return updated
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let snapshot = GradeUndoSnapshot(
            snapshotId: "undo_\(nowMs)",
            createdAt: nowMs,
            referenceAssetToken: plan.referenceAssetToken,
            affectedTokens: affectedTokens,
            previousGrades: previousGrades
        )

        return (nextFrames, snapshot)
    }

    public static func undoGradePlan(
        frames: [SemanticFrame],
        snapshot: GradeUndoSnapshot
    ) -> [SemanticFrame] {
        frames.map { frame in
            guard snapshot.previousGrades.keys.contains(frame.assetToken) else {
                return frame
            }
            var restored = frame
            restored.manualGrade = snapshot.previousGrades[frame.assetToken] ?? nil
            return restored
        }
    }
}
