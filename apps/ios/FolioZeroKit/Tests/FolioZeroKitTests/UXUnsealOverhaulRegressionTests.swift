import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class UXUnsealOverhaulRegressionTests: XCTestCase {
    // MARK: - P0-1: Glassine Unseal Tear-Strip Gesture & Vellum Reveal Curve

    func testUnsealTearStripAxisLockNeverInterceptsVerticalGalleryScroll() {
        // Pure vertical scroll down/up -> strictly rejected
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 0, velocityY: 420))
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 0, velocityY: -420))
        // Diagonal gesture below 1.4x horizontal dominance -> rejected
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 120, velocityY: 110))
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 140, velocityY: -105))
        // Leftward swipe (paging multi-roll deck to next roll) -> rejected by tear strip
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: -320, velocityY: 10))
        // Clear rightward tear gesture -> accepted
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 280, velocityY: 40))
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 220, velocityY: -100))
    }

    func testUnsealTearStripProgressNormalizationAndCommitThreshold() {
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: -20, usableTrackWidth: 200), 0.0, accuracy: 0.0001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: 116, usableTrackWidth: 200), 0.58, accuracy: 0.0001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: 260, usableTrackWidth: 200), 1.0, accuracy: 0.0001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: 50, usableTrackWidth: 0), 1.0, accuracy: 0.0001)

        // Commit requires >= 58% progress OR high-velocity rightward flick (>= 680 pt/s with >= 18% travel)
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.57, velocityX: 100))
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.58, velocityX: 0))
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.25, velocityX: 720))
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.10, velocityX: 900))
    }

    func testUnsealVellumRevealCurveAndReduceMotionDegradation() {
        XCTAssertEqual(FolioUnsealTearStripPolicy.vellumOpacity(for: 0.0), 0.90, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.vellumOpacity(for: 1.0), 0.12, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 0.0, reduceMotion: false), 2.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 0.5, reduceMotion: false), 1.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 1.0, reduceMotion: false), 0.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 0.2, reduceMotion: true), 0.0, accuracy: 0.001)

        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageScale(for: 0.0, reduceMotion: false), 1.03, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageScale(for: 1.0, reduceMotion: false), 1.00, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageScale(for: 0.0, reduceMotion: true), 1.00, accuracy: 0.001)

        XCTAssertEqual(FolioUnsealTearStripPolicy.cardScale(for: 0.50, reduceMotion: false), 1.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.cardScale(for: 0.60, reduceMotion: false), 1.008, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.cardScale(for: 0.80, reduceMotion: true), 1.0, accuracy: 0.001)

        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.0), 0)
        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.19), 1)
        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.37), 2)
        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.55), 3)
    }

    // MARK: - P0-2: Non-Blocking Export Rail (200ms Suppression) & Export Panel Routing

    func testExportPanelPresentationSwitchesCleanlyBetweenReceiptFailureAndDemo() {
        let beforeSave = FolioExportPanelPresentation.resolve(
            hasFailure: false,
            showExportFeedback: false,
            hasSavedCurrentExport: false,
            isReadOnlyDemo: false
        )
        XCTAssertFalse(beforeSave.showsInlineSavedReceipt)
        XCTAssertFalse(beforeSave.showsFailureFallback)
        XCTAssertFalse(beforeSave.showsReadOnlyDemoCTA)

        let afterSave = FolioExportPanelPresentation.resolve(
            hasFailure: false,
            showExportFeedback: true,
            hasSavedCurrentExport: true,
            isReadOnlyDemo: false
        )
        XCTAssertTrue(afterSave.showsInlineSavedReceipt)
        XCTAssertFalse(afterSave.showsFailureFallback)

        let failed = FolioExportPanelPresentation.resolve(
            hasFailure: true,
            showExportFeedback: true,
            hasSavedCurrentExport: true,
            isReadOnlyDemo: false
        )
        XCTAssertTrue(failed.showsFailureFallback)
        XCTAssertFalse(failed.showsInlineSavedReceipt)

        let demo = FolioExportPanelPresentation.resolve(
            hasFailure: false,
            showExportFeedback: false,
            hasSavedCurrentExport: false,
            isReadOnlyDemo: true
        )
        XCTAssertTrue(demo.showsReadOnlyDemoCTA)
        XCTAssertFalse(demo.showsInlineSavedReceipt)
    }

    func testExportProgressRailSuppressesSub200msFastSaves() {
        XCTAssertEqual(FolioExportPanelPresentation.fastSaveSuppressionDelayNanoseconds, 200_000_000)
        XCTAssertFalse(FolioExportPanelPresentation.shouldShowNonBlockingExportRail(isSavingExport: true, delayElapsed: false))
        XCTAssertTrue(FolioExportPanelPresentation.shouldShowNonBlockingExportRail(isSavingExport: true, delayElapsed: true))
        XCTAssertFalse(FolioExportPanelPresentation.shouldShowNonBlockingExportRail(isSavingExport: false, delayElapsed: true))
    }

    // MARK: - P0-3: VernierRuler Double-Tap Reset & Boundary Haptic Detection

    func testVernierRulerDoubleTapTogglesBetweenDefaultAndZeroAndDetectsBounds() {
        XCTAssertEqual(VernierRulerPolicy.filmDoubleTapTargetPercent(currentPercent: 42, defaultPercent: 85), 85)
        XCTAssertEqual(VernierRulerPolicy.filmDoubleTapTargetPercent(currentPercent: 85, defaultPercent: 85), 0)
        XCTAssertEqual(VernierRulerPolicy.filmDoubleTapTargetPercent(currentPercent: 0, defaultPercent: 85), 85)

        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: -0.2, minStep: 0, maxStep: 100), -1)
        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: 0.0, minStep: 0, maxStep: 100), -1)
        XCTAssertNil(VernierRulerPolicy.boundaryEdge(rawStep: 50.0, minStep: 0, maxStep: 100))
        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: 100.0, minStep: 0, maxStep: 100), 1)
        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: 102.5, minStep: 0, maxStep: 100), 1)
    }

    // MARK: - P1-1: Seamless Flip Pinch-Zoom Relay & Scrubber Floating Tooltip

    func testDeckPinchRelayClampsAndCommitsOnlyPastThreshold() {
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(0.5), 0.96, accuracy: 0.001)
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(1.75), 1.75, accuracy: 0.001)
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(5.0), 3.0, accuracy: 0.001)
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(.nan), 1.0, accuracy: 0.001)

        XCTAssertFalse(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 1.04))
        XCTAssertFalse(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 1.08))
        XCTAssertTrue(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 1.09))
        XCTAssertTrue(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 2.40))
    }

    func testDeckScrubberTooltipFormattingForSingleAndCrossSpreadAnchors() {
        let singleAnchor = DeckSeamlessFlipAnchor(
            index: 1,
            pageIndex: 2,
            pairedRightPageIndex: nil,
            position: .single,
            contentX: 400
        )
        XCTAssertEqual(DeckPinchRelayPolicy.scrubberTooltipText(for: singleAnchor, totalPages: 7), "03 / 07")

        let spreadAnchor = DeckSeamlessFlipAnchor(
            index: 3,
            pageIndex: 3,
            pairedRightPageIndex: 4,
            position: .spreadSeam,
            contentX: 800
        )
        XCTAssertEqual(DeckPinchRelayPolicy.scrubberTooltipText(for: spreadAnchor, totalPages: 7), "04–05 跨页")
    }

    // MARK: - R1 P1 & P2 End-to-End Regression Guards

    private func makeSyntheticCGImage(width: Int, height: Int, seed: Int) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let rBase = UInt8((52 + seed * 47) % 180)
        let gBase = UInt8((68 + seed * 61) % 180)
        let bBase = UInt8((82 + seed * 73) % 180)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let band = (y * 6) / max(1, height)
                bytes[idx] = UInt8(min(255, Int(rBase) + band * 10))
                bytes[idx + 1] = UInt8(min(255, Int(gBase) + ((x * 4) / max(1, width)) * 12))
                bytes[idx + 2] = bBase
                bytes[idx + 3] = 255
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage() else {
            throw NSError(domain: "UXUnsealRegressionTests", code: 1)
        }
        return cg
    }

    private func makeSemanticFrame(token: String, aspectRatio: Double) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: 0.88,
            sharpnessScore: 0.89,
            sceneCategory: .daylight,
            semanticTags: ["landscape", "travel"],
            dominantPalette: ["#D4B996", "#3E5469"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            clusterId: "ux_\(token)",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "unknown",
            locked: false,
            toneProfile: ToneProfile(highlightRatio: 0.25, midtoneRatio: 0.50, shadowRatio: 0.25, keyMood: .balanced),
            containsPortrait: false,
            localCaption: nil
        )
    }

    @MainActor
    private func makeTempStore() throws -> (store: SurfaceStore, dir: URL, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroUXOverhaulTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        return (store, dir, { try? FileManager.default.removeItem(at: dir) })
    }

    private func findHeroPhotoNode(in nodes: [ArtboardNode], token: String) -> ArtboardPhotoNode? {
        for node in nodes {
            switch node {
            case .photo(let p) where p.asset == token && p.role != .decor && (p.matte == nil || p.matte == ArtboardMatteMode.none):
                return p
            case .group(let g):
                if let hit = findHeroPhotoNode(in: g.children, token: token) {
                    return hit
                }
            default:
                break
            }
        }
        return nil
    }

    /// P1-1: Cancelling a streaming import after Phase 3A->3C handoff MUST unlock the committed unseal card immediately.
    func testP1_1_StreamingImportCancellationUnlocksCommittedUnsealCard() {
        var lock = FolioUnsealCardLockState()
        lock.beginCommit(cardId: "roll_01")
        XCTAssertTrue(lock.isLocked)
        XCTAssertEqual(lock.tearProgressByCard["roll_01"], 1.0)

        // Phase 3A: Recommendation probe active
        XCTAssertFalse(lock.syncImportLifecycle(
            activeRecommendationCardId: "roll_01",
            hasStreamingImportPreview: false,
            isViewingGalleryOrEmptyLanding: true
        ))
        XCTAssertTrue(lock.isLocked)

        // Phase 3C handoff: Recommendation probe clears while SurfaceStore streaming import takes over
        XCTAssertFalse(lock.syncImportLifecycle(
            activeRecommendationCardId: nil,
            hasStreamingImportPreview: true,
            isViewingGalleryOrEmptyLanding: true
        ))
        XCTAssertTrue(lock.isLocked)

        // User cancels streaming import -> both probe & streaming preview become nil on Gallery Wall -> MUST unlock!
        let didUnlock = lock.syncImportLifecycle(
            activeRecommendationCardId: nil,
            hasStreamingImportPreview: false,
            isViewingGalleryOrEmptyLanding: true
        )
        XCTAssertTrue(didUnlock)
        XCTAssertFalse(lock.isLocked)
        XCTAssertNil(lock.committedCardId)
        XCTAssertTrue(lock.tearProgressByCard.isEmpty)

        // Verify a second unseal attempt on the same card works cleanly
        lock.beginCommit(cardId: "roll_01")
        XCTAssertEqual(lock.committedCardId, "roll_01")
    }

    /// P1-2: Returning to Gallery Wall or switching projects during an active export MUST clear both taskID and busy state.
    @MainActor
    func testP1_2_ReturningToGalleryWallClearsExportTaskIDAndBusyStateAtomically() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<5).map { idx in
            makeSemanticFrame(token: "asset://ux/busy_\(idx)", aspectRatio: 0.75)
        }
        env.store.snapshot = FolioSnapshot(
            tripId: "ux_busy_project",
            title: "导出忙态回归",
            publishMode: .xiaohongshuCarousel,
            frames: frames
        )

        let (taskID, _) = env.store.beginExportTask(action: .saveToPhotos(forceRepeatWrite: false))
        XCTAssertEqual(env.store.activeExportTaskID, taskID)
        XCTAssertTrue(env.store.isExportBusy)

        // Returning to Gallery Wall while export is in flight must clear BOTH activeExportTaskID AND isExportBusy
        env.store.openGalleryWall()
        XCTAssertTrue(env.store.isViewingGalleryWall)
        XCTAssertNil(env.store.activeExportTaskID)
        XCTAssertFalse(env.store.isExportBusy)

        // Re-verify explicit finish on an already-invalidated task never leaves busy stuck
        env.store.markExportBusyFinished(forTaskID: taskID)
        XCTAssertFalse(env.store.isExportBusy)
    }

    /// P1-3: Once PhotoKit commit is submitted, local cancellation or timeout MUST block silent duplicate Photos writes,
    /// while genuine PhotoKit failure unlocks retry and explicit "再存一份" (`forceRepeatWrite: true`) still writes.
    @MainActor
    func testP1_3_PhotoLibraryCommitIdempotencyBlocksDuplicateWriteAfterCancelOrTimeout() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<5).map { idx in
            makeSemanticFrame(token: "asset://ux/idemp_\(idx)", aspectRatio: 0.75)
        }
        env.store.snapshot = FolioSnapshot(
            tripId: "ux_idemp_project",
            title: "相册幂等回归",
            publishMode: .xiaohongshuCarousel,
            frames: frames
        )

        let pageURL = env.dir.appendingPathComponent("idemp-page-01.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: pageURL)

        let (taskID, binding) = env.store.beginExportTask(action: .saveToPhotos(forceRepeatWrite: false))
        // Submission boundary right before PHPhotoLibrary.performChanges
        env.store.recordPhotoLibraryCommitStarted(binding: binding, fileURLs: [pageURL], expectedCount: 5)

        // Simulate local cancellation (clears activeExportTaskID) -> retry MUST be blocked!
        env.store.invalidateTransientExportState()
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: false),
            .alreadySubmittedPendingConfirmation,
            "Cancelling locally after PhotoKit commit started must NOT permit silent duplicate Photos writes"
        )

        // Simulate timeout failure UI state -> retry MUST STILL be blocked!
        let (retryTaskID, _) = env.store.beginExportTask(action: .saveToPhotos(forceRepeatWrite: false))
        env.store.recordExportFailure(forTaskID: retryTaskID, message: "写入系统相册响应超时", clearPendingBundle: false)
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: false),
            .alreadySubmittedPendingConfirmation
        )

        // Explicit user tap on "再存一份" (`forceRepeatWrite: true`) IS allowed to repeat-write
        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: true), .writeToPhotos)

        // Late real PhotoKit success arrives even after cancel/timeout -> reconciles into confirmed SavedExportRecord!
        env.store.recordPhotoLibraryCommitSettled(
            binding: binding,
            fileURLs: [pageURL],
            savedCount: 5,
            succeeded: true
        )
        XCTAssertTrue(env.store.hasAlreadySavedCurrentExport())
        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: false), .alreadySavedWithFiles)

        // Separately verify a genuine PhotoKit failure (not timeout/cancel) on a new revision unlocks normal retry
        env.store.setProjectTitle("相册真实失败重试")
        let (_, rev2Binding) = env.store.beginExportTask(action: .saveToPhotos(forceRepeatWrite: false))
        env.store.recordPhotoLibraryCommitStarted(binding: rev2Binding, fileURLs: [pageURL], expectedCount: 5)
        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: false), .alreadySubmittedPendingConfirmation)
        env.store.recordPhotoLibraryCommitSettled(binding: rev2Binding, fileURLs: [pageURL], savedCount: nil, succeeded: false)
        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: false), .writeToPhotos)
        _ = taskID
    }

    /// P1-4: Saving per-page carousel (6 split pages) then sharing merged WeChat spreads (5 wide plates)
    /// MUST keep the saved receipt count (6 页画刊) and shareable files strictly isolated.
    @MainActor
    func testP1_4_PerPageSaveThenMergedSpreadShareIsolatesReceiptCountAndShareFiles() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<6).map { idx in
            makeSemanticFrame(token: "asset://ux/iso_\(idx)", aspectRatio: idx == 2 ? 1.75 : 0.75)
        }
        env.store.snapshot = FolioSnapshot(
            tripId: "ux_iso_project",
            title: "逐页与整图隔离回归",
            publishMode: .xiaohongshuCarousel,
            frames: frames
        )

        var splitURLs: [URL] = []
        for idx in 1...6 {
            let url = env.dir.appendingPathComponent("split-page-\(idx).jpg")
            try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: url)
            splitURLs.append(url)
        }
        var spreadURLs: [URL] = []
        for idx in 1...5 {
            let url = env.dir.appendingPathComponent("spread-plate-\(idx).jpg")
            try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: url)
            spreadURLs.append(url)
        }

        // Step 1: Save 6 per-page carousel plates to Photos
        let (saveTaskID, saveBinding) = env.store.beginExportTask(action: .saveToPhotos(forceRepeatWrite: false))
        let saveBundle = RenderedExportBundle(
            id: saveTaskID,
            binding: saveBinding,
            fileURLs: splitURLs,
            previewThumbURLs: splitURLs,
            itemCount: 6,
            unitLabel: "页画刊"
        )
        XCTAssertTrue(env.store.acceptRenderedExportBundle(saveBundle, forTaskID: saveTaskID))
        env.store.markExportSavedToPhotos(
            mode: .xiaohongshuCarousel,
            fileURLs: splitURLs,
            count: 6,
            expectedBinding: saveBinding
        )

        // Step 2: Immediately share 5 merged WeChat cross-spread wide plates
        let (shareTaskID, spreadBinding) = env.store.beginExportTask(action: .directShare(deckShareMode: .spreadMerged))
        XCTAssertNotEqual(saveBinding, spreadBinding)
        XCTAssertEqual(saveBinding.artifactKind, .carouselSplitPages)
        XCTAssertEqual(spreadBinding.artifactKind, .spreadMergedPlates)

        let spreadBundle = RenderedExportBundle(
            id: shareTaskID,
            binding: spreadBinding,
            fileURLs: spreadURLs,
            previewThumbURLs: spreadURLs,
            itemCount: 5,
            unitLabel: "张整图"
        )
        XCTAssertTrue(env.store.acceptRenderedExportBundle(spreadBundle, forTaskID: shareTaskID))

        // Assert inline emerald receipt still strictly reports the 6 saved split pages (NEVER mutated to 5 张整图!)
        let receipt = FolioExportSavedReceiptPresentation.resolve(
            savedRecord: env.store.resolvedSavedExportRecord(for: saveBinding),
            expectedSaveBinding: saveBinding
        )
        XCTAssertEqual(receipt?.savedCount, 6)
        XCTAssertEqual(receipt?.unitLabel, "页画刊")
        XCTAssertEqual(receipt?.fileURLs, splitURLs)

        // Assert receipt "分享" returns ONLY the 6 per-page files, while WeChat spread share returns ONLY the 5 merged files
        XCTAssertEqual(env.store.validatedSavedPhotosShareFileURLs(), splitURLs)
        XCTAssertEqual(env.store.validatedShareableFileURLs(deckShareMode: .carouselSplit), splitURLs)
        XCTAssertEqual(env.store.validatedShareableFileURLs(deckShareMode: .spreadMerged), spreadURLs)
    }

    /// P1-5: Cross-spread framing MUST preview distinct left/right halves (never the shared center)
    /// and apply genuine vertical pan displacement consistently in BOTH live preview spec and persisted deck render.
    func testP1_5_CrossSpreadFramingPreviewsDistinctLeftRightHalvesAndPersistsVerticalPan() throws {
        let wideSize = CGSize(width: 2000, height: 1000)
        let slotAspect = 1.0 // half of 2:1 landscape = 1:1 per half-page

        // 1. Live preview & render crop spec: left half ends at W/2, right half starts at W/2, and focusY moves crop.minY monotonically
        let leftTop = RealPhotoArtboardEngine.crossSpreadCropSpec(
            role: .left(assetToken: "asset://ux/wide"),
            userFocusY: 0.0,
            sourcePixelSize: wideSize,
            slotAspect: slotAspect
        )
        let leftMid = RealPhotoArtboardEngine.crossSpreadCropSpec(
            role: .left(assetToken: "asset://ux/wide"),
            userFocusY: 0.5,
            sourcePixelSize: wideSize,
            slotAspect: slotAspect
        )
        let leftBottom = RealPhotoArtboardEngine.crossSpreadCropSpec(
            role: .left(assetToken: "asset://ux/wide"),
            userFocusY: 1.0,
            sourcePixelSize: wideSize,
            slotAspect: slotAspect
        )
        let rightTop = RealPhotoArtboardEngine.crossSpreadCropSpec(
            role: .right(assetToken: "asset://ux/wide"),
            userFocusY: 0.0,
            sourcePixelSize: wideSize,
            slotAspect: slotAspect
        )
        let rightBottom = RealPhotoArtboardEngine.crossSpreadCropSpec(
            role: .right(assetToken: "asset://ux/wide"),
            userFocusY: 1.0,
            sourcePixelSize: wideSize,
            slotAspect: slotAspect
        )

        // Left half strictly stays in [0, W/2] anchored at seam W/2; right half strictly stays in [W/2, W] anchored at seam W/2
        XCTAssertEqual(leftTop.cropRect.maxX, 1000.0, accuracy: 0.5)
        XCTAssertEqual(rightTop.cropRect.minX, 1000.0, accuracy: 0.5)
        XCTAssertLessThan(leftMid.cropRect.midX, 600.0, "Left half must preview left half, NOT center")
        XCTAssertGreaterThan(rightBottom.cropRect.midX, 1400.0, "Right half must preview right half, NOT center")

        // Real vertical pan displacement: top < mid < bottom, and left/right vertical bands stay 0px aligned!
        XCTAssertEqual(leftTop.cropRect.minY, 0.0, accuracy: 0.5)
        XCTAssertGreaterThan(leftBottom.cropRect.minY, 100.0, "Vertical drag on cross-spread must produce real vertical crop travel")
        XCTAssertLessThan(leftTop.cropRect.midY, leftMid.cropRect.midY)
        XCTAssertLessThan(leftMid.cropRect.midY, leftBottom.cropRect.midY)
        XCTAssertEqual(leftTop.cropRect.minY, rightTop.cropRect.minY, accuracy: 0.5)
        XCTAssertEqual(leftBottom.cropRect.minY, rightBottom.cropRect.minY, accuracy: 0.5)
        XCTAssertEqual(leftBottom.cropRect.height, rightBottom.cropRect.height, accuracy: 0.5)

        // 2. Persisted multi-page deck output: verify built left & right cross-spread ArtboardPhotoNodes actually shift vertically
        let wideToken = "asset://ux/spread_wide"
        var imagesByToken: [String: CGImage] = [:]
        var frames: [SemanticFrame] = []
        for idx in 0..<6 {
            let tok = (idx == 2) ? wideToken : "asset://ux/portrait_\(idx)"
            imagesByToken[tok] = try makeSyntheticCGImage(
                width: idx == 2 ? 2000 : 1200,
                height: idx == 2 ? 1000 : 1600,
                seed: idx + 1
            )
            frames.append(makeSemanticFrame(token: tok, aspectRatio: idx == 2 ? 2.0 : 0.75))
        }

        func persistedSpreadCrops(focusY: Double) throws -> (left: CGRect, right: CGRect) {
            var draft = RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
            draft.photoFramingByToken[wideToken] = .customFocus(x: 0.5, y: focusY)
            let snap = FolioSnapshot(
                tripId: "ux_spread_persist",
                title: "跨页纵向构图落盘",
                publishMode: .xiaohongshuCarousel,
                frames: frames,
                userLockedCoverToken: frames[0].assetToken,
                artboardDraft: draft
            )
            let outputs = try XCTUnwrap(
                RealPhotoArtboardEngine.buildDeckOutputs(from: snap, imageProvider: { imagesByToken[$0] })
            )
            let leftOut = try XCTUnwrap(outputs.first(where: {
                if case .left(let t) = $0.crossSpreadRole { return t == wideToken }
                return false
            }))
            let rightOut = try XCTUnwrap(outputs.first(where: {
                if case .right(let t) = $0.crossSpreadRole { return t == wideToken }
                return false
            }))
            let leftNode = try XCTUnwrap(findHeroPhotoNode(in: leftOut.document.nodes, token: wideToken))
            let rightNode = try XCTUnwrap(findHeroPhotoNode(in: rightOut.document.nodes, token: wideToken))
            let assetMeta = try XCTUnwrap(leftOut.assets[wideToken])
            let leftCrop = ArtboardConstraintSolver.computeCropRect(photo: leftNode, asset: assetMeta).crop
            let rightCrop = ArtboardConstraintSolver.computeCropRect(photo: rightNode, asset: assetMeta).crop
            return (leftCrop, rightCrop)
        }

        let cropsTop = try persistedSpreadCrops(focusY: 0.10)
        let cropsBottom = try persistedSpreadCrops(focusY: 0.90)

        // Left & right halves stay strictly on opposite sides meeting at the 1000px center seam
        XCTAssertEqual(cropsTop.left.maxX, 1000.0, accuracy: 2.0)
        XCTAssertEqual(cropsTop.right.minX, 1000.0, accuracy: 2.0)
        XCTAssertEqual(cropsBottom.left.maxX, 1000.0, accuracy: 2.0)
        XCTAssertEqual(cropsBottom.right.minX, 1000.0, accuracy: 2.0)

        // Vertical offset actually moves persisted crop rectangles on BOTH halves identically
        XCTAssertGreaterThan(cropsBottom.left.minY - cropsTop.left.minY, 80.0)
        XCTAssertEqual(cropsTop.left.minY, cropsTop.right.minY, accuracy: 1.0)
        XCTAssertEqual(cropsBottom.left.minY, cropsBottom.right.minY, accuracy: 1.0)
    }

    /// P2-6: Scrubbing the film VernierRuler MUST coalesce in-flight dual-base blend generation and defer full-deck re-renders until release.
    func testP2_6_FilmBlendCoordinatorCoalescesInFlightPairAndDefersDeckRenderDuringScrub() {
        let keyA = "trip|r1|p0|warmCotton|kodak"
        let keyB = "trip|r1|p1|warmCotton|kodak"

        // First request launches blend pair task
        XCTAssertTrue(FilmBlendRenderCoordinatorPolicy.shouldStartNewBlendTask(
            anchorKey: keyA,
            readyKey: nil,
            hasReadyImages: false,
            inFlightKey: nil
        ))
        // Subsequent ruler ticks while keyA is still rendering in flight MUST NOT cancel & restart it
        XCTAssertFalse(FilmBlendRenderCoordinatorPolicy.shouldStartNewBlendTask(
            anchorKey: keyA,
            readyKey: nil,
            hasReadyImages: false,
            inFlightKey: keyA
        ))
        // Ready pair for keyA is reused without re-rendering
        XCTAssertFalse(FilmBlendRenderCoordinatorPolicy.shouldStartNewBlendTask(
            anchorKey: keyA,
            readyKey: keyA,
            hasReadyImages: true,
            inFlightKey: nil
        ))
        // Switching to page keyB launches a fresh task
        XCTAssertTrue(FilmBlendRenderCoordinatorPolicy.shouldStartNewBlendTask(
            anchorKey: keyB,
            readyKey: keyA,
            hasReadyImages: true,
            inFlightKey: keyA
        ))

        // While scrubbing (`liveFilmBlendIntensity != nil`), underlying multi-page deck re-renders are deferred until release
        XCTAssertTrue(FilmBlendRenderCoordinatorPolicy.shouldDeferUnderlyingDeckRender(liveFilmBlendIntensity: 0.64))
        XCTAssertFalse(FilmBlendRenderCoordinatorPolicy.shouldDeferUnderlyingDeckRender(liveFilmBlendIntensity: nil))
    }

    /// P1-3 (R2 follow-up #1): Explicit "再存一份" (`forceRepeatWrite: true`) mints a per-save request ID.
    /// If it times out while in-flight or settles late, an in-place retry reuses the SAME request ID and MUST NOT duplicate-write;
    /// only a brand-new explicit tap on "再存一份" (new request ID) or a genuine PhotoKit failure permits writing again.
    @MainActor
    func testP1_3b_RepeatSaveTimeoutInPlaceRetryReusesRequestIDAndBlocksDuplicateWrite() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<5).map { idx in
            makeSemanticFrame(token: "asset://ux/repeat_\(idx)", aspectRatio: 0.75)
        }
        env.store.snapshot = FolioSnapshot(
            tripId: "ux_repeat_save_idemp",
            title: "再存一份幂等回归",
            publishMode: .xiaohongshuCarousel,
            frames: frames
        )

        let pageURL = env.dir.appendingPathComponent("repeat-page-01.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: pageURL)

        // Initial save already confirmed
        let initialBinding = env.store.currentExportBindingKey
        env.store.markExportSavedToPhotos(
            mode: .xiaohongshuCarousel,
            fileURLs: [pageURL],
            count: 5,
            expectedBinding: initialBinding
        )
        XCTAssertTrue(env.store.hasAlreadySavedCurrentExport())

        // User explicitly taps "再存一份" -> mints repeatRequestA -> allowed to write
        let repeatRequestA = UUID()
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: true, saveRequestID: repeatRequestA),
            .writeToPhotos
        )
        let (repeatTaskID, repeatBinding) = env.store.beginExportTask(
            action: .saveToPhotos(forceRepeatWrite: true),
            saveRequestID: repeatRequestA
        )
        env.store.recordPhotoLibraryCommitStarted(
            binding: repeatBinding,
            fileURLs: [pageURL],
            expectedCount: 5,
            requestID: repeatRequestA
        )

        // Timeout fires -> store records lastFailedExportAction & preserves repeatRequestA
        env.store.recordExportFailure(forTaskID: repeatTaskID, message: "写入系统相册响应超时", clearPendingBundle: false)
        XCTAssertEqual(env.store.lastFailedExportAction, .saveToPhotos(forceRepeatWrite: true))
        XCTAssertEqual(env.store.lastFailedSaveRequestID, repeatRequestA)

        // User taps "原地重试" -> reuses repeatRequestA -> MUST be blocked while in-flight even though forceRepeatWrite == true!
        let capturedRetryID = try XCTUnwrap(env.store.lastFailedSaveRequestID)
        env.store.invalidateTransientExportState()
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: true, saveRequestID: capturedRetryID),
            .alreadySubmittedPendingConfirmation,
            "In-place retry of a timed-out '再存一份' request must NEVER duplicate-write while in flight"
        )

        // Late PhotoKit confirmation arrives for repeatRequestA -> retry with repeatRequestA still blocked (alreadySavedWithFiles)
        env.store.recordPhotoLibraryCommitSettled(
            binding: repeatBinding,
            fileURLs: [pageURL],
            savedCount: 5,
            succeeded: true,
            requestID: repeatRequestA
        )
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: true, saveRequestID: capturedRetryID),
            .alreadySavedWithFiles
        )

        // A brand-new explicit tap on "再存一份" mints repeatRequestB -> allowed to write an intentional new copy
        let repeatRequestB = UUID()
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: true, saveRequestID: repeatRequestB),
            .writeToPhotos
        )

        // Genuine PhotoKit failure on repeatRequestB clears its in-flight lock so in-place retry works safely
        env.store.recordPhotoLibraryCommitStarted(
            binding: repeatBinding,
            fileURLs: [pageURL],
            expectedCount: 5,
            requestID: repeatRequestB
        )
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: true, saveRequestID: repeatRequestB),
            .alreadySubmittedPendingConfirmation
        )
        env.store.recordPhotoLibraryCommitSettled(
            binding: repeatBinding,
            fileURLs: [pageURL],
            savedCount: nil,
            succeeded: false,
            requestID: repeatRequestB
        )
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: true, saveRequestID: repeatRequestB),
            .writeToPhotos
        )
    }

    /// P1-3 (R2 follow-up #2): Saving a 5.8s reveal MP4 to Photos joins the same per-request + per-binding idempotency guard,
    /// blocking duplicate video writes across timeout retries while allowing retry after a genuine PhotoKit failure.
    @MainActor
    func testP1_3c_RevealVideoPhotosSaveDeduplicatesAcrossTimeoutRetryAndSettlesCleanly() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<5).map { idx in
            makeSemanticFrame(token: "asset://ux/video_\(idx)", aspectRatio: 0.75)
        }
        env.store.snapshot = FolioSnapshot(
            tripId: "ux_video_save_idemp",
            title: "短片存相册幂等回归",
            publishMode: .xiaohongshuCarousel,
            frames: frames
        )

        let videoURL = env.dir.appendingPathComponent("reveal-5s.mp4")
        try Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]).write(to: videoURL)

        let videoBinding = env.store.revealVideoExportBindingKey(configuration: .standardVertical)
        let videoRequestA = UUID()
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: videoBinding, saveRequestID: videoRequestA),
            .writeToPhotos
        )

        // Start reveal-video Photos save and submit to PhotoKit
        let (videoTaskID, _) = env.store.beginExportTask(
            action: .saveRevealVideoToPhotos,
            saveRequestID: videoRequestA
        )
        env.store.recordRevealVideoCommitStarted(
            binding: videoBinding,
            fileURL: videoURL,
            requestID: videoRequestA
        )

        // Timeout fires -> preserves action & videoRequestA
        env.store.recordExportFailure(forTaskID: videoTaskID, message: "存入短视频到系统相册响应超时", clearPendingBundle: false)
        XCTAssertEqual(env.store.lastFailedExportAction, .saveRevealVideoToPhotos)
        XCTAssertEqual(env.store.lastFailedSaveRequestID, videoRequestA)

        // In-place retry with videoRequestA (or tapping save again on the same video binding) MUST be blocked while in flight
        let capturedVideoRetryID = try XCTUnwrap(env.store.lastFailedSaveRequestID)
        env.store.invalidateTransientExportState()
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: videoBinding, saveRequestID: capturedVideoRetryID),
            .alreadySubmittedPendingConfirmation
        )
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: videoBinding, saveRequestID: UUID()),
            .alreadySubmittedPendingConfirmation
        )

        // Late real PhotoKit success settles the video without clobbering image-edition `lastSavedExport`
        env.store.recordRevealVideoCommitSettled(
            binding: videoBinding,
            fileURL: videoURL,
            requestID: videoRequestA,
            succeeded: true
        )
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: videoBinding, saveRequestID: capturedVideoRetryID),
            .alreadySavedWithFiles
        )
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: videoBinding, saveRequestID: UUID()),
            .alreadySavedWithFiles
        )
        XCTAssertNil(env.store.lastSavedExport, "Reveal video save must not overwrite image-edition SavedExportRecord receipt")

        // Verify a genuine PhotoKit failure on a new video option binding unlocks safe retry
        let altConfig = FolioRevealVideoExporter.ExportConfiguration(includeMicroStamp: false, includePaperAudio: true)
        let altVideoBinding = env.store.revealVideoExportBindingKey(configuration: altConfig)
        let videoRequestB = UUID()
        env.store.recordRevealVideoCommitStarted(
            binding: altVideoBinding,
            fileURL: videoURL,
            requestID: videoRequestB
        )
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: altVideoBinding, saveRequestID: videoRequestB),
            .alreadySubmittedPendingConfirmation
        )
        env.store.recordRevealVideoCommitSettled(
            binding: altVideoBinding,
            fileURL: videoURL,
            requestID: videoRequestB,
            succeeded: false
        )
        XCTAssertEqual(
            env.store.revealVideoSaveDecision(for: altVideoBinding, saveRequestID: videoRequestB),
            .writeToPhotos
        )
    }

    /// P1-3 (R3 final edge): If a reveal-video save times out and the genuine PhotoKit success arrives
    /// BEFORE the user taps Retry, the stale timeout error banner MUST clear by matching requestID,
    /// and any subsequent retry dispatch with nil action MUST NOT fall back to saving image plates.
    @MainActor
    func testP1_3d_RevealVideoLateSuccessClearsTimeoutBannerAndEmptyRetryNeverSavesImages() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<5).map { idx in
            makeSemanticFrame(token: "asset://ux/video_late_\(idx)", aspectRatio: 0.75)
        }
        env.store.snapshot = FolioSnapshot(
            tripId: "ux_video_late_settle",
            title: "短片迟到回调清错防误存图",
            publishMode: .xiaohongshuCarousel,
            frames: frames
        )

        let videoURL = env.dir.appendingPathComponent("reveal-late.mp4")
        try Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]).write(to: videoURL)
        let videoBinding = env.store.revealVideoExportBindingKey(configuration: .standardVertical)
        let videoRequestID = UUID()

        let (taskID, _) = env.store.beginExportTask(
            action: .saveRevealVideoToPhotos,
            saveRequestID: videoRequestID
        )
        env.store.recordRevealVideoCommitStarted(
            binding: videoBinding,
            fileURL: videoURL,
            requestID: videoRequestID
        )

        // Timeout surfaces error banner on screen
        env.store.recordExportFailure(
            forTaskID: taskID,
            message: "存入短视频到系统相册响应超时",
            clearPendingBundle: false
        )
        XCTAssertNotNil(env.store.exportFailureMessage)
        XCTAssertEqual(env.store.lastFailedExportAction, .saveRevealVideoToPhotos)
        XCTAssertEqual(env.store.lastFailedSaveRequestID, videoRequestID)

        // An unrelated request ID settling MUST NOT clear this request's failure banner
        let unrelatedCleared = env.store.recordRevealVideoCommitSettled(
            binding: videoBinding,
            fileURL: videoURL,
            requestID: UUID(),
            succeeded: true
        )
        XCTAssertFalse(unrelatedCleared)
        XCTAssertNotNil(env.store.exportFailureMessage)

        // Genuine late PhotoKit success for `videoRequestID` arrives before user taps Retry ->
        // MUST clear both pending retry action AND the stale timeout error banner!
        let clearedStaleFailure = env.store.recordRevealVideoCommitSettled(
            binding: videoBinding,
            fileURL: videoURL,
            requestID: videoRequestID,
            succeeded: true
        )
        XCTAssertTrue(clearedStaleFailure)
        XCTAssertNil(env.store.exportFailureMessage)
        XCTAssertNil(env.store.lastFailedExportAction)
        XCTAssertNil(env.store.lastFailedSaveRequestID)

        // Even if a retry tap races with the cleared action, empty retry MUST resolve to nil (NEVER falling back to saving images!)
        XCTAssertNil(
            ExportSessionGuard.resolveRetryDispatch(
                failedAction: env.store.lastFailedExportAction,
                failedRequestID: env.store.lastFailedSaveRequestID
            )
        )
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport())
        XCTAssertNil(env.store.lastSavedExport)
    }
}
