import CoreGraphics
import ImageIO
import XCTest
@testable import FolioZeroKit

@MainActor
final class Wave2RegressionTests: XCTestCase {
    private func makeTempDir(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave2-\(label)-\(UUID().uuidString)", isDirectory: true)
    }

    private func loadBundledSampleDatas() throws -> [Data] {
        let urls = LocalAssetStore.shared.builtInCuratedSampleTokens().compactMap {
            LocalAssetStore.shared.builtInSampleURL(for: $0)
        }
        return try urls.map { try Data(contentsOf: $0) }
    }

    /// Synthesizes unique valid JPEG bytes by appending a benign JPEG comment marker payload so SHA-256 differs.
    private func makeUniqueJPEG(base: Data, salt: Int) -> Data {
        var copy = base
        let marker = Data("FZW2-\(salt)".utf8)
        copy.append(marker)
        return copy
    }

    // MARK: - 1. Safe Draft (Empty Canvas Never Overwritten by Kyoto Demo + Corrupted Archive Preserved Untouched)

    func testEmptyUserDraftAndCorruptedArchiveAreNeverOverwrittenByBuiltInDemo() async throws {
        let dir = makeTempDir("SafeDraft")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()

        // Create a real user project with 2 photos, then fold ALL of them so canvas/components become empty
        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertTrue(store.isViewingEmptyLanding)

        await store.importStreamingPhotoBatch(items: [
            (data: samples[0], fileExtension: "jpg"),
            (data: samples[1], fileExtension: "jpg"),
        ], createNewProject: true)

        let userTripId = store.snapshot.tripId
        XCTAssertNotEqual(userTripId, BuiltInFixtures.tripId)
        XCTAssertFalse(store.snapshot.frames.isEmpty)

        // Unlock & fold every frame so eligibleFrames == 0 and components == empty
        for frame in store.snapshot.frames {
            if frame.locked {
                store.setFrameLocked(assetToken: frame.assetToken, locked: false, isCover: true)
            }
            if !frame.isCulled {
                store.cullFrame(assetToken: frame.assetToken, reason: "手动收起")
            }
        }
        XCTAssertTrue(store.snapshot.eligibleFrames.isEmpty)
        XCTAssertTrue(store.snapshot.components.isEmpty)
        XCTAssertEqual(store.snapshot.culledFrames.count, 2)

        // Relaunch from same directory -> MUST recover empty user draft, NEVER Kyoto demo!
        let reopened = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertEqual(reopened.snapshot.tripId, userTripId, "Empty user draft must NOT be overwritten by Kyoto demo")
        XCTAssertFalse(reopened.snapshot.isBuiltInDemo)
        XCTAssertEqual(reopened.snapshot.culledFrames.count, 2)
        XCTAssertTrue(reopened.snapshot.eligibleFrames.isEmpty)

        // User can still recover their photos from unselected pool
        let firstCulled = try XCTUnwrap(reopened.snapshot.culledFrames.first?.assetToken)
        XCTAssertTrue(reopened.restoreCulledFrame(assetToken: firstCulled))
        XCTAssertEqual(reopened.snapshot.eligibleFrames.count, 1)

        // Read-only demo session must never overwrite the user's saved project on disk
        reopened.openReadOnlyDemoShowcase()
        XCTAssertTrue(reopened.isReadOnlyDemoSession)
        _ = reopened.applyOneTapStylePreset(.kyotoGold)
        let afterDemo = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertEqual(afterDemo.snapshot.tripId, userTripId)
        XCTAssertFalse(afterDemo.snapshot.isBuiltInDemo)

        // Now test CORRUPTED archive preservation: write garbage bytes to active snapshot file
        let corruptDir = makeTempDir("CorruptArchive")
        let corruptLegacyURL = corruptDir.appendingPathComponent("folio-snapshot.json")
        try FileManager.default.createDirectory(at: corruptDir, withIntermediateDirectories: true)
        let corruptBytes = Data("{ invalid-json-corrupted-user-draft !!!".utf8)
        try corruptBytes.write(to: corruptLegacyURL)

        let corruptStore = SurfaceStore(
            storageURL: corruptLegacyURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: true
        )
        XCTAssertNotNil(corruptStore.corruptedArchiveError, "Corrupted archive must surface error instead of loading demo")
        XCTAssertFalse(corruptStore.snapshot.isBuiltInDemo)
        let diskBytesAfter = try Data(contentsOf: corruptLegacyURL)
        XCTAssertEqual(diskBytesAfter, corruptBytes, "Corrupted user archive on disk must NEVER be overwritten")
    }

    // MARK: - 2. Streaming 100-Photo Registration + Cross-Batch SHA-256 Dedup + O(1) Atomic Batch Registry

    func testStreaming100PhotoRegistrationSha256DedupAndSingleAtomicRegistryWrite() throws {
        let dir = makeTempDir("Stream100")
        let assetStore = LocalAssetStore(baseDirectory: dir)
        let samples = try loadBundledSampleDatas()
        XCTAssertGreaterThanOrEqual(samples.count, 5)

        var registeredTokens: [String] = []
        var sampleBatchPayload: [Data] = []
        for i in 0..<100 {
            let uniqueBytes = makeUniqueJPEG(base: samples[i % samples.count], salt: i)
            sampleBatchPayload.append(uniqueBytes)
            let res = try assetStore.registerStreamingImageData(
                uniqueBytes,
                tripId: "stream_100",
                deduplicateByContentHash: true,
                commitRegistryImmediately: false
            )
            XCTAssertFalse(res.deduplicated)
            registeredTokens.append(res.token)
        }
        // Single atomic commit for all 100 registrations (zero O(n^2) rewrites)
        XCTAssertEqual(assetStore.registryWriteCount, 0)
        try assetStore.commitRegistry()
        XCTAssertEqual(assetStore.registryWriteCount, 1, "Batch of 100 photos must commit registry exactly once")
        XCTAssertEqual(Set(registeredTokens).count, 100)

        // Verify working copy on disk is Display P3 and <= 2048px
        let firstURL = try XCTUnwrap(assetStore.fileURL(for: registeredTokens[0]))
        let dims = try XCTUnwrap(assetStore.pixelDimensions(for: registeredTokens[0]))
        XCTAssertLessThanOrEqual(max(dims.width, dims.height), 2048)
        let imgSource = try XCTUnwrap(CGImageSourceCreateWithURL(firstURL as CFURL, nil))
        let cgImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imgSource, 0, nil))
        XCTAssertEqual(cgImg.colorSpace?.name as String?, CGColorSpace.displayP3 as String)

        // Re-open store from disk and re-import 5 identical photos -> MUST deduplicate by SHA-256
        let reloadedAssetStore = LocalAssetStore(baseDirectory: dir)
        for i in 0..<5 {
            let dupRes = try reloadedAssetStore.registerStreamingImageData(
                sampleBatchPayload[i],
                tripId: "stream_100",
                deduplicateByContentHash: true,
                commitRegistryImmediately: false
            )
            XCTAssertTrue(dupRes.deduplicated, "Identical content must deduplicate across batches")
            XCTAssertEqual(dupRes.token, registeredTokens[i])
        }
    }

    // MARK: - 3. Multi-Project Isolation, Dual-Format Independent Ordering & Append Preservation

    func testMultiProjectLifecycleDualFormatOrderingAndAppendPreservesUserDecisions() async throws {
        let dir = makeTempDir("MultiProj")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Create Project A (4 photos)
        await store.importStreamingPhotoBatch(items: (0..<4).map {
            (data: makeUniqueJPEG(base: samples[$0], salt: 100 + $0), fileExtension: "jpg")
        }, createNewProject: true)
        let projectAId = store.snapshot.tripId
        let initialTokensA = store.snapshot.eligibleFrames.map(\.assetToken)
        XCTAssertGreaterThanOrEqual(initialTokensA.count, 2)

        // Lock cover & apply manual grade & customize Moments order vs Carousel order independently
        let pinnedCover = initialTokensA[1]
        store.setCoverAsset(assetToken: pinnedCover)
        store.commitDarkroomGrade(for: pinnedCover, grade: ManualGrade.kyotoGold, isMonochrome: false)

        let beforeSwapOrder = store.snapshot.plannedMomentsCells().map(\.frame.assetToken)
        XCTAssertTrue(store.swapMomentsGridSlots(fromIndex: 0, toIndex: 1))
        let momentsOrderA = store.snapshot.plannedMomentsCells().map(\.frame.assetToken)
        XCTAssertNotEqual(momentsOrderA, beforeSwapOrder)

        let customCarouselOrder = Array(momentsOrderA.reversed())
        store.reorderCarouselFrames(customCarouselOrder)
        XCTAssertEqual(store.snapshot.activeMomentsOrder, momentsOrderA, "Carousel reorder must NOT overwrite Moments order")
        XCTAssertEqual(store.snapshot.activeCarouselOrder, customCarouselOrder)

        // Create Project B (2 photos)
        await store.importStreamingPhotoBatch(items: (4..<6).map {
            (data: makeUniqueJPEG(base: samples[$0], salt: 200 + $0), fileExtension: "jpg")
        }, createNewProject: true)
        let projectBId = store.snapshot.tripId
        XCTAssertNotEqual(projectAId, projectBId)
        XCTAssertEqual(store.projectSummaries.count, 2)

        // Switch back to Project A after relaunch and verify both orders, locked cover & grade survive
        let relaunched = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertEqual(relaunched.projectSummaries.count, 2)
        XCTAssertTrue(relaunched.switchToProject(projectId: projectAId))
        XCTAssertEqual(relaunched.snapshot.userLockedCoverToken, pinnedCover)
        XCTAssertEqual(relaunched.snapshot.frames.first(where: { $0.assetToken == pinnedCover })?.manualGrade, ManualGrade.kyotoGold)
        XCTAssertEqual(relaunched.snapshot.activeMomentsOrder, momentsOrderA)
        XCTAssertEqual(relaunched.snapshot.activeCarouselOrder, customCarouselOrder)

        // Append 2 new photos to Project A -> MUST preserve locked cover, manual grade, and both orders
        await relaunched.importStreamingPhotoBatch(items: (6..<8).map {
            (data: makeUniqueJPEG(base: samples[$0], salt: 300 + $0), fileExtension: "jpg")
        }, createNewProject: false)
        XCTAssertEqual(relaunched.snapshot.tripId, projectAId)
        XCTAssertEqual(relaunched.snapshot.userLockedCoverToken, pinnedCover)
        XCTAssertEqual(relaunched.snapshot.frames.first(where: { $0.assetToken == pinnedCover })?.manualGrade, ManualGrade.kyotoGold)
        XCTAssertEqual(relaunched.snapshot.activeMomentsOrder, momentsOrderA)
        XCTAssertEqual(relaunched.snapshot.activeCarouselOrder, customCarouselOrder)
    }

    // MARK: - 4. Adaptive 1–9 Grid Layout + 10th Photo Swapped Into Slot 2 Stays Consistent Across 3 Modes

    func testAdaptive1To9LayoutAnd10thPhotoSwapConsistencyAcrossAllThreeModes() throws {
        // 1–9 adaptive row distribution
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 1), [[0]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 2), [[0, 1]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 3), [[0, 1, 2]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 4), [[0, 1], [2, 3]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 5), [[0, 1, 2], [3, 4]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 6), [[0, 1, 2], [3, 4, 5]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 7), [[0, 1, 2], [3, 4, 5], [6]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 8), [[0, 1, 2], [3, 4, 5], [6, 7]])
        XCTAssertEqual(MomentsGridLayoutSpec.rowDistribution(for: 9), [[0, 1, 2], [3, 4, 5], [6, 7, 8]])

        // 3, 5, 7 frames: hero MUST be at slot 0 (not stranded at index 4 tail corner!)
        let kyoto = BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }
        for count in [3, 5, 7] {
            let subset = Array(kyoto.prefix(count))
            let cells = MomentsGridPlanner.planGrid(
                frames: subset,
                coverAssetToken: BuiltInFixtures.heroToken,
                userLockedCoverToken: BuiltInFixtures.heroToken
            )
            XCTAssertEqual(cells.count, count)
            XCTAssertEqual(cells[0].frame.assetToken, BuiltInFixtures.heroToken, "Hero for \(count) photos must sit at slot 0")
            XCTAssertTrue(cells[0].isCenterHero)
            XCTAssertEqual(MomentsGridLayoutSpec.heroSlotIndex(for: count), 0)
        }
        XCTAssertEqual(MomentsGridLayoutSpec.heroSlotIndex(for: 9), 4)

        // 10-photo scenario: swap 10th photo (from unselected pool) into slot 2 (index 1), switch 3 formats -> no drift!
        let dir = makeTempDir("Swap10")
        let store = SurfaceStore(storageURL: dir.appendingPathComponent("folio-snapshot.json"))
        let beforeCells = store.snapshot.plannedMomentsCells()
        XCTAssertEqual(beforeCells.count, 9)
        let slot2OldToken = beforeCells[1].frame.assetToken
        let tenthCandidateToken = BuiltInFixtures.cullMotionBlurToken

        XCTAssertTrue(store.swapFrameInGrid(replacing: slot2OldToken, with: tenthCandidateToken))
        let afterSwapCells = store.snapshot.plannedMomentsCells()
        XCTAssertEqual(afterSwapCells[1].frame.assetToken, tenthCandidateToken, "10th photo must land in exact slot 2 (index 1)")
        XCTAssertFalse(afterSwapCells.contains(where: { $0.frame.assetToken == slot2OldToken }))

        // Switch across Carousel & Zine & back to Moments -> member set and slot 2 position stay rock-solid
        store.setPublishMode(.xiaohongshuCarousel)
        let carouselTokens = Set(store.snapshot.plannedCarouselSlides().flatMap { $0.frames.map(\.assetToken) })
        XCTAssertTrue(carouselTokens.contains(tenthCandidateToken), "Carousel must include swapped-in 10th photo")
        XCTAssertFalse(carouselTokens.contains(slot2OldToken), "Carousel must not resurrect replaced photo")

        store.setPublishMode(.longFormZine)
        let zineEligible = Set(store.snapshot.eligibleFrames.map(\.assetToken))
        XCTAssertTrue(zineEligible.contains(tenthCandidateToken))
        XCTAssertFalse(zineEligible.contains(slot2OldToken))

        store.setPublishMode(.momentsGrid)
        let returnedCells = store.snapshot.plannedMomentsCells()
        XCTAssertEqual(returnedCells[1].frame.assetToken, tenthCandidateToken, "Returning to Moments must preserve slot 2")
    }

    // MARK: - 5. Unified Single Undo (Swap -> One-Tap Monochrome Style -> Undo Reverts Only Style Including Hero & Mono)

    func testUnifiedSingleUndoRevertsOnlyStyleIncludingHeroAndMonochromeWhileKeepingSwap() {
        let dir = makeTempDir("UnifiedUndo")
        let store = SurfaceStore(storageURL: dir.appendingPathComponent("folio-snapshot.json"))

        let beforeCells = store.snapshot.plannedMomentsCells()
        let oldSlot1 = beforeCells[1].frame.assetToken
        let incomingToken = BuiltInFixtures.cullMotionBlurToken

        // Step 1: Swap slot 1
        XCTAssertTrue(store.swapFrameInGrid(replacing: oldSlot1, with: incomingToken))
        let heroBeforeStyle = store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade
        let heroMonoBefore = store.isMonochrome(assetToken: BuiltInFixtures.heroToken)
        XCTAssertFalse(heroMonoBefore)

        // Step 2: Apply one-tap Silver Mono whole-group style
        let appliedCount = store.applyOneTapStylePreset(.silverMono)
        XCTAssertGreaterThan(appliedCount, 0)
        XCTAssertTrue(store.isMonochrome(assetToken: BuiltInFixtures.heroToken))
        XCTAssertEqual(store.lastUndoActionLabel, "撤销整组效果")

        // Step 3: Single Undo -> MUST revert style (including hero grade & monochrome flag) while KEEPING the swap!
        XCTAssertTrue(store.undoLastAction())
        XCTAssertEqual(store.isMonochrome(assetToken: BuiltInFixtures.heroToken), heroMonoBefore)
        XCTAssertEqual(
            store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade,
            heroBeforeStyle
        )
        XCTAssertEqual(store.snapshot.plannedMomentsCells()[1].frame.assetToken, incomingToken, "Swap must remain intact")
        XCTAssertEqual(store.lastUndoActionLabel, "撤销换图")

        // Step 4: Second Undo -> reverts the swap itself
        XCTAssertTrue(store.undoLastAction())
        XCTAssertEqual(store.snapshot.plannedMomentsCells()[1].frame.assetToken, oldSlot1)
    }

    // MARK: - 6. projectRevision Guard + Byte-Bound ConsentGrant + Default No OCR + 61-Frame Remote Block

    func testProjectRevisionGuardConsentGrantByteBindingDefaultNoOCRAnd61FrameBlock() async throws {
        let dir = makeTempDir("RevisionConsent")
        let store = SurfaceStore(storageURL: dir.appendingPathComponent("folio-snapshot.json"))

        // 6.1 Default outbound payload strips OCR ambientKeywords & includes only non-culled eligible frames
        let defaultPayload = store.buildOutboundPrivacyPayload()
        XCTAssertEqual(defaultPayload.frames.count, 9)
        XCTAssertTrue(defaultPayload.frames.allSatisfy { !$0.isCulled })
        XCTAssertTrue(defaultPayload.frames.allSatisfy { $0.ambientKeywords == nil }, "OCR ambientKeywords must be OFF by default")

        // 6.2 projectRevision blocks stale background patches
        let rev1 = store.currentProjectRevision
        store.commitDarkroomGrade(for: BuiltInFixtures.archToken, grade: ManualGrade.kyotoGold, isMonochrome: false)
        let rev2 = store.currentProjectRevision
        XCTAssertGreaterThan(rev2, rev1)

        let staleResult = store.applyEventBatchAtomically(
            BuiltInFixtures.initialKyotoEvents(),
            recordUndo: false,
            persistAfter: false,
            expectedRevision: rev1
        )
        XCTAssertFalse(staleResult.committed)
        XCTAssertEqual(staleResult.errors, ["STALE_PROJECT_REVISION"])

        // 6.3 Byte-bound ConsentGrant: issue for current payload, then edit locally -> old grant MUST fail with CONSENT_DIGEST_MISMATCH
        let grant = try XCTUnwrap(store.grantSessionConsent(editorialGoal: "留白", actionId: "curate_stream"))
        XCTAssertTrue(store.hasValidSessionConsent(editorialGoal: "留白", actionId: "curate_stream"))

        // Mutate locally (change grade on one frame) -> old grant immediately invalidated
        store.commitDarkroomGrade(for: BuiltInFixtures.coffeeToken, grade: ManualGrade.softMist, isMonochrome: false)
        XCTAssertNil(store.activeConsentGrant)
        XCTAssertFalse(store.hasValidSessionConsent(editorialGoal: "留白", actionId: "curate_stream"))

        let mutatedPayload = store.buildOutboundPrivacyPayload(editorialGoal: "留白", confirmedOverride: true)
        let client = AgUiClient()
        do {
            _ = try await client.streamCurateRun(
                baseURLString: "http://127.0.0.1:8787",
                payload: mutatedPayload,
                consentGrant: grant,
                requireConsentGrant: true
            )
            XCTFail("Stale ConsentGrant must be rejected before any network request")
        } catch let error as AgUiClient.ClientError {
            if case .privacyFirewallBlocked(let reasons) = error {
                XCTAssertTrue(reasons.contains("CONSENT_DIGEST_MISMATCH"), "Expected CONSENT_DIGEST_MISMATCH, got \(reasons)")
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        }

        // 6.4 61 eligible frames -> blocked from remote send (never auto-split to bypass 60-frame contract)
        let baseFrame = BuiltInFixtures.kyotoFrames()[0]
        let sixtyOneFrames: [SemanticFrame] = (0..<61).map { idx in
            var f = baseFrame
            f.assetToken = String(format: "asset://roll_61/frame_%04d", idx + 1)
            f.isCulled = false
            f.ambientKeywords = nil
            return f
        }
        let oversizedPayload = OutboundPrivacyPayload(
            tripId: "roll_61",
            userConfirmedAudit: true,
            frames: sixtyOneFrames
        )
        let oversizedReport = PrivacyFirewall.inspectOutboundPayload(oversizedPayload)
        XCTAssertFalse(oversizedReport.isAllowed)
        XCTAssertTrue(oversizedReport.violations.contains("INVALID_FRAMES_COUNT"))
    }

    // MARK: - 7. Display P3 Embedded Color Profile + Page-by-Page Export + Duplicate-Save Protection

    func testDisplayP3ColorProfileExportAndAntiDuplicateSaveTracking() throws {
        let dir = makeTempDir("P3Export")
        let store = SurfaceStore(storageURL: dir.appendingPathComponent("folio-snapshot.json"))

        // Moments adaptive grid export (Display P3 JPEG flushed per tile)
        let cells = store.snapshot.plannedMomentsCells()
        let momentsExport = try DarkroomRenderer.shared.exportMomentsGridBatch(
            cells: cells,
            monochromeAssets: store.snapshot.monochromeAssets,
            isDarkTheme: false,
            tilePixelSize: 540
        )
        XCTAssertEqual(momentsExport.tiles.count, 9)
        for tile in momentsExport.tiles {
            XCTAssertTrue(FileManager.default.fileExists(atPath: tile.fileURL.path))
            XCTAssertGreaterThan(tile.fileByteCount, 10_000)
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(tile.fileURL as CFURL, nil))
            let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
            XCTAssertEqual(
                cg.colorSpace?.name as String?,
                CGColorSpace.displayP3 as String,
                "Moments tile must embed Display P3 color profile"
            )
        }

        // 3:4 Carousel export (Display P3 JPEG flushed per slide)
        let slides = store.snapshot.plannedCarouselSlides()
        let carouselExport = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
            slides: slides,
            monochromeAssets: store.snapshot.monochromeAssets,
            isDarkTheme: true
        )
        XCTAssertEqual(carouselExport.slides.count, slides.count)
        for slide in carouselExport.slides {
            XCTAssertTrue(FileManager.default.fileExists(atPath: slide.fileURL.path))
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(slide.fileURL as CFURL, nil))
            let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
            XCTAssertEqual(
                cg.colorSpace?.name as String?,
                CGColorSpace.displayP3 as String,
                "Carousel card must embed Display P3 color profile"
            )
        }

        // Anti-duplicate save state keyed by (projectId, projectRevision, publishMode)
        XCTAssertFalse(store.hasAlreadySavedCurrentExport())
        store.markExportSavedToPhotos(
            mode: .momentsGrid,
            fileURLs: momentsExport.allFileURLs,
            count: momentsExport.tiles.count
        )
        XCTAssertTrue(store.hasAlreadySavedCurrentExport(for: .momentsGrid))
        XCTAssertFalse(store.hasAlreadySavedCurrentExport(for: .xiaohongshuCarousel))

        // Any edit increments projectRevision and immediately clears the saved match
        _ = store.applyOneTapStylePreset(.kyotoGold)
        XCTAssertFalse(store.hasAlreadySavedCurrentExport(for: .momentsGrid))
    }

    // MARK: - 8. Delete All Projects Must Persist 0-Project State & Never Resurrect After Cold Relaunch

    func testDeleteAllProjectsPersistsEmptyStateAndNeverResurrectsAfterColdRestart() async throws {
        let dir = makeTempDir("DeleteAllColdRestart")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let projectsIndexURL = dir.appendingPathComponent("projects-index.json")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertTrue(store.projectSummaries.isEmpty)
        XCTAssertTrue(store.isViewingEmptyLanding)

        // Import Project A and Project B so both multi-project Folios/* and legacy folio-snapshot.json exist on disk
        await store.importStreamingPhotoBatch(items: [
            (data: makeUniqueJPEG(base: samples[0], salt: 701), fileExtension: "jpg"),
            (data: makeUniqueJPEG(base: samples[1], salt: 702), fileExtension: "jpg"),
        ], createNewProject: true)
        let projectAId = store.snapshot.tripId
        let projectATokens = store.snapshot.frames.map(\.assetToken)

        await store.importStreamingPhotoBatch(items: [
            (data: makeUniqueJPEG(base: samples[2], salt: 703), fileExtension: "jpg"),
            (data: makeUniqueJPEG(base: samples[3], salt: 704), fileExtension: "jpg"),
        ], createNewProject: true)
        let projectBId = store.snapshot.tripId
        let projectBTokens = store.snapshot.frames.map(\.assetToken)

        XCTAssertEqual(store.projectSummaries.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: projectsIndexURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storageURL.path))

        // Delete every user project
        XCTAssertTrue(store.deleteProject(projectId: projectBId))
        XCTAssertEqual(store.projectSummaries.count, 1)
        XCTAssertTrue(store.deleteProject(projectId: projectAId))

        // Immediately after deleting all projects: 0 projects, empty landing, no legacy snapshot residue, orphan assets cleaned
        XCTAssertTrue(store.projectSummaries.isEmpty)
        XCTAssertTrue(store.isViewingEmptyLanding)
        XCTAssertFalse(store.isReadOnlyDemoSession)
        XCTAssertTrue(store.snapshot.frames.isEmpty)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: storageURL.path),
            "Legacy folio-snapshot.json must be removed when the last user project is deleted"
        )
        for token in projectATokens + projectBTokens {
            XCTAssertFalse(assetStore.hasAsset(for: token), "Orphan working copy \(token) should be removed")
        }

        let persistedIndexData = try Data(contentsOf: projectsIndexURL)
        let persistedIndex = try JSONDecoder().decode(ProjectsIndex.self, from: persistedIndexData)
        XCTAssertTrue(persistedIndex.projects.isEmpty)
        XCTAssertNil(persistedIndex.activeProjectId)

        // Simulate cold App relaunch with the exact same storage directory (both App-launch and autoLoad=true configs)
        let relaunchedApp = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertTrue(relaunchedApp.projectSummaries.isEmpty, "Cold relaunch must NOT resurrect deleted projects")
        XCTAssertTrue(relaunchedApp.isViewingEmptyLanding)
        XCTAssertFalse(relaunchedApp.isReadOnlyDemoSession)
        XCTAssertTrue(relaunchedApp.snapshot.frames.isEmpty)
        XCTAssertFalse(relaunchedApp.snapshot.isBuiltInDemo)

        let relaunchedWithAutoSeed = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: true
        )
        XCTAssertTrue(relaunchedWithAutoSeed.projectSummaries.isEmpty, "Even with autoLoadBuiltInIfEmpty=true, 0-project index must stay empty")
        XCTAssertTrue(relaunchedWithAutoSeed.isViewingEmptyLanding)
        XCTAssertFalse(relaunchedWithAutoSeed.snapshot.isBuiltInDemo)
    }
}
