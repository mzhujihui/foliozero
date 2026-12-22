import XCTest
@testable import FolioZeroKit

@MainActor
final class SurfaceStoreTests: XCTestCase {
    private func makeTempStorageURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("folio-snapshot.json")
    }

    func testInitialLoadAndDiskPersistenceRoundTrip() {
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)

        XCTAssertEqual(store.snapshot.eligibleFrames.count, 4)
        XCTAssertEqual(store.snapshot.culledFrames.count, 2)
        XCTAssertTrue(store.snapshot.isCoverLocked)

        // Mutate grade + relayout to minimal whitespace
        store.updateManualGrade(
            for: BuiltInFixtures.heroToken,
            grade: ManualGrade(tempDeltaK: -750, contrast: 0.22, fade: 0.12, grain: 0.18)
        )
        let relayoutRes = store.performOfflineRelayout(prompt: "改成极简留白风，保留封面")
        XCTAssertTrue(relayoutRes.committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .minimalWhitespace)
        XCTAssertEqual(store.snapshot.coverAssetToken, BuiltInFixtures.heroToken)

        // Re-instantiate store from same disk path to verify Local-First persistence across launches
        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertEqual(reloaded.snapshot.narrativeStyle, .minimalWhitespace)
        XCTAssertEqual(reloaded.snapshot.coverAssetToken, BuiltInFixtures.heroToken)
        XCTAssertTrue(reloaded.snapshot.isCoverLocked)
        XCTAssertEqual(
            reloaded.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade?.tempDeltaK,
            -750
        )
    }

    func testAtomicRollbackBlocksHostChromeHijackAndPreservesOriginalFolio() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let snapshotBefore = store.snapshot

        let result = store.runChaosSelfTest(.hostChromeHijack)
        XCTAssertFalse(result.committed)
        XCTAssertTrue(result.errors.contains(where: { $0.hasPrefix("HOST_CHROME_FORBIDDEN_IN_CATALOG") }))
        XCTAssertEqual(store.snapshot, snapshotBefore)
        XCTAssertNotNil(store.fallbackAlert)
    }

    func testAtomicRollbackBlocksSeqGapAndLockedCoverOverwrite() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let snapshotBefore = store.snapshot

        let gapRes = store.runChaosSelfTest(.seqGapAttack)
        XCTAssertFalse(gapRes.committed)
        XCTAssertTrue(gapRes.errors.contains(where: { $0.hasPrefix("SEQ_GAP_DETECTED") }))
        XCTAssertEqual(store.snapshot, snapshotBefore)

        let lockRes = store.runChaosSelfTest(.overwriteLockedCover)
        XCTAssertFalse(lockRes.committed)
        XCTAssertTrue(lockRes.errors.contains(where: { $0.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") }))
        XCTAssertEqual(store.snapshot.coverAssetToken, BuiltInFixtures.heroToken)
        XCTAssertTrue(store.snapshot.isCoverLocked)
    }

    func testSingleStepUndoRevertsRelayout() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)

        let res = store.performOfflineRelayout(prompt: "改成极简留白风，保留封面")
        XCTAssertTrue(res.committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .minimalWhitespace)
        XCTAssertTrue(store.canUndoLayout)

        XCTAssertTrue(store.undoLastLayout())
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)
    }

    func testNarrativeAnchorPersistenceAndFirewallRejection() {
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)

        let okErrors = store.setNarrativeAnchor("午后胶片漫步")
        XCTAssertTrue(okErrors.isEmpty)
        XCTAssertEqual(store.snapshot.narrativeAnchor, "午后胶片漫步")

        // Verify persistence and outbound payload inclusion
        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertEqual(reloaded.snapshot.narrativeAnchor, "午后胶片漫步")
        let outbound = reloaded.buildOutboundPrivacyPayload()
        XCTAssertEqual(outbound.narrativeAnchor, "午后胶片漫步")
        XCTAssertTrue(PrivacyFirewall.inspectOutboundPayload(outbound).isAllowed)

        // Verify PII in narrativeAnchor is blocked without mutating previous valid anchor
        let piiErrors = reloaded.setNarrativeAnchor("联系 13800138000 约拍")
        XCTAssertFalse(piiErrors.isEmpty)
        XCTAssertTrue(piiErrors.contains(where: { $0.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") }))
        XCTAssertEqual(reloaded.snapshot.narrativeAnchor, "午后胶片漫步")
    }

    func testDarkroomUngradedRemainsNilAndSilverMonoIsLocalOnly() throws {
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)

        // Architecture frame starts ungraded (nil) and must stay nil if untouched
        let archBefore = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken }))
        XCTAssertNil(archBefore.manualGrade)
        store.commitDarkroomGrade(for: BuiltInFixtures.archToken, grade: nil, isMonochrome: false)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade)

        // Enable Silver Mono locally; must persist on disk and NEVER leak new fields into outbound wire payload
        store.commitDarkroomGrade(for: BuiltInFixtures.archToken, grade: ManualGrade.silverMonoBase, isMonochrome: true)
        XCTAssertTrue(store.isMonochrome(assetToken: BuiltInFixtures.archToken))

        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertTrue(reloaded.isMonochrome(assetToken: BuiltInFixtures.archToken))

        let outbound = reloaded.buildOutboundPrivacyPayload()
        let (encoded, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(outbound)
        XCTAssertTrue(report.isAllowed, "Outbound payload with local monochrome must still pass schema: \(report.violations)")
        let rawJSON = String(data: try XCTUnwrap(encoded), encoding: .utf8) ?? ""
        XCTAssertFalse(rawJSON.contains("monochrome"), "Local monochrome flag must never expand wire schema")
    }

    func testCommitDarkroomGradeAndSyncUsesSingleUndoPathAndKeepsReference() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let undoCountBefore = store.canUndoLayout

        let synced = store.commitDarkroomGradeAndSync(
            referenceToken: BuiltInFixtures.heroToken,
            grade: ManualGrade.kyotoGold,
            isMonochrome: false
        )
        XCTAssertEqual(synced, 2)
        XCTAssertEqual(store.canUndoLayout, undoCountBefore, "Group grade sync should not double-push onto layout undo stack")
        XCTAssertTrue(store.canUndoGrade)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade?.tempDeltaK, 450)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade?.tempDeltaK, 450)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken })?.manualGrade?.tempDeltaK, 383)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.nightToken })?.manualGrade)

        XCTAssertTrue(store.undoLastGradeSync(keepingReferenceToken: BuiltInFixtures.heroToken))
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade?.tempDeltaK, 450)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken })?.manualGrade)
    }

    func testIsolatedChaosSuitePassesAllFiveWithoutMutatingUnlockedLiveCover() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        store.toggleCoverLock()
        XCTAssertFalse(store.snapshot.isCoverLocked)
        let snapshotBefore = store.snapshot

        let results = store.runIsolatedChaosSuite()
        XCTAssertEqual(results.count, 5)
        XCTAssertTrue(results.allSatisfy(\.passed), "All 5 isolated chaos tests must pass: \(results)")
        XCTAssertEqual(store.snapshot, snapshotBefore)
        XCTAssertFalse(store.snapshot.isCoverLocked, "Live unlocked cover must stay unlocked after chaos self-test")
    }

    func testOfflineRelayoutSupportsFourStylesAndRejectsUnrecognizedFreePrompt() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())

        XCTAssertTrue(store.performOfflineRelayout(prompt: "留白").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .minimalWhitespace)

        XCTAssertTrue(store.performOfflineRelayout(prompt: "建筑").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .architecturalZine)

        XCTAssertTrue(store.performOfflineRelayout(prompt: "接触").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .cinematicContact)

        XCTAssertTrue(store.performOfflineRelayout(prompt: "经典").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)

        let unknown = store.performOfflineRelayout(prompt: "赛博朋克霓虹杂志")
        XCTAssertFalse(unknown.committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)
    }

    func testPrintPlanUsesActualHeroSpreadAndGrain1PercentTakesEffect() throws {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let plan = DarkroomRenderer.PrintPlan.build(from: store.snapshot, isDarkTheme: false)
        XCTAssertEqual(plan.includedFrameCount, 4)
        XCTAssertEqual(plan.totalEligibleCount, 4)

        let config = DarkroomRenderer.ExportConfiguration(
            title: store.snapshot.title,
            subtitle: "",
            issueLabel: plan.issueLabel,
            editorialNote: "",
            paletteHexes: store.snapshot.palette,
            frames: store.snapshot.frames,
            isDarkTheme: false,
            printPlan: plan
        )
        let export = try DarkroomRenderer.shared.exportEditorialPoster2048(config: config)
        XCTAssertEqual(export.pixelWidth, 2048)
        XCTAssertGreaterThan(export.pixelHeight, 4400)
        XCTAssertEqual(export.includedFrameCount, 4)

        // Verify 1% grain (0.01) actually modifies output rather than being dropped by >0.01 threshold
        let source = try XCTUnwrap(LocalAssetStore.shared.loadDownsampledCGImage(for: BuiltInFixtures.heroToken, tier: .analysis))
        let onePercentGrain = DarkroomRenderer.shared.renderGradedCGImage(
            source: source,
            grade: ManualGrade(tempDeltaK: 0, contrast: 0, fade: 0, grain: 0.01)
        )
        XCTAssertEqual(onePercentGrain.width, source.width)
        XCTAssertNotEqual(
            onePercentGrain.dataProvider?.data as Data?,
            source.dataProvider?.data as Data?,
            "1% grain step must visibly take effect"
        )
    }
}
