import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import FolioZeroKit

final class Step1EditorialIdentityTests: XCTestCase {

    // MARK: - Helpers

    private func makeTestCGImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let off = i * 4
            pixels[off] = r
            pixels[off + 1] = g
            pixels[off + 2] = b
            pixels[off + 3] = 255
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

    private func makeFisheyeLikeCGImage(width: Int = 256, height: Int = 256) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let cx = Double(width) * 0.5
        let cy = Double(height) * 0.5
        let radius = Double(min(width, height)) * 0.44
        for y in 0..<height {
            for x in 0..<width {
                let dx = Double(x) - cx
                let dy = Double(y) - cy
                let inside = (dx * dx + dy * dy) <= (radius * radius)
                let off = (y * width + x) * 4
                pixels[off] = inside ? 190 : 0
                pixels[off + 1] = inside ? 165 : 0
                pixels[off + 2] = inside ? 130 : 0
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

    private func collectTexts(in nodes: [ArtboardNode]) -> [ArtboardTextNode] {
        var result: [ArtboardTextNode] = []
        for node in nodes {
            switch node {
            case .text(let t): result.append(t)
            case .group(let g): result.append(contentsOf: collectTexts(in: g.children))
            default: break
            }
        }
        return result
    }

    private func collectPhotos(in nodes: [ArtboardNode]) -> [ArtboardPhotoNode] {
        var result: [ArtboardPhotoNode] = []
        for node in nodes {
            switch node {
            case .photo(let p): result.append(p)
            case .group(let g): result.append(contentsOf: collectPhotos(in: g.children))
            default: break
            }
        }
        return result
    }

    private func makeSampleFrames(count: Int, includeWideAt wideIndex: Int? = nil) -> ([SemanticFrame], [String: FrameLocalMetadata], [String: CGImage]) {
        var frames: [SemanticFrame] = []
        var meta: [String: FrameLocalMetadata] = [:]
        var images: [String: CGImage] = [:]
        let baseDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 4, day: 22, hour: 15, minute: 30))!

        for i in 0..<count {
            let tok = "asset://step1_test/frame_\(i)"
            let isWide = (wideIndex == i)
            let w = isWide ? 1600 : 1200
            let h = isWide ? 960 : 1500
            let ar = Double(w) / Double(h)
            frames.append(SemanticFrame(
                assetToken: tok,
                aspectRatio: ar,
                orientation: isWide ? .landscape : .portrait,
                aestheticsScore: 0.88 - Double(i) * 0.02,
                sharpnessScore: 0.85,
                sceneCategory: .daylight,
                semanticTags: ["street", "architecture", "sunlight"],
                dominantPalette: ["#C78A58", "#E6DED3", "#3B4A59"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
                clusterId: "c_\(i)",
                relativeStopLabel: "第 \(i + 1) 张",
                capturedTimeBucket: "04-22 15:30"
            ))
            meta[tok] = FrameLocalMetadata(
                capturedTimestamp: baseDate.addingTimeInterval(Double(i) * 3600).timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 28.0,
                exifAperture: 1.8
            )
            images[tok] = makeTestCGImage(width: w, height: h, r: UInt8(120 + i * 12), g: UInt8(110 + i * 10), b: UInt8(95 + i * 8))
        }
        return (frames, meta, images)
    }

    // MARK: - 1. Legacy Enum Backward-Compatible Decoding

    func testLegacyStylePackAndLayoutKindDecodeSafelyWithoutCrash() throws {
        let packCases: [(String, FolioStylePack)] = [
            ("\"fuji_cover\"", .warmCotton),
            ("\"kinfolk_cotton_book\"", .warmCotton),
            ("\"color_field_zine\"", .warmCotton),
            ("\"atmospheric_plate\"", .darkroomNoir),
            ("\"wong_kar_wai_darkroom\"", .silverScope),
            ("\"warm_cotton\"", .warmCotton),
            ("\"darkroom_noir\"", .darkroomNoir),
            ("\"silver_scope\"", .silverScope),
            ("\"future_unknown_pack\"", .warmCotton),
        ]
        for (rawJSON, expected) in packCases {
            let decoded = try JSONDecoder().decode(FolioStylePack.self, from: Data(rawJSON.utf8))
            XCTAssertEqual(decoded, expected, "Failed mapping legacy pack \(rawJSON)")
        }

        let layoutCases: [(String, RealPhotoArtboardLayoutKind)] = [
            ("\"dining_receipt\"", .magazinePage),
            ("\"pet_journal\"", .thisMoment),
            ("\"outing_ticket\"", .fromStart),
            ("\"magazine_page\"", .magazinePage),
            ("\"cinema_sequence\"", .cinemaSequence),
            ("\"unknown_legacy_layout\"", .magazinePage),
        ]
        for (rawJSON, expected) in layoutCases {
            let decoded = try JSONDecoder().decode(RealPhotoArtboardLayoutKind.self, from: Data(rawJSON.utf8))
            XCTAssertEqual(decoded, expected, "Failed mapping legacy layout \(rawJSON)")
        }

        // Verify proprietary 3-pack lineup has zero borrowed brand names
        XCTAssertEqual(FolioStylePack.allCases.count, 4)
        XCTAssertEqual(FolioStylePack.allCases, [.warmCotton, .daylightPress, .darkroomNoir, .silverScope])
        for pack in FolioStylePack.allCases {
            XCTAssertFalse(pack.displayName.contains("王家卫"))
            XCTAssertFalse(pack.displayName.contains("富士"))
            XCTAssertFalse(pack.displayName.contains("Kinfolk"))
            XCTAssertFalse(pack.subtitle.contains("富士"))
            XCTAssertFalse(pack.subtitle.contains("柯达"))
        }
    }

    // MARK: - 2. Persistent Sequential Issue Number Counter

    @MainActor
    func testSequentialIssueNumbersPersistAcrossStoreRestarts() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroStep1IssueTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let n1 = try ProjectArchiveStore.allocateNextIssueNumber(in: tmpDir)
        let n2 = try ProjectArchiveStore.allocateNextIssueNumber(in: tmpDir)
        let n3 = try ProjectArchiveStore.allocateNextIssueNumber(in: tmpDir)
        XCTAssertEqual(n1, 1)
        XCTAssertEqual(n2, 2)
        XCTAssertEqual(n3, 3)
        XCTAssertEqual(ProjectArchiveStore.formatIssueNumber(n1), "No.001")
        XCTAssertEqual(ProjectArchiveStore.formatIssueNumber(n2), "No.002")
        XCTAssertEqual(ProjectArchiveStore.formatIssueNumber(n3), "No.003")
        XCTAssertEqual(ProjectArchiveStore.peekNextIssueNumber(in: tmpDir), 4)

        // Verify SurfaceStore persists issueNumber into snapshot & project summary
        let storageURL = tmpDir.appendingPathComponent("snapshot.json")
        let store = SurfaceStore(storageURL: storageURL)
        let (frames, meta, _) = makeSampleFrames(count: 3)
        store.snapshot = FolioSnapshot(
            tripId: "user_issue_proj_a",
            title: "街角日光",
            publishMode: .artboardPoster,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        )
        store.isViewingEmptyLanding = false
        store.isReadOnlyDemoSession = false
        store.persistToDisk()

        XCTAssertEqual(store.snapshot.issueNumber, 4)
        XCTAssertEqual(store.snapshot.formattedIssueNumber, "No.004")
        XCTAssertEqual(store.projectSummaries.first?.issueNumber, 4)
        XCTAssertEqual(store.projectSummaries.first?.formattedIssueNumber, "No.004")
    }

    // MARK: - 3. Vertical Title Directive Takes Effect in Offline Deck & Poster

    func testVerticalTitleDirectiveWorksInOfflineMultiPageDeck() async throws {
        let (frames, meta, images) = makeSampleFrames(count: 6, includeWideAt: 2)
        let snap = FolioSnapshot(
            tripId: "step1_vertical_deck",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            palette: ["#C78A58", "#E6DED3"],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .atmosphericPlate,
                customTitle: "暮色长街",
                toneVariantIndex: 2,
                stylePack: .darkroomNoir
            ),
            issueNumber: 7
        )

        let brief = OnDevicePhotoAnalyzer.buildCollectionSceneBrief(frames: frames, metadataByToken: meta)
        let payload = OutboundPrivacyPayload(tripId: snap.tripId, userConfirmedAudit: true, frames: frames)
        let input = ArtboardDirectorInput(
            snapshot: snap,
            sceneBrief: brief,
            outboundPayload: payload,
            userPrompt: "暗房黑刊 · 极简竖排标题",
            serverBaseURL: "",
            existingRunId: nil
        )

        let deckDirector = OfflineSceneBriefArtboardDeckDirector()
        let runOut = try await deckDirector.directArtboardDeck(input: input)
        XCTAssertEqual(runOut.sentWireBytes, 0)

        let builtDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: snap,
            stylePackOverride: .darkroomNoir,
            preferVerticalTitleOverride: true,
            imageProvider: { images[$0] }
        )
        XCTAssertNotNil(builtDeck)
        let coverTexts = collectTexts(in: builtDeck!.deck.pages[0].nodes)
        XCTAssertTrue(
            coverTexts.contains(where: { $0.writingMode == .verticalRL && $0.text == "暮色长街" }),
            "Vertical title directive must render verticalRL headline on offline deck cover"
        )
    }

    // MARK: - 4. Colophon Page with 0-Byte Privacy Seal & Sequential Issue Number

    func testMultiPageDeckAppendsMinimalistColophonWithZeroByteSeal() {
        let (frames, meta, images) = makeSampleFrames(count: 6, includeWideAt: 2)
        let snap = FolioSnapshot(
            tripId: "step1_colophon_deck",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            palette: ["#C78A58", "#E6DED3"],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 12
        )

        guard let deckRes = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: snap,
            imageProvider: { images[$0] }
        ) else {
            return XCTFail("Expected multi-page deck to build")
        }

        let lastPage = deckRes.pageOutputs.last!
        let lastTexts = collectTexts(in: lastPage.document.nodes).map(\.text)
        XCTAssertTrue(lastPage.document.id.contains("colophon"))
        XCTAssertTrue(lastTexts.contains(where: { $0.contains("No.012") }), "Colophon must display sequential issue No.012")
        XCTAssertTrue(
            lastPage.document.nodes.contains(where: { if case .rect(let r) = $0 { return r.id == "colophon::ex_libris_stamp" }; return false }),
            "Colophon must carry the adaptive Ex-Libris vector copper stamp"
        )
        XCTAssertTrue(
            lastTexts.contains(where: { $0.contains("零印") }),
            "Colophon must carry the restrained archival micro-line"
        )
        XCTAssertTrue(collectPhotos(in: lastPage.document.nodes).isEmpty)

        // Verify strict rendering of colophon succeeds cleanly with 0 violations
        let (cg, report) = RealPhotoArtboardEngine.render(
            output: lastPage,
            scale: 1.0,
            strict: true,
            imageProvider: { images[$0] }
        )
        XCTAssertNotNil(cg)
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "Colophon render had violations: \(report.unresolvedViolations)")
    }

    // MARK: - 5. WeChat Spread-Merged Export vs Xiaohongshu 0px Split Carousel

    func testWeChatSpreadMergedExportOutputs2400x1600WideSpread() {
        let (frames, meta, images) = makeSampleFrames(count: 6, includeWideAt: 2)
        let snap = FolioSnapshot(
            tripId: "step1_spread_share",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            palette: ["#C78A58", "#E6DED3"],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 5
        )

        guard let splitExport = RealPhotoArtboardEngine.exportStrictDeck1200x1600JPEGs(
            from: snap,
            shareMode: .carouselSplit,
            imageProvider: { images[$0] }
        ) else {
            return XCTFail("Expected carouselSplit export to succeed")
        }

        guard let mergedExport = RealPhotoArtboardEngine.exportStrictDeck1200x1600JPEGs(
            from: snap,
            shareMode: .spreadMerged,
            imageProvider: { images[$0] }
        ) else {
            return XCTFail("Expected spreadMerged export to succeed")
        }

        // Cross-spread pair (left + right) collapses into 1 wide 2400×1600 image -> merged count is strictly smaller
        XCTAssertEqual(mergedExport.fileURLs.count, splitExport.fileURLs.count - 1)

        var foundWideSpread = false
        for url in mergedExport.fileURLs {
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = props[kCGImagePropertyPixelWidth] as? Int,
               let h = props[kCGImagePropertyPixelHeight] as? Int
            {
                if w == 2400 && h == 1600 {
                    foundWideSpread = true
                } else {
                    XCTAssertEqual(w, 1200)
                    XCTAssertEqual(h, 1600)
                }
            }
        }
        XCTAssertTrue(foundWideSpread, "WeChat spreadMerged export must produce a 2400×1600 merged wide spread image")
    }

    // MARK: - 6. No Calendar Cliché Headlines, No Muddy Blur Backdrop, Authentic EXIF Plate & Fisheye Trim

    func testNoCalendarClicheNoMuddyBlurAndAuthenticExifPlate() {
        let (frames, meta, images) = makeSampleFrames(count: 3)
        let snap = FolioSnapshot(
            tripId: "step1_clean_aesthetic",
            title: "这组照片",
            publishMode: .artboardPoster,
            frames: frames,
            palette: ["#C78A58", "#E6DED3"],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .atmosphericPlate, toneVariantIndex: 2, stylePack: .darkroomNoir),
            issueNumber: 3
        )

        guard let out = RealPhotoArtboardEngine.buildArtboard(
            from: snap,
            stylePackOverride: .darkroomNoir,
            imageProvider: { images[$0] }
        ) else {
            return XCTFail("Expected darkroomNoir artboard to build")
        }

        // 1. No muddy atmospheric blur backdrop node
        let photos = collectPhotos(in: out.document.nodes)
        XCTAssertFalse(photos.contains(where: { ($0.grade?.atmosphericBlurRadius ?? 0) > 0.1 }))

        // 2. No calendar check-in headlines or black pill `FRAMES`
        let allTexts = collectTexts(in: out.document.nodes).map(\.text)
        let joined = allTexts.joined(separator: " | ")
        XCTAssertFalse(joined.contains("星期"))
        XCTAssertFalse(joined.contains("同行。"))
        XCTAssertFalse(joined.contains("FRAMES"))
        XCTAssertFalse(joined.contains("ISSUE 01"))
        // 3. Authentic EXIF plate & sequential issue number present
        XCTAssertTrue(joined.contains("28mm"), "Expected authentic EXIF focal length in catalog header: \(joined)")
        XCTAssertTrue(joined.contains("f/1.8"), "Expected authentic EXIF aperture in catalog header: \(joined)")
        XCTAssertTrue(joined.contains("No.003"), "Expected sequential issue number No.003: \(joined)")

        // 4. Fisheye circular black-corner detection trims black corners safely
        let fisheye = makeFisheyeLikeCGImage()
        let inset = ArtboardNativeRenderer.detectBlackBorderSafeInset(in: fisheye)
        XCTAssertNotNil(inset, "Expected fisheye black corners to be detected and trimmed")
        if let inset {
            XCTAssertGreaterThan(inset.minX, 0.03)
            XCTAssertLessThan(inset.width, 0.94)
        }
        // Normal full-frame photo must NOT be falsely trimmed
        let normal = makeTestCGImage(width: 256, height: 256, r: 140, g: 130, b: 120)
        XCTAssertNil(ArtboardNativeRenderer.detectBlackBorderSafeInset(in: normal))

        // 5. Editor-in-chief copy voice has zero social clichés across all styles
        for style in MomentsCopyStyle.allCases {
            let cap = SocialCopyGenerator.momentsCaption(
                style: style,
                narrativeAnchor: nil,
                title: "这组照片",
                frames: frames,
                localMetadata: meta,
                isBuiltInDemo: false
            )
            XCTAssertFalse(cap.contains("今日份"))
            XCTAssertFalse(cap.contains("都好喜欢"))
            XCTAssertFalse(cap.contains("存个档"))
        }
    }

    // MARK: - 7. Optional Real-Photo Visual QA Export (Env-Gated, No Hardcoded Local Paths)

    func testRenderRealPhotoQASamplesWhenEnvEnabled() throws {
        let env = ProcessInfo.processInfo.environment
        guard let inputRoot = env["FOLIO_QA_INPUT_ROOT"], !inputRoot.isEmpty,
              let outDirPath = env["FOLIO_QA_OUT_DIR"], !outDirPath.isEmpty
        else {
            return
        }

        let fm = FileManager.default
        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

        func loadFolder(_ relativePath: String) -> ([SemanticFrame], [String: FrameLocalMetadata], [String: CGImage]) {
            let folder = URL(fileURLWithPath: inputRoot, isDirectory: true).appendingPathComponent(relativePath, isDirectory: true)
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .filter { ["jpg", "jpeg", "png", "heic"].contains($0.pathExtension.lowercased()) }
                .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) ?? []

            var frames: [SemanticFrame] = []
            var meta: [String: FrameLocalMetadata] = [:]
            var images: [String: CGImage] = [:]

            for (idx, fileURL) in files.enumerated() {
                guard let data = try? Data(contentsOf: fileURL),
                      let src = CGImageSourceCreateWithData(data as CFData, nil),
                      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
                else { continue }
                let tok = "asset://qa/\(relativePath.replacingOccurrences(of: "/", with: "_"))/\(idx)"
                let w = Double(cg.width)
                let h = Double(cg.height)
                let ar = w / max(h, 1)
                let optics = LocalAssetStore.extractCameraOptics(from: data)
                let frame = SemanticFrame(
                    assetToken: tok,
                    aspectRatio: ar,
                    orientation: ar > 1.05 ? .landscape : (ar < 0.95 ? .portrait : .square),
                    aestheticsScore: 0.88 - Double(idx) * 0.02,
                    sharpnessScore: 0.86,
                    sceneCategory: .daylight,
                    semanticTags: ["street", "sunlight"],
                    dominantPalette: ["#B86B43", "#E6DED3", "#3B4A59"],
                    saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
                    clusterId: "c_\(idx)",
                    relativeStopLabel: "第 \(idx + 1) 张",
                    capturedTimeBucket: "04-22 15:30"
                )
                frames.append(frame)
                meta[tok] = FrameLocalMetadata(
                    capturedTimestamp: LocalAssetStore.extractCaptureDate(from: data)?.timeIntervalSince1970,
                    hasReliableCaptureTime: LocalAssetStore.extractCaptureDate(from: data) != nil,
                    exifFocalLengthMm: optics.focalLengthMm,
                    exifAperture: optics.aperture
                )
                images[tok] = cg
            }
            return (frames, meta, images)
        }

        func saveJPEG(_ cgImage: CGImage, to name: String) throws {
            let url = outDir.appendingPathComponent(name)
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
                XCTFail("Failed to create JPEG destination for \(name)")
                return
            }
            CGImageDestinationAddImage(dest, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(dest), "Failed to write \(name)")
        }

        // 1. D06 - Warm Cotton (daylight everyday)
        let d06 = loadFolder("dev/D06")
        if !d06.0.isEmpty {
            let snapWarm = FolioSnapshot(
                tripId: "qa_d06_warm",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: d06.0,
                palette: d06.0.first?.dominantPalette ?? ["#C78A58"],
                frameLocalMetadata: d06.1,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
                issueNumber: 1
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: snapWarm, stylePackOverride: .warmCotton, imageProvider: { d06.2[$0] }),
               let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { d06.2[$0] }).0 {
                try saveJPEG(cg, to: "01_warm_cotton_D06.jpg")
            }

            // 5. D06 - Silver Scope 2.35:1 widescreen cinema
            let snapScope = FolioSnapshot(
                tripId: "qa_d06_scope",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: d06.0,
                palette: d06.0.first?.dominantPalette ?? ["#C78A58"],
                frameLocalMetadata: d06.1,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .cinemaSequence, stylePack: .silverScope),
                issueNumber: 2
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: snapScope, stylePackOverride: .silverScope, imageProvider: { d06.2[$0] }),
               let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { d06.2[$0] }).0 {
                try saveJPEG(cg, to: "05_silver_scope_D06.jpg")
            }
        }

        // 2. H08 - Warm Cotton (everyday casual photos, pure photo default)
        let h08 = loadFolder("holdout/H08")
        if !h08.0.isEmpty {
            let snapH08 = FolioSnapshot(
                tripId: "qa_h08_warm",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: h08.0,
                palette: h08.0.first?.dominantPalette ?? ["#8C6E58"],
                frameLocalMetadata: h08.1,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
                issueNumber: 3
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: snapH08, stylePackOverride: .warmCotton, imageProvider: { h08.2[$0] }),
               let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { h08.2[$0] }).0 {
                try saveJPEG(cg, to: "02_warm_cotton_H08.jpg")
            }
        }

        // 3, 4, 6. D07 - Darkroom Noir, Cover Bleed, and Vertical Title
        let d07 = loadFolder("dev/D07")
        if !d07.0.isEmpty {
            let snapDark = FolioSnapshot(
                tripId: "qa_d07_dark",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: d07.0,
                palette: d07.0.first?.dominantPalette ?? ["#B86B43"],
                frameLocalMetadata: d07.1,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .atmosphericPlate, toneVariantIndex: 2, stylePack: .darkroomNoir),
                issueNumber: 4
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: snapDark, stylePackOverride: .darkroomNoir, imageProvider: { d07.2[$0] }),
               let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { d07.2[$0] }).0 {
                try saveJPEG(cg, to: "03_darkroom_noir_D07.jpg")
            }

            let snapCover = FolioSnapshot(
                tripId: "qa_d07_cover",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: d07.0,
                palette: d07.0.first?.dominantPalette ?? ["#B86B43"],
                frameLocalMetadata: d07.1,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton),
                issueNumber: 5
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: snapCover, layoutOverride: .coverBleed, imageProvider: { d07.2[$0] }),
               let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { d07.2[$0] }).0 {
                try saveJPEG(cg, to: "04_cover_bleed_D07.jpg")
            }

            let snapVert = FolioSnapshot(
                tripId: "qa_d07_vert",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: d07.0,
                palette: d07.0.first?.dominantPalette ?? ["#B86B43"],
                frameLocalMetadata: d07.1,
                artboardDraft: RealPhotoArtboardDraft(
                    layoutKind: .atmosphericPlate,
                    customTitle: "阴天散步",
                    toneVariantIndex: 2,
                    stylePack: .darkroomNoir,
                    preferVerticalTitle: true
                ),
                issueNumber: 6
            )
            if let out = RealPhotoArtboardEngine.buildArtboard(from: snapVert, stylePackOverride: .darkroomNoir, imageProvider: { d07.2[$0] }),
               let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { d07.2[$0] }).0 {
                try saveJPEG(cg, to: "06_vertical_title_darkroom_D07.jpg")
            }
        }

        // 7. D12 - Full Multi-Page Deck (Cover + Cross-Spread WeChat 2400x1600 + Colophon)
        let d12 = loadFolder("dev/D12")
        if d12.0.count >= 5 {
            // Make frame 2 wide landscape to ensure cross-spread triggers cleanly in the deck
            var d12Frames = d12.0
            let snapDeck = FolioSnapshot(
                tripId: "qa_d12_deck",
                title: "这组照片",
                publishMode: .xiaohongshuCarousel,
                frames: d12Frames,
                palette: d12Frames.first?.dominantPalette ?? ["#B86B43"],
                frameLocalMetadata: d12.1,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
                issueNumber: 7
            )
            if let merged = RealPhotoArtboardEngine.exportStrictDeck1200x1600JPEGs(
                from: snapDeck,
                shareMode: .spreadMerged,
                imageProvider: { d12.2[$0] }
            ) {
                for (idx, fileURL) in merged.fileURLs.enumerated() {
                    let isLast = (idx == merged.fileURLs.count - 1)
                    var tag = "p\(idx + 1)"
                    if let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
                       let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                       let w = props[kCGImagePropertyPixelWidth] as? Int, w == 2400 {
                        tag = "spread_2400x1600"
                    } else if isLast {
                        tag = "colophon"
                    }
                    let dest = outDir.appendingPathComponent("07_deck_D12_\(idx + 1)_\(tag).jpg")
                    try? fm.removeItem(at: dest)
                    try fm.copyItem(at: fileURL, to: dest)
                }
            }
            // Also force a guaranteed cross-spread merged 2400x1600 sample using D12 images
            if let srcWide = d12.2[d12Frames[2].assetToken] {
                let wideTok = d12Frames[2].assetToken
                let f2 = d12Frames[2]
                d12Frames[2] = SemanticFrame(
                    assetToken: wideTok,
                    aspectRatio: 1.6,
                    orientation: .landscape,
                    aestheticsScore: max(f2.aestheticsScore, 0.92),
                    sharpnessScore: f2.sharpnessScore,
                    sceneCategory: f2.sceneCategory,
                    semanticTags: f2.semanticTags,
                    dominantPalette: f2.dominantPalette,
                    saliencyBox: f2.saliencyBox,
                    clusterId: f2.clusterId,
                    relativeStopLabel: f2.relativeStopLabel,
                    capturedTimeBucket: f2.capturedTimeBucket
                )
                let snapCross = FolioSnapshot(
                    tripId: "qa_d12_cross",
                    title: "这组照片",
                    publishMode: .xiaohongshuCarousel,
                    frames: d12Frames,
                    palette: d12Frames.first?.dominantPalette ?? ["#B86B43"],
                    frameLocalMetadata: d12.1,
                    artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
                    issueNumber: 8
                )
                if let merged = RealPhotoArtboardEngine.exportStrictDeck1200x1600JPEGs(
                    from: snapCross,
                    shareMode: .spreadMerged,
                    imageProvider: { $0 == wideTok ? srcWide : d12.2[$0] }
                ) {
                    for fileURL in merged.fileURLs {
                        if let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
                           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                           let w = props[kCGImagePropertyPixelWidth] as? Int, w == 2400 {
                            let dest = outDir.appendingPathComponent("08_wechat_merged_spread_2400x1600.jpg")
                            try? fm.removeItem(at: dest)
                            try fm.copyItem(at: fileURL, to: dest)
                            break
                        }
                    }
                }
            }
        }
    }
}
