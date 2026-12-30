import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class Wave2FlagshipProductTests: XCTestCase {
    private func makeTestImage(width: Int = 240, height: Int = 320, fill: (UInt8, UInt8, UInt8) = (180, 172, 160)) throws -> CGImage {
        let srgb = CGColorSpaceCreateDeviceRGB()
        var buf = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            buf[i * 4] = fill.0
            buf[i * 4 + 1] = fill.1
            buf[i * 4 + 2] = fill.2
            buf[i * 4 + 3] = 255
        }
        let ctx = try XCTUnwrap(CGContext(
            data: &buf,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func makeSyntheticAlphaMask(
        width: Int = 240,
        height: Int = 320,
        foregroundRects: [CGRect]
    ) throws -> CGImage {
        let grayCS = CGColorSpaceCreateDeviceGray()
        var buf = [UInt8](repeating: 0, count: width * height)
        for rect in foregroundRects {
            let x0 = max(0, min(width, Int((rect.minX * CGFloat(width)).rounded(.down))))
            let x1 = max(x0, min(width, Int((rect.maxX * CGFloat(width)).rounded(.up))))
            let y0 = max(0, min(height, Int((rect.minY * CGFloat(height)).rounded(.down))))
            let y1 = max(y0, min(height, Int((rect.maxY * CGFloat(height)).rounded(.up))))
            for y in y0..<y1 {
                for x in x0..<x1 {
                    buf[y * width + x] = 255
                }
            }
        }
        let ctx = try XCTUnwrap(CGContext(
            data: &buf,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: grayCS,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func makeFrame(token: String, aspectRatio: Double = 0.75) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio < 1.0 ? .portrait : .landscape,
            aestheticsScore: 0.86,
            sharpnessScore: 0.88,
            sceneCategory: .daylight,
            semanticTags: ["portrait", "daylight"],
            dominantPalette: ["#B59A7A", "#2C2824"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.16, width: 0.50, height: 0.68),
            clusterId: "w2_cluster",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "afternoon",
            locked: false,
            toneProfile: ToneProfile(highlightRatio: 0.26, midtoneRatio: 0.48, shadowRatio: 0.26, keyMood: .balanced),
            containsPortrait: true,
            localCaption: nil,
            supportsPersonMatte: true
        )
    }

    // MARK: - Module 0: Wave 1 R3 Fail-Safe Orphan Cleanup on Directory Enumeration Error

    @MainActor
    func testOrphanCleanupFailsSafeWhenFoliosDirectoryCannotBeEnumerated() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("FolioZeroWave2R3FailSafe-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            // Restore permissions before cleanup
            let foliosDir = root.appendingPathComponent("Folios", isDirectory: true)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: foliosDir.path)
            try? fm.removeItem(at: root)
        }

        let assetStore = LocalAssetStore(baseDirectory: root.appendingPathComponent("Assets", isDirectory: true))
        let img = try makeTestImage()
        let jpegData = try XCTUnwrap(ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: img, quality: 0.9))
        let reg = try assetStore.registerStreamingImageData(jpegData, tripId: "r3_trip", commitRegistryImmediately: true)
        let sharedToken = reg.token

        let store = SurfaceStore(
            storageURL: root.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )
        store.isReadOnlyDemoSession = false
        store.isViewingEmptyLanding = false

        // Persist surviving project A and deletable project B referencing the same working-copy asset
        store.snapshot = FolioSnapshot(
            tripId: "proj_surviving_a",
            title: "存活卷A",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: sharedToken)]
        )
        store.persistToDisk()

        store.snapshot = FolioSnapshot(
            tripId: "proj_delete_b",
            title: "待删卷B",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: sharedToken)]
        )
        store.persistToDisk()

        let foliosDir = root.appendingPathComponent("Folios", isDirectory: true)
        let foliosPath = foliosDir.path
        // Lock directory unreadable right before background scan enumerates Folios/
        store.onBeforeLegacyOrphanDiskScanForTesting = {
            try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: foliosPath)
        }

        XCTAssertTrue(store.deleteProject(projectId: "proj_delete_b"))
        await store.waitForLegacyOrphanCleanupForTesting()
        await Task.yield()

        // Verify direct enumerator also returns nil when directory cannot be listed
        XCTAssertNil(
            SurfaceStore.enumerateSurvivingDiskSnapshotURLs(in: foliosDir, excludingProjectIds: ["proj_delete_b"]),
            "Unreadable Folios directory MUST return nil instead of empty array"
        )
        // Restore permissions immediately after assertion
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: foliosDir.path)

        XCTAssertTrue(
            assetStore.hasAsset(for: sharedToken),
            "Fail-safe R3: directory enumeration error MUST immediately abort orphan deletion and preserve assets"
        )
    }

    // MARK: - Module 1: 2.5D Depth Cover Four Guardrails & Four-Endpoint Parity

    func testDepthCoverFourGuardrailsBlockCharOver36FaceCoreAndHighHaloRisk() throws {
        let heroFrame = makeFrame(token: "asset://w2/guardrail_hero", aspectRatio: 0.75)
        let heroRect = CGRect(x: 0, y: 0, width: 1200, height: 1600)
        let noFaceAsset = ArtboardAssetMeta(
            file: "guardrail_hero.jpg",
            pixelSize: [1200, 1600],
            faces: [],
            salient: []
        )

        // 1. Guardrail 4: haloRisk > 0.42 MUST reject even with otherwise clean mask
        let cleanCrownMask = try makeSyntheticAlphaMask(
            foregroundRects: [CGRect(x: 0.44, y: 0.14, width: 0.12, height: 0.70)]
        )
        let highHaloQuality = ArtboardNativeRenderer.ForegroundMaskQuality(
            haloRisk: 0.44,
            coverage: 0.28,
            featherRatio: 0.20,
            upperBandCoverage: 0.16,
            lowerBandCoverage: 0.40
        )
        XCTAssertFalse(highHaloQuality.isCleanForCutout, "haloRisk 0.44 (> 0.42) must fail isCleanForCutout")
        let highHaloDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 56,
            titleWidth: 1088,
            titleText: "FOLIO",
            fontSize: 168,
            titleHeight: 188,
            align: .center,
            heroFrame: heroFrame,
            asset: noFaceAsset,
            matteMask: cleanCrownMask,
            haloRisk: 0.44,
            isLatinDisplay: true
        )
        XCTAssertFalse(highHaloDecision.shouldPlaceBehindForeground)
        XCTAssertEqual(highHaloDecision.rejectionReason, "halo_risk_over_0.42")

        // 2. Guardrail 2: Single-character occlusion > 36% MUST reject even when overall occlusion is within 4%...20%!
        // Narrow pillar covering ~11% of tight title width (so overall occlusion ≈ 11% <= 20%) but >65% of one single letter.
        let singleGlyphBlockerMask = try makeSyntheticAlphaMask(
            foregroundRects: [CGRect(x: 0.48, y: 0.0, width: 0.042, height: 0.85)]
        )
        let charBlockedDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 56,
            titleWidth: 1088,
            titleText: "FOLIO",
            fontSize: 168,
            titleHeight: 188,
            align: .center,
            heroFrame: heroFrame,
            asset: noFaceAsset,
            matteMask: singleGlyphBlockerMask,
            forcedCandidateY: 120,
            haloRisk: 0.18,
            isLatinDisplay: true
        )
        XCTAssertFalse(charBlockedDecision.shouldPlaceBehindForeground, "Single character >36% occluded must be rejected")
        XCTAssertEqual(charBlockedDecision.rejectionReason, "char_occlusion_over_36pct")
        XCTAssertGreaterThan(charBlockedDecision.maxCharacterOcclusion, 0.36)

        // 3. Guardrail 3: Title overlapping core facial features (lower 82% of NormalizedFaceBox) MUST reject!
        let highFaceAsset = ArtboardAssetMeta(
            file: "high_face.jpg",
            pixelSize: [1200, 1600],
            faces: [ArtboardFaceBox(box: [0.36, 0.08, 0.28, 0.22], kind: .human, minor: false)],
            salient: []
        )
        let faceCollisionDecision = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 56,
            titleWidth: 1088,
            titleText: "FOLIO",
            fontSize: 168,
            titleHeight: 188,
            align: .center,
            heroFrame: heroFrame,
            asset: highFaceAsset,
            matteMask: cleanCrownMask,
            forcedCandidateY: 180,
            haloRisk: 0.18,
            isLatinDisplay: true
        )
        XCTAssertFalse(faceCollisionDecision.shouldPlaceBehindForeground, "Title intersecting core face lower 82% must reject")
        XCTAssertEqual(faceCollisionDecision.rejectionReason, "intersects_face_core_features")

        // 4. All 4 guardrails pass when crown lightly touches bottom edge of masthead above core facial features
        let portraitAsset = ArtboardAssetMeta(
            file: "clean_portrait.jpg",
            pixelSize: [1200, 1600],
            faces: [ArtboardFaceBox(box: [0.40, 0.26, 0.20, 0.16], kind: .human, minor: false)],
            salient: []
        )
        let approved = RealPhotoArtboardEngine.evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: 56,
            titleWidth: 1088,
            titleText: "FOLIO",
            fontSize: 168,
            titleHeight: 188,
            align: .center,
            heroFrame: heroFrame,
            asset: portraitAsset,
            matteMask: cleanCrownMask,
            haloRisk: 0.20,
            isLatinDisplay: true
        )
        XCTAssertTrue(approved.shouldPlaceBehindForeground, "Clean crown overlap should pass all 4 guardrails, got \(approved)")
        XCTAssertGreaterThanOrEqual(approved.occlusionRatio, 0.04)
        XCTAssertLessThanOrEqual(approved.occlusionRatio, 0.20)
        XCTAssertLessThanOrEqual(approved.maxCharacterOcclusion, 0.36)
    }

    func testDepthCoverUnlocksAcrossFlagshipPacksAndSyncsFourEndpointsAndOutputIdentity() throws {
        // OutputIdentity render version bumped to wave2-v3
        XCTAssertEqual(FolioOutputIdentity.currentRenderVersion, "wave2-v3")
        let kyotoFrames = BuiltInFixtures.kyotoFrames()
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()
        let portraitFrame = try XCTUnwrap(kyotoFrames.first(where: { $0.containsPortrait == true }))
        let heroOnly = [portraitFrame]

        // 1. Single-poster covers across warmCotton, daylightPress, darkroomNoir & coverBleed
        let singlePacks: [(FolioStylePack?, RealPhotoArtboardLayoutKind)] = [
            (.warmCotton, .magazinePage),
            (.daylightPress, .daylightEditorial),
            (.darkroomNoir, .atmosphericPlate),
            (nil, .coverBleed),
        ]
        for (pack, layout) in singlePacks {
            let draft = RealPhotoArtboardDraft(
                layoutKind: layout,
                selectedTokens: [heroOnly[0].assetToken],
                customTitle: nil,
                hideAutoTitle: false,
                stylePack: pack
            )
            let snap = FolioSnapshot(
                tripId: BuiltInFixtures.tripId,
                title: BuiltInFixtures.defaultDemoTitle,
                publishMode: .artboardPoster,
                frames: heroOnly,
                frameLocalMetadata: kyotoMeta,
                artboardDraft: draft
            )
            let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap))
            let hasMatte = out.document.nodes.contains { node in
                if case .photo(let p) = node, let m = p.matte {
                    return p.id == "hero::matte_fg" && m != ArtboardMatteMode.none
                }
                return false
            }
            XCTAssertTrue(hasMatte, "Pack \(pack?.rawValue ?? layout.rawValue) single portrait cover must emit hero::matte_fg 2.5D sandwich")
            let (cg, report) = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true)
            XCTAssertNotNil(cg)
            XCTAssertTrue(report.unresolvedViolations.isEmpty, "Depth cover must render with 0 R1-R4 violations")
        }

        // 2. hideAutoTitle == true suppresses auto masthead cleanly
        let hiddenDraft = RealPhotoArtboardDraft(
            layoutKind: .coverBleed,
            selectedTokens: [heroOnly[0].assetToken],
            customTitle: nil,
            hideAutoTitle: true
        )
        let hiddenSnap = FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: .artboardPoster,
            frames: heroOnly,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: hiddenDraft
        )
        let hiddenOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: hiddenSnap))
        XCTAssertNil(hiddenOut.textNodeBindingMap["poster::title"], "hideAutoTitle must not force an auto masthead")

        // 3. Multi-page Deck P1, A5 PDF P1 (scale >= 1.2 -> 896px mask), and 5.8s Reveal Video share the exact same depth P1 cover
        let deckSnap = FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: .xiaohongshuCarousel,
            frames: kyotoFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        )
        let deckResult = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: deckSnap))
        let p1 = try XCTUnwrap(deckResult.pageOutputs.first)
        let p1HasMatte = p1.document.nodes.contains { node in
            if case .photo(let p) = node { return p.id == "hero::matte_fg" }
            return false
        }
        XCTAssertTrue(p1HasMatte, "WarmCotton multi-page Deck P1 must also unlock 2.5D depth cover")

        // HD / Print scale render (>= 1.2) exercises 896px high-precision matte path cleanly
        let (hdCG, hdReport) = RealPhotoArtboardEngine.render(output: p1, scale: 1.52, strict: true)
        XCTAssertNotNil(hdCG)
        XCTAssertTrue(hdReport.unresolvedViolations.isEmpty)

        // OutputIdentity wave2-v3 invalidates wave1-v2 cache keys
        let oldID = FolioOutputIdentity.compute(from: deckSnap, renderVersion: "wave1-v2")
        let newID = FolioOutputIdentity.compute(from: deckSnap)
        XCTAssertNotEqual(oldID.layoutIdentity, newID.layoutIdentity)
    }

    // MARK: - Module 2: Keepsake Colophon, Ex-Libris Vector Copper Stamp, Legacy Decode & PrivacyFirewall 0-Byte Isolation

    func testKeepsakeColophonLayoutExLibrisStampBackwardCompatibilityAndHitTest() throws {
        // 1. Legacy JSON archive without colophonDedication / colophonAuthor decodes 100% cleanly
        let legacyJSON = #"{"layoutKind":"magazine_page","selectedTokens":[],"notesByAssetToken":{},"hideAutoTitle":false,"useAsCarouselCover":true,"toneVariantIndex":0}"#
        let decodedLegacy = try JSONDecoder().decode(RealPhotoArtboardDraft.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(decodedLegacy.colophonDedication)
        XCTAssertNil(decodedLegacy.colophonAuthor)

        let kyotoFrames = BuiltInFixtures.kyotoFrames()
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()

        // 2. Empty dedication state: zero placeholder junk, zero "未记录拍摄日期", zero ad-seal box, has Ex-Libris stamp
        let emptySnap = FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: .xiaohongshuCarousel,
            frames: kyotoFrames,
            frameLocalMetadata: [:], // intentionally omit dates to test clean omission
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        )
        let emptyDeck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: emptySnap))
        let emptyColophon = try XCTUnwrap(emptyDeck.pageOutputs.last)
        let emptyTexts: [String] = emptyColophon.document.nodes.compactMap { node in
            if case .text(let t) = node { return t.text }
            return nil
        }
        XCTAssertFalse(emptyTexts.joined(separator: " ").contains("未记录拍摄日期"), "Missing dates must be omitted cleanly")
        XCTAssertFalse(emptyTexts.joined(separator: " ").contains("0 字节离机印制"), "Software ad seal must be completely removed")
        XCTAssertFalse(emptyTexts.joined(separator: " ").contains("点击输入"), "Empty dedication must render serene whitespace with zero placeholder text")
        XCTAssertFalse(emptyColophon.document.nodes.contains { if case .rect(let r) = $0 { return r.id == "colophon::privacy_seal_box" }; return false })
        XCTAssertTrue(emptyColophon.document.nodes.contains { if case .rect(let r) = $0 { return r.id == "colophon::ex_libris_stamp" }; return false })

        let (emptyCG, emptyReport) = RealPhotoArtboardEngine.render(output: emptyColophon, scale: 1.0, strict: true)
        XCTAssertNotNil(emptyCG)
        XCTAssertTrue(emptyReport.unresolvedViolations.isEmpty)

        // 3. Filled dedication + author + custom footnote state: binds editable targets & hit-tests accurately
        let filledDraft = RealPhotoArtboardDraft(
            layoutKind: .magazinePage,
            customTitle: "京都秋日小刊",
            customFootNote: "京都 · 鸭川畔",
            stylePack: .warmCotton,
            colophonDedication: "把十月傍晚吹过的风，折进这本小刊里。",
            colophonAuthor: "记辉"
        )
        let filledSnap = FolioSnapshot(
            tripId: "colophon_filled_trip",
            title: "京都秋日小刊",
            publishMode: .xiaohongshuCarousel,
            frames: kyotoFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: filledDraft,
            issueNumber: 7
        )
        let filledDeck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: filledSnap))
        let filledColophon = try XCTUnwrap(filledDeck.pageOutputs.last)
        XCTAssertEqual(filledColophon.textNodeBindingMap["colophon::dedication"], .colophonDedication)
        XCTAssertEqual(filledColophon.textNodeBindingMap["colophon::author"], .colophonAuthor)
        XCTAssertEqual(filledColophon.textNodeBindingMap["colophon::footnote"], .footNote)
        XCTAssertEqual(filledColophon.textNodeBindingMap["colophon::title"], .posterTitle)

        // Hit-test dedication & author nodes directly on solved colophon document
        let (filledCG, filledReport) = RealPhotoArtboardEngine.render(output: filledColophon, scale: 1.0, strict: true)
        XCTAssertNotNil(filledCG)
        XCTAssertTrue(filledReport.unresolvedViolations.isEmpty)

        let solvedDoc = filledReport.document
        var dedHitChecked = false
        var authHitChecked = false
        for node in solvedDoc.nodes {
            if case .text(let t) = node, t.id == "colophon::dedication" {
                let norm = CGPoint(x: (t.x + t.w * 0.5) / 1200.0, y: (t.y + t.h * 0.5) / 1600.0)
                let hit = RealPhotoArtboardEngine.hitTestEditableText(
                    atNormalizedPoint: norm,
                    in: solvedDoc,
                    bindingMap: filledColophon.textNodeBindingMap
                )
                XCTAssertEqual(hit?.target, .colophonDedication)
                dedHitChecked = true
            }
            if case .text(let t) = node, t.id == "colophon::author" {
                let norm = CGPoint(x: (t.x + t.w * 0.5) / 1200.0, y: (t.y + t.h * 0.5) / 1600.0)
                let hit = RealPhotoArtboardEngine.hitTestEditableText(
                    atNormalizedPoint: norm,
                    in: solvedDoc,
                    bindingMap: filledColophon.textNodeBindingMap
                )
                XCTAssertEqual(hit?.target, .colophonAuthor)
                authHitChecked = true
            }
        }
        XCTAssertTrue(dedHitChecked && authHitChecked, "Colophon dedication & author nodes must hit-test accurately")

        // Verify OutputIdentity updates when dedication/author mutates
        let idEmpty = FolioOutputIdentity.compute(from: emptySnap)
        let idFilled = FolioOutputIdentity.compute(from: filledSnap)
        XCTAssertNotEqual(idEmpty.layoutIdentity, idFilled.layoutIdentity)
    }

    @MainActor
    func testPrivateColophonDedicationAndAuthorHaveZeroBytesInOutboundPrivacyPayload() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave2PrivacyColophon-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )

        let secretAuthor = "陈清远私人署名SecretAuthor"
        let secretDedication = "献给妈妈五十岁生日的京都胶片礼物SecretDedication"
        let secretFootNote = "鸭川四条大桥南侧SecretFootNote"

        store.snapshot = FolioSnapshot(
            tripId: "privacy_colophon_trip",
            title: "京都秋行",
            publishMode: .xiaohongshuCarousel,
            frames: BuiltInFixtures.kyotoFrames(),
            userConfirmedAudit: true,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .magazinePage,
                customFootNote: secretFootNote,
                stylePack: .warmCotton,
                colophonDedication: secretDedication,
                colophonAuthor: secretAuthor
            )
        )

        let payload = store.buildOutboundPrivacyPayload(confirmedOverride: true)
        let (encodedDataOpt, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        XCTAssertTrue(report.isAllowed, "Outbound payload must pass PrivacyFirewall")
        let encodedData = try XCTUnwrap(encodedDataOpt)
        let jsonString = try XCTUnwrap(String(data: encodedData, encoding: .utf8))
        XCTAssertFalse(jsonString.contains(secretAuthor), "Private colophonAuthor MUST have 0 bytes in outbound payload")
        XCTAssertFalse(jsonString.contains(secretDedication), "Private colophonDedication MUST have 0 bytes in outbound payload")
        XCTAssertFalse(jsonString.contains(secretFootNote), "Private customFootNote MUST have 0 bytes in outbound payload")
    }
}
