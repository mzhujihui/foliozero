import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class BatchC2UserControlTests: XCTestCase {
    private func makeSplitPatternCGImage(width: Int = 1600, height: Int = 1000) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let isLeft = x < width / 2
                let isTop = y < height / 2
                // Four visually distinct quadrants so crop/focus shifts & fitWhole margins are verifiable at pixel level
                switch (isLeft, isTop) {
                case (true, true):
                    bytes[idx] = 215; bytes[idx + 1] = 85; bytes[idx + 2] = 65
                case (false, true):
                    bytes[idx] = 65; bytes[idx + 1] = 175; bytes[idx + 2] = 120
                case (true, false):
                    bytes[idx] = 70; bytes[idx + 1] = 120; bytes[idx + 2] = 215
                case (false, false):
                    bytes[idx] = 225; bytes[idx + 1] = 185; bytes[idx + 2] = 75
                }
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
            throw NSError(domain: "BatchC2Test", code: 1)
        }
        return cg
    }

    private func makeFrame(
        token: String,
        aspectRatio: Double = 1.6,
        scene: SceneCategory = .daylight,
        palette: [String] = ["#C8A986", "#4A5A6A"],
        toneProfile: ToneProfile? = ToneProfile(highlightRatio: 0.25, midtoneRatio: 0.55, shadowRatio: 0.20, keyMood: .balanced),
        containsPortrait: Bool = false
    ) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: 0.84,
            sharpnessScore: 0.86,
            sceneCategory: scene,
            semanticTags: ["street", "architecture"],
            dominantPalette: palette,
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            clusterId: "c2_\(token)",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "unknown",
            locked: false,
            toneProfile: toneProfile,
            containsPortrait: containsPortrait,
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

    // MARK: 1. Single-Photo Fit-Whole & Custom Focus Crop / Cache / Export Single Source of Truth

    func testFitWholeAndCustomFocusUpdateCropCacheAndExportIdentically() throws {
        let wideCG = try makeSplitPatternCGImage(width: 1600, height: 1000)
        let heroToken = "asset://c2/wide_hero"
        let frame = makeFrame(token: heroToken, aspectRatio: 1.6)

        // Base auto framing on a 3:4 full-bleed cover (heavy horizontal crop by default)
        let baseSnap = FolioSnapshot(
            tripId: "c2_framing_test",
            publishMode: .artboardPoster,
            frames: [frame],
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        let autoOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: baseSnap, imageProvider: { _ in wideCG }))
        let autoPhoto = try XCTUnwrap(findPhotoNode(in: autoOut.document.nodes, token: heroToken))
        let asset = try XCTUnwrap(autoOut.assets[heroToken])
        let autoCrop = ArtboardConstraintSolver.computeCropRect(photo: autoPhoto, asset: asset).crop
        XCTAssertLessThan(autoCrop.width, 1500, "Auto cover bleed on 16:10 photo inside 3:4 frame must crop horizontally")

        // 1A. Custom Focus Left vs Right must shift crop strictly toward user focal point
        var leftSnap = baseSnap
        var leftDraft = leftSnap.resolvedArtboardDraft()
        leftDraft.photoFramingByToken[heroToken] = .customFocus(x: 0.12, y: 0.50)
        leftSnap.artboardDraft = leftDraft
        leftSnap.projectRevision += 1

        var rightSnap = baseSnap
        var rightDraft = rightSnap.resolvedArtboardDraft()
        rightDraft.photoFramingByToken[heroToken] = .customFocus(x: 0.88, y: 0.50)
        rightSnap.artboardDraft = rightDraft
        rightSnap.projectRevision += 2

        let leftOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: leftSnap, imageProvider: { _ in wideCG }))
        let rightOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: rightSnap, imageProvider: { _ in wideCG }))
        let leftPhoto = try XCTUnwrap(findPhotoNode(in: leftOut.document.nodes, token: heroToken))
        let rightPhoto = try XCTUnwrap(findPhotoNode(in: rightOut.document.nodes, token: heroToken))

        let leftCrop = ArtboardConstraintSolver.computeCropRect(photo: leftPhoto, asset: asset).crop
        let rightCrop = ArtboardConstraintSolver.computeCropRect(photo: rightPhoto, asset: asset).crop
        XCTAssertLessThan(leftCrop.minX, 20.0, "Left focus must anchor crop near left edge")
        XCTAssertGreaterThan(rightCrop.minX, leftCrop.minX + 400.0, "Right focus must shift crop far right")
        XCTAssertNotEqual(leftOut.cacheKey, rightOut.cacheKey, "Framing focus change must invalidate render cache signature")

        // Verify strict export succeeds with identical solved crop metadata
        let (leftImg, leftReport) = RealPhotoArtboardEngine.render(output: leftOut, scale: 0.5, strict: true, imageProvider: { _ in wideCG })
        let (rightImg, rightReport) = RealPhotoArtboardEngine.render(output: rightOut, scale: 0.5, strict: true, imageProvider: { _ in wideCG })
        XCTAssertNotNil(leftImg)
        XCTAssertNotNil(rightImg)
        let solvedLeftCrop = try XCTUnwrap(leftReport.photoCrops[leftPhoto.id ?? ""])
        let solvedRightCrop = try XCTUnwrap(rightReport.photoCrops[rightPhoto.id ?? ""])
        XCTAssertEqual(solvedLeftCrop.minX, leftCrop.minX, accuracy: 1.0)
        XCTAssertEqual(solvedRightCrop.minX, rightCrop.minX, accuracy: 1.0)

        // 1B. Fit-Whole preserves 100% of the source image (zero crop loss!) in both solver & renderer
        var fitSnap = baseSnap
        var fitDraft = fitSnap.resolvedArtboardDraft()
        fitDraft.photoFramingByToken[heroToken] = .fitWhole
        fitSnap.artboardDraft = fitDraft
        fitSnap.projectRevision += 3

        let fitOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: fitSnap, imageProvider: { _ in wideCG }))
        let fitPhoto = try XCTUnwrap(findPhotoNode(in: fitOut.document.nodes, token: heroToken))
        XCTAssertEqual(fitPhoto.cropIntent, .fitWhole)
        let fitCrop = ArtboardConstraintSolver.computeCropRect(photo: fitPhoto, asset: asset).crop
        XCTAssertEqual(fitCrop.minX, 0, accuracy: 0.5)
        XCTAssertEqual(fitCrop.minY, 0, accuracy: 0.5)
        XCTAssertEqual(fitCrop.width, 1600, accuracy: 0.5)
        XCTAssertEqual(fitCrop.height, 1000, accuracy: 0.5)
        XCTAssertNotEqual(fitOut.cacheKey, autoOut.cacheKey)

        let fitExport = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: fitSnap, imageProvider: { _ in wideCG })
        XCTAssertEqual(fitExport.fileURLs.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fitExport.fileURLs[0].path))
    }

    // MARK: 2. Multi-Page Scale 5 / 8 / 12 / 18 Photos: Pin Cover, Pin Closing, Cross-Spread Pairing & Export Parity

    func testMultiPageCoverClosingLockAndCrossSpreadPairingAcross5_8_12_18Photos() throws {
        let wideCG = try makeSplitPatternCGImage(width: 1600, height: 1000)
        let portraitCG = try makeSplitPatternCGImage(width: 1000, height: 1400)

        for count in [5, 8, 12, 18] {
            let frames: [SemanticFrame] = (0..<count).map { idx in
                // Give index 2 a clean wide aspect ratio >= 1.55 so offline engine emits a seamless cross-spread pair
                let isWideSpread = (idx == 2)
                return makeFrame(
                    token: "asset://c2/deck_\(count)_\(idx)",
                    aspectRatio: isWideSpread ? 1.60 : 0.75
                )
            }
            let pinnedCover = frames[count - 2].assetToken
            let pinnedClosing = frames[1].assetToken
            let framingTarget = frames[0].assetToken

            var draft = RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
            draft.photoFramingByToken[framingTarget] = .fitWhole
            draft.photoFramingByToken[pinnedClosing] = .customFocus(x: 0.20, y: 0.78)

            let snap = FolioSnapshot(
                tripId: "c2_deck_scale_\(count)",
                publishMode: .xiaohongshuCarousel,
                frames: frames,
                userLockedCoverToken: pinnedCover,
                userLockedClosingToken: pinnedClosing,
                artboardDraft: draft
            )

            let provider: (String) -> CGImage? = { tok in
                tok.hasSuffix("_2") ? wideCG : portraitCG
            }

            let deckResult = try XCTUnwrap(
                RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap, imageProvider: provider),
                "Expected offline native deck for \(count) photos"
            )
            XCTAssertEqual(deckResult.pageOutputs.first?.heroToken, pinnedCover, "[\(count) photos] Cover lock must land on page 1")
            // Last photo page (right before minimalist Colophon) hosts the locked closing photo
            let closingPhotoPage = try XCTUnwrap(deckResult.pageOutputs.last(where: { !$0.heroToken.isEmpty }))
            XCTAssertEqual(closingPhotoPage.heroToken, pinnedClosing, "[\(count) photos] Closing lock must land on closing photo page")
            XCTAssertEqual(deckResult.droppedPhotoCount, 0, "[\(count) photos] Zero photos may be silently dropped")

            // Closing photo framing override must propagate into closing photo page node
            let closingDoc = closingPhotoPage.document
            let closingPhoto = try XCTUnwrap(findPhotoNode(in: closingDoc.nodes, token: pinnedClosing))
            XCTAssertEqual(closingPhoto.focus?.x ?? -1, 0.20, accuracy: 0.01)
            XCTAssertEqual(closingPhoto.focus?.y ?? -1, 0.78, accuracy: 0.01)

            // Fit-whole photo framing override must propagate into its assigned page node
            let fitPageDoc = try XCTUnwrap(deckResult.pageOutputs.first(where: { $0.includedTokens.contains(framingTarget) })?.document)
            let fitPhoto = try XCTUnwrap(findPhotoNode(in: fitPageDoc.nodes, token: framingTarget))
            XCTAssertEqual(fitPhoto.cropIntent, .fitWhole, "[\(count) photos] fitWhole override must propagate in multi-page deck")

            // Contact Sheet cross-spread pairing invariant: left & right halves are ALWAYS paired into one full-width spread item
            let contactItems = RealPhotoArtboardEngine.buildContactSheetItems(from: deckResult.pageOutputs)
            XCTAssertEqual(deckResult.crossSpreadPlacements.count, 1, "[\(count) photos] Expected 1 cross-spread wide placement")
            let spreadItems = contactItems.filter {
                if case .crossSpreadPair = $0 { return true }
                return false
            }
            XCTAssertEqual(spreadItems.count, 1, "[\(count) photos] Contact Sheet must pair cross-spread halves into 1 spread item")

            // Total represented page indices across contactItems must cover 0..<pageOutputs.count with zero splits/omissions
            var coveredIndices: [Int] = []
            for item in contactItems {
                switch item {
                case .singlePage(let p, _, _, _):
                    coveredIndices.append(p)
                case .crossSpreadPair(let l, let r, _):
                    XCTAssertEqual(r, l + 1, "Cross-spread pair indices must be contiguous")
                    coveredIndices.append(l)
                    coveredIndices.append(r)
                }
            }
            XCTAssertEqual(coveredIndices, Array(0..<deckResult.pageOutputs.count))
        }
    }

    // MARK: 3. SurfaceStore Single-Step Undo + ProjectArchiveStore Disk Persistence Round-Trip

    @MainActor
    func testFramingAndClosingPinPersistAcrossDiskReopenAndSupportSingleStepUndo() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroC2Persist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let storageURL = tmpDir.appendingPathComponent("folio-snapshot.json")
        let frames = (0..<6).map { idx in
            makeFrame(token: "asset://c2/persist_\(idx)", aspectRatio: idx == 2 ? 1.6 : 0.75)
        }

        let store = SurfaceStore(storageURL: storageURL, autoLoadBuiltInIfEmpty: false)
        var initialSnap = FolioSnapshot(
            tripId: "c2_user_persist_roll",
            title: "周末街拍",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        initialSnap.projectRevision = 1
        store.snapshot = initialSnap
        store.persistToDisk()

        let coverTok = frames[3].assetToken
        let closingTok = frames[4].assetToken
        let focusTok = frames[0].assetToken
        let fitTok = frames[1].assetToken

        // Pin cover, pin closing, apply customFocus, apply fitWhole
        store.setCoverAsset(assetToken: coverTok)
        store.setClosingAsset(assetToken: closingTok)
        store.setPhotoFraming(.customFocus(x: 0.22, y: 0.68), forAssetToken: focusTok)
        store.setPhotoFraming(.fitWhole, forAssetToken: fitTok)

        XCTAssertEqual(store.snapshot.userLockedCoverToken, coverTok)
        XCTAssertEqual(store.snapshot.userLockedClosingToken, closingTok)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().framingOverride(for: focusTok), .customFocus(x: 0.22, y: 0.68))
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().framingOverride(for: fitTok), .fitWhole)

        // Reopen from disk via fresh SurfaceStore instance
        let reopened = SurfaceStore(storageURL: storageURL, autoLoadBuiltInIfEmpty: false)
        XCTAssertEqual(reopened.snapshot.userLockedCoverToken, coverTok)
        XCTAssertEqual(reopened.snapshot.userLockedClosingToken, closingTok)
        XCTAssertEqual(reopened.snapshot.resolvedArtboardDraft().framingOverride(for: focusTok), .customFocus(x: 0.22, y: 0.68))
        XCTAssertEqual(reopened.snapshot.resolvedArtboardDraft().framingOverride(for: fitTok), .fitWhole)

        // Single-step undo must cleanly unwind fitWhole -> customFocus -> closingPin -> coverPin
        XCTAssertTrue(store.undoLastAction())
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().framingOverride(for: fitTok), .auto)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().framingOverride(for: focusTok), .customFocus(x: 0.22, y: 0.68))

        XCTAssertTrue(store.undoLastAction())
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().framingOverride(for: focusTok), .auto)
        XCTAssertEqual(store.snapshot.userLockedClosingToken, closingTok)

        XCTAssertTrue(store.undoLastAction())
        XCTAssertNil(store.snapshot.userLockedClosingToken)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, coverTok)
    }

    // MARK: 4. Daylight No-EXIF Photos Never Fall Into「夜色 / 墨夜」

    func testDaylightNoEXIFPhotoNeverFallsIntoNightWords() {
        // Daytime portrait wearing a dark coat (low-luminance primary swatch #1D1F22, no EXIF date)
        let darkCoatDayPortrait = makeFrame(
            token: "asset://c2/day_dark_coat",
            aspectRatio: 0.75,
            scene: .daylight,
            palette: ["#1D1F22", "#CFCAC2", "#8E99A2"],
            toneProfile: ToneProfile(highlightRatio: 0.28, midtoneRatio: 0.46, shadowRatio: 0.26, keyMood: .balanced),
            containsPortrait: true
        )

        let macro = RealPhotoArtboardEngine.editorialMacroAnchor(
            authenticDate: nil,
            heroFrame: darkCoatDayPortrait
        )
        XCTAssertFalse(macro.contains("夜色"), "Daylight no-EXIF photo must never get 夜色 macro anchor: \(macro)")
        XCTAssertFalse(macro.contains("墨夜"), "Daylight no-EXIF photo must never get 墨夜 macro anchor: \(macro)")

        let detected = RealPhotoArtboardEngine.detectScene(frames: [darkCoatDayPortrait], localMetadata: [:])
        let titles = RealPhotoArtboardEngine.generateFactualTitleCandidates(
            frames: [darkCoatDayPortrait],
            heroFrame: darkCoatDayPortrait,
            localMetadata: [:],
            authenticDate: nil,
            detectedScene: detected
        )
        for title in titles {
            XCTAssertFalse(title.contains("夜色"), "Daylight no-EXIF title must never contain 夜色: \(titles)")
            XCTAssertFalse(title.contains("墨夜"), "Daylight no-EXIF title must never contain 墨夜: \(titles)")
        }

        // True low-key night scene without EXIF should honestly allow night title candidate (while macro stays restrained FOLIO)
        let genuineNight = makeFrame(
            token: "asset://c2/genuine_night",
            aspectRatio: 1.5,
            scene: .nightScene,
            palette: ["#16181D", "#20232B"],
            toneProfile: ToneProfile(highlightRatio: 0.06, midtoneRatio: 0.22, shadowRatio: 0.72, keyMood: .lowKey),
            containsPortrait: false
        )
        let nightTitles = RealPhotoArtboardEngine.generateFactualTitleCandidates(
            frames: [genuineNight],
            heroFrame: genuineNight,
            localMetadata: [:],
            authenticDate: nil,
            detectedScene: RealPhotoArtboardEngine.detectScene(frames: [genuineNight], localMetadata: [:])
        )
        XCTAssertTrue(nightTitles.contains(where: { $0.contains("夜色") }))
    }
}
