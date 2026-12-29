import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class Step3PublishEndpointsTests: XCTestCase {

    // MARK: - Helpers

    private func makeTestCGImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8, accentR: UInt8 = 217, accentG: UInt8 = 160, accentB: UInt8 = 102) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let t = Double(y) / Double(max(1, height - 1))
            for x in 0..<width {
                let off = (y * width + x) * 4
                let inBand = y > height / 3 && y < (height * 2) / 3 && x > width / 6 && x < (width * 5) / 6
                if inBand {
                    pixels[off] = UInt8(min(255, Int(Double(r) * (1.0 - t * 0.25) + Double(accentR) * 0.25)))
                    pixels[off + 1] = UInt8(min(255, Int(Double(g) * (1.0 - t * 0.25) + Double(accentG) * 0.25)))
                    pixels[off + 2] = UInt8(min(255, Int(Double(b) * (1.0 - t * 0.25) + Double(accentB) * 0.25)))
                } else {
                    pixels[off] = UInt8(min(255, max(0, Int(Double(r) * (0.7 + t * 0.3)))))
                    pixels[off + 1] = UInt8(min(255, max(0, Int(Double(g) * (0.7 + t * 0.3)))))
                    pixels[off + 2] = UInt8(min(255, max(0, Int(Double(b) * (0.7 + t * 0.3)))))
                }
                pixels[off + 3] = 255
            }
        }
        let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }

    private func makeMultiPageSnapshot(issueNumber: Int = 3, pack: FolioStylePack = .warmCotton) -> (FolioSnapshot, [String: CGImage]) {
        var frames: [SemanticFrame] = []
        var meta: [String: FrameLocalMetadata] = [:]
        var images: [String: CGImage] = [:]
        let baseDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 5, day: 18, hour: 14, minute: 20))!

        for i in 0..<6 {
            let tok = "asset://step3_deck/frame_\(i)"
            let isWide = (i == 2)
            let w = isWide ? 1600 : 1200
            let h = isWide ? 960 : 1500
            frames.append(SemanticFrame(
                assetToken: tok,
                aspectRatio: Double(w) / Double(h),
                orientation: isWide ? .landscape : .portrait,
                aestheticsScore: 0.90 - Double(i) * 0.02,
                sharpnessScore: 0.88,
                sceneCategory: i == 5 ? .nightScene : .daylight,
                semanticTags: i == 5 ? ["night", "lantern", "street"] : ["architecture", "sunlight", "alley"],
                dominantPalette: ["#D9A066", "#EAE2D4", "#2B2623"],
                saliencyBox: SaliencyBox(x: 0.22, y: 0.20, width: 0.56, height: 0.60),
                clusterId: "step3_c_\(i)",
                relativeStopLabel: "第 \(i + 1) 张",
                capturedTimeBucket: "05-18 14:20"
            ))
            meta[tok] = FrameLocalMetadata(
                capturedTimestamp: baseDate.addingTimeInterval(Double(i) * 2400).timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 35.0,
                exifAperture: 2.0
            )
            images[tok] = makeTestCGImage(
                width: w,
                height: h,
                r: UInt8(85 + i * 22),
                g: UInt8(95 + i * 16),
                b: UInt8(110 + i * 12)
            )
        }

        var draft = RealPhotoArtboardDraft()
        draft.stylePack = pack
        draft.layoutKind = pack.primaryLayout
        draft.customTitle = "午后晴空"

        let snapshot = FolioSnapshot(
            tripId: "trip_step3_deck",
            title: "午后晴空",
            narrativeAnchor: "午后晴空",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: draft,
            issueNumber: issueNumber
        )
        return (snapshot, images)
    }

    private func makeSinglePosterSnapshot(pack: FolioStylePack = .darkroomNoir) -> (FolioSnapshot, [String: CGImage]) {
        let tok = "asset://step3_poster/hero"
        let frame = SemanticFrame(
            assetToken: tok,
            aspectRatio: 0.8,
            orientation: .portrait,
            aestheticsScore: 0.92,
            sharpnessScore: 0.90,
            sceneCategory: .goldenHour,
            semanticTags: ["street", "sunlight"],
            dominantPalette: ["#D9A066", "#1C1A19", "#F3F0E9"],
            saliencyBox: SaliencyBox(x: 0.20, y: 0.18, width: 0.60, height: 0.64),
            clusterId: "step3_poster_c0",
            relativeStopLabel: "第 1 张",
            capturedTimeBucket: "05-18 17:30"
        )
        let img = makeTestCGImage(width: 1200, height: 1500, r: 165, g: 122, b: 84)
        var draft = RealPhotoArtboardDraft()
        draft.stylePack = pack
        draft.layoutKind = pack.primaryLayout
        draft.customTitle = "暮色街角"

        let snapshot = FolioSnapshot(
            tripId: "trip_step3_poster",
            title: "暮色街角",
            narrativeAnchor: "暮色街角",
            publishMode: .artboardPoster,
            frames: [frame],
            frameLocalMetadata: [
                tok: FrameLocalMetadata(
                    capturedTimestamp: Date(timeIntervalSince1970: 1_779_096_600).timeIntervalSince1970,
                    hasReliableCaptureTime: true,
                    exifFocalLengthMm: 50.0,
                    exifAperture: 1.4
                ),
            ],
            artboardDraft: draft,
            issueNumber: 7
        )
        return (snapshot, [tok: img])
    }

    // MARK: - 1. 4-Second Reveal & Flip Video Exporter Tests

    func testRevealVideoExporterProducesValid1080x1920FourSecondMP4ForMultiPageDeck() async throws {
        let (snapshot, images) = makeMultiPageSnapshot(issueNumber: 3, pack: .warmCotton)
        let result = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snapshot,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: result.fileURL.path))
        XCTAssertEqual(result.fileURL.pathExtension.lowercased(), "mp4")
        XCTAssertEqual(result.width, 1080)
        XCTAssertEqual(result.height, 1920)
        XCTAssertEqual(result.fps, 30)
        XCTAssertGreaterThan(result.fileSizeBytes, 50_000, "Exported H.264 MP4 should contain real encoded video frames")

        // Verify real AVAsset video track dimensions, duration, and nominal frame rate
        let asset = AVURLAsset(url: result.fileURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(videoTracks.count, 1, "MP4 must contain exactly 1 video track")

        let track = try XCTUnwrap(videoTracks.first)
        let naturalSize = try await track.load(.naturalSize)
        XCTAssertEqual(Int(naturalSize.width.rounded()), 1080)
        XCTAssertEqual(Int(naturalSize.height.rounded()), 1920)

        let duration = try await asset.load(.duration)
        let durationSec = CMTimeGetSeconds(duration)
        XCTAssertGreaterThanOrEqual(durationSec, 5.6, "Reveal video 2.0 must be 5.8s (>= 5.6s)")
        XCTAssertLessThanOrEqual(durationSec, 6.0, "Reveal video 2.0 must stay within 6.0s")

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1, "Default 5.8s reveal video must include procedural offline paper-sound AAC track")

        let nominalFPS = try await track.load(.nominalFrameRate)
        XCTAssertGreaterThanOrEqual(nominalFPS, 28.0)
        XCTAssertLessThanOrEqual(nominalFPS, 32.0)

        // Verify frames at key timestamps decode cleanly via AVAssetImageGenerator
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)

        for sec in [0.2, 0.8, 2.6, 5.4] {
            let cmTime = CMTime(seconds: sec, preferredTimescale: 600)
            let (cg, _) = try await generator.image(at: cmTime)
            XCTAssertEqual(cg.width, 1080)
            XCTAssertEqual(cg.height, 1920)
        }
    }

    func testRevealVideoExporterSupportsSinglePosterFallback() async throws {
        let (snapshot, images) = makeSinglePosterSnapshot(pack: .darkroomNoir)
        let result = try await FolioRevealVideoExporter.exportRevealVideo(
            from: snapshot,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        let asset = AVURLAsset(url: result.fileURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let durationSec = CMTimeGetSeconds(try await asset.load(.duration))
        XCTAssertGreaterThanOrEqual(durationSec, 5.6)
        XCTAssertLessThanOrEqual(durationSec, 6.0)
    }

    // MARK: - 2. A5 Print-Ready PDF (+3mm Bleed, 300dpi) Tests

    func testPrintPDFExporterWritesExactA5MediaBoxAndTrimBoxForMultiPageDeck() throws {
        let (snapshot, images) = makeMultiPageSnapshot(issueNumber: 5, pack: .warmCotton)
        let expectedOutputs = try XCTUnwrap(
            RealPhotoArtboardEngine.buildDeckOutputs(from: snapshot, imageProvider: { images[$0] })
        )
        XCTAssertGreaterThanOrEqual(expectedOutputs.count, 4, "Multi-page deck should contain cover, interior/spread, finale, and colophon")

        let result = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: snapshot,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: result.fileURL.path))
        XCTAssertEqual(result.fileURL.pathExtension.lowercased(), "pdf")
        XCTAssertEqual(result.pageCount, expectedOutputs.count)
        XCTAssertEqual(result.pagePixelWidth, 1819, "154mm @ 300dpi should be 1819px")
        XCTAssertEqual(result.pagePixelHeight, 2551, "216mm @ 300dpi should be 2551px")
        XCTAssertGreaterThan(result.fileSizeBytes, 80_000)

        let pdfDoc = try XCTUnwrap(CGPDFDocument(result.fileURL as CFURL))
        XCTAssertEqual(pdfDoc.numberOfPages, expectedOutputs.count)

        let ptPerMm = 72.0 / 25.4
        let expectedMediaW = 154.0 * ptPerMm
        let expectedMediaH = 216.0 * ptPerMm
        let expectedTrimX = 3.0 * ptPerMm
        let expectedTrimY = 3.0 * ptPerMm
        let expectedTrimW = 148.0 * ptPerMm
        let expectedTrimH = 210.0 * ptPerMm

        for pageNumber in 1...pdfDoc.numberOfPages {
            let page = try XCTUnwrap(pdfDoc.page(at: pageNumber))
            let mediaBox = page.getBoxRect(.mediaBox)
            let trimBox = page.getBoxRect(.trimBox)
            let bleedBox = page.getBoxRect(.bleedBox)

            XCTAssertEqual(mediaBox.origin.x, 0, accuracy: 0.25)
            XCTAssertEqual(mediaBox.origin.y, 0, accuracy: 0.25)
            XCTAssertEqual(mediaBox.width, expectedMediaW, accuracy: 0.25, "Page \(pageNumber) MediaBox width must be 154mm")
            XCTAssertEqual(mediaBox.height, expectedMediaH, accuracy: 0.25, "Page \(pageNumber) MediaBox height must be 216mm")

            XCTAssertEqual(bleedBox.width, expectedMediaW, accuracy: 0.25)
            XCTAssertEqual(bleedBox.height, expectedMediaH, accuracy: 0.25)

            XCTAssertEqual(trimBox.origin.x, expectedTrimX, accuracy: 0.25, "Page \(pageNumber) TrimBox X must be +3mm bleed")
            XCTAssertEqual(trimBox.origin.y, expectedTrimY, accuracy: 0.25, "Page \(pageNumber) TrimBox Y must be +3mm bleed")
            XCTAssertEqual(trimBox.width, expectedTrimW, accuracy: 0.25, "Page \(pageNumber) TrimBox width must be 148mm")
            XCTAssertEqual(trimBox.height, expectedTrimH, accuracy: 0.25, "Page \(pageNumber) TrimBox height must be 210mm")
        }
    }

    func testPrintPDFExporterSupportsSinglePosterMode() throws {
        let (snapshot, images) = makeSinglePosterSnapshot(pack: .silverScope)
        let result = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: snapshot,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        let pdfDoc = try XCTUnwrap(CGPDFDocument(result.fileURL as CFURL))
        XCTAssertEqual(pdfDoc.numberOfPages, 1)
        let page = try XCTUnwrap(pdfDoc.page(at: 1))
        let ptPerMm = 72.0 / 25.4
        XCTAssertEqual(page.getBoxRect(.mediaBox).width, 154.0 * ptPerMm, accuracy: 0.25)
        XCTAssertEqual(page.getBoxRect(.trimBox).width, 148.0 * ptPerMm, accuracy: 0.25)
    }

    // MARK: - 3. Real-Photo Visual QA Dump (No-Op Unless Explicitly Triggered via Env Var)

    func testOptionalVisualQARealSampleArtifactsDump() async throws {
        guard let dumpDirPath = ProcessInfo.processInfo.environment["FOLIOZERO_STEP3_QA_DIR"],
              !dumpDirPath.isEmpty
        else {
            return
        }

        let dumpDir = URL(fileURLWithPath: dumpDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dumpDir, withIntermediateDirectories: true)

        // Load real built-in 35mm clean-room samples from FolioZeroKit resources
        let sampleTokens = Array(LocalAssetStore.shared.builtInCuratedSampleTokens().prefix(6))
        XCTAssertGreaterThanOrEqual(sampleTokens.count, 6)

        var frames: [SemanticFrame] = []
        var meta: [String: FrameLocalMetadata] = [:]
        var images: [String: CGImage] = [:]
        let baseDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 5, day: 14, hour: 15, minute: 10))!

        for (idx, token) in sampleTokens.enumerated() {
            guard let cgRaw = LocalAssetStore.shared.loadDownsampledCGImage(for: token, tier: .export) else {
                continue
            }
            let cg: CGImage
            if idx == 2 {
                // Center-crop to 16:10 wide landscape so real multi-page deck generates a genuine seamless cross-spread!
                let srcW = CGFloat(cgRaw.width)
                let srcH = CGFloat(cgRaw.height)
                let targetAR: CGFloat = 1.60
                let crop: CGRect
                if srcW / srcH > targetAR {
                    let cw = srcH * targetAR
                    crop = CGRect(x: (srcW - cw) * 0.5, y: 0, width: cw, height: srcH)
                } else {
                    let ch = srcW / targetAR
                    crop = CGRect(x: 0, y: (srcH - ch) * 0.5, width: srcW, height: ch)
                }
                cg = cgRaw.cropping(to: crop.integral) ?? cgRaw
            } else {
                cg = cgRaw
            }

            let ar = Double(cg.width) / Double(max(1, cg.height))
            frames.append(SemanticFrame(
                assetToken: token,
                aspectRatio: ar,
                orientation: ar > 1.05 ? .landscape : .portrait,
                aestheticsScore: 0.92 - Double(idx) * 0.02,
                sharpnessScore: 0.89,
                sceneCategory: idx == 5 ? .nightScene : (idx == 3 ? .portrait : .daylight),
                semanticTags: idx == 5 ? ["night", "lantern", "rain"] : ["architecture", "street", "sunlight"],
                dominantPalette: ["#C78A58", "#E6DED3", "#2A2623"],
                saliencyBox: SaliencyBox(x: 0.20, y: 0.18, width: 0.60, height: 0.62),
                clusterId: "qa_c_\(idx)",
                relativeStopLabel: "第 \(idx + 1) 张",
                capturedTimeBucket: "05-14 15:10"
            ))
            meta[token] = FrameLocalMetadata(
                capturedTimestamp: baseDate.addingTimeInterval(Double(idx) * 2700).timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 35.0,
                exifAperture: 2.0
            )
            images[token] = cg
        }

        // A. Multi-page deck in Warm Cotton edition
        var deckDraft = RealPhotoArtboardDraft()
        deckDraft.stylePack = .warmCotton
        deckDraft.layoutKind = FolioStylePack.warmCotton.primaryLayout
        deckDraft.customTitle = "初夏漫游"
        let deckSnap = FolioSnapshot(
            tripId: "qa_step3_deck",
            title: "初夏漫游",
            narrativeAnchor: "初夏漫游",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: deckDraft,
            issueNumber: 1
        )

        // 1. Export real 4-second MP4 + 5 keyframe PNGs (0.3s, 1.2s, 2.2s, 3.2s, 4.0s)
        let mp4URL = dumpDir.appendingPathComponent("foliozero-reveal-no001.mp4")
        _ = try await FolioRevealVideoExporter.exportRevealVideo(
            from: deckSnap,
            outputURL: mp4URL,
            imageProvider: { images[$0] }
        )
        let asset = AVURLAsset(url: mp4URL)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        for sec in [0.3, 1.2, 2.2, 3.2, 4.0] {
            let (cg, _) = try await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600))
            let name = String(format: "video-frame-%.1fs.png", sec)
            try writePNG(cg, to: dumpDir.appendingPathComponent(name))
        }

        // 2. Export real A5 + 3mm bleed 300dpi PDF + rasterize cover, cross-spread left/right, and colophon
        let pdfURL = dumpDir.appendingPathComponent("foliozero-a5-bleed-no001.pdf")
        let pdfResult = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: deckSnap,
            outputURL: pdfURL,
            imageProvider: { images[$0] }
        )
        let pdfDoc = try XCTUnwrap(CGPDFDocument(pdfURL as CFURL))
        for p in 1...pdfDoc.numberOfPages {
            if let page = pdfDoc.page(at: p),
               let raster = rasterizePDFPage(page, scale: 2.0)
            {
                try writePNG(raster, to: dumpDir.appendingPathComponent(String(format: "pdf-page-%02d.png", p)))
            }
        }
        XCTAssertEqual(pdfDoc.numberOfPages, pdfResult.pageCount)

        // 3. Export real 3 editions posters + 2400x1600 merged spread + colophon for docs/media refresh
        for pack in FolioStylePack.allCases {
            var pDraft = RealPhotoArtboardDraft()
            pDraft.stylePack = pack
            pDraft.layoutKind = pack.primaryLayout
            pDraft.customTitle = pack == .silverScope ? "暮雨电车" : (pack == .darkroomNoir ? "暗房微光" : "初夏漫游")
            let pFrames = pack == .silverScope ? Array(frames.suffix(3)) : Array(frames.prefix(4))
            let pSnap = FolioSnapshot(
                tripId: "qa_edition_\(pack.rawValue)",
                title: pDraft.customTitle ?? "初夏漫游",
                narrativeAnchor: pDraft.customTitle,
                publishMode: .artboardPoster,
                frames: pFrames,
                frameLocalMetadata: meta,
                artboardDraft: pDraft,
                    issueNumber: 1
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: pSnap, imageProvider: { images[$0] }) {
                let (cg, _) = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: false, imageProvider: { images[$0] })
                if let cg {
                    try writePNG(cg, to: dumpDir.appendingPathComponent("edition-\(pack.rawValue).png"))
                }
            }
        }

        // Export 2400x1600 spread merged & colophon raw PNG from the multi-page deck
        if let outputs = RealPhotoArtboardEngine.buildDeckOutputs(from: deckSnap, imageProvider: { images[$0] }) {
            let items = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)
            for item in items {
                if case .crossSpreadPair(let l, let r, _) = item {
                    let (lCG, _) = RealPhotoArtboardEngine.render(output: outputs[l], scale: 1.0, strict: false, imageProvider: { images[$0] })
                    let (rCG, _) = RealPhotoArtboardEngine.render(output: outputs[r], scale: 1.0, strict: false, imageProvider: { images[$0] })
                    if let lCG, let rCG,
                       let merged = ArtboardNativeRenderer.shared.composeCrossSpreadImage(left: lCG, right: rCG, addSpineShadow: true)
                    {
                        try writePNG(merged, to: dumpDir.appendingPathComponent("spread-2400x1600.png"))
                    }
                }
            }
            if let last = outputs.last {
                let (cCG, _) = RealPhotoArtboardEngine.render(output: last, scale: 1.0, strict: false, imageProvider: { images[$0] })
                if let cCG {
                    try writePNG(cCG, to: dumpDir.appendingPathComponent("colophon-no001.png"))
                }
            }
        }
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "Step3QA", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Step3QA", code: 2)
        }
    }

    private func rasterizePDFPage(_ page: CGPDFPage, scale: CGFloat) -> CGImage? {
        let mediaBox = page.getBoxRect(.mediaBox)
        let trimBox = page.getBoxRect(.trimBox)
        let w = Int((mediaBox.width * scale).rounded())
        let h = Int((mediaBox.height * scale).rounded())
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.setFillColor(CGColor(colorSpace: cs, components: [1, 1, 1, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.drawPDFPage(page)
        // Draw subtle dashed copper TrimBox overlay ONLY on QA raster preview to visually verify 3mm bleed alignment
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.85, 0.45, 0.20, 0.65])!)
        ctx.setLineWidth(0.6)
        ctx.setLineDash(phase: 0, lengths: [3, 3])
        ctx.stroke(trimBox)
        ctx.restoreGState()
        return ctx.makeImage()
    }
}
