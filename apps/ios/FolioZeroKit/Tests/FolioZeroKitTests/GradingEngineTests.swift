import XCTest
@testable import FolioZeroKit

final class GradingEngineTests: XCTestCase {
    func testKyotoGroupGradePlanMatchesJavaScriptEngine1To1() throws {
        // Matches fixtures/golden/kyoto-citywalk-input.json and kyoto-citywalk-session.jsonl
        var frames = BuiltInFixtures.kyotoFrames()
        frames[0].locked = false

        let plan = try GradingEngine.computeGroupGradePlan(
            frames: frames,
            referenceAssetToken: BuiltInFixtures.heroToken
        )

        XCTAssertEqual(plan.algorithm, "deterministic_group_grade_sync")
        XCTAssertEqual(plan.version, "1.0")
        XCTAssertEqual(plan.referenceGrade, ManualGrade(tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12))
        XCTAssertEqual(plan.targets.count, 2)

        // Same-lighting daylight target keeps 1.0 damping
        let archTarget = try XCTUnwrap(plan.targets.first(where: { $0.assetToken == BuiltInFixtures.archToken }))
        XCTAssertEqual(archTarget.dampingFactor, 1.0, accuracy: 0.0001)
        XCTAssertEqual(archTarget.appliedGrade, ManualGrade(tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12))

        // Cross-lighting golden_hour target uses 0.85 damping with round-away-from-zero:
        // -650 * 0.85 = -552.5 -> -553; 0.16 * 0.85 = 0.136 -> 0.14; 0.08 * 0.85 = 0.068 -> 0.07; 0.12 * 0.85 = 0.102 -> 0.10
        let cafeTarget = try XCTUnwrap(plan.targets.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken }))
        XCTAssertEqual(cafeTarget.dampingFactor, 0.85, accuracy: 0.0001)
        XCTAssertEqual(cafeTarget.appliedGrade, ManualGrade(tempDeltaK: -553, contrast: 0.14, fade: 0.07, grain: 0.10))

        // Night scene must be auto-excluded
        let nightExcluded = try XCTUnwrap(plan.excluded.first(where: { $0.assetToken == BuiltInFixtures.nightToken }))
        XCTAssertEqual(nightExcluded.reasonCode, .autoExcludedNightScene)

        // Culled frames must be excluded with CULLED
        let culledReasons = plan.excluded.filter { $0.reasonCode == .culled }
        XCTAssertEqual(culledReasons.count, 2)
    }

    func testPortraitAndLockedFramesAutoExcluded() throws {
        var frames = BuiltInFixtures.kyotoFrames()
        frames[1].locked = true
        frames.append(
            SemanticFrame(
                assetToken: "asset://kyoto_citywalk_01/portrait_friend",
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.9,
                sharpnessScore: 0.9,
                sceneCategory: .portrait,
                semanticTags: ["portrait"],
                dominantPalette: ["#D9C3B0"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.1, width: 0.6, height: 0.7),
                clusterId: "cluster_p",
                isCulled: false,
                relativeStopLabel: "Stop 05",
                capturedTimeBucket: "17:00-17:30",
                locked: false
            )
        )

        let plan = try GradingEngine.computeGroupGradePlan(
            frames: frames,
            referenceAssetToken: BuiltInFixtures.heroToken
        )

        XCTAssertTrue(plan.excluded.contains(where: { $0.assetToken == BuiltInFixtures.archToken && $0.reasonCode == .userLocked }))
        XCTAssertTrue(plan.excluded.contains(where: { $0.assetToken == "asset://kyoto_citywalk_01/portrait_friend" && $0.reasonCode == .autoExcludedPortrait }))
        XCTAssertEqual(plan.targets.count, 1)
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
        XCTAssertNil(applied.first(where: { $0.assetToken == BuiltInFixtures.nightToken })?.manualGrade)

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
