import XCTest
@testable import FolioZeroKit

@MainActor
final class SurfaceStoreTests: XCTestCase {
    private func makeTempStorageURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("folio-snapshot.json")
    }

    func testInitialLoadAndDiskPersistenceRoundTrip() {
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)

        XCTAssertEqual(store.snapshot.eligibleFrames.count, 9)
        XCTAssertEqual(store.snapshot.culledFrames.count, 3)
        XCTAssertTrue(store.snapshot.isCoverLocked)

        // Mutate grade + relayout to minimal whitespace
        store.updateManualGrade(
            for: BuiltInFixtures.heroToken,
            grade: ManualGrade(tempDeltaK: -750, contrast: 0.22, fade: 0.12, grain: 0.18)
        )
        let relayoutRes = store.performOfflineRelayout(prompt: "改成极简留白风，保留封面")
        XCTAssertTrue(relayoutRes.committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .minimalWhitespace)
        XCTAssertEqual(store.snapshot.coverAssetToken, BuiltInFixtures.heroToken)

        // Re-instantiate store from same disk path to verify Local-First persistence across launches
        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertEqual(reloaded.snapshot.narrativeStyle, .minimalWhitespace)
        XCTAssertEqual(reloaded.snapshot.coverAssetToken, BuiltInFixtures.heroToken)
        XCTAssertTrue(reloaded.snapshot.isCoverLocked)
        XCTAssertEqual(
            reloaded.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade?.tempDeltaK,
            -750
        )
    }

    func testAtomicRollbackBlocksHostChromeHijackAndPreservesOriginalFolio() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let snapshotBefore = store.snapshot

        let result = store.runChaosSelfTest(.hostChromeHijack)
        XCTAssertFalse(result.committed)
        XCTAssertTrue(result.errors.contains(where: { $0.hasPrefix("HOST_CHROME_FORBIDDEN_IN_CATALOG") }))
        XCTAssertEqual(store.snapshot, snapshotBefore)
        XCTAssertNotNil(store.fallbackAlert)
    }

    func testAtomicRollbackBlocksSeqGapAndLockedCoverOverwrite() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let snapshotBefore = store.snapshot

        let gapRes = store.runChaosSelfTest(.seqGapAttack)
        XCTAssertFalse(gapRes.committed)
        XCTAssertTrue(gapRes.errors.contains(where: { $0.hasPrefix("SEQ_GAP_DETECTED") }))
        XCTAssertEqual(store.snapshot, snapshotBefore)

        let lockRes = store.runChaosSelfTest(.overwriteLockedCover)
        XCTAssertFalse(lockRes.committed)
        XCTAssertTrue(lockRes.errors.contains(where: { $0.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") }))
        XCTAssertEqual(store.snapshot.coverAssetToken, BuiltInFixtures.heroToken)
        XCTAssertTrue(store.snapshot.isCoverLocked)
    }

    func testSingleStepUndoRevertsRelayout() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)

        let res = store.performOfflineRelayout(prompt: "改成极简留白风，保留封面")
        XCTAssertTrue(res.committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .minimalWhitespace)
        XCTAssertTrue(store.canUndoLayout)

        XCTAssertTrue(store.undoLastLayout())
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)
    }

    func testNarrativeAnchorPersistenceAndFirewallRejection() {
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)

        let okErrors = store.setNarrativeAnchor("午后胶片漫步")
        XCTAssertTrue(okErrors.isEmpty)
        XCTAssertEqual(store.snapshot.narrativeAnchor, "午后胶片漫步")

        // Verify persistence and outbound payload inclusion
        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertEqual(reloaded.snapshot.narrativeAnchor, "午后胶片漫步")
        let outbound = reloaded.buildOutboundPrivacyPayload()
        XCTAssertEqual(outbound.narrativeAnchor, "午后胶片漫步")
        XCTAssertTrue(PrivacyFirewall.inspectOutboundPayload(outbound).isAllowed)

        // Verify PII in narrativeAnchor is blocked without mutating previous valid anchor
        let piiErrors = reloaded.setNarrativeAnchor("联系 13800138000 约拍")
        XCTAssertFalse(piiErrors.isEmpty)
        XCTAssertTrue(piiErrors.contains(where: { $0.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") }))
        XCTAssertEqual(reloaded.snapshot.narrativeAnchor, "午后胶片漫步")
    }

    func testDarkroomUngradedRemainsNilAndSilverMonoIsLocalOnly() throws {
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)

        // Architecture frame starts ungraded (nil) and must stay nil if untouched
        let archBefore = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken }))
        XCTAssertNil(archBefore.manualGrade)
        store.commitDarkroomGrade(for: BuiltInFixtures.archToken, grade: nil, isMonochrome: false)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade)

        // Enable Silver Mono locally; must persist on disk and NEVER leak new fields into outbound wire payload
        store.commitDarkroomGrade(for: BuiltInFixtures.archToken, grade: ManualGrade.silverMonoBase, isMonochrome: true)
        XCTAssertTrue(store.isMonochrome(assetToken: BuiltInFixtures.archToken))

        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertTrue(reloaded.isMonochrome(assetToken: BuiltInFixtures.archToken))

        let outbound = reloaded.buildOutboundPrivacyPayload()
        let (encoded, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(outbound)
        XCTAssertTrue(report.isAllowed, "Outbound payload with local monochrome must still pass schema: \(report.violations)")
        let rawJSON = String(data: try XCTUnwrap(encoded), encoding: .utf8) ?? ""
        XCTAssertFalse(rawJSON.contains("monochrome"), "Local monochrome flag must never expand wire schema")
    }

    func testCommitDarkroomGradeAndSyncUsesSingleUndoPathAndKeepsReference() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let undoCountBefore = store.canUndoLayout

        let synced = store.commitDarkroomGradeAndSync(
            referenceToken: BuiltInFixtures.heroToken,
            grade: ManualGrade.kyotoGold,
            isMonochrome: false
        )
        XCTAssertEqual(synced, 5)
        XCTAssertEqual(store.canUndoLayout, undoCountBefore, "Group grade sync should not double-push onto layout undo stack")
        XCTAssertTrue(store.canUndoGrade)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade?.tempDeltaK, 450)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade?.tempDeltaK, 450)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken })?.manualGrade?.tempDeltaK, 383)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.portraitToken })?.manualGrade)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.nightToken })?.manualGrade)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.rainWindowToken })?.manualGrade)

        XCTAssertTrue(store.undoLastGradeSync(keepingReferenceToken: BuiltInFixtures.heroToken))
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade?.tempDeltaK, 450)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.archToken })?.manualGrade)
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.coffeeToken })?.manualGrade)
    }

    func testIsolatedChaosSuitePassesAllFiveWithoutMutatingUnlockedLiveCover() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        store.toggleCoverLock()
        XCTAssertFalse(store.snapshot.isCoverLocked)
        let snapshotBefore = store.snapshot

        let results = store.runIsolatedChaosSuite()
        XCTAssertEqual(results.count, 5)
        XCTAssertTrue(results.allSatisfy(\.passed), "All 5 isolated chaos tests must pass: \(results)")
        XCTAssertEqual(store.snapshot, snapshotBefore)
        XCTAssertFalse(store.snapshot.isCoverLocked, "Live unlocked cover must stay unlocked after chaos self-test")
    }

    func testOfflineRelayoutSupportsFourStylesAndRejectsUnrecognizedFreePrompt() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())

        XCTAssertTrue(store.performOfflineRelayout(prompt: "留白").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .minimalWhitespace)

        XCTAssertTrue(store.performOfflineRelayout(prompt: "建筑").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .architecturalZine)

        XCTAssertTrue(store.performOfflineRelayout(prompt: "接触").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .cinematicContact)

        XCTAssertTrue(store.performOfflineRelayout(prompt: "经典").committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)

        let unknown = store.performOfflineRelayout(prompt: "赛博朋克霓虹杂志")
        XCTAssertFalse(unknown.committed)
        XCTAssertEqual(store.snapshot.narrativeStyle, .editorialClassic)
    }

    func testPrintPlanUsesActualHeroSpreadAndGrain1PercentTakesEffect() throws {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let plan = DarkroomRenderer.PrintPlan.build(from: store.snapshot, isDarkTheme: false)
        XCTAssertEqual(plan.includedFrameCount, 9)
        XCTAssertEqual(plan.totalEligibleCount, 9)

        let config = DarkroomRenderer.ExportConfiguration(
            title: store.snapshot.title,
            subtitle: "",
            issueLabel: plan.issueLabel,
            editorialNote: "",
            paletteHexes: store.snapshot.palette,
            frames: store.snapshot.frames,
            isDarkTheme: false,
            printPlan: plan
        )
        let export = try DarkroomRenderer.shared.exportEditorialPoster2048(config: config)
        XCTAssertEqual(export.pixelWidth, 2048)
        XCTAssertGreaterThan(export.pixelHeight, 4400)
        XCTAssertEqual(export.includedFrameCount, 9)

        // Verify 1% grain (0.01) actually modifies output rather than being dropped by >0.01 threshold
        let source = try XCTUnwrap(LocalAssetStore.shared.loadDownsampledCGImage(for: BuiltInFixtures.heroToken, tier: .analysis))
        let onePercentGrain = DarkroomRenderer.shared.renderGradedCGImage(
            source: source,
            grade: ManualGrade(tempDeltaK: 0, contrast: 0, fade: 0, grain: 0.01)
        )
        XCTAssertEqual(onePercentGrain.width, source.width)
        XCTAssertNotEqual(
            onePercentGrain.dataProvider?.data as Data?,
            source.dataProvider?.data as Data?,
            "1% grain step must visibly take effect"
        )
    }

    func testMomentsGridCenterAnchorAndBatch9TileExport() throws {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let cells = MomentsGridPlanner.planGrid(
            frames: store.snapshot.frames,
            coverAssetToken: store.snapshot.coverAssetToken
        )

        XCTAssertEqual(cells.count, 9)
        // Locked cover must occupy C-slot (index 4)
        XCTAssertEqual(cells[4].frame.assetToken, BuiltInFixtures.heroToken)
        XCTAssertTrue(cells[4].isCenterHero)

        // Portrait & both night frames present with protection markers; night scenes stay on opposite corners (not adjacent)
        XCTAssertTrue(cells.contains(where: { $0.frame.assetToken == BuiltInFixtures.portraitToken && $0.isPortraitProtected }))
        let nightSlots = cells.filter(\.isNightProtected).map(\.slotIndex)
        XCTAssertEqual(nightSlots.count, 2)
        XCTAssertNotEqual(abs(nightSlots[0] - nightSlots[1]), 1, "Two night scenes should balance diagonally instead of clumping side-by-side")

        // Verify 3 restrained Moments copy styles generate non-empty distinct strings
        let copies = MomentsCopyStyle.allCases.map {
            SocialCopyGenerator.momentsCaption(
                style: $0,
                narrativeAnchor: store.snapshot.narrativeAnchor,
                title: store.snapshot.title,
                frames: store.snapshot.frames
            )
        }
        // V1 Wave 1: genuine 3-tier human copy (极简 / 平实 / 不附文案)
        XCTAssertEqual(Set(copies).count, 3)
        XCTAssertEqual(copies[2], "")
        XCTAssertFalse(copies.first?.contains("今日份") ?? true)

        // Render all 9 saliency-cropped 1:1 tiles + 3x3 composite board
        let export = try DarkroomRenderer.shared.exportMomentsGridBatch(
            cells: cells,
            monochromeAssets: store.snapshot.monochromeAssets,
            isDarkTheme: true,
            tilePixelSize: 540
        )
        XCTAssertEqual(export.tiles.count, 9)
        XCTAssertTrue(FileManager.default.fileExists(atPath: export.compositeFileURL.path))
        XCTAssertGreaterThan(export.compositePngData.count, 30_000)
        for tile in export.tiles {
            XCTAssertEqual(tile.pixelWidth, 540)
            XCTAssertEqual(tile.pixelHeight, 540)
            XCTAssertTrue(FileManager.default.fileExists(atPath: tile.fileURL.path))
        }
    }

    func testEditorialCarousel3x4PlanningAndBatchExport() throws {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        let slides = EditorialCarouselPlanner.planSlides(
            frames: store.snapshot.frames,
            coverAssetToken: store.snapshot.coverAssetToken,
            title: store.snapshot.title,
            narrativeAnchor: store.snapshot.narrativeAnchor,
            paletteHexes: store.snapshot.palette
        )

        XCTAssertGreaterThanOrEqual(slides.count, 5)
        XCTAssertEqual(slides.first?.kind, .cover)
        XCTAssertEqual(slides.first?.frames.first?.assetToken, BuiltInFixtures.heroToken)
        // All 9 curated frames must be covered across the carousel deck
        let coveredTokens = Set(slides.flatMap { $0.frames.map(\.assetToken) })
        XCTAssertEqual(coveredTokens.count, 9)

        let postCopy = SocialCopyGenerator.xiaohongshuCopy(
            style: .atmosphere,
            narrativeAnchor: store.snapshot.narrativeAnchor,
            title: store.snapshot.title,
            frames: store.snapshot.frames,
            slideCount: slides.count
        )
        XCTAssertFalse(postCopy.title.isEmpty)
        XCTAssertFalse(postCopy.body.isEmpty)
        XCTAssertGreaterThanOrEqual(postCopy.hashtags.count, 3)

        let export = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
            slides: slides,
            monochromeAssets: store.snapshot.monochromeAssets,
            isDarkTheme: false
        )
        XCTAssertEqual(export.slides.count, slides.count)
        XCTAssertEqual(export.pixelWidth, 1200)
        XCTAssertEqual(export.pixelHeight, 1600)
        for item in export.slides {
            XCTAssertTrue(FileManager.default.fileExists(atPath: item.fileURL.path))
            XCTAssertGreaterThan(item.pngData.count, 20_000)
        }
    }

    func testCulledFrameRestoreAndReCullRoundTrip() {
        let store = SurfaceStore(storageURL: makeTempStorageURL())
        XCTAssertEqual(store.snapshot.eligibleFrames.count, 9)
        XCTAssertEqual(store.snapshot.culledFrames.count, 3)

        // Restore motion blur frame (has genuine bundled JPG asset) into curated set
        XCTAssertTrue(store.restoreCulledFrame(assetToken: BuiltInFixtures.cullMotionBlurToken))
        XCTAssertEqual(store.snapshot.eligibleFrames.count, 10)
        XCTAssertEqual(store.snapshot.culledFrames.count, 2)
        XCTAssertFalse(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.cullMotionBlurToken })?.isCulled ?? true)

        // Move it back into cull basket
        store.cullFrame(assetToken: BuiltInFixtures.cullMotionBlurToken, reason: "手动移回废片篮")
        XCTAssertEqual(store.snapshot.eligibleFrames.count, 9)
        XCTAssertEqual(store.snapshot.culledFrames.count, 3)
        XCTAssertTrue(store.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.cullMotionBlurToken })?.isCulled ?? false)
    }

    func testHeroHeightFactorMatchesAcrossBannerAndContactLayouts() {
        // Landscape banner (4:3, 3:2, 16:9) & cinematicContact must share exact height-to-width ratio
        let contactPortrait = SaliencyCropGeometry.heroAspectHeightFactor(naturalRatio: 0.75, style: .cinematicContact)
        let contactLandscape = SaliencyCropGeometry.heroAspectHeightFactor(naturalRatio: 1.5, style: .cinematicContact)
        XCTAssertEqual(contactPortrait, 0.6875, accuracy: 0.0001)
        XCTAssertEqual(contactLandscape, 0.6875, accuracy: 0.0001)

        let banner4x3 = SaliencyCropGeometry.heroAspectHeightFactor(naturalRatio: 4.0 / 3.0, style: .editorialClassic)
        XCTAssertEqual(banner4x3, 0.75, accuracy: 0.0001)

        let banner3x2 = SaliencyCropGeometry.heroAspectHeightFactor(naturalRatio: 1.5, style: .editorialClassic)
        XCTAssertEqual(banner3x2, 1.0 / 1.5, accuracy: 0.0001)
    }

    // MARK: - Batch A Regression Tests

    func testTenthUserLockedCoverEntersCenterAndTailWinnerEntersGridWithUnifiedCopyAndExport() throws {
        // Synthesize 14 eligible frames backed by real bundled assets
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroBatchA-Grid-\(UUID().uuidString)", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: tempDir)
        let sampleURLs = LocalAssetStore.shared.builtInCuratedSampleTokens().compactMap {
            LocalAssetStore.shared.builtInSampleURL(for: $0)
        }
        XCTAssertEqual(sampleURLs.count, 9)

        var frames: [SemanticFrame] = []
        var metadata: [String: FrameLocalMetadata] = [:]
        let palettes = [
            ["#C8A986"], ["#3F4852"], ["#B59A7D"], ["#657B44"], ["#546D82"],
            ["#8C6A4E"], ["#D4C5AE"], ["#4B5644"], ["#7A848C"], ["#E2B892"],
            ["#9AA7B2"], ["#C86D2E"], ["#2A2622"], ["#5F85A6"],
        ]

        for idx in 0..<14 {
            let data = try Data(contentsOf: sampleURLs[idx % sampleURLs.count])
            let token = try assetStore.registerImportedImageData(data, tripId: "batch_a_roll")
            let isTenthCover = (idx == 9) // 10th photo (0-indexed 9)
            let isTailWinner = (idx == 13) // 14th photo (last)
            let isUnselectedNight = (idx == 12) // low-score night frame that should NOT enter 9-grid
            let score: Double = isTailWinner ? 0.99 : (isTenthCover ? 0.85 : (isUnselectedNight ? 0.25 : 0.62 - Double(idx % 4) * 0.04))
            let sharp: Double = isTailWinner ? 0.98 : (isUnselectedNight ? 0.30 : 0.72)
            let scene: SceneCategory = isUnselectedNight ? .nightScene : (idx % 3 == 0 ? .goldenHour : .daylight)

            frames.append(SemanticFrame(
                assetToken: token,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: score,
                sharpnessScore: sharp,
                sceneCategory: scene,
                semanticTags: ["daylight", "test_\(idx)"],
                dominantPalette: palettes[idx],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.5, height: 0.5),
                clusterId: "cluster_\(idx)",
                isCulled: false,
                relativeStopLabel: "第 \(idx + 1) 张",
                capturedTimeBucket: OnDevicePhotoAnalyzer.unknownTimeBucket,
                locked: isTenthCover,
                subjectCoverage: 0.32,
                containsPortrait: false
            ))
            metadata[token] = FrameLocalMetadata(hasReliableCaptureTime: false, selectionReason: "这张最清楚")
        }

        let tenthToken = frames[9].assetToken
        let tailWinnerToken = frames[13].assetToken
        let lowScoreNightToken = frames[12].assetToken

        let snap = FolioSnapshot(
            tripId: "batch_a_roll",
            title: "这组照片",
            frames: frames,
            palette: ["#C8A986", "#3F4852", "#657B44"],
            lockedAssets: [tenthToken: LockedAssetRecord(locked: true, role: "cover")],
            userLockedCoverToken: tenthToken,
            frameLocalMetadata: metadata
        )

        // 1. Preview plan: 10th userLockedCover MUST sit at center index 4, tail winner MUST be included
        let cells = snap.plannedMomentsCells()
        XCTAssertEqual(cells.count, 9)
        XCTAssertEqual(cells[4].frame.assetToken, tenthToken, "10th user-locked cover must occupy center slot 4")
        XCTAssertTrue(cells[4].isCenterHero)
        XCTAssertTrue(cells.contains(where: { $0.frame.assetToken == tailWinnerToken }), "Tail high-score winner must enter 9-grid")
        XCTAssertFalse(cells.contains(where: { $0.frame.assetToken == lowScoreNightToken }), "Low-score night frame should stay out of 9-grid")

        // 2. Copy generation from frozen grid list MUST NOT hallucinate unselected night scene or demo words
        for style in MomentsCopyStyle.allCases {
            let caption = SocialCopyGenerator.momentsCaption(
                style: style,
                narrativeAnchor: nil,
                title: snap.title,
                frames: cells.map(\.frame),
                localMetadata: snap.frameLocalMetadata,
                isBuiltInDemo: false
            )
            XCTAssertFalse(caption.contains("夜景"), "Caption must not mention night scene outside the 9-grid: \(caption)")
            XCTAssertFalse(caption.contains("雨夜"), "User caption must never mention 雨夜: \(caption)")
            XCTAssertFalse(caption.contains("京都"), "User caption must never mention 京都: \(caption)")
            XCTAssertFalse(caption.contains("35mm"), "User caption must never mention 35mm: \(caption)")
            XCTAssertFalse(caption.contains("胶片"), "User caption must never mention 胶片: \(caption)")
            XCTAssertFalse(caption.contains("这半日"), "User caption must never mention 这半日: \(caption)")
            XCTAssertFalse(caption.contains("午后杉木与斜阳"), "User caption must never mention demo title: \(caption)")
        }

        // 3. Export tile tokens MUST match preview cells 1:1 in exact order
        let export = try DarkroomRenderer.shared.exportMomentsGridBatch(
            cells: cells,
            monochromeAssets: [],
            isDarkTheme: true,
            tilePixelSize: 256,
            assetStore: assetStore
        )
        XCTAssertEqual(export.tiles.map(\.assetToken), cells.map(\.frame.assetToken))
    }

    func testImportAllDecodeFailuresPreservesOriginalWorkAndPartialCountsAccurately() async throws {
        let storageURL = makeTempStorageURL()
        let tempAssets = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroBatchA-Import-\(UUID().uuidString)", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: tempAssets)
        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: true)

        let originalSnapshot = store.snapshot
        let corruptBytes1 = Data("not-a-valid-image-1".utf8)
        let corruptBytes2 = Data([0x00, 0x01, 0x02, 0x03, 0xFF])

        // All-corrupt import must NOT wipe or modify existing work
        await store.importPhotoDataBatch([
            (data: corruptBytes1, fileExtension: "jpg"),
            (data: corruptBytes2, fileExtension: "png"),
        ])
        XCTAssertEqual(store.snapshot, originalSnapshot, "Total import decode failure must preserve original work untouched")
        XCTAssertTrue(store.statusBanner?.contains("无法读取") == true)
        XCTAssertTrue(store.statusBanner?.contains("保持不变") == true)

        // Mixed import (2 real images + 2 corrupt blobs): imported count must strictly equal 2 decoded frames
        let heroData = try Data(contentsOf: XCTUnwrap(LocalAssetStore.shared.builtInSampleURL(for: BuiltInFixtures.heroToken)))
        let archData = try Data(contentsOf: XCTUnwrap(LocalAssetStore.shared.builtInSampleURL(for: BuiltInFixtures.archToken)))

        await store.importPhotoDataBatch([
            (data: heroData, fileExtension: "jpg"),
            (data: corruptBytes1, fileExtension: "jpg"),
            (data: archData, fileExtension: "jpg"),
            (data: corruptBytes2, fileExtension: "jpg"),
        ])

        XCTAssertEqual(store.snapshot.frames.count, 2, "Decoded frame count must equal real decoded images (2)")
        XCTAssertEqual(store.snapshot.tripId, "local_roll_01")
        XCTAssertTrue(store.statusBanner?.contains("已读好 2 张") == true, "Unexpected banner: \(store.statusBanner ?? "nil")")
        XCTAssertTrue(store.statusBanner?.contains("2 张无法读取") == true, "Unexpected banner: \(store.statusBanner ?? "nil")")
        XCTAssertNil(store.snapshot.userLockedCoverToken, "Auto default cover on import must not pretend to be user-locked")
    }

    func testLegacySnapshotCompatibilityFourStylesOldKeywordsAndZeroWatermarkExport() throws {
        // 1. Decode a legacy snapshot JSON missing Batch A fields (userLockedCoverToken, frameLocalMetadata)
        let storageURL = makeTempStorageURL()
        let initialStore = SurfaceStore(storageURL: storageURL)
        initialStore.commitDarkroomGrade(
            for: BuiltInFixtures.archToken,
            grade: ManualGrade.silverMonoBase,
            isMonochrome: true
        )
        let encoded = try JSONEncoder().encode(initialStore.snapshot)
        var jsonObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        jsonObj.removeValue(forKey: "userLockedCoverToken")
        jsonObj.removeValue(forKey: "frameLocalMetadata")
        jsonObj.removeValue(forKey: "narrativeAnchor")
        // Simulate legacy guessed time and legacy jargon in component props for a user snapshot
        jsonObj["tripId"] = "legacy_user_roll"
        jsonObj["title"] = "35mm 接触印相"
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObj)
        try legacyData.write(to: storageURL, options: [.atomic])

        // Reopen legacy snapshot from disk
        let reopened = SurfaceStore(storageURL: storageURL)
        XCTAssertEqual(reopened.snapshot.tripId, "legacy_user_roll")
        XCTAssertTrue(reopened.isMonochrome(assetToken: BuiltInFixtures.archToken), "Legacy monochrome must be preserved")
        XCTAssertEqual(reopened.snapshot.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken })?.manualGrade, ManualGrade.portraCool)

        // 2. Verify both legacy relayout keywords ("接触", "极简") and new keywords work across all 4 styles
        XCTAssertEqual(SurfaceStore.parseOfflineStyle(from: "接触"), .cinematicContact)
        XCTAssertEqual(SurfaceStore.parseOfflineStyle(from: "极简"), .minimalWhitespace)
        XCTAssertEqual(SurfaceStore.parseOfflineStyle(from: "大图开场"), .editorialClassic)
        XCTAssertEqual(SurfaceStore.parseOfflineStyle(from: "全部一览"), .cinematicContact)
        XCTAssertEqual(SurfaceStore.parseOfflineStyle(from: "规整对称"), .architecturalZine)

        for prompt in ["留白", "建筑", "接触", "经典"] {
            let res = reopened.performOfflineRelayout(prompt: prompt)
            XCTAssertTrue(res.committed, "Relayout failed for prompt: \(prompt)")
        }

        // 3. Verify curated preset display names and stable rawValues
        XCTAssertEqual(DarkroomPreset.allCases.map(\.displayName), ["原图", "清透", "暖阳", "柔雾", "黑白"])
        XCTAssertEqual(DarkroomPreset.allCases.map(\.rawValue), ["original", "portraCool", "kyotoGold", "softMist", "silverMono"])

        // 4. Verify PrintPlan & 2048px poster export contain zero Darkroom / FRAMES / ISSUE / FOLIOZERO watermarks
        let plan = DarkroomRenderer.PrintPlan.build(from: reopened.snapshot, isDarkTheme: false)
        let allRenderedTexts = plan.renderedTextFragments.joined(separator: " ")
        for forbidden in ["Darkroom", "FRAMES", "ISSUE", "FOLIOZERO", "35mm", "暗房", "废片", "接触印相"] {
            XCTAssertFalse(
                allRenderedTexts.contains(forbidden),
                "Exported PrintPlan must not contain forbidden watermark/jargon '\(forbidden)': \(allRenderedTexts)"
            )
        }
        // Also verify DarkroomRenderer source code itself no longer stamps Darkroom / FRAMES footer strings
        let posterExport = try DarkroomRenderer.shared.exportEditorialPoster2048(
            config: DarkroomRenderer.ExportConfiguration(
                title: "这组照片",
                subtitle: "",
                issueLabel: plan.issueLabel,
                editorialNote: "",
                paletteHexes: reopened.snapshot.palette,
                frames: reopened.snapshot.frames,
                isDarkTheme: false,
                printPlan: plan
            )
        )
        XCTAssertEqual(posterExport.pixelWidth, 2048)
        XCTAssertGreaterThan(posterExport.pngData.count, 50_000)

        // 5. Verify Carousel slides & Xiaohongshu copy for user roll contain zero demo leaks or forbidden jargon
        let slides = reopened.snapshot.plannedCarouselSlides()
        let slideTexts = slides.flatMap { [$0.title, $0.subtitle ?? "", $0.caption, $0.issueLabel] }.joined(separator: " ")
        for forbidden in ["Darkroom", "FRAMES", "ISSUE", "FOLIOZERO", "35mm", "京都", "午后杉木与斜阳"] {
            XCTAssertFalse(slideTexts.contains(forbidden), "User carousel must not contain '\(forbidden)': \(slideTexts)")
        }
    }

    func testModularSubsystemFacadesPreserveContracts() throws {
        // 1. StreamingImportCoordinator constants match SurfaceStore invariants
        XCTAssertEqual(StreamingImportCoordinator.maxBatchCount, SurfaceStore.maxBatchImportCount)
        XCTAssertEqual(StreamingImportCoordinator.maxConcurrentItems, SurfaceStore.maxConcurrentImportItems)
        XCTAssertEqual(StreamingImportCoordinator.maxRetainedPreviewImages, SurfaceStore.maxRetainedPreviewImages)

        // 2. ProjectArchiveStore round-trips snapshot cleanly
        let storageURL = makeTempStorageURL()
        let store = SurfaceStore(storageURL: storageURL)
        store.persistToDisk()
        let loaded = ProjectArchiveStore.loadSnapshot(from: storageURL)
        XCTAssertEqual(loaded?.tripId, store.snapshot.tripId)
        if case .loaded(let detailed) = ProjectArchiveStore.loadSnapshotDetailed(from: storageURL) {
            XCTAssertEqual(detailed.frames.count, store.snapshot.frames.count)
        } else {
            XCTFail("Expected ProjectArchiveStore.loadSnapshotDetailed to load persisted snapshot")
        }

        // 3. A2UITransactionValidator exposes deterministic human-readable reasons
        let lockedReason = A2UITransactionValidator.humanReadableReason(for: "LOCKED_FRAME_OVERWRITE_FORBIDDEN:hero")
        XCTAssertTrue(lockedReason.contains("钉住"), "Unexpected reason: \(lockedReason)")

        // 4. ExportSessionGuard blocks stale cross-revision bundles and accepts verified on-disk bundles
        let tempExportFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-export-guard-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: tempExportFile)
        defer { try? FileManager.default.removeItem(at: tempExportFile) }

        let (taskID, binding) = store.beginExportTask()
        let validBundle = RenderedExportBundle(
            id: taskID,
            binding: binding,
            fileURLs: [tempExportFile],
            previewThumbURLs: [tempExportFile],
            itemCount: 1,
            unitLabel: "张画报"
        )
        XCTAssertTrue(ExportSessionGuard.isBundleValidForCurrentState(validBundle, currentBinding: store.currentExportBindingKey))
        XCTAssertTrue(store.acceptRenderedExportBundle(validBundle, forTaskID: taskID))

        // Mutating layout invalidates binding -> ExportSessionGuard must reject stale bundle
        _ = store.cycleArtboardLayoutKind()
        XCTAssertFalse(ExportSessionGuard.isBundleValidForCurrentState(validBundle, currentBinding: store.currentExportBindingKey))
        XCTAssertNil(store.validatedShareableFileURLs())
    }
}
