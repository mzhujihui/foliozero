import Foundation
import XCTest
@testable import FolioZeroKit

final class ExportPreviewStageRegressionTests: XCTestCase {
    // MARK: - Helpers

    private func makeSemanticFrame(token: String, aspectRatio: Double = 0.75) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: 0.88,
            sharpnessScore: 0.90,
            sceneCategory: .daylight,
            semanticTags: ["travel", "architecture"],
            dominantPalette: ["#D4B996", "#3E5469"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            clusterId: "preview_\(token)",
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
            .appendingPathComponent("FolioZeroPreviewStageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        let frames = (0..<6).map { idx in
            makeSemanticFrame(token: "asset://preview/f_\(idx)", aspectRatio: idx == 2 ? 1.6 : 0.75)
        }
        store.snapshot = FolioSnapshot(
            tripId: "preview_stage_trip",
            title: "暗房成片预览回归",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            projectRevision: 3
        )
        return (store, dir, { try? FileManager.default.removeItem(at: dir) })
    }

    // MARK: - 1. Preview Routing vs Direct Save / Gallery Quick-Share

    func testExportPreviewRouterRoutesThreeArtifactsToStageAndKeepsXiaohongshuAndGalleryDirect() {
        // 1) Reveal video -> ALWAYS enters Darkroom Preview Stage (never raw sharePayload) across all modes
        for mode in PublishMode.allCases {
            XCTAssertEqual(
                FolioExportPreviewRouter.resolveRoute(for: .revealVideo, publishMode: mode),
                .previewStage(.revealVideo)
            )
            // 2) A5 Print PDF -> ALWAYS enters Darkroom Preview Stage (never raw sharePayload)
            XCTAssertEqual(
                FolioExportPreviewRouter.resolveRoute(for: .printPDF, publishMode: mode),
                .previewStage(.printPDF)
            )
        }

        // 3) WeChat cross-spread merged plates in multi-page carousel mode -> Darkroom Preview Stage
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(
                for: .directShare(deckShareMode: .spreadMerged),
                publishMode: .xiaohongshuCarousel
            ),
            .previewStage(.wechatSpreadImages)
        )

        // 4) Xiaohongshu split per-page save -> stays direct Save to Photos (never extra preview modal!)
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(
                for: .saveToPhotos(forceRepeatWrite: false),
                publishMode: .xiaohongshuCarousel
            ),
            .directSaveToPhotos
        )
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(
                for: .saveToPhotos(forceRepeatWrite: true),
                publishMode: .xiaohongshuCarousel
            ),
            .directSaveToPhotos
        )

        // 5) Gallery Wall quick-share stays direct system share without extra preview modal
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(
                for: .directShare(deckShareMode: .spreadMerged),
                publishMode: .xiaohongshuCarousel,
                isGalleryQuickShare: true
            ),
            .directSystemShare
        )

        // 6) Non-carousel single poster / grid / zine direct share stays direct
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(
                for: .directShare(deckShareMode: .spreadMerged),
                publishMode: .artboardPoster
            ),
            .directSystemShare
        )
    }

    // MARK: - 2. Reveal Video In-Place Toggle Race Guard, Fingerprint Isolation & Cache Reuse

    @MainActor
    func testRevealVideoRerenderCoordinatorGuardsRapidTogglesAndSwitchesFingerprints() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let urlOnOn = env.dir.appendingPathComponent("reel-on-on.mp4")
        let urlOffOn = env.dir.appendingPathComponent("reel-off-on.mp4")
        let urlOffOff = env.dir.appendingPathComponent("reel-off-off.mp4")
        try Data([0x00, 0x00, 0x00, 0x18]).write(to: urlOnOn)
        try Data([0x00, 0x00, 0x00, 0x18]).write(to: urlOffOn)
        try Data([0x00, 0x00, 0x00, 0x18]).write(to: urlOffOff)

        let bindOnOn = env.store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(includeMicroStamp: true, includePaperAudio: true)
        )
        let bindOffOn = env.store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(includeMicroStamp: true, includePaperAudio: false)
        )
        let bindOffOff = env.store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(includeMicroStamp: false, includePaperAudio: false)
        )

        XCTAssertNotEqual(bindOnOn, bindOffOn)
        XCTAssertNotEqual(bindOffOn, bindOffOff)
        XCTAssertNotEqual(bindOnOn, bindOffOff)

        var coord = FolioRevealVideoRerenderCoordinator(initialBinding: bindOnOn, initialFileURL: urlOnOn)

        // Rapidly toggle Audio OFF (gen 1) then MicroStamp OFF (gen 2) before gen 1 completes
        let action1 = coord.beginToggle(targetBinding: bindOffOn)
        guard case .startRender(let gen1, let target1) = action1 else {
            XCTFail("Expected startRender for first toggle, got \(action1)")
            return
        }
        XCTAssertEqual(target1, bindOffOn)
        XCTAssertTrue(coord.isRerendering)

        let action2 = coord.beginToggle(targetBinding: bindOffOff)
        guard case .startRender(let gen2, let target2) = action2 else {
            XCTFail("Expected startRender for second rapid toggle, got \(action2)")
            return
        }
        XCTAssertGreaterThan(gen2, gen1)
        XCTAssertEqual(target2, bindOffOff)

        // Stale gen 1 finishes late -> MUST be rejected (cannot overwrite latest toggle or clear isRerendering!)
        XCTAssertFalse(coord.acceptCompletion(generation: gen1, binding: bindOffOn, fileURL: urlOffOn))
        XCTAssertTrue(coord.isRerendering)
        XCTAssertEqual(coord.activeBinding, bindOnOn)

        // Stale gen 1 failure/cancel -> MUST NOT clear active gen 2 rendering state!
        XCTAssertFalse(coord.recordFailureOrCancel(generation: gen1))
        XCTAssertTrue(coord.isRerendering)

        // Latest gen 2 completes -> accepted atomically!
        XCTAssertTrue(coord.acceptCompletion(generation: gen2, binding: bindOffOff, fileURL: urlOffOff))
        XCTAssertFalse(coord.isRerendering)
        XCTAssertEqual(coord.activeBinding, bindOffOff)

        // Toggling back to original OnOn hits cache instantaneously (zero re-render!)
        XCTAssertEqual(coord.beginToggle(targetBinding: bindOnOn), .useCached(urlOnOn))
        XCTAssertFalse(coord.isRerendering)
        XCTAssertEqual(coord.activeBinding, bindOnOn)

        // Toggling back to OffOff also hits cache instantaneously!
        XCTAssertEqual(coord.beginToggle(targetBinding: bindOffOff), .useCached(urlOffOff))
        XCTAssertEqual(coord.activeBinding, bindOffOff)
    }

    // MARK: - 3. In-Preview Photos Save Idempotency (WeChat Spread + Reveal Video) & Timeout Retry Anti-Duplicate

    @MainActor
    func testInPreviewSpreadPhotosSaveDeduplicatesAcrossTimeoutRetryAndStaysIsolatedFromSplitAndVideo() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let splitURL = env.dir.appendingPathComponent("split-01.jpg")
        let spreadURL = env.dir.appendingPathComponent("spread-01.jpg")
        let videoURL = env.dir.appendingPathComponent("reveal.mp4")
        let pdfURL = env.dir.appendingPathComponent("print-a5.pdf")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: splitURL)
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: spreadURL)
        try Data([0x00, 0x00, 0x00, 0x18]).write(to: videoURL)
        try Data("%PDF-1.4\n%%EOF".utf8).write(to: pdfURL)

        let splitBinding = env.store.exportBindingKey(for: .xiaohongshuCarousel, deckShareMode: .carouselSplit)
        let spreadBinding = env.store.spreadImagesExportBindingKey()
        let videoBinding = env.store.revealVideoExportBindingKey(configuration: .standardVertical)
        let pdfBinding = env.store.printPDFExportBindingKey()

        // All 4 bindings must be strictly distinct
        let uniqueBindings = Set([splitBinding, spreadBinding, videoBinding, pdfBinding])
        XCTAssertEqual(uniqueBindings.count, 4, "Split pages, merged spreads, reveal video, and A5 PDF bindings must never collide")
        XCTAssertEqual(splitBinding.artifactKind, .carouselSplitPages)
        XCTAssertEqual(spreadBinding.artifactKind, .spreadMergedPlates)

        // Start in-preview WeChat spread save to Photos
        let spreadRequestID = UUID()
        XCTAssertEqual(
            env.store.spreadImagesSaveDecision(for: spreadBinding, saveRequestID: spreadRequestID),
            .writeToPhotos
        )

        let initialLedgerVersion = env.store.photosCommitLedgerVersion
        env.store.recordSpreadImagesCommitStarted(
            binding: spreadBinding,
            fileURLs: [spreadURL],
            expectedCount: 3,
            requestID: spreadRequestID
        )
        XCTAssertGreaterThan(env.store.photosCommitLedgerVersion, initialLedgerVersion)

        // Timeout fires while PhotoKit is still in flight -> button surfaces retry with SAME requestID
        let timeoutDecision = env.store.spreadImagesSaveDecision(for: spreadBinding, saveRequestID: spreadRequestID)
        XCTAssertEqual(timeoutDecision, .alreadySubmittedPendingConfirmation)
        let failedState = FolioPreviewSaveButtonState.resolve(
            decision: timeoutDecision,
            isSavingLocally: false,
            localFailureMessage: "写入系统相册响应超时",
            retryRequestID: spreadRequestID,
            permissionDenied: false
        )
        XCTAssertEqual(
            failedState,
            .failed(message: "写入系统相册响应超时", retryRequestID: spreadRequestID, permissionDenied: false)
        )

        // User taps Retry reusing `spreadRequestID` -> decision blocks duplicate PhotoKit commit!
        XCTAssertEqual(
            env.store.spreadImagesSaveDecision(for: spreadBinding, saveRequestID: spreadRequestID),
            .alreadySubmittedPendingConfirmation
        )

        // Late real PhotoKit success arrives -> settles cleanly, bumps ledger version, flips button straight to `.saved`!
        let beforeSettleVersion = env.store.photosCommitLedgerVersion
        env.store.recordSpreadImagesCommitSettled(
            binding: spreadBinding,
            fileURLs: [spreadURL],
            savedCount: 3,
            requestID: spreadRequestID,
            succeeded: true
        )
        XCTAssertGreaterThan(env.store.photosCommitLedgerVersion, beforeSettleVersion)

        let settledDecision = env.store.spreadImagesSaveDecision(for: spreadBinding, saveRequestID: spreadRequestID)
        XCTAssertEqual(settledDecision, .alreadySavedWithFiles)
        XCTAssertEqual(
            FolioPreviewSaveButtonState.resolve(
                decision: settledDecision,
                isSavingLocally: false,
                localFailureMessage: "写入系统相册响应超时",
                retryRequestID: spreadRequestID,
                permissionDenied: false
            ),
            .saved,
            "Late PhotoKit success must override stale timeout error and turn button into confirmed saved state"
        )

        // Isolation check: Saving WeChat cross-spread MUST NOT contaminate Xiaohongshu split save or Reveal video!
        XCTAssertNil(env.store.lastSavedExport, "Cross-spread save must never overwrite Xiaohongshu split SavedExportRecord")
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport(for: .xiaohongshuCarousel))
        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: false), .writeToPhotos)
        XCTAssertEqual(env.store.revealVideoSaveDecision(for: videoBinding, saveRequestID: UUID()), .writeToPhotos)

        // Conversely, saving Xiaohongshu split pages keeps split share files strictly isolated from spread share files
        env.store.markExportSavedToPhotos(mode: .xiaohongshuCarousel, fileURLs: [splitURL], count: 6, expectedBinding: splitBinding)
        XCTAssertEqual(env.store.validatedSavedPhotosShareFileURLs(), [splitURL])
        XCTAssertEqual(env.store.validatedShareableFileURLs(deckShareMode: .carouselSplit), [splitURL])
        XCTAssertEqual(env.store.validatedShareableFileURLs(deckShareMode: .spreadMerged), [spreadURL])
    }

    @MainActor
    func testInPreviewSpreadGenuinePhotoKitFailureUnlocksSafeRetry() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let spreadURL = env.dir.appendingPathComponent("spread-fail.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: spreadURL)

        let spreadBinding = env.store.spreadImagesExportBindingKey()
        let reqID = UUID()

        env.store.recordSpreadImagesCommitStarted(
            binding: spreadBinding,
            fileURLs: [spreadURL],
            expectedCount: 2,
            requestID: reqID
        )
        XCTAssertEqual(
            env.store.spreadImagesSaveDecision(for: spreadBinding, saveRequestID: reqID),
            .alreadySubmittedPendingConfirmation
        )

        // Genuine PhotoKit failure clears in-flight lock so retry with the same reqID can proceed
        env.store.recordSpreadImagesCommitSettled(
            binding: spreadBinding,
            fileURLs: [spreadURL],
            savedCount: nil,
            requestID: reqID,
            succeeded: false
        )
        XCTAssertEqual(
            env.store.spreadImagesSaveDecision(for: spreadBinding, saveRequestID: reqID),
            .writeToPhotos
        )
    }

    // MARK: - 4. Smart Mute-Switch Audio Policy, Share Caption Policy & Header Spec Formatting

    func testAudioSessionPolicyFollowsMuteSwitchAndRestoresOnClose() {
        XCTAssertEqual(
            FolioPreviewAudioSessionPolicy.resolve(isPreviewActive: true, isRevealVideo: true, includePaperAudio: true),
            .playbackAudibleThroughMuteSwitch
        )
        XCTAssertEqual(
            FolioPreviewAudioSessionPolicy.resolve(isPreviewActive: true, isRevealVideo: true, includePaperAudio: false),
            .ambientMixSilent
        )
        XCTAssertEqual(
            FolioPreviewAudioSessionPolicy.resolve(isPreviewActive: false, isRevealVideo: true, includePaperAudio: true),
            .restoreDeactivate
        )
        XCTAssertEqual(
            FolioPreviewAudioSessionPolicy.resolve(isPreviewActive: true, isRevealVideo: false, includePaperAudio: true),
            .restoreDeactivate
        )
    }

    func testShareActivityPayloadRespectsCaptionStrategyAndKeepsPrintPDFCaptionFree() {
        let videoURL = URL(fileURLWithPath: "/tmp/reveal.mp4")
        let spreadURL = URL(fileURLWithPath: "/tmp/spread.jpg")
        let pdfURL = URL(fileURLWithPath: "/tmp/print.pdf")

        // Reveal video + minimal caption -> attaches trimmed caption
        let videoWithCaption = FolioShareActivityPayloadPolicy.resolve(
            kind: .revealVideo,
            fileURLs: [videoURL],
            preparedCaption: "  京都初夏 · 一册微光  ",
            copyStyle: .minimal
        )
        XCTAssertEqual(videoWithCaption.fileURLs, [videoURL])
        XCTAssertEqual(videoWithCaption.captionToAttach, "京都初夏 · 一册微光")

        // Whitespace (不附文案) -> strips caption cleanly
        let spreadNoCaption = FolioShareActivityPayloadPolicy.resolve(
            kind: .wechatSpreadImages,
            fileURLs: [spreadURL],
            preparedCaption: "不应该附带",
            copyStyle: .whitespace
        )
        XCTAssertNil(spreadNoCaption.captionToAttach)

        // Print PDF -> NEVER attaches social post caption even when caption style is active
        let pdfPayload = FolioShareActivityPayloadPolicy.resolve(
            kind: .printPDF,
            fileURLs: [pdfURL],
            preparedCaption: "京都初夏",
            copyStyle: .atmosphere
        )
        XCTAssertEqual(pdfPayload.fileURLs, [pdfURL])
        XCTAssertNil(pdfPayload.captionToAttach)
    }

    @MainActor
    func testPreviewPayloadHeaderSpecFormattingMatchesAllThreeForms() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let videoPayload = FolioExportPreviewPayload(
            kind: .revealVideo,
            projectId: env.store.snapshot.tripId,
            projectRevision: env.store.snapshot.projectRevision,
            publishMode: .xiaohongshuCarousel,
            binding: env.store.revealVideoExportBindingKey(),
            fileURLs: [URL(fileURLWithPath: "/tmp/r.mp4")],
            durationSeconds: 5.8,
            pixelWidth: 1080,
            pixelHeight: 1920
        )
        XCTAssertEqual(videoPayload.headerSpecText(), "5.8s · 1080×1920")

        let spreadPayload = FolioExportPreviewPayload(
            kind: .wechatSpreadImages,
            projectId: env.store.snapshot.tripId,
            projectRevision: env.store.snapshot.projectRevision,
            publishMode: .xiaohongshuCarousel,
            binding: env.store.spreadImagesExportBindingKey(),
            fileURLs: [
                URL(fileURLWithPath: "/tmp/s1.jpg"),
                URL(fileURLWithPath: "/tmp/s2.jpg"),
                URL(fileURLWithPath: "/tmp/s3.jpg"),
            ]
        )
        XCTAssertEqual(spreadPayload.headerSpecText(currentIndex: 0), "微信跨页整图 · 1/3 张")
        XCTAssertEqual(spreadPayload.headerSpecText(currentIndex: 2), "微信跨页整图 · 3/3 张")

        let pdfPayload = FolioExportPreviewPayload(
            kind: .printPDF,
            projectId: env.store.snapshot.tripId,
            projectRevision: env.store.snapshot.projectRevision,
            publishMode: .xiaohongshuCarousel,
            binding: env.store.printPDFExportBindingKey(),
            fileURLs: [URL(fileURLWithPath: "/tmp/a5.pdf")],
            pdfPageCount: 8
        )
        XCTAssertEqual(pdfPayload.headerSpecText(), "A5 印刷 PDF · 共 8 页")
    }
}
