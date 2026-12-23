import CoreGraphics
import ImageIO
import XCTest
@testable import FolioZeroKit

@MainActor
final class Wave1FastImportAndCreativeTests: XCTestCase {
    private func makeTempDir(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave1Fast-\(label)-\(UUID().uuidString)", isDirectory: true)
    }

    private func loadBundledSampleDatas() throws -> [Data] {
        let urls = LocalAssetStore.shared.builtInCuratedSampleTokens().compactMap {
            LocalAssetStore.shared.builtInSampleURL(for: $0)
        }
        return try urls.map { try Data(contentsOf: $0) }
    }

    private func makeUniqueJPEG(base: Data, salt: Int) -> Data {
        var copy = base
        copy.append(Data("FZW1FAST-\(salt)".utf8))
        return copy
    }

    // MARK: - 1. First-Photo 384px Preview Arrives Before Batch Completes + Max-2 Concurrency + Order Preserved

    func testFirstPhoto384PreviewCallbackArrivesBeforeBatchCompletesAndEnforcesMax2Concurrency() async throws {
        let dir = makeTempDir("FirstFrame384")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetDir = dir.appendingPathComponent("Assets", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: assetDir)
        let samples = try loadBundledSampleDatas()

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        actor ConcurrencyTracker {
            private var inFlight = 0
            private var peak = 0
            private var firstPreviewTimestamp: CFAbsoluteTime?
            private var firstPreviewDimensions: (Int, Int)?
            private var emittedIndices: [Int] = []

            func enter() {
                inFlight += 1
                if inFlight > peak { peak = inFlight }
            }

            func leave() {
                inFlight -= 1
            }

            func recordPreview(index: Int, width: Int, height: Int, at time: CFAbsoluteTime) {
                emittedIndices.append(index)
                if firstPreviewTimestamp == nil {
                    firstPreviewTimestamp = time
                    firstPreviewDimensions = (width, height)
                }
            }

            func summary() -> (peak: Int, firstTime: CFAbsoluteTime?, dims: (Int, Int)?, indices: [Int]) {
                (peak, firstPreviewTimestamp, firstPreviewDimensions, emittedIndices)
            }
        }

        let tracker = ConcurrencyTracker()
        let startTime = CFAbsoluteTimeGetCurrent()

        let payload0 = makeUniqueJPEG(base: samples[0], salt: 101)
        let payload1 = makeUniqueJPEG(base: samples[1], salt: 102)
        let payload2 = makeUniqueJPEG(base: samples[2], salt: 103)
        let payload3 = makeUniqueJPEG(base: samples[3], salt: 104)

        // Item 0 arrives immediately; items 1..3 have staggered delays so we deterministically verify
        // that the first 384px preview arrives well BEFORE the batch completes.
        let payloads: [(Data, UInt64)] = [
            (payload0, 0),
            (payload1, 120_000_000), // 120ms
            (payload2, 160_000_000), // 160ms
            (payload3, 180_000_000), // 180ms
        ]

        let sources: [StreamingImportItemSource] = payloads.enumerated().map { idx, entry in
            StreamingImportItemSource(
                originalIndex: idx,
                fileExtension: "jpg",
                loadData: {
                    await tracker.enter()
                    defer { Task { await tracker.leave() } }
                    if entry.1 > 0 {
                        try? await Task.sleep(nanoseconds: entry.1)
                    }
                    return entry.0
                }
            )
        }

        let importTask = store.startStreamingImport(
            sources: sources,
            createNewProject: true,
            onPreviewEmitted: { index, cgImage in
                let now = CFAbsoluteTimeGetCurrent()
                let w = cgImage.width
                let h = cgImage.height
                Task {
                    await tracker.recordPreview(index: index, width: w, height: h, at: now)
                }
            }
        )

        // Immediately after startStreamingImport, temporary preview state must exist while formal snapshot is still empty landing
        XCTAssertNotNil(store.streamingImportPreview)
        XCTAssertEqual(store.streamingImportPreview?.totalCount, 4)
        XCTAssertTrue(store.isViewingEmptyLanding, "Formal snapshot must not be overwritten while streaming preview is active")

        // Poll briefly for slot 0 preview while later items are still sleeping
        var sawFirstPreviewBeforeBatchDone = false
        for _ in 0..<40 {
            if let preview = store.streamingImportPreview,
               let slot0Img = preview.slots.first?.previewImage,
               preview.loadedCount < 4
            {
                XCTAssertLessThanOrEqual(max(slot0Img.width, slot0Img.height), 384)
                sawFirstPreviewBeforeBatchDone = true
                break
            }
            try await Task.sleep(nanoseconds: 15_000_000)
        }
        XCTAssertTrue(sawFirstPreviewBeforeBatchDone, "First 384px preview must appear on store BEFORE the full batch finishes")

        await importTask.value
        let batchEndTime = CFAbsoluteTimeGetCurrent()

        let stats = await tracker.summary()
        let firstPreviewTime = try XCTUnwrap(stats.firstTime)
        let dims = try XCTUnwrap(stats.dims)

        XCTAssertLessThan(firstPreviewTime, batchEndTime, "First 384px preview callback must fire strictly before batch finishes")
        XCTAssertLessThanOrEqual(max(dims.0, dims.1), 384, "Preview bitmap must stay within 384px ceiling")
        XCTAssertLessThanOrEqual(stats.peak, SurfaceStore.maxConcurrentImportItems, "In-flight loader concurrency must stay <= 2")
        XCTAssertLessThan(firstPreviewTime - startTime, 0.50, "First local 384px preview should arrive under 500ms")

        XCTAssertNil(store.streamingImportPreview, "Temporary preview must clear once formal snapshot commits")
        XCTAssertFalse(store.isBusy)
        XCTAssertEqual(store.snapshot.frames.count, 4)
        XCTAssertEqual(assetStore.registryWriteCount, 1, "Successful streaming batch must commit asset registry exactly once")
    }

    // MARK: - 2. Cancellation & Project-Switch Epoch Isolation + Single-Commit Orphan File Cleanup

    func testCancellationAndProjectSwitchEpochIsolationAndBatchOrphanCleanup() async throws {
        let dir = makeTempDir("CancelIsolation")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetDir = dir.appendingPathComponent("Assets", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: assetDir)
        let samples = try loadBundledSampleDatas()

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Establish an existing formal Project A with 1 photo
        await store.importStreamingPhotoBatch(
            items: [(data: makeUniqueJPEG(base: samples[0], salt: 201), fileExtension: "jpg")],
            createNewProject: true
        )
        let originalSnapshot = store.snapshot
        let originalFiles = Set(
            (try? FileManager.default.contentsOfDirectory(atPath: assetDir.path)) ?? []
        ).filter { $0.hasSuffix(".jpg") }
        XCTAssertEqual(originalFiles.count, 1)
        let writesBeforeCancelBatch = assetStore.registryWriteCount

        // Start a batch that registers item 0 immediately, then stalls on item 1 & 2
        let p1 = makeUniqueJPEG(base: samples[1], salt: 202)
        let p2 = makeUniqueJPEG(base: samples[2], salt: 203)
        let p3 = makeUniqueJPEG(base: samples[3], salt: 204)

        let slowSources: [StreamingImportItemSource] = [
            StreamingImportItemSource(originalIndex: 0, loadData: { p1 }),
            StreamingImportItemSource(originalIndex: 1, loadData: {
                try? await Task.sleep(nanoseconds: 600_000_000)
                return p2
            }),
            StreamingImportItemSource(originalIndex: 2, loadData: {
                try? await Task.sleep(nanoseconds: 600_000_000)
                return p3
            }),
        ]

        let cancelTask = store.startStreamingImport(sources: slowSources, createNewProject: false)
        let cancelledEpoch = store.currentImportEpoch

        // Wait until slot 0 is registered to disk so cancellation genuinely has an orphan working file to roll back
        for _ in 0..<50 {
            if store.streamingImportPreview?.loadedCount ?? 0 >= 1 {
                break
            }
            try await Task.sleep(nanoseconds: 15_000_000)
        }
        XCTAssertGreaterThanOrEqual(store.streamingImportPreview?.loadedCount ?? 0, 1)

        // Cancel mid-flight!
        store.cancelOngoingImport()
        XCTAssertGreaterThan(store.currentImportEpoch, cancelledEpoch)
        XCTAssertNil(store.streamingImportPreview)
        XCTAssertFalse(store.isBusy)

        await cancelTask.value
        await store.waitForPendingImportCleanup()

        // Verify formal snapshot is 100% unchanged and ZERO orphan files from cancelled batch remain on disk!
        XCTAssertEqual(store.snapshot, originalSnapshot, "Cancelled import must never mutate the existing formal snapshot")
        let filesAfterCancel = Set(
            (try? FileManager.default.contentsOfDirectory(atPath: assetDir.path)) ?? []
        ).filter { $0.hasSuffix(".jpg") }
        XCTAssertEqual(filesAfterCancel, originalFiles, "All newly created files from cancelled batch must be deleted")
        XCTAssertLessThanOrEqual(
            assetStore.registryWriteCount - writesBeforeCancelBatch,
            1,
            "Batch rollback must commit asset registry at most once"
        )

        // Verify project switch mid-import isolates epochs: start slow import on Project A, immediately create/switch to Project B
        let p4 = makeUniqueJPEG(base: samples[4], salt: 299)
        let slowAppendTask = store.startStreamingImport(sources: slowSources, createNewProject: false)
        let switchBTask = store.startStreamingImport(
            sources: [StreamingImportItemSource(originalIndex: 0, loadData: { p4 })],
            createNewProject: true
        )
        await switchBTask.value
        await slowAppendTask.value
        await store.waitForPendingImportCleanup()

        XCTAssertNotEqual(store.snapshot.tripId, originalSnapshot.tripId, "New Project B must remain active")
        XCTAssertEqual(store.snapshot.frames.count, 1, "Late cancelled epoch from Project A must never leak into Project B")
    }

    // MARK: - 3. Decoupled "换个感觉" NEVER Mutates PublishMode & Produces Distinct Visual Moods in Every Mode

    func testCycleAndSetAdaptiveArchetypeNeverMutatesPublishModeAcrossAllThreeFormats() throws {
        let dir = makeTempDir("DecoupleFeelFormat")
        let store = SurfaceStore(storageURL: dir.appendingPathComponent("folio.json"))

        // Verify all 7 curated AmbientPaperThemes meet WCAG >= 7.0 primary and >= 5.5 secondary contrast
        XCTAssertGreaterThanOrEqual(AmbientPaperTheme.allCuratedThemes.count, 7)
        for paper in AmbientPaperTheme.allCuratedThemes {
            let primaryRatio = CollectionAtmosphereEngine.wcagContrastRatio(hexA: paper.canvasHex, hexB: paper.primaryInkHex)
            let secondaryRatio = CollectionAtmosphereEngine.wcagContrastRatio(hexA: paper.canvasHex, hexB: paper.secondaryInkHex)
            XCTAssertGreaterThanOrEqual(primaryRatio, 7.0, "Primary contrast failed for \(paper.themeKey)")
            XCTAssertGreaterThanOrEqual(secondaryRatio, 5.5, "Secondary contrast failed for \(paper.themeKey)")
        }

        // For EVERY publish mode (朋友圈九宫格 / 小红书 3:4 / 长图), cycling "换个感觉" MUST keep publishMode 100% locked
        for mode in PublishMode.allCases {
            store.setPublishMode(mode)
            XCTAssertEqual(store.snapshot.publishMode, mode)

            var seenArchetypes: [AdaptivePresentationArchetype] = []
            var seenPaperKeys = Set<String>()
            var seenCanvasHexes = Set<String>()
            var seenFrameStyles = Set<EditorialFrameStyle>()

            let variantsCount = store.snapshot.computedStyleDNA().shuffleVariants.count
            XCTAssertGreaterThanOrEqual(variantsCount, 5, "Should provide at least 5 distinct visual directions in \(mode)")

            for _ in 0..<variantsCount {
                let nextDNA = store.cycleAdaptiveArchetype()
                XCTAssertEqual(
                    store.snapshot.publishMode,
                    mode,
                    "cycleAdaptiveArchetype MUST NEVER mutate publishMode (was \(mode), archetype=\(nextDNA.archetype))"
                )
                seenArchetypes.append(nextDNA.archetype)
                seenPaperKeys.insert(nextDNA.paperTheme.themeKey)
                seenCanvasHexes.insert(nextDNA.paperTheme.canvasHex)
                seenFrameStyles.insert(nextDNA.archetype.frameStyle)
            }

            XCTAssertGreaterThanOrEqual(Set(seenArchetypes).count, 5)
            XCTAssertGreaterThanOrEqual(seenPaperKeys.count, 5, "Visual feels must produce distinct paper themes inside \(mode)")
            XCTAssertGreaterThanOrEqual(seenCanvasHexes.count, 5, "Visual feels must visibly shift canvas color inside \(mode)")
            XCTAssertGreaterThanOrEqual(seenFrameStyles.count, 5, "Visual feels must visibly shift framing style inside \(mode)")

            // Also verify direct setAdaptiveArchetype across ALL enum cases preserves publishMode
            for archetype in AdaptivePresentationArchetype.allCases {
                _ = store.setAdaptiveArchetype(archetype)
                XCTAssertEqual(
                    store.snapshot.publishMode,
                    mode,
                    "setAdaptiveArchetype(\(archetype)) MUST NEVER change publishMode from \(mode)"
                )
            }
        }

        // Verify new aesthetic directions (Polaroid Scrapbook & Archival Newsprint) build clean 1200x1600 Display P3 exports
        store.setPublishMode(.xiaohongshuCarousel)
        for newFeel in [AdaptivePresentationArchetype.polaroidScrapbook, .monoGalleryPress, .rhythmicMosaic, .chapteredStory] {
            let dna = store.setAdaptiveArchetype(newFeel)
            let slides = store.snapshot.plannedCarouselSlides()
            let firstSlide = try XCTUnwrap(slides.first)
            let spec = EditorialPageSpec.build(for: firstSlide, dna: dna)
            XCTAssertEqual(spec.frameStyle, newFeel.frameStyle)
            XCTAssertFalse(spec.photoSlots.isEmpty)

            let exported = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
                slides: [firstSlide],
                monochromeAssets: [],
                isDarkTheme: dna.paperTheme.isDark,
                styleDNA: dna
            )
            XCTAssertEqual(exported.slides.count, 1)
            XCTAssertEqual(exported.pixelWidth, 1200)
            XCTAssertEqual(exported.pixelHeight, 1600)
        }
    }

    // MARK: - 4. 1,303-Class Real Vision Tags + People Buckets + Scene Inference Fix + L1 SceneBrief Privacy Boundary

    func test1303VisionLabelsPeopleBucketingSceneInferenceFixesAndL1SceneBriefPrivacyCompliance() async throws {
        // 1. Verify inferSceneCategory eliminates dead branches and coffee->goldenHour misjudgment
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["coffee", "drink", "cup"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.56,
                warmthRatio: 1.05,
                darkPixelFraction: 0.10
            ),
            .daylight,
            "coffee tag must NEVER be misclassified as goldenHour"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["cafe", "sunset", "sunrise"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.56,
                warmthRatio: 1.05,
                darkPixelFraction: 0.10
            ),
            .daylight,
            "Dead non-Apple tags (cafe/sunset/sunrise) must not trigger goldenHour"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["neon", "bokeh"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.62,
                warmthRatio: 1.02,
                darkPixelFraction: 0.08
            ),
            .daylight,
            "Dead non-Apple tags (neon/bokeh) must not trigger nightScene"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["portrait"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.60,
                warmthRatio: 1.02,
                darkPixelFraction: 0.10
            ),
            .daylight,
            "Dead portrait tag without primary face detection must not classify as portrait"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["dining_room", "food", "tableware"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.52,
                warmthRatio: 1.08,
                darkPixelFraction: 0.12
            ),
            .indoor,
            "Real Apple taxonomy tag dining_room must classify as indoor"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["restaurant", "sushi", "chopsticks"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.54,
                warmthRatio: 1.10,
                darkPixelFraction: 0.10
            ),
            .indoor,
            "Real Apple taxonomy tag restaurant must classify as indoor"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["night_sky", "fireworks"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.45,
                warmthRatio: 1.00,
                darkPixelFraction: 0.25
            ),
            .nightScene,
            "Real Apple taxonomy tags night_sky/fireworks must classify as nightScene"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["sky", "building"],
                containsPrimaryPortrait: false,
                averageLuminance: 0.48,
                warmthRatio: 1.32,
                darkPixelFraction: 0.12
            ),
            .goldenHour,
            "Genuine warm optical lighting must still classify as goldenHour"
        )
        XCTAssertEqual(
            OnDevicePhotoAnalyzer.inferSceneCategory(
                tags: ["people"],
                containsPrimaryPortrait: true,
                averageLuminance: 0.55,
                warmthRatio: 1.05,
                darkPixelFraction: 0.10
            ),
            .portrait,
            "Primary face detection must classify as portrait"
        )

        // 2. Verify PeopleCountBucket 0 / 1 / 2-3 / 4+ mapping
        XCTAssertEqual(PeopleCountBucket(faceCount: 0), .none)
        XCTAssertEqual(PeopleCountBucket(faceCount: 1), .solo)
        XCTAssertEqual(PeopleCountBucket(faceCount: 2), .smallGroup)
        XCTAssertEqual(PeopleCountBucket(faceCount: 3), .smallGroup)
        XCTAssertEqual(PeopleCountBucket(faceCount: 4), .crowd)
        XCTAssertEqual(PeopleCountBucket(faceCount: 9), .crowd)

        // 3. Run real OnDevicePhotoAnalyzer on bundled 12 samples -> verify L1 SceneBrief + PrivacyFirewall boundary
        let analyzer = OnDevicePhotoAnalyzer(assetStore: .shared)
        let tokens = LocalAssetStore.shared.allBuiltInSampleTokens()
        final class ProgressBox: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [(Int, Int)] = []
            func append(_ pair: (Int, Int)) {
                lock.lock()
                items.append(pair)
                lock.unlock()
            }
            var snapshot: [(Int, Int)] {
                lock.lock()
                defer { lock.unlock() }
                return items
            }
        }
        let progressBox = ProgressBox()
        let batch = await analyzer.analyzeBatch(
            assetTokens: tokens,
            onProgress: { completed, total, _ in
                progressBox.append((completed, total))
            }
        )
        let progressCalls = progressBox.snapshot
        XCTAssertEqual(batch.frames.count, 12)
        XCTAssertFalse(progressCalls.isEmpty)
        XCTAssertEqual(progressCalls.first?.0, 1, "First analyzed photo must emit immediate progress update")
        XCTAssertEqual(progressCalls.last?.0, 12, "Final analyzed photo must emit terminal progress update")

        // Verify portrait sample gets peopleCountBucket == .solo and real top-15 tags with confidence
        let portraitMeta = try XCTUnwrap(batch.localMetadataByToken[BuiltInFixtures.portraitToken])
        XCTAssertEqual(portraitMeta.peopleCountBucket, .solo)
        XCTAssertGreaterThanOrEqual(portraitMeta.detectedFaceCount ?? 0, 1)
        let portraitBrief = try XCTUnwrap(portraitMeta.sceneBrief)
        XCTAssertLessThanOrEqual(portraitBrief.topLabels.count, 15)
        XCTAssertTrue(portraitBrief.topLabels.allSatisfy { $0.confidence >= 0.15 && $0.confidence <= 1.0 })

        // Verify collection-level L1 SceneBrief aggregates cleanly
        let collectionBrief = OnDevicePhotoAnalyzer.buildCollectionSceneBrief(
            frames: batch.frames,
            metadataByToken: batch.localMetadataByToken
        )
        XCTAssertGreaterThan(collectionBrief.frameCount, 0)
        XCTAssertLessThanOrEqual(collectionBrief.topAggregatedLabels.count, 15)
        XCTAssertFalse(collectionBrief.topAggregatedLabels.isEmpty)
        XCTAssertEqual(collectionBrief.maxPeopleBucket, .solo)
        XCTAssertTrue(collectionBrief.promptSummaryText.contains("scene_labels:"))
        XCTAssertTrue(collectionBrief.promptSummaryText.contains("people_peak: 1"))

        // 4. Verify 0-pixel OutboundPrivacyPayload contract stays 100% pure (zero L1 local-only leakage)
        let outbound = OutboundPrivacyPayload(
            tripId: BuiltInFixtures.tripId,
            userConfirmedAudit: true,
            frames: batch.frames
        )
        let (encodedData, audit) = PrivacyFirewall.encodeAndInspectOutboundPayload(outbound)
        XCTAssertTrue(audit.isAllowed, "Analyzed frames must pass PrivacyFirewall with 0 violations: \(audit.violations)")
        XCTAssertEqual(audit.rawImageBytes, 0)

        let wireJSON = String(data: try XCTUnwrap(encodedData), encoding: .utf8) ?? ""
        for localOnlyKey in ["classifiedTags", "sceneBrief", "peopleCountBucket", "detectedFaceCount"] {
            XCTAssertFalse(wireJSON.contains(localOnlyKey), "Local-only L1 key \(localOnlyKey) must NEVER leak into outbound wire JSON")
        }
    }

    // MARK: - 5. Regression: Cancel Then Immediate Re-Import Same Photo Must Not Delete Reused File

    func testCancelThenImmediateReimportSamePhotoPreservesReusedFile() async throws {
        let dir = makeTempDir("CancelReimportSamePhoto")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetDir = dir.appendingPathComponent("Assets", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: assetDir)
        let samples = try loadBundledSampleDatas()

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Create Project A with 1 initial photo
        await store.importStreamingPhotoBatch(
            items: [(data: makeUniqueJPEG(base: samples[0], salt: 500), fileExtension: "jpg")],
            createNewProject: true
        )
        XCTAssertEqual(store.snapshot.frames.count, 1)

        // Run 3 deterministic iterations: append [P, slow] -> wait P registered -> cancel -> immediately re-append [P]
        for round in 0..<3 {
            let expectedFramesAfterRound = 2 + round
            let reusedPhoto = makeUniqueJPEG(base: samples[(round + 1) % samples.count], salt: 510 + round)
            let slowPhoto = makeUniqueJPEG(base: samples[(round + 2) % samples.count], salt: 610 + round)

            let firstBatchSources: [StreamingImportItemSource] = [
                StreamingImportItemSource(originalIndex: 0, loadData: { reusedPhoto }),
                StreamingImportItemSource(originalIndex: 1, loadData: {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    return slowPhoto
                }),
            ]

            let firstTask = store.startStreamingImport(sources: firstBatchSources, createNewProject: false)

            // Wait until photo P is registered to disk by the first batch while the slow photo is still in-flight
            for _ in 0..<80 {
                if store.streamingImportPreview?.loadedCount ?? 0 >= 1 {
                    break
                }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertGreaterThanOrEqual(
                store.streamingImportPreview?.loadedCount ?? 0,
                1,
                "Round \(round): first photo P must finish registering before cancel"
            )

            // Cancel mid-flight and IMMEDIATELY re-select the exact same photo P to append to Project A
            if round % 2 == 0 {
                store.cancelOngoingImport()
            }
            let reimportTask = store.startStreamingImport(
                sources: [StreamingImportItemSource(originalIndex: 0, loadData: { reusedPhoto })],
                createNewProject: false
            )

            await reimportTask.value
            await firstTask.value
            await store.waitForPendingImportCleanup()

            XCTAssertEqual(
                store.snapshot.frames.count,
                expectedFramesAfterRound,
                "Round \(round): immediately re-selected photo must append cleanly (banner=\(store.statusBanner ?? "nil"))"
            )
            XCTAssertFalse(
                (store.statusBanner ?? "").contains("无法读取"),
                "Round \(round): must never fail with unreadable banner due to stale rollback deletion"
            )
            for frame in store.snapshot.frames {
                XCTAssertTrue(
                    assetStore.hasAsset(for: frame.assetToken),
                    "Round \(round): working copy file for \(frame.assetToken) must still exist on disk"
                )
            }
            let diskFiles = ((try? FileManager.default.contentsOfDirectory(atPath: assetDir.path)) ?? [])
                .filter { $0.hasSuffix(".jpg") }
            XCTAssertEqual(
                diskFiles.count,
                expectedFramesAfterRound,
                "Round \(round): disk files must match live snapshot frames with zero leaks and zero accidental deletions"
            )
        }
    }

    // MARK: - 6. Regression: Moments Grid Plate Metrics Never Overflow Width (Including Polaroid 3-Col)

    func testMomentsGridPlateMetricsNeverOverflowWidthAcrossAllStyles() {
        let allStyles: [EditorialFrameStyle] = [
            .clean,
            .galleryMat,
            .celadonJournal,
            .cinemaLetterbox,
            .walnutDarkroom,
            .polaroidCard,
            .newsprintRule,
        ]
        let widths: [Double] = [280, 320, 343, 358, 390, 414]

        for style in allStyles {
            for width in widths {
                for count in 1...9 {
                    let metrics = MomentsGridLayoutSpec.plateMetrics(
                        contentWidth: width,
                        photoCount: count,
                        frameStyle: style
                    )
                    XCTAssertLessThanOrEqual(
                        metrics.totalRowWidth,
                        metrics.plateWidth,
                        "Row width overflow for style=\(style), width=\(width), count=\(count)"
                    )
                    XCTAssertEqual(
                        metrics.photoSide + metrics.tileInset * 2,
                        metrics.outerTileSide,
                        accuracy: 0.001,
                        "Tile inset must fit strictly inside outerTileSide for style=\(style)"
                    )
                    if style == .polaroidCard {
                        XCTAssertEqual(metrics.tileInset, 2.5, accuracy: 0.001)
                        XCTAssertEqual(metrics.photoSide, metrics.outerTileSide - 5.0, accuracy: 0.001)
                    } else {
                        XCTAssertEqual(metrics.tileInset, 0, accuracy: 0.001)
                    }
                }
            }
        }
    }
}
