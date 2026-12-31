import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class V1Wave1EditorialAndReelTests: XCTestCase {
    // MARK: - Helpers

    private func makeTestImage(
        width: Int = 900,
        height: Int = 1200,
        r: UInt8,
        g: UInt8,
        b: UInt8
    ) throws -> CGImage {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let off = (y * width + x) * 4
                let grad = Int((Double(x + y) / Double(width + height)) * 28.0) - 14
                pixels[off] = UInt8(clamping: Int(r) + grad)
                pixels[off + 1] = UInt8(clamping: Int(g) + grad)
                pixels[off + 2] = UInt8(clamping: Int(b) + grad)
                pixels[off + 3] = 255
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
    }

    private func makeMultiPageSnapshot(pack: FolioStylePack = .daylightPress) throws -> (FolioSnapshot, [String: CGImage]) {
        let specs: [(String, Double, SceneCategory, UInt8, UInt8, UInt8)] = [
            ("hero", 0.75, .portrait, 198, 152, 126),
            ("food", 1.33, .indoor, 192, 126, 72),
            ("wide", 1.60, .daylight, 118, 148, 178),
            ("cafe", 0.80, .goldenHour, 184, 156, 122),
            ("park", 1.25, .daylight, 108, 142, 98),
            ("close", 0.75, .portrait, 190, 148, 124),
        ]
        let baseDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 5, day: 16, hour: 15, minute: 20))!
        var frames: [SemanticFrame] = []
        var meta: [String: FrameLocalMetadata] = [:]
        var images: [String: CGImage] = [:]

        for (idx, item) in specs.enumerated() {
            let tok = "asset://v1_wave1/\(item.0)"
            let w = item.1 >= 1.0 ? 1200 : 900
            let h = Int((Double(w) / item.1).rounded())
            images[tok] = try makeTestImage(width: w, height: h, r: item.3, g: item.4, b: item.5)
            frames.append(SemanticFrame(
                assetToken: tok,
                aspectRatio: item.1,
                orientation: item.1 >= 1.0 ? .landscape : .portrait,
                aestheticsScore: 0.92 - Double(idx) * 0.02,
                sharpnessScore: 0.90,
                sceneCategory: item.2,
                semanticTags: [item.0],
                dominantPalette: ["#FAF9F6", "#C89872"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.18, width: 0.6, height: 0.62),
                clusterId: "c_\(idx)",
                isCulled: false,
                relativeStopLabel: "stop_\(idx)",
                capturedTimeBucket: "afternoon",
                locked: idx == 0,
                containsPortrait: item.2 == .portrait
            ))
            meta[tok] = FrameLocalMetadata(
                capturedTimestamp: baseDate.addingTimeInterval(Double(idx) * 480).timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 35,
                exifAperture: 2.0
            )
        }
        let snapshot = FolioSnapshot(
            tripId: "v1_wave1_trip_\(pack.rawValue)",
            title: "公园散步",
            narrativeAnchor: "公园散步",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            palette: ["#FAF9F6", "#151517", "#D9A066"],
            userLockedCoverToken: frames.first?.assetToken,
            frameLocalMetadata: meta,
            projectRevision: 1,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: pack.primaryLayout,
                customTitle: "公园散步",
                toneVariantIndex: pack.defaultToneVariant,
                stylePack: pack
            ),
            issueNumber: 4
        )
        return (snapshot, images)
    }

    private func averageLuma(in image: CGImage, rect: CGRect) -> Double {
        let clamped = rect.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !clamped.isEmpty, let cropped = image.cropping(to: clamped) else { return 0 }
        let w = cropped.width
        let h = cropped.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        for i in stride(from: 0, to: buf.count, by: 4) {
            sum += 0.2126 * Double(buf[i]) + 0.7152 * Double(buf[i + 1]) + 0.0722 * Double(buf[i + 2])
        }
        return sum / Double(max(1, w * h))
    }

    // MARK: - 1. Fourth Style Pack 《日光画报》 Full-Stack Regression

    func testDaylightPressFourthStylePackOrderDecodingAndHighWhitePorcelainRendering() throws {
        // Canonical 4-slot order: 素棉日刊 / 日光画报 / 暗房黑刊 / 银盐宽幅
        XCTAssertEqual(
            FolioStylePack.allCases,
            [.warmCotton, .daylightPress, .darkroomNoir, .silverScope]
        )
        XCTAssertEqual(
            FolioStylePack.allCases.map(\.displayName),
            ["素棉日刊", "日光画报", "暗房黑刊", "银盐宽幅"]
        )
        XCTAssertEqual(FolioStylePack.daylightPress.primaryLayout, .daylightEditorial)
        XCTAssertEqual(FolioStylePack.daylightPress.filmLUT, .fz06DaylightPorcelain)
        XCTAssertFalse(FolioStylePack.daylightPress.isDarkBackdrop)
        XCTAssertEqual(FolioStylePack.inferred(from: .daylightEditorial), .daylightPress)

        // Legacy + new raw values decode cleanly without losing old user drafts
        let decodedLegacyCotton = try JSONDecoder().decode(FolioStylePack.self, from: Data(#""kinfolk_cotton_book""#.utf8))
        let decodedDaylight = try JSONDecoder().decode(FolioStylePack.self, from: Data(#""daylight_press""#.utf8))
        let decodedDaylightAlias = try JSONDecoder().decode(FolioStylePack.self, from: Data(#""daylight""#.utf8))
        let decodedNoir = try JSONDecoder().decode(FolioStylePack.self, from: Data(#""atmospheric_plate""#.utf8))
        let decodedSilver = try JSONDecoder().decode(FolioStylePack.self, from: Data(#""wong_kar_wai_darkroom""#.utf8))
        XCTAssertEqual(decodedLegacyCotton, .warmCotton)
        XCTAssertEqual(decodedDaylight, .daylightPress)
        XCTAssertEqual(decodedDaylightAlias, .daylightPress)
        XCTAssertEqual(decodedNoir, .darkroomNoir)
        XCTAssertEqual(decodedSilver, .silverScope)

        // Original 3 packs remain untouched (0 regression on LUT / primaryLayout / defaultToneVariant)
        XCTAssertEqual(FolioStylePack.warmCotton.filmLUT, .fz01CleanNeg)
        XCTAssertEqual(FolioStylePack.warmCotton.primaryLayout, .magazinePage)
        XCTAssertEqual(FolioStylePack.darkroomNoir.filmLUT, .fz02WarmSkin)
        XCTAssertEqual(FolioStylePack.darkroomNoir.primaryLayout, .atmosphericPlate)
        XCTAssertEqual(FolioStylePack.silverScope.filmLUT, .fz03SilverHalide)
        XCTAssertEqual(FolioStylePack.silverScope.primaryLayout, .cinemaSequence)

        // Daylight Press renders clean #FAF9F6 high-white porcelain artboard + multi-page deck + A5 PDF with 0 violations
        let (snap, images) = try makeMultiPageSnapshot(pack: .daylightPress)
        let singleOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: snap, stylePackOverride: .daylightPress, imageProvider: { images[$0] })
        )
        XCTAssertEqual(singleOut.layoutKind, .daylightEditorial)
        XCTAssertEqual(singleOut.document.designSystem.palette["paper"], "#FAF9F6")
        let (cg, report) = RealPhotoArtboardEngine.render(
            output: singleOut,
            scale: 1.0,
            strict: true,
            imageProvider: { images[$0] }
        )
        XCTAssertNotNil(cg)
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "Daylight editorial must render with 0 violations: \(report.unresolvedViolations)")

        let deck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap, stylePackOverride: .daylightPress, imageProvider: { images[$0] })
        )
        XCTAssertEqual(deck.unifiedFilmLUT, .fz06DaylightPorcelain)
        XCTAssertGreaterThanOrEqual(deck.pageOutputs.count, 4)

        let pdfRes = try FolioPrintPDFExporter.exportA5PrintPDF(from: snap, imageProvider: { images[$0] })
        defer { try? FileManager.default.removeItem(at: pdfRes.fileURL.deletingLastPathComponent()) }
        XCTAssertGreaterThan(pdfRes.fileSizeBytes, 50_000)
    }

    // MARK: - 2. 5.8s Reveal Video 2.0: Dual Track, Zero Banner Ads, Toggle & Identity Cache Invalidation

    @MainActor
    func testRevealVideoV2DualTrackSilentToggleMicroStampAndCacheInvalidation() async throws {
        let (snap, images) = try makeMultiPageSnapshot(pack: .daylightPress)

        // A. Identity & ExportBindingKey must change whenever micro-stamp or paper-audio toggles flip
        let baseId = FolioOutputIdentity.compute(from: snap)
        let idDefault = baseId.revealVideoIdentity(includeMicroStamp: true, includePaperAudio: true)
        let idNoStamp = baseId.revealVideoIdentity(includeMicroStamp: false, includePaperAudio: true)
        let idSilent = baseId.revealVideoIdentity(includeMicroStamp: true, includePaperAudio: false)
        let idCleanSilent = baseId.revealVideoIdentity(includeMicroStamp: false, includePaperAudio: false)
        XCTAssertEqual(Set([idDefault, idNoStamp, idSilent, idCleanSilent]).count, 4, "Every reveal video toggle combination must yield a distinct cache identity")

        let storeDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-VideoBind-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let store = SurfaceStore(
            storageURL: storeDir.appendingPathComponent("state.json"),
            autoLoadBuiltInIfEmpty: false
        )
        store.snapshot = snap
        let bindA = store.revealVideoExportBindingKey(configuration: .standardVertical)
        let bindB = store.revealVideoExportBindingKey(configuration: FolioRevealVideoExporter.ExportConfiguration(includeMicroStamp: false, includePaperAudio: true))
        let bindC = store.revealVideoExportBindingKey(configuration: FolioRevealVideoExporter.ExportConfiguration(includeMicroStamp: true, includePaperAudio: false))
        XCTAssertNotEqual(bindA, bindB)
        XCTAssertNotEqual(bindA, bindC)
        XCTAssertNotEqual(bindB, bindC)

        // B. Default 5.8s reel (micro-stamp ON, paper audio ON) -> 174 frames, 1 video track + 1 AAC audio track
        let fullRes = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snap,
            configuration: .standardVertical,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: fullRes.fileURL.deletingLastPathComponent()) }
        XCTAssertEqual(fullRes.frameCount, 174)
        XCTAssertEqual(fullRes.durationSeconds, 5.80, accuracy: 0.05)
        XCTAssertTrue(fullRes.hasAudioTrack)

        let fullAsset = AVURLAsset(url: fullRes.fileURL)
        let fullVideoTracks = try await fullAsset.loadTracks(withMediaType: .video)
        let fullAudioTracks = try await fullAsset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(fullVideoTracks.count, 1)
        XCTAssertEqual(fullAudioTracks.count, 1)

        // C. Silent + No-Micro-Stamp reel -> 1 video track + 0 audio tracks, and bottom-right corner stays clean dark studio
        let silentCfg = FolioRevealVideoExporter.ExportConfiguration(
            width: 1080,
            height: 1920,
            fps: 30,
            durationSeconds: 5.80,
            bitRate: 8_000_000,
            includeMicroStamp: false,
            includePaperAudio: false
        )
        let silentRes = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snap,
            configuration: silentCfg,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: silentRes.fileURL.deletingLastPathComponent()) }
        XCTAssertFalse(silentRes.hasAudioTrack)

        let silentAsset = AVURLAsset(url: silentRes.fileURL)
        let silentVideoTracks = try await silentAsset.loadTracks(withMediaType: .video)
        let silentAudioTracks = try await silentAsset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(silentVideoTracks.count, 1)
        XCTAssertEqual(silentAudioTracks.count, 0, "Muted reveal video must omit audio track")

        // D. Frame checks at 0.2s (glassine veil translucent, not pure black), top header zone (0 banner), bottom ad zone (0 box), and 5.4s micro-stamp toggle
        let genFull = AVAssetImageGenerator(asset: fullAsset)
        genFull.appliesPreferredTrackTransform = true
        genFull.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        genFull.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        let genSilent = AVAssetImageGenerator(asset: silentAsset)
        genSilent.appliesPreferredTrackTransform = true
        genSilent.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        genSilent.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        let (frame02, _) = try await genFull.image(at: CMTime(seconds: 0.2, preferredTimescale: 600))
        let centerLuma02 = averageLuma(in: frame02, rect: CGRect(x: 240, y: 500, width: 600, height: 800))
        XCTAssertGreaterThan(centerLuma02, 45.0, "0.2s glassine unveil frame must immediately show bright translucent cover, never black")

        let (frame54Stamped, _) = try await genFull.image(at: CMTime(seconds: 5.4, preferredTimescale: 600))
        let (frame54Clean, _) = try await genSilent.image(at: CMTime(seconds: 5.4, preferredTimescale: 600))

        // Top header band (y 130..250) and bottom old giant ad band (y 1690..1780) must be quiet dark studio (#0B0B0C..#181818)
        let topBannerLuma = averageLuma(in: frame54Stamped, rect: CGRect(x: 200, y: 140, width: 680, height: 110))
        let bottomFooterLuma = averageLuma(in: frame54Clean, rect: CGRect(x: 200, y: 1690, width: 680, height: 95))
        XCTAssertLessThan(topBannerLuma, 25.0, "Top header ad banner must be completely removed")
        XCTAssertLessThan(bottomFooterLuma, 25.0, "Bottom footer / copper ad box must be completely removed")

        // Corner micro-stamp zone (bottom-right) must have copper brightness when ON and stay dark studio when OFF
        let stampRect = CGRect(x: 780, y: 1790, width: 240, height: 65)
        let stampedCornerLuma = averageLuma(in: frame54Stamped, rect: stampRect)
        let cleanCornerLuma = averageLuma(in: frame54Clean, rect: stampRect)
        XCTAssertGreaterThan(stampedCornerLuma, cleanCornerLuma + 2.5, "Turning micro-stamp ON must render visible subtle copper corner mark")
        XCTAssertLessThan(cleanCornerLuma, 20.0, "Turning micro-stamp OFF must leave bottom-right corner completely blank")
    }

    // MARK: - 3. True 3-Tier Human Captions & Never Overwriting User Custom Copy

    func testTrueThreeTierHumanCopyAndUserCustomCaptionPreservation() throws {
        let (snap, _) = try makeMultiPageSnapshot(pack: .daylightPress)

        let minimal = SocialCopyGenerator.momentsCaption(
            style: .minimal,
            narrativeAnchor: snap.narrativeAnchor,
            title: snap.title,
            frames: snap.frames,
            localMetadata: snap.frameLocalMetadata,
            isBuiltInDemo: false
        )
        let plain = SocialCopyGenerator.momentsCaption(
            style: .atmosphere,
            narrativeAnchor: snap.narrativeAnchor,
            title: snap.title,
            frames: snap.frames,
            localMetadata: snap.frameLocalMetadata,
            isBuiltInDemo: false
        )
        let none = SocialCopyGenerator.momentsCaption(
            style: .whitespace,
            narrativeAnchor: snap.narrativeAnchor,
            title: snap.title,
            frames: snap.frames,
            localMetadata: snap.frameLocalMetadata,
            isBuiltInDemo: false
        )

        XCTAssertEqual(minimal, "周六午后 · 公园散步")
        XCTAssertNotEqual(minimal, plain)
        XCTAssertFalse(plain.isEmpty)
        XCTAssertEqual(none, "")

        let banned = ["留此", "收此", "九帧成页", "离线付印", "离线成册", "本机付印", "成册", " 帧"]
        for bad in banned {
            XCTAssertFalse(minimal.contains(bad), "Minimal copy must not contain '\(bad)': \(minimal)")
            XCTAssertFalse(plain.contains(bad), "Plain copy must not contain '\(bad)': \(plain)")
        }

        // Xiaohongshu 3-tier parity
        let xhsMinimal = SocialCopyGenerator.xiaohongshuCopy(for: snap, style: .minimal, slideCount: 6)
        let xhsPlain = SocialCopyGenerator.xiaohongshuCopy(for: snap, style: .atmosphere, slideCount: 6)
        let xhsNone = SocialCopyGenerator.xiaohongshuCopy(for: snap, style: .whitespace, slideCount: 6)
        XCTAssertEqual(xhsMinimal.title, "周六午后 · 公园散步")
        XCTAssertNotEqual(xhsMinimal.fullCopyText, xhsPlain.fullCopyText)
        XCTAssertEqual(xhsNone.fullCopyText, "")
        for bad in banned {
            XCTAssertFalse(xhsMinimal.fullCopyText.contains(bad))
            XCTAssertFalse(xhsPlain.fullCopyText.contains(bad))
        }

        // User hand-written caption MUST NEVER be overwritten when switching to .minimal / .atmosphere,
        // while selecting .whitespace ("不附文案") yields empty output (single source of truth with UI) without erasing stored custom text.
        let handWritten = "今天和朋友在湖边晒了一整个下午太阳"
        for style in MomentsCopyStyle.allCases {
            let m = SocialCopyGenerator.momentsCaption(
                style: style,
                narrativeAnchor: snap.narrativeAnchor,
                title: snap.title,
                frames: snap.frames,
                localMetadata: snap.frameLocalMetadata,
                isBuiltInDemo: false,
                userCustomCaption: handWritten
            )
            let x = SocialCopyGenerator.xiaohongshuCopy(
                style: style,
                narrativeAnchor: snap.narrativeAnchor,
                title: snap.title,
                frames: snap.frames,
                slideCount: 6,
                localMetadata: snap.frameLocalMetadata,
                isBuiltInDemo: false,
                userCustomCaption: handWritten
            )
            if style == .whitespace {
                XCTAssertEqual(m, "", "Selecting .whitespace must emit empty moments caption even when custom caption exists")
                XCTAssertEqual(x.fullCopyText, "", "Selecting .whitespace must emit empty XHS caption even when custom caption exists")
            } else {
                XCTAssertEqual(m, handWritten, "User custom caption must never be overwritten for style \(style)")
                XCTAssertEqual(x.fullCopyText, handWritten, "User custom XHS caption must never be overwritten for style \(style)")
            }
        }
    }

    // MARK: - 4. Local Working-Copy System Backup Boundary Explicit Exclusion

    func testLocalAssetStoreWorkingDirectoryAndFilesAreExplicitlyExcludedFromSystemBackup() throws {
        XCTAssertTrue(LocalAssetStore.backupPolicy.excludesWorkingCopiesFromSystemBackup)
        XCTAssertFalse(LocalAssetStore.backupPolicy.headline.isEmpty)
        XCTAssertFalse(LocalAssetStore.backupPolicy.plainLanguageExplanation.isEmpty)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-BackupBoundary-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalAssetStore(baseDirectory: tempDir)
        XCTAssertTrue(store.isWorkingDirectoryExcludedFromBackup, "Working-copy directory must explicitly set isExcludedFromBackup = true")

        let img = try makeTestImage(width: 240, height: 320, r: 160, g: 140, b: 120)
        let mutableData = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let reg = try store.registerStreamingImageData(
            mutableData as Data,
            tripId: "backup_test",
            commitRegistryImmediately: true
        )
        XCTAssertTrue(store.isAssetExcludedFromBackup(for: reg.token), "Registered 2048px working copy must explicitly set isExcludedFromBackup = true")
    }

    // MARK: - 5. Optional Real-Photo & 5.8s Reel Visual QA Export (Env-Gated, Zero Hardcoded Paths)

    func testExportV1Wave1VisualAndVideoQAAssetsWhenEnvEnabled() async throws {
        guard let outDirPath = ProcessInfo.processInfo.environment["FOLIO_V1_WAVE1_QA_OUT_DIR"],
              !outDirPath.isEmpty
        else {
            return
        }

        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func writePNG(_ image: CGImage, to url: URL) throws {
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                XCTFail("Failed to create PNG destination at \(url.path)")
                return
            }
            CGImageDestinationAddImage(dest, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
        }

        func loadBundledCG(_ name: String, subdirectory: String? = nil) throws -> CGImage {
            let url = Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: subdirectory)
                ?? Bundle.module.url(forResource: name, withExtension: "jpg")
            let fileURL = try XCTUnwrap(url, "Missing bundled test photo \(name).jpg")
            return try XCTUnwrap(LocalAssetStore.downsampleImage(at: fileURL, maxPixelSize: 2048))
        }

        let portraitCG = try loadBundledCG("scene-checkin-portrait", subdirectory: "Artboards")
        let foodCG = try loadBundledCG("scene-dinner-food", subdirectory: "Artboards")
        let cafeCG = try loadBundledCG("cafe-travertine-sun")
        let alleyCG = try loadBundledCG("kyoto-alley-hero")
        let matchaCG = try loadBundledCG("matcha-wagashi-counter")
        let riverCG = try loadBundledCG("riverside-portrait")

        let baseDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 5, day: 16, hour: 15, minute: 15))!

        func renderSingleComparison(
            token: String,
            cg: CGImage,
            title: String,
            scene: SceneCategory,
            isPortrait: Bool,
            tags: [String],
            pack: FolioStylePack,
            fileName: String
        ) throws {
            let ar = Double(cg.width) / Double(max(1, cg.height))
            let frame = SemanticFrame(
                assetToken: token,
                aspectRatio: ar,
                orientation: ar > 1.05 ? .landscape : .portrait,
                aestheticsScore: 0.94,
                sharpnessScore: 0.92,
                sceneCategory: scene,
                semanticTags: tags,
                dominantPalette: ["#E6D8C8", "#5A4638"],
                saliencyBox: SaliencyBox(x: 0.18, y: 0.14, width: 0.64, height: 0.68),
                clusterId: "qa_\(token)",
                isCulled: false,
                relativeStopLabel: "qa_stop",
                capturedTimeBucket: "afternoon",
                locked: true,
                containsPortrait: isPortrait
            )
            let snap = FolioSnapshot(
                tripId: "qa_\(fileName)",
                title: title,
                narrativeAnchor: title,
                publishMode: .artboardPoster,
                frames: [frame],
                palette: ["#FAF9F6", "#151517"],
                userLockedCoverToken: token,
                frameLocalMetadata: [
                    token: FrameLocalMetadata(
                        capturedTimestamp: baseDate.timeIntervalSince1970,
                        hasReliableCaptureTime: true,
                        exifFocalLengthMm: 35,
                        exifAperture: 2.0
                    ),
                ],
                projectRevision: 1,
                artboardDraft: RealPhotoArtboardDraft(
                    layoutKind: pack.primaryLayout,
                    selectedTokens: [token],
                    notesByAssetToken: [token: isPortrait ? "白瓷纸底 · 肤色自然提亮" : "去黄提鲜 · 保留食欲质感"],
                    customTitle: title,
                    toneVariantIndex: pack.defaultToneVariant,
                    stylePack: pack
                ),
                issueNumber: isPortrait ? 1 : 2
            )
            let out = try XCTUnwrap(
                RealPhotoArtboardEngine.buildArtboard(from: snap, stylePackOverride: pack, imageProvider: { _ in cg })
            )
            let (rendered, report) = RealPhotoArtboardEngine.render(
                output: out,
                scale: 1.0,
                strict: true,
                imageProvider: { _ in cg }
            )
            XCTAssertTrue(report.unresolvedViolations.isEmpty, "QA render \(fileName) had violations: \(report.unresolvedViolations)")
            try writePNG(try XCTUnwrap(rendered), to: outDir.appendingPathComponent(fileName))
        }

        // 1. Portrait & Food side-by-side comparison PNGs: Daylight Press vs Warm Cotton
        try renderSingleComparison(
            token: "asset://qa/portrait",
            cg: portraitCG,
            title: "清透人像",
            scene: .portrait,
            isPortrait: true,
            tags: ["portrait", "daylight"],
            pack: .daylightPress,
            fileName: "portrait-daylight.png"
        )
        try renderSingleComparison(
            token: "asset://qa/portrait",
            cg: portraitCG,
            title: "清透人像",
            scene: .portrait,
            isPortrait: true,
            tags: ["portrait", "daylight"],
            pack: .warmCotton,
            fileName: "portrait-warm-cotton.png"
        )
        try renderSingleComparison(
            token: "asset://qa/food",
            cg: foodCG,
            title: "周末餐桌",
            scene: .indoor,
            isPortrait: false,
            tags: ["food", "steak", "dinner"],
            pack: .daylightPress,
            fileName: "food-daylight.png"
        )
        try renderSingleComparison(
            token: "asset://qa/food",
            cg: foodCG,
            title: "周末餐桌",
            scene: .indoor,
            isPortrait: false,
            tags: ["food", "steak", "dinner"],
            pack: .warmCotton,
            fileName: "food-warm-cotton.png"
        )

        // 2. Real 5.8s Reveal Video 2.0: Full (glassine + paper audio + micro-stamp) & Clean Silent (no stamp + muted)
        let reelPhotos: [(String, CGImage, SceneCategory, Bool)] = [
            ("asset://qa_reel/p0", portraitCG, .portrait, true),
            ("asset://qa_reel/p1", cafeCG, .daylight, false),
            ("asset://qa_reel/p2", alleyCG, .daylight, false),
            ("asset://qa_reel/p3", foodCG, .indoor, false),
            ("asset://qa_reel/p4", matchaCG, .indoor, false),
            ("asset://qa_reel/p5", riverCG, .portrait, true),
        ]
        var reelFrames: [SemanticFrame] = []
        var reelMeta: [String: FrameLocalMetadata] = [:]
        var reelImages: [String: CGImage] = [:]
        for (idx, item) in reelPhotos.enumerated() {
            let ar = Double(item.1.width) / Double(max(1, item.1.height))
            reelImages[item.0] = item.1
            reelFrames.append(SemanticFrame(
                assetToken: item.0,
                aspectRatio: ar,
                orientation: ar > 1.05 ? .landscape : .portrait,
                aestheticsScore: 0.94 - Double(idx) * 0.015,
                sharpnessScore: 0.92,
                sceneCategory: item.2,
                semanticTags: [item.2.rawValue],
                dominantPalette: ["#FAF9F6", "#C89872"],
                saliencyBox: SaliencyBox(x: 0.20, y: 0.16, width: 0.60, height: 0.66),
                clusterId: "reel_\(idx)",
                isCulled: false,
                relativeStopLabel: "reel_stop_\(idx)",
                capturedTimeBucket: "afternoon",
                locked: idx == 0,
                containsPortrait: item.3
            ))
            reelMeta[item.0] = FrameLocalMetadata(
                capturedTimestamp: baseDate.addingTimeInterval(Double(idx) * 600).timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 35,
                exifAperture: 2.0
            )
        }
        let reelSnap = FolioSnapshot(
            tripId: "qa_reel_v2",
            title: "初夏漫游",
            narrativeAnchor: "初夏漫游",
            publishMode: .xiaohongshuCarousel,
            frames: reelFrames,
            palette: ["#FAF9F6", "#151517", "#D9A066"],
            userLockedCoverToken: reelFrames.first?.assetToken,
            frameLocalMetadata: reelMeta,
            projectRevision: 1,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .daylightEditorial,
                customTitle: "初夏漫游",
                toneVariantIndex: 0,
                stylePack: .daylightPress
            ),
            issueNumber: 1
        )

        let fullURL = outDir.appendingPathComponent("reveal-v2-full-5.8s.mp4")
        let fullResult = try await FolioRevealVideoExporter.exportRevealVideo(
            from: reelSnap,
            configuration: .standardVertical,
            outputURL: fullURL,
            imageProvider: { reelImages[$0] }
        )
        XCTAssertTrue(fullResult.hasAudioTrack)
        XCTAssertEqual(fullResult.frameCount, 174)

        let silentURL = outDir.appendingPathComponent("reveal-v2-clean-silent-5.8s.mp4")
        let silentResult = try await FolioRevealVideoExporter.exportRevealVideo(
            from: reelSnap,
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                includeMicroStamp: false,
                includePaperAudio: false
            ),
            outputURL: silentURL,
            imageProvider: { reelImages[$0] }
        )
        XCTAssertFalse(silentResult.hasAudioTrack)
        XCTAssertEqual(silentResult.frameCount, 174)
    }
}
