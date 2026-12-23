import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class RealPhotoArtboardPlanCTests: XCTestCase {
    private func makeTempDir(_ suffix: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroPlanC-\(suffix)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticJPEG(width: Int, height: Int, r: CGFloat, g: CGFloat, b: CGFloat) throws -> Data {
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
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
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
        for (r, g, b, w, h) in colors {
            batch.append((try makeSyntheticJPEG(width: w, height: h, r: r, g: g, b: b), "jpg"))
        }

        await store.importStreamingPhotoBatch(items: batch, createNewProject: true)

        // Fresh real-photo import MUST default to 「画报」(.artboardPoster)
        XCTAssertEqual(store.snapshot.publishMode, .artboardPoster, "Fresh real-photo import should land on 「画报」 tab")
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
        XCTAssertEqual(petRoute.recommendedLayout, .petJournal)

        var foodA = makeRealFrame(token: "asset://scene/food1", aspectRatio: 0.75, palette: ["#C95A3C", "#2A1F1A"])
        foodA.sceneCategory = .indoor
        foodA.ambientKeywords = ["菜单", "手冲咖啡"]
        let diningMeta: [String: FrameLocalMetadata] = [
            "asset://scene/food1": FrameLocalMetadata(
                classifiedTags: [ClassifiedSceneTag(identifier: "cuisine", confidence: 0.90)]
            ),
        ]
        let diningRoute = RealPhotoArtboardEngine.detectScene(frames: [foodA], localMetadata: diningMeta)
        XCTAssertEqual(diningRoute.kind, .dining)
        XCTAssertEqual(diningRoute.recommendedLayout, .diningReceipt)

        // Snapshot with nil artboardDraft automatically resolves to scene-recommended layout
        let autoDiningSnap = FolioSnapshot(
            tripId: "auto_dining_route",
            publishMode: .artboardPoster,
            frames: [foodA],
            frameLocalMetadata: diningMeta
        )
        XCTAssertEqual(autoDiningSnap.resolvedArtboardDraft().layoutKind, .diningReceipt)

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
        XCTAssertEqual(outingRoute.recommendedLayout, .outingTicket)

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
                layoutKind: .diningReceipt,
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
}
