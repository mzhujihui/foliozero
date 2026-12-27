import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class BatchC1TrustAndHonestyTests: XCTestCase {
    private func makeSyntheticCGImage(width: Int = 900, height: Int = 1200, r: UInt8 = 160, g: UInt8 = 125, b: UInt8 = 95) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            bytes[i * 4] = r
            bytes[i * 4 + 1] = g
            bytes[i * 4 + 2] = b
            bytes[i * 4 + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage() else {
            throw NSError(domain: "BatchC1Test", code: 1)
        }
        return cg
    }

    private func makeFrame(
        token: String,
        aspectRatio: Double = 0.75,
        tags: [String] = ["street"],
        scene: SceneCategory = .daylight
    ) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: 0.84,
            sharpnessScore: 0.86,
            sceneCategory: scene,
            semanticTags: tags,
            dominantPalette: ["#C8A986", "#4A5A6A"],
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: "c1",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "16:00-16:30",
            locked: false,
            containsPortrait: false,
            localCaption: nil
        )
    }

    // MARK: 1. 6-Photo Project Switched Back to Single Poster Strictly Exports Exactly 1 Poster File

    func testSixPhotosSwitchedToSinglePosterStrictlyExportsOnePosterFile() throws {
        let cg = try makeSyntheticCGImage(width: 1200, height: 1600, r: 145, g: 130, b: 112)
        let frames: [SemanticFrame] = (0..<6).map { idx in
            makeFrame(token: "asset://c1/six_\(idx)", aspectRatio: idx == 2 ? 1.5 : 0.75)
        }

        // 1A. When publishMode == .artboardPoster (even with 6 eligible photos!), unified wall/stage export MUST return 1 single poster file
        let singlePosterSnap = FolioSnapshot(
            tripId: "c1_six_single",
            publishMode: .artboardPoster,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .fujiCover)
        )
        XCTAssertTrue(
            RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: singlePosterSnap),
            "Precondition: eligibleFrames.count >= 5 would previously trick Gallery Wall quick share into exporting a multi-page deck"
        )

        let posterArtifact = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(
            from: singlePosterSnap,
            imageProvider: { _ in cg }
        )
        XCTAssertEqual(posterArtifact.mode, .artboardPoster)
        XCTAssertEqual(posterArtifact.itemCount, 1)
        XCTAssertEqual(posterArtifact.fileURLs.count, 1, "6 photos switched to single poster MUST export strictly 1 file")
        XCTAssertTrue(FileManager.default.fileExists(atPath: posterArtifact.fileURLs[0].path))

        // 1B. When publishMode == .xiaohongshuCarousel, the same unified path exports the real multi-page deck
        var multiPageSnap = singlePosterSnap
        multiPageSnap.publishMode = .xiaohongshuCarousel
        let deckOutputs = try XCTUnwrap(
            RealPhotoArtboardEngine.buildDeckOutputs(from: multiPageSnap, imageProvider: { _ in cg })
        )
        let deckArtifact = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(
            from: multiPageSnap,
            imageProvider: { _ in cg }
        )
        XCTAssertEqual(deckArtifact.mode, .xiaohongshuCarousel)
        XCTAssertEqual(deckArtifact.fileURLs.count, deckOutputs.count)
        XCTAssertGreaterThan(deckArtifact.fileURLs.count, 1)
    }

    // MARK: 2. Non-Primary Draft Layout (Two Coffees -> Typology Grid) Yields Identical Layout in Preview & Export

    func testNonPrimaryLayoutDraftPreviewAndExportResolveIdenticalLayout() throws {
        let cg = try makeSyntheticCGImage(width: 1200, height: 1600, r: 175, g: 138, b: 102)
        let coffeeFrames = (0..<2).map { idx in
            makeFrame(token: "asset://c1/cafe_specimen_\(idx)", tags: ["coffee", "latte", "espresso"])
        }
        let coffeeMeta = Dictionary(uniqueKeysWithValues: coffeeFrames.map { f in
            (f.assetToken, FrameLocalMetadata(classifiedTags: [ClassifiedSceneTag(identifier: "coffee", confidence: 0.94)]))
        })
        let detected = RealPhotoArtboardEngine.detectScene(frames: coffeeFrames, localMetadata: coffeeMeta)
        XCTAssertEqual(detected.recommendedLayout, .typologyGrid)

        // Reproduce StreamingImportCoordinator's exact draft state: layoutKind = .typologyGrid, stylePack = inferred(.typologyGrid) = .kinfolkCottonBook (whose primaryLayout is .magazinePage)
        let inferredPack = FolioStylePack.inferred(from: detected.recommendedLayout)
        XCTAssertEqual(inferredPack, .kinfolkCottonBook)
        XCTAssertNotEqual(inferredPack.primaryLayout, detected.recommendedLayout)

        let snap = FolioSnapshot(
            tripId: "c1_coffee_nonprimary",
            publishMode: .artboardPoster,
            frames: coffeeFrames,
            frameLocalMetadata: coffeeMeta,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: detected.recommendedLayout,
                stylePack: inferredPack
            )
        )

        // Stage preview decision & buildArtboard & export must all read the exact same resolved spec (.typologyGrid)
        let spec = RealPhotoArtboardEngine.resolveEffectiveArtboardLayout(for: snap)
        XCTAssertEqual(spec.layoutKind, .typologyGrid)
        XCTAssertFalse(spec.isFlagshipPrimaryLayout, "Stage preview must NOT override non-primary typologyGrid into flagship magazinePage")

        let previewOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap, imageProvider: { _ in cg }))
        XCTAssertEqual(previewOut.layoutKind, .typologyGrid)

        let exported = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: snap, imageProvider: { _ in cg })
        XCTAssertEqual(exported.fileURLs.count, 1)
        XCTAssertTrue(
            exported.fileURLs[0].lastPathComponent.contains(RealPhotoArtboardLayoutKind.typologyGrid.rawValue),
            "Exported file layout must match preview layout (.typologyGrid): \(exported.fileURLs[0].lastPathComponent)"
        )
    }

    // MARK: 3. Multi-Page Stale Async Callback Guard & Exact Page Count Synchronization (4 Pages Writes "4 页", Never Guesses "3 页")

    func testDeckRenderRevisionGuardBlocksStaleCallbacksAndPageCountMatchesRealDeck() throws {
        let cg = try makeSyntheticCGImage(width: 1200, height: 1600, r: 120, g: 135, b: 155)
        let frames: [SemanticFrame] = (0..<6).map { idx in
            makeFrame(token: "asset://c1/deck_sync_\(idx)", aspectRatio: idx == 1 ? 1.55 : 0.75)
        }
        let snap = FolioSnapshot(
            tripId: "c1_deck_sync",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .fujiCover)
        )

        // 3A. Before real pagination finishes, resolvedDeckPageCount returns nil and caption NEVER guesses "3 页" via ceil(6/2)
        XCTAssertNil(RealPhotoArtboardEngine.resolvedDeckPageCount(for: snap, renderedPageCount: nil))
        let pendingCopy = SocialCopyGenerator.xiaohongshuCopy(
            style: .minimal,
            narrativeAnchor: nil,
            title: "这组照片",
            frames: frames,
            slideCount: nil,
            localMetadata: [:],
            isBuiltInDemo: false
        )
        XCTAssertFalse(pendingCopy.fullCopyText.contains("3 页"), "Pending deck caption must NEVER fabricate guessed 3 页: \(pendingCopy.fullCopyText)")

        // 3B. After real deck outputs are computed (e.g. 4 pages), Top Bar / Caption / Guard share exact real page count
        let realOutputs = try XCTUnwrap(RealPhotoArtboardEngine.buildDeckOutputs(from: snap, imageProvider: { _ in cg }))
        let realCount = realOutputs.count
        XCTAssertEqual(
            RealPhotoArtboardEngine.resolvedDeckPageCount(for: snap, renderedPageCount: realCount),
            realCount
        )
        let syncedCopy = SocialCopyGenerator.xiaohongshuCopy(
            style: .minimal,
            narrativeAnchor: nil,
            title: "这组照片",
            frames: frames,
            slideCount: realCount,
            localMetadata: [:],
            isBuiltInDemo: false
        )
        XCTAssertTrue(
            syncedCopy.fullCopyText.contains("\(realCount) 页"),
            "Synced caption must report exact real page count (\(realCount) 页): \(syncedCopy.fullCopyText)"
        )
        if realCount == 4 {
            XCTAssertFalse(syncedCopy.fullCopyText.contains("3 页"), "4-page deck must never mention 3 页")
        }

        // 3C. Stale async callback from pack A (Fuji) completing after switching to pack B (WongKarWai) MUST be rejected
        var guardState = DeckRenderRevisionGuard()
        let sigA = "offline|c1_deck_sync|r1|fuji"
        let genA = guardState.beginRender(signature: sigA, pack: .fujiCover)

        // User rapidly switches to Wong Kar-Wai Darkroom before pack A finishes rendering
        let sigB = "offline|c1_deck_sync|r2|wkw"
        let genB = guardState.beginRender(signature: sigB, pack: .wongKarWaiDarkroom)

        // Pack B commits real page count & page 0
        XCTAssertTrue(guardState.commitPageCount(realCount, signature: sigB, generation: genB))
        XCTAssertTrue(guardState.commitPage(index: 0, signature: sigB, generation: genB))

        // Delayed Pack A callback arrives late -> MUST NOT overwrite count or page 0!
        XCTAssertFalse(guardState.canCommit(signature: sigA, generation: genA))
        XCTAssertFalse(guardState.commitPageCount(9, signature: sigA, generation: genA))
        XCTAssertFalse(guardState.commitPage(index: 0, signature: sigA, generation: genA))
        XCTAssertEqual(guardState.committedPageCount, realCount)
        XCTAssertEqual(guardState.committedPageVersions[0], genB)
        XCTAssertEqual(guardState.activePack, .wongKarWaiDarkroom)
    }

    // MARK: 4A. Film Intensity 92 -> 70 -> 92 Is 100% Reproducible

    func testFilmIntensity92To70To92IsStrictlyReproducible() throws {
        let cg = try makeSyntheticCGImage()
        let f0 = makeFrame(token: "asset://c1/cinema0", scene: .nightScene)

        let snapInitial = FolioSnapshot(
            tripId: "c1_cinema_init",
            publishMode: .artboardPoster,
            frames: [f0],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .cinemaSequence,
                stylePack: .wongKarWaiDarkroom,
                filmIntensityScale: nil
            )
        )
        let snapExplicit92 = FolioSnapshot(
            tripId: "c1_cinema_92",
            publishMode: .artboardPoster,
            frames: [f0],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .cinemaSequence,
                stylePack: .wongKarWaiDarkroom,
                filmIntensityScale: 0.92
            )
        )
        let snapExplicit70 = FolioSnapshot(
            tripId: "c1_cinema_70",
            publishMode: .artboardPoster,
            frames: [f0],
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .cinemaSequence,
                stylePack: .wongKarWaiDarkroom,
                filmIntensityScale: 0.70
            )
        )

        func effectiveLutMix(_ snap: FolioSnapshot) throws -> Double {
            let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap, imageProvider: { _ in cg }))
            let grade = try XCTUnwrap(out.document.nodes.compactMap { node -> ArtboardPhotoGrade? in
                if case .photo(let p) = node, p.asset == f0.assetToken { return p.grade }
                return nil
            }.first)
            let base = grade.lutIntensity ?? 0.86
            let scale = grade.lutStrengthScale ?? 1.0
            return base * scale
        }

        let initialMix = try effectiveLutMix(snapInitial)
        let midMix70 = try effectiveLutMix(snapExplicit70)
        let returnedMix92 = try effectiveLutMix(snapExplicit92)

        XCTAssertEqual(initialMix, 0.92, accuracy: 0.001)
        XCTAssertEqual(midMix70, 0.70, accuracy: 0.001)
        XCTAssertEqual(returnedMix92, initialMix, accuracy: 0.001, "92 -> 70 -> 92 must produce identical final LUT mix strength")
    }

    // MARK: 4B. First-Launch Honest Samples Dual Entry Parity + Engine Renderability

    func testHonestFirstLaunchSamplesCardAndDetailPassIdenticalStylePack() throws {
        let samples = FolioHonestFirstLaunchSample.flagshipSamples
        XCTAssertEqual(samples.count, 3)
        XCTAssertEqual(
            samples.map(\.stylePack),
            [.fujiCover, .atmosphericPlate, .wongKarWaiDarkroom],
            "First-launch samples must showcase the 3 reproducible flagship packs"
        )

        let cg = try makeSyntheticCGImage(width: 900, height: 1200, r: 150, g: 125, b: 105)
        for sample in samples {
            let cardPack = FolioHonestFirstLaunchSample.resolvedStylePack(for: sample, entry: .galleryWallCard)
            let detailPack = FolioHonestFirstLaunchSample.resolvedStylePack(for: sample, entry: .sampleDetailSheet)
            XCTAssertEqual(cardPack, detailPack, "Card CTA and detail CTA must pass identical stylePack for \(sample.id)")
            XCTAssertEqual(cardPack, sample.stylePack)

            let snap = sample.makeSnapshot()
            let output = try XCTUnwrap(
                RealPhotoArtboardEngine.buildArtboard(from: snap, imageProvider: { _ in cg }),
                "Honest sample \(sample.id) must render directly via RealPhotoArtboardEngine"
            )
            XCTAssertEqual(output.layoutKind, sample.stylePack.primaryLayout)
        }
    }

    // MARK: 4C. Titles Never Guess Cup or Pet Counts from Frame Counts

    func testTitleCandidatesNeverGuessCupOrPetCountsFromFrameCount() throws {
        let cg = try makeSyntheticCGImage()
        let coffeeFrames = (0..<2).map { idx in
            makeFrame(token: "asset://c1/coffee_\(idx)", tags: ["coffee", "latte", "cup"])
        }
        let coffeeMeta = Dictionary(uniqueKeysWithValues: coffeeFrames.map { f in
            (f.assetToken, FrameLocalMetadata(classifiedTags: [ClassifiedSceneTag(identifier: "coffee", confidence: 0.92)]))
        })
        let coffeeSnap = FolioSnapshot(
            tripId: "c1_coffee",
            publishMode: .artboardPoster,
            frames: coffeeFrames,
            frameLocalMetadata: coffeeMeta
        )
        let coffeeOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: coffeeSnap, imageProvider: { _ in cg }))
        for title in coffeeOut.suggestedTitles {
            XCTAssertFalse(title.contains("两杯") || title.contains("三杯") || title.contains("四杯"), "Must not guess cup count from frame count: \(coffeeOut.suggestedTitles)")
        }

        let petFrames = (0..<3).map { idx in
            makeFrame(token: "asset://c1/dog_\(idx)", tags: ["dog", "pet"])
        }
        let petMeta = Dictionary(uniqueKeysWithValues: petFrames.map { f in
            (f.assetToken, FrameLocalMetadata(
                classifiedTags: [ClassifiedSceneTag(identifier: "dog", confidence: 0.95)],
                detectedFaceBoxes: [ArtboardFaceBox(box: [0.3, 0.3, 0.3, 0.3], kind: .pet)]
            ))
        })
        let petSnap = FolioSnapshot(
            tripId: "c1_pet",
            publishMode: .artboardPoster,
            frames: petFrames,
            frameLocalMetadata: petMeta
        )
        let petOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: petSnap, imageProvider: { _ in cg }))
        for title in petOut.suggestedTitles {
            XCTAssertFalse(title.contains("两只") || title.contains("三只") || title.contains("四只"), "Must not guess pet count from frame count: \(petOut.suggestedTitles)")
        }
    }
}
