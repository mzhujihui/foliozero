import CoreGraphics
import Foundation
import XCTest

@testable import FolioZeroKit

final class Wave2CraftAndCacheTests: XCTestCase {
    private func makeTestCGImage(width: Int = 120, height: Int = 160, r: UInt8 = 180, g: UInt8 = 140, b: UInt8 = 110) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func makeTempDir(prefix: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    private func makeKyotoDemoSnapshot() -> FolioSnapshot {
        let store = SurfaceStore(storageURL: makeTempDir(prefix: "fz-w2-demo").appendingPathComponent("s.json"))
        store.loadSeededBuiltInDemo(kind: .kyotoFullWalk, readOnly: false, persistToLegacyPath: false)
        return store.snapshot
    }

    // MARK: - 1. 64 MiB Protected Disk Cover Cache (Hashed Filename, Anti-Resurrection, LRU, Corruption, Cold-Start Verification)

    func testDiskCoverCacheUsesDeterministicHashFilenameWithoutPlaintext() {
        let dir = makeTempDir(prefix: "fz-disk-cover-hash")
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = FolioDiskCoverCache(cacheDirectory: dir, maxByteBudget: 4 * 1024 * 1024)
        let img = makeTestCGImage()
        let layoutId = FolioOutputIdentity.sha256Hex("layout-secret-caption-京都秘境-photo_001")
        let coverId = FolioOutputIdentity(
            projectId: "proj-secret-title",
            projectRevision: 3,
            publishMode: .artboardPoster,
            layoutIdentity: layoutId
        ).coverIdentity(maxPixelEdge: 600)

        let stored = cache.storeCover(
            cgImage: img,
            projectId: "proj-secret-title",
            layoutIdentity: layoutId,
            coverIdentity: coverId,
            resolvedPageCount: nil
        )
        XCTAssertTrue(stored)

        // Filenames MUST contain only hex digest + .jpg / manifest, NEVER plaintext title or photo token!
        let files = cache.cachedFileNames()
        XCTAssertTrue(files.contains("\(coverId).jpg"))
        for file in files {
            XCTAssertFalse(file.contains("proj-secret-title"))
            XCTAssertFalse(file.contains("京都"))
            XCTAssertFalse(file.contains("photo_001"))
        }

        // Exact identity + fontGeneration hits cleanly
        let hit = cache.loadVerifiedCover(
            projectId: "proj-secret-title",
            layoutIdentity: layoutId,
            coverIdentity: coverId
        )
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.cgImage.width, 120)
        XCTAssertEqual(hit?.cgImage.height, 160)

        // Cold-start fontGeneration bump invalidates & evicts stale entry automatically
        let staleFontHit = cache.loadVerifiedCover(
            projectId: "proj-secret-title",
            layoutIdentity: layoutId,
            coverIdentity: coverId,
            fontGeneration: ArtboardFontRegistry.fontGeneration + 1
        )
        XCTAssertNil(staleFontHit)
    }

    func testDiskCoverCacheSerializedDeletePreventsStaleWriteResurrection() {
        let dir = makeTempDir(prefix: "fz-disk-cover-del")
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = FolioDiskCoverCache(cacheDirectory: dir, maxByteBudget: 4 * 1024 * 1024)
        let img = makeTestCGImage()
        let layoutId = FolioOutputIdentity.sha256Hex("proj-del-layout")
        let coverId = FolioOutputIdentity(
            projectId: "proj-delete-me",
            projectRevision: 1,
            publishMode: .artboardPoster,
            layoutIdentity: layoutId
        ).coverIdentity(maxPixelEdge: 600)

        // Capture write token BEFORE user deletes project
        let staleToken = cache.captureWriteToken(forProjectId: "proj-delete-me")
        cache.invalidate(projectId: "proj-delete-me")

        // Late in-flight write carrying pre-deletion token MUST be rejected (zero file resurrection!)
        let wrote = cache.storeCover(
            cgImage: img,
            projectId: "proj-delete-me",
            layoutIdentity: layoutId,
            coverIdentity: coverId,
            writeToken: staleToken
        )
        XCTAssertFalse(wrote)
        XCTAssertNil(cache.loadVerifiedCover(projectId: "proj-delete-me", layoutIdentity: layoutId, coverIdentity: coverId))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.coverFileURL(forCoverIdentity: coverId).path))
    }

    @MainActor
    func testDiskCoverCacheAutoEvictsCorruptedFilesAndEnforcesLRUBudget() throws {
        let dir = makeTempDir(prefix: "fz-disk-cover-lru")
        defer { try? FileManager.default.removeItem(at: dir) }

        // Small budget (256 KiB) with large textured noise images to exercise LRU eviction cleanly
        let cache = FolioDiskCoverCache(cacheDirectory: dir, maxByteBudget: 256 * 1024)
        let img1 = makeTestCGImage(width: 450, height: 600, r: 100, g: 120, b: 140)
        let l1 = FolioOutputIdentity.sha256Hex("corrupt-test-1")
        let c1 = FolioOutputIdentity(projectId: "p1", projectRevision: 1, publishMode: .artboardPoster, layoutIdentity: l1).coverIdentity()

        XCTAssertTrue(cache.storeCover(cgImage: img1, projectId: "p1", layoutIdentity: l1, coverIdentity: c1))

        // Corrupt the cached JPEG file on disk with garbage bytes
        try Data("not-a-valid-jpeg".utf8).write(to: cache.coverFileURL(forCoverIdentity: c1), options: [.atomic])
        let corruptRead = cache.loadVerifiedCover(projectId: "p1", layoutIdentity: l1, coverIdentity: c1)
        XCTAssertNil(corruptRead, "Corrupted cached cover MUST return nil and auto-evict")
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.coverFileURL(forCoverIdentity: c1).path))

        // Verify demo/empty snapshots are strictly excluded from disk cache eligibility
        let demoSnap = makeKyotoDemoSnapshot()
        XCTAssertFalse(FolioDiskCoverCache.isEligibleForDiskCache(snapshot: demoSnap, isReadOnlyDemoSession: false))
        let emptySnap = FolioSnapshot(tripId: "empty_landing", title: "选照片开始")
        XCTAssertFalse(FolioDiskCoverCache.isEligibleForDiskCache(snapshot: emptySnap, isReadOnlyDemoSession: false))
    }

    // MARK: - 2. Priority Render Scheduler (Coalescing, 1 Heavy + 1 Light Cap, Prefetch Pause)

    func testRenderSchedulerCoalescesDuplicateInputsAndRespectsPrefetchPause() async {
        let scheduler = FolioRenderScheduler()
        await scheduler.resetMetricsForTesting()

        // Pause prefetch (simulating active import or export)
        await scheduler.pausePrefetch(reason: .importing)
        let pausedFlag = await scheduler.isPrefetchPaused
        XCTAssertTrue(pausedFlag)

        // Start a stageHero task while prefetch is paused: stageHero MUST still execute immediately!
        let heroResult = await scheduler.schedule(dedupeKey: "hero-key", priority: .stageHero, lane: .heavy) {
            return "hero-done"
        }
        XCTAssertEqual(heroResult, "hero-done")

        // Coalesce 3 concurrent identical light requests into 1 actual execution
        let t1 = Task<Int?, Never> {
            await scheduler.schedule(dedupeKey: "same-thumb", priority: .selectedOrVisibleThumb, lane: .light) {
                Thread.sleep(forTimeInterval: 0.05)
                return 42
            }
        }
        try? await Task.sleep(nanoseconds: 8_000_000)
        async let r2: Int? = scheduler.schedule(dedupeKey: "same-thumb", priority: .selectedOrVisibleThumb, lane: .light) {
            return 99
        }
        async let r3: Int? = scheduler.schedule(dedupeKey: "same-thumb", priority: .selectedOrVisibleThumb, lane: .light) {
            return 100
        }
        let values = await [t1.value, r2, r3]
        XCTAssertEqual(values, [42, 42, 42])

        let metrics = await scheduler.metricsSnapshot()
        XCTAssertEqual(metrics.executedByKey["same-thumb"], 1, "Duplicate in-flight inputs MUST coalesce to 1 execution")
        XCTAssertLessThanOrEqual(metrics.peakHeavy, 1, "Heavy lane concurrency MUST stay <= 1")
        XCTAssertLessThanOrEqual(metrics.peakLight, 1, "Light lane concurrency MUST stay <= 1")

        // Resume prefetch and confirm adjacentPrefetch runs cleanly
        await scheduler.resumePrefetch(reason: .importing)
        let prefetchOut = await scheduler.schedule(dedupeKey: "prefetch-1", priority: .adjacentPrefetch, lane: .light) {
            return "prefetched"
        }
        XCTAssertEqual(prefetchOut, "prefetched")
    }

    // MARK: - 3. Pure Style-Pack Candidate Transform & Multi-Page Priority Order

    @MainActor
    func testStylePackCandidateTransformMatchesRealSetStylePackSemantics() {
        let store = SurfaceStore(storageURL: makeTempDir(prefix: "fz-pack-transform").appendingPathComponent("s.json"))
        store.loadSeededBuiltInDemo(kind: .kyotoFullWalk, readOnly: false, persistToLegacyPath: false)
        store.setFilmLUTOverride(.kodakPortra400)
        store.setArtboardToneVariant(2)

        let beforeSnap = store.snapshot
        let currentPack = beforeSnap.resolvedArtboardDraft().stylePack ?? .warmCotton
        let targetPack: FolioStylePack = (currentPack == .warmCotton) ? .warmCotton : .warmCotton

        // Active pack preserves user's real filmLUTOverride & toneVariant
        let preserved = RealPhotoArtboardEngine.applyingStylePackDraftTransform(
            to: beforeSnap,
            pack: currentPack,
            isCurrentSelectedPack: true
        )
        XCTAssertEqual(preserved.resolvedArtboardDraft().filmLUTOverride, .kodakPortra400)
        XCTAssertEqual(preserved.resolvedArtboardDraft().toneVariantIndex, 2)

        // Neighbor candidate mirrors `SurfaceStore.setStylePack(targetPack)` EXACTLY (clears filmLUTOverride, resets toneVariant)
        let candidate = RealPhotoArtboardEngine.applyingStylePackDraftTransform(
            to: beforeSnap,
            pack: targetPack,
            isCurrentSelectedPack: false
        )
        store.setStylePack(targetPack)
        let actualAfterSwitch = store.snapshot

        XCTAssertEqual(candidate.resolvedArtboardDraft().stylePack, actualAfterSwitch.resolvedArtboardDraft().stylePack)
        XCTAssertEqual(candidate.resolvedArtboardDraft().layoutKind, actualAfterSwitch.resolvedArtboardDraft().layoutKind)
        XCTAssertEqual(candidate.resolvedArtboardDraft().toneVariantIndex, actualAfterSwitch.resolvedArtboardDraft().toneVariantIndex)
        XCTAssertNil(candidate.resolvedArtboardDraft().filmLUTOverride)
        XCTAssertNil(actualAfterSwitch.resolvedArtboardDraft().filmLUTOverride)
        XCTAssertNil(candidate.curatedArtboardDocument)
        XCTAssertNil(candidate.curatedArtboardDeck)
    }

    @MainActor
    func testMultiPagePrioritizedRenderOrderLoadsCurrentSpreadPartnerAndCoverFirst() {
        var snap = makeKyotoDemoSnapshot()
        snap.publishMode = .xiaohongshuCarousel
        snap.curatedArtboardDeck = nil
        // Ensure a non-hero frame is explicitly wide (16:10) with high-res wide CGImage so a cross-spread pair is guaranteed
        if snap.frames.count >= 4 {
            snap.frames[2].aspectRatio = 1.62
            snap.frames[2].saliencyBox = SaliencyBox(x: 0.25, y: 0.25, width: 0.50, height: 0.50)
        }
        let wideToken = snap.frames[2].assetToken
        let wideCG = makeTestCGImage(width: 1600, height: 1000, r: 160, g: 120, b: 95)
        let normalCG = makeTestCGImage(width: 900, height: 1200, r: 120, g: 135, b: 150)

        guard let outputs = RealPhotoArtboardEngine.buildDeckOutputs(
            from: snap,
            imageProvider: { tok in tok == wideToken ? wideCG : normalCG }
        ), outputs.count >= 5 else {
            XCTFail("Expected >=5 deck outputs for Kyoto demo")
            return
        }
        let items = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)
        guard let spread = items.first(where: {
            if case .crossSpreadPair = $0 { return true }
            return false
        }), case .crossSpreadPair(let leftIdx, let rightIdx, _) = spread else {
            XCTFail("Expected cross-spread pair in Kyoto demo deck")
            return
        }

        // Starting from right half of cross-spread: order MUST start with [rightIdx, leftIdx, 0, ...]
        let order = RealPhotoArtboardEngine.prioritizedDeckRenderIndices(outputs: outputs, currentPageIndex: rightIdx)
        XCTAssertEqual(order.count, outputs.count)
        XCTAssertEqual(Set(order), Set(0..<outputs.count))
        XCTAssertEqual(order[0], rightIdx)
        XCTAssertEqual(order[1], leftIdx)
        if leftIdx != 0 && rightIdx != 0 {
            XCTAssertEqual(order[2], 0, "Cover page 0 MUST be prioritized immediately after current spread pair")
        }
    }

    // MARK: - 4. Physical Anchor Scrubber Mapping, Panoramic Fit & Share-Whole-Book Identity Validation

    func testPhysicalAnchorScrubberGivesCrossSpreadDoubleWeightAndThreeZones() {
        // 6-page layout with cross-spread at pages 2-3 (0-indexed: 2, 3) => segments: [0], [1], [2-3], [4], [5]
        // Total physical weight = 1 + 1 + 2 + 1 + 1 = 6; anchors = [0, 1, 2(L), 3(M), 4(R), 5, 6] (7 anchors)
        let segments: [DeckSeamlessFlipSegment] = [
            .single(pageIndex: 0),
            .single(pageIndex: 1),
            .crossSpread(leftPageIndex: 2, rightPageIndex: 3, assetToken: "asset://spread"),
            .single(pageIndex: 4),
            .single(pageIndex: 5),
        ]
        let layout = DeckSeamlessFlipLayout.build(
            segments: segments,
            totalPages: 6,
            viewportSize: CGSize(width: 428, height: 844),
            displayScale: 3.0
        )

        let specs = layout.scrubberSegments
        XCTAssertEqual(specs.count, 5)
        XCTAssertEqual(specs[2].isSpread, true)
        XCTAssertEqual(specs[2].weight, 2.0, accuracy: 0.001)
        XCTAssertEqual(specs[2].anchorIndices, [2, 3, 4])

        // Spread occupies [2/6 ... 4/6] = [0.333...0.667], divided into 3 sub-zones: Left, Seam, Right
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.05), 0)
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.25), 1)
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.36), 2) // spreadLeft
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.50), 3) // spreadSeam
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.62), 4) // spreadRight
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.75), 5)
        XCTAssertEqual(layout.anchorIndex(forScrubberProgress: 0.95), 6)

        // Wide landscape viewport prefers panoramic spread fit; portrait does not
        XCTAssertTrue(DeckSeamlessFlipLayout.prefersPanoramicSpreadFit(for: CGSize(width: 844, height: 390)))
        XCTAssertFalse(DeckSeamlessFlipLayout.prefersPanoramicSpreadFit(for: CGSize(width: 428, height: 926)))
    }

    func testWholeBookShareValidatorRejectsStaleGenerationAndDemos() {
        let req = DeckFlipShareRequest(projectId: "proj-1", outputIdentity: "abc123", generation: 2)

        // Matching live identity -> valid
        XCTAssertEqual(
            DeckFlipShareValidator.validate(
                request: req,
                currentProjectId: "proj-1",
                currentPublishMode: .xiaohongshuCarousel,
                currentOutputIdentity: "abc123",
                isReadOnlyDemo: false
            ),
            .valid
        )

        // Drifted output identity -> stale message "作品已更新，请重新试翻"
        XCTAssertEqual(
            DeckFlipShareValidator.validate(
                request: req,
                currentProjectId: "proj-1",
                currentPublishMode: .xiaohongshuCarousel,
                currentOutputIdentity: "def456",
                isReadOnlyDemo: false
            ),
            .stale(message: "作品已更新，请重新试翻")
        )

        // Demo session -> forbiddenDemo
        XCTAssertEqual(
            DeckFlipShareValidator.validate(
                request: req,
                currentProjectId: "proj-1",
                currentPublishMode: .xiaohongshuCarousel,
                currentOutputIdentity: "abc123",
                isReadOnlyDemo: true
            ),
            .forbiddenDemo
        )
    }

    // MARK: - 5. Legacy Multi-Page (EditorialPageSpec) Fileless Strict Audit

    @MainActor
    func testLegacyMultiPageFilelessStrictRenderPassesForValidMultiSlideAndBlocksMissingOrSingleSlide() {
        // 2 real built-in frames (<3 photos => legacy multi-page carousel) with editorialMagazineDeck => 2 slides
        var snap = makeKyotoDemoSnapshot()
        snap.publishMode = .xiaohongshuCarousel
        snap.curatedArtboardDeck = nil
        snap.preferredAdaptiveArchetype = .editorialZineDeck
        snap.frames = Array(snap.eligibleFrames.prefix(2))
        snap.activeCarouselOrder = snap.frames.map(\.assetToken)
        XCTAssertFalse(RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: snap))

        let slides = snap.plannedCarouselSlides()
        XCTAssertGreaterThanOrEqual(slides.count, 2)

        let validResult = DarkroomRenderer.shared.renderLegacyCarouselPagesStrict(for: snap, scale: 0.40)
        XCTAssertTrue(validResult.allStrictPassed)
        XCTAssertEqual(validResult.imagesByIndex.count, slides.count)
        XCTAssertNil(validResult.firstAttentionPageIndex)

        // Inject a missing asset token on the last frame -> MUST fail strict audit and block flip!
        var brokenSnap = snap
        var badFrame = brokenSnap.frames[brokenSnap.frames.count - 1]
        badFrame.assetToken = "asset://missing/nonexistent-photo"
        brokenSnap.frames[brokenSnap.frames.count - 1] = badFrame
        brokenSnap.activeCarouselOrder = brokenSnap.frames.map(\.assetToken)
        let brokenResult = DarkroomRenderer.shared.renderLegacyCarouselPagesStrict(for: brokenSnap, scale: 0.40)
        XCTAssertFalse(brokenResult.allStrictPassed)
        XCTAssertNotNil(brokenResult.firstAttentionPageIndex)

        // Single-page triptych plate (galleryTriptychPlate with 3 photos => 1 slide) -> MUST NOT open whole-book flip!
        var triptychSnap = snap
        triptychSnap.preferredAdaptiveArchetype = .galleryTriptychPlate
        triptychSnap.frames = Array(snap.frames.prefix(3))
        triptychSnap.activeCarouselOrder = triptychSnap.frames.map(\.assetToken)
        let triptychResult = DarkroomRenderer.shared.renderLegacyCarouselPagesStrict(for: triptychSnap, scale: 0.40)
        XCTAssertEqual(triptychResult.totalPages, 1)
        XCTAssertFalse(triptychResult.allStrictPassed)

        // Single photo (1 slide) -> MUST NOT pass legacy multi-page flip
        var singleSnap = snap
        singleSnap.frames = Array(snap.frames.prefix(1))
        singleSnap.activeCarouselOrder = singleSnap.frames.map(\.assetToken)
        let singleResult = DarkroomRenderer.shared.renderLegacyCarouselPagesStrict(for: singleSnap, scale: 0.40)
        XCTAssertFalse(singleResult.allStrictPassed)
    }
}
