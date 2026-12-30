import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import XCTest
@testable import FolioZeroKit

final class RealPhotoArtboardPlanCTests: XCTestCase {
    private func makeTempDir(_ suffix: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroPlanC-\(suffix)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticJPEG(
        width: Int,
        height: Int,
        r: CGFloat,
        g: CGFloat,
        b: CGFloat,
        pattern: Int = 0
    ) throws -> Data {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "PlanCTest", code: 1)
        }
        let w = CGFloat(width)
        let h = CGFloat(height)
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        switch pattern % 4 {
        case 1:
            // Horizon split + warm sun disk + vertical architectural stripes
            ctx.setFillColor(CGColor(red: min(1, r * 0.45 + 0.35), green: max(0, g * 0.55), blue: max(0, b * 0.35), alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.46))
            ctx.setFillColor(CGColor(red: 0.96, green: 0.78, blue: 0.24, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: w * 0.56, y: h * 0.56, width: min(w, h) * 0.30, height: min(w, h) * 0.30))
            for i in 0..<18 {
                let x = w * 0.08 + CGFloat(i) * (w * 0.84 / 18.0)
                let colH = h * (0.20 + CGFloat((i * 7) % 5) * 0.08)
                ctx.setFillColor(CGColor(
                    red: i % 2 == 0 ? 0.14 : 0.86,
                    green: i % 2 == 0 ? 0.22 : 0.62,
                    blue: i % 2 == 0 ? 0.30 : 0.26,
                    alpha: 1
                ))
                ctx.fill(CGRect(x: x, y: h * 0.08, width: w * 0.032, height: colH))
            }
        case 2:
            // Mountain triangles + bold concentric rings + diagonal bands
            ctx.setFillColor(CGColor(red: 0.16, green: 0.34, blue: 0.22, alpha: 1))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: h * 0.12))
            ctx.addLine(to: CGPoint(x: w * 0.38, y: h * 0.72))
            ctx.addLine(to: CGPoint(x: w * 0.76, y: h * 0.12))
            ctx.closePath()
            ctx.fillPath()
            ctx.setFillColor(CGColor(red: 0.82, green: 0.28, blue: 0.24, alpha: 1))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: w * 0.32, y: h * 0.12))
            ctx.addLine(to: CGPoint(x: w * 0.74, y: h * 0.82))
            ctx.addLine(to: CGPoint(x: w, y: h * 0.12))
            ctx.closePath()
            ctx.fillPath()
            for ring in 1...7 {
                let radius = min(w, h) * CGFloat(ring) * 0.045
                ctx.setStrokeColor(CGColor(
                    red: ring % 2 == 0 ? 0.95 : 0.10,
                    green: ring % 2 == 0 ? 0.92 : 0.15,
                    blue: ring % 2 == 0 ? 0.82 : 0.22,
                    alpha: 1
                ))
                ctx.setLineWidth(10)
                ctx.strokeEllipse(in: CGRect(x: w * 0.28 - radius, y: h * 0.62 - radius, width: radius * 2, height: radius * 2))
            }
        case 3:
            // Four-quadrant color block + horizontal crisp scan bars + rotated diamond
            ctx.setFillColor(CGColor(red: 0.78, green: 0.32, blue: 0.52, alpha: 1))
            ctx.fill(CGRect(x: 0, y: h * 0.5, width: w * 0.5, height: h * 0.5))
            ctx.setFillColor(CGColor(red: 0.18, green: 0.58, blue: 0.54, alpha: 1))
            ctx.fill(CGRect(x: w * 0.5, y: 0, width: w * 0.5, height: h * 0.5))
            for idx in 0..<24 {
                let y = h * 0.18 + CGFloat(idx) * (h * 0.64 / 24.0)
                ctx.setFillColor(CGColor(
                    red: idx % 2 == 0 ? 0.96 : 0.12,
                    green: idx % 2 == 0 ? 0.86 : 0.14,
                    blue: idx % 2 == 0 ? 0.32 : 0.20,
                    alpha: 1
                ))
                ctx.fill(CGRect(x: w * 0.16, y: y, width: w * 0.68, height: h * 0.014))
            }
        default:
            // Add crisp center texture detail so Laplacian ROI sharpness exceeds blur-cull threshold
            let cx0 = Int(Double(width) * 0.35)
            let cx1 = Int(Double(width) * 0.65)
            let cy0 = Int(Double(height) * 0.35)
            let cy1 = Int(Double(height) * 0.65)
            let step = 8
            for y in stride(from: cy0, to: cy1, by: step) {
                for x in stride(from: cx0, to: cx1, by: step) {
                    let alt = ((x / step) + (y / step)) % 2 == 0
                    let dr: CGFloat = alt ? min(1, r + 0.16) : max(0, r - 0.18)
                    let dg: CGFloat = alt ? min(1, g + 0.14) : max(0, g - 0.16)
                    let db: CGFloat = alt ? max(0, b - 0.14) : min(1, b + 0.16)
                    ctx.setFillColor(CGColor(red: dr, green: dg, blue: db, alpha: 1))
                    ctx.fill(CGRect(x: x, y: y, width: step, height: step))
                }
            }
        }
        let cg = try XCTUnwrap(ctx.makeImage())
        return try XCTUnwrap(ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.90))
    }

    private func makeSyntheticCGImage(width: Int, height: Int, r: CGFloat, g: CGFloat, b: CGFloat) throws -> CGImage {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "PlanCTest", code: 2)
        }
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func makeRealFrame(
        token: String,
        aspectRatio: Double,
        palette: [String],
        sharpness: Double = 0.85,
        aesthetics: Double = 0.82
    ) -> SemanticFrame {
        let orientation: FrameOrientation = abs(aspectRatio - 1.0) <= 0.08
            ? .square
            : (aspectRatio > 1.0 ? .landscape : .portrait)
        return SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: orientation,
            aestheticsScore: aesthetics,
            sharpnessScore: sharpness,
            sceneCategory: .daylight,
            semanticTags: ["photo", "scene"],
            dominantPalette: palette,
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: "cluster_\(token)",
            isCulled: false,
            cullReason: nil,
            relativeStopLabel: "第 01 张",
            capturedTimeBucket: OnDevicePhotoAnalyzer.unknownTimeBucket,
            locked: false,
            manualGrade: nil
        )
    }

    private func allTextStrings(in doc: ArtboardDocument) -> [String] {
        var out: [String] = []
        func walk(_ nodes: [ArtboardNode]) {
            for n in nodes {
                switch n {
                case .text(let t): out.append(t.text)
                case .group(let g): walk(g.children)
                default: break
                }
            }
        }
        walk(doc.nodes)
        return out
    }

    private func photoNode(id: String, in doc: ArtboardDocument) -> ArtboardPhotoNode? {
        func walk(_ nodes: [ArtboardNode]) -> ArtboardPhotoNode? {
            for n in nodes {
                switch n {
                case .photo(let p) where p.id == id: return p
                case .group(let g):
                    if let found = walk(g.children) { return found }
                default: break
                }
            }
            return nil
        }
        return walk(doc.nodes)
    }

    private func textNode(id: String, in doc: ArtboardDocument) -> ArtboardTextNode? {
        func walk(_ nodes: [ArtboardNode]) -> ArtboardTextNode? {
            for n in nodes {
                switch n {
                case .text(let t) where t.id == id: return t
                case .group(let g):
                    if let found = walk(g.children) { return found }
                default: break
                }
            }
            return nil
        }
        return walk(doc.nodes)
    }

    // 1. Real-photo dynamic artboard across 1 / 2 / 3 / 4 photos:
    //    - Landscape hero vs portrait hero produces measurably different layout geometry
    //    - Zero fabricated copy ("我们四个", "鸳鸯锅", "橄榄树", "待填写", "待读取")
    //    - Strict 1200x1600 Display P3 render succeeds cleanly
    func testRealPhotoArtboard1To4PhotosAdaptsGeometryAndHasZeroFakeCopy() throws {
        let forbiddenFakeCopy = ["我们四个", "鸳鸯锅", "橄榄树", "待填写", "待读取", "小狗通缉", "安福路"]

        let landscapeCG = try makeSyntheticCGImage(width: 2048, height: 1365, r: 0.78, g: 0.56, b: 0.42)
        let portraitCG = try makeSyntheticCGImage(width: 1365, height: 2048, r: 0.36, g: 0.48, b: 0.62)
        let imgMap: [String: CGImage] = [
            "asset://real/land_1": landscapeCG,
            "asset://real/port_2": portraitCG,
            "asset://real/land_3": landscapeCG,
            "asset://real/port_4": portraitCG,
        ]

        let allFrames = [
            makeRealFrame(token: "asset://real/land_1", aspectRatio: 1.60, palette: ["#C78F6B", "#3A2C23"]),
            makeRealFrame(token: "asset://real/port_2", aspectRatio: 0.67, palette: ["#5C7A9E", "#243040"]),
            makeRealFrame(token: "asset://real/land_3", aspectRatio: 1.50, palette: ["#A98A68", "#4A3A2B"]),
            makeRealFrame(token: "asset://real/port_4", aspectRatio: 0.72, palette: ["#889977", "#2B3328"]),
        ]

        for count in 1...4 {
            let subset = Array(allFrames.prefix(count))
            let snap = FolioSnapshot(
                tripId: "real_count_\(count)",
                title: "这组照片",
                publishMode: .artboardPoster,
                frames: subset,
                palette: ["#C78F6B", "#5C7A9E", "#A98A68"],
                userLockedCoverToken: subset[0].assetToken,
                frameLocalMetadata: [:]
            )

            for kind in RealPhotoArtboardLayoutKind.allCases {
                let output = try XCTUnwrap(
                    RealPhotoArtboardEngine.buildArtboard(
                        from: snap,
                        layoutOverride: kind,
                        imageProvider: { imgMap[$0] }
                    )
                )
                XCTAssertEqual(output.includedTokens.count, count, "All \(count) user photos must be included in \(kind)")
                XCTAssertFalse(output.usesAuthenticDate, "Unreliable/absent EXIF date must NOT be fabricated")

                let texts = allTextStrings(in: output.document)
                for bad in forbiddenFakeCopy {
                    XCTAssertFalse(
                        texts.contains { $0.contains(bad) },
                        "Real-photo artboard MUST NEVER contain fake demo copy '\(bad)' (got \(texts))"
                    )
                }

                let (cgOpt, report) = RealPhotoArtboardEngine.render(
                    output: output,
                    scale: 1.0,
                    strict: true,
                    imageProvider: { imgMap[$0] }
                )
                let cg = try XCTUnwrap(cgOpt, "Strict render must succeed for \(count) photos in \(kind)")
                XCTAssertEqual(cg.width, 1200)
                XCTAssertEqual(cg.height, 1600)
                XCTAssertEqual(cg.colorSpace?.name, CGColorSpace.displayP3)
                XCTAssertTrue(report.unresolvedViolations.isEmpty, "Violations for \(count)/\(kind): \(report.unresolvedViolations)")
            }
        }

        // Verify Landscape Hero vs Portrait Hero genuinely changes layout structure on the same 4 photos!
        let snapLandHero = FolioSnapshot(
            tripId: "geo_diff",
            title: "这组照片",
            publishMode: .artboardPoster,
            frames: allFrames,
            palette: ["#C78F6B", "#5C7A9E"],
            userLockedCoverToken: "asset://real/land_1"
        )
        let snapPortHero = FolioSnapshot(
            tripId: "geo_diff",
            title: "这组照片",
            publishMode: .artboardPoster,
            frames: allFrames,
            palette: ["#C78F6B", "#5C7A9E"],
            userLockedCoverToken: "asset://real/port_2"
        )
        let outLand = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snapLandHero, layoutOverride: .thisMoment, imageProvider: { imgMap[$0] }))
        let outPort = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snapPortHero, layoutOverride: .thisMoment, imageProvider: { imgMap[$0] }))

        let landHeroNode = try XCTUnwrap(photoNode(id: "photo::asset://real/land_1", in: outLand.document))
        let portHeroNode = try XCTUnwrap(photoNode(id: "photo::asset://real/port_2", in: outPort.document))
        XCTAssertGreaterThan(landHeroNode.w, landHeroNode.h, "Landscape hero in 「这一刻」 must span wide horizontally")
        XCTAssertGreaterThan(portHeroNode.h, portHeroNode.w, "Portrait hero in 「这一刻」 must stand tall vertically with sidebar")
        XCTAssertGreaterThan(abs(landHeroNode.w - portHeroNode.w), 300, "Switching hero aspect must substantially reshape layout")
    }

    // 2. Pin Hero preserves hero identity & hand-grade across all 3 narrative layouts;
    //    Photo-bound note stays attached to its exact photo across hero swaps & layout changes;
    //    Clearing note removes the text node completely with zero blank placeholder!
    @MainActor
    func testPinnedHeroPreservedAndPhotoBoundNotesFollowPhotoAndClearCleanly() throws {
        let dir = makeTempDir("PinAndNoteFollow")
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )
        store.setPublishMode(.artboardPoster)

        let eligible = store.snapshot.eligibleFrames
        XCTAssertGreaterThanOrEqual(eligible.count, 4)
        let tokenA = eligible[0].assetToken
        let tokenB = eligible[2].assetToken

        // Write a photo-bound note on photo A, and apply a manual grade on photo B
        store.setArtboardNote("下次别等三年", forAssetToken: tokenA)
        store.updateManualGrade(for: tokenB, grade: ManualGrade.kyotoGold)
        // Pin photo B as Hero!
        store.pinArtboardHero(assetToken: tokenB)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, tokenB)

        // Across ALL 3 layouts (这一刻 / 从头看 / 画刊页), photo B stays Hero with its manual grade,
        // and "下次别等三年" stays bound strictly to photo A ("note::\(tokenA)")!
        for kind in RealPhotoArtboardLayoutKind.allCases {
            store.setArtboardLayoutKind(kind)
            let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot))
            XCTAssertEqual(out.heroToken, tokenB, "Pinned hero must stay hero in \(kind)")
            XCTAssertEqual(out.textNodeBindingMap["note::\(tokenA)"], .photoNote(assetToken: tokenA))

            let noteNode = try XCTUnwrap(textNode(id: "note::\(tokenA)", in: out.document), "Photo-bound note must exist in \(kind)")
            XCTAssertEqual(noteNode.text, "下次别等三年")

            let heroPhoto = try XCTUnwrap(photoNode(id: "photo::\(tokenB)", in: out.document))
            XCTAssertNotNil(heroPhoto.grade, "Pinned hero manual grade must be preserved in \(kind)")
        }

        // Clearing the note removes the text node completely (no empty placeholder left behind)
        let revBeforeClear = store.snapshot.projectRevision
        store.setArtboardNote("   ", forAssetToken: tokenA)
        XCTAssertGreaterThan(store.snapshot.projectRevision, revBeforeClear)
        let outAfterClear = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot))
        XCTAssertNil(textNode(id: "note::\(tokenA)", in: outAfterClear.document), "Cleared note must remove text node completely")
        XCTAssertNil(outAfterClear.textNodeBindingMap["note::\(tokenA)"])

        // Undo restores the cleared note!
        XCTAssertTrue(store.undoLastAction())
        let outAfterUndo = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot))
        XCTAssertEqual(textNode(id: "note::\(tokenA)", in: outAfterUndo.document)?.text, "下次别等三年")
    }

    // 3. Unified 4-Tab model: new real-photo imports default to 「画报」(.artboardPoster);
    //    manual switch to any of the 4 tabs + "换个感觉" NEVER forces a tab jump;
    //    >4 photos enables carousel cover linkage and exports strictly verified Display P3 files!
    @MainActor
    func testUnifiedFourTabsDefaultArtboardNoForcedTabJumpAndCarouselCoverLinkage() async throws {
        let dir = makeTempDir("UnifiedFourTabs")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets"))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Import 5 distinct real synthetic JPEGs
        let colors: [(CGFloat, CGFloat, CGFloat, Int, Int)] = [
            (0.85, 0.45, 0.30, 1200, 800),
            (0.30, 0.65, 0.78, 800, 1200),
            (0.65, 0.75, 0.35, 1100, 820),
            (0.45, 0.35, 0.72, 900, 1200),
            (0.80, 0.70, 0.40, 1200, 900),
        ]
        var batch: [(data: Data, fileExtension: String)] = []
        for (idx, (r, g, b, w, h)) in colors.enumerated() {
            batch.append((try makeSyntheticJPEG(width: w, height: h, r: r, g: g, b: b, pattern: idx), "jpg"))
        }

        await store.importStreamingPhotoBatch(items: batch, createNewProject: true)

        // Fresh real-photo import with >=3 eligible photos lands directly on flagship Multi-Page Deck (Wave 2 unlock);
        // <3 eligible photos lands on 「画报」(.artboardPoster).
        let expectedInitialMode: PublishMode = store.snapshot.eligibleFrames.count >= RealPhotoArtboardEngine.offlineDeckMinPhotoCount
            ? .xiaohongshuCarousel
            : .artboardPoster
        XCTAssertEqual(store.snapshot.publishMode, expectedInitialMode, "Fresh real-photo import should land on expected initial mode")
        XCTAssertEqual(PublishMode.allCases.count, 4, "Unified stage must expose exactly 4 tabs")

        // Verify >4 photos enables carousel cover reuse by default and picks <=4 for poster
        let draft = store.snapshot.resolvedArtboardDraft()
        if store.snapshot.eligibleFrames.count > 4 {
            XCTAssertTrue(draft.useAsCarouselCover)
        }
        let artboardOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot, assetStore: assetStore))
        XCTAssertLessThanOrEqual(artboardOut.includedTokens.count, 4)

        // Strict export succeeds with 1200x1600 Display P3 JPEG
        let strictExport = try XCTUnwrap(RealPhotoArtboardEngine.exportStrict1200x1600JPEG(from: store.snapshot, assetStore: assetStore))
        XCTAssertTrue(FileManager.default.fileExists(atPath: strictExport.fileURL.path))
        XCTAssertGreaterThan(strictExport.data.count, 10_000)
        XCTAssertTrue(strictExport.report.unresolvedViolations.isEmpty)

        // Manually switch across ALL 4 tabs and cycle feels -> NEVER mutates publishMode!
        for mode in PublishMode.allCases {
            store.setPublishMode(mode)
            XCTAssertEqual(store.snapshot.publishMode, mode)
            _ = store.cycleAdaptiveArchetype()
            XCTAssertEqual(store.snapshot.publishMode, mode, "cycleAdaptiveArchetype must never jump away from \(mode)")
            if mode == .artboardPoster {
                _ = store.cycleArtboardLayoutKind()
                XCTAssertEqual(store.snapshot.publishMode, .artboardPoster, "cycleArtboardLayoutKind must stay in .artboardPoster")
            }
        }
    }

    // 4. Scene-adaptive offline routing via CollectionSceneBrief + Vision pet/face boxes + real EXIF chapters
    func testSceneBriefAdaptiveRoutingAcrossDiningPetOutingAndPortrait() throws {
        let petFrames = [
            makeRealFrame(token: "asset://scene/pet1", aspectRatio: 0.75, palette: ["#D9B78E", "#4A3A2C"]),
            makeRealFrame(token: "asset://scene/pet2", aspectRatio: 1.33, palette: ["#E4C8A2", "#594534"]),
        ]
        let petMeta: [String: FrameLocalMetadata] = [
            "asset://scene/pet1": FrameLocalMetadata(
                classifiedTags: [ClassifiedSceneTag(identifier: "golden_retriever", confidence: 0.93)],
                detectedFaceBoxes: [ArtboardFaceBox(box: [0.32, 0.24, 0.28, 0.28], kind: .pet)]
            ),
        ]
        let petRoute = RealPhotoArtboardEngine.detectScene(frames: petFrames, localMetadata: petMeta)
        XCTAssertEqual(petRoute.kind, .pet)
        XCTAssertEqual(petRoute.recommendedLayout, .magazinePage)

        var foodA = makeRealFrame(token: "asset://scene/food1", aspectRatio: 0.75, palette: ["#C95A3C", "#2A1F1A"])
        foodA.sceneCategory = .indoor
        foodA.ambientKeywords = ["菜单", "手冲咖啡"]
        let diningMeta: [String: FrameLocalMetadata] = [
            "asset://scene/food1": FrameLocalMetadata(
                classifiedTags: [ClassifiedSceneTag(identifier: "cuisine", confidence: 0.90)]
            ),
        ]
        let diningRoute = RealPhotoArtboardEngine.detectScene(frames: [foodA], localMetadata: diningMeta)
        XCTAssertEqual(diningRoute.recommendedLayout, .coverBleed)

        // Snapshot with nil artboardDraft automatically resolves to scene-recommended layout
        let autoDiningSnap = FolioSnapshot(
            tripId: "auto_dining_route",
            publishMode: .artboardPoster,
            frames: [foodA],
            frameLocalMetadata: diningMeta
        )
        XCTAssertEqual(autoDiningSnap.resolvedArtboardDraft().layoutKind, diningRoute.recommendedLayout)

        let outFrames = [
            makeRealFrame(token: "asset://scene/out1", aspectRatio: 0.75, palette: ["#6E879C", "#22303D"]),
            makeRealFrame(token: "asset://scene/out2", aspectRatio: 1.45, palette: ["#889C7A", "#2C3828"]),
            makeRealFrame(token: "asset://scene/out3", aspectRatio: 0.80, palette: ["#D49B63", "#36281E"]),
        ]
        let outingMeta: [String: FrameLocalMetadata] = [
            "asset://scene/out1": FrameLocalMetadata(
                classifiedTags: [ClassifiedSceneTag(identifier: "museum", confidence: 0.88)]
            ),
            "asset://scene/out2": FrameLocalMetadata(
                classifiedTags: [ClassifiedSceneTag(identifier: "courtyard", confidence: 0.84)]
            ),
        ]
        let outingRoute = RealPhotoArtboardEngine.detectScene(frames: outFrames, localMetadata: outingMeta)
        XCTAssertEqual(outingRoute.kind, .outing)
        XCTAssertEqual(outingRoute.recommendedLayout, .magazinePage)

        // >= 3 distinct EXIF time chapters (>2h apart) promotes outing to chronological storyboard (.fromStart)
        let baseTs: TimeInterval = 1_735_000_000
        var threeChapterMeta = outingMeta
        threeChapterMeta["asset://scene/out1"]?.capturedTimestamp = baseTs
        threeChapterMeta["asset://scene/out1"]?.hasReliableCaptureTime = true
        threeChapterMeta["asset://scene/out2"]?.capturedTimestamp = baseTs + 3 * 3600
        threeChapterMeta["asset://scene/out2"]?.hasReliableCaptureTime = true
        threeChapterMeta["asset://scene/out3"] = FrameLocalMetadata(
            capturedTimestamp: baseTs + 7 * 3600,
            hasReliableCaptureTime: true,
            classifiedTags: [ClassifiedSceneTag(identifier: "street", confidence: 0.86)]
        )
        let multiStopRoute = RealPhotoArtboardEngine.detectScene(frames: outFrames, localMetadata: threeChapterMeta)
        XCTAssertEqual(multiStopRoute.kind, .outing)
        XCTAssertEqual(multiStopRoute.recommendedLayout, .fromStart)
    }

    // 5. Unified ArtboardDirectorProvider seam: OfflineSceneBriefArtboardDirector & OnDeviceFoundationModelArtboardDirector
    //    emit 0-wire-byte AG-UI `foliozero.artboard.v1` streams, commit atomically, and preserve pinned hero!
    @MainActor
    func testUnifiedArtboardDirectorSeamOnDeviceAndOfflineWithPinnedHeroProtection() async throws {
        let dir = makeTempDir("ArtboardDirectorSeam")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets"))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let j1 = try makeSyntheticJPEG(width: 1200, height: 900, r: 0.82, g: 0.48, b: 0.32)
        let j2 = try makeSyntheticJPEG(width: 960, height: 1280, r: 0.34, g: 0.58, b: 0.72)
        await store.importStreamingPhotoBatch(items: [(j1, "jpg"), (j2, "jpg")], createNewProject: true)

        let frames = store.snapshot.eligibleFrames
        XCTAssertEqual(frames.count, 2)
        let pinnedHero = frames[1].assetToken
        store.pinArtboardHero(assetToken: pinnedHero)
        store.updateManualGrade(for: pinnedHero, grade: .kyotoGold)

        let onDeviceDirector = OnDeviceFoundationModelArtboardDirector(
            assetStore: assetStore,
            fallbackToOfflineWhenUnavailable: false
        ) { brief, _, _, lockedHero in
            XCTAssertEqual(brief.frameCount, 2)
            XCTAssertEqual(lockedHero, pinnedHero)
            return OnDeviceArtboardCreativePlan(
                layoutKind: .magazinePage,
                toneVariantIndex: 0,
                headline: "今晚聚餐",
                footNote: "开心收据",
                reasoningSummary: "端侧小模型推理：0 字节离机，选用热敏小票单",
                assistantSummary: "已在本机排好小票单画报"
            )
        }

        let res = try await store.runArtboardDirector(onDeviceDirector, prompt: "排成小票单")
        XCTAssertTrue(res.committed, "Director batch must commit cleanly: \(res.errors)")
        XCTAssertNotNil(store.snapshot.curatedArtboardDocument)

        let hydrated = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot, assetStore: assetStore))
        XCTAssertTrue(hydrated.isDirectorCurated)
        XCTAssertEqual(hydrated.heroToken, pinnedHero)

        let (cgOpt, solverReport) = RealPhotoArtboardEngine.render(output: hydrated, scale: 1.0, strict: true, assetStore: assetStore)
        let cg = try XCTUnwrap(cgOpt)
        XCTAssertEqual(cg.width, 1200)
        XCTAssertEqual(cg.height, 1600)
        XCTAssertTrue(solverReport.unresolvedViolations.isEmpty)
    }

    // 6. Streamed `foliozero.artboard.v1` RFC 6902 `patchArtboard`, EXIF `bind` hydration,
    //    and atomic rollback on `UNKNOWN_ARTBOARD_NODE_TYPE`, `UNKNOWN_ARTBOARD_BIND_KEY`, & locked hero hijack
    @MainActor
    func testStreamedArtboardPatchInPlaceExifBindAndChaosLockedHeroRollback() async throws {
        let dir = makeTempDir("ArtboardStreamGate")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets"))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let j1 = try makeSyntheticJPEG(width: 1200, height: 1600, r: 0.74, g: 0.56, b: 0.44)
        let j2 = try makeSyntheticJPEG(width: 1200, height: 1600, r: 0.42, g: 0.52, b: 0.68)
        await store.importStreamingPhotoBatch(items: [(j1, "jpg"), (j2, "jpg")], createNewProject: true)

        let heroToken = store.snapshot.eligibleFrames[0].assetToken
        let otherToken = store.snapshot.eligibleFrames[1].assetToken
        store.pinArtboardHero(assetToken: heroToken)
        _ = store.setNarrativeAnchor("冬日散步记")

        let offlineDirector = OfflineSceneBriefArtboardDirector(assetStore: assetStore)
        let initialRes = try await store.runArtboardDirector(offlineDirector, prompt: "打卡券")
        XCTAssertTrue(initialRes.committed)

        let patchEvents: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: 1000, threadId: store.snapshot.threadId, runId: "run_patch_ok"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: 1020,
                threadId: store.snapshot.threadId,
                runId: "run_patch_ok",
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "patchArtboard": .object([
                        "surfaceId": .string(store.snapshot.surfaceId),
                        "patches": .array([
                            .object([
                                "op": .string("replace"),
                                "path": .string("/direction/voice"),
                                "value": .string("温柔票根"),
                            ]),
                        ]),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: 1040, threadId: store.snapshot.threadId, runId: "run_patch_ok"),
        ]
        let patchRes = store.applyEventBatchAtomically(patchEvents, recordUndo: true, persistAfter: false)
        XCTAssertTrue(patchRes.committed)
        XCTAssertEqual(store.snapshot.curatedArtboardDocument?.direction.voice, "温柔票根")

        let snapshotBeforeHijack = store.snapshot
        let heroPhotoIdx = try XCTUnwrap(
            store.snapshot.curatedArtboardDocument?.nodes.firstIndex(where: {
                if case .photo(let p) = $0 { return p.role == .hero }
                return false
            })
        )
        let hijackEvents: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: 2000, threadId: store.snapshot.threadId, runId: "run_hijack"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: 2020,
                threadId: store.snapshot.threadId,
                runId: "run_hijack",
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "patchArtboard": .object([
                        "surfaceId": .string(store.snapshot.surfaceId),
                        "patches": .array([
                            .object([
                                "op": .string("replace"),
                                "path": .string("/nodes/\(heroPhotoIdx)/asset"),
                                "value": .string(otherToken),
                            ]),
                        ]),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: 2040, threadId: store.snapshot.threadId, runId: "run_hijack"),
        ]
        let hijackRes = store.applyEventBatchAtomically(hijackEvents, recordUndo: false, persistAfter: false)
        XCTAssertFalse(hijackRes.committed)
        XCTAssertTrue(hijackRes.errors.contains { $0.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") })
        XCTAssertEqual(store.snapshot, snapshotBeforeHijack)
    }

    // 7. Unrestricted Free-Form LLM `ArtboardDocument` (zero preset 6-scene enum!):
    //    - Directly authors a bespoke `vertical-rl` Alpine Ski Elevation Poster with contour SVG path & stampNotch mask
    //    - Renders 1200x1600 Display P3 with 0 R1–R4 violations
    //    - Cooperative edits (`setArtboardCustomTitle`, `setArtboardNote`, `cycleArtboardToneVariant`, `replaceArtboardPhoto`, `pinArtboardHero`)
    //      mutate/hydrate the free-form AI document IN-PLACE (`isDirectorCurated == true`) rather than wiping it back to an offline preset!
    @MainActor
    func testFreeformNonPresetArtboardSurvivesCooperativeEditsAndSolvesR1ToR4() async throws {
        let dir = makeTempDir("FreeformLLMArtboard")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets"))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let j1 = try makeSyntheticJPEG(width: 1080, height: 1440, r: 0.78, g: 0.84, b: 0.90, pattern: 0)
        let j2 = try makeSyntheticJPEG(width: 1440, height: 1080, r: 0.24, g: 0.36, b: 0.48, pattern: 1)
        let j3 = try makeSyntheticJPEG(width: 1200, height: 1200, r: 0.56, g: 0.64, b: 0.72, pattern: 2)
        await store.importStreamingPhotoBatch(items: [(j1, "jpg"), (j2, "jpg"), (j3, "jpg")], createNewProject: true)

        let frames = store.snapshot.eligibleFrames
        XCTAssertEqual(frames.count, 3)
        let tok0 = frames[0].assetToken
        let tok1 = frames[1].assetToken
        let tok2 = frames[2].assetToken
        store.pinArtboardHero(assetToken: tok0)

        let freeformDirector = OnDeviceFoundationModelArtboardDirector(
            assetStore: assetStore,
            fallbackToOfflineWhenUnavailable: false
        ) { _, eligibleFrames, _, lockedHero in
            XCTAssertEqual(eligibleFrames.count, 3)
            XCTAssertEqual(lockedHero, tok0)

            let bespokeDoc = ArtboardDocument(
                id: "freeform_alpine_ski_elevation_v1",
                direction: ArtboardDirection(
                    title: "北大壶雪线档案",
                    concept: "滑雪海拔等高线竖排海报",
                    voice: "alpine_contour_vertical",
                    why: "根据雪场冷蓝高调画面自由构图，右上竖排宋体标题配等高线虚线与邮票齿孔主图。",
                    axes: ArtboardDirectionAxes(
                        layout: "alpine_elevation_asymmetric_vertical",
                        palette: "glacier_slate_ice",
                        type: "SongtiSC vertical-rl + Menlo",
                        material: "newsprint",
                        density: .balanced,
                        voice: "滑雪海拔等高线竖排海报"
                    )
                ),
                canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper", safeInset: 48),
                designSystem: ArtboardDesignSystem(
                    palette: [
                        "paper": "#EEF3F7",
                        "card": "#F9FCFE",
                        "ink": "#14202B",
                        "muted": "#516273",
                        "rule": "#C4D1DC",
                        "accent": "#2E6F9E",
                    ],
                    fonts: [
                        "headline": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 54, letterSpacing: 4.0, lineHeight: 1.25, fill: "ink"),
                        "body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 24, lineHeight: 1.35, fill: "muted"),
                        "mono": ArtboardFontStyle(family: .Menlo, weight: .regular, size: 20, letterSpacing: 1.5, fill: "accent"),
                    ],
                    textures: [
                        ArtboardCanvasTexture(kind: .newsprint, intensity: 0.18, seed: 17, layer: .under),
                    ]
                ),
                nodes: [
                    .path(ArtboardPathNode(
                        id: "ski_contour_curve",
                        opacity: 0.7,
                        role: .decor,
                        d: "M 64 210 Q 420 130 760 240 T 1136 180",
                        fill: "none",
                        stroke: "rule",
                        strokeWidth: 2,
                        dash: [10, 6]
                    )),
                    .photo(ArtboardPhotoNode(
                        id: "ski_hero",
                        role: .hero,
                        x: 84,
                        y: 112,
                        w: 840,
                        h: 900,
                        asset: tok0,
                        mask: ArtboardPhotoMask(shape: .stampNotch, notch: 9, step: 26, border: 16, frameFill: "#F9FCFE"),
                        cropIntent: .salientCenter
                    )),
                    .text(ArtboardTextNode(
                        id: "ski_vertical_title",
                        role: .headline,
                        x: 968,
                        y: 120,
                        w: 140,
                        h: 740,
                        text: "北大壶雪线档案",
                        style: "headline",
                        writingMode: .verticalRL,
                        bind: ArtboardTextBind(key: .userTitle)
                    )),
                    .photo(ArtboardPhotoNode(
                        id: "ski_support",
                        role: .support,
                        x: 84,
                        y: 1056,
                        w: 480,
                        h: 380,
                        asset: tok1,
                        mask: ArtboardPhotoMask(shape: .roundedRect, radius: 10),
                        cropIntent: .salientCenter
                    )),
                    .text(ArtboardTextNode(
                        id: "ski_elev_caption",
                        role: .caption,
                        x: 604,
                        y: 1120,
                        w: 496,
                        h: 120,
                        text: "粉雪与冷杉林道",
                        style: "body",
                        maxLines: 2,
                        bind: ArtboardTextBind(key: .userPlace)
                    )),
                ]
            )
            return OnDeviceFreeformArtboardOutput(
                document: bespokeDoc,
                reasoningSummary: "自由现画：不套预设模板，构建竖排等高线滑雪档案。",
                assistantSummary: "已为你自由现画滑雪海拔海报。"
            )
        }

        let dirRes = try await store.runArtboardDirector(freeformDirector, prompt: "滑雪海拔竖排海报")
        XCTAssertTrue(dirRes.committed, "Free-form artboard must commit cleanly: \(dirRes.errors)")
        XCTAssertEqual(store.snapshot.curatedArtboardDocument?.direction.axes.layout, "alpine_elevation_asymmetric_vertical")
        XCTAssertNil(RealPhotoArtboardLayoutKind.fromProtocolIdentifier("alpine_elevation_asymmetric_vertical"), "Layout must NOT be one of the 6 presets")

        // Cooperative edits MUST preserve `curatedArtboardDocument` (`isDirectorCurated == true`)!
        store.setArtboardCustomTitle("零下十八度首滑")
        store.setArtboardCustomFootNote("山顶风雪实录")
        store.setArtboardNote("缆车刚冲出云海", forAssetToken: tok1)
        store.cycleArtboardToneVariant() // Shifts palette in-place without wiping free-form nodes
        store.replaceArtboardPhoto(oldToken: tok1, with: tok2, keepNote: true)
        store.pinArtboardHero(assetToken: tok2)

        XCTAssertNotNil(store.snapshot.curatedArtboardDocument, "Cooperative edits must never wipe free-form LLM artboard")

        let hydrated = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot, assetStore: assetStore))
        XCTAssertTrue(hydrated.isDirectorCurated)
        XCTAssertEqual(hydrated.heroToken, tok2, "Pinning tok2 must swap it into the free-form hero slot")
        XCTAssertTrue(hydrated.includedTokens.contains(tok0))
        XCTAssertTrue(hydrated.includedTokens.contains(tok2))

        let texts = allTextStrings(in: hydrated.document)
        XCTAssertTrue(texts.contains("零下十八度首滑"), "Custom title must hydrate user_title bind on free-form vertical-rl node")
        XCTAssertTrue(texts.contains("山顶风雪实录"), "Custom footnote must hydrate user_footnote bind on free-form node")
        XCTAssertTrue(texts.contains("缆车刚冲出云海"), "Photo-bound note must follow swapped photo onto free-form artboard")

        let (cgOpt, report) = RealPhotoArtboardEngine.render(output: hydrated, scale: 1.0, strict: true, assetStore: assetStore)
        let cg = try XCTUnwrap(cgOpt)
        XCTAssertEqual(cg.width, 1200)
        XCTAssertEqual(cg.height, 1600)
        XCTAssertEqual(cg.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "R1-R4 solver must keep bespoke free-form layout violation-free: \(report.unresolvedViolations)")

        // Explicit switch to an offline starter layout exits curated mode intentionally
        store.setArtboardLayoutKind(.thisMoment)
        XCTAssertNil(store.snapshot.curatedArtboardDocument)
    }

    // MARK: - 10. Spatial Signals + 3-Layer Person-Matte Depth Sandwich + Bespoke Post Copy + Multi-Page Free-Form ArtboardDeck

    @MainActor
    func testSpatialNegativeSpacePersonMatteSandwichAndMultiPageArtboardDeckPipeline() async throws {
        let dir = makeTempDir("SpatialDeck")
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets"))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // 1. Verify 8-zone negative-space detector finds calm top quadrants and avoids protected face boxes
        let width = 480
        let height = 640
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Calm upper sky, busy lower checkerboard clutter (note: CGContext Y=0 is bottom in CoreGraphics!)
        ctx.setFillColor(red: 0.88, green: 0.91, blue: 0.95, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1.0)
        for py in stride(from: 0, to: height / 2, by: 8) {
            for px in stride(from: 0, to: width, by: 8) where ((px + py) / 8) % 2 == 0 {
                ctx.fill(CGRect(x: px, y: py, width: 6, height: 6))
            }
        }
        let calmTopCG = try XCTUnwrap(ctx.makeImage())
        let detectedZones = OnDevicePhotoAnalyzer.computeNegativeSpaceZones(
            cgImage: calmTopCG,
            saliencyBox: SaliencyBox(x: 0.25, y: 0.45, width: 0.50, height: 0.50),
            protectedBoxes: [ArtboardFaceBox(box: [0.68, 0.04, 0.24, 0.24], kind: .human)]
        )
        XCTAssertTrue(detectedZones.contains(.topLeft) || detectedZones.contains(.topCenter), "Calm top sky must be surfaced as negative space")
        XCTAssertFalse(detectedZones.contains(.topRight), "Top-right quadrant overlapping a protected face box must never be marked negative space")

        // 2. Import 3 real synthetic JPEGs through streaming analyzer and enrich portrait hero spatial metadata
        let j1 = try makeSyntheticJPEG(width: 1080, height: 1440, r: 0.26, g: 0.36, b: 0.48, pattern: 0)
        let j2 = try makeSyntheticJPEG(width: 1440, height: 1080, r: 0.72, g: 0.56, b: 0.42, pattern: 1)
        let j3 = try makeSyntheticJPEG(width: 1080, height: 1440, r: 0.20, g: 0.28, b: 0.24, pattern: 2)
        await store.importStreamingPhotoBatch(items: [(j1, "jpg"), (j2, "jpg"), (j3, "jpg")], createNewProject: true)

        XCTAssertEqual(store.snapshot.eligibleFrames.count, 3)
        let tok0 = store.snapshot.eligibleFrames[0].assetToken
        let tok1 = store.snapshot.eligibleFrames[1].assetToken
        let tok2 = store.snapshot.eligibleFrames[2].assetToken

        // Mark tok0 as a portrait hero supporting person matte, and tok1 as a non-portrait landscape frame
        store.snapshot.frames[0].containsPortrait = true
        store.snapshot.frames[0].supportsPersonMatte = true
        store.snapshot.frames[0].negativeSpaceZones = [.topLeft, .topCenter]
        store.snapshot.frames[0].groupScale = .solo
        store.snapshot.frames[1].containsPortrait = false
        store.snapshot.frames[1].supportsPersonMatte = false
        store.snapshot.frames[1].containsPet = true
        store.snapshot.frames[1].groupScale = SubjectGroupScale.none
        store.setPublishMode(.xiaohongshuCarousel)
        store.pinArtboardHero(assetToken: tok0)
        _ = store.setNarrativeAnchor("天台微风与毛孩子")

        // Verify PrivacyFirewall passes new spatial signals with 0 raw image bytes and 0 prohibited L1 keys
        let outbound = store.buildOutboundPrivacyPayload(editorialGoal: "自由现画多页刊", confirmedOverride: true)
        let (wireDataOpt, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(outbound)
        let wireData = try XCTUnwrap(wireDataOpt)
        XCTAssertTrue(report.isAllowed, "Outbound spatial signals must pass PrivacyFirewall: \(report.violations)")
        XCTAssertEqual(report.rawImageBytes, 0)
        let wireJSON = try XCTUnwrap(String(data: wireData, encoding: .utf8))
        XCTAssertTrue(wireJSON.contains("negativeSpaceZones"))
        XCTAssertTrue(wireJSON.contains("supportsPersonMatte"))
        XCTAssertTrue(wireJSON.contains("groupScale"))
        for forbiddenLocalKey in ["classifiedTags", "sceneBrief", "peopleCountBucket", "detectedFaceCount"] {
            XCTAssertFalse(wireJSON.contains(forbiddenLocalKey), "Must never leak local-only L1 key \(forbiddenLocalKey)")
        }

        // 3. Stream a multi-page `foliozero.artboard-deck/1.0` whose Page 1 uses the 3-layer `matte: .person` Depth Sandwich
        let deckDirector = OnDeviceFoundationModelArtboardDeckDirector(
            assetStore: assetStore,
            fallbackToOfflineWhenUnavailable: false
        ) { _, _, _, _ in
            let ds = ArtboardDesignSystem(
                palette: ["paper": "#F5F0E6", "ink": "#201D1A", "muted": "#6D655B", "accent": "#B84A39"],
                fonts: [
                    "mast": ArtboardFontStyle(family: .Didot, weight: .bold, size: 84, letterSpacing: 6, fill: "#FFFDF8"),
                    "headline": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 48, fill: "ink"),
                    "body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 24, fill: "muted"),
                ]
            )
            let page1 = ArtboardDocument(
                id: "zine_p1_cover",
                direction: ArtboardDirection(
                    title: "天台微风",
                    concept: "3层人物前景景深穿插封面",
                    voice: "独立杂志",
                    why: "利用 top_center 留白放置刊头并用 matte:person 前景压字",
                    axes: ArtboardDirectionAxes(layout: "cover_depth_sandwich", palette: "warm_zine", type: "Didot+SongtiSC", material: "washi", density: .airy, voice: "cover")
                ),
                canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper", safeInset: 48),
                designSystem: ds,
                nodes: [
                    .photo(ArtboardPhotoNode(id: "hero_base", role: .hero, x: 96, y: 120, w: 1008, h: 1080, asset: tok0, cropIntent: .keepAllFaces)),
                    .text(ArtboardTextNode(id: "cover_depth_masthead", role: .title, x: 140, y: 156, w: 920, h: 110, text: "ROOFTOP ISSUE", style: "mast", align: .center, maxLines: 1)),
                    .photo(ArtboardPhotoNode(id: "hero_matte_fg", role: .detail, x: 96, y: 120, w: 1008, h: 1080, asset: tok0, cropIntent: .keepAllFaces, matte: .person)),
                    .text(ArtboardTextNode(id: "cover_cn_title", role: .headline, x: 96, y: 1260, w: 920, h: 84, text: "天台微风与毛孩子", style: "headline", bind: ArtboardTextBind(key: .userTitle))),
                ]
            )
            let page2 = ArtboardDocument(
                id: "zine_p2_spread",
                direction: ArtboardDirection(
                    title: "天台伙伴",
                    concept: "内页双图错落对页",
                    voice: "温暖松弛",
                    why: "内页自由展示第 2 与第 3 帧而不受第 1 页封面锁限制",
                    axes: ArtboardDirectionAxes(layout: "asymmetric_diptych", palette: "warm_zine", type: "SongtiSC", material: "washi", density: .balanced, voice: "spread")
                ),
                canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper", safeInset: 48),
                designSystem: ds,
                nodes: [
                    .photo(ArtboardPhotoNode(id: "p2_hero", role: .hero, x: 96, y: 120, w: 1008, h: 640, asset: tok1, cropIntent: .salientCenter)),
                    .photo(ArtboardPhotoNode(id: "p2_sub", role: .support, x: 480, y: 810, w: 624, h: 580, asset: tok2, cropIntent: .salientCenter)),
                    .text(ArtboardTextNode(id: "p2_note", role: .caption, x: 96, y: 860, w: 340, h: 160, text: "斜阳落在露台木板上", style: "body", maxLines: 3)),
                ]
            )
            let deck = ArtboardDeck(
                id: "zine_deck_01",
                title: "天台微风与毛孩子",
                concept: "双页独立杂志自由分镜",
                pages: [page1, page2],
                post: ArtboardDeckPost(
                    title: "天台微风与毛孩子",
                    caption: "吹着傍晚五点的风，把两页小刊留给今天。",
                    hashtags: ["#零印", "天台人像"]
                )
            )
            return OnDeviceFreeformArtboardDeckOutput(
                deck: deck,
                reasoningSummary: "第 1 页启用人物前景抠像叠字，第 2 页采用错落双图对页。",
                assistantSummary: "已为你现画 2 页独立小刊与专属小红书文案。"
            )
        }

        let deckRes = try await store.runArtboardDeckDirector(deckDirector, prompt: "独立杂志双页刊")
        XCTAssertTrue(deckRes.committed, "Multi-page ArtboardDeck must commit atomically: \(deckRes.errors)")
        let committedDeck = try XCTUnwrap(store.snapshot.curatedArtboardDeck)
        XCTAssertEqual(committedDeck.pages.count, 2)
        XCTAssertEqual(
            committedDeck.post?.formattedSocialCopy,
            "天台微风与毛孩子\n吹着傍晚五点的风，把两页小刊留给今天。\n#零印 #天台人像"
        )

        // 4. Verify page-granular RFC 6902 `patchArtboardDeck` commits valid updates AND rejects Page 1 locked cover hijack
        let validPatchEvents: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: 100, threadId: store.snapshot.threadId, runId: "run_deck_patch"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: 110,
                threadId: store.snapshot.threadId,
                runId: "run_deck_patch",
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "patchArtboardDeck": .object([
                        "surfaceId": .string(store.snapshot.surfaceId),
                        "patches": .array([
                            .object([
                                "op": .string("replace"),
                                "path": .string("/title"),
                                "value": .string("天台微风 · 夜墨修订刊"),
                            ]),
                        ]),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: 120, threadId: store.snapshot.threadId, runId: "run_deck_patch"),
        ]
        let patchRes = store.applyEventBatchAtomically(validPatchEvents)
        XCTAssertTrue(patchRes.committed)
        XCTAssertEqual(store.snapshot.curatedArtboardDeck?.title, "天台微风 · 夜墨修订刊")

        var hijackedPage1 = committedDeck.pages[0]
        hijackedPage1.nodes = [
            .photo(ArtboardPhotoNode(id: "hijacked_hero", role: .hero, x: 96, y: 120, w: 1008, h: 1080, asset: tok1, cropIntent: .salientCenter)),
        ]
        let hijackedPage1JSON = try JSONValue.fromEncodable(hijackedPage1)
        let hijackEvents: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: 200, threadId: store.snapshot.threadId, runId: "run_deck_hijack"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: 210,
                threadId: store.snapshot.threadId,
                runId: "run_deck_hijack",
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "patchArtboardDeck": .object([
                        "surfaceId": .string(store.snapshot.surfaceId),
                        "patches": .array([
                            .object([
                                "op": .string("replace"),
                                "path": .string("/pages/0"),
                                "value": hijackedPage1JSON,
                            ]),
                        ]),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: 220, threadId: store.snapshot.threadId, runId: "run_deck_hijack"),
        ]
        let hijackRes = store.applyEventBatchAtomically(hijackEvents, recordUndo: false, persistAfter: false)
        XCTAssertFalse(hijackRes.committed, "Hijacking Page 1 locked cover must roll back atomically")
        XCTAssertTrue(hijackRes.errors.contains(where: { $0.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") }))

        // 5. Export all pages as verified 1200x1600 Display P3 JPEGs (including Page 1's 3-layer matte:person depth sandwich!)
        let exported = try XCTUnwrap(
            RealPhotoArtboardEngine.exportStrictCuratedDeck1200x1600JPEGs(from: store.snapshot, assetStore: assetStore)
        )
        XCTAssertEqual(exported.fileURLs.count, 2)
        for (idx, url) in exported.fileURLs.enumerated() {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            XCTAssertTrue(exported.reports[idx].unresolvedViolations.isEmpty)
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
            XCTAssertEqual(cg.width, 1200)
            XCTAssertEqual(cg.height, 1600)
        }
        try? FileManager.default.removeItem(at: exported.fileURLs[0].deletingLastPathComponent())

        // 6. Swapping Page 1 portrait hero onto a non-portrait landscape frame (`tok1`) prunes redundant `matte: .person` overlay cleanly
        store.replaceArtboardPhoto(oldToken: tok0, with: tok1, keepNote: false)
        let page1PhotosAfterSwap = store.snapshot.curatedArtboardDeck?.pages[0].nodes.compactMap { node -> ArtboardPhotoNode? in
            if case .photo(let p) = node { return p }
            return nil
        } ?? []
        XCTAssertFalse(page1PhotosAfterSwap.isEmpty)
        XCTAssertFalse(
            page1PhotosAfterSwap.contains(where: { $0.matte == .person }),
            "Swapping onto non-portrait frame must prune redundant matte:person clone"
        )
    }

    // MARK: - 11. Preview Render Fallback Prevents Infinite Loading Spinner When Strict R1 Rejects Tight Multi-Face Crop

    func testPreviewRenderFallbackRecoversWhenStrictR1RejectsEdgeFaceCrop() throws {
        let tallCG = try makeSyntheticCGImage(width: 900, height: 1600, r: 0.36, g: 0.48, b: 0.62)
        let token = "asset://preview_fallback/tall_group"
        let doc = ArtboardDocument(
            id: "tall_group_r1_fallback_test",
            direction: ArtboardDirection(
                title: "多人合照",
                concept: "竖向多人合照进底部宽槽兜底回归",
                voice: "clean",
                why: "验证预览层在严格 R1 告警时不会返回 nil 导致永久转圈",
                axes: ArtboardDirectionAxes(
                    layout: "single",
                    palette: "paper",
                    type: "PingFangSC",
                    material: "paper",
                    density: .balanced,
                    voice: "clean"
                )
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "#F4F2ED", safeInset: 48),
            designSystem: ArtboardDesignSystem(
                palette: ["paper": "#F4F2ED", "ink": "#1C1B1A"],
                fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 24, fill: "ink")],
                textures: []
            ),
            nodes: [
                .group(ArtboardGroupNode(
                    id: "tight_clip_group",
                    clip: "M 150 1350 L 1050 1350 L 1050 1460 L 150 1460 Z",
                    children: [
                        .photo(ArtboardPhotoNode(
                            id: "group_hero",
                            role: .hero,
                            x: 150,
                            y: 1350,
                            w: 900,
                            h: 200,
                            asset: token,
                            mask: ArtboardPhotoMask(shape: .rect),
                            cropIntent: .keepAllFaces
                        )),
                    ]
                )),
            ]
        )
        let assets: [String: ArtboardAssetMeta] = [
            token: ArtboardAssetMeta(
                file: token,
                pixelSize: [900, 1600],
                originalPixelSize: [900, 1600],
                faces: [
                    ArtboardFaceBox(box: [0.35, 0.04, 0.20, 0.14], kind: .human),
                    ArtboardFaceBox(box: [0.35, 0.80, 0.20, 0.14], kind: .human),
                ],
                salient: [ArtboardSalientBox(label: "group", box: [0.2, 0.05, 0.6, 0.9])],
                observed: ["people"]
            ),
        ]
        let output = RealPhotoArtboardOutput(
            document: doc,
            assets: assets,
            layoutKind: .thisMoment,
            includedTokens: [token],
            heroToken: token,
            photoNodeTokenMap: ["group_hero": token],
            textNodeBindingMap: [:],
            cacheKey: ArtboardRenderCacheKey(
                projectId: "preview_fallback",
                projectRevision: 1,
                documentId: doc.id,
                scale: 0.85,
                contentSignature: "sig"
            ),
            usesAuthenticDate: false,
            usedToneName: "paper",
            detectedScene: RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: .thisMoment,
                badgeText: "合照",
                confidence: 0.9
            ),
            bindContext: .empty,
            isDirectorCurated: false
        )

        let strictResult = RealPhotoArtboardEngine.render(
            output: output,
            scale: 0.85,
            strict: true,
            imageProvider: { _ in tallCG }
        )
        XCTAssertTrue(
            strictResult.report.unresolvedViolations.contains(where: { $0.rule == ArtboardRule.R1 }),
            "Tight multi-face photo in bottom-clamped wide slot triggers R1 violation"
        )
        XCTAssertNil(strictResult.image, "Strict mode must reject unresolved R1 for export integrity")

        let previewFallback = RealPhotoArtboardEngine.render(
            output: output,
            scale: 0.85,
            strict: false,
            imageProvider: { _ in tallCG }
        )
        XCTAssertNotNil(previewFallback.image, "Interactive preview fallback must still produce a valid image instead of spinning forever")
    }

    // MARK: - 12. Wave 1 Visual Surgery Regressions: Zero Jargon, Unified Film LUT, 3 Factual Title Candidates, 1.35x R1 & Scene Cohesion

    func testWave1ZeroMachineJargonUnifiedLUTAndThreeFactualTitleCandidates() throws {
        let jargonRegex = try NSRegularExpression(
            pattern: #"横画幅|竖画幅|方画幅|矿石棉纸|温润宣纸|明净高调|暗调微光|均衡影调|热敏原浆|暗房暖炭|奶油活页|QTY\s*\d+|NO\.|FOLIO\s*/|\b\d{2}P\b|主画面|TABLE SLIP|DAILY PAW LOG|COVER EDITION|CONTACT PROOF|SELECT"#,
            options: []
        )
        let img1 = try makeSyntheticCGImage(width: 1600, height: 1200, r: 0.82, g: 0.62, b: 0.34)
        let img2 = try makeSyntheticCGImage(width: 1200, height: 1600, r: 0.25, g: 0.44, b: 0.68)
        let img3 = try makeSyntheticCGImage(width: 1500, height: 1000, r: 0.14, g: 0.16, b: 0.20)
        let imgMap: [String: CGImage] = [
            "asset://w1/food_a": img1,
            "asset://w1/food_b": img2,
            "asset://w1/beach_c": img3,
        ]

        var f1 = makeRealFrame(token: "asset://w1/food_a", aspectRatio: 1.33, palette: ["#D19E56", "#3A281A"], aesthetics: 0.78)
        f1.semanticTags = ["food", "hotpot", "tableware"]
        f1.ambientKeywords = ["rJmnoii"] // noisy mixed-case OCR must be filtered out!
        var f2 = makeRealFrame(token: "asset://w1/food_b", aspectRatio: 0.75, palette: ["#4070AD", "#1D283A"], aesthetics: 0.76)
        f2.semanticTags = ["dish", "meal", "soup"]
        var f3 = makeRealFrame(token: "asset://w1/beach_c", aspectRatio: 1.50, palette: ["#242933", "#111318"], aesthetics: 0.82)
        f3.semanticTags = ["sea", "beach", "sky"]

        // Dominant scene cohesion must pick a dining photo over an off-topic beach photo with slightly higher raw aesthetics
        let autoHero = try XCTUnwrap(MomentsGridPlanner.selectAutoCover(from: [f1, f2, f3]))
        XCTAssertTrue(
            autoHero.assetToken == "asset://w1/food_a" || autoHero.assetToken == "asset://w1/food_b",
            "Dining-dominant set must not select off-topic beach photo as cover (got \(autoHero.assetToken))"
        )

        let snap = FolioSnapshot(
            tripId: "w1_regression",
            title: "这组照片",
            publishMode: .artboardPoster,
            frames: [f1, f2, f3],
            palette: ["#D19E56", "#4070AD"],
            frameLocalMetadata: [
                "asset://w1/food_a": FrameLocalMetadata(
                    capturedTimestamp: 1_714_035_600, // daytime afternoon
                    hasReliableCaptureTime: true,
                    classifiedTags: [ClassifiedSceneTag(identifier: "cuisine", confidence: 0.92)]
                ),
            ]
        )

        for kind in RealPhotoArtboardLayoutKind.allCases {
            let out = try XCTUnwrap(
                RealPhotoArtboardEngine.buildArtboard(from: snap, layoutOverride: kind, imageProvider: { imgMap[$0] })
            )
            // 3 distinct factual title candidates, zero noisy mixed-case OCR
            XCTAssertEqual(out.suggestedTitles.count, 3, "Must emit 3 factual title candidates for \(kind)")
            XCTAssertEqual(Set(out.suggestedTitles).count, 3, "3 title candidates must be distinct")
            XCTAssertFalse(out.suggestedTitles.contains { $0.contains("rJmnoii") }, "Mixed-case OCR gibberish must be rejected")

            // Zero machine jargon across all text nodes
            let texts = allTextStrings(in: out.document)
            for txt in texts {
                let ns = txt as NSString
                let hits = jargonRegex.matches(in: txt, options: [], range: NSRange(location: 0, length: ns.length))
                XCTAssertTrue(hits.isEmpty, "Forbidden machine jargon '\(txt)' found in \(kind)")
            }

            // All non-matte photos share ONE unified film LUT at >= 0.62 intensity with halation, vignette, and grain
            let photoNodes = out.document.nodes.compactMap { node -> ArtboardPhotoNode? in
                if case .photo(let p) = node, p.matte == nil || p.matte == ArtboardMatteMode.none { return p }
                return nil
            }
            let luts = Set(photoNodes.compactMap { $0.grade?.lut })
            XCTAssertEqual(luts.count, 1, "All photos in a group must share ONE unified film LUT in \(kind)")
            for p in photoNodes {
                XCTAssertGreaterThanOrEqual(p.grade?.lutIntensity ?? 0, 0.62, "LUT intensity must be >= 0.62 in \(kind)")
                XCTAssertNotNil(p.grade?.halation)
                XCTAssertNotNil(p.grade?.vignette)
                XCTAssertNotNil(p.grade?.grain)
            }
        }

        // Verify R1 1.35x low-res tolerance prevents an 800px WeChat photo in a 1040px hero slot from shrinking into a postage stamp
        let wechatCG = try makeSyntheticCGImage(width: 800, height: 600, r: 0.45, g: 0.55, b: 0.40)
        let lowResAsset = ArtboardAssetMeta(file: "wechat.jpg", pixelSize: [800, 600], originalPixelSize: [800, 600])
        let lowResDoc = ArtboardDocument(
            id: "w1-lowres-wechat",
            direction: ArtboardDirection(
                title: "微信低清图", concept: "验证 1.35x 不缩成邮票", voice: "clean", why: "regression",
                axes: ArtboardDirectionAxes(layout: "single", palette: "paper", type: "SongtiSC", material: "paper", density: .airy, voice: "clean")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "#F8F5EE", safeInset: 44),
            designSystem: ArtboardDesignSystem(
                palette: ["paper": "#F8F5EE", "ink": "#1E1A16"],
                fonts: ["body": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 72, fill: "ink")]
            ),
            nodes: [
                .photo(ArtboardPhotoNode(id: "wechat_hero", role: .hero, x: 80, y: 200, w: 1040, h: 780, asset: "asset://w1/wechat", cropIntent: .salientCenter)),
            ]
        )
        let lowResReport = ArtboardConstraintSolver.solve(
            document: lowResDoc,
            assets: ["asset://w1/wechat": lowResAsset],
            imageProvider: { _ in wechatCG },
            initialExportScale: 1.0
        )
        XCTAssertTrue(lowResReport.unresolvedViolations.isEmpty)
        if case .photo(let solvedWechat) = lowResReport.document.nodes.first {
            XCTAssertEqual(solvedWechat.w, 1040, accuracy: 1.0, "800px WeChat photo in 1040px slot (1.30x <= 1.35x) must NOT shrink into a postage stamp")
        }
    }

    // MARK: - 13. Wave 2A Regressions: Strict Depth-Matte Gate (>22% / Lower-Body Fallback), Zero-Hallucination Title Engine, 5 Flagship Paradigms & Smart Tight-Crop

    private func makeSyntheticAlphaMask(width: Int, height: Int, foregroundRects: [CGRect]) throws -> CGImage {
        let grayCS = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: grayCS,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            throw NSError(domain: "Wave2ATest", code: 1)
        }
        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        for r in foregroundRects {
            // Convert top-left normalized rect to CoreGraphics bottom-left origin so top-down pixel memory matches!
            let cgY = CGFloat(height) * (1.0 - r.maxY)
            ctx.fill(CGRect(
                x: CGFloat(width) * r.minX,
                y: cgY,
                width: CGFloat(width) * r.width,
                height: CGFloat(height) * r.height
            ))
        }
        return try XCTUnwrap(ctx.makeImage())
    }

    func testWave2ADepthMatteStrictUpperHeadroomAndOcclusionFallback() throws {
        let heroFrame = makeRealFrame(token: "asset://w2a/portrait", aspectRatio: 0.75, palette: ["#3A5E8C", "#EAE4DA"])
        let asset = ArtboardAssetMeta(
            file: heroFrame.assetToken,
            pixelSize: [1200, 1600],
            originalPixelSize: [1200, 1600],
            faces: [],
            salient: [ArtboardSalientBox(label: "person", box: [0.25, 0.25, 0.50, 0.70])]
        )
        let heroRect = CGRect(x: 0, y: 0, width: 1200, height: 1600)

        // 1. Heavy occlusion (>22%, e.g. legs/torso covering half the title) MUST reject and trigger foreground fallback!
        let heavyMask = try makeSyntheticAlphaMask(
            width: 240,
            height: 320,
            foregroundRects: [CGRect(x: 0.20, y: 0.05, width: 0.60, height: 0.90)]
        )
        let heavyDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 60,
            titleWidth: 1080,
            titleText: "四月 · 午后",
            fontSize: 132,
            titleHeight: 152,
            align: .center,
            heroFrame: heroFrame,
            asset: asset,
            matteMask: heavyMask
        )
        XCTAssertFalse(heavyDecision.shouldPlaceBehindForeground, "Foreground occlusion >20% must fall back to foreground safe placement")
        XCTAssertEqual(heavyDecision.rejectionReason, "occlusion_over_20pct")

        // 2. Lower-body region (y > 0.42 * photoHeight, e.g. D03 pants zone!) MUST strictly reject!
        let lowerBodyMask = try makeSyntheticAlphaMask(
            width: 240,
            height: 320,
            foregroundRects: [CGRect(x: 0.42, y: 0.70, width: 0.14, height: 0.28)]
        )
        let lowerDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 60,
            titleWidth: 1080,
            titleText: "四月 · 午后",
            fontSize: 132,
            titleHeight: 152,
            align: .center,
            heroFrame: heroFrame,
            asset: asset,
            matteMask: lowerBodyMask,
            forcedCandidateY: 1220
        )
        XCTAssertFalse(lowerDecision.shouldPlaceBehindForeground, "Title in lower body (y > 0.42*H) must never be placed behind foreground matte")
        XCTAssertEqual(lowerDecision.rejectionReason, "below_upper_0.42_headroom_band")

        // 3. Font size < 100pt MUST reject!
        let crownMask = try makeSyntheticAlphaMask(
            width: 240,
            height: 320,
            foregroundRects: [CGRect(x: 0.44, y: 0.14, width: 0.12, height: 0.70)]
        )
        let smallFontDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 60,
            titleWidth: 1080,
            titleText: "四月 · 午后",
            fontSize: 82,
            titleHeight: 96,
            align: .center,
            heroFrame: heroFrame,
            asset: asset,
            matteMask: crownMask
        )
        XCTAssertFalse(smallFontDecision.shouldPlaceBehindForeground, "Titles smaller than 100pt must not trigger behind-matte occlusion")
        XCTAssertEqual(smallFontDecision.rejectionReason, "font_size_below_100pt")

        // 4. Clean upper-headroom 2.5D overlap (y <= 0.42*H, fontSize >= 100pt, occlusion 4%–22%) MUST approve!
        let cleanDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 60,
            titleWidth: 1080,
            titleText: "四月 · 午后",
            fontSize: 132,
            titleHeight: 152,
            align: .center,
            heroFrame: heroFrame,
            asset: asset,
            matteMask: crownMask
        )
        XCTAssertTrue(cleanDecision.shouldPlaceBehindForeground, "Upper-headroom 4%–22% occlusion with >=100pt title must approve 2.5D depth matte")
        XCTAssertGreaterThanOrEqual(cleanDecision.occlusionRatio, 0.04)
        XCTAssertLessThanOrEqual(cleanDecision.occlusionRatio, 0.22)
        if let ty = cleanDecision.titleY {
            XCTAssertLessThanOrEqual(ty + 152 * 0.5, heroRect.height * 0.42 + 0.5)
        }
    }

    func testWave2AFactualTitleEnginePriorityAndBannedPoeticWords() throws {
        let bannedPoeticGuesses = [
            "风过林间", "海面落日", "余晖正好", "一桌热气", "街角一帧",
            "落日沉下去前", "灯亮起来的时候", "展厅光影", "桌边午后", "光里的人",
        ]

        // 1. Clean OCR landmark/signage beats generic scene tags & filters out mixed-case OCR noise ("Iilxl", "rJmnoii")
        var bookstore = makeRealFrame(token: "asset://w2a/eslite", aspectRatio: 1.33, palette: ["#3A4A36", "#1C241A"])
        bookstore.semanticTags = ["tree", "forest", "building", "book"]
        bookstore.ambientKeywords = ["Iilxl", "rJmnoii", "12345", "菜单", "誠品書店"]
        let esliteTitles = RealPhotoArtboardEngine.generateFactualTitleCandidates(
            frames: [bookstore],
            heroFrame: bookstore,
            localMetadata: [:],
            authenticDate: Date(timeIntervalSince1970: 1_714_035_600),
            detectedScene: .generalFallback
        )
        XCTAssertEqual(esliteTitles.first, "誠品書店", "Clean signage OCR must win Priority 1 over generic scene tags")
        for t in esliteTitles {
            for bad in bannedPoeticGuesses {
                XCTAssertFalse(t.contains(bad), "Banned poetic guess '\(bad)' leaked into titles: \(esliteTitles)")
            }
        }

        // 2. Hangar airplane at golden hour MUST NEVER hallucinate "海面落日" or "余晖正好"!
        var aircraft = makeRealFrame(token: "asset://w2a/plane", aspectRatio: 1.50, palette: ["#D07834", "#1C2430"])
        aircraft.sceneCategory = .goldenHour
        aircraft.semanticTags = ["aircraft", "airplane", "sunset", "sky"]
        let planeTitles = RealPhotoArtboardEngine.generateFactualTitleCandidates(
            frames: [aircraft],
            heroFrame: aircraft,
            localMetadata: [
                aircraft.assetToken: FrameLocalMetadata(classifiedTags: [
                    ClassifiedSceneTag(identifier: "aircraft", confidence: 0.94),
                    ClassifiedSceneTag(identifier: "sunset", confidence: 0.85),
                ]),
            ],
            authenticDate: Date(timeIntervalSince1970: 1_715_594_400),
            detectedScene: .generalFallback
        )
        for t in planeTitles {
            for bad in bannedPoeticGuesses {
                XCTAssertFalse(t.contains(bad), "Aircraft frame must never emit banned guess '\(bad)' (got \(planeTitles))")
            }
            XCTAssertFalse(t.contains("海"), "Aircraft frame must never hallucinate ocean/sea (got \(planeTitles))")
        }

        // 3. Vivid cobalt blue hero on Color Field promotes crisp single-word pigment fact 「蓝。」
        let blueHero = makeRealFrame(token: "asset://w2a/blue", aspectRatio: 0.75, palette: ["#1D5CA8", "#E6EDF5"])
        let colorTitles = RealPhotoArtboardEngine.generateFactualTitleCandidates(
            frames: [blueHero],
            heroFrame: blueHero,
            localMetadata: [:],
            authenticDate: Date(timeIntervalSince1970: 1_715_594_400),
            detectedScene: RealPhotoSceneDetection(kind: .general, recommendedLayout: .colorField, badgeText: nil)
        )
        XCTAssertEqual(colorTitles.first, "蓝。", "Color Field with vivid cobalt hero should lead with crisp factual pigment mark 「蓝。」")
    }

    func testWave2AFiveFlagshipParadigmsRenderCleanlyAndSmartTightCropProtectsFaces() throws {
        let landCG = try makeSyntheticCGImage(width: 1600, height: 1000, r: 0.18, g: 0.42, b: 0.72)
        let portCG = try makeSyntheticCGImage(width: 1080, height: 1440, r: 0.78, g: 0.36, b: 0.24)
        let imgMap: [String: CGImage] = [
            "asset://w2a/p1": landCG,
            "asset://w2a/p2": portCG,
            "asset://w2a/p3": landCG,
            "asset://w2a/p4": portCG,
        ]
        var f1 = makeRealFrame(token: "asset://w2a/p1", aspectRatio: 1.60, palette: ["#1B4E8A", "#101622"])
        f1.sceneCategory = .goldenHour
        f1.toneProfile = ToneProfile(highlightRatio: 0.12, midtoneRatio: 0.30, shadowRatio: 0.58, keyMood: .lowKey)
        let f2 = makeRealFrame(token: "asset://w2a/p2", aspectRatio: 0.75, palette: ["#B84A2C", "#2A1812"])
        let f3 = makeRealFrame(token: "asset://w2a/p3", aspectRatio: 1.60, palette: ["#2A5C48", "#18241C"])
        let f4 = makeRealFrame(token: "asset://w2a/p4", aspectRatio: 0.75, palette: ["#406080", "#1E2A38"])

        // Verify Gallery Silence (Paradigm B) on single dark/sunset landscape NEVER falls back to dark black void!
        let singleDarkSnap = FolioSnapshot(
            tripId: "w2a_gallery_d02",
            publishMode: .artboardPoster,
            frames: [f1],
            frameLocalMetadata: [:]
        )
        let galleryOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: singleDarkSnap, layoutOverride: .magazinePage, imageProvider: { imgMap[$0] })
        )
        let galleryBg = ArtboardColor.parse(galleryOut.document.designSystem.palette["paper"] ?? "#000000")!
        XCTAssertGreaterThan(galleryBg.relativeLuminance, 0.80, "Gallery Silence must stay pure museum white/mist paper even for dark/sunset landscape photos")

        // Verify all 5 flagship paradigms build & render strictly with 0 R1–R4 violations on 4-photo set
        let multiSnap = FolioSnapshot(
            tripId: "w2a_five_flagships",
            publishMode: .artboardPoster,
            frames: [f1, f2, f3, f4],
            userLockedCoverToken: f1.assetToken,
            frameLocalMetadata: [:],
            artboardDraft: RealPhotoArtboardDraft(customTitle: "秋日拾光")
        )
        let flagships: [RealPhotoArtboardLayoutKind] = [.coverBleed, .magazinePage, .colorField, .typologyGrid, .cinemaSequence]
        for kind in flagships {
            let out = try XCTUnwrap(
                RealPhotoArtboardEngine.buildArtboard(from: multiSnap, layoutOverride: kind, imageProvider: { imgMap[$0] })
            )
            let (cgOpt, report) = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { imgMap[$0] })
            XCTAssertNotNil(cgOpt, "Flagship paradigm \(kind) must render cleanly")
            XCTAssertTrue(report.unresolvedViolations.isEmpty, "Flagship paradigm \(kind) must have 0 R1–R4 violations: \(report.unresolvedViolations)")

            if kind == .colorField {
                let cfRect = out.document.nodes.compactMap { node -> ArtboardRectNode? in
                    if case .rect(let r) = node, r.id == "colorfield::block" { return r }
                    return nil
                }.first
                let block = try XCTUnwrap(cfRect, "Color Field must emit solid colorfield::block")
                let share = (block.w * block.h) / (1200.0 * 1600.0)
                XCTAssertGreaterThanOrEqual(share, 0.33, "Color Field block must cover >=33% of canvas")
                XCTAssertLessThanOrEqual(share, 0.42, "Color Field block must stay tightened within <=42% of canvas")
            }

            if kind == .typologyGrid {
                let photos = out.document.nodes.compactMap { node -> ArtboardPhotoNode? in
                    if case .photo(let p) = node, p.matte == nil || p.matte == ArtboardMatteMode.none { return p }
                    return nil
                }
                XCTAssertEqual(photos.count, 4)
                for p in photos {
                    XCTAssertEqual(p.w, photos[0].w, accuracy: 0.5, "Typology Grid cells must have identical width")
                    XCTAssertEqual(p.h, photos[0].h, accuracy: 0.5, "Typology Grid cells must have identical height")
                }
            }
        }

        // Verify Smart Tight-Crop trims cluttered edges (zoom > 1.04) while NEVER clipping edge faces!
        var cluttered = makeRealFrame(token: "asset://w2a/clutter", aspectRatio: 1.33, palette: ["#888078", "#2E2A26"])
        cluttered.subjectCoverage = 0.26
        cluttered.saliencyBox = SaliencyBox(x: 0.30, y: 0.30, width: 0.40, height: 0.40)
        let clutterAsset = ArtboardAssetMeta(file: cluttered.assetToken, pixelSize: [1600, 1200], originalPixelSize: [1600, 1200])
        let slot = CGRect(x: 80, y: 200, width: 1040, height: 780)

        let tight = RealPhotoArtboardEngine.computeSmartTightCrop(frame: cluttered, asset: clutterAsset, slotRect: slot, edgeClutterScore: 0.14)
        XCTAssertNotNil(tight.zoom, "Cluttered frame with subjectCoverage < 0.42 should trigger gentle Smart Tight-Crop")
        XCTAssertGreaterThanOrEqual(tight.zoom ?? 1.0, 1.042)
        XCTAssertLessThanOrEqual(tight.zoom ?? 2.0, 1.10)

        let clean = RealPhotoArtboardEngine.computeSmartTightCrop(frame: cluttered, asset: clutterAsset, slotRect: slot, edgeClutterScore: 0.01)
        XCTAssertNil(clean.zoom, "Clean border should not trigger Smart Tight-Crop")

        let edgeFaceAsset = ArtboardAssetMeta(
            file: cluttered.assetToken,
            pixelSize: [1600, 1200],
            originalPixelSize: [1600, 1200],
            faces: [
                ArtboardFaceBox(box: [0.02, 0.04, 0.22, 0.28], kind: .human),
                ArtboardFaceBox(box: [0.76, 0.68, 0.22, 0.28], kind: .human),
            ]
        )
        let guarded = RealPhotoArtboardEngine.computeSmartTightCrop(frame: cluttered, asset: edgeFaceAsset, slotRect: slot, edgeClutterScore: 0.16)
        XCTAssertNil(guarded.zoom, "Smart Tight-Crop must refuse to zoom if doing so would clip faces near edges")
    }

    // MARK: - Wave 2B Regression Tests (Color Field Polish, Pure CN Date, Offline 5–18 Multi-Page Deck, Cross-Spread Bleed, UI Hooks)

    func testWave2BColorFieldPolishAndPureChineseDateFormat() throws {
        // 1. Pure Chinese date formatting (NEVER mixes Chinese month + Arabic digits like "五月2日"!)
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.year = 2026
        comps.month = 5
        comps.day = 2
        comps.hour = 16
        comps.minute = 20
        let maySecond = try XCTUnwrap(comps.date)

        let landCG = try makeSyntheticCGImage(width: 1600, height: 1066, r: 0.14, g: 0.40, b: 0.78)
        let hero = makeRealFrame(token: "asset://w2b/cf_hero", aspectRatio: 1.50, palette: ["#1B4E9A", "#E2ECF6"])
        let candidates = RealPhotoArtboardEngine.generateFactualTitleCandidates(
            frames: [hero],
            heroFrame: hero,
            localMetadata: [:],
            authenticDate: maySecond,
            detectedScene: RealPhotoSceneDetection(kind: .general, recommendedLayout: .magazinePage, badgeText: nil)
        )
        for t in candidates {
            XCTAssertNil(
                t.range(of: #"月[0-9]+日"#, options: .regularExpression),
                "Chinese month must NEVER mix with Arabic day digits (got '\(t)')"
            )
        }
        // Explicitly verify day helper outputs pure Chinese numerals
        XCTAssertEqual(RealPhotoArtboardEngine.chineseDayLabel(for: 2), "二")
        XCTAssertEqual(RealPhotoArtboardEngine.chineseDayLabel(for: 13), "十三")
        XCTAssertEqual(RealPhotoArtboardEngine.chineseDayLabel(for: 20), "二十")
        XCTAssertEqual(RealPhotoArtboardEngine.chineseDayLabel(for: 28), "二十八")
        XCTAssertEqual(RealPhotoArtboardEngine.chineseDayLabel(for: 31), "三十一")

        // 2. Color Field top block tightened to 34%–38%; explicit title renders cleanly without calendar defaults
        let snap = FolioSnapshot(
            tripId: "w2b_colorfield_polish",
            publishMode: .artboardPoster,
            frames: [hero],
            frameLocalMetadata: [:],
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .colorField, customTitle: "暖陶")
        )
        let out = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: snap, layoutOverride: .colorField, imageProvider: { _ in landCG })
        )
        let block = try XCTUnwrap(out.document.nodes.compactMap { node -> ArtboardRectNode? in
            if case .rect(let r) = node, r.id == "colorfield::block" { return r }
            return nil
        }.first)
        let share = (block.w * block.h) / (1200.0 * 1600.0)
        XCTAssertGreaterThanOrEqual(share, 0.34, "Horizontal Color Field top band should be >=34%")
        XCTAssertLessThanOrEqual(share, 0.38, "Horizontal Color Field top band should be tightened <=38%")

        let titleNode = try XCTUnwrap(out.document.nodes.compactMap { node -> ArtboardTextNode? in
            if case .text(let t) = node, t.id == "poster::title" { return t }
            return nil
        }.first)
        XCTAssertEqual(titleNode.text, "暖陶")
    }

    func testWave2BOfflineNativeDeckZeroDropsRhythmAndUnifiedLUTAcross5To18Photos() throws {
        let landCG = try makeSyntheticCGImage(width: 1600, height: 1000, r: 0.22, g: 0.48, b: 0.72)
        let portCG = try makeSyntheticCGImage(width: 1080, height: 1440, r: 0.78, g: 0.42, b: 0.28)
        let sqCG = try makeSyntheticCGImage(width: 1200, height: 1200, r: 0.35, g: 0.58, b: 0.42)

        for totalCount in [5, 6, 8, 15, 18] {
            var frames: [SemanticFrame] = []
            var imgMap: [String: CGImage] = [:]
            var metaMap: [String: FrameLocalMetadata] = [:]

            for idx in 0..<totalCount {
                let tok = "asset://w2b/deck_\(totalCount)_\(idx)"
                let isWide = (idx % 3 == 0)
                let isPort = (idx % 3 == 1)
                let ar = isWide ? 1.60 : (isPort ? 0.75 : 1.0)
                var f = makeRealFrame(
                    token: tok,
                    aspectRatio: ar,
                    palette: isWide ? ["#235688", "#DCE6F0"] : (isPort ? ["#9C4A2C", "#EFE4DA"] : ["#2D5842", "#E4ECE6"])
                )
                f.aestheticsScore = 0.78 - Double(idx % 5) * 0.04
                f.sharpnessScore = 0.80
                frames.append(f)
                imgMap[tok] = isWide ? landCG : (isPort ? portCG : sqCG)
                metaMap[tok] = FrameLocalMetadata(
                    capturedTimestamp: 1_715_594_400 + Double(idx) * 900,
                    hasReliableCaptureTime: true
                )
            }

            let snap = FolioSnapshot(
                tripId: "w2b_deck_\(totalCount)",
                publishMode: .xiaohongshuCarousel,
                frames: frames,
                frameLocalMetadata: metaMap
            )

            XCTAssertTrue(RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: snap))
            let activeTokens = RealPhotoArtboardEngine.activeCarouselTokens(for: snap)
            XCTAssertEqual(activeTokens.count, totalCount)

            let deckResult = try XCTUnwrap(
                RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap, imageProvider: { imgMap[$0] })
            )
            XCTAssertGreaterThanOrEqual(deckResult.pageOutputs.count, 3, "\(totalCount) photos must yield >=3 pages")
            XCTAssertLessThanOrEqual(deckResult.pageOutputs.count, 9, "\(totalCount) photos must yield <=9 pages")
            XCTAssertEqual(deckResult.droppedPhotoCount, 0, "\(totalCount) photos must have ZERO dropped photos")
            XCTAssertEqual(deckResult.renderedPhotoCount, totalCount, "All \(totalCount) eligible photos must appear in deck")
            XCTAssertEqual(deckResult.adjacentRepeatCount, 0, "Adjacent pages must NEVER repeat layout paradigm (\(deckResult.pageLayouts))")

            // Cover & Finale structural contracts
            XCTAssertTrue(
                deckResult.pageLayouts.first == .coverBleed || deckResult.pageLayouts.first == .colorField,
                "P1 Cover must be Cover Kill or Color Field"
            )
            // Closing photo page is minimalist cotton white wall; final page is minimalist Colophon
            XCTAssertGreaterThanOrEqual(deckResult.pageLayouts.count, 3)
            XCTAssertEqual(deckResult.pageLayouts[deckResult.pageLayouts.count - 2], .magazinePage, "Closing photo page must be minimalist warm cotton white wall")
            XCTAssertTrue(deckResult.pageOutputs.last?.document.id.contains("colophon") == true, "Final page must be minimalist Colophon")

            // Verify unified film LUT across EVERY photo node in the entire deck & strict R1–R4 zero violations!
            var luts = Set<ArtboardFilmLUT>()
            for pageOut in deckResult.pageOutputs {
                let (cgOpt, report) = RealPhotoArtboardEngine.render(output: pageOut, scale: 0.5, strict: true, imageProvider: { imgMap[$0] })
                XCTAssertNotNil(cgOpt, "Every page in \(totalCount)-photo deck must render strictly")
                XCTAssertTrue(report.unresolvedViolations.isEmpty, "Zero R1–R4 violations required on \(pageOut.document.id): \(report.unresolvedViolations)")
                for node in report.document.nodes {
                    if case .photo(let p) = node, let lut = p.grade?.lut {
                        luts.insert(lut)
                    }
                }
            }
            XCTAssertEqual(luts.count, 1, "Entire multi-page deck must lock ONE unified film LUT (got \(luts))")
            XCTAssertEqual(luts.first, deckResult.unifiedFilmLUT)
        }

        // Verify strict 1200x1600 Display P3 multi-page JPEG export works offline without curatedArtboardDeck
        let fiveFrames = (0..<5).map { idx in
            makeRealFrame(token: "asset://w2b/exp_\(idx)", aspectRatio: idx == 2 ? 1.60 : 0.75, palette: ["#1B4E8A", "#F0EAE0"])
        }
        let expSnap = FolioSnapshot(
            tripId: "w2b_deck_export",
            publishMode: .xiaohongshuCarousel,
            frames: fiveFrames,
            frameLocalMetadata: [:]
        )
        let exported = try XCTUnwrap(
            RealPhotoArtboardEngine.exportStrictDeck1200x1600JPEGs(from: expSnap, imageProvider: { tok in
                tok.hasSuffix("_2") ? landCG : portCG
            })
        )
        XCTAssertGreaterThanOrEqual(exported.fileURLs.count, 3)
        XCTAssertEqual(exported.fileURLs.count, exported.reports.count)
        for (url, rep) in zip(exported.fileURLs, exported.reports) {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            XCTAssertTrue(rep.unresolvedViolations.isEmpty)
        }
    }

    func testWave2BCrossSpreadSeamlessBleedAndFaceSeamProtection() throws {
        let wideCG = try makeSyntheticCGImage(width: 1800, height: 1125, r: 0.25, g: 0.52, b: 0.74)
        let portCG = try makeSyntheticCGImage(width: 1080, height: 1440, r: 0.74, g: 0.44, b: 0.32)

        // Case 1: Clean wide photo (aspect 1.60, NO face on center seam) -> triggers seamless cross-spread bleed!
        var cleanWide = makeRealFrame(token: "asset://w2b/wide_clean", aspectRatio: 1.60, palette: ["#2A5882", "#ECE8E0"])
        cleanWide.aestheticsScore = 0.85
        cleanWide.sharpnessScore = 0.88
        let cleanWideAsset = ArtboardAssetMeta(file: cleanWide.assetToken, pixelSize: [1800, 1125], originalPixelSize: [1800, 1125], faces: [])
        XCTAssertTrue(RealPhotoArtboardEngine.isCrossSpreadSafe(frame: cleanWide, asset: cleanWideAsset))

        let others = (0..<5).map { idx in
            var f = makeRealFrame(token: "asset://w2b/port_\(idx)", aspectRatio: 0.75, palette: ["#82442A", "#EFE9DF"])
            f.aestheticsScore = idx == 0 ? 0.92 : 0.70
            return f
        }
        let cleanSnap = FolioSnapshot(
            tripId: "w2b_cross_ok",
            publishMode: .xiaohongshuCarousel,
            frames: [others[0], others[1], cleanWide, others[2], others[3], others[4]],
            userLockedCoverToken: others[0].assetToken,
            frameLocalMetadata: [:]
        )
        let cleanDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: cleanSnap, imageProvider: { tok in
                tok == cleanWide.assetToken ? wideCG : portCG
            })
        )
        XCTAssertEqual(cleanDeck.crossSpreadPlacements.count, 1, "Face-safe wide landscape photo must trigger 1 seamless cross-spread pair")
        let placement = try XCTUnwrap(cleanDeck.crossSpreadPlacements.first)
        XCTAssertEqual(placement.assetToken, cleanWide.assetToken)
        XCTAssertEqual(placement.rightPageIndex, placement.leftPageIndex + 1)
        XCTAssertEqual(placement.spreadRectLeft.maxX, 1200.0, accuracy: 0.5, "Left cross-spread half must bleed flush to right edge x=1200")
        XCTAssertEqual(placement.spreadRectRight.minX, 0.0, accuracy: 0.5, "Right cross-spread half must dock seamlessly at left edge x=0")
        XCTAssertEqual(placement.spreadRectLeft.minY, placement.spreadRectRight.minY, accuracy: 0.5)
        XCTAssertEqual(placement.spreadRectLeft.height, placement.spreadRectRight.height, accuracy: 0.5)

        // Case 2: Wide photo with human/pet face crossing the center seam (x=0.50) -> MUST refuse cross-spread bleed!
        let seamFace = ArtboardFaceBox(box: [0.42, 0.25, 0.16, 0.22], kind: .human)
        let blockedAsset = ArtboardAssetMeta(file: cleanWide.assetToken, pixelSize: [1800, 1125], originalPixelSize: [1800, 1125], faces: [seamFace])
        XCTAssertFalse(
            RealPhotoArtboardEngine.isCrossSpreadSafe(frame: cleanWide, asset: blockedAsset),
            "Wide photo with face across x=0.50 seam MUST NEVER be split across pages"
        )
        let blockedSnap = FolioSnapshot(
            tripId: "w2b_cross_blocked",
            publishMode: .xiaohongshuCarousel,
            frames: [others[0], others[1], cleanWide, others[2], others[3], others[4]],
            userLockedCoverToken: others[0].assetToken,
            frameLocalMetadata: [
                cleanWide.assetToken: FrameLocalMetadata(detectedFaceCount: 1, detectedFaceBoxes: [seamFace]),
            ]
        )
        let blockedDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: blockedSnap, imageProvider: { tok in
                tok == cleanWide.assetToken ? wideCG : portCG
            })
        )
        XCTAssertTrue(blockedDeck.crossSpreadPlacements.isEmpty, "Center-seam face must block cross-spread split and degrade safely")
        XCTAssertEqual(blockedDeck.droppedPhotoCount, 0, "Degraded wide photo must still appear safely in the deck with 0 drops")
    }

    @MainActor
    func testWave2BOfflineDeckDirectorZeroWireBytesAndEdgeFaceClamping() async throws {
        // 1. OfflineSceneBriefArtboardDeckDirector reuses native 5–18 deck engine with 0 wire bytes & 0 drops
        let dir = makeTempDir("Wave2BOfflineDeckDirector")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets"))
        var tokens: [String] = []
        for idx in 0..<6 {
            let w = (idx == 2) ? 1600 : 960
            let h = (idx == 2) ? 1000 : 1280
            let jpeg = try makeSyntheticJPEG(width: w, height: h, r: 0.25 + CGFloat(idx) * 0.1, g: 0.45, b: 0.68, pattern: idx)
            let tok = try assetStore.registerImportedImageData(jpeg, tripId: "w2b_director")
            tokens.append(tok)
        }
        let frames = tokens.enumerated().map { idx, tok in
            makeRealFrame(token: tok, aspectRatio: idx == 2 ? 1.60 : 0.75, palette: ["#2B527A", "#ECE8E0"])
        }
        let snap = FolioSnapshot(
            tripId: "w2b_director",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: [:]
        )
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: false
        )
        store.snapshot = snap

        let director = OfflineSceneBriefArtboardDeckDirector(assetStore: assetStore)
        let runResult = try await store.runArtboardDeckDirector(director, prompt: nil)
        XCTAssertTrue(runResult.committed)
        let committedDeck = try XCTUnwrap(store.snapshot.curatedArtboardDeck)
        XCTAssertGreaterThanOrEqual(committedDeck.pages.count, 3)
        XCTAssertLessThanOrEqual(committedDeck.pages.count, 9)
        let includedAssets = RealPhotoArtboardEngine.activeCarouselTokens(for: store.snapshot)
        XCTAssertEqual(includedAssets.count, 6, "Offline director must include all 6 photos with 0 drops")

        // 2. Edge-extrapolated Vision face box (x=0.90, w=0.14 -> maxX=1.04) must clamp cleanly inside [0,1] with 0 R1 violations
        let edgeFaceCG = try makeSyntheticCGImage(width: 1080, height: 1440, r: 0.65, g: 0.55, b: 0.48)
        let edgeFrame = makeRealFrame(token: "asset://w2b/edge_face", aspectRatio: 0.75, palette: ["#9A7B64", "#28221D"])
        let edgeFaces = [
            ArtboardFaceBox(box: [0.02, 0.42, 0.14, 0.16], kind: .human),
            ArtboardFaceBox(box: [0.90, 0.40, 0.14, 0.18], kind: .human), // maxX = 1.04 (Vision edge extrapolation!)
        ]
        let edgeSnap = FolioSnapshot(
            tripId: "w2b_edge_face_clamp",
            publishMode: .artboardPoster,
            frames: [edgeFrame],
            frameLocalMetadata: [
                edgeFrame.assetToken: FrameLocalMetadata(detectedFaceCount: 2, detectedFaceBoxes: edgeFaces),
            ]
        )
        let edgeOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: edgeSnap, layoutOverride: .typologyGrid, imageProvider: { _ in edgeFaceCG })
        )
        let (cgOpt, report) = RealPhotoArtboardEngine.render(output: edgeOut, scale: 1.0, strict: true, imageProvider: { _ in edgeFaceCG })
        XCTAssertNotNil(cgOpt)
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "Edge-extrapolated face box must clamp cleanly with 0 R1 violations: \(report.unresolvedViolations)")
    }

    func testWave2BOfflineDeckCoverCountFallbackUsesActualDeckPhotoCount() throws {
        let neutralWideCG = try makeSyntheticCGImage(width: 1600, height: 1000, r: 0.50, g: 0.50, b: 0.50)
        let neutralPortCG = try makeSyntheticCGImage(width: 1080, height: 1440, r: 0.46, g: 0.47, b: 0.48)

        let frames8: [SemanticFrame] = (0..<8).map { idx in
            let isWide = (idx % 3 == 0)
            var f = makeRealFrame(
                token: "asset://w2b/count8_\(idx)",
                aspectRatio: isWide ? 1.60 : 0.75,
                palette: ["#7D7F80", "#E8E8E6"]
            )
            f.aestheticsScore = 0.80 - Double(idx) * 0.01
            return f
        }
        let snap8 = FolioSnapshot(
            tripId: "w2b_count_fallback_8",
            publishMode: .xiaohongshuCarousel,
            frames: frames8,
            frameLocalMetadata: [:]
        )
        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(
                from: snap8,
                imageProvider: { tok in tok.hasSuffix("_0") || tok.hasSuffix("_3") || tok.hasSuffix("_6") ? neutralWideCG : neutralPortCG }
            )
        )
        XCTAssertEqual(deckResult.renderedPhotoCount, 8)
        let coverOut = try XCTUnwrap(deckResult.pageOutputs.first)
        // Phase 1A: mechanical counters ("三张。/四张。/八张。/留白。/定格。/此帧。") are banned from giant cover title candidates!
        let bannedFillerTitles: Set<String> = ["独幅。", "双帧。", "三张。", "四张。", "八张。", "十二张。", "留白。", "定格。", "此帧。"]
        for cand in coverOut.suggestedTitles {
            XCTAssertFalse(bannedFillerTitles.contains(cand), "Banned filler cover title '\(cand)' leaked into suggestedTitles")
        }
        XCTAssertFalse(bannedFillerTitles.contains(deckResult.deck.title))

        let (coverCG, coverReport) = RealPhotoArtboardEngine.render(
            output: coverOut,
            scale: 0.5,
            strict: true,
            imageProvider: { tok in tok.hasSuffix("_0") || tok.hasSuffix("_3") || tok.hasSuffix("_6") ? neutralWideCG : neutralPortCG }
        )
        XCTAssertNotNil(coverCG)
        XCTAssertTrue(coverReport.unresolvedViolations.isEmpty, "Cover must render with zero violations: \(coverReport.unresolvedViolations)")
    }

    // MARK: - Phase 1A Regression Suite: Bundled Heavy Serif, 5 True Film LUTs, 5 Style Packs & 7 Real-Device Disconnection Fixes

    func testPhase1ABundledSourceHanSerifHeavyRegistersAndRendersChineseGlyphsWithoutPingFangFallback() throws {
        let count = ArtboardFontRegistry.ensureBundledFontsRegistered()
        XCTAssertGreaterThanOrEqual(count, 1)
        XCTAssertTrue(
            ArtboardFontRegistry.isInstalledFont(postScriptName: ArtboardFontRegistry.bundledChineseHeavySerifPostScriptName),
            "Bundled SIL OFL SourceHanSerifSC-Heavy must register via CoreText in headless SwiftPM"
        )
        var didFallback = false
        let ctFont = ArtboardFontRegistry.makeCTFont(
            style: ArtboardResolvedTextStyle(
                family: .SongtiSC,
                weight: .black,
                italic: false,
                size: 72,
                letterSpacing: 2.0,
                lineHeight: 1.08,
                fill: "ink"
            ),
            didFallback: &didFallback
        )
        XCTAssertFalse(didFallback, "SongtiSC .black must resolve to bundled SourceHanSerifSC-Heavy with zero PingFang fallback")
        let resolvedPS = CTFontCopyPostScriptName(ctFont) as String
        XCTAssertEqual(resolvedPS, "SourceHanSerifSC-Heavy")

        let sampleChinese = "星期四傍晚富士封面刊弥散光影集撞色独立志王家卫暗房日系棉纸册誠品書店蓝翠绿琥珀"
        XCTAssertTrue(
            ArtboardFontRegistry.hasFullGlyphCoverage(text: sampleChinese, font: ctFont),
            "Bundled SourceHanSerifSC-Heavy subset must cover core Chinese editorial & signage glyphs"
        )
    }

    func testPhase1AFiveTrueFilmCubeLUTsHaveRealChannelDeltaAboveThreshold() throws {
        for lut in ArtboardFilmLUT.flagshipStocks {
            let entry = try XCTUnwrap(
                ArtboardNativeRenderer.loadBundledCubeLUTData(lut),
                "Missing bundled 33^3 .cube for \(lut.rawValue)"
            )
            XCTAssertEqual(entry.dimension, 33)
            let dim = entry.dimension
            let count = dim * dim * dim
            XCTAssertEqual(entry.data.count, count * 4 * MemoryLayout<Float>.size)

            var totalDelta = 0.0
            entry.data.withUnsafeBytes { raw in
                let floats = raw.bindMemory(to: Float.self)
                var idx = 0
                for bi in 0..<dim {
                    let b = Double(bi) / Double(dim - 1)
                    for gi in 0..<dim {
                        let g = Double(gi) / Double(dim - 1)
                        for ri in 0..<dim {
                            let r = Double(ri) / Double(dim - 1)
                            let ro = Double(floats[idx])
                            let go = Double(floats[idx + 1])
                            let bo = Double(floats[idx + 2])
                            totalDelta += (abs(ro - r) + abs(go - g) + abs(bo - b)) / 3.0
                            idx += 4
                        }
                    }
                }
            }
            let meanDelta = totalDelta / Double(count)
            XCTAssertGreaterThanOrEqual(
                meanDelta,
                0.06,
                "Film LUT \(lut.rawValue) mean channel delta \(meanDelta) must be >= 0.06 (no near-identity LUTs!)"
            )
        }
    }

    @MainActor
    func testPhase1AFivePlusPhotosImportDefaultsToMultiPageDeckAndDeckStyleShuffleMutatesOutput() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-P1A-5Plus-\(UUID().uuidString)", isDirectory: true)
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let sampleURLs = LocalAssetStore.shared.builtInCuratedSampleTokens().compactMap {
            LocalAssetStore.shared.builtInSampleURL(for: $0)
        }
        let sampleDatas = try sampleURLs.map { try Data(contentsOf: $0) }
        XCTAssertGreaterThanOrEqual(sampleDatas.count, 6)

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Import 6 distinct photos -> eligible >= 5 -> MUST default to .xiaohongshuCarousel (multi-page deck!)
        let batch6 = (0..<6).map { idx -> (data: Data, fileExtension: String) in
            var copy = sampleDatas[idx % sampleDatas.count]
            copy.append(Data("P1A-UNIQUE-\(idx)".utf8))
            return (data: copy, fileExtension: "jpg")
        }
        await store.importStreamingPhotoBatch(items: batch6, createNewProject: true)
        XCTAssertGreaterThanOrEqual(store.snapshot.eligibleFrames.count, 5)
        XCTAssertEqual(
            store.snapshot.publishMode,
            .xiaohongshuCarousel,
            "Importing >= 5 eligible photos MUST default directly to Multi-Page Deck (.xiaohongshuCarousel)"
        )

        // Cycling Style Pack on Multi-Page Deck MUST genuinely mutate deck cover layout, unified LUT, and cache signature!
        let beforeDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: store.snapshot, assetStore: assetStore)
        )
        let initialPack = store.snapshot.resolvedArtboardDraft().stylePack ?? .warmCotton
        var seenPacks = Set<FolioStylePack>([initialPack])
        var seenCoverLayouts = Set<RealPhotoArtboardLayoutKind>([beforeDeck.pageLayouts[0]])
        var seenLUTs = Set<ArtboardFilmLUT>([beforeDeck.unifiedFilmLUT])
        var seenDocIds = Set<String>([beforeDeck.pageOutputs[0].document.id])

        for _ in 0..<2 {
            let nextPack = store.cycleStylePack()
            seenPacks.insert(nextPack)
            let updatedDeck = try XCTUnwrap(
                RealPhotoArtboardEngine.buildOfflineNativeDeck(from: store.snapshot, assetStore: assetStore)
            )
            seenCoverLayouts.insert(updatedDeck.pageLayouts[0])
            seenLUTs.insert(updatedDeck.unifiedFilmLUT)
            seenDocIds.insert(updatedDeck.pageOutputs[0].document.id)
        }
        XCTAssertEqual(seenPacks.count, 3, "cycleStylePack must visit all 3 proprietary FolioZero editions")
        XCTAssertEqual(seenCoverLayouts.count, 3, "3 editions must produce 3 distinct multi-page cover layouts")
        XCTAssertEqual(seenLUTs.count, 3, "3 editions must genuinely switch film LUTs across the whole deck")
        XCTAssertEqual(seenDocIds.count, 3, "Each edition switch must invalidate deck render cache cleanly")

        // Verify One-Tap Style Preset covers ALL eligible frames (up to 18) WITHOUT skipping portraits or night scenes!
        for idx in store.snapshot.frames.indices {
            if idx == 1 { store.snapshot.frames[idx].sceneCategory = .portrait; store.snapshot.frames[idx].containsPortrait = true }
            if idx == 2 { store.snapshot.frames[idx].sceneCategory = .nightScene }
        }
        let applied = store.applyOneTapStylePreset(.kyotoGold)
        XCTAssertEqual(applied, store.snapshot.eligibleFrames.count, "One-tap preset must cover ALL eligible frames including portraits & night shots")
    }

    func testPhase1APaletteToneVariantsMutateAllThreeTiersAndFiveStylePacksPassR1R4Cleanly() throws {
        let heroCG = try makeSyntheticCGImage(width: 1400, height: 1050, r: 0.24, g: 0.48, b: 0.72)
        let sub1CG = try makeSyntheticCGImage(width: 1050, height: 1400, r: 0.72, g: 0.56, b: 0.42)
        let sub2CG = try makeSyntheticCGImage(width: 1400, height: 1050, r: 0.34, g: 0.56, b: 0.36)

        let f0 = makeRealFrame(token: "asset://p1a/f0", aspectRatio: 1.33, palette: ["#2B629C", "#D6B588"])
        let f1 = makeRealFrame(token: "asset://p1a/f1", aspectRatio: 0.75, palette: ["#B88864", "#2B629C"])
        let f2 = makeRealFrame(token: "asset://p1a/f2", aspectRatio: 1.33, palette: ["#4A784E", "#DFD6C5"])
        let frames = [f0, f1, f2]

        // 1. Verify toneVariantIndex 0, 1, 2 produce 3 distinct palette signatures on previously short-circuited layouts!
        for layout in [RealPhotoArtboardLayoutKind.colorField, .typologyGrid, .magazinePage] {
            let p0 = RealPhotoArtboardEngine.derivePalette(from: frames, heroFrame: f0, toneVariantIndex: 0, layoutKind: layout)
            let p1 = RealPhotoArtboardEngine.derivePalette(from: frames, heroFrame: f0, toneVariantIndex: 1, layoutKind: layout)
            let p2 = RealPhotoArtboardEngine.derivePalette(from: frames, heroFrame: f0, toneVariantIndex: 2, layoutKind: layout)
            let sigs = Set(["\(p0.paperHex)|\(p0.colorFieldHex)|\(p0.name)", "\(p1.paperHex)|\(p1.colorFieldHex)|\(p1.name)", "\(p2.paperHex)|\(p2.colorFieldHex)|\(p2.name)"])
            XCTAssertEqual(sigs.count, 3, "Layout \(layout.rawValue) must produce 3 distinct tone variants across 0/1/2")
        }

        // 2. Verify all 5 FolioStylePacks build, strictly render 1200x1600 Display P3 with ZERO R1-R4 violations,
        //    synchronize badgeText dynamically, and emit zero filler count titles!
        let exifDate = Date(timeIntervalSince1970: 1_747_219_200) // 2025-05-14
        let meta: [String: FrameLocalMetadata] = [
            f0.assetToken: FrameLocalMetadata(capturedTimestamp: exifDate.timeIntervalSince1970, hasReliableCaptureTime: true),
            f1.assetToken: FrameLocalMetadata(capturedTimestamp: exifDate.timeIntervalSince1970 + 60, hasReliableCaptureTime: true),
            f2.assetToken: FrameLocalMetadata(capturedTimestamp: exifDate.timeIntervalSince1970 + 120, hasReliableCaptureTime: true),
        ]
        let snap = FolioSnapshot(
            tripId: "p1a_five_packs",
            publishMode: .artboardPoster,
            frames: frames,
            frameLocalMetadata: meta
        )
        let provider: (String) -> CGImage? = { tok in
            if tok == f0.assetToken { return heroCG }
            if tok == f1.assetToken { return sub1CG }
            return sub2CG
        }

        for pack in FolioStylePack.allCases {
            let out = try XCTUnwrap(
                RealPhotoArtboardEngine.buildArtboard(
                    from: snap,
                    stylePackOverride: pack,
                    imageProvider: provider
                )
            )
            XCTAssertEqual(out.layoutKind, pack.primaryLayout)
            XCTAssertTrue(
                out.detectedScene.badgeText?.contains(pack.displayName) == true,
                "badgeText must dynamically reflect active Style Pack \(pack.displayName)"
            )
            let (cg, report) = RealPhotoArtboardEngine.render(
                output: out,
                scale: 1.0,
                strict: true,
                imageProvider: provider
            )
            XCTAssertNotNil(cg, "Style Pack \(pack.rawValue) must render strictly")
            XCTAssertTrue(
                report.unresolvedViolations.isEmpty,
                "Style Pack \(pack.rawValue) had unresolved R1-R4 violations: \(report.unresolvedViolations)"
            )
        }
    }

    @MainActor
    func testPhase1BDesignTokensNonBlindToneSwitchZeroConcentrationRawAndUILintGuard() throws {
        // 1. Verify 6-tier FolioType scale sizes are clean integer points (zero 0.5pt drift)
        XCTAssertEqual(FolioType.displaySize, 34)
        XCTAssertEqual(FolioType.titleSize, 20)
        XCTAssertEqual(FolioType.bodySize, 15)
        XCTAssertEqual(FolioType.labelSize, 13)
        XCTAssertEqual(FolioType.monoSize, 11)
        XCTAssertEqual(FolioType.microSize, 10)

        // 2. Verify 4-grade semantic haptics enum cases exist and remain distinct
        let grades: [FolioHapticGrade] = [.ratchet(isZero: false, isMajor: true), .detent, .shutter, .none]
        XCTAssertEqual(grades.count, 4)
        XCTAssertNotEqual(grades[0], grades[1])
        XCTAssertNotEqual(grades[1], grades[2])
        XCTAssertNotEqual(grades[2], grades[3])

        // 3. Verify explicit setArtboardToneVariant (non-blind) & 0% film concentration pure raw passthrough
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-P1B-Dial-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )

        store.setStylePack(.warmCotton)
        store.setArtboardToneVariant(2)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().toneVariantIndex, 2)
        store.setArtboardToneVariant(0)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().toneVariantIndex, 0)

        store.setFilmLUTOverride(.cinema2383TealAmber)
        store.setFilmIntensityScale(0.0)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().filmLUTOverride, .cinema2383TealAmber)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().filmIntensityScale ?? -1, 0.0, accuracy: 0.001)

        // Verify 0% strength skips LUT photo grades when frame has no explicit manual grade
        let heroCG = try makeSyntheticCGImage(width: 1200, height: 1600, r: 0.45, g: 0.50, b: 0.55)
        let f0 = makeRealFrame(token: "asset://p1b/raw0", aspectRatio: 0.75, palette: ["#6E7D8C"])
        let rawSnap = FolioSnapshot(
            tripId: "p1b_raw",
            publishMode: .artboardPoster,
            frames: [f0],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .coverBleed,
                stylePack: .warmCotton,
                filmLUTOverride: .fujiClassicNeg,
                filmIntensityScale: 0.0
            )
        )
        let rawOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: rawSnap, imageProvider: { _ in heroCG })
        )
        let heroGrade = rawOut.document.nodes.compactMap { node -> ArtboardPhotoGrade? in
            if case .photo(let p) = node, p.asset == f0.assetToken { return p.grade }
            return nil
        }.first
        XCTAssertNil(heroGrade, "0% film concentration must render clean ungraded original photo")

        // 4. Structural UI regression guard: zero literal Color(hex: "#...") outside DarkroomTheme.swift & zero .5pt fonts in UI/
        let uiDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/FolioZeroKit/UI", isDirectory: true)
        let swiftFiles = try FileManager.default.contentsOfDirectory(at: uiDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(swiftFiles.isEmpty)

        let halfPtRegex = try NSRegularExpression(pattern: #"\.system\(size:\s*[0-9]+\.5\b"#)
        for file in swiftFiles {
            let content = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(content.startIndex..<content.endIndex, in: content)
            XCTAssertEqual(
                halfPtRegex.numberOfMatches(in: content, range: range),
                0,
                "UI file \(file.lastPathComponent) must not introduce fractional 0.5pt font sizes"
            )
            if file.lastPathComponent != "DarkroomTheme.swift" {
                XCTAssertFalse(
                    content.contains("Color(hex: \"#"),
                    "UI file \(file.lastPathComponent) must route all literal colors through DarkroomPalette tokens"
                )
            }
        }
    }

    @MainActor
    func testPhase2ASubjectRelightGateHighHaloFallbackQuartzEXIFStrictnessAndDarkroomOpticsR1R4() throws {
        // 1. Subject Relight strict mask gate: balanced coverage (8%-78%) & haloRisk <= 0.45
        let cleanQ = ArtboardNativeRenderer.ForegroundMaskQuality(
            haloRisk: 0.24, coverage: 0.34, featherRatio: 0.12, upperBandCoverage: 0.22, lowerBandCoverage: 0.40
        )
        let highHaloQ = ArtboardNativeRenderer.ForegroundMaskQuality(
            haloRisk: 0.52, coverage: 0.34, featherRatio: 0.48, upperBandCoverage: 0.22, lowerBandCoverage: 0.40
        )
        let tinySubjectQ = ArtboardNativeRenderer.ForegroundMaskQuality(
            haloRisk: 0.18, coverage: 0.04, featherRatio: 0.08, upperBandCoverage: 0.05, lowerBandCoverage: 0.02
        )
        let fullFrameQ = ArtboardNativeRenderer.ForegroundMaskQuality(
            haloRisk: 0.18, coverage: 0.86, featherRatio: 0.08, upperBandCoverage: 0.80, lowerBandCoverage: 0.90
        )
        XCTAssertTrue(cleanQ.isEligibleForSubjectRelight)
        XCTAssertFalse(highHaloQ.isEligibleForSubjectRelight, "High haloRisk (> 0.45) must block subject relight")
        XCTAssertFalse(tinySubjectQ.isEligibleForSubjectRelight, "Tiny subject (< 8%) must skip subject relight")
        XCTAssertFalse(fullFrameQ.isEligibleForSubjectRelight, "Over-filled subject (> 78%) must skip subject relight")

        // Wide feather radius invariant: max(10, extent.width * 0.015)
        XCTAssertEqual(ArtboardNativeRenderer.subjectRelightFeatherRadius(forExtentWidth: 400), 10.0, accuracy: 0.001)
        XCTAssertEqual(ArtboardNativeRenderer.subjectRelightFeatherRadius(forExtentWidth: 1200), 18.0, accuracy: 0.001)

        // 2. Verify actual Core Image pixel relight effect (subject lifted, background dimmed, high haloRisk safely falls back)
        let midGrayCG = try makeSyntheticCGImage(width: 240, height: 240, r: 0.46, g: 0.46, b: 0.46)
        let maskW = 240, maskH = 240
        var maskPixels = [UInt8](repeating: 0, count: maskW * maskH)
        for y in 72..<168 {
            for x in 72..<168 {
                maskPixels[y * maskW + x] = 255
            }
        }
        let grayCS = CGColorSpaceCreateDeviceGray()
        let maskCtx = try XCTUnwrap(CGContext(
            data: &maskPixels, width: maskW, height: maskH,
            bitsPerComponent: 8, bytesPerRow: maskW, space: grayCS,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let syntheticMask = try XCTUnwrap(maskCtx.makeImage())
        let ciSrc = CIImage(cgImage: midGrayCG)

        let rejected = ArtboardNativeRenderer.applySubjectRelightToCIImage(
            ciSrc, mask: syntheticMask, quality: highHaloQ, amount: 1.0
        )
        XCTAssertFalse(rejected.applied, "High haloRisk mask must safely fall back without mutating image")

        let accepted = ArtboardNativeRenderer.applySubjectRelightToCIImage(
            ciSrc, mask: syntheticMask, quality: cleanQ, amount: 1.0
        )
        XCTAssertTrue(accepted.applied)
        let ciCtx = CIContext(options: nil)
        let relitCG = try XCTUnwrap(ciCtx.createCGImage(accepted.image, from: ciSrc.extent))
        let centerRGB = samplePixelRGB(in: relitCG, x: 120, y: 120)
        let cornerRGB = samplePixelRGB(in: relitCG, x: 12, y: 12)
        XCTAssertGreaterThan(centerRGB.r, cornerRGB.r + 0.04, "Subject center must be noticeably brighter than dimmed background")

        // 3. Face-safe optical corners (light leak avoids face quadrants; quartz date avoids faces or skips)
        let faceInBottomRight = ArtboardFaceBox(box: [0.68, 0.72, 0.24, 0.24], kind: .human)
        let safeRes1 = ArtboardNativeRenderer.resolveSafeOpticalCorners(
            faces: [faceInBottomRight],
            sourcePixelSize: CGSize(width: 1200, height: 1600),
            cropRect: CGRect(x: 0, y: 0, width: 1200, height: 1600),
            seed: 42
        )
        XCTAssertNotEqual(safeRes1.lightLeakCorner, .bottomRight, "Corner light leak must avoid face-occupied quadrant")
        XCTAssertEqual(safeRes1.quartzDateCorner, .bottomLeft, "Quartz date must shift to bottom-left when bottom-right contains a face")

        let faceInBottomLeft = ArtboardFaceBox(box: [0.06, 0.72, 0.24, 0.24], kind: .human)
        let safeRes2 = ArtboardNativeRenderer.resolveSafeOpticalCorners(
            faces: [faceInBottomRight, faceInBottomLeft],
            sourcePixelSize: CGSize(width: 1200, height: 1600),
            cropRect: CGRect(x: 0, y: 0, width: 1200, height: 1600),
            seed: 42
        )
        XCTAssertNil(safeRes2.quartzDateCorner, "Quartz date must skip rendering if both bottom corners overlap faces")

        // 4. Authentic EXIF-only Quartz Date Imprint + Darkroom Isolation + User Toggle + R1-R4 Zero Violations
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let verifiedDate = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 5, day: 14, hour: 19, minute: 30)))
        XCTAssertEqual(RealPhotoArtboardEngine.formatQuartzDateImprint(verifiedDate), "’26  5 14")

        let heroCG = try makeSyntheticCGImage(width: 1400, height: 1050, r: 0.22, g: 0.36, b: 0.44)
        let subCG = try makeSyntheticCGImage(width: 1400, height: 1050, r: 0.48, g: 0.34, b: 0.26)
        let fWithEXIF = makeRealFrame(token: "asset://p2a/with_exif", aspectRatio: 1.33, palette: ["#385C70", "#C88A55"])
        let fNoEXIF = makeRealFrame(token: "asset://p2a/no_exif", aspectRatio: 1.33, palette: ["#7A5642", "#283640"])
        let meta: [String: FrameLocalMetadata] = [
            fWithEXIF.assetToken: FrameLocalMetadata(capturedTimestamp: verifiedDate.timeIntervalSince1970, hasReliableCaptureTime: true),
            fNoEXIF.assetToken: FrameLocalMetadata(capturedTimestamp: nil, hasReliableCaptureTime: false),
        ]
        let provider: (String) -> CGImage? = { tok in
            tok == fWithEXIF.assetToken ? heroCG : subCG
        }

        // 4a. Darkroom pack (wongKarWaiDarkroom): authentic EXIF photo gets quartz date; NO-EXIF photo NEVER fabricates one!
        let darkroomSnap = FolioSnapshot(
            tripId: "p2a_darkroom",
            publishMode: .artboardPoster,
            frames: [fWithEXIF, fNoEXIF],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .cinemaSequence,
                stylePack: .silverScope,
                enableQuartzDateImprint: true
            )
        )
        let darkroomOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: darkroomSnap, stylePackOverride: .silverScope, imageProvider: provider)
        )
        let darkroomGrades = Dictionary(uniqueKeysWithValues: darkroomOut.document.nodes.compactMap { node -> (String, ArtboardPhotoGrade)? in
            if case .photo(let p) = node, let g = p.grade { return (p.asset, g) }
            return nil
        })
        XCTAssertEqual(darkroomGrades[fWithEXIF.assetToken]?.quartzDateText, "’26  5 14")
        XCTAssertNil(darkroomGrades[fNoEXIF.assetToken]?.quartzDateText, "Photo without reliable EXIF must NEVER fabricate a quartz date")
        XCTAssertGreaterThan(darkroomGrades[fWithEXIF.assetToken]?.filmGate ?? 0, 0.5)
        XCTAssertGreaterThan(darkroomGrades[fWithEXIF.assetToken]?.cornerLightLeak ?? 0, 0.1)

        // Render full 1200x1600 Display P3 + fast 0.34x analysis-tier developing first frame -> zero R1-R4 violations!
        let (darkroomCG, darkroomReport) = RealPhotoArtboardEngine.render(
            output: darkroomOut, scale: 1.0, strict: true, imageProvider: provider
        )
        XCTAssertNotNil(darkroomCG)
        XCTAssertTrue(darkroomReport.unresolvedViolations.isEmpty, "Darkroom optical package must pass R1-R4 cleanly")

        let (fastFirstFrameCG, _) = RealPhotoArtboardEngine.render(
            output: darkroomOut, scale: 0.34, strict: false, preferAnalysisTier: true, imageProvider: provider
        )
        XCTAssertNotNil(fastFirstFrameCG, "0.5s low-res analysis-tier developing first frame must render cleanly")

        // 4b. User toggle off disables quartz date imprint even when reliable EXIF exists
        var toggleOffSnap = darkroomSnap
        toggleOffSnap.artboardDraft?.enableQuartzDateImprint = false
        let toggleOffOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: toggleOffSnap, stylePackOverride: .silverScope, imageProvider: provider)
        )
        let toggleOffQuartz = toggleOffOut.document.nodes.compactMap { node -> String? in
            if case .photo(let p) = node { return p.grade?.quartzDateText }
            return nil
        }
        XCTAssertTrue(toggleOffQuartz.isEmpty, "Disabling quartz date toggle must suppress all quartz date imprints")

        // 4c. Minimalist gallery white wall / Kinfolk cotton book must NEVER be polluted by film gate / light leak / quartz date
        let cottonOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: darkroomSnap, stylePackOverride: .warmCotton, imageProvider: provider)
        )
        for node in cottonOut.document.nodes {
            if case .photo(let p) = node {
                XCTAssertNil(p.grade?.filmGate, "Minimalist Kinfolk cotton book must not receive 35mm film gate")
                XCTAssertNil(p.grade?.cornerLightLeak, "Minimalist Kinfolk cotton book must not receive corner light leak")
                XCTAssertNil(p.grade?.quartzDateText, "Minimalist Kinfolk cotton book must not receive quartz date imprint")
            }
        }

        // 4d. SurfaceStore toggle persistence + StreamingImportPreviewState firstAvailablePreviewImage
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-P2A-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )
        XCTAssertTrue(store.snapshot.resolvedArtboardDraft().isQuartzDateImprintEnabled)
        store.setQuartzDateImprintEnabled(false)
        XCTAssertFalse(store.snapshot.resolvedArtboardDraft().isQuartzDateImprintEnabled)
        store.setQuartzDateImprintEnabled(true)
        XCTAssertTrue(store.snapshot.resolvedArtboardDraft().isQuartzDateImprintEnabled)

        let streamState = StreamingImportPreviewState(
            epoch: 1,
            totalCount: 2,
            targetTripId: "t1",
            isCreatingNewProject: true,
            firstArrivedIndex: 1,
            slots: [
                StreamingPreviewSlot(index: 0, previewImage: nil),
                StreamingPreviewSlot(index: 1, previewImage: heroCG),
            ]
        )
        XCTAssertNotNil(streamState.firstAvailablePreviewImage)
        XCTAssertEqual(streamState.availablePreviewImages.count, 1)
    }

    @MainActor
    func testPhase2BLowResCoverD14ScrimFixGalleryWallColdLaunchAndZeroTopFormatTabs() async throws {
        // 1. D14 regression lock: low-res portrait hero (540x720) in coverBleed / fujiCover on light paper
        //    must NEVER stack a dark topScrim over exposed light paper, must use crisp dark ink, and must NOT trigger autoBadge.
        let lowResHeroCG = try makeSyntheticCGImage(width: 540, height: 720, r: 0.42, g: 0.50, b: 0.58)
        let fLow = makeRealFrame(token: "asset://p2b/lowres_cover", aspectRatio: 0.75, palette: ["#6B8094", "#D8C8B4"])
        let lowResSnap = FolioSnapshot(
            tripId: "p2b_d14_lowres",
            publishMode: .artboardPoster,
            frames: [fLow],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .coverBleed,
                customTitle: "京都午后",
                toneVariantIndex: 0,
                stylePack: .warmCotton
            )
        )
        let lowResOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: lowResSnap, imageProvider: { _ in lowResHeroCG })
        )
        let (lowResRenderedCG, lowResReport) = RealPhotoArtboardEngine.render(
            output: lowResOut, scale: 1.0, strict: true, imageProvider: { _ in lowResHeroCG }
        )
        let renderedImg = try XCTUnwrap(lowResRenderedCG, "Low-res cover must render cleanly without failing strict R1-R4")
        XCTAssertTrue(lowResReport.unresolvedViolations.isEmpty, "Low-res cover must have zero R1-R4 violations: \(lowResReport.unresolvedViolations)")

        let solvedDoc = lowResReport.document
        let heroPhotoNode = solvedDoc.nodes.compactMap { node -> ArtboardPhotoNode? in
            if case .photo(let p) = node, p.asset == fLow.assetToken { return p }
            return nil
        }.first
        let hero = try XCTUnwrap(heroPhotoNode)
        XCTAssertGreaterThan(hero.y, 40.0, "Low-res protected cover hero must shrink cleanly with top paper exposure (hero.y > 40)")

        let hasTopScrim = solvedDoc.nodes.contains { node in
            if case .rect(let r) = node {
                return r.id == "cover::top_scrim" || (r.fill == "topScrim" && r.y <= 40.0)
            }
            return false
        }
        XCTAssertFalse(hasTopScrim, "D14: Exposed light paper at top edge must NEVER have a topScrim dark gradient")

        let titleNode = solvedDoc.nodes.compactMap { node -> ArtboardTextNode? in
            if case .text(let t) = node, t.role == .headline { return t }
            return nil
        }.first
        let headline = try XCTUnwrap(titleNode)
        XCTAssertNil(headline.badge, "D14: Headline on clean light paper must NOT trigger a clunky autoBadge plate")
        let resolvedTitleFill = headline.fill ?? solvedDoc.designSystem.fonts[headline.style]?.fill ?? "#FAF8F4"
        if case .solid(let inkCol) = solvedDoc.designSystem.resolvePaint(resolvedTitleFill, currentColor: nil) {
            XCTAssertLessThan(inkCol.relativeLuminance, 0.16, "D14: Headline on bare light paper must use high-contrast dark ink")
        } else {
            XCTFail("Expected solid dark ink fill on bare light paper headline")
        }

        // Sample top-right clean paper corner pixel to ensure light paper stays bright & un-smudged by dark grey scrim
        let topCorner = samplePixelRGB(in: renderedImg, x: renderedImg.width - 36, y: 20)
        XCTAssertGreaterThan(topCorner.r, 0.80, "Top paper margin must stay bright warm paper without dark grey scrim smudge")
        XCTAssertGreaterThan(topCorner.g, 0.78, "Top paper margin must stay bright warm paper without dark grey scrim smudge")

        // 1b. Solver safety net: even if a freeform cover document arrives with topScrim + white headline over a 500x666 photo,
        //     R1 slotShrunk must strip the orphaned topScrim and flip the exposed white headline to dark ink without autoBadge.
        let rawFreeformDoc = ArtboardDocument(
            id: "d14_solver_guard",
            direction: ArtboardDirection(
                title: "低清封面兜底",
                concept: "测试",
                voice: "editorial",
                why: "回归测试",
                axes: ArtboardDirectionAxes(
                    layout: "cover",
                    palette: "warm",
                    type: "serif",
                    material: "paper",
                    density: .balanced,
                    voice: "editorial"
                )
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "#F4EFE6"),
            designSystem: ArtboardDesignSystem(
                palette: ["paper": "#F4EFE6", "ink": "#1C1A17", "muted": "#5A534A", "rule": "#BFB6A8"],
                gradients: [
                    "topScrim": ArtboardGradient(
                        x1: 0, y1: 0, x2: 0, y2: 1,
                        stops: [ArtboardGradientStop(offset: 0, color: "#0B0B0C", opacity: 0.56), ArtboardGradientStop(offset: 1, color: "#0B0B0C", opacity: 0.0)]
                    ),
                ],
                fonts: [
                    "giant": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 88, fill: "#FAF8F4"),
                ]
            ),
            nodes: [
                .photo(ArtboardPhotoNode(id: "photo::low", role: .hero, x: 0, y: 0, w: 1200, h: 1600, asset: "asset://p2b/low500", cropIntent: .salientCenter)),
                .rect(ArtboardRectNode(id: "cover::top_scrim", role: .decor, x: 0, y: 0, w: 1200, h: 480, fill: "topScrim")),
                .text(ArtboardTextNode(id: "poster::title", role: .headline, x: 64, y: 52, w: 1000, h: 108, text: "午后微风", style: "giant", fill: "#FAF8F4")),
            ]
        )
        let tinyCG = try makeSyntheticCGImage(width: 500, height: 666, r: 0.35, g: 0.40, b: 0.45)
        let tinyAssets: [String: ArtboardAssetMeta] = [
            "asset://p2b/low500": ArtboardAssetMeta(
                file: "asset://p2b/low500",
                pixelSize: [500, 666],
                originalPixelSize: [500, 666]
            ),
        ]
        let solverGuardRes = ArtboardConstraintSolver.solve(
            document: rawFreeformDoc,
            assets: tinyAssets,
            imageProvider: { _ in tinyCG }
        )
        XCTAssertFalse(
            solverGuardRes.document.nodes.contains { if case .rect(let r) = $0 { return r.fill == "topScrim" }; return false },
            "Solver R1 slotShrunk safety net must strip orphaned topScrim when hero shrinks away from top paper edge"
        )
        let guardedTitle = solverGuardRes.document.nodes.compactMap { node -> ArtboardTextNode? in
            if case .text(let t) = node, t.id == "poster::title" { return t }
            return nil
        }.first
        XCTAssertNil(guardedTitle?.badge, "Solver safety net must prevent autoBadge on bare top paper")
        XCTAssertEqual(guardedTitle?.fill, "#1C1A17")

        // 2. Phase 2B Gallery Wall cold-launch routing for returning users + return via ‹ 画廊
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-P2B-Wall-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))

        let firstLaunchStore = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertTrue(firstLaunchStore.isViewingGalleryWall, "Fresh install must open Gallery Wall Home")

        let sampleTokens = Array(LocalAssetStore.shared.builtInCuratedSampleTokens().prefix(2))
        let sampleItems: [(data: Data, fileExtension: String)] = sampleTokens.compactMap { tok in
            guard let url = LocalAssetStore.shared.builtInSampleURL(for: tok),
                  let data = try? Data(contentsOf: url)
            else { return nil }
            return (data, "jpg")
        }
        await firstLaunchStore.importStreamingPhotoBatch(items: sampleItems, createNewProject: true)
        XCTAssertFalse(firstLaunchStore.isViewingGalleryWall, "Finishing import must enter the unified full-screen stage")
        let savedId = firstLaunchStore.snapshot.tripId

        // Cold relaunch with saved user work -> MUST land back on Gallery Wall Home (NOT dropped directly into last workspace!)
        let relaunchedStore = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertFalse(relaunchedStore.projectSummaries.isEmpty)
        XCTAssertTrue(relaunchedStore.isViewingGalleryWall, "Returning user cold launch must land on Gallery Wall Home")
        XCTAssertTrue(relaunchedStore.switchToProject(projectId: savedId))
        XCTAssertFalse(relaunchedStore.isViewingGalleryWall, "Tapping a project on the wall must enter the unified stage")
        relaunchedStore.openGalleryWall()
        XCTAssertTrue(relaunchedStore.isViewingGalleryWall, "Tapping ‹ 画廊 must return to Gallery Wall Home")

        // 3. Structural IA regression guard: zero top-bar format tabs (`topBarModeLink` / `publish_mode_`) in FolioWorkspaceChromeViews.swift
        let chromeFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/FolioZeroKit/UI/FolioWorkspaceChromeViews.swift")
        let chromeSource = try String(contentsOf: chromeFile, encoding: .utf8)
        XCTAssertFalse(chromeSource.contains("topBarModeLink"), "Phase 2B: Top-bar format tabs must remain completely removed")
        XCTAssertFalse(chromeSource.contains("publish_mode_"), "Phase 2B: Top-bar format tabs must not reappear in stage top bar")
    }

    func testPhase2CChromeConsistencyZeroLegacySheetsZeroFractionalFontsAndCompactFilmCanisterMeta() throws {
        // 1. Film canister card metadata must never duplicate photo count or risk ellipsis truncation
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current
        let sampleDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 17, minute: 20)) ?? Date()
        let dna = CollectionAtmosphereEngine.analyze(frames: [], localMetadata: [:], paletteHexes: [], isBuiltInDemo: true)
        let card = RecommendedAlbumCard(
            id: "roll-1",
            title: "周一傍晚",
            subtitle: "6 张 · 17:20–17:45",
            badgeLabel: "暖白画报 · 6 张",
            coverLocalIdentifier: "c1",
            previewLocalIdentifiers: ["c1"],
            assetLocalIdentifiers: ["c1"],
            totalClusterPhotoCount: 6,
            favoriteCount: 1,
            earliestCreationDate: sampleDate,
            latestCreationDate: sampleDate.addingTimeInterval(1500),
            previewDNA: dna,
            localAvailableSampleCount: 6,
            sampleCount: 6
        )
        let compactMeta = card.compactFilmCanisterMeta(calendar: cal)
        XCTAssertEqual(compactMeta, "6 张 · 17:20")
        XCTAssertFalse(compactMeta.contains("EXP"))
        XCTAssertLessThanOrEqual(compactMeta.count, 16)

        // 2. Scan all UI Swift files to lock Phase 2C redlines:
        //    - 0 hardcoded Color(hex: "#...") outside DarkroomTheme.swift
        //    - 0 fractional font sizes (e.g. 13.5pt / 15.5pt)
        //    - 0 legacy .navigationTitle( in secondary sheets (unified FolioSheetHeader)
        let uiDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/FolioZeroKit/UI")
        let files = try FileManager.default.contentsOfDirectory(at: uiDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)

        let fractionalFontRegex = try NSRegularExpression(pattern: #"size:\s*[0-9]+\.[0-9]+"#)
        let hardcodedHexRegex = try NSRegularExpression(pattern: #"Color\(hex:\s*\""#)

        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            let name = file.lastPathComponent

            XCTAssertEqual(
                fractionalFontRegex.numberOfMatches(in: source, range: range),
                0,
                "Phase 2C: \(name) must not contain fractional font sizes outside the 6-tier FolioType scale"
            )
            XCTAssertFalse(
                source.contains(".navigationTitle("),
                "Phase 2C: \(name) must use FolioSheetHeader instead of fragmented system .navigationTitle"
            )
            if name != "DarkroomTheme.swift" {
                XCTAssertEqual(
                    hardcodedHexRegex.numberOfMatches(in: source, range: range),
                    0,
                    "Phase 2C: \(name) must use DarkroomPalette semantic tokens instead of hardcoded Color(hex:)"
                )
            }
        }
    }

    private func samplePixelRGB(in image: CGImage, x: Int, y: Int) -> (r: Double, g: Double, b: Double) {
        let w = image.width
        let h = image.height
        let cx = max(0, min(w - 1, x))
        let cy = max(0, min(h - 1, y))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0, 0, 0)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let idx = (cy * w + cx) * 4
        return (Double(pixels[idx]) / 255.0, Double(pixels[idx + 1]) / 255.0, Double(pixels[idx + 2]) / 255.0)
    }
}
