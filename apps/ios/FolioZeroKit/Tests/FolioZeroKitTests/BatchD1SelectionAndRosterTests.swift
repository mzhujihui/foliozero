import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class BatchD1SelectionAndRosterTests: XCTestCase {

    // MARK: - Deterministic Synthetic Fixtures

    private func makeSyntheticCGImage(width: Int = 1200, height: Int = 1600, seed: Int = 0) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let rBase = UInt8((40 + (seed * 67)) % 200)
        let gBase = UInt8((50 + (seed * 97)) % 200)
        let bBase = UInt8((60 + (seed * 131)) % 200)
        let freqX = max(12, 18 + (seed % 11) * 9)
        let freqY = max(12, 22 + ((seed / 3) % 9) * 11)
        let mode = seed % 5
        let boxX0 = (seed * 47) % max(1, width / 2)
        let boxY0 = (seed * 59) % max(1, height / 2)
        let boxX1 = min(width, boxX0 + width / 3)
        let boxY1 = min(height, boxY0 + height / 3)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let hitPattern: Bool = {
                    switch mode {
                    case 0: return ((x / freqX) + (y / freqY)) % 2 == 0
                    case 1: return ((x + y * 2) / freqX) % 2 == 0
                    case 2: return ((x * 2 - y + height) / freqY) % 2 == 0
                    case 3: return (x >= boxX0 && x < boxX1 && y >= boxY0 && y < boxY1) || ((x / freqX) % 3 == 0)
                    default:
                        let dx = x - (width / 2 + ((seed * 23) % 120) - 60)
                        let dy = y - (height / 2 + ((seed * 29) % 120) - 60)
                        return ((dx * dx + dy * dy) / max(1, freqX * freqY)) % 2 == 0
                    }
                }()
                if hitPattern {
                    bytes[idx] = rBase
                    bytes[idx + 1] = gBase
                    bytes[idx + 2] = bBase
                } else {
                    bytes[idx] = UInt8(255 - Int(rBase) / 2)
                    bytes[idx + 1] = UInt8(255 - Int(gBase) / 2)
                    bytes[idx + 2] = UInt8(255 - Int(bBase) / 2)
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
            throw NSError(domain: "BatchD1Test", code: 1)
        }
        return cg
    }

    private func makeJPEGData(width: Int = 360, height: Int = 480, seed: Int) throws -> Data {
        let cg = try makeSyntheticCGImage(width: width, height: height, seed: seed)
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "BatchD1Test", code: 2)
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "BatchD1Test", code: 3)
        }
        return data as Data
    }

    private func makeFrame(
        token: String,
        aspectRatio: Double = 0.75,
        aesthetics: Double = 0.80,
        sharpness: Double = 0.82,
        scene: SceneCategory = .daylight,
        palette: [String] = ["#C8A986", "#4A5A6A"],
        containsPortrait: Bool = false,
        isCulled: Bool = false
    ) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: aesthetics,
            sharpnessScore: sharpness,
            sceneCategory: scene,
            semanticTags: scene == .nightScene ? ["night", "street", "lantern"] : ["street", "architecture"],
            dominantPalette: palette,
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            clusterId: "d1_\(token)",
            isCulled: isCulled,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "unknown",
            locked: false,
            toneProfile: ToneProfile(highlightRatio: 0.22, midtoneRatio: 0.54, shadowRatio: 0.24, keyMood: scene == .nightScene ? .lowKey : .balanced),
            containsPortrait: containsPortrait,
            localCaption: nil
        )
    }

    private func collectPhotoTokens(from pages: [ArtboardDocument]) -> Set<String> {
        var tokens = Set<String>()
        func visit(_ nodes: [ArtboardNode]) {
            for node in nodes {
                switch node {
                case .photo(let p) where p.role != .decor:
                    tokens.insert(p.asset)
                case .group(let g):
                    visit(g.children)
                default:
                    break
                }
            }
        }
        for doc in pages { visit(doc.nodes) }
        return tokens
    }

    @MainActor
    private func makeTempStore() throws -> (store: SurfaceStore, assetStore: LocalAssetStore, storageURL: URL, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroD1Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        return (store, assetStore, storageURL, { try? FileManager.default.removeItem(at: dir) })
    }

    // MARK: 1. Full Scale Sweep: 5, 9, 14, 18, 19, 20, 50, 100 Photos

    func testMultiPageRosterAndPaginationAcross5_9_14_18_19_20_50_100Photos() throws {
        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 7)
        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 11)
        let baseTimestamp = Date(timeIntervalSince1970: 1_760_000_000).timeIntervalSince1970

        for count in [5, 9, 14, 18, 19, 20, 50, 100] {
            var frames: [SemanticFrame] = []
            var metaByToken: [String: FrameLocalMetadata] = [:]
            for idx in 0..<count {
                let tok = String(format: "asset://d1/scale_%03d_%03d", count, idx)
                let isWide = (idx == 2 || idx == count - 2)
                frames.append(makeFrame(
                    token: tok,
                    aspectRatio: isWide ? 1.60 : 0.75,
                    aesthetics: 0.70 + Double(idx % 7) * 0.03,
                    sharpness: 0.75 + Double(idx % 5) * 0.04,
                    scene: idx >= max(0, count - 3) ? .nightScene : .daylight
                ))
                metaByToken[tok] = FrameLocalMetadata(
                    capturedTimestamp: baseTimestamp + Double(idx) * 300.0,
                    hasReliableCaptureTime: true
                )
            }

            let initialOrder: [String] = count > RealPhotoArtboardEngine.offlineDeckMaxPhotoCount
                ? RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
                    eligibleFrames: frames,
                    localMetadata: metaByToken
                )
                : []

            let snap = FolioSnapshot(
                tripId: "d1_scale_\(count)",
                publishMode: .xiaohongshuCarousel,
                frames: frames,
                frameLocalMetadata: metaByToken,
                activeCarouselOrder: initialOrder,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
            )

            let provider: (String) -> CGImage? = { tok in
                (tok.hasSuffix("_002") || tok.hasSuffix(String(format: "_%03d", count - 2))) ? wideCG : portraitCG
            }

            let deckResult = try XCTUnwrap(
                RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap, imageProvider: provider),
                "Expected offline deck for \(count) photos"
            )

            let expectedTargetCount = min(RealPhotoArtboardEngine.offlineDeckMaxPhotoCount, count)
            let rosterFrames = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: snap)
            let rosterSet = Set(rosterFrames.map(\.assetToken))
            let actualNodeTokenSet = collectPhotoTokens(from: deckResult.deck.pages)
            let activeTokens = RealPhotoArtboardEngine.activeCarouselTokens(for: snap)
            let copyTokens = Set(SocialCopyGenerator.resolvedCarouselCopyFrames(for: snap).map(\.assetToken))

            XCTAssertEqual(rosterFrames.count, expectedTargetCount, "[\(count)] Roster count must match cap")
            XCTAssertEqual(actualNodeTokenSet, rosterSet, "[\(count)] Actual rendered photo nodes must equal roster set (cross-spread counted once)")
            XCTAssertEqual(activeTokens, rosterSet, "[\(count)] activeCarouselTokens must equal roster set")
            XCTAssertEqual(copyTokens, rosterSet, "[\(count)] Copy frames must equal roster set")
            XCTAssertEqual(deckResult.droppedPhotoCount, 0, "[\(count)] Zero silent drops")

            if count <= 18 {
                let allEligibleSet = Set(frames.map(\.assetToken))
                XCTAssertEqual(actualNodeTokenSet, allEligibleSet, "[\(count)] 5..18 eligible set must 100% equal rendered photo nodes")
            } else {
                let overflowCount = snap.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }.count
                XCTAssertEqual(overflowCount, count - 18, "[\(count)] Overflow replaceable count must be N - 18")
                XCTAssertEqual(snap.culledFrames.count, 0, "[\(count)] Remaining replaceable photos must never be marked culled/blurry")
            }

            XCTAssertGreaterThanOrEqual(deckResult.pageOutputs.count, 3, "[\(count)] Page count >= 3")
            XCTAssertLessThanOrEqual(deckResult.pageOutputs.count, 9, "[\(count)] Page count <= 9")
            XCTAssertEqual(deckResult.adjacentRepeatCount, 0, "[\(count)] Adjacent page layouts must never repeat")
        }
    }

    // MARK: 2. 50-Photo Roll With Final Segment All Night Scenes -> Night Guaranteed + 18 Included / 32 Replaceable

    func testFiftyPhotosWithNightFinalSegmentGuaranteesNightSelectionAnd18Plus32Split() throws {
        let baseTimestamp = Date(timeIntervalSince1970: 1_760_100_000).timeIntervalSince1970
        var frames: [SemanticFrame] = []
        var metaByToken: [String: FrameLocalMetadata] = [:]

        // Segment 17 of 18 for n = 50 covers indices [47, 48, 49].
        // Give daylight frames intentionally higher scores than night frames to prove segmentation (not naive top-18 score) rescues the finale night!
        let lastSegmentStart = (17 * 50) / 18 // 47
        var lastSegmentNightTokens = Set<String>()

        for idx in 0..<50 {
            let tok = String(format: "asset://d1/trip50_%02d", idx)
            let isLastSegmentNight = idx >= lastSegmentStart
            if isLastSegmentNight { lastSegmentNightTokens.insert(tok) }
            frames.append(makeFrame(
                token: tok,
                aspectRatio: idx == 10 ? 1.60 : 0.75,
                aesthetics: isLastSegmentNight ? (0.62 + Double(idx - lastSegmentStart) * 0.02) : 0.92,
                sharpness: isLastSegmentNight ? 0.65 : 0.93,
                scene: isLastSegmentNight ? .nightScene : .daylight
            ))
            metaByToken[tok] = FrameLocalMetadata(
                capturedTimestamp: baseTimestamp + Double(idx) * 420.0,
                hasReliableCaptureTime: true
            )
        }

        let order = RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
            eligibleFrames: frames,
            localMetadata: metaByToken
        )
        XCTAssertEqual(order.count, 50)

        let snap = FolioSnapshot(
            tripId: "d1_50_night",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: metaByToken,
            activeCarouselOrder: order,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )

        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 3)
        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 4)
        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(
                from: snap,
                imageProvider: { $0.hasSuffix("_10") ? wideCG : portraitCG }
            )
        )

        let activeTokens = RealPhotoArtboardEngine.activeCarouselTokens(for: snap)
        let renderedTokens = collectPhotoTokens(from: deckResult.deck.pages)
        let overflowReplaceable = snap.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }

        XCTAssertEqual(activeTokens.count, 18)
        XCTAssertEqual(renderedTokens, activeTokens)
        XCTAssertEqual(overflowReplaceable.count, 32, "50 eligible roll must have exact 18 included + 32 replaceable")
        XCTAssertEqual(snap.culledFrames.count, 0, "Remaining 32 photos must stay replaceable, never culled/blurry")

        let selectedFinalNights = renderedTokens.intersection(lastSegmentNightTokens)
        XCTAssertEqual(selectedFinalNights.count, 1, "Final night segment [47..49] must have its best representative included")
        // Index 49 has highest score among [47, 48, 49]
        XCTAssertTrue(renderedTokens.contains("asset://d1/trip50_49"))
    }

    // MARK: 3. Codex Counterexample #1 Exact Reproduction & End-to-End Parity

    @MainActor
    func testCodexCounterexample1Swap20IntoCoverAndLock19AsClosingAchieves100PercentRosterParity() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 19)
        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 20)

        var frames: [SemanticFrame] = []
        for idx in 1...20 {
            let jpeg = try makeJPEGData(width: idx == 5 ? 480 : 360, height: idx == 5 ? 300 : 480, seed: idx)
            let tok = try env.assetStore.registerImportedImageData(jpeg, tripId: "codex_ce1")
            frames.append(makeFrame(
                token: tok,
                aspectRatio: idx == 5 ? 1.60 : 0.75,
                aesthetics: idx == 1 ? 0.96 : (0.80 - Double(idx) * 0.005),
                sharpness: idx == 1 ? 0.96 : 0.84,
                scene: idx == 20 ? .nightScene : .daylight
            ))
        }

        let f1 = frames[0].assetToken   // #1 (initial cover)
        let f18 = frames[17].assetToken // #18 (displaced when #19 is locked as closing)
        let f19 = frames[18].assetToken // #19 (locked closing)
        let f20 = frames[19].assetToken // #20 (swapped into cover replacing #1)

        var snap = FolioSnapshot(
            tripId: "codex_ce1",
            title: "二十张反例验证",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userLockedCoverToken: f1,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        snap.frames[0].locked = true
        snap.lockedAssets[f1] = LockedAssetRecord(locked: true, role: "cover", manualGrade: nil)
        env.store.snapshot = snap
        env.store.persistToDisk()

        // Step 1: Replace #1 cover with #20 from replaceable pool
        XCTAssertTrue(env.store.swapFrameInGrid(replacing: f1, with: f20))
        XCTAssertEqual(env.store.snapshot.userLockedCoverToken, f20)

        // Step 2: Lock #19 as closing page
        env.store.setClosingAsset(assetToken: f19)
        XCTAssertEqual(env.store.snapshot.userLockedClosingToken, f19)

        let currentSnap = env.store.snapshot
        let provider: (String) -> CGImage? = { tok in
            tok == frames[4].assetToken ? wideCG : portraitCG
        }

        // 1) Resolved roster pure function
        let rosterFrames = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: currentSnap)
        let rosterSet = Set(rosterFrames.map(\.assetToken))
        XCTAssertEqual(rosterFrames.count, 18)
        XCTAssertTrue(rosterSet.contains(f20), "#20 must be in active roster")
        XCTAssertTrue(rosterSet.contains(f19), "#19 must be in active roster")
        XCTAssertFalse(rosterSet.contains(f1), "Replaced #1 must not be in active roster")
        XCTAssertFalse(rosterSet.contains(f18), "Displaced #18 must move to replaceable pool")

        // 2) Actual rendered multi-page deck photo nodes (cross-spread counted once)
        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(
                from: currentSnap,
                assetStore: env.assetStore,
                imageProvider: provider
            )
        )
        let renderedNodeTokens = collectPhotoTokens(from: deckResult.deck.pages)
        XCTAssertEqual(renderedNodeTokens, rosterSet)
        XCTAssertEqual(deckResult.pageOutputs.first?.heroToken, f20, "#20 must render as P1 cover")
        XCTAssertEqual(deckResult.pageOutputs.last(where: { !$0.heroToken.isEmpty })?.heroToken, f19, "#19 must render as closing photo page")

        // 3) Pool / replacement candidates: EXACTLY 2 remaining (#18 overflow + #1 culled) and NEITHER #20 nor #19
        let activeCarouselSet = RealPhotoArtboardEngine.activeCarouselTokens(for: currentSnap)
        let overflowPool = currentSnap.eligibleFrames.filter { !activeCarouselSet.contains($0.assetToken) }
        let culledPool = currentSnap.culledFrames
        let fullPoolTokens = Set((overflowPool + culledPool).map(\.assetToken))
        XCTAssertEqual(activeCarouselSet, rosterSet)
        XCTAssertEqual(fullPoolTokens.count, 2, "Pool must hold exactly 2 remaining photos")
        XCTAssertEqual(fullPoolTokens, Set([f18, f1]))
        XCTAssertFalse(fullPoolTokens.contains(f20))
        XCTAssertFalse(fullPoolTokens.contains(f19))

        // 4) Copy generator source frames must 100% match rendered roster (and emit clean human copy without frame-count jargon)
        let copyTokens = Set(SocialCopyGenerator.resolvedCarouselCopyFrames(for: currentSnap).map(\.assetToken))
        XCTAssertEqual(copyTokens, renderedNodeTokens)
        let copyText = SocialCopyGenerator.xiaohongshuCopy(
            for: currentSnap,
            style: .atmosphere,
            slideCount: deckResult.pageOutputs.count
        ).fullCopyText
        XCTAssertFalse(copyText.isEmpty, "Plain human copy must be non-empty")
        XCTAssertFalse(copyText.contains("留此"), "Human copy must not contain software frame-count jargon")

        // 5) Whole-group preset action in multi-page mode must target exact 18 active roster (including #20 and #19, excluding #18 and #1)
        let gradedCount = env.store.applyOneTapStylePreset(.kyotoGold)
        XCTAssertEqual(gradedCount, 18)
        let gradedTokens = Set(env.store.snapshot.frames.filter { $0.manualGrade != nil }.map(\.assetToken))
        XCTAssertEqual(gradedTokens, rosterSet)

        // 6) Preview deck outputs & strict export artifact must match page count & roster 100%
        let exportOutputs = try XCTUnwrap(
            RealPhotoArtboardEngine.buildDeckOutputs(
                from: env.store.snapshot,
                assetStore: env.assetStore,
                imageProvider: provider
            )
        )
        let exportNodeTokens = collectPhotoTokens(from: exportOutputs.map(\.document))
        XCTAssertEqual(exportNodeTokens, renderedNodeTokens)

        let exportedArtifact = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(
            from: env.store.snapshot,
            assetStore: env.assetStore,
            imageProvider: provider
        )
        XCTAssertEqual(exportedArtifact.fileURLs.count, exportOutputs.count)
        for url in exportedArtifact.fileURLs {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
    }

    // MARK: 4. Regular Interior Pages Preserve Original Segments (No Cross-Page Aspect Reshuffling)

    func testRegularInteriorPagesPreserveOriginalContiguousSegmentsEvenWithCinemaSequencePages() throws {
        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 31)
        let wideCG = try makeSyntheticCGImage(width: 1600, height: 1000, seed: 32)

        // Build 14 ordered photos:
        // - Index 0: cover (locked)
        // - Index 1..6: early morning portraits/verticals (0.75)
        // - Index 7..12: late dusk/night wide landscape cinema frames (1.55) -> triggers .cinemaSequence interior page(s)!
        // - Index 13: closing finale (locked)
        var frames: [SemanticFrame] = []
        for idx in 0..<14 {
            let tok = String(format: "asset://d1/seg_%02d", idx)
            let isLateWide = (idx >= 7 && idx <= 12)
            frames.append(makeFrame(
                token: tok,
                aspectRatio: isLateWide ? 1.55 : 0.75,
                aesthetics: 0.80,
                sharpness: 0.82,
                scene: isLateWide ? .nightScene : .daylight
            ))
        }

        let coverTok = frames[0].assetToken
        let closingTok = frames[13].assetToken
        let snap = FolioSnapshot(
            tripId: "d1_segment_order",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userLockedCoverToken: coverTok,
            userLockedClosingToken: closingTok,
            activeCarouselOrder: frames.map(\.assetToken),
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .darkroomNoir)
        )

        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(
                from: snap,
                imageProvider: { tok in
                    let idx = Int(tok.suffix(2)) ?? 0
                    return (idx >= 7 && idx <= 12) ? wideCG : portraitCG
                }
            )
        )

        let indexByToken = Dictionary(uniqueKeysWithValues: frames.enumerated().map { ($0.element.assetToken, $0.offset) })
        let crossTokens = Set(deckResult.crossSpreadPlacements.map(\.assetToken))

        // Extract regular interior pages (excluding cover page 0, closing last page, and cross-spread halves)
        var interiorPageIndexRanges: [(pageIdx: Int, minIdx: Int, maxIdx: Int)] = []
        var hasCinemaInterior = false
        for (pIdx, out) in deckResult.pageOutputs.enumerated() {
            if pIdx == 0 || pIdx == deckResult.pageOutputs.count - 1 { continue }
            if out.crossSpreadRole != nil { continue }
            if out.layoutKind == .cinemaSequence { hasCinemaInterior = true }
            let origIndices = out.includedTokens.compactMap { indexByToken[$0] }.filter { !crossTokens.contains(frames[$0].assetToken) }
            guard let lo = origIndices.min(), let hi = origIndices.max() else { continue }
            interiorPageIndexRanges.append((pIdx, lo, hi))
        }

        XCTAssertTrue(hasCinemaInterior, "Fixture must exercise at least one .cinemaSequence interior page")
        XCTAssertGreaterThanOrEqual(interiorPageIndexRanges.count, 2, "Fixture must have >= 2 regular interior pages")

        // Strict monotonic segment preservation: every earlier regular interior page's max original index
        // MUST be strictly less than the next regular interior page's min original index!
        for i in 1..<interiorPageIndexRanges.count {
            let prev = interiorPageIndexRanges[i - 1]
            let curr = interiorPageIndexRanges[i]
            XCTAssertLessThan(
                prev.maxIdx,
                curr.minIdx,
                "Regular interior page \(prev.pageIdx) [\(prev.minIdx)...\(prev.maxIdx)] must not mix frames with later page \(curr.pageIdx) [\(curr.minIdx)...\(curr.maxIdx)]"
            )
        }
        XCTAssertEqual(deckResult.adjacentRepeatCount, 0)
        XCTAssertTrue((3...9).contains(deckResult.pageOutputs.count))
    }

    // MARK: 5. Extreme Edge Cases: Locked Closing Is Top-Scoring Auto Cover, No-EXIF Order, Append Stability, Undo & Disk Reopen

    func testLockedClosingWithHighestAutoCoverScoreIsExcludedFromAutoCover() throws {
        let portraitCG = try makeSyntheticCGImage(width: 1000, height: 1400, seed: 41)
        var frames: [SemanticFrame] = []
        for idx in 0..<8 {
            let tok = "asset://d1/top_closing_\(idx)"
            // Give index 6 absurdly highest quality & portrait bonus so auto cover would pick it unless excluded!
            let isTop = (idx == 6)
            frames.append(makeFrame(
                token: tok,
                aspectRatio: 0.75,
                aesthetics: isTop ? 0.99 : 0.72,
                sharpness: isTop ? 0.99 : 0.74,
                containsPortrait: isTop
            ))
        }

        let lockedClosing = frames[6].assetToken
        let snap = FolioSnapshot(
            tripId: "d1_locked_closing_top",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            userLockedCoverToken: nil,
            userLockedClosingToken: lockedClosing,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )

        XCTAssertNotEqual(snap.coverAssetToken, lockedClosing, "Snapshot auto cover must exclude locked closing")

        let deckResult = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(from: snap, imageProvider: { _ in portraitCG })
        )
        XCTAssertNotEqual(deckResult.pageOutputs.first?.heroToken, lockedClosing, "Auto P1 cover must exclude locked closing")
        XCTAssertEqual(deckResult.pageOutputs.last(where: { !$0.heroToken.isEmpty })?.heroToken, lockedClosing, "Locked closing must stay on closing photo page")
        XCTAssertEqual(deckResult.droppedPhotoCount, 0)
        XCTAssertEqual(collectPhotoTokens(from: deckResult.deck.pages), Set(frames.map(\.assetToken)))
    }

    func testNoEXIFTimestampsPreservePickerOrderAndEarlierTieBreaker() {
        // 50 photos with NO EXIF timestamps and identical scores -> each segment must pick its earliest item in picker order
        let frames: [SemanticFrame] = (0..<50).map { idx in
            makeFrame(
                token: String(format: "asset://d1/noexif_%02d", idx),
                aesthetics: 0.80,
                sharpness: 0.80
            )
        }
        let noExifMeta: [String: FrameLocalMetadata] = Dictionary(
            uniqueKeysWithValues: frames.map { ($0.assetToken, FrameLocalMetadata(capturedTimestamp: nil, hasReliableCaptureTime: false)) }
        )

        let order = RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
            eligibleFrames: frames,
            localMetadata: noExifMeta
        )
        XCTAssertEqual(order.count, 50)

        let expectedFirst18: [String] = (0..<18).map { seg in
            let start = (seg * 50) / 18
            return frames[start].assetToken
        }
        XCTAssertEqual(Array(order.prefix(18)), expectedFirst18, "No-EXIF tie-break must strictly follow picker order and pick earliest in each segment")
    }

    @MainActor
    func testContinuousAppendsNeverSilentlyReselectOrOverwriteRoster() async throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        // 1) Fresh import of 10 photos (<= 18, all kept, no segmented reselection)
        let batch1: [(Data, String)] = try (0..<10).map { (try makeJPEGData(seed: 100 + $0), "jpg") }
        await env.store.importStreamingPhotoBatch(items: batch1, createNewProject: true)
        let firstBatchTokens = env.store.snapshot.eligibleFrames.map(\.assetToken)
        XCTAssertGreaterThanOrEqual(firstBatchTokens.count, 5)
        XCTAssertTrue(env.store.snapshot.activeCarouselOrder.isEmpty, "<=18 fresh roll must keep activeCarouselOrder empty")

        // 2) Append 6 more photos, then append 8 more (crossing >18 total) -> must NOT trigger silent segmented reselection
        let batch2: [(Data, String)] = try (0..<6).map { (try makeJPEGData(seed: 200 + $0), "jpg") }
        await env.store.importStreamingPhotoBatch(items: batch2, createNewProject: false)
        let rosterAfterAppend1 = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)

        let batch3: [(Data, String)] = try (0..<8).map { (try makeJPEGData(seed: 300 + $0), "jpg") }
        await env.store.importStreamingPhotoBatch(items: batch3, createNewProject: false)
        let rosterAfterAppend2 = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)

        XCTAssertTrue(env.store.snapshot.activeCarouselOrder.isEmpty, "Appending photos must never silently overwrite activeCarouselOrder with a segmented reselect")
        // Every token that was already in the <=18 roster after append 1 stays in its exact leading prefix position!
        let preservedPrefixCount = min(rosterAfterAppend1.count, rosterAfterAppend2.count)
        XCTAssertEqual(Array(rosterAfterAppend2.prefix(preservedPrefixCount)), Array(rosterAfterAppend1.prefix(preservedPrefixCount)))

        // 3) Fresh large roll (>18): establish segmented 18, then append 4 more -> original 18 order stays 100% frozen!
        var manualLargeFrames: [SemanticFrame] = []
        for idx in 0..<22 {
            let jpeg = try makeJPEGData(seed: 400 + idx)
            let tok = try env.assetStore.registerImportedImageData(jpeg, tripId: "large_append_freeze")
            manualLargeFrames.append(makeFrame(token: tok, aesthetics: 0.78 + Double(idx % 4) * 0.04))
        }
        let initialSegOrder = RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
            eligibleFrames: manualLargeFrames,
            localMetadata: [:]
        )
        env.store.snapshot = FolioSnapshot(
            tripId: "large_append_freeze",
            publishMode: .xiaohongshuCarousel,
            frames: manualLargeFrames,
            activeCarouselOrder: initialSegOrder
        )
        env.store.persistToDisk()
        let frozen18BeforeAppend = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)
        XCTAssertEqual(frozen18BeforeAppend.count, 18)

        let extra4: [(Data, String)] = try (0..<4).map { (try makeJPEGData(seed: 500 + $0), "jpg") }
        await env.store.importStreamingPhotoBatch(items: extra4, createNewProject: false)
        let frozen18AfterAppend = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)
        XCTAssertEqual(frozen18AfterAppend, frozen18BeforeAppend, "Appending to a large roll must never alter the existing 18-photo roster")

        // Changing film / style pack must also never alter the roster
        env.store.setFilmLUTOverride(.kodakPortra400)
        XCTAssertEqual(
            RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken),
            frozen18BeforeAppend
        )
    }

    @MainActor
    func testSingleStepUndoAndDiskPersistencePreserveExactRosterAndSummaryCounts() throws {
        let env = try makeTempStore()
        defer { env.cleanup() }

        var frames: [SemanticFrame] = []
        for idx in 0..<25 {
            let jpeg = try makeJPEGData(seed: 600 + idx)
            let tok = try env.assetStore.registerImportedImageData(jpeg, tripId: "d1_persist_25")
            frames.append(makeFrame(token: tok, aesthetics: 0.75 + Double(idx % 5) * 0.04))
        }
        let segOrder = RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
            eligibleFrames: frames,
            localMetadata: [:]
        )
        env.store.snapshot = FolioSnapshot(
            tripId: "d1_persist_25",
            title: "大卷持久化测试",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            activeCarouselOrder: segOrder,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .coverBleed, stylePack: .warmCotton)
        )
        env.store.persistToDisk()

        // Summary must accurately distinguish eligible (25) vs included (18)
        let summaryBefore = try XCTUnwrap(env.store.projectSummaries.first(where: { $0.projectId == "d1_persist_25" }))
        XCTAssertEqual(summaryBefore.selectedPhotoCount, 25)
        XCTAssertEqual(summaryBefore.effectiveIncludedPhotoCount, 18)

        let initialRoster = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)
        let oldCover = try XCTUnwrap(env.store.snapshot.coverAssetToken)
        let replacementFromPool = try XCTUnwrap(frames.first(where: { !initialRoster.contains($0.assetToken) })?.assetToken)
        let closingFromPool = try XCTUnwrap(frames.last(where: { !initialRoster.contains($0.assetToken) && $0.assetToken != replacementFromPool })?.assetToken)

        // Mutate: swap replacement into cover, then lock another pool photo as closing
        XCTAssertTrue(env.store.swapFrameInGrid(replacing: oldCover, with: replacementFromPool))
        let rosterAfterSwap = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)
        XCTAssertTrue(rosterAfterSwap.contains(replacementFromPool))

        env.store.setClosingAsset(assetToken: closingFromPool)
        let rosterAfterClosing = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken)
        XCTAssertTrue(rosterAfterClosing.contains(replacementFromPool))
        XCTAssertTrue(rosterAfterClosing.contains(closingFromPool))
        XCTAssertEqual(rosterAfterClosing.count, 18)

        // Reopen from disk via fresh SurfaceStore -> 100% identical roster, locks, order & summary counts
        let reopened = SurfaceStore(storageURL: env.storageURL, assetStore: env.assetStore, autoLoadBuiltInIfEmpty: false)
        XCTAssertEqual(reopened.snapshot.userLockedCoverToken, replacementFromPool)
        XCTAssertEqual(reopened.snapshot.userLockedClosingToken, closingFromPool)
        XCTAssertEqual(
            RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: reopened.snapshot).map(\.assetToken),
            rosterAfterClosing
        )
        let reopenedSummary = try XCTUnwrap(reopened.projectSummaries.first(where: { $0.projectId == "d1_persist_25" }))
        XCTAssertEqual(reopenedSummary.selectedPhotoCount, 24, "1 replaced frame is in culled pool, 24 remain eligible")
        XCTAssertEqual(reopenedSummary.effectiveIncludedPhotoCount, 18)

        // Single-step undo unwinds closing lock -> swap cleanly back to exact initial roster
        XCTAssertTrue(env.store.undoLastAction())
        XCTAssertNil(env.store.snapshot.userLockedClosingToken)
        XCTAssertEqual(
            RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken),
            rosterAfterSwap
        )

        XCTAssertTrue(env.store.undoLastAction())
        XCTAssertEqual(
            RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: env.store.snapshot).map(\.assetToken),
            initialRoster
        )

        // Cover/closing lock conflict resolves strictly by last explicit user operation
        let conflictToken = frames[2].assetToken
        env.store.setCoverAsset(assetToken: conflictToken)
        XCTAssertEqual(env.store.snapshot.userLockedCoverToken, conflictToken)
        XCTAssertNotEqual(env.store.snapshot.userLockedClosingToken, conflictToken)

        env.store.setClosingAsset(assetToken: conflictToken)
        XCTAssertEqual(env.store.snapshot.userLockedClosingToken, conflictToken)
        XCTAssertNil(env.store.snapshot.userLockedCoverToken, "Locking same photo as closing must release cover lock")

        env.store.setCoverAsset(assetToken: conflictToken)
        XCTAssertEqual(env.store.snapshot.userLockedCoverToken, conflictToken)
        XCTAssertNil(env.store.snapshot.userLockedClosingToken, "Locking same photo as cover must release closing lock")
    }
}
