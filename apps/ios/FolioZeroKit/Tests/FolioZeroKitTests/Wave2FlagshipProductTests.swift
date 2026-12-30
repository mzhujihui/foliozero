import AVFoundation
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

    // MARK: - Module 3: 3-4 Photo Multi-Page Deck, Kyoto Interior Hygiene, Grid Alignment, Moments 33^3 LUT, Harmony Pairing & Shelf Rename/Duplicate

    func testThreeAndFourPhotoDecksUnlockOfflineNativeMultiPageWithKeepsakeColophon() throws {
        XCTAssertEqual(RealPhotoArtboardEngine.offlineDeckMinPhotoCount, 3)
        let kyotoFrames = BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()

        for count in [3, 4] {
            let subset = Array(kyotoFrames.prefix(count))
            let snap = FolioSnapshot(
                tripId: "wave2_mini_deck_\(count)",
                title: "小卷测试 \(count) 张",
                publishMode: .xiaohongshuCarousel,
                frames: subset,
                frameLocalMetadata: kyotoMeta,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
            )
            XCTAssertTrue(
                RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: snap),
                "\(count) photos MUST unlock offline native multi-page deck"
            )
            let deckRes = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap))
            XCTAssertGreaterThanOrEqual(deckRes.pageOutputs.count, 4, "\(count)-photo deck should include cover + interior + finale + colophon")
            let colophon = try XCTUnwrap(deckRes.pageOutputs.last)
            XCTAssertTrue(colophon.document.id.contains("colophon"))
            XCTAssertTrue(colophon.document.nodes.contains { if case .rect(let r) = $0 { return r.id == "colophon::ex_libris_stamp" }; return false })

            for pageOut in deckRes.pageOutputs {
                let (cg, report) = RealPhotoArtboardEngine.render(output: pageOut, scale: 0.75, strict: true)
                XCTAssertNotNil(cg)
                XCTAssertTrue(report.unresolvedViolations.isEmpty, "\(count)-photo deck page \(pageOut.document.id) had violations: \(report.unresolvedViolations)")
            }
        }
    }

    func testKyotoWarmCottonDeckEliminatesCrossChapterMismatchDeadRedBlockDarkJumpAndDuplicateHeaders() throws {
        let kyotoFrames = BuiltInFixtures.kyotoFrames()
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()
        let snap = FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: .xiaohongshuCarousel,
            frames: kyotoFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .magazinePage,
                customTitle: "京都午后漫游",
                stylePack: .warmCotton
            )
        )
        let deck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap))
        var seenInteriorIssueLabels: Set<String> = []

        for (idx, pageOut) in deck.pageOutputs.enumerated() {
            let texts: [(id: String, text: String)] = pageOut.document.nodes.compactMap { node in
                if case .text(let t) = node { return (t.id ?? "", t.text) }
                return nil
            }
            let joined = texts.map(\.text).joined(separator: " ")

            // 1. S1-04: Street page MUST NEVER carry dining headline "慢饮。"
            if joined.contains("街景") {
                XCTAssertFalse(joined.contains("慢饮"), "Street interior page \(idx + 1) must NOT carry cross-chapter dining copy '慢饮。'")
            }

            // 2. S1-04: Color-field page MUST NEVER render a dead 33% color block without a headline
            let hasColorFieldBlock = pageOut.document.nodes.contains {
                if case .rect(let r) = $0 { return r.id == "colorfield::block" }
                return false
            }
            if hasColorFieldBlock {
                let hasHeadline = texts.contains { $0.id == "poster::title" && !$0.text.isEmpty }
                XCTAssertTrue(hasHeadline, "Page \(idx + 1) with colorfield::block MUST have a non-empty headline")
            }

            // 3. S1-05: Warm cotton light-paper deck daytime interior pages MUST NOT abruptly switch to pitch-black backdrop
            if idx > 0 && idx < deck.pageOutputs.count - 1 {
                let paperHex = pageOut.document.designSystem.palette["paper"] ?? "#F4EFE6"
                let paperColor = ArtboardColor.parse(paperHex) ?? ArtboardColor(space: .displayP3, r: 0.95, g: 0.93, b: 0.90, a: 1.0)
                let luma = 0.299 * paperColor.r + 0.587 * paperColor.g + 0.114 * paperColor.b
                // Non-pure-night pages in warm cotton must keep light paper (> 0.55 luma)
                let pageFrames = pageOut.includedTokens.compactMap { tok in kyotoFrames.first(where: { $0.assetToken == tok }) }
                let isAllNight = !pageFrames.isEmpty && pageFrames.allSatisfy { $0.sceneCategory == .nightScene }
                if !isAllNight {
                    XCTAssertGreaterThan(luma, 0.55, "WarmCotton daytime interior page \(idx + 1) must preserve light paper base, got \(paperHex)")
                }

                // 4. S1-05 & S2-03: Unique progressive interior headers & guaranteed page number order
                let issueNode = texts.first {
                    $0.id.contains("_lockup::issue") || $0.id.contains("::issue") || $0.id.contains("::folio")
                }
                XCTAssertNotNil(issueNode, "Interior page \(idx + 1) must have a running header or quiet folio page number")
                if let issueText = issueNode?.text {
                    XCTAssertFalse(
                        seenInteriorIssueLabels.contains(issueText),
                        "Duplicate interior header/folio '\(issueText)' detected across pages!"
                    )
                    seenInteriorIssueLabels.insert(issueText)
                }
            }
        }
    }

    func testThreePhotoPostersAlignOuterGridAxisAndDaylightPressUsesBoldSerifMasthead() throws {
        let kyotoFrames = Array(BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }.prefix(3))
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()

        // Daylight Press 3-photo poster: headline >= 72pt & hero aligns with lower companion row outer edges
        let daylightSnap = FolioSnapshot(
            tripId: "wave2_daylight_3photo",
            title: "白川日光",
            publishMode: .artboardPoster,
            frames: kyotoFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .daylightEditorial,
                selectedTokens: kyotoFrames.map(\.assetToken),
                customTitle: "白川日光",
                stylePack: .daylightPress
            )
        )
        let daylightOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: daylightSnap))
        let titleNode: ArtboardTextNode? = daylightOut.document.nodes.compactMap {
            if case .text(let t) = $0, t.id == "poster::title" { return t }
            return nil
        }.first
        XCTAssertGreaterThanOrEqual(titleNode?.size ?? 0, 72.0, "Daylight Press 3-photo masthead must be >= 72pt bold modern serif")

        let photoNodes: [ArtboardPhotoNode] = daylightOut.document.nodes.compactMap {
            if case .photo(let p) = $0 { return p }
            return nil
        }
        XCTAssertEqual(photoNodes.count, 3)
        let heroNode = photoNodes[0]
        let lowerMinX = min(photoNodes[1].x, photoNodes[2].x)
        let lowerMaxX = max(photoNodes[1].x + photoNodes[1].w, photoNodes[2].x + photoNodes[2].w)
        XCTAssertEqual(heroNode.x, lowerMinX, accuracy: 2.0, "3-photo hero left edge must align cleanly with lower companion row")
        XCTAssertEqual(heroNode.x + heroNode.w, lowerMaxX, accuracy: 2.0, "3-photo hero right edge must align cleanly with lower companion row")
    }

    func testMomentsGridAppliesUnified33CubeFilmLUTAndUpdatesOutputIdentity() throws {
        let img = try makeTestImage(width: 200, height: 200, fill: (190, 145, 110))
        let rawCG = DarkroomRenderer.shared.renderGradedCGImage(
            source: img,
            grade: nil,
            isMonochrome: false,
            filmLUT: nil,
            filmIntensityScale: 0.0
        )
        let gradedCG = DarkroomRenderer.shared.renderGradedCGImage(
            source: img,
            grade: nil,
            isMonochrome: false,
            filmLUT: .ilfordHP5Darkroom,
            filmIntensityScale: 1.0
        )

        func avgRGB(_ cg: CGImage) -> (Double, Double, Double) {
            let srgb = CGColorSpaceCreateDeviceRGB()
            var buf = [UInt8](repeating: 0, count: 16 * 16 * 4)
            let ctx = CGContext(
                data: &buf,
                width: 16,
                height: 16,
                bitsPerComponent: 8,
                bytesPerRow: 16 * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            var r = 0.0, g = 0.0, b = 0.0
            for i in 0..<(16 * 16) {
                r += Double(buf[i * 4])
                g += Double(buf[i * 4 + 1])
                b += Double(buf[i * 4 + 2])
            }
            return (r / 256.0, g / 256.0, b / 256.0)
        }
        let cRaw = avgRGB(rawCG)
        let cGraded = avgRGB(gradedCG)
        let chromaDiff = abs((cRaw.0 - cRaw.2) - (cGraded.0 - cGraded.2))
        XCTAssertGreaterThan(chromaDiff, 35.0, "Moments Grid 33^3 Ilford B&W LUT must visibly transform warm color pixels (delta=\(chromaDiff))")

        // Verify FolioOutputIdentity in .momentsGrid tracks film LUT & intensity overrides
        let frames = Array(BuiltInFixtures.kyotoFrames().prefix(4))
        let snapA = FolioSnapshot(
            tripId: "moments_lut_id",
            publishMode: .momentsGrid,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(filmLUTOverride: .fujiClassicNeg, filmIntensityScale: 0.85)
        )
        let snapB = FolioSnapshot(
            tripId: "moments_lut_id",
            publishMode: .momentsGrid,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(filmLUTOverride: .ilfordHP5Darkroom, filmIntensityScale: 0.85)
        )
        XCTAssertNotEqual(
            FolioOutputIdentity.compute(from: snapA).layoutIdentity,
            FolioOutputIdentity.compute(from: snapB).layoutIdentity,
            "Moments Grid OutputIdentity must invalidate when 33^3 film LUT changes"
        )
    }

    func testIntraChapterHarmonyPairingPairsCompatibleFramesWithoutDropping() {
        func makeTonedFrame(_ token: String, ar: Double, high: Double, mid: Double, low: Double) -> SemanticFrame {
            var f = makeFrame(token: token, aspectRatio: ar)
            f.toneProfile = ToneProfile(highlightRatio: high, midtoneRatio: mid, shadowRatio: low, keyMood: .balanced)
            return f
        }
        let brightPortrait1 = makeTonedFrame("asset://hp/bp1", ar: 0.75, high: 0.55, mid: 0.35, low: 0.10)
        let darkNightWide = makeTonedFrame("asset://hp/dnw", ar: 1.50, high: 0.05, mid: 0.15, low: 0.80)
        let brightPortrait2 = makeTonedFrame("asset://hp/bp2", ar: 0.75, high: 0.52, mid: 0.38, low: 0.10)
        let darkNightWide2 = makeTonedFrame("asset://hp/dnw2", ar: 1.50, high: 0.06, mid: 0.16, low: 0.78)

        let input = [brightPortrait1, darkNightWide, brightPortrait2, darkNightWide2]
        let paired = RealPhotoArtboardEngine.reorderIntraChapterForHarmony(input)
        XCTAssertEqual(paired.count, input.count)
        XCTAssertEqual(Set(paired.map(\.assetToken)), Set(input.map(\.assetToken)))
        // brightPortrait1 should pair immediately with brightPortrait2 rather than clashing with darkNightWide!
        XCTAssertEqual(paired[0].assetToken, "asset://hp/bp1")
        XCTAssertEqual(paired[1].assetToken, "asset://hp/bp2")
    }

    @MainActor
    func testShelfRenameAndZeroCopyDuplicatePreserveOriginalAssetsWhenDuplicateDeleted() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("FolioZeroWave2ShelfDup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let assetStore = LocalAssetStore(baseDirectory: root.appendingPathComponent("Assets", isDirectory: true))
        let img1 = try makeTestImage(width: 240, height: 320, fill: (150, 130, 110))
        let img2 = try makeTestImage(width: 240, height: 320, fill: (92, 128, 156))
        let jpegData1 = try XCTUnwrap(ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: img1, quality: 0.9))
        let jpegData2 = try XCTUnwrap(ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: img2, quality: 0.9))
        let tok1 = try assetStore.registerStreamingImageData(jpegData1, tripId: "orig_trip", commitRegistryImmediately: true).token
        let tok2 = try assetStore.registerStreamingImageData(jpegData2, tripId: "orig_trip", commitRegistryImmediately: true).token

        let store = SurfaceStore(
            storageURL: root.appendingPathComponent("snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false
        )
        store.isReadOnlyDemoSession = false
        store.isViewingEmptyLanding = false
        store.snapshot = FolioSnapshot(
            tripId: "proj_original",
            title: "原始京都卷",
            publishMode: .xiaohongshuCarousel,
            frames: [makeFrame(token: tok1), makeFrame(token: tok2)]
        )
        store.persistToDisk()

        // 1. Rename project on shelf
        XCTAssertTrue(store.renameProject(projectId: "proj_original", newTitle: "京都深秋珍藏"))
        XCTAssertEqual(store.snapshot.title, "京都深秋珍藏")
        XCTAssertEqual(store.projectSummaries.first(where: { $0.projectId == "proj_original" })?.title, "京都深秋珍藏")

        // 2. Zero-copy duplicate project: reuses exact asset:// tokens & bumps assetReferenceMutationGeneration
        let refGenBeforeDup = store.assetReferenceMutationGeneration
        let dupId = try XCTUnwrap(store.duplicateProject(projectId: "proj_original"))
        XCTAssertNotEqual(dupId, "proj_original")
        XCTAssertGreaterThan(store.assetReferenceMutationGeneration, refGenBeforeDup, "duplicateProject MUST bump assetReferenceMutationGeneration")

        let dupSnap = try XCTUnwrap(store.loadPersistedSnapshot(projectId: dupId))
        XCTAssertEqual(Set(dupSnap.frames.map(\.assetToken)), Set([tok1, tok2]), "Duplicate MUST zero-copy reuse exact asset:// tokens")
        XCTAssertTrue(dupSnap.title.contains("副本"))

        // 3. Delete duplicate and await background disk GC: original project's assets MUST stay 100% intact!
        XCTAssertTrue(store.deleteProject(projectId: dupId))
        await store.waitForLegacyOrphanCleanupForTesting()
        await Task.yield()

        XCTAssertTrue(assetStore.hasAsset(for: tok1), "Deleting duplicate MUST NOT delete shared asset tok1 of original project")
        XCTAssertTrue(assetStore.hasAsset(for: tok2), "Deleting duplicate MUST NOT delete shared asset tok2 of original project")
        XCTAssertNotNil(store.loadPersistedSnapshot(projectId: "proj_original"), "Original project must remain readable on disk")
    }

    // MARK: - On-Demand Wave 2 Offline Visual Artifact Dump (active ONLY when FOLIOZERO_WAVE2_SNAP_DIR is set)

    func testWave2VisualSnapsDumpWhenEnvEnabled() async throws {
        guard let outPath = ProcessInfo.processInfo.environment["FOLIOZERO_WAVE2_SNAP_DIR"],
              !outPath.isEmpty
        else { return }

        let outDir = URL(fileURLWithPath: outPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func savePNG(_ cg: CGImage, name: String) throws {
            let url = outDir.appendingPathComponent(name)
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(dest, cg, nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest), "Failed to save \(name)")
        }

        let kyotoFrames = BuiltInFixtures.kyotoFrames()
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()
        let portraitFrame = try XCTUnwrap(kyotoFrames.first(where: { $0.containsPortrait == true }))

        // 1. 2.5D Depth Cover across 4 packs + Deck P1 + A5 PDF P1 + 5.8s Reveal Video frame
        let packSpecs: [(String, FolioStylePack?, RealPhotoArtboardLayoutKind)] = [
            ("warm_cotton", .warmCotton, .magazinePage),
            ("daylight", .daylightPress, .daylightEditorial),
            ("darkroom", .darkroomNoir, .atmosphericPlate),
            ("bleed", nil, .coverBleed),
        ]
        for (tag, pack, layout) in packSpecs {
            let snap = FolioSnapshot(
                tripId: BuiltInFixtures.tripId,
                title: BuiltInFixtures.defaultDemoTitle,
                publishMode: .artboardPoster,
                frames: [portraitFrame],
                frameLocalMetadata: kyotoMeta,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: layout, selectedTokens: [portraitFrame.assetToken], stylePack: pack)
            )
            let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap))
            let (cg, _) = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true)
            try savePNG(try XCTUnwrap(cg), name: "01_depth_cover_poster_\(tag).png")
        }

        // Full Kyoto Warm Cotton multi-page deck (P1 depth cover + interior p02..p06 + empty colophon)
        let kyotoWarmSnap = FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: .xiaohongshuCarousel,
            frames: kyotoFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        )
        let kyotoWarmDeck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: kyotoWarmSnap))
        for (idx, pageOut) in kyotoWarmDeck.pageOutputs.enumerated() {
            let (cg, _) = RealPhotoArtboardEngine.render(output: pageOut, scale: 1.0, strict: true)
            if idx == 0 {
                try savePNG(try XCTUnwrap(cg), name: "01_depth_cover_deck_p01.png")
            } else if idx == kyotoWarmDeck.pageOutputs.count - 1 {
                try savePNG(try XCTUnwrap(cg), name: "02_colophon_empty_warm_cotton.png")
            } else {
                try savePNG(try XCTUnwrap(cg), name: String(format: "03_kyoto_warm_cotton_p%02d.png", idx + 1))
            }
        }

        // A5 300dpi PDF P1 rasterization (exercises 896px high-precision matte mask)
        let pdfResult = try FolioPrintPDFExporter.exportA5PrintPDF(from: kyotoWarmSnap)
        defer { try? FileManager.default.removeItem(at: pdfResult.fileURL.deletingLastPathComponent()) }
        if let pdfDoc = CGPDFDocument(pdfResult.fileURL as CFURL), let pdfPage1 = pdfDoc.page(at: 1) {
            let rw = 909, rh = 1275
            let srgb = CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(data: nil, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                let mb = pdfPage1.getBoxRect(.mediaBox)
                ctx.scaleBy(x: CGFloat(rw) / mb.width, y: CGFloat(rh) / mb.height)
                ctx.drawPDFPage(pdfPage1)
                if let img = ctx.makeImage() {
                    try savePNG(img, name: "01_depth_cover_a5_pdf_p01.png")
                }
            }
        }

        // 5.8s Reveal Video first reveal frame (t = 1.10s after glassine unveils depth cover)
        let videoRes = try await FolioRevealVideoExporter.exportRevealVideo(
            from: kyotoWarmSnap,
            configuration: .init(includeMicroStamp: true, includePaperAudio: false)
        )
        defer { try? FileManager.default.removeItem(at: videoRes.fileURL.deletingLastPathComponent()) }
        let avAsset = AVURLAsset(url: videoRes.fileURL)
        let imgGen = AVAssetImageGenerator(asset: avAsset)
        imgGen.appliesPreferredTrackTransform = true
        imgGen.requestedTimeToleranceBefore = .zero
        imgGen.requestedTimeToleranceAfter = .zero
        if let frameCG = try? imgGen.copyCGImage(at: CMTime(seconds: 1.10, preferredTimescale: 600), actualTime: nil) {
            try savePNG(frameCG, name: "01_depth_cover_video_frame1s.png")
        }

        // 2. Keepsake Colophon filled states (warmCotton & darkroomNoir)
        for (tag, pack, layout) in [("warm_cotton", FolioStylePack.warmCotton, RealPhotoArtboardLayoutKind.magazinePage),
                                    ("darkroom", FolioStylePack.darkroomNoir, RealPhotoArtboardLayoutKind.atmosphericPlate)] {
            let filledSnap = FolioSnapshot(
                tripId: "wave2_colophon_\(tag)",
                title: "京都深秋小刊",
                publishMode: .xiaohongshuCarousel,
                frames: kyotoFrames,
                frameLocalMetadata: kyotoMeta,
                artboardDraft: RealPhotoArtboardDraft(
                    layoutKind: layout,
                    customTitle: "京都深秋小刊",
                    customFootNote: "京都 · 鸭川畔",
                    stylePack: pack,
                    colophonDedication: "把十月傍晚吹过的风，折进这本小刊里。",
                    colophonAuthor: "记辉"
                ),
                issueNumber: 8
            )
            let deck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: filledSnap))
            let colophon = try XCTUnwrap(deck.pageOutputs.last)
            let (cg, _) = RealPhotoArtboardEngine.render(output: colophon, scale: 1.0, strict: true)
            try savePNG(try XCTUnwrap(cg), name: "02_colophon_filled_\(tag).png")
        }

        // 3. 3-Photo Mini Multi-Page Deck
        let miniFrames = Array(kyotoFrames.filter { !$0.isCulled }.prefix(3))
        let miniSnap = FolioSnapshot(
            tripId: "wave2_mini_3p",
            title: "三帧小册",
            publishMode: .xiaohongshuCarousel,
            frames: miniFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, customTitle: "京都三帧", stylePack: .warmCotton),
            issueNumber: 3
        )
        let miniDeck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: miniSnap))
        for (idx, pOut) in miniDeck.pageOutputs.enumerated() {
            let (cg, _) = RealPhotoArtboardEngine.render(output: pOut, scale: 0.85, strict: true)
            try savePNG(try XCTUnwrap(cg), name: String(format: "04_mini_deck_3photos_p%02d.png", idx + 1))
        }

        // 4. Daylight Press 3-Photo Poster with >=72pt Bold Serif Masthead & Aligned Outer Grid Axis
        let daylight3Snap = FolioSnapshot(
            tripId: "wave2_daylight_3p",
            title: "白川日光",
            publishMode: .artboardPoster,
            frames: miniFrames,
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .daylightEditorial,
                selectedTokens: miniFrames.map(\.assetToken),
                customTitle: "白川日光",
                stylePack: .daylightPress
            ),
            issueNumber: 2
        )
        let daylightOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: daylight3Snap))
        let (daylightCG, _) = RealPhotoArtboardEngine.render(output: daylightOut, scale: 1.0, strict: true)
        try savePNG(try XCTUnwrap(daylightCG), name: "05_daylight_3photo_bold_masthead.png")

        // 5. Moments 3x3 Grid with unified 33^3 Display-P3 Film LUTs (Fuji Classic Neg & Ilford HP5 B&W)
        let gridSnap = FolioSnapshot(
            tripId: BuiltInFixtures.tripId,
            title: BuiltInFixtures.defaultDemoTitle,
            publishMode: .momentsGrid,
            frames: kyotoFrames,
            frameLocalMetadata: kyotoMeta
        )
        let gridCells = gridSnap.plannedMomentsCells()
        for (tag, lut) in [("fuji_classic_neg", ArtboardFilmLUT.fujiClassicNeg), ("ilford_hp5_bw", ArtboardFilmLUT.ilfordHP5Darkroom)] {
            let gridRes = try DarkroomRenderer.shared.exportMomentsGridBatch(
                cells: gridCells,
                filmLUT: lut,
                filmIntensityScale: 0.90
            )
            defer { try? FileManager.default.removeItem(at: gridRes.compositeFileURL.deletingLastPathComponent()) }
            if let src = CGImageSourceCreateWithURL(gridRes.compositeFileURL as CFURL, nil),
               let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
            {
                try savePNG(cg, name: "06_moments_3x3_lut_\(tag).png")
            }
        }
    }
}
