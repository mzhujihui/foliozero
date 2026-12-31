import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class BatchA1HardeningRegressionTests: XCTestCase {
    private func makeTempDir(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroBatchA1-\(name)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticJPEGData(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> Data {
        let cg = try makeSyntheticCGImage(width: width, height: height, r: r, g: g, b: b)
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "BatchA1Test", code: 1)
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "BatchA1Test", code: 2)
        }
        return mutable as Data
    }

    private func makeSyntheticCGImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            bytes[i * 4] = r
            bytes[i * 4 + 1] = g
            bytes[i * 4 + 2] = b
            bytes[i * 4 + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage() else {
            throw NSError(domain: "BatchA1Test", code: 3)
        }
        return cg
    }

    // MARK: 1. Recommendation Streaming Import (Zero Full-Batch Raw Buffer Hoarding)

    private final class StreamingTrackingRecommendationProvider: PhotoLibraryRecommendationProvider, @unchecked Sendable {
        private let lock = NSLock()
        let candidates: [PhotoCandidateAsset]
        let originalDataById: [String: Data]
        private var currentInFlight: Int = 0
        private(set) var peakInFlight: Int = 0
        private(set) var availabilityCheckCount: Int = 0
        private(set) var originalFetchCount: Int = 0

        init(candidates: [PhotoCandidateAsset], originalDataById: [String: Data]) {
            self.candidates = candidates
            self.originalDataById = originalDataById
        }

        func currentAuthorizationStatus() -> PhotoRecommendationAccessStatus { .authorized }
        func requestReadWriteAuthorization() async -> PhotoRecommendationAccessStatus { .authorized }
        func fetchRecentPhotoCandidates(limit: Int, lookbackDays: Int) async -> [PhotoCandidateAsset] {
            Array(candidates.prefix(limit))
        }

        func fetchLocalThumbnailProbe(
            for candidate: PhotoCandidateAsset,
            targetPixelSize: Int
        ) async -> PhotoThumbnailFetchResult {
            let probe = PhotoThumbnailProbe(
                localIdentifier: candidate.localIdentifier,
                isLocallyAvailable: true,
                isDocumentOrUtility: false,
                sharpnessScore: 0.82,
                dominantPaletteHexes: ["#C8A986", "#546D82"],
                averageLuminance: 0.55,
                isNightLike: false,
                isPortraitLike: false,
                aspectRatio: candidate.aspectRatio
            )
            return PhotoThumbnailFetchResult(probe: probe, thumbnailImage: nil)
        }

        func checkOriginalAvailability(localIdentifier: String) async -> PhotoOriginalAvailability {
            lock.withLock { availabilityCheckCount += 1 }
            return originalDataById[localIdentifier] != nil ? .localReady : .unavailable
        }

        func fetchOriginalImageData(localIdentifier: String, allowNetwork: Bool) async -> PhotoOriginalFetchResult {
            _ = allowNetwork
            lock.withLock {
                originalFetchCount += 1
                currentInFlight += 1
                peakInFlight = max(peakInFlight, currentInFlight)
            }
            // Small sleep so concurrent calls overlap if concurrency were unbounded
            try? await Task.sleep(nanoseconds: 25_000_000)
            let data = lock.withLock { () -> Data? in
                currentInFlight -= 1
                return originalDataById[localIdentifier]
            }
            return PhotoOriginalFetchResult(
                localIdentifier: localIdentifier,
                imageData: data,
                fileExtension: "jpg",
                isInCloudOnly: false
            )
        }

        func startObservingLibraryChanges(_ handler: @escaping @Sendable () -> Void) {}
        func stopObservingLibraryChanges() {}
        func presentLimitedLibraryPicker() {}
    }

    @MainActor
    func testRecommendationImportStreamsWithBoundedConcurrencyWithoutHoardingAllOriginals() async throws {
        let dir = makeTempDir("RecStream")
        let now = Date()
        var candidates: [PhotoCandidateAsset] = []
        var originals: [String: Data] = [:]
        for i in 0..<8 {
            let id = "STREAM_\(i)"
            candidates.append(PhotoCandidateAsset(
                localIdentifier: id,
                creationDate: now.addingTimeInterval(Double(-3600 + i * 120)),
                pixelWidth: 1600,
                pixelHeight: 2000
            ))
            originals[id] = try makeSyntheticJPEGData(
                width: 600,
                height: 800,
                r: UInt8(60 + i * 20),
                g: UInt8(110 + i * 10),
                b: UInt8(160 - i * 12)
            )
        }

        let provider = StreamingTrackingRecommendationProvider(candidates: candidates, originalDataById: originals)
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let controller = PhotoLibraryRecommendationController(provider: provider, prefStore: prefs)
        await controller.performRecommendationScan()
        let card = try XCTUnwrap(controller.cards.first)

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let ok = await controller.openOrImportRecommendation(card, into: store)
        XCTAssertTrue(ok)
        XCTAssertEqual(provider.availabilityCheckCount, 8, "Phase 3A must run zero-buffer availability check per asset")
        XCTAssertEqual(provider.originalFetchCount, 8, "Phase 3C must fetch each original exactly once on demand")
        XCTAssertLessThanOrEqual(
            provider.peakInFlight,
            StreamingImportCoordinator.maxConcurrentItems,
            "Recommendation import must strictly obey the <= 2 concurrent streaming window without hoarding all raw Data"
        )
        XCTAssertEqual(store.snapshot.frames.count, 8)
    }

    @MainActor
    func testFileBackedStreamingImportAndCloudUnavailableDiagnosisAndTempCleanup() async throws {
        let dir = makeTempDir("FileStreamCloud")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // 1) File-backed streaming registration removes temporary staged file and registers cleanly
        let stagedFile = dir.appendingPathComponent("staged_48mp_sim.jpg")
        try makeSyntheticJPEGData(width: 900, height: 1200, r: 190, g: 120, b: 80).write(to: stagedFile)

        let sources: [StreamingImportItemSource] = [
            StreamingImportItemSource(originalIndex: 0, fileExtension: "jpg", loadItem: {
                .file(stagedFile, removeAfterUse: true)
            }),
            StreamingImportItemSource(originalIndex: 1, fileExtension: "jpg", loadItem: {
                .cloudUnavailable
            }),
        ]
        let task = store.startStreamingImport(sources: sources, createNewProject: true)
        await task.value

        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedFile.path), "Temporary staged file must be deleted right after streaming registration")
        XCTAssertEqual(store.snapshot.frames.count, 1)
        let banner = try XCTUnwrap(store.statusBanner)
        XCTAssertTrue(banner.contains("iCloud 云端"), "Cloud-only missing photo must display clear human-readable iCloud notice: \(banner)")

        // 2) Mixed cloud-unavailable + stalled-timeout failure leaves prior project untouched and distinguishes both causes honestly
        let allCloudSources: [StreamingImportItemSource] = [
            StreamingImportItemSource(originalIndex: 0, loadItem: { .cloudUnavailable }),
            StreamingImportItemSource(originalIndex: 1, loadItem: { .timedOut }),
        ]
        let cloudTask = store.startStreamingImport(sources: allCloudSources, createNewProject: true)
        await cloudTask.value
        let cloudBanner = try XCTUnwrap(store.statusBanner)
        XCTAssertTrue(cloudBanner.contains("1 张原图还在 iCloud 云端"), "Cloud-unavailable failure must explain iCloud cause clearly: \(cloudBanner)")
        XCTAssertTrue(cloudBanner.contains("1 张高像素原片读取停滞超时"), "Timed-out transfer must be reported separately from offline iCloud: \(cloudBanner)")
        XCTAssertEqual(store.snapshot.frames.count, 1, "Prior project must stay untouched when all new imports fail")

        // 3) Stale temporary export directories (> 24h) cleaned up while fresh ones survive
        let exportRoot = dir.appendingPathComponent("FolioZeroExports", isDirectory: true)
        let oldExport = exportRoot.appendingPathComponent("ArtboardDeck-old", isDirectory: true)
        let freshExport = exportRoot.appendingPathComponent("ArtboardDeck-fresh", isDirectory: true)
        try FileManager.default.createDirectory(at: oldExport, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: freshExport, withIntermediateDirectories: true)
        let oldDate = Date().addingTimeInterval(-30 * 3600)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: oldExport.path)

        let removed = LocalAssetStore.cleanupStaleExportTempDirectories(olderThan: 24 * 3600, baseDirectory: exportRoot)
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldExport.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshExport.path))
    }

    // MARK: 2. Memory Warning Evicts Renderer Image Caches

    func testMemoryWarningEvictsArtboardRendererCaches() throws {
        let renderer = ArtboardNativeRenderer()
        let cg = try makeSyntheticCGImage(width: 240, height: 320, r: 165, g: 120, b: 85)
        let grade = ArtboardPhotoGrade(exposure: 0.15, saturation: 1.08, contrast: 1.04)

        _ = renderer.applyGrade(grade, to: cg, cacheKeyPrefix: "mem_warn_test")
        XCTAssertTrue(renderer.hasAnyCachedGradedImage, "applyGrade should populate bounded NSCache")

        renderer.handleMemoryWarning()
        XCTAssertFalse(renderer.hasAnyCachedGradedImage, "Memory warning must immediately evict graded image cache")
    }

    // MARK: 3. D14 Low-Res Cover Has Zero Bare-Paper Scrim & Zero autoBadge + D05 Diffusion Chroma Damping

    func testD14LowResCoverEliminatesBarePaperScrimAndAutoBadge() throws {
        // Low-res WeChat-style photo (680x510) with high edge clutter (which would trigger smartTightCrop zoom if unchecked)
        let lowResCG = try makeSyntheticCGImage(width: 680, height: 510, r: 195, g: 165, b: 140)
        let token = "asset://d14_a1/wechat_lowres"
        let frame = SemanticFrame(
            assetToken: token,
            aspectRatio: 680.0 / 510.0,
            orientation: .landscape,
            aestheticsScore: 0.80,
            sharpnessScore: 0.72,
            sceneCategory: .indoor,
            semanticTags: ["indoor"],
            dominantPalette: ["#C3A58C", "#52463D"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.20, width: 0.50, height: 0.55),
            clusterId: "c1",
            isCulled: false,
            relativeStopLabel: "Stop 01",
            capturedTimeBucket: "18:00-18:30",
            locked: false,
            containsPortrait: false,
            localCaption: nil
        )
        let meta = FrameLocalMetadata()
        var draft = RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        draft.customTitle = "同行。"
        let snap = FolioSnapshot(
            tripId: "d14_a1",
            publishMode: .artboardPoster,
            frames: [frame],
            frameLocalMetadata: [token: meta],
            artboardDraft: draft
        )

        let output = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: snap, imageProvider: { _ in lowResCG })
        )
        let (renderedCG, report) = RealPhotoArtboardEngine.render(
            output: output,
            scale: 1.0,
            strict: true,
            imageProvider: { _ in lowResCG }
        )
        XCTAssertNotNil(renderedCG)
        XCTAssertTrue(report.unresolvedViolations.isEmpty)

        // 1) Zero topScrim / bottomScrim on exposed light paper
        let hasTopScrim = report.document.nodes.contains { node in
            if case .rect(let r) = node { return r.fill == "topScrim" }
            return false
        }
        XCTAssertFalse(hasTopScrim, "D14 low-res cover must NEVER paint topScrim over exposed light paper")

        // 2) Zero autoBadge pills anywhere in real-photo artboard output
        for node in report.document.nodes {
            if case .text(let t) = node {
                XCTAssertNil(t.badge, "Real-photo artboard text '\(t.id ?? t.text)' must NEVER attach rounded autoBadge pill")
            }
        }
        XCTAssertFalse(
            report.changes.contains(where: { $0.action == "autoBadge" }),
            "Real-photo solver path must completely disable R4 autoBadge"
        )

        // 3) No EXIF fallback must use warm Chinese light word instead of rigid English color jargon
        let allTexts: [String] = report.document.nodes.compactMap {
            if case .text(let t) = $0 { return t.text }
            return nil
        }
        for txt in allTexts {
            for englishJargon in ["AMBER", "NOIR", "MIST", "BLUE", "PINE", "DUSK", "VERMILION"] {
                XCTAssertFalse(txt.contains(englishJargon), "No-EXIF macro anchor must not fall back to English color jargon '\(englishJargon)': \(txt)")
            }
        }
    }

    func testD05AtmosphericBackdropDampsOverSaturatedWarmYellow() throws {
        // Vivid neon-prone warm yellow image (RGB 250, 220, 20 -> HSV saturation ~0.92)
        let vividYellow = try makeSyntheticCGImage(width: 240, height: 320, r: 250, g: 220, b: 20)
        let renderer = ArtboardNativeRenderer()
        let blurred = renderer.applyGrade(
            ArtboardPhotoGrade(atmosphericBlurRadius: 42.0),
            to: vividYellow,
            cacheKeyPrefix: "d05_yellow_damping"
        )

        // Sample center pixel saturation of output atmospheric backdrop
        var pixel = [UInt8](repeating: 0, count: 4)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(blurred, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let r = Double(pixel[0]) / 255.0
        let g = Double(pixel[1]) / 255.0
        let b = Double(pixel[2]) / 255.0
        let mx = max(r, g, b)
        let mn = min(r, g, b)
        let outSat = mx > 1e-4 ? (mx - mn) / mx : 0.0
        XCTAssertLessThan(outSat, 0.72, "D05 atmospheric backdrop must damp vivid neon yellow into calm gallery saturation (got \(outSat))")
    }

    func testD14AtmosphericPlateKeepsSubtitleAndMicroTextHighContrastLightOnDarkDiffusedBackdrop() throws {
        // Reproduces D14 scene geometry: bright overcast sky on top 40% + dark green hill on bottom 60%.
        // Under atmospheric Gaussian blur (radius 68) + brightness damping + topScrim, the top masthead sits
        // on a dark charcoal diffused backdrop; R4 must NEVER reverse-darken light subtitle/micro text into muddy grey.
        let width = 680
        let height = 510
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let isSky = y < Int(Double(height) * 0.42)
            let r: UInt8 = isSky ? 205 : 42
            let g: UInt8 = isSky ? 212 : 64
            let b: UInt8 = isSky ? 218 : 38
            for x in 0..<width {
                let idx = (y * width + x) * 4
                bytes[idx] = r
                bytes[idx + 1] = g
                bytes[idx + 2] = b
                bytes[idx + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let skyHillCG = try XCTUnwrap(ctx.makeImage())

        let token = "asset://d14_a2/sky_hill"
        let frame = SemanticFrame(
            assetToken: token,
            aspectRatio: Double(width) / Double(height),
            orientation: .landscape,
            aestheticsScore: 0.80,
            sharpnessScore: 0.74,
            sceneCategory: .daylight,
            semanticTags: ["landscape", "hill"],
            dominantPalette: ["#2A4026", "#CDD4DA"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.50, height: 0.50),
            clusterId: "c1",
            isCulled: false,
            relativeStopLabel: "Stop 01",
            capturedTimeBucket: "16:00-16:30",
            locked: false,
            containsPortrait: false,
            localCaption: nil
        )
        var draft = RealPhotoArtboardDraft(layoutKind: .atmosphericPlate, stylePack: .darkroomNoir)
        draft.customTitle = "同行。"
        let snap = FolioSnapshot(
            tripId: "d14_a2_blur",
            publishMode: .artboardPoster,
            frames: [frame],
            frameLocalMetadata: [token: FrameLocalMetadata()],
            artboardDraft: draft
        )

        let output = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: snap, imageProvider: { _ in skyHillCG })
        )
        let (renderedCG, report) = RealPhotoArtboardEngine.render(
            output: output,
            scale: 1.0,
            strict: true,
            imageProvider: { _ in skyHillCG }
        )
        XCTAssertNotNil(renderedCG)
        XCTAssertTrue(report.unresolvedViolations.isEmpty)

        var checkedMastheadIds = Set<String>()
        for node in report.document.nodes {
            guard case .text(let t) = node else { continue }
            XCTAssertNil(t.badge, "Darkroom matte plate text must never attach rounded autoBadge")
            guard let id = t.id,
                  id == "darkroom_lockup::issue" || id == "poster::title" || id == "darkroom_lockup::micro"
            else { continue }
            checkedMastheadIds.insert(id)
            let resolvedStyle = report.document.resolveTextStyle(for: t)
            let color = report.document.designSystem.resolveSolidColor(resolvedStyle.fill, currentColor: nil)
            // Against dark matte paper (~0.02 luminance), every header text must pass WCAG AA (>= 4.5:1)
            XCTAssertGreaterThanOrEqual(
                ArtboardColor.contrastRatio(color.relativeLuminance, 0.02),
                4.5,
                "Darkroom matte header '\(id)' ('\(t.text)') must guarantee high WCAG contrast on dark matte paper"
            )
        }
        XCTAssertEqual(checkedMastheadIds, Set(["darkroom_lockup::issue", "poster::title", "darkroom_lockup::micro"]))
    }

    // MARK: 4. Human-Sounding Social Copy (Zero Software-Manual Wording + 3 Distinct Tones)

    func testHumanSocialCopyEliminatesSoftwareManualPhrasesAcrossAllTones() {
        let frames: [SemanticFrame] = (0..<6).map { idx in
            SemanticFrame(
                assetToken: "asset://human_copy/f\(idx)",
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.85,
                sharpnessScore: 0.86,
                sceneCategory: idx == 0 ? .portrait : (idx == 5 ? .nightScene : .daylight),
                semanticTags: ["street"],
                dominantPalette: ["#C8A986"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
                clusterId: "c1",
                isCulled: false,
                relativeStopLabel: "Stop 0\(idx + 1)",
                capturedTimeBucket: "18:00-18:30",
                locked: false,
                containsPortrait: idx == 0,
                localCaption: nil
            )
        }
        let cal = Calendar(identifier: .gregorian)
        let authenticDate = cal.date(from: DateComponents(year: 2026, month: 5, day: 16, hour: 18, minute: 30))!
        let localMeta = ["asset://human_copy/f0": FrameLocalMetadata(capturedTimestamp: authenticDate.timeIntervalSince1970, hasReliableCaptureTime: true)]

        XCTAssertEqual(MomentsCopyStyle.allCases.map(\.label), ["极简", "平实", "不附文案"])

        let forbiddenManualWords = [
            "挑出",
            "最清楚的",
            "3:4 卡片",
            "3:4 精选",
            "3:4 留白",
            "离线原生画刊",
            "统一了色调",
            "保留自然肤色",
            "保持自然肤色",
            "暂未选中",
            "白边和配色条",
            "拍糊的",
            "京都",
            "35mm",
        ]

        var momentsOutputs: [String] = []
        var xhsOutputs: [String] = []

        for tone in MomentsCopyStyle.allCases {
            let m = SocialCopyGenerator.momentsCaption(
                style: tone,
                narrativeAnchor: nil,
                title: "这组照片",
                frames: frames,
                localMetadata: localMeta,
                isBuiltInDemo: false
            )
            momentsOutputs.append(m)

            let xhs = SocialCopyGenerator.xiaohongshuCopy(
                style: tone,
                narrativeAnchor: nil,
                title: "这组照片",
                frames: frames,
                slideCount: 4,
                totalInputCount: 10,
                localMetadata: localMeta,
                isBuiltInDemo: false
            )
            xhsOutputs.append(xhs.fullCopyText)

            for bad in forbiddenManualWords {
                XCTAssertFalse(m.contains(bad), "Moments copy (\(tone.label)) must not contain tool-manual phrase '\(bad)': \(m)")
                XCTAssertFalse(xhs.fullCopyText.contains(bad), "XHS copy (\(tone.label)) must not contain tool-manual phrase '\(bad)': \(xhs.fullCopyText)")
            }
        }

        // V1 Wave 1: genuine 3-tier human copy (极简 / 平实 / 不附文案) with distinct outputs and empty whitespace tier
        XCTAssertEqual(Set(momentsOutputs).count, 3, "Three copy styles must produce three distinct outputs")
        XCTAssertEqual(Set(xhsOutputs).count, 3, "Three XHS copy styles must produce three distinct outputs")
        XCTAssertEqual(momentsOutputs[2], "", "不附文案 must produce empty string")
        XCTAssertEqual(xhsOutputs[2], "", "不附文案 XHS copy must produce empty string")
        for out in momentsOutputs + xhsOutputs {
            XCTAssertFalse(out.contains("今日份"))
            XCTAssertFalse(out.contains("都好喜欢"))
        }
    }
}
