import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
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

    private func averageLuma(in image: CGImage, rect: CGRect) -> Double {
        let clamped = rect.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !clamped.isNull, clamped.width >= 2, clamped.height >= 2,
              let cropped = image.cropping(to: clamped)
        else { return 0 }
        let w = min(64, cropped.width)
        let h = min(64, cropped.height)
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        for i in 0..<(w * h) {
            let off = i * 4
            sum += 0.2126 * Double(rgba[off]) + 0.7152 * Double(rgba[off + 1]) + 0.0722 * Double(rgba[off + 2])
        }
        return sum / Double(w * h)
    }

    private func makePNGData(from cgImage: CGImage) throws -> Data {
        let data = NSMutableData()
        let dest = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    // MARK: - 8. Lightweight Decode Probe, Hot-Cache Invalidation & 2048px Multi-Page Reel Budget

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
            let srcCG = try XCTUnwrap(
                LocalAssetStore.shared.loadDownsampledCGImage(for: frame.assetToken, tier: .display),
                "Missing built-in sample for \(frame.assetToken)"
            )
            let targetW = srcCG.width >= srcCG.height ? 2048 : Int((2048.0 * Double(srcCG.width) / Double(max(1, srcCG.height))).rounded())
            let targetH = srcCG.height > srcCG.width ? 2048 : Int((2048.0 * Double(srcCG.height) / Double(max(1, srcCG.width))).rounded())
            let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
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
        XCTAssertEqual(workingFrames.count, 7)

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

        // Verify real decoded frames across acts are non-black / non-empty editorial plates
        let asset = AVURLAsset(url: res.fileURL)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        let centerRect = CGRect(x: 240, y: 500, width: 600, height: 800)
        for sec in [0.2, 2.5, 5.4] {
            let (cg, _) = try await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600))
            XCTAssertEqual(cg.width, 1080)
            XCTAssertEqual(cg.height, 1920)
            let luma = averageLuma(in: cg, rect: centerRect)
            XCTAssertGreaterThan(luma, 35.0, "Decoded frame at \(sec)s must render visible editorial content, not blank/black (luma=\(luma))")
        }
    }

    // MARK: - 9. Hot-Cache Deletion/Overwrite Invalidation & Zero-Byte / Truncated JPEG/PNG Rejection

    func testAssetStoreHotCacheInvalidationAndTruncatedCorruptRejectionBlockRevealExport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-AssetIntegrity-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalAssetStore(baseDirectory: tempDir)
        let rawFrames = Array(BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }.prefix(5))
        let rawMeta = BuiltInFixtures.kyotoLocalMetadata()

        var frames: [SemanticFrame] = []
        var meta: [String: FrameLocalMetadata] = [:]
        var sampleJPEGBytes: Data?
        var samplePNGBytes: Data?

        for (idx, frame) in rawFrames.enumerated() {
            let srcCG = try XCTUnwrap(LocalAssetStore.shared.loadDownsampledCGImage(for: frame.assetToken, tier: .display))
            let jpeg = try XCTUnwrap(ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: srcCG, quality: 0.90))
            if idx == 0 {
                sampleJPEGBytes = jpeg
                samplePNGBytes = try makePNGData(from: srcCG)
            }
            let reg = try store.registerStreamingImageData(jpeg, tripId: "integrity", commitRegistryImmediately: true)
            var updated = frame
            updated.assetToken = reg.token
            frames.append(updated)
            if let m = rawMeta[frame.assetToken] {
                meta[reg.token] = m
            }
        }

        let validJPEG = try XCTUnwrap(sampleJPEGBytes)
        let validPNG = try XCTUnwrap(samplePNGBytes)

        func makeSnap(_ activeFrames: [SemanticFrame]) -> FolioSnapshot {
            FolioSnapshot(
                tripId: "integrity_snap",
                title: "完整性核验",
                narrativeAnchor: "完整性核验",
                publishMode: .xiaohongshuCarousel,
                frames: activeFrames,
                palette: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
                userLockedCoverToken: activeFrames.first?.assetToken,
                frameLocalMetadata: meta,
                projectRevision: 1,
                artboardDraft: RealPhotoArtboardDraft(
                    layoutKind: FolioStylePack.warmCotton.primaryLayout,
                    customTitle: "完整性核验",
                    toneVariantIndex: FolioStylePack.warmCotton.defaultToneVariant,
                    stylePack: .warmCotton
                ),
                issueNumber: 3
            )
        }

        // 1) Hot-cache warm -> removeRegisteredAsset immediately invalidates memory cache & blocks export
        let deleteToken = frames[0].assetToken
        XCTAssertNotNil(store.loadDownsampledCGImage(for: deleteToken, tier: .display))
        XCTAssertNotNil(store.loadDownsampledCGImage(for: deleteToken, tier: .export))
        XCTAssertTrue(store.canDecodeAsset(for: deleteToken))
        store.removeRegisteredAsset(for: deleteToken)
        XCTAssertFalse(store.canDecodeAsset(for: deleteToken), "Deleted asset must never hit stale hot cache")
        XCTAssertNil(store.loadDownsampledCGImage(for: deleteToken, tier: .display), "Deleted asset must be evicted from display cache")
        XCTAssertNil(store.loadDownsampledCGImage(for: deleteToken, tier: .export), "Deleted asset must be evicted from export cache")

        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: makeSnap(frames),
                configuration: FolioRevealVideoExporter.ExportConfiguration(durationSeconds: 1.0),
                assetStore: store
            )
            XCTFail("Expected missingPhotoAsset after removing hot-cached asset")
        } catch let error as FolioRevealVideoExporter.ExportError {
            guard case .missingPhotoAsset = error else {
                XCTFail("Expected .missingPhotoAsset, got \(error)")
                return
            }
        }

        // Re-register frame 0 so subsequent corruption checks target a single bad file cleanly
        let restored0 = try store.registerStreamingImageData(validJPEG, tripId: "integrity_restore", commitRegistryImmediately: true)
        frames[0].assetToken = restored0.token
        if let m = rawMeta[rawFrames[0].assetToken] { meta[restored0.token] = m }

        // 2) Hot-cache warm -> 0-byte overwrite immediately invalidates cache & fails decode + export
        let targetToken = frames[1].assetToken
        let targetURL = try XCTUnwrap(store.fileURL(for: targetToken))
        XCTAssertNotNil(store.loadDownsampledCGImage(for: targetToken, tier: .display))
        XCTAssertTrue(store.canDecodeAsset(for: targetToken))

        try Data().write(to: targetURL, options: [.atomic])
        XCTAssertFalse(store.canDecodeAsset(for: targetToken), "0-byte overwritten asset must be rejected immediately")
        XCTAssertNil(store.loadDownsampledCGImage(for: targetToken, tier: .display), "0-byte overwritten asset must invalidate hot display cache")
        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: makeSnap(frames),
                configuration: FolioRevealVideoExporter.ExportConfiguration(durationSeconds: 1.0),
                assetStore: store
            )
            XCTFail("Expected missingPhotoAsset for 0-byte file")
        } catch let error as FolioRevealVideoExporter.ExportError {
            guard case .missingPhotoAsset = error else {
                XCTFail("Expected .missingPhotoAsset, got \(error)")
                return
            }
        }

        // 3) Truncated JPEG (missing EOI FF D9) -> rejected by canDecodeAsset, loadDownsampledCGImage, and reveal export
        let truncatedJPEG = validJPEG.prefix(max(128, validJPEG.count / 2))
        try Data(truncatedJPEG).write(to: targetURL, options: [.atomic])
        XCTAssertFalse(store.canDecodeAsset(for: targetToken), "Truncated JPEG without EOI must fail decode probe")
        XCTAssertNil(store.loadDownsampledCGImage(for: targetToken, tier: .display), "Truncated JPEG must not decode partial gray image")
        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: makeSnap(frames),
                configuration: FolioRevealVideoExporter.ExportConfiguration(durationSeconds: 1.0),
                assetStore: store
            )
            XCTFail("Expected missingPhotoAsset for truncated JPEG")
        } catch let error as FolioRevealVideoExporter.ExportError {
            guard case .missingPhotoAsset = error else {
                XCTFail("Expected .missingPhotoAsset, got \(error)")
                return
            }
        }

        // 4) Truncated PNG (missing IEND) -> rejected by canDecodeAsset, loadDownsampledCGImage, and reveal export
        let truncatedPNG = validPNG.prefix(max(128, validPNG.count / 2))
        try Data(truncatedPNG).write(to: targetURL, options: [.atomic])
        XCTAssertFalse(store.canDecodeAsset(for: targetToken), "Truncated PNG without IEND must fail decode probe")
        XCTAssertNil(store.loadDownsampledCGImage(for: targetToken, tier: .display), "Truncated PNG must not decode partial image")
        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: makeSnap(frames),
                configuration: FolioRevealVideoExporter.ExportConfiguration(durationSeconds: 1.0),
                assetStore: store
            )
            XCTFail("Expected missingPhotoAsset for truncated PNG")
        } catch let error as FolioRevealVideoExporter.ExportError {
            guard case .missingPhotoAsset = error else {
                XCTFail("Expected .missingPhotoAsset, got \(error)")
                return
            }
        }

        // 5) Plain non-image garbage -> rejected unconditionally (no skippable guard)
        try Data("not-a-valid-image-payload".utf8).write(to: targetURL, options: [.atomic])
        XCTAssertFalse(store.canDecodeAsset(for: targetToken), "Non-image garbage must be rejected by decode probe")
        XCTAssertNil(store.loadDownsampledCGImage(for: targetToken, tier: .display))
    }

    // MARK: - 10. Mid-Export Metal GPU Failure Seamlessly Falls Back to CPU RAM-Scratch Without Invalid Frames

    func testRevealVideoMidExportGPUFailureSeamlesslyFallsBackToCPUAndProducesValidFrames() async throws {
        let snap = makeBuiltInMultiPageSnapshot(pack: .warmCotton, mode: .xiaohongshuCarousel)
        let cfg = FolioRevealVideoExporter.ExportConfiguration(
            durationSeconds: 2.0,
            includeMicroStamp: true,
            includePaperAudio: true
        )

        final class GPUCallTracker: @unchecked Sendable {
            private let lock = NSLock()
            private var _calls = 0
            let ciContext = CIContext(options: [.cacheIntermediates: false])
            func nextCall() -> Int {
                lock.lock()
                defer { lock.unlock() }
                let idx = _calls
                _calls += 1
                return idx
            }
            var totalCalls: Int {
                lock.lock()
                defer { lock.unlock() }
                return _calls
            }
        }

        let tracker = GPUCallTracker()
        let result = try await FolioRevealVideoExporter.exportRevealVideoInternal(
            from: snap,
            configuration: cfg,
            gpuRenderOverride: { frameCI, pixelBuffer, bounds, colorSpace in
                let callIdx = tracker.nextCall()
                // Succeed on frames 0..<6, then simulate iOS background Metal denial on frame 6
                if callIdx >= 6 {
                    return false
                }
                let dest = CIRenderDestination(pixelBuffer: pixelBuffer)
                dest.colorSpace = colorSpace
                do {
                    let task = try tracker.ciContext.startTask(toRender: frameCI, from: bounds, to: dest, at: .zero)
                    _ = try task.waitUntilCompleted()
                    return true
                } catch {
                    return false
                }
            }
        )
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        // After frame 6 failed on GPU, exporter must permanently switch to CPU fallback for frames 6..<60
        XCTAssertEqual(tracker.totalCalls, 7, "GPU should be called for frames 0..5 plus rejected frame 6, then remain on CPU fallback")
        XCTAssertEqual(result.frameCount, 60)
        XCTAssertTrue(result.hasAudioTrack)
        XCTAssertGreaterThan(result.fileSizeBytes, 50_000)

        let asset = AVURLAsset(url: result.fileURL)
        let vTracks = try await asset.loadTracks(withMediaType: .video)
        let aTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(vTracks.count, 1)
        XCTAssertEqual(aTracks.count, 1)

        // Verify frames BOTH before fallback (0.10s, GPU), right at fallback (0.20s, frame 6 CPU), and after (1.0s, 1.88s CPU) are non-black
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.02, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.02, preferredTimescale: 600)

        let centerRect = CGRect(x: 240, y: 500, width: 600, height: 800)
        for sec in [0.10, 0.20, 1.00, 1.88] {
            let (cg, _) = try await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600))
            XCTAssertEqual(cg.width, 1080)
            XCTAssertEqual(cg.height, 1920)
            let luma = averageLuma(in: cg, rect: centerRect)
            XCTAssertGreaterThan(luma, 35.0, "Frame at \(sec)s after GPU->CPU failover must contain real visible content (luma=\(luma))")
        }
    }
}
