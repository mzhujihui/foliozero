import AVFoundation
import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class ReelLoadingAndAsyncGuardTests: XCTestCase {
    // MARK: - Helpers

    private func makeBuiltInMultiPageSnapshot(
        pack: FolioStylePack = .warmCotton,
        mode: PublishMode = .xiaohongshuCarousel
    ) -> FolioSnapshot {
        let frames = BuiltInFixtures.kyotoFrames()
        let meta = BuiltInFixtures.kyotoLocalMetadata()
        return FolioSnapshot(
            tripId: "reel_guard_\(pack.rawValue)_\(mode.rawValue)",
            title: "京都初夏",
            narrativeAnchor: "京都初夏",
            publishMode: mode,
            frames: frames,
            palette: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
            userLockedCoverToken: frames.first?.assetToken,
            frameLocalMetadata: meta,
            projectRevision: 1,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: pack.primaryLayout,
                customTitle: "京都初夏",
                toneVariantIndex: pack.defaultToneVariant,
                stylePack: pack
            ),
            issueNumber: 7
        )
    }

    private final class ProgressRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []

        func record(_ v: Double) {
            lock.lock()
            values.append(v)
            lock.unlock()
        }

        func snapshot() -> [Double] {
            lock.lock()
            defer { lock.unlock() }
            return values
        }
    }

    private final class NeverRespondingURLProtocol: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            // Intentionally never finishes to simulate a wedged TCP/HTTP probe
        }
        override func stopLoading() {}
    }

    // MARK: - 1. Real 5.8s Reel Export: Default (Audio ON + Stamp ON) & Silent (Audio OFF + Stamp OFF) Under Strict Time Budget

    func testRevealVideoRealExportDefaultAndSilentCompleteWithinStrictTimeBudget() async throws {
        let snap = makeBuiltInMultiPageSnapshot(pack: .warmCotton, mode: .xiaohongshuCarousel)

        // A. Default config: paper audio ON + micro-stamp ON
        let progressDefault = ProgressRecorder()
        let t0 = CFAbsoluteTimeGetCurrent()
        let defaultResult = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snap,
            configuration: .standardVertical,
            onProgress: { progressDefault.record($0) }
        )
        let defaultElapsed = CFAbsoluteTimeGetCurrent() - t0
        defer { try? FileManager.default.removeItem(at: defaultResult.fileURL.deletingLastPathComponent()) }

        XCTAssertLessThan(defaultElapsed, 6.0, "Default 5.8s reveal video export took \(defaultElapsed)s, exceeding 6s GPU regression ceiling")
        XCTAssertEqual(defaultResult.frameCount, 174)
        XCTAssertTrue(defaultResult.hasAudioTrack)
        XCTAssertGreaterThan(defaultResult.fileSizeBytes, 50_000)

        let recordedDefault = progressDefault.snapshot()
        XCTAssertGreaterThanOrEqual(recordedDefault.count, 4, "Progress callback must emit incremental progress updates")
        XCTAssertEqual(recordedDefault.last ?? 0, 1.0, accuracy: 0.001)
        for idx in 1..<recordedDefault.count {
            XCTAssertGreaterThanOrEqual(recordedDefault[idx], recordedDefault[idx - 1], "Progress must be monotonic")
        }

        let defaultAsset = AVURLAsset(url: defaultResult.fileURL)
        let defaultVideoTracks = try await defaultAsset.loadTracks(withMediaType: .video)
        let defaultAudioTracks = try await defaultAsset.loadTracks(withMediaType: .audio)
        let defaultDuration = try await defaultAsset.load(.duration).seconds
        XCTAssertEqual(defaultVideoTracks.count, 1)
        XCTAssertEqual(defaultAudioTracks.count, 1)
        XCTAssertEqual(defaultDuration, 5.80, accuracy: 0.12)

        // B. Silent + No-Micro-Stamp config
        let silentConfig = FolioRevealVideoExporter.ExportConfiguration(
            includeMicroStamp: false,
            includePaperAudio: false
        )
        let t1 = CFAbsoluteTimeGetCurrent()
        let silentResult = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snap,
            configuration: silentConfig
        )
        let silentElapsed = CFAbsoluteTimeGetCurrent() - t1
        defer { try? FileManager.default.removeItem(at: silentResult.fileURL.deletingLastPathComponent()) }

        XCTAssertLessThan(silentElapsed, 6.0, "Silent 5.8s reveal video export took \(silentElapsed)s, exceeding 6s GPU regression ceiling")
        XCTAssertEqual(silentResult.frameCount, 174)
        XCTAssertFalse(silentResult.hasAudioTrack)
        XCTAssertGreaterThan(silentResult.fileSizeBytes, 50_000)

        let silentAsset = AVURLAsset(url: silentResult.fileURL)
        let silentVideoTracks = try await silentAsset.loadTracks(withMediaType: .video)
        let silentAudioTracks = try await silentAsset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(silentVideoTracks.count, 1)
        XCTAssertEqual(silentAudioTracks.count, 0)
    }

    // MARK: - 2. Single-Poster Mode & Concurrent Re-Entry Stability

    func testRevealVideoSinglePosterAndConcurrentExportsCompleteCleanly() async throws {
        let singleSnap = makeBuiltInMultiPageSnapshot(pack: .daylightPress, mode: .artboardPoster)
        let cfgA = FolioRevealVideoExporter.ExportConfiguration(
            durationSeconds: 2.0,
            includeMicroStamp: true,
            includePaperAudio: true
        )
        let cfgB = FolioRevealVideoExporter.ExportConfiguration(
            durationSeconds: 2.0,
            includeMicroStamp: false,
            includePaperAudio: false
        )

        let t0 = CFAbsoluteTimeGetCurrent()
        async let runA = FolioRevealVideoExporter.exportRevealVideo(from: singleSnap, configuration: cfgA)
        async let runB = FolioRevealVideoExporter.exportRevealVideo(from: singleSnap, configuration: cfgB)
        let (resA, resB) = try await (runA, runB)
        let elapsed = CFAbsoluteTimeGetCurrent() - t0
        defer {
            try? FileManager.default.removeItem(at: resA.fileURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: resB.fileURL.deletingLastPathComponent())
        }

        XCTAssertLessThan(elapsed, 12.0, "Concurrent reveal video exports must finish promptly without deadlocking")
        XCTAssertTrue(FileManager.default.fileExists(atPath: resA.fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: resB.fileURL.path))
        XCTAssertNotEqual(resA.fileURL, resB.fileURL)
        XCTAssertTrue(resA.hasAudioTrack)
        XCTAssertFalse(resB.hasAudioTrack)
    }

    // MARK: - 3. Cancellation Promptness & Temp Artifact Cleanup

    func testRevealVideoCancellationAbortsPromptlyAndCleansOutputFile() async throws {
        let snap = makeBuiltInMultiPageSnapshot(pack: .warmCotton, mode: .xiaohongshuCarousel)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-CancelReel-\(UUID().uuidString)", isDirectory: true)
        let outURL = tempDir.appendingPathComponent("cancelled.mp4")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let task = Task {
            try await FolioRevealVideoExporter.exportRevealVideo(
                from: snap,
                configuration: .standardVertical,
                outputURL: outURL
            )
        }

        // Cancel shortly after start (during storyboard/encoding)
        try await Task.sleep(nanoseconds: 80_000_000)
        let cancelStart = CFAbsoluteTimeGetCurrent()
        task.cancel()

        do {
            _ = try await task.value
            // If export finished extremely fast before cancellation arrived, ensure output is valid
            XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))
        } catch is CancellationError {
            let abortLatency = CFAbsoluteTimeGetCurrent() - cancelStart
            XCTAssertLessThan(abortLatency, 3.0, "Cancelled reveal export must abort promptly instead of hanging")
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: outURL.path),
                "Cancelled reveal export must clean up partial MP4 file"
            )
        }
    }

    // MARK: - 4. Strict Wall-Clock Overall Timeout Guard

    func testRevealVideoOverallTimeoutFailsCleanlyWithoutHanging() async throws {
        let snap = makeBuiltInMultiPageSnapshot(pack: .warmCotton, mode: .xiaohongshuCarousel)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-TimeoutReel-\(UUID().uuidString)", isDirectory: true)
        let outURL = tempDir.appendingPathComponent("timeout.mp4")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Force an impossibly tight overall timeout on a long 60s video so the deadline guard is guaranteed to trip
        let tightConfig = FolioRevealVideoExporter.ExportConfiguration(
            durationSeconds: 60.0,
            includeMicroStamp: true,
            includePaperAudio: true,
            stallTimeoutSeconds: 0.5,
            overallTimeoutSeconds: 0.5
        )
        let t0 = CFAbsoluteTimeGetCurrent()
        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: snap,
                configuration: tightConfig,
                outputURL: outURL
            )
            XCTFail("Expected overall timeout error to trip on 60s video with 0.5s deadline")
        } catch let error as FolioRevealVideoExporter.ExportError {
            let elapsed = CFAbsoluteTimeGetCurrent() - t0
            XCTAssertLessThan(elapsed, 6.0, "Timeout guard must terminate promptly")
            if case .timedOut = error {
                XCTAssertFalse(FileManager.default.fileExists(atPath: outURL.path))
            } else {
                XCTFail("Expected .timedOut, got \(error)")
            }
        }
    }

    // MARK: - 5. FolioRenderScheduler Reference-Counted Pause & Waiter Cancellation Never Hang

    func testRenderSchedulerRefCountedPauseAndCancelledWaiterNeverHang() async throws {
        let scheduler = FolioRenderScheduler()

        // Two overlapping pauses with the same reason must require two matching resumes
        await scheduler.pausePrefetch(reason: .exporting)
        await scheduler.pausePrefetch(reason: .exporting)
        var paused = await scheduler.isPrefetchPaused
        XCTAssertTrue(paused)

        await scheduler.resumePrefetch(reason: .exporting)
        paused = await scheduler.isPrefetchPaused
        XCTAssertTrue(paused, "First resume must not clear prefetch pause while second export is still active")

        // Schedule a prefetch job while paused, then cancel the task -> must return nil promptly instead of hanging forever!
        let cancelledTask = Task<Int?, Never> {
            await scheduler.schedule(
                dedupeKey: "paused_prefetch_cancel_test",
                priority: .adjacentPrefetch,
                lane: .light
            ) {
                42
            }
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        let cancelStart = CFAbsoluteTimeGetCurrent()
        cancelledTask.cancel()
        let cancelledVal = await cancelledTask.value
        let cancelElapsed = CFAbsoluteTimeGetCurrent() - cancelStart
        XCTAssertNil(cancelledVal)
        XCTAssertLessThan(cancelElapsed, 0.8, "Cancelled scheduler waiter must settle immediately even while prefetch is paused")

        // Final matching resume unpauses and allows fresh jobs with the same dedupeKey to run cleanly
        await scheduler.resumePrefetch(reason: .exporting)
        paused = await scheduler.isPrefetchPaused
        XCTAssertFalse(paused)

        let freshVal = await scheduler.schedule(
            dedupeKey: "paused_prefetch_cancel_test",
            priority: .adjacentPrefetch,
            lane: .light
        ) {
            99
        }
        XCTAssertEqual(freshVal, 99)
    }

    // MARK: - 6. DeckStageDoubleBuffer Generation-Scoped Cancellation Clears Stuck Refreshing State

    func testDeckDoubleBufferGenerationCancelClearsInFlightWithoutTouchingNewerGeneration() {
        var buffer = DeckStageDoubleBuffer<String>()
        let gen1 = buffer.beginBackgroundRender(projectId: "proj_1", signature: "sig_1")
        XCTAssertTrue(buffer.isRefreshingInBackground)

        // Cancelling gen1 resets isRefreshingInBackground cleanly
        XCTAssertTrue(buffer.cancelInFlightIfMatchingGeneration(projectId: "proj_1", generation: gen1))
        XCTAssertFalse(buffer.isRefreshingInBackground)

        // Starting gen2 then trying to cancel stale gen1 must NOT disturb gen2
        let gen2 = buffer.beginBackgroundRender(projectId: "proj_1", signature: "sig_2")
        XCTAssertFalse(buffer.cancelInFlightIfMatchingGeneration(projectId: "proj_1", generation: gen1))
        XCTAssertTrue(buffer.isRefreshingInBackground)
        XCTAssertTrue(buffer.cancelInFlightIfMatchingGeneration(projectId: "proj_1", generation: gen2))
        XCTAssertFalse(buffer.isRefreshingInBackground)
    }

    // MARK: - 7. AgUiClient.checkHealth Hard Wall-Clock Timeout Prevents Stuck "探测中"

    func testAgUiHealthCheckEnforcesHardWallClockTimeout() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [NeverRespondingURLProtocol.self]
        let session = URLSession(configuration: config)
        let client = AgUiClient(session: session)

        let t0 = CFAbsoluteTimeGetCurrent()
        let reachable = await client.checkHealth(baseURLString: "http://192.0.2.1:8787", timeoutSeconds: 0.4)
        let elapsed = CFAbsoluteTimeGetCurrent() - t0

        XCTAssertFalse(reachable)
        XCTAssertLessThan(elapsed, 1.5, "checkHealth must return false promptly on wedged endpoints")
    }

    // MARK: - 8. Lightweight Decode Probe & 2048px Working-Copy Multi-Page Reel Budget

    func testLocalAssetCanDecodeProbeAnd2048pxWorkingCopyMultiPageReelBudget() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-Reel2048-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempStore = LocalAssetStore(baseDirectory: tempDir)
        XCTAssertFalse(tempStore.canDecodeAsset(for: "asset://missing/nonexistent"))

        // Verify built-in asset passes lightweight probe
        let builtInSamples = LocalAssetStore.shared.builtInCuratedSampleTokens()
        XCTAssertTrue(LocalAssetStore.shared.canDecodeAsset(for: builtInSamples[0]))

        // Build 7 real 2048px working-copy JPEGs derived strictly from bundled fixtures
        let rawFrames = Array(BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }.prefix(7))
        let rawMeta = BuiltInFixtures.kyotoLocalMetadata()
        var workingFrames: [SemanticFrame] = []
        var workingMeta: [String: FrameLocalMetadata] = [:]

        for frame in rawFrames {
            guard let srcCG = LocalAssetStore.shared.loadDownsampledCGImage(for: frame.assetToken, tier: .display) else {
                XCTFail("Missing built-in sample for \(frame.assetToken)")
                return
            }
            let targetW = srcCG.width >= srcCG.height ? 2048 : Int((2048.0 * Double(srcCG.width) / Double(max(1, srcCG.height))).rounded())
            let targetH = srcCG.height > srcCG.width ? 2048 : Int((2048.0 * Double(srcCG.height) / Double(max(1, srcCG.width))).rounded())
            let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                XCTFail("Failed to allocate 2048px working image context")
                return
            }
            ctx.interpolationQuality = .low
            ctx.draw(srcCG, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            let upCG = try XCTUnwrap(ctx.makeImage())
            let jpeg = try XCTUnwrap(ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: upCG, quality: 0.88))
            let reg = try tempStore.registerStreamingImageData(jpeg, tripId: "reel2048", commitRegistryImmediately: false)
            var updated = frame
            updated.assetToken = reg.token
            workingFrames.append(updated)
            if let m = rawMeta[frame.assetToken] {
                workingMeta[reg.token] = m
            }
            XCTAssertTrue(tempStore.canDecodeAsset(for: reg.token), "Valid 2048px working copy must pass lightweight decode probe")
        }
        try tempStore.commitRegistry()

        // Verify corrupt file fails lightweight decode probe cleanly
        if let lastTok = workingFrames.last?.assetToken,
           let lastURL = tempStore.fileURL(for: lastTok)
        {
            let corruptStoreDir = tempDir.appendingPathComponent("corrupt", isDirectory: true)
            let corruptStore = LocalAssetStore(baseDirectory: corruptStoreDir)
            let validBytes = try Data(contentsOf: lastURL)
            let reg = try corruptStore.registerStreamingImageData(validBytes, tripId: "corrupt_check", commitRegistryImmediately: true)
            if let regURL = corruptStore.fileURL(for: reg.token) {
                try Data("not-a-jpeg".utf8).write(to: regURL, options: [.atomic])
                XCTAssertFalse(corruptStore.canDecodeAsset(for: reg.token), "Corrupted asset file must be rejected by decode probe")
            }
        }

        let snap = FolioSnapshot(
            tripId: "reel_guard_2048x7",
            title: "京都初夏",
            narrativeAnchor: "京都初夏",
            publishMode: .xiaohongshuCarousel,
            frames: workingFrames,
            palette: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
            userLockedCoverToken: workingFrames.first?.assetToken,
            frameLocalMetadata: workingMeta,
            projectRevision: 1,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: FolioStylePack.warmCotton.primaryLayout,
                customTitle: "京都初夏",
                toneVariantIndex: FolioStylePack.warmCotton.defaultToneVariant,
                stylePack: .warmCotton
            ),
            issueNumber: 9
        )

        ArtboardNativeRenderer.shared.clearCaches()
        let t0 = CFAbsoluteTimeGetCurrent()
        let res = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snap,
            configuration: .standardVertical,
            assetStore: tempStore
        )
        let elapsed = CFAbsoluteTimeGetCurrent() - t0
        defer { try? FileManager.default.removeItem(at: res.fileURL.deletingLastPathComponent()) }

        XCTAssertLessThan(elapsed, 6.0, "2048px x 7 multi-page 5.8s reveal export took \(elapsed)s, exceeding 6s budget")
        XCTAssertEqual(res.frameCount, 174)
        XCTAssertTrue(res.hasAudioTrack)
        XCTAssertGreaterThan(res.fileSizeBytes, 50_000)
    }
}
