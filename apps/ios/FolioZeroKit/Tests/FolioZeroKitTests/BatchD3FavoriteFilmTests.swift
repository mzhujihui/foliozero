import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class BatchD3FavoriteFilmTests: XCTestCase {

    // MARK: - Synthetic Fixtures

    private func makeSyntheticCGImage(width: Int = 900, height: Int = 1200, seed: Int = 1) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let rBase = UInt8((64 + seed * 47) % 180)
        let gBase = UInt8((82 + seed * 61) % 180)
        let bBase = UInt8((96 + seed * 73) % 180)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let checker = ((x / 40) + (y / 40)) % 2 == 0
                bytes[idx] = checker ? rBase : UInt8(min(255, Int(rBase) + 45))
                bytes[idx + 1] = checker ? gBase : UInt8(min(255, Int(gBase) + 38))
                bytes[idx + 2] = checker ? bBase : UInt8(min(255, Int(bBase) + 32))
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
            throw NSError(domain: "BatchD3Tests", code: 1)
        }
        return cg
    }

    private func makeFrame(
        token: String,
        aspectRatio: Double = 0.75,
        aesthetics: Double = 0.85,
        sharpness: Double = 0.88,
        scene: SceneCategory = .daylight,
        manualGrade: ManualGrade? = nil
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
            clusterId: "d3_\(token)",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "unknown",
            locked: false,
            manualGrade: manualGrade,
            toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.52, shadowRatio: 0.24, keyMood: .balanced),
            containsPortrait: false,
            localCaption: nil
        )
    }

    private func findPhotoNodes(in nodes: [ArtboardNode]) -> [ArtboardPhotoNode] {
        var collected: [ArtboardPhotoNode] = []
        for n in nodes {
            switch n {
            case .photo(let p) where p.role != .decor && (p.matte == nil || p.matte == ArtboardMatteMode.none):
                collected.append(p)
            case .group(let g):
                collected.append(contentsOf: findPhotoNodes(in: g.children))
            default:
                break
            }
        }
        return collected
    }

    @MainActor
    private func makeTempEnv() throws -> (dir: URL, storageURL: URL, assetStore: LocalAssetStore, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroD3Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        return (dir, storageURL, assetStore, { try? FileManager.default.removeItem(at: dir) })
    }

    // MARK: 1. Core End-to-End Flow: Save on A (70%) -> Relaunch Store -> Apply on B -> Verify Render & Untouched Structure -> Single Undo

    @MainActor
    func testSaveFavoriteFilmOnProjectARelaunchApplyOnProjectBAndSingleStepUndo() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }
        let cg = try makeSyntheticCGImage(seed: 7)

        // Project A: hand-select Cinema 2383 at 70% and save as favorite
        let storeA = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        let framesA = (0..<4).map { idx in makeFrame(token: "asset://d3/a_\(idx)") }
        storeA.snapshot = FolioSnapshot(
            tripId: "d3_project_a",
            title: "作品甲",
            publishMode: .artboardPoster,
            frames: framesA,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .fujiCover)
        )
        storeA.setFilmLUTOverride(.cinema2383TealAmber)
        storeA.setFilmIntensityScale(0.70)

        let saved = storeA.saveCurrentFilmAsFavorite()
        XCTAssertNotNil(saved)
        XCTAssertEqual(saved?.filmLUT, .cinema2383TealAmber)
        XCTAssertEqual(saved?.intensityPercent, 70)
        XCTAssertEqual(storeA.savedFavoriteFilmSetting?.filmLUT, .cinema2383TealAmber)
        XCTAssertEqual(storeA.savedFavoriteFilmSetting?.intensityPercent, 70)

        // Simulate app relaunch with an isolated fresh SurfaceStore pointing at the same base directory
        let storeB = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        XCTAssertEqual(storeB.savedFavoriteFilmSetting?.filmLUT, .cinema2383TealAmber)
        XCTAssertEqual(storeB.savedFavoriteFilmSetting?.intensityPercent, 70)

        // Project B: rich multi-page deck with custom title, footNote, photo note, framing, locks, order, manualGrade & monochrome
        let manualGradeForFrame1 = ManualGrade(tempDeltaK: 320, contrast: 0.12, fade: 0.06, grain: 0.08, exposureEv: 0.25)
        let framesB: [SemanticFrame] = (0..<6).map { idx in
            makeFrame(
                token: "asset://d3/b_\(idx)",
                aspectRatio: idx == 2 ? 1.55 : 0.75,
                manualGrade: idx == 1 ? manualGradeForFrame1 : nil
            )
        }
        let originalOrder = framesB.map(\.assetToken)
        let monoToken = framesB[4].assetToken
        let originalFraming: [String: ArtboardPhotoFramingOverride] = [
            framesB[0].assetToken: .customFocus(x: 0.22, y: 0.36),
            framesB[3].assetToken: .fitWhole,
        ]
        let originalNotes: [String: String] = [
            framesB[0].assetToken: "午后街角",
        ]
        storeB.snapshot = FolioSnapshot(
            tripId: "d3_project_b",
            title: "作品乙",
            publishMode: .xiaohongshuCarousel,
            frames: framesB,
            monochromeAssets: [monoToken],
            userLockedCoverToken: framesB[0].assetToken,
            userLockedClosingToken: framesB[5].assetToken,
            activeCarouselOrder: originalOrder,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .magazinePage,
                selectedTokens: Array(originalOrder.prefix(4)),
                notesByAssetToken: originalNotes,
                customTitle: "海风慢行",
                hideAutoTitle: false,
                customFootNote: "十月 · 镰仓",
                toneVariantIndex: 1,
                stylePack: .kinfolkCottonBook,
                filmLUTOverride: nil,
                filmIntensityScale: nil,
                photoFramingByToken: originalFraming
            )
        )

        let revisionBefore = storeB.snapshot.projectRevision
        let generationBefore = storeB.mutationGeneration
        let originalDraftBefore = storeB.snapshot.resolvedArtboardDraft()

        // Apply saved favorite film atomically
        let didApply = storeB.applySavedFavoriteFilm()
        XCTAssertTrue(didApply)
        XCTAssertEqual(storeB.snapshot.projectRevision, revisionBefore + 1, "Atomic apply must bump revision exactly once")
        XCTAssertEqual(storeB.mutationGeneration, generationBefore + 1, "Atomic apply must bump mutationGeneration exactly once")
        XCTAssertTrue(storeB.canUndo)

        // Display effective values & draft values match Cinema 2383 at 70%
        let effectiveAfter = storeB.resolvedEffectiveFilmSetting()
        XCTAssertEqual(effectiveAfter.filmLUT, .cinema2383TealAmber)
        XCTAssertEqual(effectiveAfter.intensityPercent, 70)
        XCTAssertEqual(storeB.snapshot.resolvedArtboardDraft().filmLUTOverride, .cinema2383TealAmber)
        XCTAssertEqual(storeB.snapshot.resolvedArtboardDraft().filmIntensityScale ?? -1, 0.70, accuracy: 0.0001)

        // All non-film project B structure remains 100% untouched
        let draftAfter = storeB.snapshot.resolvedArtboardDraft()
        XCTAssertEqual(draftAfter.layoutKind, originalDraftBefore.layoutKind)
        XCTAssertEqual(draftAfter.stylePack, originalDraftBefore.stylePack)
        XCTAssertEqual(draftAfter.customTitle, "海风慢行")
        XCTAssertEqual(draftAfter.customFootNote, "十月 · 镰仓")
        XCTAssertEqual(draftAfter.notesByAssetToken, originalNotes)
        XCTAssertEqual(draftAfter.photoFramingByToken, originalFraming)
        XCTAssertEqual(draftAfter.selectedTokens, originalDraftBefore.selectedTokens)
        XCTAssertEqual(storeB.snapshot.activeCarouselOrder, originalOrder)
        XCTAssertEqual(storeB.snapshot.userLockedCoverToken, framesB[0].assetToken)
        XCTAssertEqual(storeB.snapshot.userLockedClosingToken, framesB[5].assetToken)
        XCTAssertEqual(storeB.snapshot.frames[1].manualGrade, manualGradeForFrame1)
        XCTAssertEqual(storeB.snapshot.monochromeAssets, [monoToken])

        // Actual rendered deck parameters match Cinema 2383 @ 70% for color frames, while monochrome frame stays Ilford HP5
        let deckAfter = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: storeB.snapshot, imageProvider: { _ in cg })
        )
        let allPhotoNodesAfter = deckAfter.pageOutputs.flatMap { findPhotoNodes(in: $0.document.nodes) }
        let colorNodes = allPhotoNodesAfter.filter { $0.asset != monoToken }
        let monoNodes = allPhotoNodesAfter.filter { $0.asset == monoToken }
        XCTAssertFalse(colorNodes.isEmpty)
        XCTAssertFalse(monoNodes.isEmpty)
        for node in colorNodes {
            let grade = try XCTUnwrap(node.grade, "Color frame \(node.asset) must carry applied film grade")
            XCTAssertEqual(grade.lut, .cinema2383TealAmber)
            let mix = (grade.lutIntensity ?? 0) * (grade.lutStrengthScale ?? 1.0)
            XCTAssertEqual(mix, 0.70, accuracy: 0.002)
        }
        for node in monoNodes {
            XCTAssertEqual(node.grade?.lut, .ilfordHP5Darkroom, "Monochrome intent must remain preserved")
        }

        // Single-step undo cleanly reverts Project B back to its original film & intensity
        XCTAssertTrue(storeB.undoLastAction())
        XCTAssertFalse(storeB.canUndo, "Single apply must produce exactly one undo entry")
        let restoredDraft = storeB.snapshot.resolvedArtboardDraft()
        XCTAssertNil(restoredDraft.filmLUTOverride)
        XCTAssertNil(restoredDraft.filmIntensityScale)
        let effectiveRestored = storeB.resolvedEffectiveFilmSetting()
        XCTAssertEqual(effectiveRestored.filmLUT, .kinfolkAiryMist)
        XCTAssertEqual(effectiveRestored.intensityPercent, 86)
    }

    // MARK: 2. 0% Strict Raw Strength & 100% Full Strength Boundaries

    @MainActor
    func testZeroPercentAndHundredPercentPersistAndRenderAccurately() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }
        let cg = try makeSyntheticCGImage(seed: 19)

        let store = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        let frame = makeFrame(token: "asset://d3/zero_0")
        store.snapshot = FolioSnapshot(
            tripId: "d3_zero_case",
            publishMode: .artboardPoster,
            frames: [frame],
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .fujiCover)
        )

        // 2A. 0% must save as 0% and apply as explicit 0.0 (ungraded original), NEVER falling back to default 88%
        store.setFilmLUTOverride(.kodakPortra400)
        store.setFilmIntensityScale(0.0)
        let zeroSaved = try XCTUnwrap(store.saveCurrentFilmAsFavorite())
        XCTAssertEqual(zeroSaved.filmLUT, .kodakPortra400)
        XCTAssertEqual(zeroSaved.intensityPercent, 0)

        let relaunched = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        XCTAssertEqual(relaunched.savedFavoriteFilmSetting?.intensityPercent, 0)
        relaunched.snapshot = FolioSnapshot(
            tripId: "d3_zero_target",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: "asset://d3/zero_target_0")],
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .cinemaSequence, stylePack: .wongKarWaiDarkroom)
        )
        XCTAssertTrue(relaunched.applySavedFavoriteFilm())
        XCTAssertEqual(relaunched.snapshot.resolvedArtboardDraft().filmIntensityScale, 0.0)
        XCTAssertEqual(relaunched.resolvedEffectiveFilmSetting().intensityPercent, 0)

        let zeroArtboard = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: relaunched.snapshot, imageProvider: { _ in cg })
        )
        let zeroPhoto = try XCTUnwrap(findPhotoNodes(in: zeroArtboard.document.nodes).first)
        XCTAssertNil(zeroPhoto.grade, "0% favorite film must render as ungraded raw photo without falling back to default intensity")

        // 2B. 100% must save as 100% and render at 1.0 mix strength
        relaunched.setFilmLUTOverride(.fujiClassicNeg)
        relaunched.setFilmIntensityScale(1.0)
        let fullSaved = try XCTUnwrap(relaunched.saveCurrentFilmAsFavorite())
        XCTAssertEqual(fullSaved.intensityPercent, 100)

        let relaunched100 = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        relaunched100.snapshot = FolioSnapshot(
            tripId: "d3_full_target",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: "asset://d3/full_target_0")],
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .kinfolkCottonBook)
        )
        XCTAssertTrue(relaunched100.applySavedFavoriteFilm())
        let fullArtboard = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: relaunched100.snapshot, imageProvider: { _ in cg })
        )
        let fullPhoto = try XCTUnwrap(findPhotoNodes(in: fullArtboard.document.nodes).first)
        XCTAssertEqual(fullPhoto.grade?.lut, .fujiClassicNeg)
        XCTAssertEqual((fullPhoto.grade?.lutIntensity ?? 0) * (fullPhoto.grade?.lutStrengthScale ?? 1.0), 1.0, accuracy: 0.001)
    }

    // MARK: 3. Rapid Vernier Drag Flush Before Debounce Commits

    @MainActor
    func testSaveImmediatelyAfterRapidVernierDragFlushesPendingValueInsteadOfStaleValue() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let store = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        store.snapshot = FolioSnapshot(
            tripId: "d3_debounce_flush",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: "asset://d3/deb_0")],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .coverBleed,
                stylePack: .fujiCover,
                filmLUTOverride: .kodakPortra400,
                filmIntensityScale: 0.88
            )
        )

        // Simulate user dragging VernierRuler rapidly to 54% and tapping "记住这卷" before the 110ms debounce fires
        let saved = try XCTUnwrap(store.saveCurrentFilmAsFavorite(pendingIntensityPercent: 54))
        XCTAssertEqual(saved.filmLUT, .kodakPortra400)
        XCTAssertEqual(saved.intensityPercent, 54, "Must capture pending Vernier value 54%, never stale persisted 88%")
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().filmIntensityScale ?? -1, 0.54, accuracy: 0.0001)

        // Reloading from disk confirms 54% was persisted cleanly
        let reloaded = ProjectArchiveStore.loadFavoriteFilmSetting(from: env.dir)
        XCTAssertEqual(reloaded?.intensityPercent, 54)
    }

    // MARK: 4. Overwrite Undo, Clear, No-EXIF & Legacy Archive Compatibility

    @MainActor
    func testOverwriteUndoClearNoExifAndLegacyArchiveCompatibility() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }
        let cg = try makeSyntheticCGImage(seed: 23)

        // Fresh directory has no favorite film file -> nil without error
        XCTAssertNil(ProjectArchiveStore.loadFavoriteFilmSetting(from: env.dir))

        let store = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        // Simulate legacy snapshot with no stylePack, legacy LUT alias `.portraWarm`, and zero EXIF timestamps
        let noExifFrame = makeFrame(token: "asset://d3/legacy_0")
        store.snapshot = FolioSnapshot(
            tripId: "d3_legacy",
            publishMode: .artboardPoster,
            frames: [noExifFrame],
            frameLocalMetadata: [
                noExifFrame.assetToken: FrameLocalMetadata(capturedTimestamp: nil, hasReliableCaptureTime: false),
            ],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .thisMoment,
                stylePack: nil,
                filmLUTOverride: .portraWarm,
                filmIntensityScale: nil
            )
        )

        // First save normalizes legacy alias `.portraWarm` -> `.kodakPortra400`
        let firstSaved = try XCTUnwrap(store.saveCurrentFilmAsFavorite())
        XCTAssertEqual(firstSaved.filmLUT, .kodakPortra400)
        XCTAssertFalse(store.canUndoFavoriteFilmOverwrite)

        // Overwrite with HP5 @ 75% -> can undo overwrite back to Kodak Portra
        store.setFilmLUTOverride(.ilfordHP5Darkroom)
        store.setFilmIntensityScale(0.75)
        let secondSaved = try XCTUnwrap(store.saveCurrentFilmAsFavorite())
        XCTAssertEqual(secondSaved.filmLUT, .ilfordHP5Darkroom)
        XCTAssertEqual(secondSaved.intensityPercent, 75)
        XCTAssertTrue(store.canUndoFavoriteFilmOverwrite)

        XCTAssertTrue(store.undoFavoriteFilmOverwrite())
        XCTAssertEqual(store.savedFavoriteFilmSetting?.filmLUT, .kodakPortra400)
        XCTAssertEqual(ProjectArchiveStore.loadFavoriteFilmSetting(from: env.dir)?.filmLUT, .kodakPortra400)

        // Clear favorite film -> memory & disk both empty
        store.clearFavoriteFilmSetting()
        XCTAssertNil(store.savedFavoriteFilmSetting)
        XCTAssertNil(ProjectArchiveStore.loadFavoriteFilmSetting(from: env.dir))

        // Verify relaunched store also sees empty state
        let afterClear = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        XCTAssertNil(afterClear.savedFavoriteFilmSetting)

        // Verify no-EXIF rendering still succeeds without fabricating dates
        let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: store.snapshot, imageProvider: { _ in cg }))
        XCTAssertFalse(out.document.nodes.isEmpty)
    }

    // MARK: 5. Safety Boundaries: Read-Only Demo, Curated Results, Moments Grid & Long Zine Untouched

    @MainActor
    func testSafetyBoundariesBlockDemoCuratedMomentsAndLongZine() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }
        let cg = try makeSyntheticCGImage(seed: 33)

        let store = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        let presetFav = SavedFavoriteFilmSetting(filmLUT: .cinema2383TealAmber, intensityPercent: 68)
        store.saveFavoriteFilmSetting(presetFav)
        XCTAssertEqual(store.savedFavoriteFilmSetting, presetFav)

        // 5A. Read-only demo session must never expose, overwrite, or apply favorite film
        store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
        XCTAssertTrue(store.isReadOnlyDemoSession)
        XCTAssertFalse(store.supportsFavoriteFilmActions)
        XCTAssertNil(store.saveCurrentFilmAsFavorite())
        XCTAssertFalse(store.applySavedFavoriteFilm())
        XCTAssertEqual(store.savedFavoriteFilmSetting, presetFav)

        // 5B. Moments Grid & Long-Form Zine must not expose or apply favorite film
        let frames = (0..<6).map { idx in makeFrame(token: "asset://d3/bound_\(idx)") }
        store.exitReadOnlyDemo()
        store.snapshot = FolioSnapshot(
            tripId: "d3_bounds",
            publishMode: .momentsGrid,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .fujiCover)
        )
        store.isReadOnlyDemoSession = false
        store.isViewingEmptyLanding = false

        XCTAssertFalse(store.supportsFavoriteFilmActions, "Moments Grid must not expose favorite film actions")
        XCTAssertNil(store.saveCurrentFilmAsFavorite())
        XCTAssertFalse(store.applySavedFavoriteFilm())
        XCTAssertNil(store.snapshot.resolvedArtboardDraft().filmLUTOverride)

        store.setPublishMode(.longFormZine)
        XCTAssertFalse(store.supportsFavoriteFilmActions, "Long-Form Zine must not expose favorite film actions")
        XCTAssertNil(store.saveCurrentFilmAsFavorite())
        XCTAssertFalse(store.applySavedFavoriteFilm())
        XCTAssertNil(store.snapshot.resolvedArtboardDraft().filmLUTOverride)

        // 5C. Curated single-page artboard document & curated multi-page deck must not be overwritten
        store.setPublishMode(.artboardPoster)
        let curatedDoc = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: store.snapshot, imageProvider: { _ in cg })?.document
        )
        store.snapshot.curatedArtboardDocument = curatedDoc
        XCTAssertFalse(store.supportsFavoriteFilmActions, "Curated single artboard must block favorite film overwrite")
        XCTAssertFalse(store.applySavedFavoriteFilm())
        XCTAssertNotNil(store.snapshot.curatedArtboardDocument)

        store.snapshot.curatedArtboardDocument = nil
        store.setPublishMode(.xiaohongshuCarousel)
        let deckOutputs = try XCTUnwrap(
            RealPhotoArtboardEngine.buildDeckOutputs(from: store.snapshot, imageProvider: { _ in cg })
        )
        store.snapshot.curatedArtboardDeck = ArtboardDeck(
            id: "curated_deck_d3",
            title: "策展测试刊",
            concept: "测试已策展多页不受常用胶片覆盖",
            pages: deckOutputs.map(\.document),
            post: nil
        )
        XCTAssertFalse(store.supportsFavoriteFilmActions, "Curated multi-page deck must block favorite film overwrite")
        XCTAssertFalse(store.applySavedFavoriteFilm())
        XCTAssertNotNil(store.snapshot.curatedArtboardDeck)
    }

    // MARK: 6. Applying Favorite Film Invalidates Prior Anti-Duplicate Export State

    @MainActor
    func testApplyingFavoriteFilmInvalidatesSavedAndPendingExportGuards() throws {
        let env = try makeTempEnv()
        defer { env.cleanup() }

        let store = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        let frames = (0..<4).map { idx in makeFrame(token: "asset://d3/exp_\(idx)") }
        store.snapshot = FolioSnapshot(
            tripId: "d3_export_guard",
            publishMode: .artboardPoster,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .fujiCover)
        )
        let dummyFile = env.dir.appendingPathComponent("exported-poster.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: dummyFile)

        let (taskID, binding) = store.beginExportTask()
        let bundle = RenderedExportBundle(
            id: taskID,
            binding: binding,
            fileURLs: [dummyFile],
            previewThumbURLs: [dummyFile],
            itemCount: 1,
            unitLabel: "画报"
        )
        XCTAssertTrue(store.acceptRenderedExportBundle(bundle, forTaskID: taskID))
        store.markExportSavedToPhotos(mode: .artboardPoster, fileURLs: [dummyFile], count: 1, expectedBinding: binding)
        XCTAssertTrue(store.hasAlreadySavedCurrentExport())
        XCTAssertNotNil(store.pendingShareBundle)

        // Applying a favorite film must immediately invalidate both pendingShareBundle & lastSavedExport
        store.saveFavoriteFilmSetting(SavedFavoriteFilmSetting(filmLUT: .kinfolkAiryMist, intensityPercent: 65))
        XCTAssertTrue(store.applySavedFavoriteFilm())
        XCTAssertFalse(store.hasAlreadySavedCurrentExport(), "Applying favorite film must invalidate anti-duplicate save guard")
        XCTAssertNil(store.lastSavedExport, "Applying favorite film must clear stale saved export record")
        XCTAssertNil(store.pendingShareBundle, "Applying favorite film must clear pending share bundle")
    }
}
