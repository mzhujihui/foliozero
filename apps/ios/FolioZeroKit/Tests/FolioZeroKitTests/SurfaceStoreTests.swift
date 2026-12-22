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
}
