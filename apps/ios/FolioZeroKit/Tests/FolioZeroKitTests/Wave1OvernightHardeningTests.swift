import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class Wave1OvernightHardeningTests: XCTestCase {
    private func dumpPNGIfRequested(_ image: CGImage, fileName: String) {
        guard let dirPath = ProcessInfo.processInfo.environment["FOLIOZERO_DUMP_WAVE1_DIR"],
              !dirPath.isEmpty
        else { return }
        let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let outURL = dirURL.appendingPathComponent(fileName)
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return
        }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    // MARK: - Helpers

    private func makeFrame(
        token: String,
        aspectRatio: Double = 0.75,
        aestheticsScore: Double = 0.85,
        sceneCategory: SceneCategory = .daylight,
        containsPortrait: Bool = false
    ) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: aestheticsScore,
            sharpnessScore: 0.88,
            sceneCategory: sceneCategory,
            semanticTags: containsPortrait ? ["portrait", "daylight"] : ["travel", "architecture"],
            dominantPalette: ["#D6C3A5", "#3A4D5E"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.20, width: 0.50, height: 0.55),
            clusterId: "w1_cluster_01",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "afternoon",
            locked: false,
            toneProfile: ToneProfile(highlightRatio: 0.26, midtoneRatio: 0.48, shadowRatio: 0.26, keyMood: .balanced),
            containsPortrait: containsPortrait,
            localCaption: nil
        )
    }

    // MARK: - 1. Module A: Preview Stage Audio Re-Trigger Guard & Mute Release

    @MainActor
    func testEffectivePlaybackIncludePaperAudioStaysFalseWhileMuteRerenderInFlight() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave1Audio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let urlOn = dir.appendingPathComponent("reel-on.mp4")
        let urlOff = dir.appendingPathComponent("reel-off.mp4")
        try Data([0x00, 0x00, 0x00, 0x18]).write(to: urlOn)

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )
        store.snapshot = FolioSnapshot(
            tripId: "audio_guard_trip",
            title: "音频防复声测试",
            publishMode: .xiaohongshuCarousel,
            frames: (0..<6).map { makeFrame(token: "asset://audioguard/f_\($0)") }
        )

        let bindOn = store.revealVideoExportBindingKey(
            configuration: .init(includeMicroStamp: true, includePaperAudio: true)
        )
        let bindOff = store.revealVideoExportBindingKey(
            configuration: .init(includeMicroStamp: true, includePaperAudio: false)
        )

        var coord = FolioRevealVideoRerenderCoordinator(
            initialBinding: bindOn,
            initialFileURL: urlOn,
            initialOptions: FolioRevealVideoOptionFlags(includePaperAudio: true, includeMicroStamp: true)
        )
        XCTAssertTrue(coord.effectivePlaybackIncludePaperAudio)

        // User toggles paper audio OFF -> re-render is now in-flight, loaded MP4 still has activeOptions.includePaperAudio == true
        let action = coord.beginToggle(
            targetBinding: bindOff,
            targetOptions: FolioRevealVideoOptionFlags(includePaperAudio: false, includeMicroStamp: true)
        )
        guard case .startRender(let gen, _) = action else {
            return XCTFail("Expected startRender, got \(action)")
        }
        XCTAssertTrue(coord.activeOptions.includePaperAudio, "Old MP4 is still loaded while re-render runs")
        XCTAssertFalse(
            coord.effectivePlaybackIncludePaperAudio,
            "All 4 syncPlaybackReadiness entry points must see effectivePlaybackIncludePaperAudio == false during mute re-render"
        )

        // Foreground return / share dismiss / pause resume must resolve to silent ambient mode
        let resumeDecision = FolioPreviewPlaybackPolicy.resolveForItemLoad(
            canPlayMediaNow: true,
            isPausedByUser: false,
            includePaperAudio: coord.effectivePlaybackIncludePaperAudio
        )
        XCTAssertEqual(resumeDecision.audioMode, .ambientMixSilent)

        // Audio session transition to silent MUST deactivate playback session and notify background music
        let silentSteps = FolioPreviewAudioSessionPolicy.transitionSteps(
            from: .playbackAudibleThroughMuteSwitch,
            didActivatePlaybackSession: true,
            to: .ambientMixSilent
        )
        XCTAssertEqual(silentSteps, [.mutePlayer, .deactivateAndNotifyOthers, .setAmbientMixWithOthers])

        // Even redundant same-mode silent sync must release playback session if still active
        let defensiveSteps = FolioPreviewAudioSessionPolicy.transitionSteps(
            from: .ambientMixSilent,
            didActivatePlaybackSession: true,
            to: .ambientMixSilent
        )
        XCTAssertEqual(defensiveSteps, [.mutePlayer, .deactivateAndNotifyOthers, .setAmbientMixWithOthers])

        // Complete mute re-render
        try Data([0x00, 0x00, 0x00, 0x18]).write(to: urlOff)
        XCTAssertTrue(coord.acceptCompletion(generation: gen, binding: bindOff, fileURL: urlOff))
        XCTAssertFalse(coord.effectivePlaybackIncludePaperAudio)

        // Toggling audio back ON while old muted MP4 is still loaded must keep effective audio FALSE until audio MP4 arrives
        let bindOnStampOff = store.revealVideoExportBindingKey(
            configuration: .init(includeMicroStamp: false, includePaperAudio: true)
        )
        let actionBack = coord.beginToggle(
            targetBinding: bindOnStampOff,
            targetOptions: FolioRevealVideoOptionFlags(includePaperAudio: true, includeMicroStamp: false)
        )
        if case .startRender = actionBack {
            XCTAssertFalse(coord.effectivePlaybackIncludePaperAudio)
        } else {
            XCTFail("Expected startRender for uncached audio-on micro-stamp-off binding")
        }
    }

    func testSaveButtonStatePreservesPermissionDeniedFailureWhenRetryRequestIDNotCleared() {
        let reqID = UUID()
        let state = FolioPreviewSaveButtonState.resolve(
            decision: .writeToPhotos,
            isSavingLocally: false,
            localFailureMessage: "未开启相册写入权限，可直接分享或去设置开启。",
            retryRequestID: reqID,
            permissionDenied: true
        )
        XCTAssertEqual(
            state,
            .failed(
                message: "未开启相册写入权限，可直接分享或去设置开启。",
                retryRequestID: reqID,
                permissionDenied: true
            )
        )
    }

    // MARK: - 2. Module A: 180MB LRU Temp Storage Guard + Active URL Protection + Import Staging Cleanup

    func testTemporaryDiskGuardEnforcesLRUBudgetProtectsActiveURLAndCleansStaging() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave1DiskGuard-\(UUID().uuidString)", isDirectory: true)
        let exportsDir = root.appendingPathComponent("FolioZeroExports", isDirectory: true)
        let stagingDir = root.appendingPathComponent("FolioZeroImportStaging", isDirectory: true)
        try FileManager.default.createDirectory(at: exportsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let now = Date()
        let fm = FileManager.default
        let chunk1MB = Data(repeating: 0xAB, count: 1024 * 1024)

        func makeExportFolder(name: String, megabytes: Int, ageSeconds: TimeInterval) throws -> URL {
            let folder = exportsDir.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("artifact.bin")
            var blob = Data()
            blob.reserveCapacity(megabytes * 1024 * 1024)
            for _ in 0..<megabytes { blob.append(chunk1MB) }
            try blob.write(to: file)
            let stamp = now.addingTimeInterval(-ageSeconds)
            try fm.setAttributes([.modificationDate: stamp], ofItemAtPath: file.path)
            try fm.setAttributes([.modificationDate: stamp], ofItemAtPath: folder.path)
            return file
        }

        // Create 4 export folders totaling 24MB, test with 10MB budget (scaled exact equivalent of 240MB vs 180MB)
        let oldestProtectedFile = try makeExportFolder(name: "RevealVideo-Protected", megabytes: 6, ageSeconds: 10 * 3600) // >6h old, BUT protected!
        let oldEvictableFile = try makeExportFolder(name: "PrintPDF-Old", megabytes: 6, ageSeconds: 8 * 3600)            // >6h TTL -> evicted
        let midEvictableFile = try makeExportFolder(name: "RevealVideo-Mid", megabytes: 6, ageSeconds: 1200)             // <6h, LRU evicted to hit <=10MB
        let newestFile = try makeExportFolder(name: "RevealVideo-Newest", megabytes: 4, ageSeconds: 60)                  // kept (6 + 4 = 10MB <= 10MB)

        // Create 1 stale staging file (>30min) and 1 fresh staging file (5min)
        let staleStaging = stagingDir.appendingPathComponent("stale.heic")
        let freshStaging = stagingDir.appendingPathComponent("fresh.heic")
        try chunk1MB.write(to: staleStaging)
        try chunk1MB.write(to: freshStaging)
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-45 * 60)], ofItemAtPath: staleStaging.path)
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-5 * 60)], ofItemAtPath: freshStaging.path)

        // While importing: staging MUST NOT be touched
        let duringImport = LocalAssetStore.enforceTemporaryDiskBudget(
            exportsDirectory: exportsDir,
            stagingDirectory: stagingDir,
            exportMaxAge: 6 * 3600,
            exportMaxTotalBytes: 10 * 1024 * 1024,
            stagingMaxAge: 30 * 60,
            isImportInProgress: true,
            protectedURLs: [oldestProtectedFile],
            now: now
        )
        XCTAssertEqual(duringImport.removedStagingEntries, 0)
        XCTAssertTrue(fm.fileExists(atPath: staleStaging.path))
        XCTAssertLessThanOrEqual(duringImport.remainingExportBytes, 10 * 1024 * 1024)
        XCTAssertTrue(fm.fileExists(atPath: oldestProtectedFile.path), "Protected active preview file MUST survive TTL & LRU!")
        XCTAssertTrue(fm.fileExists(atPath: newestFile.path), "Newest export within budget MUST survive!")
        XCTAssertFalse(fm.fileExists(atPath: oldEvictableFile.path), "Expired >6h unprotected export MUST be evicted")
        XCTAssertFalse(fm.fileExists(atPath: midEvictableFile.path), "Older unprotected export exceeding LRU cap MUST be evicted")

        // When idle (not importing): >30min staging orphan is removed, 5min staging file survives
        let afterIdle = LocalAssetStore.enforceTemporaryDiskBudget(
            exportsDirectory: exportsDir,
            stagingDirectory: stagingDir,
            exportMaxAge: 6 * 3600,
            exportMaxTotalBytes: 10 * 1024 * 1024,
            stagingMaxAge: 30 * 60,
            isImportInProgress: false,
            protectedURLs: [oldestProtectedFile],
            now: now
        )
        XCTAssertEqual(afterIdle.removedStagingEntries, 1)
        XCTAssertFalse(fm.fileExists(atPath: staleStaging.path))
        XCTAssertTrue(fm.fileExists(atPath: freshStaging.path))
    }

    // MARK: - 3. Module A: 75-Frame Local Project Aligns Cleanly with PrivacyFirewall 60-Frame Contract

    @MainActor
    func test75FrameLocalProjectDoesNotTriggerRedLightPrivacyViolation() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave1Privacy75-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )
        let frames: [SemanticFrame] = (0..<75).map { idx in
            makeFrame(
                token: String(format: "asset://large_roll/f_%03d", idx),
                aestheticsScore: 0.40 + Double(idx % 50) * 0.01
            )
        }
        let pinnedCoverToken = frames[74].assetToken
        store.snapshot = FolioSnapshot(
            tripId: "large_roll_75",
            title: "京都大卷",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userConfirmedAudit: true,
            userLockedCoverToken: pinnedCoverToken
        )

        let payload = store.buildOutboundPrivacyPayload(confirmedOverride: true)
        XCTAssertEqual(payload.frames.count, PrivacyFirewall.maxFramesCount)
        XCTAssertTrue(
            payload.frames.contains(where: { $0.assetToken == pinnedCoverToken }),
            "Pinned cover frame MUST be prioritized into the 60-frame outbound summary"
        )

        let (_, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        XCTAssertTrue(report.isAllowed, "75-frame local project must pass PrivacyFirewall cleanly, violations=\(report.violations)")
        XCTAssertFalse(report.isFrameCountOutOfRangeViolation)
        XCTAssertFalse(report.hasPrivacyViolation)
    }

    // MARK: - 4. Module B: Fast Project Deletion Without Main-Thread Surviving JSON Decoding

    @MainActor
    func testDeleteProjectUsesCachedSummaryAssetTokensFastAcross30Projects() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave1FastDelete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio-snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        var summaries: [FolioProjectSummary] = []
        for i in 0..<30 {
            let pid = String(format: "proj_%02d", i)
            let token = "asset://\(pid)/f_001"
            summaries.append(
                FolioProjectSummary(
                    projectId: pid,
                    title: "卷 \(i + 1)",
                    coverAssetToken: token,
                    totalPhotoCount: 6,
                    selectedPhotoCount: 6,
                    publishMode: .xiaohongshuCarousel,
                    assetTokens: [token, "asset://\(pid)/f_002"]
                )
            )
        }
        store.projectSummaries = summaries

        let start = CFAbsoluteTimeGetCurrent()
        let deleted = store.deleteProject(projectId: "proj_15")
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0

        XCTAssertTrue(deleted)
        XCTAssertEqual(store.projectSummaries.count, 29)
        XCTAssertLessThan(elapsedMs, 50.0, "Cached assetTokens deleteProject must complete swiftly on main thread, took \(elapsedMs)ms")
    }

    private func makeKyotoDemoSnapshot(publishMode: PublishMode = .xiaohongshuCarousel) -> FolioSnapshot {
        FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: publishMode,
            frames: BuiltInFixtures.kyotoFrames(),
            frameLocalMetadata: BuiltInFixtures.kyotoLocalMetadata()
        )
    }

    // MARK: - 5. Module C: Portrait Golden Upper-Third Framing & Hair-Crown / Chin Protection

    func testPortraitKeepAllFacesProtectsHairCrownChinAndTargetsGoldenUpperThird() {
        let asset = ArtboardAssetMeta(
            file: "half_body.jpg",
            pixelSize: [1200, 1600],
            faces: [
                // Typical half-body portrait: face box occupies y=0.28...0.44 (height 0.16)
                ArtboardFaceBox(box: [0.38, 0.28, 0.24, 0.16], kind: .human, minor: false),
            ],
            salient: []
        )
        let photo = ArtboardPhotoNode(
            id: "hero",
            role: .hero,
            x: 0, y: 0, w: 1000, h: 625, // 16:10 horizontal slot cropping a 3:4 portrait photo
            asset: "asset://portrait/half_body",
            mask: ArtboardPhotoMask(shape: .rect),
            cropIntent: .keepAllFaces
        )

        let (crop, overflow) = ArtboardConstraintSolver.computeCropRect(
            photo: photo,
            asset: asset
        )
        XCTAssertFalse(overflow)

        let fy = 0.28 * 1600.0
        let fh = 0.16 * 1600.0
        let expectedCrownTop = max(0, fy - 0.38 * fh)
        let expectedChinBottom = min(1600.0, fy + 1.52 * fh)
        XCTAssertLessThanOrEqual(Double(crop.minY), expectedCrownTop + 1.0, "Hair crown must not be clipped")
        XCTAssertGreaterThanOrEqual(Double(crop.maxY), expectedChinBottom - 1.0, "Chin/neck margin must not be clipped")

        let faceMidY = fy + fh * 0.5
        let normalizedFaceMidInCrop = (faceMidY - Double(crop.minY)) / Double(crop.height)
        XCTAssertGreaterThanOrEqual(normalizedFaceMidInCrop, 0.36, "Face should sit near golden upper-third, got \(normalizedFaceMidInCrop)")
        XCTAssertLessThanOrEqual(normalizedFaceMidInCrop, 0.44, "Face should sit near golden upper-third, got \(normalizedFaceMidInCrop)")
    }

    // MARK: - 6. Module C: 5.8s Video Frame at 3.20s Has Zero Gray Rectangle Artifact

    func testRevealVideoFrameAt320SecondsHasNoGrayBackdropArtifact() async throws {
        let snapshot = makeKyotoDemoSnapshot()
        let result = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snapshot,
            configuration: .init(includeMicroStamp: true, includePaperAudio: false)
        )
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        let asset = AVURLAsset(url: result.fileURL)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.02, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.02, preferredTimescale: 600)

        let cg = try await gen.image(at: CMTime(seconds: 3.20, preferredTimescale: 600)).image
        dumpPNGIfRequested(cg, fileName: "video_act_3.20s.png")
        if let cg025 = try? await gen.image(at: CMTime(seconds: 0.25, preferredTimescale: 600)).image {
            dumpPNGIfRequested(cg025, fileName: "video_act_0.25s.png")
        }
        let w = cg.width
        let h = cg.height
        XCTAssertGreaterThan(w, 500)
        XCTAssertGreaterThan(h, 900)

        let srgb = CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try XCTUnwrap(CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Sample the upper & lower bands where the 3:4 portrait feature card previously flashed a solid #4D4D4D rectangle
        // above & below the wide spread (y = 22% and y = 78% of 1920px height, center x = 50%)
        let probeYs = [Int(Double(h) * 0.22), Int(Double(h) * 0.78)]
        let probeXs = [Int(Double(w) * 0.35), Int(Double(w) * 0.50), Int(Double(w) * 0.65)]
        for py in probeYs {
            for px in probeXs {
                let off = (py * w + px) * 4
                let maxChan = max(rgba[off], max(rgba[off + 1], rgba[off + 2]))
                XCTAssertLessThan(
                    maxChan,
                    32,
                    "At 3.20s pixel (\(px),\(py)) must stay dark studio backdrop (no #4D4D4D gray box), got rgb=(\(rgba[off]),\(rgba[off + 1]),\(rgba[off + 2]))"
                )
            }
        }
    }

    // MARK: - 7. Module C: A5 Print PDF Bleed Seam Continuity (<6/255 Channel Delta)

    func testA5PrintPDFPage1BleedMatchesInteriorPaperWithNoWhiteFrameSeam() throws {
        let snapshot = makeKyotoDemoSnapshot()
        let result = try FolioPrintPDFExporter.exportA5PrintPDF(from: snapshot)
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        let pdfDoc = try XCTUnwrap(CGPDFDocument(result.fileURL as CFURL))
        let page1 = try XCTUnwrap(pdfDoc.page(at: 1))

        let rasterW = 909
        let rasterH = 1275
        let srgb = CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 255, count: rasterW * rasterH * 4)
        let ctx = try XCTUnwrap(CGContext(
            data: &rgba,
            width: rasterW,
            height: rasterH,
            bitsPerComponent: 8,
            bytesPerRow: rasterW * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let mediaBox = page1.getBoxRect(CGPDFBox.mediaBox)
        ctx.scaleBy(x: CGFloat(rasterW) / mediaBox.width, y: CGFloat(rasterH) / mediaBox.height)
        ctx.drawPDFPage(page1)
        if let pdfRaster = ctx.makeImage() {
            dumpPNGIfRequested(pdfRaster, fileName: "a5_pdf_page_01.png")
        }

        // Also rasterize Page 2 (warm-cotton paper-margin interior page) to verify zero two-tone white bleed seam
        if let page2 = pdfDoc.page(at: 2) {
            var rgba2 = [UInt8](repeating: 255, count: rasterW * rasterH * 4)
            if let ctx2 = CGContext(
                data: &rgba2,
                width: rasterW,
                height: rasterH,
                bitsPerComponent: 8,
                bytesPerRow: rasterW * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                let mb2 = page2.getBoxRect(CGPDFBox.mediaBox)
                ctx2.scaleBy(x: CGFloat(rasterW) / mb2.width, y: CGFloat(rasterH) / mb2.height)
                ctx2.drawPDFPage(page2)
                if let pdfRaster2 = ctx2.makeImage() {
                    dumpPNGIfRequested(pdfRaster2, fileName: "a5_pdf_page_02.png")
                }
                func avgRGB2(xRange: Range<Int>, yRange: Range<Int>) -> (Double, Double, Double) {
                    var r = 0.0, g = 0.0, b = 0.0, n = 0.0
                    for y in yRange {
                        for x in xRange {
                            let off = (y * rasterW + x) * 4
                            r += Double(rgba2[off]); g += Double(rgba2[off + 1]); b += Double(rgba2[off + 2]); n += 1.0
                        }
                    }
                    return (r / max(1, n), g / max(1, n), b / max(1, n))
                }
                let outerTop2 = avgRGB2(xRange: 300..<600, yRange: 6..<18)
                let innerTop2 = avgRGB2(xRange: 300..<600, yRange: 66..<78)
                let delta2 = max(abs(outerTop2.0 - innerTop2.0), max(abs(outerTop2.1 - innerTop2.1), abs(outerTop2.2 - innerTop2.2)))
                XCTAssertLessThan(delta2, 6.0, "A5 PDF page 2 paper-margin outer bleed must match interior paper (delta=\(delta2))")
            }
        }

        func avgRGB(xRange: Range<Int>, yRange: Range<Int>) -> (Double, Double, Double) {
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            for y in yRange {
                for x in xRange {
                    let off = (y * rasterW + x) * 4
                    r += Double(rgba[off])
                    g += Double(rgba[off + 1])
                    b += Double(rgba[off + 2])
                    n += 1.0
                }
            }
            return (r / max(1, n), g / max(1, n), b / max(1, n))
        }

        // Page 1 is a full-bleed photographic cover: verify zero two-tone white bleed frame across the 3mm trim seam
        // (outer 3mm bleed at y=13..<17 vs immediately inside trim at y=18..<22, plus confirm no pure-white border frame).
        let outerTrimEdge = avgRGB(xRange: 300..<600, yRange: 13..<17)
        let innerTrimEdge = avgRGB(xRange: 300..<600, yRange: 18..<22)
        let maxDelta = max(
            abs(outerTrimEdge.0 - innerTrimEdge.0),
            max(abs(outerTrimEdge.1 - innerTrimEdge.1), abs(outerTrimEdge.2 - innerTrimEdge.2))
        )
        XCTAssertLessThan(
            maxDelta,
            8.0,
            "A5 PDF page 1 full-bleed cover trim seam \(outerTrimEdge) vs \(innerTrimEdge) must be continuous with no white border (delta=\(maxDelta))"
        )
        let topBorderAvg = avgRGB(xRange: 100..<800, yRange: 0..<6)
        XCTAssertLessThan(
            (topBorderAvg.0 + topBorderAvg.1 + topBorderAvg.2) / 3.0,
            230.0,
            "A5 PDF page 1 full-bleed cover must extend photo pixels all the way into the 3mm outer bleed with zero white border"
        )
    }

    // MARK: - 8. Module C & D: Editorial Output Hygiene (4-Photo Note, Silver Scope, Darkroom Dedup, Demo Issue, Day/Night Title)

    func testEditorialOutputAndCopyHygieneGuards() {
        // S1-07: Demo snapshot never prints No.000
        let demoSnap = makeKyotoDemoSnapshot()
        XCTAssertNotEqual(demoSnap.formattedIssueNumber, "No.000")
        XCTAssertEqual(demoSnap.formattedIssueNumber, "SAMPLE")

        // S2-09: Cross-spread seam HUD suffix uses "跨页" instead of cryptic "中"
        XCTAssertEqual(DeckSeamlessFlipAnchorPosition.spreadSeam.shortSuffix, "跨页")

        // S1-13: Bright daytime photo captured at midnight clock does NOT get labeled "夜色"
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 0, minute: 24))!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 0, minute: 30))!
        let brightTitle = PhotoRecommendationClusterer.honestDateTitle(
            earliest: midnight,
            latest: midnight,
            now: now,
            calendar: cal,
            averageLuminance: 0.72
        )
        XCTAssertFalse(brightTitle.contains("夜色"), "Bright daytime photos must not be labeled 夜色, got \(brightTitle)")

        // S1-06: 4-photo artboard hero_note never overlaps companion photos
        var snap4 = makeKyotoDemoSnapshot(publishMode: .artboardPoster)
        snap4.frames = Array(snap4.frames.prefix(4))
        var draft4 = snap4.resolvedArtboardDraft()
        draft4.stylePack = .warmCotton
        draft4.layoutKind = .magazinePage
        let heroToken = snap4.coverAssetToken ?? snap4.frames[0].assetToken
        draft4.notesByAssetToken[heroToken] = "午后刚下过一阵小雨"
        snap4.artboardDraft = draft4

        if let out4 = RealPhotoArtboardEngine.buildArtboard(from: snap4) {
            if let img4 = RealPhotoArtboardEngine.render(output: out4, scale: 1.0, strict: false).image {
                dumpPNGIfRequested(img4, fileName: "4photo_artboard.png")
            }
            let noteNode = out4.document.nodes.compactMap { node -> ArtboardTextNode? in
                if case .text(let t) = node, t.id == "note::\(heroToken)" { return t }
                return nil
            }.first
            let photoRects: [(String, CGRect)] = out4.document.nodes.compactMap { node in
                if case .photo(let p) = node { return (p.asset, CGRect(x: p.x, y: p.y, width: p.w, height: p.h)) }
                return nil
            }
            XCTAssertNotNil(noteNode)
            if let note = noteNode {
                let noteRect = CGRect(x: note.x, y: note.y, width: note.w, height: note.h)
                for (tok, pRect) in photoRects {
                    XCTAssertFalse(
                        noteRect.intersects(pRect),
                        "4-photo hero_note \(noteRect) must NOT intersect photo \(tok) \(pRect)"
                    )
                }
            }
        } else {
            XCTFail("Expected 4-photo warmCotton artboard output")
        }

        // S1-09: Silver Scope 3-frame poster has zero "FRAME 01" repetition & single vertical portrait uses breathing aspect
        var snapSilver3 = makeKyotoDemoSnapshot(publishMode: .artboardPoster)
        snapSilver3.frames = Array(snapSilver3.frames.prefix(3))
        var draftS3 = snapSilver3.resolvedArtboardDraft()
        draftS3.stylePack = .silverScope
        draftS3.layoutKind = .cinemaSequence
        snapSilver3.artboardDraft = draftS3
        if let outS3 = RealPhotoArtboardEngine.buildArtboard(from: snapSilver3) {
            let allTexts: [String] = outS3.document.nodes.compactMap { node in
                if case .text(let t) = node { return t.text }
                return nil
            }
            XCTAssertFalse(allTexts.contains(where: { $0.contains("FRAME 01") }), "Silver scope 3-frame must drop repetitive FRAME 01 labels")
        }

        var snapSilver1 = makeKyotoDemoSnapshot(publishMode: .artboardPoster)
        let portraitFrame = snapSilver1.frames.first(where: { $0.containsPortrait == true && $0.aspectRatio < 0.96 })
            ?? snapSilver1.frames.first(where: { $0.aspectRatio < 0.9 })
            ?? snapSilver1.frames[0]
        snapSilver1.frames = [portraitFrame]
        snapSilver1.userLockedCoverToken = portraitFrame.assetToken
        var draftS1 = snapSilver1.resolvedArtboardDraft()
        draftS1.stylePack = .silverScope
        draftS1.layoutKind = .cinemaSequence
        snapSilver1.artboardDraft = draftS1
        if let outS1 = RealPhotoArtboardEngine.buildArtboard(from: snapSilver1) {
            if let imgS1 = RealPhotoArtboardEngine.render(output: outS1, scale: 1.0, strict: false).image {
                dumpPNGIfRequested(imgS1, fileName: "silver_portrait.png")
            }
            let photoNode = outS1.document.nodes.compactMap { node -> ArtboardPhotoNode? in
                if case .photo(let p) = node { return p }
                return nil
            }.first
            if let p = photoNode {
                let slotAR = p.w / max(1, p.h)
                XCTAssertLessThanOrEqual(slotAR, 1.92, "Single vertical portrait in silverScope must use breathing 16:9 / 1.85:1 aspect, got \(slotAR)")
            }
        }

        // S1-10: Darkroom Noir 2-photo poster does not repeat identical "2 帧 · FOLIOZERO" twice
        var snapDark2 = makeKyotoDemoSnapshot(publishMode: .artboardPoster)
        snapDark2.frames = Array(snapDark2.frames.prefix(2))
        var draftD2 = snapDark2.resolvedArtboardDraft()
        draftD2.stylePack = .darkroomNoir
        draftD2.layoutKind = .atmosphericPlate
        snapDark2.artboardDraft = draftD2
        if let outD2 = RealPhotoArtboardEngine.buildArtboard(from: snapDark2) {
            if let imgD2 = RealPhotoArtboardEngine.render(output: outD2, scale: 1.0, strict: false).image {
                dumpPNGIfRequested(imgD2, fileName: "darkroom_2photo.png")
            }
            let duplicateExifCount = outD2.document.nodes.compactMap { node -> String? in
                if case .text(let t) = node, t.text.contains("FOLIOZERO") { return t.text }
                return nil
            }.count
            XCTAssertLessThanOrEqual(duplicateExifCount, 1, "Darkroom 2-photo poster must not print duplicate FOLIOZERO exif twice")
        }

        // S2-02: Daytime warm street photos without EXIF never output "日落时分" in xiaohongshu or moments captions
        let warmStreetFrames = (0..<3).map {
            makeFrame(token: "asset://street/f_\($0)", sceneCategory: .goldenHour)
        }
        let xhsMinimal = SocialCopyGenerator.xiaohongshuCopy(
            style: .minimal,
            narrativeAnchor: nil,
            title: "这组照片",
            frames: warmStreetFrames,
            slideCount: 5,
            localMetadata: [:],
            isBuiltInDemo: false
        )
        XCTAssertFalse(xhsMinimal.title.contains("日落时分"), "Warm daytime street photos without sunset EXIF must not output 日落时分, got \(xhsMinimal.title)")

        // S1-07: Multi-page deck cover never prints "1 帧  ·  FOLIOZERO"
        let deckOutputs = RealPhotoArtboardEngine.buildDeckOutputs(from: demoSnap)
        if let coverDoc = deckOutputs?.first?.document {
            let coverTexts: [String] = coverDoc.nodes.compactMap { node in
                if case .text(let t) = node { return t.text }
                return nil
            }
            XCTAssertFalse(coverTexts.contains(where: { $0.contains("1 帧") }), "Multi-page deck cover must show full deck count, not 1 帧: \(coverTexts)")
        }
    }

    // MARK: - 9. Codex R1 P0: Fail-Safe Delete on Corrupted Surviving Legacy Archive + Generation Fence

    private func makeTinyJPEGData() throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels: [UInt8] = [180, 140, 100, 255, 120, 90, 60, 255, 80, 60, 40, 255, 220, 190, 160, 255]
        let ctx = try XCTUnwrap(CGContext(
            data: &pixels,
            width: 2,
            height: 2,
            bitsPerComponent: 8,
            bytesPerRow: 8,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cg = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    @MainActor
    func testDeleteProjectFailsSafeOnCorruptedSurvivingLegacyArchiveAndPreservesSharedAssets() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR1FailSafe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let reg = try assetStore.registerStreamingImageData(
            try makeTinyJPEGData(),
            tripId: "shared_trip",
            commitRegistryImmediately: true
        )
        let sharedToken = reg.token
        XCTAssertTrue(assetStore.hasAsset(for: sharedToken))

        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio-snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        // Create two legacy summaries (assetTokens == nil) where proj_corrupt has invalid JSON on disk
        let foliosDir = dir.appendingPathComponent("Folios", isDirectory: true)
        let delDir = foliosDir.appendingPathComponent("proj_del", isDirectory: true)
        let corruptDir = foliosDir.appendingPathComponent("proj_corrupt", isDirectory: true)
        try FileManager.default.createDirectory(at: delDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: corruptDir, withIntermediateDirectories: true)

        let delSnap = FolioSnapshot(
            tripId: "proj_del",
            title: "待删卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: sharedToken)]
        )
        try JSONEncoder().encode(delSnap).write(to: delDir.appendingPathComponent("snapshot.json"))
        // Corrupt surviving legacy archive!
        try Data("{not-valid-json".utf8).write(to: corruptDir.appendingPathComponent("snapshot.json"))

        store.projectSummaries = [
            FolioProjectSummary(
                projectId: "proj_del",
                title: "待删卷",
                coverAssetToken: sharedToken,
                totalPhotoCount: 1,
                selectedPhotoCount: 1,
                publishMode: .xiaohongshuCarousel,
                assetTokens: nil
            ),
            FolioProjectSummary(
                projectId: "proj_corrupt",
                title: "损坏存活卷",
                coverAssetToken: sharedToken,
                totalPhotoCount: 1,
                selectedPhotoCount: 1,
                publishMode: .xiaohongshuCarousel,
                assetTokens: nil
            ),
        ]

        XCTAssertTrue(store.deleteProject(projectId: "proj_del"))
        await store.waitForLegacyOrphanCleanupForTesting()
        await Task.yield()

        XCTAssertTrue(
            assetStore.hasAsset(for: sharedToken),
            "Fail-safe P0: corrupted/unreadable surviving legacy archive MUST abort orphan asset GC and preserve shared assets!"
        )
    }

    @MainActor
    func testDeleteProjectAsyncLegacyScanSkipsRemovalWhenArchiveMutationGenerationAdvances() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR1GenFence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let reg = try assetStore.registerStreamingImageData(
            try makeTinyJPEGData(),
            tripId: "raced_trip",
            commitRegistryImmediately: true
        )
        let token = reg.token
        XCTAssertTrue(assetStore.hasAsset(for: token))

        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio-snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        let foliosDir = dir.appendingPathComponent("Folios", isDirectory: true)
        let delDir = foliosDir.appendingPathComponent("proj_del", isDirectory: true)
        let keepDir = foliosDir.appendingPathComponent("proj_keep", isDirectory: true)
        try FileManager.default.createDirectory(at: delDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: keepDir, withIntermediateDirectories: true)

        let delSnap = FolioSnapshot(
            tripId: "proj_del",
            title: "待删卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: token)]
        )
        let keepSnap = FolioSnapshot(
            tripId: "proj_keep",
            title: "存活旧卷",
            publishMode: .xiaohongshuCarousel,
            frames: []
        )
        try JSONEncoder().encode(delSnap).write(to: delDir.appendingPathComponent("snapshot.json"))
        try JSONEncoder().encode(keepSnap).write(to: keepDir.appendingPathComponent("snapshot.json"))

        store.projectSummaries = [
            FolioProjectSummary(
                projectId: "proj_del",
                title: "待删卷",
                coverAssetToken: token,
                totalPhotoCount: 1,
                selectedPhotoCount: 1,
                publishMode: .xiaohongshuCarousel,
                assetTokens: nil
            ),
            FolioProjectSummary(
                projectId: "proj_keep",
                title: "存活旧卷",
                coverAssetToken: nil,
                totalPhotoCount: 0,
                selectedPhotoCount: 0,
                publishMode: .xiaohongshuCarousel,
                assetTokens: nil
            ),
        ]

        // Deterministic concurrency barrier: pause background legacy scan while MainActor performs a concurrent archive mutation.
        let scanStarted = DispatchSemaphore(value: 0)
        let allowScanContinue = DispatchSemaphore(value: 0)
        store.onBeforeLegacyOrphanDiskScanForTesting = {
            scanStarted.signal()
            _ = allowScanContinue.wait(timeout: .now() + 5)
        }

        XCTAssertTrue(store.deleteProject(projectId: "proj_del"))
        XCTAssertEqual(scanStarted.wait(timeout: .now() + 5), .success)

        // Simulate concurrent project save/import advancing archiveMutationGeneration while scan is in flight
        store.snapshot = FolioSnapshot(
            tripId: "proj_new_concurrent",
            title: "并发新建卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: token)]
        )
        store.isReadOnlyDemoSession = false
        store.isViewingEmptyLanding = false
        store.persistToDisk()

        allowScanContinue.signal()
        await store.waitForLegacyOrphanCleanupForTesting()
        await Task.yield()

        XCTAssertTrue(
            assetStore.hasAsset(for: token),
            "Generation fence P0: concurrent archiveMutationGeneration bump MUST skip stale background orphan deletion!"
        )
    }

    // MARK: - 10. Codex R1 P1: Dynamic Export Leases & 60s Recent-Write Grace Protect Cached Preview Videos

    func testActiveExportLeaseAndRecentWriteGracePreventLRUEvictionOfCachedPreviewVideo() throws {
        LocalAssetStore.resetExportLeasesForTesting()
        defer { LocalAssetStore.resetExportLeasesForTesting() }

        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR1LeaseLRU-\(UUID().uuidString)", isDirectory: true)
        let exportsDir = root.appendingPathComponent("FolioZeroExports", isDirectory: true)
        try fm.createDirectory(at: exportsDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let now = Date()
        let chunk1MB = Data(repeating: 0x5A, count: 1024 * 1024)

        func makeVideoFolder(name: String, megabytes: Int, ageSeconds: TimeInterval) throws -> URL {
            let folder = exportsDir.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("reveal.mp4")
            try Data(repeating: 0x5A, count: megabytes * chunk1MB.count).write(to: file)
            let mtime = now.addingTimeInterval(-ageSeconds)
            try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: file.path)
            try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: folder.path)
            return file
        }

        let cachedPreviewVideo = try makeVideoFolder(name: "RevealVideo-CachedRerender", megabytes: 6, ageSeconds: 1800)
        let freshlyWrittenVideo = try makeVideoFolder(name: "RevealVideo-Fresh20s", megabytes: 6, ageSeconds: 20)
        let staleUnleasedVideo = try makeVideoFolder(name: "RevealVideo-StaleUnleased", megabytes: 6, ageSeconds: 1200)

        // Acquire dynamic lease (simulating Preview Stage caching a rerendered MP4 after sweep was scheduled)
        let stageLease = LocalAssetStore.FolioExportLeaseHandle()
        stageLease.retain([cachedPreviewVideo])

        // Pass EMPTY static protectedURLs — protection MUST come dynamically from active lease + 60s write grace!
        let report1 = LocalAssetStore.enforceTemporaryDiskBudget(
            exportsDirectory: exportsDir,
            exportMaxAge: 6 * 3600,
            exportMaxTotalBytes: 4 * 1024 * 1024,
            exportRecentWriteGraceInterval: 60,
            isImportInProgress: false,
            protectedURLs: [],
            now: now
        )
        XCTAssertTrue(fm.fileExists(atPath: cachedPreviewVideo.path), "Active export lease MUST protect cached rerendered preview video from 180MB LRU")
        XCTAssertTrue(fm.fileExists(atPath: freshlyWrittenVideo.path), "Freshly written (<60s) export directory MUST be protected by grace window")
        XCTAssertFalse(fm.fileExists(atPath: staleUnleasedVideo.path), "Unleased stale export older than 60s MUST be evicted")
        XCTAssertEqual(report1.removedExportEntries, 1)

        // Once stage closes and releases its lease, the previously cached video becomes evictable
        stageLease.releaseAll()
        let report2 = LocalAssetStore.enforceTemporaryDiskBudget(
            exportsDirectory: exportsDir,
            exportMaxAge: 6 * 3600,
            exportMaxTotalBytes: 4 * 1024 * 1024,
            exportRecentWriteGraceInterval: 60,
            isImportInProgress: false,
            protectedURLs: [],
            now: now
        )
        XCTAssertFalse(fm.fileExists(atPath: cachedPreviewVideo.path), "Released export lease MUST allow subsequent LRU reclamation")
        XCTAssertEqual(report2.removedExportEntries, 1)
    }

    // MARK: - 11. Codex R1 P1: FolioOutputIdentity Render Version Bump Invalidates Legacy Cache Fingerprints

    func testOutputIdentityRenderVersionBumpInvalidatesLegacyStep1Fingerprint() {
        XCTAssertNotEqual(
            FolioOutputIdentity.currentRenderVersion,
            "step1-v1",
            "Wave 1 framing & layout updates must bump FolioOutputIdentity.currentRenderVersion"
        )
        let snap = makeKyotoDemoSnapshot(publishMode: .xiaohongshuCarousel)
        let legacyIdentity = FolioOutputIdentity.compute(from: snap, renderVersion: "step1-v1")
        let currentIdentity = FolioOutputIdentity.compute(from: snap)

        XCTAssertNotEqual(legacyIdentity.layoutIdentity, currentIdentity.layoutIdentity)
        XCTAssertNotEqual(
            legacyIdentity.coverIdentity(maxPixelEdge: 600),
            currentIdentity.coverIdentity(maxPixelEdge: 600),
            "Upgraded installs must miss stale step1-v1 gallery cover caches and re-render with updated framing"
        )
    }

    // MARK: - 12. Codex R1 P2: Lowest-Score Locked Cover Frame Survives 60-Frame Outbound Truncation

    @MainActor
    func testOutbound60FrameCapUnconditionallyPreservesLowestScoreLockedCoverOverActiveCarousel() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR1LockedCover60-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        // 75 frames: first 65 are in activeCarouselOrder with high 0.95 aesthetics,
        // while frame 74 (locked cover) and frame 73 (pinned hero via lockedAssets) have the LOWEST aesthetics (0.05)
        // and are NOT even in activeCarouselOrder!
        let frames: [SemanticFrame] = (0..<75).map { idx in
            let isLowPinned = (idx == 73 || idx == 74)
            return makeFrame(
                token: String(format: "asset://pinned_cap/f_%03d", idx),
                aestheticsScore: isLowPinned ? 0.05 : 0.95
            )
        }
        let lockedCoverToken = frames[74].assetToken
        let pinnedHeroToken = frames[73].assetToken
        let activeCarousel65 = frames.prefix(65).map(\.assetToken)

        store.snapshot = FolioSnapshot(
            tripId: "pinned_cap_75",
            title: "低分锁定封面测试",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            lockedAssets: [pinnedHeroToken: LockedAssetRecord(locked: true)],
            userConfirmedAudit: true,
            userLockedCoverToken: lockedCoverToken,
            activeCarouselOrder: activeCarousel65
        )

        let payload = store.buildOutboundPrivacyPayload(confirmedOverride: true)
        XCTAssertEqual(payload.frames.count, PrivacyFirewall.maxFramesCount)
        XCTAssertTrue(
            payload.frames.contains(where: { $0.assetToken == lockedCoverToken }),
            "Lowest-score userLockedCoverToken MUST always survive 60-frame outbound truncation!"
        )
        XCTAssertTrue(
            payload.frames.contains(where: { $0.assetToken == pinnedHeroToken }),
            "Lowest-score pinned/locked hero frame MUST always survive 60-frame outbound truncation!"
        )

        let (_, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        XCTAssertTrue(report.isAllowed, "Truncated 60-frame payload must pass PrivacyFirewall, violations=\(report.violations)")
    }

    // MARK: - 13. Codex R2 P0: Stale Secondary Index Never Causes False Orphan Deletion (Disk JSON Is Source of Truth)

    @MainActor
    func testDeleteProjectIgnoresStaleSecondaryIndexAndProtectsDiskSharedAsset() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR2StaleIndex-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let sharedReg = try assetStore.registerStreamingImageData(
            try makeTinyJPEGData(),
            tripId: "stale_idx_shared",
            commitRegistryImmediately: true
        )
        let sharedToken = sharedReg.token

        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio-snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        let foliosDir = dir.appendingPathComponent("Folios", isDirectory: true)
        let delDir = foliosDir.appendingPathComponent("proj_del", isDirectory: true)
        let keepDir = foliosDir.appendingPathComponent("proj_keep", isDirectory: true)
        try FileManager.default.createDirectory(at: delDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: keepDir, withIntermediateDirectories: true)

        let delSnap = FolioSnapshot(
            tripId: "proj_del",
            title: "待删卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: sharedToken)]
        )
        // Real on-disk JSON of surviving proj_keep DOES reference `sharedToken`...
        let keepSnap = FolioSnapshot(
            tripId: "proj_keep",
            title: "磁盘含共享照的存活卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: sharedToken)]
        )
        try JSONEncoder().encode(delSnap).write(to: delDir.appendingPathComponent("snapshot.json"))
        try JSONEncoder().encode(keepSnap).write(to: keepDir.appendingPathComponent("snapshot.json"))

        // ...while secondary index `summary.assetTokens` is STALE and missing `sharedToken`!
        store.projectSummaries = [
            FolioProjectSummary(
                projectId: "proj_del",
                title: "待删卷",
                coverAssetToken: sharedToken,
                totalPhotoCount: 1,
                selectedPhotoCount: 1,
                publishMode: .xiaohongshuCarousel,
                assetTokens: [sharedToken]
            ),
            FolioProjectSummary(
                projectId: "proj_keep",
                title: "磁盘含共享照的存活卷",
                coverAssetToken: nil,
                totalPhotoCount: 0,
                selectedPhotoCount: 0,
                publishMode: .xiaohongshuCarousel,
                assetTokens: ["asset://stale_old/unrelated"]
            ),
        ]

        XCTAssertTrue(store.deleteProject(projectId: "proj_del"))
        await store.waitForLegacyOrphanCleanupForTesting()
        await Task.yield()

        XCTAssertTrue(
            assetStore.hasAsset(for: sharedToken),
            "Codex R2 P0: stale secondary index MUST NOT be trusted; real on-disk snapshot JSON must protect shared asset!"
        )
    }

    // MARK: - 14. Codex R2 P1: Deleting Active Project & Auto-Switching Still Reclaims Exclusive Orphans

    @MainActor
    func testDeleteActiveProjectAutoSwitchingToNextStillReclaimsExclusiveOrphanAssets() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR2ActiveDeleteGC-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let orphanJPEG = try makeTinyJPEGData()
        var sharedJPEG = try makeTinyJPEGData()
        sharedJPEG.append(contentsOf: [0x21, 0x22, 0x23, 0x24])

        let orphanReg = try assetStore.registerStreamingImageData(
            orphanJPEG,
            tripId: "active_only",
            deduplicateByContentHash: false,
            commitRegistryImmediately: true
        )
        let sharedReg = try assetStore.registerStreamingImageData(
            sharedJPEG,
            tripId: "shared_both",
            deduplicateByContentHash: false,
            commitRegistryImmediately: true
        )
        let orphanToken = orphanReg.token
        let sharedToken = sharedReg.token

        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio-snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        // Persist surviving next project first
        store.isReadOnlyDemoSession = false
        store.isViewingEmptyLanding = false
        store.snapshot = FolioSnapshot(
            tripId: "proj_next",
            title: "下一卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: sharedToken)]
        )
        store.persistToDisk()

        // Persist currently active project referencing both an exclusive orphan and a shared asset
        store.snapshot = FolioSnapshot(
            tripId: "proj_active",
            title: "当前活跃卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: orphanToken), makeFrame(token: sharedToken)]
        )
        store.persistToDisk()
        XCTAssertEqual(store.snapshot.tripId, "proj_active")
        let refGenBeforeDelete = store.assetReferenceMutationGeneration

        // Deleting active project automatically calls switchToProject("proj_next")
        XCTAssertTrue(store.deleteProject(projectId: "proj_active"))
        XCTAssertEqual(store.snapshot.tripId, "proj_next")
        XCTAssertEqual(
            store.assetReferenceMutationGeneration,
            refGenBeforeDelete,
            "Read-only auto-switch after deleting active project MUST NOT bump assetReferenceMutationGeneration"
        )

        await store.waitForLegacyOrphanCleanupForTesting()
        await Task.yield()

        XCTAssertFalse(
            assetStore.hasAsset(for: orphanToken),
            "Codex R2 P1: exclusive orphan asset of deleted active project MUST still be reclaimed after auto-switch!"
        )
        XCTAssertTrue(
            assetStore.hasAsset(for: sharedToken),
            "Shared asset still referenced by proj_next MUST remain intact"
        )
    }

    // MARK: - 15. Codex R2 P1 + P2: Atomic Lease Eviction Concurrency Safety & 65 All-Locked Frames Keep Cover

    @MainActor
    func testConcurrentExportLeaseBlocksAtomicEvictionAndAll65LockedFramesPreserveLockedCover() throws {
        // Part A (P1): Concurrent lease vs atomic LRU eviction stress test (zero TOCTOU false deletion)
        LocalAssetStore.resetExportLeasesForTesting()
        defer { LocalAssetStore.resetExportLeasesForTesting() }

        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR2AtomicLease-\(UUID().uuidString)", isDirectory: true)
        let exportsDir = root.appendingPathComponent("FolioZeroExports", isDirectory: true)
        try fm.createDirectory(at: exportsDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let now = Date()
        let leasedFolder = exportsDir.appendingPathComponent("RevealVideo-LeasedConcurrent", isDirectory: true)
        try fm.createDirectory(at: leasedFolder, withIntermediateDirectories: true)
        let leasedFile = leasedFolder.appendingPathComponent("reveal.mp4")
        try Data(repeating: 0x33, count: 2 * 1024 * 1024).write(to: leasedFile)
        let oldMtime = now.addingTimeInterval(-3600)
        try fm.setAttributes([.modificationDate: oldMtime], ofItemAtPath: leasedFile.path)
        try fm.setAttributes([.modificationDate: oldMtime], ofItemAtPath: leasedFolder.path)

        LocalAssetStore.retainExportLease(for: leasedFile)
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "foliozero.test.atomic-lease-stress", attributes: .concurrent)
        for _ in 0..<12 {
            group.enter()
            queue.async {
                _ = LocalAssetStore.enforceTemporaryDiskBudget(
                    exportsDirectory: exportsDir,
                    exportMaxAge: 60,
                    exportMaxTotalBytes: 0,
                    exportRecentWriteGraceInterval: 0,
                    isImportInProgress: false,
                    protectedURLs: [],
                    now: now
                )
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 10), .success)
        XCTAssertTrue(
            fm.fileExists(atPath: leasedFile.path),
            "Atomic lock-guarded eviction MUST NEVER delete a leased export directory under concurrent sweeps!"
        )
        LocalAssetStore.releaseExportLease(for: leasedFile)

        // Part B (P2): Even when ALL 65 frames are locked with 0.99 aesthetics, lowest-score lockedCoverToken wins Tier 0
        let dir = fm.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR2AllLocked65-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        var lockedMap: [String: LockedAssetRecord] = [:]
        let frames: [SemanticFrame] = (0..<65).map { idx in
            let token = String(format: "asset://all_locked_65/f_%03d", idx)
            lockedMap[token] = LockedAssetRecord(locked: true)
            var frame = makeFrame(token: token, aestheticsScore: idx == 64 ? 0.01 : 0.99)
            frame.locked = true
            return frame
        }
        let lockedCoverToken = frames[64].assetToken

        store.snapshot = FolioSnapshot(
            tripId: "all_locked_65",
            title: "全锁封面独占测试",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            lockedAssets: lockedMap,
            userConfirmedAudit: true,
            userLockedCoverToken: lockedCoverToken
        )

        let payload = store.buildOutboundPrivacyPayload(confirmedOverride: true)
        XCTAssertEqual(payload.frames.count, PrivacyFirewall.maxFramesCount)
        XCTAssertTrue(
            payload.frames.contains(where: { $0.assetToken == lockedCoverToken }),
            "Codex R2 P2: userLockedCoverToken MUST occupy exclusive Tier 0 even when all 65 frames are locked!"
        )
        let (_, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        XCTAssertTrue(report.isAllowed, "All-locked 65-frame truncated payload must pass PrivacyFirewall")
    }
}
