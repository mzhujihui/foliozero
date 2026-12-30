import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class Q2Q3Q4MotionAndCacheTests: XCTestCase {
    private func makeSyntheticCGImage(width: Int = 900, height: Int = 1200) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "Q2Q3Q4MotionAndCacheTests", code: 1)
        }
        ctx.setFillColor(red: 0.42, green: 0.48, blue: 0.54, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func makeDeckOutputs(count: Int = 6, pack: FolioStylePack = .warmCotton) throws -> [RealPhotoArtboardOutput] {
        let cg = try makeSyntheticCGImage()
        let frames: [SemanticFrame] = (0..<count).map { idx in
            SemanticFrame(
                assetToken: "asset://q2q4/frame_\(idx)",
                aspectRatio: idx == 2 ? 1.5 : 0.75,
                orientation: idx == 2 ? .landscape : .portrait,
                aestheticsScore: 0.84,
                sharpnessScore: 0.86,
                sceneCategory: .daylight,
                semanticTags: ["street"],
                dominantPalette: ["#7A6A58", "#D9A066", "#2B2622"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
                clusterId: "cluster_q2q4",
                relativeStopLabel: "0.0 EV",
                capturedTimeBucket: "afternoon"
            )
        }
        let snap = FolioSnapshot(
            tripId: "q2q4_trip",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: pack)
        )
        return try XCTUnwrap(RealPhotoArtboardEngine.buildDeckOutputs(from: snap, imageProvider: { _ in cg }))
    }

    private func makeStrictAudits(for count: Int) -> [Int: DeckPageRenderAudit] {
        var audits: [Int: DeckPageRenderAudit] = [:]
        for idx in 0..<count {
            audits[idx] = DeckPageRenderAudit(
                pageIndex: idx,
                strictPassed: true,
                fallbackUsed: false,
                missingImage: false,
                unresolvedCount: 0,
                hasRenderedImage: true
            )
        }
        return audits
    }

    // MARK: 1. Q2 Scheme A: Top-Bar Visible Modes, Long-Form Menu Switch & Honest Photo-Count Boundaries

    func testQ2PublishModePolicyPrimaryBarLongFormVisibilityAndPhotoCountBoundaries() {
        // Primary bar strictly exposes 3 direct-touch modes; 长图 stays in top-right `⋯`
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.visibleTopBarModes(for: .artboardPoster),
            [.artboardPoster, .xiaohongshuCarousel, .momentsGrid]
        )
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.visibleTopBarModes(for: .xiaohongshuCarousel),
            [.artboardPoster, .xiaohongshuCarousel, .momentsGrid]
        )
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.visibleTopBarModes(for: .momentsGrid),
            [.artboardPoster, .xiaohongshuCarousel, .momentsGrid]
        )

        // When actively viewing 长图, top bar surfaces active 长图 alongside 1-tap return targets
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.visibleTopBarModes(for: .longFormZine),
            [.artboardPoster, .xiaohongshuCarousel, .momentsGrid, .longFormZine]
        )

        // <3 photos tapping 多页刊 must return an honest receipt hint instead of silently degrading
        let multiBlocked = FolioPublishModeSwitchPolicy.evaluateSwitch(
            to: .xiaohongshuCarousel,
            currentMode: .artboardPoster,
            eligiblePhotoCount: 2,
            hasCuratedDeck: false
        )
        if case .blockedWithHint(let hint) = multiBlocked {
            XCTAssertTrue(hint.contains("3"), "Multi-page hint must state the 3-photo requirement: \(hint)")
            XCTAssertTrue(hint.contains("2"), "Multi-page hint must state current photo count: \(hint)")
        } else {
            XCTFail("Expected <3 photos tapping 多页刊 to return blockedWithHint, got \(multiBlocked)")
        }
        XCTAssertTrue(
            FolioPublishModeSwitchPolicy.isModeBelowThreshold(
                .xiaohongshuCarousel,
                currentMode: .artboardPoster,
                eligiblePhotoCount: 2
            )
        )

        // Curated deck or >=3 photos (including 3-4 photo mini-books!) allows 多页刊
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.evaluateSwitch(
                to: .xiaohongshuCarousel,
                currentMode: .artboardPoster,
                eligiblePhotoCount: 3,
                hasCuratedDeck: false
            ),
            .allow
        )
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.evaluateSwitch(
                to: .xiaohongshuCarousel,
                currentMode: .artboardPoster,
                eligiblePhotoCount: 5,
                hasCuratedDeck: false
            ),
            .allow
        )
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.evaluateSwitch(
                to: .xiaohongshuCarousel,
                currentMode: .artboardPoster,
                eligiblePhotoCount: 3,
                hasCuratedDeck: true
            ),
            .allow
        )

        // 1 photo tapping 九宫格 or 长图 returns honest receipt hint; >=2 photos allows both
        let gridBlocked = FolioPublishModeSwitchPolicy.evaluateSwitch(
            to: .momentsGrid,
            currentMode: .artboardPoster,
            eligiblePhotoCount: 1
        )
        if case .blockedWithHint(let hint) = gridBlocked {
            XCTAssertTrue(hint.contains("2"), "Grid hint must state 2-photo minimum: \(hint)")
        } else {
            XCTFail("Expected 1 photo tapping 九宫格 to return blockedWithHint")
        }

        let zineBlocked = FolioPublishModeSwitchPolicy.evaluateSwitch(
            to: .longFormZine,
            currentMode: .artboardPoster,
            eligiblePhotoCount: 1
        )
        if case .blockedWithHint(let hint) = zineBlocked {
            XCTAssertTrue(hint.contains("2"), "Long-form hint must state 2-photo minimum: \(hint)")
        } else {
            XCTFail("Expected 1 photo tapping 长图 to return blockedWithHint")
        }

        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.evaluateSwitch(
                to: .momentsGrid,
                currentMode: .artboardPoster,
                eligiblePhotoCount: 2
            ),
            .allow
        )
        XCTAssertEqual(
            FolioPublishModeSwitchPolicy.evaluateSwitch(
                to: .longFormZine,
                currentMode: .artboardPoster,
                eligiblePhotoCount: 2
            ),
            .allow
        )

        // 0 photos blocks any switch cleanly
        if case .blockedWithHint = FolioPublishModeSwitchPolicy.evaluateSwitch(
            to: .momentsGrid,
            currentMode: .artboardPoster,
            eligiblePhotoCount: 0
        ) {
            // pass
        } else {
            XCTFail("Expected 0 photos to block switching with hint")
        }
    }

    // MARK: 2. Q2 + Q4: Parent-Lifted Cache Reuse & Double-Buffered Atomic Swap (Zero Clear During Re-render)

    func testDoubleBufferNeverClearsCommittedPagesDuringRefreshAndReusesCacheAcrossModeSwitches() throws {
        let outputsA = try makeDeckOutputs(count: 6, pack: .warmCotton)
        let outputsB = try makeDeckOutputs(count: 6, pack: .darkroomNoir)
        let imagesA = Dictionary(uniqueKeysWithValues: (0..<outputsA.count).map { ($0, "imgA_\($0)") })
        let imagesB = Dictionary(uniqueKeysWithValues: (0..<outputsB.count).map { ($0, "imgB_\($0)") })

        var buffer = DeckStageDoubleBuffer<String>()
        let sigA = "offline|proj_1|r1|fg1|warmCotton"
        let idA = "layout_id_A_r1_fg1"
        let sigB = "offline|proj_1|r2|fg1|darkroomNoir"
        let idB = "layout_id_B_r2_fg1"

        // Cold start -> commit generation A atomically
        let genA = buffer.beginBackgroundRender(projectId: "proj_1", signature: sigA)
        XCTAssertTrue(buffer.isRefreshingInBackground)
        XCTAssertFalse(buffer.hasCommittedDeck)
        XCTAssertTrue(
            buffer.commitAtomically(
                projectId: "proj_1",
                signature: sigA,
                layoutIdentity: idA,
                fontGeneration: 1,
                generation: genA,
                pack: .warmCotton,
                outputs: outputsA,
                images: imagesA,
                reports: [:],
                audits: makeStrictAudits(for: outputsA.count),
                failedIndices: []
            )
        )
        buffer.lastActiveSlideIndex = 2

        // Mode switch round-trip (多页刊 -> 画报 -> 九宫格 -> 长图 -> 多页刊):
        // Parent buffer stays intact -> instant cache hit with zero re-render and preserved slide index!
        XCTAssertTrue(buffer.shouldReuseCommitted(projectId: "proj_1", signature: sigA, layoutIdentity: idA, fontGeneration: 1))
        XCTAssertTrue(buffer.cancelInFlightIfMatchingCommitted(projectId: "proj_1", signature: sigA, layoutIdentity: idA, fontGeneration: 1))
        XCTAssertEqual(buffer.committedPageCount, outputsA.count)
        XCTAssertEqual(buffer.verifiedCommittedPageCount(forProjectId: "proj_1", expectedLayoutIdentity: idA, expectedFontGeneration: 1), outputsA.count)
        XCTAssertEqual(buffer.lastActiveSlideIndex, 2)
        XCTAssertTrue(
            buffer.canOpenSeamlessFlip(
                isFramingPhoto: false,
                expectedProjectId: "proj_1",
                expectedSignature: sigA,
                expectedLayoutIdentity: idA,
                expectedFontGeneration: 1
            )
        )

        // Style pack change / Contact Sheet hero pin triggers generation B:
        // Front buffer MUST NOT be cleared while B renders in background!
        let genB = buffer.beginBackgroundRender(projectId: "proj_1", signature: sigB)
        XCTAssertTrue(buffer.isRefreshingInBackground)
        XCTAssertTrue(buffer.hasCommittedDeck, "Starting re-render must NEVER clear committed front-buffer outputs")
        XCTAssertEqual(buffer.committedOutputs.count, outputsA.count)
        XCTAssertEqual(buffer.committedImages[0], "imgA_0", "Previous page image must remain visible until atomic swap")
        XCTAssertNil(
            buffer.verifiedCommittedPageCount(forProjectId: "proj_1", expectedLayoutIdentity: idB, expectedFontGeneration: 1),
            "Must NOT report old committed page count while background refresh for new identity is in flight"
        )
        XCTAssertFalse(
            buffer.canOpenSeamlessFlip(
                isFramingPhoto: false,
                expectedProjectId: "proj_1",
                expectedSignature: sigB,
                expectedLayoutIdentity: idB,
                expectedFontGeneration: 1
            ),
            "Must block opening stale flip snapshot while new generation is refreshing"
        )

        // Stale genA late callback must be rejected
        XCTAssertFalse(
            buffer.commitAtomically(
                projectId: "proj_1",
                signature: sigA,
                layoutIdentity: idA,
                fontGeneration: 1,
                generation: genA,
                pack: .warmCotton,
                outputs: outputsA,
                images: imagesA,
                reports: [:],
                audits: makeStrictAudits(for: outputsA.count),
                failedIndices: []
            )
        )

        // Generation B completes -> single atomic swap updates all pages at once
        XCTAssertTrue(
            buffer.commitAtomically(
                projectId: "proj_1",
                signature: sigB,
                layoutIdentity: idB,
                fontGeneration: 1,
                generation: genB,
                pack: .darkroomNoir,
                outputs: outputsB,
                images: imagesB,
                reports: [:],
                audits: makeStrictAudits(for: outputsB.count),
                failedIndices: []
            )
        )
        XCTAssertFalse(buffer.isRefreshingInBackground)
        XCTAssertEqual(buffer.committedSignature, sigB)
        XCTAssertEqual(buffer.committedLayoutIdentity, idB)
        XCTAssertEqual(buffer.committedPack, .darkroomNoir)
        XCTAssertEqual(buffer.committedImages[0], "imgB_0")
        XCTAssertTrue(
            buffer.canOpenSeamlessFlip(
                isFramingPhoto: false,
                expectedProjectId: "proj_1",
                expectedSignature: sigB,
                expectedLayoutIdentity: idB,
                expectedFontGeneration: 1
            )
        )

        // Rapid B -> C(partial) -> B immediately cancels C and restores committed B with zero flash
        let sigC = "offline|proj_1|r3|fg1|silverScope"
        _ = buffer.beginBackgroundRender(projectId: "proj_1", signature: sigC)
        XCTAssertTrue(buffer.isRefreshingInBackground)
        XCTAssertEqual(buffer.committedImages[0], "imgB_0")
        XCTAssertTrue(buffer.cancelInFlightIfMatchingCommitted(projectId: "proj_1", signature: sigB, layoutIdentity: idB, fontGeneration: 1))
        XCTAssertFalse(buffer.isRefreshingInBackground)
        XCTAssertEqual(buffer.committedSignature, sigB)

        // Font update invalidates signature & identity WITHOUT blanking front buffer
        buffer.invalidateSignatureKeepingFrontBuffer()
        XCTAssertNil(buffer.committedSignature)
        XCTAssertNil(buffer.committedLayoutIdentity)
        XCTAssertEqual(buffer.committedImages[0], "imgB_0")

        // Switching to a different project clears buffer cleanly (zero cross-project photo leakage)
        buffer.resetForProjectSwitch(projectId: "proj_2")
        XCTAssertFalse(buffer.hasCommittedDeck)
        XCTAssertTrue(buffer.committedImages.isEmpty)
        XCTAssertEqual(buffer.lastActiveSlideIndex, 0)
    }

    // MARK: 2B. Astra R1 P1①: Poster Fallback Strictly Requires Matching Signature, Style Pack, Layout Identity & Font Generation

    func testP1PosterFallbackRequiresExactSignaturePackIdentityAndFontGeneration() throws {
        let outputs = try makeDeckOutputs(count: 6, pack: .warmCotton)
        let deckImages = Dictionary(uniqueKeysWithValues: (0..<outputs.count).map { ($0, "deck_cover_\($0)") })

        var deckBuffer = DeckStageDoubleBuffer<String>()
        let gen = deckBuffer.beginBackgroundRender(projectId: "proj_p1", signature: "deck_sig_r1")
        XCTAssertTrue(
            deckBuffer.commitAtomically(
                projectId: "proj_p1",
                signature: "deck_sig_r1",
                layoutIdentity: "deck_id_r1_fg1",
                fontGeneration: 1,
                generation: gen,
                pack: .warmCotton,
                outputs: outputs,
                images: deckImages,
                reports: [:],
                audits: makeStrictAudits(for: outputs.count),
                failedIndices: []
            )
        )

        var posterCache = DeckStagePosterCache<String>()
        posterCache.store("poster_warm_r1", forPack: .warmCotton, projectId: "proj_p1", signature: "poster_sig_r1", fontGeneration: 1)

        // Exact match returns cached poster
        XCTAssertEqual(
            posterCache.fallbackImage(
                forPack: .warmCotton,
                projectId: "proj_p1",
                expectedPosterSignature: "poster_sig_r1",
                expectedDeckLayoutIdentity: "deck_id_r1_fg1",
                fontGeneration: 1,
                deckBuffer: deckBuffer
            ),
            "poster_warm_r1"
        )

        // After culling a photo (poster signature & deck identity change to r2):
        // MUST return nil — NEVER resurface culled photo from stale poster cache OR stale deck cover!
        XCTAssertNil(
            posterCache.fallbackImage(
                forPack: .warmCotton,
                projectId: "proj_p1",
                expectedPosterSignature: "poster_sig_r2_culled",
                expectedDeckLayoutIdentity: "deck_id_r2_culled",
                fontGeneration: 1,
                deckBuffer: deckBuffer
            )
        )

        // Uncached pack (.darkroomNoir) MUST NEVER borrow .warmCotton deck cover even with matching identity!
        XCTAssertNil(
            posterCache.fallbackImage(
                forPack: .darkroomNoir,
                projectId: "proj_p1",
                expectedPosterSignature: "poster_sig_r1",
                expectedDeckLayoutIdentity: "deck_id_r1_fg1",
                fontGeneration: 1,
                deckBuffer: deckBuffer
            )
        )

        // Same pack (.warmCotton) with empty poster cache + exact matching deck identity & fontGeneration reuses deck cover
        posterCache.invalidateForFontUpdate()
        XCTAssertEqual(
            posterCache.fallbackImage(
                forPack: .warmCotton,
                projectId: "proj_p1",
                expectedPosterSignature: "poster_sig_r1",
                expectedDeckLayoutIdentity: "deck_id_r1_fg1",
                fontGeneration: 1,
                deckBuffer: deckBuffer
            ),
            "deck_cover_0"
        )

        // Font generation bump (fg1 -> fg2) blocks stale deck cover reuse immediately
        XCTAssertNil(
            posterCache.fallbackImage(
                forPack: .warmCotton,
                projectId: "proj_p1",
                expectedPosterSignature: "poster_sig_r1",
                expectedDeckLayoutIdentity: "deck_id_r1_fg1",
                fontGeneration: 2,
                deckBuffer: deckBuffer
            )
        )
    }

    // MARK: 2C. Astra R1 P1②: Missed Font Update & Photo-Addition Relayout Never Report Stale Ready/PageCount

    func testP1DeckBufferRejectsStaleFontGenerationAndStalePageCountDuringRelayout() throws {
        let outputs5 = try makeDeckOutputs(count: 5, pack: .warmCotton)
        let outputs8 = try makeDeckOutputs(count: 8, pack: .warmCotton)
        let imgs5 = Dictionary(uniqueKeysWithValues: (0..<outputs5.count).map { ($0, "p5_\($0)") })
        let imgs8 = Dictionary(uniqueKeysWithValues: (0..<outputs8.count).map { ($0, "p8_\($0)") })

        var buffer = DeckStageDoubleBuffer<String>()
        let gen1 = buffer.beginBackgroundRender(projectId: "proj_p2", signature: "sig_5_fg1")
        XCTAssertTrue(
            buffer.commitAtomically(
                projectId: "proj_p2",
                signature: "sig_5_fg1",
                layoutIdentity: "id_5_fg1",
                fontGeneration: 1,
                generation: gen1,
                pack: .warmCotton,
                outputs: outputs5,
                images: imgs5,
                reports: [:],
                audits: makeStrictAudits(for: outputs5.count),
                failedIndices: []
            )
        )

        // Font downloaded while user was away on another mode (fg 1 -> fg 2):
        // Old committed buffer MUST NOT count as reusable, flip-ready, or authoritative page count!
        XCTAssertFalse(
            buffer.shouldReuseCommitted(
                projectId: "proj_p2",
                signature: "sig_5_fg1",
                layoutIdentity: "id_5_fg1",
                fontGeneration: 2
            )
        )
        XCTAssertFalse(
            buffer.canOpenSeamlessFlip(
                isFramingPhoto: false,
                expectedProjectId: "proj_p2",
                expectedSignature: "sig_5_fg1",
                expectedLayoutIdentity: "id_5_fg1",
                expectedFontGeneration: 2
            )
        )
        XCTAssertNil(
            buffer.verifiedCommittedPageCount(
                forProjectId: "proj_p2",
                expectedLayoutIdentity: "id_5_fg1",
                expectedFontGeneration: 2
            )
        )

        // Adding photos changes layoutIdentity (id_5_fg1 -> id_8_fg1) & triggers background relayout:
        // Front buffer stays intact for zero-flash display, but Export/Caption MUST NOT get old page count!
        XCTAssertNil(
            buffer.verifiedCommittedPageCount(
                forProjectId: "proj_p2",
                expectedLayoutIdentity: "id_8_fg1",
                expectedFontGeneration: 1
            )
        )
        let gen2 = buffer.beginBackgroundRender(projectId: "proj_p2", signature: "sig_8_fg1")
        XCTAssertTrue(buffer.hasCommittedDeck, "Front buffer remains visible during photo-addition relayout")
        XCTAssertNil(
            buffer.verifiedCommittedPageCount(
                forProjectId: "proj_p2",
                expectedLayoutIdentity: "id_5_fg1",
                expectedFontGeneration: 1
            ),
            "In-flight relayout must return nil verified page count"
        )

        // Once new 8-photo deck commits atomically, verified page count and flip readiness immediately match!
        XCTAssertTrue(
            buffer.commitAtomically(
                projectId: "proj_p2",
                signature: "sig_8_fg1",
                layoutIdentity: "id_8_fg1",
                fontGeneration: 1,
                generation: gen2,
                pack: .warmCotton,
                outputs: outputs8,
                images: imgs8,
                reports: [:],
                audits: makeStrictAudits(for: outputs8.count),
                failedIndices: []
            )
        )
        XCTAssertEqual(
            buffer.verifiedCommittedPageCount(
                forProjectId: "proj_p2",
                expectedLayoutIdentity: "id_8_fg1",
                expectedFontGeneration: 1
            ),
            outputs8.count
        )
        XCTAssertTrue(
            buffer.canOpenSeamlessFlip(
                isFramingPhoto: false,
                expectedProjectId: "proj_p2",
                expectedSignature: "sig_8_fg1",
                expectedLayoutIdentity: "id_8_fg1",
                expectedFontGeneration: 1
            )
        )
    }

    // MARK: 3. Q3: First-Launch Honest Samples & Solver Fixtures Remain Healthy After Concept Gallery Removal

    func testQ3HonestFirstLaunchSamplesAndBundledSolverFixturesRemainIntact() throws {
        let samples = FolioHonestFirstLaunchSample.flagshipSamples
        XCTAssertEqual(samples.count, 4, "Fresh-install flagship sample wall must retain all 4 honest samples")
        for sample in samples {
            let snap = sample.makeSnapshot()
            let output = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap))
            XCTAssertFalse(output.includedTokens.isEmpty, "Honest sample \(sample.id) must build valid real-photo artboard")
        }

        // Bundled Resources/Artboards/scene-1..4 test fixtures remain intact for SchemeCArtboardTests
        let fixturePacks = ArtboardBuiltInLibrary.loadAllPacks()
        XCTAssertEqual(fixturePacks.count, 4, "Bundled solver fixture packs must remain intact after removing concept gallery UI")
    }

    // MARK: 4. Q4: Full-Screen Flip Deceleration Anchor Release Policy Prevents 2 -> 1 -> 2 Flicker

    func testQ4FlipDecelerationPolicyPreventsPrematureAnchorJumpBeforeMidpoint() {
        // Released at x=60pt flicking toward anchor 1 (412pt) -> MUST NOT jump HUD prematurely
        XCTAssertFalse(
            DeckFlipDecelerationPolicy.shouldPublishAnchorOnRelease(
                currentOffsetX: 60,
                targetOffsetX: 412
            )
        )
        // Released right at target offset (within 1pt tolerance) -> safe to publish immediately
        XCTAssertTrue(
            DeckFlipDecelerationPolicy.shouldPublishAnchorOnRelease(
                currentOffsetX: 411.5,
                targetOffsetX: 412.0
            )
        )
    }
}
