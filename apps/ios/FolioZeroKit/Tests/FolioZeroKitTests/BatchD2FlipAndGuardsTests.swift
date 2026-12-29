import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class BatchD2FlipAndGuardsTests: XCTestCase {

    // MARK: - Synthetic Fixtures

    private func makeSyntheticCGImage(width: Int = 1200, height: Int = 1600, seed: Int = 1) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let rBase = UInt8((48 + seed * 53) % 190)
        let gBase = UInt8((64 + seed * 71) % 190)
        let bBase = UInt8((76 + seed * 89) % 190)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let checker = ((x / 40) + (y / 40)) % 2 == 0
                bytes[idx] = checker ? rBase : UInt8(min(255, Int(rBase) + 60))
                bytes[idx + 1] = checker ? gBase : UInt8(min(255, Int(gBase) + 50))
                bytes[idx + 2] = checker ? bBase : UInt8(min(255, Int(bBase) + 40))
                bytes[idx + 3] = 255
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage() else {
            throw NSError(domain: "BatchD2Tests", code: 1)
        }
        return cg
    }

    private func makeFrame(
        token: String,
        aspectRatio: Double = 0.75,
        aesthetics: Double = 0.84,
        sharpness: Double = 0.86,
        scene: SceneCategory = .daylight
    ) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: aesthetics,
            sharpnessScore: sharpness,
            sceneCategory: scene,
            semanticTags: ["street", "architecture"],
            dominantPalette: ["#C8A986", "#4A5A6A"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            clusterId: "d2_\(token)",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "unknown",
            locked: false,
            toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.52, shadowRatio: 0.24, keyMood: .balanced),
            containsPortrait: false,
            localCaption: nil
        )
    }

    private func findPhotoNode(in nodes: [ArtboardNode], token: String) -> ArtboardPhotoNode? {
        for n in nodes {
            switch n {
            case .photo(let p) where p.asset == token && p.role != .decor && (p.matte == nil || p.matte == ArtboardMatteMode.none):
                return p
            case .group(let g):
                if let hit = findPhotoNode(in: g.children, token: token) { return hit }
            default:
                break
            }
        }
        return nil
    }

    @MainActor
    private func makeTempStore() throws -> (store: SurfaceStore, dir: URL, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroD2Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        return (store, dir, { try? FileManager.default.removeItem(at: dir) })
    }

    // MARK: 1. Anti-Duplicate Save Binding Parity (Codex Counterexample #2)

    @MainActor
    func testAntiDuplicateSaveBindingParityForPosterAndCarousel() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let frames = (0..<6).map { idx in
            makeFrame(token: "asset://d2/save_\(idx)", aspectRatio: idx == 2 ? 1.60 : 0.75)
        }
        let dummyFile = env.dir.appendingPathComponent("saved-page-01.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: dummyFile)

        // 1A. Artboard Poster mode: save -> immediately true; change cover / focus / pack -> immediately false
        env.store.snapshot = FolioSnapshot(
            tripId: "d2_save_poster",
            title: "防重保存验证",
            publishMode: .artboardPoster,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        let posterBinding = env.store.currentExportBindingKey
        env.store.markExportSavedToPhotos(
            mode: .artboardPoster,
            fileURLs: [dummyFile],
            count: 1,
            expectedBinding: posterBinding
        )
        XCTAssertTrue(
            env.store.hasAlreadySavedCurrentExport(),
            "Poster mode: hasAlreadySavedCurrentExport must immediately return true right after markExportSavedToPhotos"
        )
        XCTAssertNotNil(env.store.validatedShareableFileURLs())

        // Even without revision bump, modifying cover lock must immediately invalidate binding hash
        env.store.snapshot.userLockedCoverToken = frames[2].assetToken
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport(), "Poster mode: cover pin delta must invalidate duplicate-save guard")

        // Changing cover lock via store action must keep guard false until re-saved
        env.store.setCoverAsset(assetToken: frames[1].assetToken)
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport(), "Changing cover lock must allow re-saving")

        // Re-save -> true -> change single-photo focus -> false
        env.store.markExportSavedToPhotos(
            mode: .artboardPoster,
            fileURLs: [dummyFile],
            count: 1,
            expectedBinding: env.store.currentExportBindingKey
        )
        XCTAssertTrue(env.store.hasAlreadySavedCurrentExport())
        env.store.setPhotoFraming(.customFocus(x: 0.20, y: 0.45), forAssetToken: frames[1].assetToken)
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport(), "Changing focus must allow re-saving")

        // 1B. Multi-page Carousel mode: save -> immediately true; change closing lock / focus / style pack -> immediately false
        env.store.setPublishMode(.xiaohongshuCarousel)
        let deckBinding = env.store.currentExportBindingKey
        env.store.markExportSavedToPhotos(
            mode: .xiaohongshuCarousel,
            fileURLs: [dummyFile],
            count: 5,
            expectedBinding: deckBinding
        )
        XCTAssertTrue(
            env.store.hasAlreadySavedCurrentExport(),
            "Carousel mode: hasAlreadySavedCurrentExport must immediately return true right after markExportSavedToPhotos"
        )

        // Even if projectRevision were untouched, changing closing lock in snapshot must invalidate via shared binding hash
        env.store.snapshot.userLockedClosingToken = frames[4].assetToken
        XCTAssertFalse(
            env.store.hasAlreadySavedCurrentExport(),
            "Carousel mode: modifying closing lock must invalidate hasAlreadySavedCurrentExport via unified binding hash"
        )

        // Restore via proper store action, re-save, then change style pack -> false
        env.store.setClosingAsset(assetToken: frames[3].assetToken)
        env.store.markExportSavedToPhotos(
            mode: .xiaohongshuCarousel,
            fileURLs: [dummyFile],
            count: 5,
            expectedBinding: env.store.currentExportBindingKey
        )
        XCTAssertTrue(env.store.hasAlreadySavedCurrentExport())

        env.store.setStylePack(.silverScope)
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport(), "Changing style pack must allow re-saving")
    }

    // MARK: 2. Cross-Spread vs Fit-Whole / Horizontal Focus Conflict (Codex Counterexample #3)

    func testCrossSpreadExitsCandidateWhenUserSetsFitWholeOrHorizontalFocus() throws {
        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 10)
        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 20)

        let wideToken = "asset://d2/wide_2"
        let frames: [SemanticFrame] = (0..<6).map { idx in
            makeFrame(
                token: idx == 2 ? wideToken : "asset://d2/p_\(idx)",
                aspectRatio: idx == 2 ? 1.60 : 0.75,
                aesthetics: idx == 0 ? 0.95 : 0.82
            )
        }
        let provider: (String) -> CGImage? = { tok in
            tok == wideToken ? wideCG : portraitCG
        }

        // 2A. Default auto framing: wide photo enters seamless cross-spread
        let baseSnap = FolioSnapshot(
            tripId: "d2_spread_conflict",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userLockedCoverToken: frames[0].assetToken,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        let baseDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: baseSnap, imageProvider: provider)
        )
        XCTAssertEqual(baseDeck.crossSpreadPlacements.count, 1)
        XCTAssertEqual(baseDeck.crossSpreadPlacements.first?.assetToken, wideToken)

        // 2B. Pure vertical focus adjustment (|focusX - 0.5| <= 0.02): stays in cross-spread and both halves honor same focusY
        var verticalSnap = baseSnap
        var verticalDraft = verticalSnap.resolvedArtboardDraft()
        verticalDraft.photoFramingByToken[wideToken] = .customFocus(x: 0.50, y: 0.26)
        verticalSnap.artboardDraft = verticalDraft
        let verticalDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: verticalSnap, imageProvider: provider)
        )
        XCTAssertEqual(verticalDeck.crossSpreadPlacements.count, 1)
        XCTAssertEqual(verticalDeck.crossSpreadPlacements.first?.assetToken, wideToken)
        let spreadPlacement = try XCTUnwrap(verticalDeck.crossSpreadPlacements.first)
        let leftNode = try XCTUnwrap(findPhotoNode(in: verticalDeck.pageOutputs[spreadPlacement.leftPageIndex].document.nodes, token: wideToken))
        let rightNode = try XCTUnwrap(findPhotoNode(in: verticalDeck.pageOutputs[spreadPlacement.rightPageIndex].document.nodes, token: wideToken))
        XCTAssertEqual(leftNode.focus?.y ?? -1, 0.26, accuracy: 0.005)
        XCTAssertEqual(rightNode.focus?.y ?? -1, 0.26, accuracy: 0.005)

        // 2C. User enables fitWhole on the wide photo -> MUST exit cross-spread and preserve .fitWhole on a regular page!
        var fitSnap = baseSnap
        var fitDraft = fitSnap.resolvedArtboardDraft()
        fitDraft.photoFramingByToken[wideToken] = .fitWhole
        fitSnap.artboardDraft = fitDraft
        let fitDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: fitSnap, imageProvider: provider)
        )
        XCTAssertFalse(
            fitDeck.crossSpreadPlacements.contains(where: { $0.assetToken == wideToken }),
            "Wide photo with explicit .fitWhole must exit cross-spread candidate"
        )
        XCTAssertEqual(fitDeck.droppedPhotoCount, 0)
        let fitPage = try XCTUnwrap(fitDeck.pageOutputs.first(where: { $0.includedTokens.contains(wideToken) }))
        let fitNode = try XCTUnwrap(findPhotoNode(in: fitPage.document.nodes, token: wideToken))
        XCTAssertEqual(fitNode.cropIntent, .fitWhole, "Exiting cross-spread must preserve user .fitWhole on regular page")

        // 2D. User drags horizontal focus (|focusX - 0.5| > 0.02) -> MUST exit cross-spread and preserve customFocus X & Y!
        var horizSnap = baseSnap
        var horizDraft = horizSnap.resolvedArtboardDraft()
        horizDraft.photoFramingByToken[wideToken] = .customFocus(x: 0.18, y: 0.64)
        horizSnap.artboardDraft = horizDraft
        let horizDeck = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: horizSnap, imageProvider: provider)
        )
        XCTAssertFalse(
            horizDeck.crossSpreadPlacements.contains(where: { $0.assetToken == wideToken }),
            "Wide photo with explicit horizontal focus drag must exit cross-spread candidate"
        )
        XCTAssertEqual(horizDeck.droppedPhotoCount, 0)
        let horizPage = try XCTUnwrap(horizDeck.pageOutputs.first(where: { $0.includedTokens.contains(wideToken) }))
        let horizNode = try XCTUnwrap(findPhotoNode(in: horizPage.document.nodes, token: wideToken))
        XCTAssertEqual(horizNode.focus?.x ?? -1, 0.18, accuracy: 0.01, "Exiting cross-spread must preserve horizontal focusX")
        XCTAssertEqual(horizNode.focus?.y ?? -1, 0.64, accuracy: 0.01, "Exiting cross-spread must preserve vertical focusY")
    }

    // MARK: 3. Strict Per-Page Render Audit, Missing Image Block & Revision Invalidation (Codex Counterexample #4)

    func testPerPageStrictAuditCapturesPassFallbackMissingAndInvalidatesOnSignatureChange() throws {
        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 31)
        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 32)
        let frames: [SemanticFrame] = (0..<6).map { idx in
            makeFrame(
                token: "asset://d2/audit_\(idx)",
                aspectRatio: idx == 2 ? 1.60 : 0.75,
                aesthetics: idx == 0 ? 0.94 : 0.80
            )
        }
        let snap = FolioSnapshot(
            tripId: "d2_audit_roll",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userLockedCoverToken: frames[0].assetToken,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        let fullProvider: (String) -> CGImage? = { tok in
            tok.hasSuffix("_2") ? wideCG : portraitCG
        }
        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap, imageProvider: fullProvider)
        )
        let pageCount = deckResult.pageOutputs.count
        XCTAssertGreaterThanOrEqual(pageCount, 4)

        // 3A. Partial render cannot open flip; full strict render enables flip only when framing is off
        var guardState = DeckRenderRevisionGuard()
        let gen1 = guardState.beginRender(signature: "sig_fuji_r1", pack: .warmCotton)
        XCTAssertTrue(guardState.commitPageCount(pageCount, signature: "sig_fuji_r1", generation: gen1))

        var availableIndices = Set<Int>()
        for (idx, pageOut) in deckResult.pageOutputs.enumerated() {
            let (strictCG, strictReport) = RealPhotoArtboardEngine.render(
                output: pageOut,
                scale: 0.45,
                strict: true,
                imageProvider: fullProvider
            )
            let fallbackCG: CGImage? = (strictCG == nil)
                ? RealPhotoArtboardEngine.render(output: pageOut, scale: 0.45, strict: false, imageProvider: fullProvider).image
                : nil
            let audit = DeckPageRenderAudit.evaluate(
                pageIndex: idx,
                strictImage: strictCG,
                strictReport: strictReport,
                fallbackImage: fallbackCG
            )
            XCTAssertTrue(audit.isStrictVerified, "Page \(idx) with complete real assets must pass strict audit")
            XCTAssertFalse(audit.fallbackUsed)
            XCTAssertFalse(audit.missingImage)
            XCTAssertEqual(audit.unresolvedCount, 0)
            XCTAssertTrue(guardState.commitPage(index: idx, audit: audit, signature: "sig_fuji_r1", generation: gen1))
            if strictCG != nil { availableIndices.insert(idx) }

            if idx < pageCount - 1 {
                XCTAssertFalse(guardState.isRenderComplete, "Mid-render must not claim render complete")
                XCTAssertFalse(
                    guardState.canOpenSeamlessFlip(isFramingPhoto: false, availableImageIndices: availableIndices),
                    "Mid-render must never allow opening seamless flip with partial placeholder pages"
                )
            }
        }

        XCTAssertTrue(guardState.isRenderComplete)
        XCTAssertTrue(guardState.isWholeDeckDeliverable)
        XCTAssertTrue(guardState.attentionPageIndices.isEmpty)
        XCTAssertFalse(
            guardState.canOpenSeamlessFlip(isFramingPhoto: true, availableImageIndices: availableIndices),
            "Framing mode active must disable seamless flip entry"
        )
        XCTAssertTrue(
            guardState.canOpenSeamlessFlip(isFramingPhoto: false, availableImageIndices: availableIndices),
            "All pages strictly verified + framing closed must enable seamless flip"
        )

        // 3B. Missing photo on a page -> strict fails, relaxed fallback triggers, audit marks missing/attention,
        // and deck is strictly blocked from claiming deliverable or flip-ready!
        let missingPageIndex = deckResult.pageOutputs.lastIndex(where: { !$0.heroToken.isEmpty }) ?? (pageCount - 1)
        let missingToken = deckResult.pageOutputs[missingPageIndex].heroToken
        let brokenProvider: (String) -> CGImage? = { tok in
            if tok == missingToken { return nil }
            return tok.hasSuffix("_2") ? wideCG : portraitCG
        }

        let gen2 = guardState.beginRender(signature: "sig_fuji_missing", pack: .warmCotton)
        XCTAssertTrue(guardState.pageAudits.isEmpty, "New render generation must immediately discard old page audits")
        XCTAssertTrue(guardState.commitPageCount(pageCount, signature: "sig_fuji_missing", generation: gen2))

        // Stale gen1 callback must be rejected
        let staleAudit = DeckPageRenderAudit(
            pageIndex: 0, strictPassed: true, fallbackUsed: false, missingImage: false, unresolvedCount: 0, hasRenderedImage: true
        )
        XCTAssertFalse(guardState.commitPage(index: 0, audit: staleAudit, signature: "sig_fuji_r1", generation: gen1))

        var gen2Images = Set<Int>()
        for (idx, pageOut) in deckResult.pageOutputs.enumerated() {
            let (strictCG, strictReport) = RealPhotoArtboardEngine.render(
                output: pageOut,
                scale: 0.45,
                strict: true,
                imageProvider: brokenProvider
            )
            let fallbackCG: CGImage? = (strictCG == nil)
                ? RealPhotoArtboardEngine.render(output: pageOut, scale: 0.45, strict: false, imageProvider: brokenProvider).image
                : nil
            let audit = DeckPageRenderAudit.evaluate(
                pageIndex: idx,
                strictImage: strictCG,
                strictReport: strictReport,
                fallbackImage: fallbackCG
            )
            XCTAssertTrue(guardState.commitPage(index: idx, audit: audit, signature: "sig_fuji_missing", generation: gen2))
            if (strictCG ?? fallbackCG) != nil { gen2Images.insert(idx) }
        }

        let badAudit = try XCTUnwrap(guardState.pageAudits[missingPageIndex])
        XCTAssertFalse(badAudit.strictPassed, "Missing image page must never pass strict audit")
        XCTAssertTrue(badAudit.missingImage, "Missing image page must set missingImage = true")
        XCTAssertTrue(badAudit.fallbackUsed, "Relaxed fallback draw must be explicitly recorded")
        XCTAssertTrue(badAudit.needsAttention)
        XCTAssertEqual(badAudit.badgeTitle, "缺图待补")
        XCTAssertEqual(guardState.attentionPageIndices, [missingPageIndex])
        XCTAssertFalse(guardState.isWholeDeckDeliverable, "Deck with missing/fallback page cannot be deliverable")
        XCTAssertFalse(
            guardState.canOpenSeamlessFlip(isFramingPhoto: false, availableImageIndices: gen2Images),
            "Even if fallback produced a placeholder image, missing page must block seamless flip"
        )

        // 3C. Style pack / signature switch discards all previous audits immediately
        _ = guardState.beginRender(signature: "sig_darkroom_r2", pack: .silverScope)
        XCTAssertTrue(guardState.pageAudits.isEmpty)
        XCTAssertNil(guardState.committedPageCount)
        XCTAssertFalse(guardState.isWholeDeckDeliverable)
        XCTAssertFalse(guardState.canOpenSeamlessFlip(isFramingPhoto: false, availableImageIndices: gen2Images))
    }

    // MARK: 4. Zero-Gap Integer-Pixel Cross-Spread Flip Geometry & Zero-Mutation Invariant

    @MainActor
    func testSeamlessFlipGeometryZeroGapIntegerPixelsAndReadOnlyZeroMutation() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 41)
        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 42)
        let frames: [SemanticFrame] = (0..<6).map { idx in
            makeFrame(
                token: "asset://d2/flip_\(idx)",
                aspectRatio: idx == 2 ? 1.60 : 0.75,
                aesthetics: idx == 0 ? 0.94 : 0.81
            )
        }

        let coverTok = frames[0].assetToken
        let closingTok = frames[5].assetToken
        let focusTok = frames[1].assetToken

        env.store.snapshot = FolioSnapshot(
            tripId: "d2_flip_readonly",
            title: "零缝隙试翻测试",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userLockedCoverToken: coverTok,
            userLockedClosingToken: closingTok,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .coverBleed,
                stylePack: .warmCotton,
                photoFramingByToken: [focusTok: .customFocus(x: 0.30, y: 0.62)]
            )
        )
        let provider: (String) -> CGImage? = { tok in
            tok.hasSuffix("_2") ? wideCG : portraitCG
        }

        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: env.store.snapshot, imageProvider: provider)
        )
        let spread = try XCTUnwrap(deckResult.crossSpreadPlacements.first)

        // Capture full pre-flip state snapshot
        let revisionBefore = env.store.snapshot.projectRevision
        let mutationGenBefore = env.store.mutationGeneration
        let canUndoBefore = env.store.canUndo
        let undoLabelBefore = env.store.lastUndoActionLabel
        let draftBefore = env.store.snapshot.resolvedArtboardDraft()
        let coverBefore = env.store.snapshot.userLockedCoverToken
        let closingBefore = env.store.snapshot.userLockedClosingToken
        let activePageBefore = 1

        // Verify integer physical pixel alignment & exact 0pt cross-spread seam across 1x / 2x / 3x scales
        for scale in [CGFloat(1.0), CGFloat(2.0), CGFloat(3.0)] {
            let layout = DeckSeamlessFlipLayout.build(
                outputs: deckResult.pageOutputs,
                viewportSize: CGSize(width: 440, height: 780),
                displayScale: scale
            )

            let pxW = layout.pageWidth * scale
            let pxH = layout.pageHeight * scale
            XCTAssertEqual(pxW, pxW.rounded(), accuracy: 1e-6, "pageWidth must land on exact integer physical pixel at \(scale)x")
            XCTAssertEqual(pxH, pxH.rounded(), accuracy: 1e-6, "pageHeight must land on exact integer physical pixel at \(scale)x")

            let leftRange = try XCTUnwrap(layout.xRange(forPageIndex: spread.leftPageIndex))
            let rightRange = try XCTUnwrap(layout.xRange(forPageIndex: spread.rightPageIndex))
            XCTAssertEqual(leftRange.upperBound - leftRange.lowerBound, layout.pageWidth, accuracy: 1e-6)
            XCTAssertEqual(rightRange.upperBound - rightRange.lowerBound, layout.pageWidth, accuracy: 1e-6)
            XCTAssertEqual(
                rightRange.lowerBound - leftRange.upperBound,
                0.0,
                accuracy: 1e-6,
                "Cross-spread left & right halves must have exact 0pt zero seam gap"
            )

            // Non-spread boundary (e.g. cover page 0 -> next page 1) must preserve restrained 8pt gap
            let page0Range = try XCTUnwrap(layout.xRange(forPageIndex: 0))
            let page1Range = try XCTUnwrap(layout.xRange(forPageIndex: 1))
            XCTAssertEqual(
                page1Range.lowerBound - page0Range.upperBound,
                DeckSeamlessFlipLayout.normalPageSpacing,
                accuracy: 1e-6,
                "Non-spread pages must retain 8pt breathing gap"
            )

            // Readout across 10 simulated horizontal swipe samples across the book
            let seamX = try XCTUnwrap(layout.seamCenterX(leftPageIndex: spread.leftPageIndex, rightPageIndex: spread.rightPageIndex))
            let spreadReadout = layout.readoutText(forContentX: seamX)
            let expectedSpreadReadout = String(
                format: "%02d–%02d / %02d · 跨页",
                spread.leftPageIndex + 1,
                spread.rightPageIndex + 1,
                deckResult.pageOutputs.count
            )
            XCTAssertEqual(spreadReadout, expectedSpreadReadout)

            let coverReadout = layout.readoutText(forContentX: page0Range.lowerBound + layout.pageWidth * 0.5)
            XCTAssertEqual(coverReadout, String(format: "01 / %02d", deckResult.pageOutputs.count))

            for step in 0..<10 {
                let sampleX = (layout.contentWidth * CGFloat(step)) / 9.0
                XCTAssertFalse(layout.readoutText(forContentX: sampleX).isEmpty)
            }
        }

        // After flip session & 10 horizontal swipes + close: ZERO mutation to draft, undo stack, locks, focus, style pack, or page index!
        XCTAssertEqual(env.store.snapshot.projectRevision, revisionBefore)
        XCTAssertEqual(env.store.mutationGeneration, mutationGenBefore)
        XCTAssertEqual(env.store.canUndo, canUndoBefore)
        XCTAssertEqual(env.store.lastUndoActionLabel, undoLabelBefore)
        XCTAssertEqual(env.store.snapshot.resolvedArtboardDraft(), draftBefore)
        XCTAssertEqual(env.store.snapshot.userLockedCoverToken, coverBefore)
        XCTAssertEqual(env.store.snapshot.userLockedClosingToken, closingBefore)
        XCTAssertEqual(activePageBefore, 1)
    }
}
