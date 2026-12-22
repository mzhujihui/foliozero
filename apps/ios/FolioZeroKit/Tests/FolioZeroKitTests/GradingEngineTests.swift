import XCTest
@testable import FolioZeroKit

final class GradingEngineTests: XCTestCase {
    func testKyoto12FrameGroupGradePlanAutoExcludesPortraitAndBothNightScenes() throws {
        var frames = BuiltInFixtures.kyotoFrames()
        frames[0].locked = false

        let plan = try GradingEngine.computeGroupGradePlan(
            frames: frames,
            referenceAssetToken: BuiltInFixtures.heroToken
        )

        XCTAssertEqual(plan.algorithm, "deterministic_group_grade_sync")
        XCTAssertEqual(plan.version, "1.0")
        XCTAssertEqual(plan.referenceGrade, ManualGrade(tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12))
        // 5 targets: arch, matcha, bamboo (daylight 1.0x) + coffee, tram (golden_hour 0.85x)
        XCTAssertEqual(plan.targets.count, 5)

        // Same-lighting daylight targets keep 1.0 damping
        for token in [BuiltInFixtures.archToken, BuiltInFixtures.matchaToken, BuiltInFixtures.bambooToken] {
            let target = try XCTUnwrap(plan.targets.first(where: { $0.assetToken == token }))
            XCTAssertEqual(target.dampingFactor, 1.0, accuracy: 0.0001)
            XCTAssertEqual(target.appliedGrade, ManualGrade(tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12))
        }

        // Cross-lighting golden_hour targets use 0.85 damping with round-away-from-zero:
        // -650 * 0.85 = -552.5 -> -553; 0.16 * 0.85 = 0.136 -> 0.14; 0.08 * 0.85 = 0.068 -> 0.07; 0.12 * 0.85 = 0.102 -> 0.10
        for token in [BuiltInFixtures.coffeeToken, BuiltInFixtures.tramToken] {
            let target = try XCTUnwrap(plan.targets.first(where: { $0.assetToken == token }))
            XCTAssertEqual(target.dampingFactor, 0.85, accuracy: 0.0001)
            XCTAssertEqual(target.appliedGrade, ManualGrade(tempDeltaK: -553, contrast: 0.14, fade: 0.07, grain: 0.10))
        }

        // Portrait frame must be auto-excluded to protect skin tone
        let portraitExcluded = try XCTUnwrap(plan.excluded.first(where: { $0.assetToken == BuiltInFixtures.portraitToken }))
        XCTAssertEqual(portraitExcluded.reasonCode, .autoExcludedPortrait)

        // BOTH night scenes must be auto-excluded to protect warm ambient lighting
        let nightExcluded = plan.excluded.filter { $0.reasonCode == .autoExcludedNightScene }
        XCTAssertEqual(Set(nightExcluded.map(\.assetToken)), Set([BuiltInFixtures.nightToken, BuiltInFixtures.rainWindowToken]))

        // All 3 culled frames must be excluded with CULLED
        let culledReasons = plan.excluded.filter { $0.reasonCode == .culled }
        XCTAssertEqual(culledReasons.count, 3)
    }

    func testPortraitAndLockedFramesAutoExcluded() throws {
        var frames = BuiltInFixtures.kyotoFrames()
        frames[1].locked = true

        let plan = try GradingEngine.computeGroupGradePlan(
            frames: frames,
            referenceAssetToken: BuiltInFixtures.heroToken
        )

        XCTAssertTrue(plan.excluded.contains(where: { $0.assetToken == BuiltInFixtures.archToken && $0.reasonCode == .userLocked }))
        XCTAssertTrue(plan.excluded.contains(where: { $0.assetToken == BuiltInFixtures.portraitToken && $0.reasonCode == .autoExcludedPortrait }))
        XCTAssertEqual(plan.targets.count, 4)
    }

    func testApplyAndUndoRestoresPreviousGradesExactly() throws {
        let frames = BuiltInFixtures.kyotoFrames()
        let plan = try GradingEngine.computeGroupGradePlan(
            frames: frames,
            referenceAssetToken: BuiltInFixtures.heroToken
        )

        let (applied, undo) = GradingEngine.applyGradePlanWithUndo(frames: frames, plan: plan)
        XCTAssertEqual(applied.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade?.tempDeltaK, -650)
        XCTAssertEqual(applied.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken })?.manualGrade?.tempDeltaK, -553)
        XCTAssertNil(applied.first(where: { $0.assetToken == BuiltInFixtures.portraitToken })?.manualGrade)
        XCTAssertNil(applied.first(where: { $0.assetToken == BuiltInFixtures.nightToken })?.manualGrade)
        XCTAssertNil(applied.first(where: { $0.assetToken == BuiltInFixtures.rainWindowToken })?.manualGrade)

        let restored = GradingEngine.undoGradePlan(frames: applied, snapshot: undo)
        XCTAssertNil(restored.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade)
        XCTAssertNil(restored.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken })?.manualGrade)
    }

    func testGradeClampingRespectsSchemaBounds() {
        let clamped = GradingEngine.clampGrade(
            ManualGrade(tempDeltaK: -9999, contrast: 4.5, fade: -0.4, grain: 2.2, exposureEv: 9.0)
        )
        XCTAssertEqual(clamped.tempDeltaK, -2000)
        XCTAssertEqual(clamped.contrast, 1.0)
        XCTAssertEqual(clamped.fade, 0.0)
        XCTAssertEqual(clamped.grain, 1.0)
        XCTAssertEqual(clamped.exposureEv, 3.0)
    }
}
