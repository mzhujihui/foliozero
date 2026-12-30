import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class Wave1OutputIdentityAndGuardsTests: XCTestCase {
    @MainActor
    private func makeTempEnv() throws -> (store: SurfaceStore, assetStore: LocalAssetStore, tempDir: URL, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-Wave1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: false
        )
        return (store, assetStore, dir, {
            try? FileManager.default.removeItem(at: dir)
        })
    }

    private func makeFrame(token: String, scene: SceneCategory = .daylight, aspectRatio: Double = 0.75, aesthetics: Double = 0.80) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: aesthetics,
            sharpnessScore: 0.85,
            sceneCategory: scene,
            semanticTags: ["street"],
            dominantPalette: ["#D4C4B0", "#3B322C"],
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: "cluster_w1",
            isCulled: false,
            relativeStopLabel: "第 1 站",
            capturedTimeBucket: "afternoon"
        )
    }

    private func makeSyntheticCGImage(width: Int = 800, height: Int = 1000, r: UInt8 = 180, g: UInt8 = 140, b: UInt8 = 110) throws -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "Wave1Test", code: 1)
        }
        ctx.setFillColor(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    // MARK: 1. Darkroom Group Sync with 0 Other Targets

    @MainActor
    func testDarkroomGroupSyncWithZeroOtherTargetsBumpsRevisionInvalidatesSavedExportAndSupportsUndo() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let soloToken = "asset://kyoto_citywalk_01/kyoto_alley_hero"
        env.store.snapshot = FolioSnapshot(
            tripId: "w1_solo_moments",
            title: "单张九宫格",
            publishMode: .momentsGrid,
            frames: [makeFrame(token: soloToken)]
        )
        env.store.persistToDisk()

        let tmpExport = env.tempDir.appendingPathComponent("solo-export.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: tmpExport)
        let (taskID, binding) = env.store.beginExportTask()
        let bundle = RenderedExportBundle(
            id: taskID,
            binding: binding,
            fileURLs: [tmpExport],
            previewThumbURLs: [tmpExport],
            itemCount: 1,
            unitLabel: "张"
        )
        XCTAssertTrue(env.store.acceptRenderedExportBundle(bundle, forTaskID: taskID))
        env.store.markExportSavedToPhotos(mode: .momentsGrid, fileURLs: [tmpExport], count: 1, expectedBinding: binding)
        XCTAssertTrue(env.store.hasAlreadySavedCurrentExport())
        XCTAssertNotNil(env.store.validatedShareableFileURLs())

        let revBefore = env.store.snapshot.projectRevision
        let customGrade = ManualGrade(tempDeltaK: 350, contrast: 0.14, fade: 0.05, grain: 0.12, exposureEv: 0.20)
        let syncedCount = env.store.commitDarkroomGradeAndSync(
            referenceToken: soloToken,
            grade: customGrade,
            isMonochrome: false
        )

        XCTAssertEqual(syncedCount, 0)
        XCTAssertGreaterThan(env.store.snapshot.projectRevision, revBefore)
        XCTAssertFalse(env.store.hasAlreadySavedCurrentExport())
        XCTAssertNil(env.store.validatedShareableFileURLs())
        XCTAssertTrue(env.store.canUndo)

        // Truly no-op re-commit must NOT bump revision or append duplicate undo
        let revAfterFirst = env.store.snapshot.projectRevision
        _ = env.store.commitDarkroomGradeAndSync(
            referenceToken: soloToken,
            grade: customGrade,
            isMonochrome: false
        )
        XCTAssertEqual(env.store.snapshot.projectRevision, revAfterFirst, "Unchanged normalized grade must not bump revision")

        // Single-step undo restores ungraded state
        XCTAssertTrue(env.store.undoLastAction())
        XCTAssertNil(env.store.snapshot.frames.first?.manualGrade)
    }

    // MARK: 2. Deterministic OutputIdentity (Shell-Theme Agnostic & Asset-Change Sensitive)

    @MainActor
    func testOutputIdentityIsDeterministicUnaffectedByShellThemeAndSensitiveToRealOutputChanges() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let tokens = Array(env.assetStore.builtInCuratedSampleTokens().prefix(4))
        let frames = tokens.map { makeFrame(token: $0) }
        var snap = FolioSnapshot(
            tripId: "w1_identity",
            title: "身份测试",
            publishMode: .artboardPoster,
            frames: frames,
            themePreference: .light,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let idLight = FolioOutputIdentity.compute(from: snap, assetStore: env.assetStore)
        let idLightAgain = FolioOutputIdentity.compute(from: snap, assetStore: env.assetStore)
        XCTAssertEqual(idLight, idLightAgain, "OutputIdentity must be 100% deterministic (no random Hasher)")
        XCTAssertEqual(idLight.layoutIdentity.count, 64, "SHA-256 hex digest must be 64 hex characters")

        // Changing shell light/dark preference or updatedAt MUST NOT pollute OutputIdentity
        snap.themePreference = .dark
        snap.updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let idDarkShell = FolioOutputIdentity.compute(from: snap, assetStore: env.assetStore)
        XCTAssertEqual(idLight.layoutIdentity, idDarkShell.layoutIdentity, "Shell theme and updatedAt must never pollute OutputIdentity")

        // Changing cover pixel tier changes coverIdentity while keeping layoutIdentity identical
        XCTAssertNotEqual(idLight.coverIdentity(maxPixelEdge: 400), idLight.coverIdentity(maxPixelEdge: 600))

        // Changing font generation changes layoutIdentity
        let idNextFont = FolioOutputIdentity.compute(from: snap, assetStore: env.assetStore, fontGeneration: ArtboardFontRegistry.fontGeneration + 1)
        XCTAssertNotEqual(idLight.layoutIdentity, idNextFont.layoutIdentity, "Font updates must invalidate OutputIdentity")

        // Changing actual photo grade or mode changes layoutIdentity
        var gradedSnap = snap
        gradedSnap.frames[0].manualGrade = ManualGrade(tempDeltaK: 200, contrast: 0.10, fade: 0.0, grain: 0.0)
        let idGraded = FolioOutputIdentity.compute(from: gradedSnap, assetStore: env.assetStore)
        XCTAssertNotEqual(idLight.layoutIdentity, idGraded.layoutIdentity)

        let idMoments = FolioOutputIdentity.compute(from: snap, modeOverride: .momentsGrid, assetStore: env.assetStore)
        XCTAssertNotEqual(idLight.layoutIdentity, idMoments.layoutIdentity)
    }

    // MARK: 3. Rapid A -> B (partial) -> A Re-Entry Cannot Reuse Stale B Pixels

    func testRapidABAReentryClearsCompletedSignatureAndBlocksStaleBReuse() {
        var guardState = DeckRenderRevisionGuard()
        let sigA = "deck_sig_A"
        let sigB = "deck_sig_B"

        // Generation 1: A completes all 3 pages
        let genA1 = guardState.beginRender(signature: sigA, pack: .warmCotton)
        XCTAssertTrue(guardState.commitPageCount(3, signature: sigA, generation: genA1))
        for idx in 0..<3 {
            let audit = DeckPageRenderAudit(pageIndex: idx, strictPassed: true, fallbackUsed: false, missingImage: false, unresolvedCount: 0, hasRenderedImage: true)
            XCTAssertTrue(guardState.commitPage(index: idx, audit: audit, signature: sigA, generation: genA1))
        }
        XCTAssertTrue(guardState.markRenderComplete(signature: sigA, generation: genA1))
        XCTAssertTrue(guardState.shouldReuseCompleted(signature: sigA, availableImageIndices: [0, 1, 2]))

        // Generation 2: B starts -> completedSignature MUST clear immediately; B only finishes page 0
        let genB = guardState.beginRender(signature: sigB, pack: .silverScope)
        XCTAssertNil(guardState.completedSignature, "Starting B must clear A's completed signature immediately")
        XCTAssertTrue(guardState.shouldCoalesceInFlight(signature: sigB))
        XCTAssertTrue(guardState.commitPageCount(3, signature: sigB, generation: genB))
        let auditB0 = DeckPageRenderAudit(pageIndex: 0, strictPassed: true, fallbackUsed: false, missingImage: false, unresolvedCount: 0, hasRenderedImage: true)
        XCTAssertTrue(guardState.commitPage(index: 0, audit: auditB0, signature: sigB, generation: genB))

        // Rapidly return to exact same signature A before B completes: MUST NOT reuse completed A!
        XCTAssertFalse(
            guardState.shouldReuseCompleted(signature: sigA, availableImageIndices: [0]),
            "Returning to sigA after partial B must NEVER falsely reuse B's partial images"
        )
        XCTAssertFalse(guardState.canOpenSeamlessFlip(isFramingPhoto: false, availableImageIndices: [0]))

        // Starting A again begins a fresh generation; stale B callbacks are rejected
        let genA2 = guardState.beginRender(signature: sigA, pack: .warmCotton)
        XCTAssertGreaterThan(genA2, genB)
        let staleB1 = DeckPageRenderAudit(pageIndex: 1, strictPassed: true, fallbackUsed: false, missingImage: false, unresolvedCount: 0, hasRenderedImage: true)
        XCTAssertFalse(guardState.commitPage(index: 1, audit: staleB1, signature: sigB, generation: genB))

        // Failure ends in-flight loading cleanly
        XCTAssertTrue(guardState.markRenderFailed(signature: sigA, generation: genA2))
        XCTAssertTrue(guardState.isFailed)
        XCTAssertNil(guardState.inFlightSignature)
    }

    // MARK: 4. Gallery Quick-Share Guard & Save Decision Separating Already-Saved Fact From Missing Temp Files

    @MainActor
    func testGalleryQuickShareGuardValidatesWithoutSwitchingActiveProjectAndSaveDecisionAvoidsDoublePhotosWrite() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let builtIns = env.assetStore.builtInCuratedSampleTokens()
        // Save Project A and Project B to disk
        env.store.snapshot = FolioSnapshot(
            tripId: "proj_A",
            title: "作品 A",
            publishMode: .artboardPoster,
            frames: Array(builtIns.prefix(3)).map { makeFrame(token: $0) }
        )
        env.store.persistToDisk()

        env.store.snapshot = FolioSnapshot(
            tripId: "proj_B",
            title: "作品 B",
            publishMode: .momentsGrid,
            frames: Array(builtIns.suffix(3)).map { makeFrame(token: $0) }
        )
        env.store.persistToDisk()

        // Active project is proj_B; go to Gallery Wall and quick-share proj_A
        env.store.openGalleryWall()
        XCTAssertEqual(env.store.snapshot.tripId, "proj_B")

        let started = try XCTUnwrap(env.store.beginGalleryQuickShare(for: "proj_A"))
        XCTAssertEqual(env.store.snapshot.tripId, "proj_B", "Quick-sharing proj_A MUST NEVER switch active snapshot away from proj_B")

        let shareFile = env.tempDir.appendingPathComponent("projA-share.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: shareFile)

        // Missing file must fail validation
        let missingFile = env.tempDir.appendingPathComponent("nonexistent.jpg")
        XCTAssertFalse(env.store.validateGalleryQuickShareCompletion(request: started.request, fileURLs: [missingFile]))

        // Valid completion succeeds while still on Gallery Wall and leaves active project untouched
        XCTAssertTrue(env.store.validateGalleryQuickShareCompletion(request: started.request, fileURLs: [shareFile]))
        XCTAssertEqual(env.store.snapshot.tripId, "proj_B")

        // Separate "already saved to Photos" fact from temporary file availability
        let (taskID, binding) = env.store.beginExportTask()
        let savedTempFile = env.tempDir.appendingPathComponent("projB-saved.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: savedTempFile)
        let bundle = RenderedExportBundle(id: taskID, binding: binding, fileURLs: [savedTempFile], previewThumbURLs: [savedTempFile], itemCount: 1, unitLabel: "张")
        XCTAssertTrue(env.store.acceptRenderedExportBundle(bundle, forTaskID: taskID))
        env.store.markExportSavedToPhotos(mode: .momentsGrid, fileURLs: [savedTempFile], count: 1, expectedBinding: binding)

        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: false), .alreadySavedWithFiles)

        // Delete temp share file (simulating OS tmp purge): MUST NOT trigger a second Photos library write!
        try FileManager.default.removeItem(at: savedTempFile)
        XCTAssertTrue(env.store.hasAlreadySavedCurrentExport(), "Purging temp files must not erase the fact that Photos write already succeeded")
        XCTAssertNil(env.store.validatedShareableFileURLs())
        XCTAssertEqual(
            env.store.saveExportDecision(forceRepeatWrite: false),
            .alreadySavedRegenerateShareFilesOnly,
            "When temp files are purged after save, only regenerate share files without writing Photos again"
        )
        // Explicit "再存一份" (forceRepeatWrite: true) DOES write to Photos again
        XCTAssertEqual(env.store.saveExportDecision(forceRepeatWrite: true), .writeToPhotos)
    }

    // MARK: 5. Non-Multipage One-Tap Preset Scope (>18 Frames & Locked 19th Frame) + Original Doesn't Wipe Artboard Film

    @MainActor
    func testOneTapPresetCoversMomentsLocked19thFrameAndLongFormAll20FramesWithoutWipingArtboardFilm() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let builtIns = env.assetStore.builtInCuratedSampleTokens()
        var frames: [SemanticFrame] = []
        for idx in 0..<20 {
            let tok = idx < builtIns.count ? builtIns[idx] : "asset://w1_large/photo_\(idx)"
            frames.append(makeFrame(token: tok, scene: .daylight, aesthetics: idx == 18 ? 0.99 : 0.75))
        }
        let token19 = frames[18].assetToken
        let token20 = frames[19].assetToken

        var draft = RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        draft.filmLUTOverride = .cinema2383TealAmber
        draft.filmIntensityScale = 0.72

        env.store.snapshot = FolioSnapshot(
            tripId: "w1_moments_19th",
            title: "十九号主角",
            publishMode: .momentsGrid,
            frames: frames,
            userLockedCoverToken: token19,
            artboardDraft: draft
        )

        let momentsApplied = env.store.applyOneTapStylePreset(.kyotoGold)
        let momentsCells = env.store.snapshot.plannedMomentsCells()
        XCTAssertEqual(momentsApplied, momentsCells.count)
        XCTAssertTrue(momentsCells.contains(where: { $0.frame.assetToken == token19 }))
        XCTAssertNotNil(env.store.snapshot.frames.first(where: { $0.assetToken == token19 })?.manualGrade)

        _ = env.store.applyOneTapStylePreset(.original)
        // W2-3: Moments Grid now shares the 33^3 Display-P3 LUT pipeline, so selecting "原图" must clear LUT override
        // and explicitly zero intensity (0%) rather than falling back to the style pack's default LUT.
        XCTAssertNil(env.store.snapshot.resolvedArtboardDraft().filmLUTOverride)
        XCTAssertEqual(env.store.snapshot.resolvedArtboardDraft().filmIntensityScale ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(env.store.resolvedEffectiveFilmSetting().intensityPercent, 0)

        // Restore an explicit artboard LUT override and verify Long-Form Zine preserves it when resetting to original.
        env.store.setFilmLUTOverride(.cinema2383TealAmber)
        env.store.setFilmIntensityScale(0.72)
        env.store.setPublishMode(.longFormZine)
        let zineApplied = env.store.applyOneTapStylePreset(.kyotoGold)
        XCTAssertEqual(zineApplied, 20)
        XCTAssertNotNil(env.store.snapshot.frames.first(where: { $0.assetToken == token19 })?.manualGrade)
        XCTAssertNotNil(env.store.snapshot.frames.first(where: { $0.assetToken == token20 })?.manualGrade)
        _ = env.store.applyOneTapStylePreset(.original)
        XCTAssertEqual(env.store.snapshot.resolvedArtboardDraft().filmLUTOverride, .cinema2383TealAmber)
        XCTAssertEqual(env.store.snapshot.resolvedArtboardDraft().filmIntensityScale ?? -1, 0.72, accuracy: 0.001)
    }

    // MARK: 6. Deck Page Count Stale-Identity Guard & Sort Stability

    @MainActor
    func testRecordingResolvedDeckPageCountRejectsStaleIdentityAndPreservesProjectSortOrder() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let olderDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newerDate = Date(timeIntervalSince1970: 1_700_050_000)
        env.store.projectSummaries = [
            FolioProjectSummary(
                projectId: "proj_new",
                title: "新作品",
                coverAssetToken: nil,
                totalPhotoCount: 6,
                selectedPhotoCount: 6,
                publishMode: .xiaohongshuCarousel,
                resolvedPageCount: nil,
                outputIdentity: "identity_new",
                updatedAt: newerDate
            ),
            FolioProjectSummary(
                projectId: "proj_old",
                title: "旧作品",
                coverAssetToken: nil,
                totalPhotoCount: 6,
                selectedPhotoCount: 6,
                publishMode: .xiaohongshuCarousel,
                resolvedPageCount: 6,
                outputIdentity: "identity_old_v2",
                updatedAt: olderDate
            ),
        ]

        // Late callback from older identity v1 MUST be rejected and NOT overwrite v2's count (6)
        env.store.recordResolvedDeckPageCount(4, forProjectId: "proj_old", expectedIdentity: "identity_old_v1")
        XCTAssertEqual(env.store.projectSummaries[1].resolvedPageCount, 6)

        // Matching identity updates page count cleanly WITHOUT altering updatedAt sort order
        env.store.recordResolvedDeckPageCount(5, forProjectId: "proj_old", expectedIdentity: "identity_old_v2")
        XCTAssertEqual(env.store.projectSummaries.map(\.projectId), ["proj_new", "proj_old"])
        XCTAssertEqual(env.store.projectSummaries[1].updatedAt, olderDate)
        XCTAssertEqual(env.store.projectSummaries[1].resolvedPageCount, 5)
    }

    // MARK: 7. Four-Mode True Cover Renderer (Moments Grid & Head-Only Long-Form Never Allocate Full Tall Poster)

    @MainActor
    func testFourModeWallCoverRendererProducesBoundedCoversForAllModes() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let synthetic = try makeSyntheticCGImage(width: 900, height: 1200)
        let tokens = (0..<6).map { "asset://w1_cover/p_\($0)" }
        let frames = tokens.map { makeFrame(token: $0) }
        let provider: (String) -> CGImage? = { _ in synthetic }

        for mode in PublishMode.allCases {
            let snap = FolioSnapshot(
                tripId: "w1_cover_\(mode.rawValue)",
                title: "四形态封面测试",
                publishMode: mode,
                frames: frames
            )
            let result = FolioWallCoverRenderer.renderCover(
                for: snap,
                maxPixelEdge: 600,
                assetStore: env.assetStore,
                imageProvider: provider
            )
            let cg = try XCTUnwrap(result.cgImage, "Mode \(mode.rawValue) must render a valid cover CGImage")
            XCTAssertLessThanOrEqual(max(cg.width, cg.height), 600, "Cover longest edge must be <= 600px for \(mode.rawValue)")
            if mode == .xiaohongshuCarousel {
                XCTAssertNotNil(result.resolvedPageCount)
                XCTAssertGreaterThan(result.resolvedPageCount ?? 0, 1)
            }
        }
    }
}
