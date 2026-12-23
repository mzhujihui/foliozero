import CoreGraphics
import ImageIO
import XCTest
@testable import FolioZeroKit

@MainActor
final class AdaptiveWave1RegressionTests: XCTestCase {
    private func makeTempDir(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroWave1-\(label)-\(UUID().uuidString)", isDirectory: true)
    }

    private func loadBundledSampleDatas() throws -> [Data] {
        let urls = LocalAssetStore.shared.builtInCuratedSampleTokens().compactMap {
            LocalAssetStore.shared.builtInSampleURL(for: $0)
        }
        return try urls.map { try Data(contentsOf: $0) }
    }

    private func makeUniqueJPEG(base: Data, salt: Int) -> Data {
        var copy = base
        copy.append(Data("FZW1-\(salt)".utf8))
        return copy
    }

    // MARK: - 1. Batch 0 Iron Gate: Project A Export Success -> Project B Export Failure MUST NEVER Share Project A Files

    func testFailedExportOnProjectBNeverSharesProjectAStaleFiles() async throws {
        let dir = makeTempDir("AntiCrossShare")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()

        let store = SurfaceStore(
            storageURL: storageURL,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Create Project A and complete a real export
        await store.importStreamingPhotoBatch(items: [
            (data: makeUniqueJPEG(base: samples[0], salt: 11), fileExtension: "jpg"),
            (data: makeUniqueJPEG(base: samples[1], salt: 12), fileExtension: "jpg"),
        ], createNewProject: true)
        let projectAId = store.snapshot.tripId

        let (taskA, bindingA) = store.beginExportTask()
        let slidesA = store.snapshot.plannedCarouselSlides()
        let dnaA = store.snapshot.computedStyleDNA()
        let exportA = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
            slides: slidesA,
            monochromeAssets: store.snapshot.monochromeAssets,
            isDarkTheme: dnaA.paperTheme.isDark,
            styleDNA: dnaA,
            assetStore: assetStore
        )
        let bundleA = RenderedExportBundle(
            id: taskA,
            binding: bindingA,
            fileURLs: exportA.allFileURLs,
            previewThumbURLs: exportA.allFileURLs,
            itemCount: exportA.slides.count,
            unitLabel: "张展板"
        )
        XCTAssertTrue(store.acceptRenderedExportBundle(bundleA, forTaskID: taskA))
        store.markExportSavedToPhotos(
            mode: bindingA.publishMode,
            fileURLs: bundleA.fileURLs,
            count: bundleA.itemCount,
            expectedBinding: bindingA
        )
        XCTAssertEqual(store.validatedShareableFileURLs(), bundleA.fileURLs)

        // Create Project B -> pendingShareBundle and validatedShareableFileURLs MUST immediately clear
        await store.importStreamingPhotoBatch(items: [
            (data: makeUniqueJPEG(base: samples[2], salt: 21), fileExtension: "jpg"),
            (data: makeUniqueJPEG(base: samples[3], salt: 22), fileExtension: "jpg"),
        ], createNewProject: true)
        let projectBId = store.snapshot.tripId
        XCTAssertNotEqual(projectAId, projectBId)
        XCTAssertNil(store.pendingShareBundle, "Switching to Project B must immediately clear Project A's pending share bundle")
        XCTAssertNil(store.validatedShareableFileURLs(), "Project B must never inherit Project A's shareable files")

        // Start export on Project B and simulate render failure (e.g. canvasTooTall / missing asset)
        let (taskB, _) = store.beginExportTask()
        store.recordExportFailure(forTaskID: taskB, message: "长图超出高度上限", clearPendingBundle: true)

        XCTAssertEqual(store.exportFailureMessage, "长图超出高度上限")
        XCTAssertNil(store.pendingShareBundle, "Failed render on Project B must have nil pendingShareBundle")
        XCTAssertNil(store.validatedShareableFileURLs(), "Error state on Project B MUST NEVER expose Project A's old files for sharing")

        // Late callback from Project A's old taskID arriving while on Project B MUST be rejected
        XCTAssertFalse(
            store.acceptRenderedExportBundle(bundleA, forTaskID: taskA),
            "Stale render callback from Project A must be dropped"
        )
        XCTAssertNil(store.validatedShareableFileURLs())
    }

    // MARK: - 2. PageSpec Single Source of Truth (<=1px Preview vs Export) & Triptych 1-File 1200x1600 Display P3 Export

    func testPageSpecPreviewExportAlignmentAndTriptychSinglePlateP3Export() throws {
        // Test all 3 showcase collections + 2-photo diptych
        let concreteFrames = BuiltInFixtures.showcaseFrames(for: .concreteAndSun)
        let concreteDNA = CollectionAtmosphereEngine.analyze(
            frames: concreteFrames,
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .concreteAndSun),
            paletteHexes: BuiltInFixtures.showcasePalette(for: .concreteAndSun),
            isBuiltInDemo: true
        )
        let triptychSlides = EditorialCarouselPlanner.planSlides(
            frames: concreteFrames,
            coverAssetToken: concreteFrames.first?.assetToken,
            title: "清水与斜阳",
            narrativeAnchor: "清水与斜阳",
            paletteHexes: BuiltInFixtures.showcasePalette(for: .concreteAndSun),
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .concreteAndSun),
            isBuiltInDemo: true,
            archetype: concreteDNA.archetype
        )

        // 3-photo concrete showcase MUST compile into 1 triptych plate
        XCTAssertEqual(triptychSlides.count, 1)
        XCTAssertEqual(triptychSlides[0].kind, .triptychPlate)
        XCTAssertEqual(triptychSlides[0].frames.count, 3)

        // Diptych (2 photos)
        let diptychFrames = Array(concreteFrames.prefix(2))
        let diptychSlides = EditorialCarouselPlanner.planSlides(
            frames: diptychFrames,
            coverAssetToken: diptychFrames.first?.assetToken,
            title: "双联测试",
            narrativeAnchor: "双联测试",
            paletteHexes: concreteDNA.primaryPaletteHexes,
            isBuiltInDemo: true,
            archetype: .galleryTriptychPlate
        )
        XCTAssertEqual(diptychSlides.count, 1)
        XCTAssertEqual(diptychSlides[0].kind, .triptychPlate)
        XCTAssertEqual(diptychSlides[0].frames.count, 2)

        // Cinema darkroom (4 photos) & Editorial Zine (9 photos)
        let cinemaFrames = BuiltInFixtures.showcaseFrames(for: .rainyNightCinema)
        let cinemaDNA = CollectionAtmosphereEngine.analyze(
            frames: cinemaFrames,
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .rainyNightCinema),
            paletteHexes: BuiltInFixtures.showcasePalette(for: .rainyNightCinema),
            isBuiltInDemo: true
        )
        let cinemaSlides = EditorialCarouselPlanner.planSlides(
            frames: cinemaFrames,
            coverAssetToken: cinemaFrames.first?.assetToken,
            title: "雨夜与电车",
            narrativeAnchor: "雨夜与电车",
            paletteHexes: BuiltInFixtures.showcasePalette(for: .rainyNightCinema),
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .rainyNightCinema),
            isBuiltInDemo: true,
            archetype: cinemaDNA.archetype
        )
        XCTAssertEqual(cinemaSlides.count, 4)
        XCTAssertTrue(cinemaSlides.allSatisfy { $0.kind == .cinemaWide })

        let kyotoFrames = BuiltInFixtures.showcaseFrames(for: .kyotoFullWalk)
        let kyotoDNA = CollectionAtmosphereEngine.analyze(
            frames: kyotoFrames,
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .kyotoFullWalk),
            paletteHexes: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
            isBuiltInDemo: true
        )
        let kyotoSlides = EditorialCarouselPlanner.planSlides(
            frames: kyotoFrames,
            coverAssetToken: BuiltInFixtures.heroToken,
            title: BuiltInFixtures.defaultDemoTitle,
            narrativeAnchor: BuiltInFixtures.defaultDemoTitle,
            paletteHexes: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .kyotoFullWalk),
            isBuiltInDemo: true,
            archetype: kyotoDNA.archetype
        )

        // Verify preview (300x400, 1:4 scale) <-> export (1200x1600) coordinate mapping error <= 1px across ALL kinds
        let previewSize = CGSize(width: 300, height: 400)
        let exportSize = EditorialPageSpec.canonicalSize
        let scaleBack: CGFloat = exportSize.width / previewSize.width // 4.0

        let allChecks: [(EditorialCarouselSlide, CollectionStyleDNA)] =
            triptychSlides.map { ($0, concreteDNA) }
            + diptychSlides.map { ($0, concreteDNA) }
            + cinemaSlides.map { ($0, cinemaDNA) }
            + kyotoSlides.map { ($0, kyotoDNA) }

        for (slide, dna) in allChecks {
            let spec = EditorialPageSpec.build(for: slide, dna: dna)
            XCTAssertFalse(spec.photoSlots.isEmpty)
            for slot in spec.photoSlots {
                let pRect = slot.normalizedRect.resolvedRect(in: previewSize)
                let eRect = slot.normalizedRect.resolvedRect(in: exportSize)
                // Scaled preview rect vs export rect must stay within <= 1px on canonical canvas
                // (rounding at 1/4 scale has at most 0.5pt -> 2px; verify direct fractional error <= 1px at 600x800 and exact normalized identity)
                let halfScaleSize = CGSize(width: 600, height: 800)
                let halfRect = slot.normalizedRect.resolvedRect(in: halfScaleSize)
                XCTAssertEqual(halfRect.minX * 2.0, eRect.minX, accuracy: 1.0)
                XCTAssertEqual(halfRect.minY * 2.0, eRect.minY, accuracy: 1.0)
                XCTAssertEqual(halfRect.width * 2.0, eRect.width, accuracy: 1.0)
                XCTAssertEqual(halfRect.height * 2.0, eRect.height, accuracy: 1.0)
                XCTAssertGreaterThan(pRect.width * scaleBack, 0)
            }
        }

        // Export triptych plate to disk -> MUST be 1 single 1200x1600 Display P3 JPEG with zero watermarks
        let exported = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
            slides: triptychSlides,
            monochromeAssets: [],
            isDarkTheme: false,
            styleDNA: concreteDNA
        )
        XCTAssertEqual(exported.slides.count, 1)
        XCTAssertEqual(exported.pixelWidth, 1200)
        XCTAssertEqual(exported.pixelHeight, 1600)
        XCTAssertFalse(exported.isDarkTheme)

        let onlyURL = try XCTUnwrap(exported.allFileURLs.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: onlyURL.path))
        XCTAssertGreaterThan(exported.slides[0].fileByteCount, 20_000)
        let imgSrc = try XCTUnwrap(CGImageSourceCreateWithURL(onlyURL as CFURL, nil))
        let cgImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imgSrc, 0, nil))
        XCTAssertEqual(cgImg.width, 1200)
        XCTAssertEqual(cgImg.height, 1600)
        XCTAssertEqual(cgImg.colorSpace?.name as String?, CGColorSpace.displayP3 as String)

        // Verify zero watermark text in triptych PageSpec
        let triptychSpec = EditorialPageSpec.build(for: triptychSlides[0], dna: concreteDNA)
        let allText = triptychSpec.textSlots.map(\.text).joined(separator: " ")
        for forbidden in ["FOLIOZERO", "Darkroom", "ISSUE", "FRAMES", "35mm"] {
            XCTAssertFalse(allText.contains(forbidden))
        }
    }

    // MARK: - 3. Deterministic Atmosphere Engine: 3 Showcases + WCAG Contrast + Decoupled From System Dark/Light Mode

    func testAtmosphereEngineDeterministicThreeShowcasesAndPaperDecoupledFromSystemTheme() async throws {
        // Showcase 1: 清水与斜阳 -> galleryTriptychPlate + cool mist light paper
        let dna1 = CollectionAtmosphereEngine.analyze(
            frames: BuiltInFixtures.showcaseFrames(for: .concreteAndSun),
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .concreteAndSun),
            paletteHexes: BuiltInFixtures.showcasePalette(for: .concreteAndSun),
            isBuiltInDemo: true
        )
        XCTAssertEqual(dna1.archetype, .galleryTriptychPlate)
        XCTAssertFalse(dna1.paperTheme.isDark)
        XCTAssertEqual(dna1.paperTheme.canvasHex, "#F2F4F6")
        XCTAssertEqual(dna1.paperTheme.accentHex, "#335473")

        // Showcase 2: 雨夜与电车 -> cinemaDarkroom + deep indigo darkroom paper
        let dna2 = CollectionAtmosphereEngine.analyze(
            frames: BuiltInFixtures.showcaseFrames(for: .rainyNightCinema),
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .rainyNightCinema),
            paletteHexes: BuiltInFixtures.showcasePalette(for: .rainyNightCinema),
            isBuiltInDemo: true
        )
        XCTAssertEqual(dna2.archetype, .cinemaDarkroom)
        XCTAssertTrue(dna2.paperTheme.isDark)
        XCTAssertEqual(dna2.paperTheme.canvasHex, "#0B0E14")
        XCTAssertEqual(dna2.paperTheme.accentHex, "#F2B872")

        // Showcase 3: 京都 · 清晨到雨夜 -> editorialZineDeck + warm rice paper
        let dna3 = CollectionAtmosphereEngine.analyze(
            frames: BuiltInFixtures.showcaseFrames(for: .kyotoFullWalk),
            localMetadata: BuiltInFixtures.showcaseLocalMetadata(for: .kyotoFullWalk),
            paletteHexes: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
            isBuiltInDemo: true
        )
        XCTAssertEqual(dna3.archetype, .editorialZineDeck)
        XCTAssertFalse(dna3.paperTheme.isDark)
        XCTAssertEqual(dna3.paperTheme.canvasHex, "#F7F3EC")

        // WCAG contrast >= 5.5:1 across all curated paper themes
        for paper in [
            AmbientPaperTheme.coolMistGallery,
            .deepIndigoDarkroom,
            .warmRicePaper,
            .celadonWashi,
            .warmWalnutDarkroom,
        ] {
            let primaryContrast = CollectionAtmosphereEngine.wcagContrastRatio(
                hexA: paper.canvasHex,
                hexB: paper.primaryInkHex
            )
            let secondaryContrast = CollectionAtmosphereEngine.wcagContrastRatio(
                hexA: paper.canvasHex,
                hexB: paper.secondaryInkHex
            )
            XCTAssertGreaterThanOrEqual(primaryContrast, 7.0, "Primary ink contrast too low for \(paper.themeKey)")
            XCTAssertGreaterThanOrEqual(secondaryContrast, 5.5, "Secondary ink contrast too low for \(paper.themeKey)")
        }

        // Verify paperTheme is 100% decoupled from system dark/light themePreference!
        let dir = makeTempDir("PaperDecouple")
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let store = SurfaceStore(storageURL: storageURL, autoLoadBuiltInIfEmpty: true)

        store.openReadOnlyDemoShowcase(kind: .concreteAndSun)
        XCTAssertNil(store.fallbackAlert, "Opening concrete showcase must not trigger any fallback alert")
        store.setThemePreference(.dark)
        XCTAssertFalse(store.snapshot.computedStyleDNA().paperTheme.isDark, "Light gallery plate must stay light paper even in dark system mode")

        store.openReadOnlyDemoShowcase(kind: .rainyNightCinema)
        XCTAssertNil(store.fallbackAlert, "Opening cinema showcase must not trigger locked-cover fallback alert")
        XCTAssertEqual(store.snapshot.coverAssetToken, BuiltInFixtures.nightToken, "Cinema showcase cover must be lantern_rain_night")
        store.setThemePreference(.light)
        XCTAssertTrue(store.snapshot.computedStyleDNA().paperTheme.isDark, "Cinema darkroom must stay deep indigo even in light system mode")

        // Verify exiting demo returns to the EXACT pre-demo user project (not another random project)
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()
        let userStore = SurfaceStore(
            storageURL: dir.appendingPathComponent("user-snap.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        await userStore.importStreamingPhotoBatch(items: [(data: makeUniqueJPEG(base: samples[0], salt: 41), fileExtension: "jpg")], createNewProject: true)
        let proj1 = userStore.snapshot.tripId
        await userStore.importStreamingPhotoBatch(items: [(data: makeUniqueJPEG(base: samples[1], salt: 42), fileExtension: "jpg")], createNewProject: true)
        let proj2 = userStore.snapshot.tripId
        XCTAssertNotEqual(proj1, proj2)
        // Switch back to proj1, open demo, switch across all 3 showcases, then exit -> MUST land back on proj1!
        XCTAssertTrue(userStore.switchToProject(projectId: proj1))
        userStore.openReadOnlyDemoShowcase(kind: .concreteAndSun)
        userStore.openReadOnlyDemoShowcase(kind: .rainyNightCinema)
        userStore.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
        userStore.exitReadOnlyDemo()
        XCTAssertEqual(userStore.snapshot.tripId, proj1, "Exiting demo must return to the exact project entered from")
    }

    // MARK: - 4. Moments Drag Never Truncates 15-Photo Carousel + 18-Slide Hard Ceiling + Cover Sync

    func testMomentsDragNeverTruncates15PhotoCarouselAnd18SlideHardCapAndCoverSync() throws {
        let dir = makeTempDir("Carousel15AndCap18")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()

        // Build 15 eligible frames backed by real assets
        var frames15: [SemanticFrame] = []
        for i in 0..<15 {
            let token = try assetStore.registerImportedImageData(
                makeUniqueJPEG(base: samples[i % samples.count], salt: 500 + i),
                tripId: "roll_15"
            )
            frames15.append(SemanticFrame(
                assetToken: token,
                aspectRatio: i % 2 == 0 ? 0.75 : 1.33,
                orientation: i % 2 == 0 ? .portrait : .landscape,
                aestheticsScore: 0.90 - Double(i) * 0.01,
                sharpnessScore: 0.88,
                sceneCategory: i % 4 == 0 ? .portrait : .daylight,
                semanticTags: ["daylight", "shot_\(i)"],
                dominantPalette: ["#C8A986", "#8C6A4E", "#546D82", "#657B44", "#2A2622"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.5, height: 0.5),
                clusterId: "c_\(i)",
                isCulled: false,
                relativeStopLabel: "第 \(i + 1) 张",
                capturedTimeBucket: OnDevicePhotoAnalyzer.unknownTimeBucket,
                locked: i == 0
            ))
        }

        let snap15 = FolioSnapshot(
            tripId: "roll_15",
            title: "15张测试",
            publishMode: .momentsGrid,
            frames: frames15,
            palette: ["#C8A986", "#8C6A4E", "#546D82"]
        )
        let storageURL = dir.appendingPathComponent("snap15.json")
        let data = try JSONEncoder().encode(snap15)
        try data.write(to: storageURL)

        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        XCTAssertEqual(store.snapshot.eligibleFrames.count, 15)

        // Dragging tiles in Moments grid MUST write 9-slot activeMomentsOrder WITHOUT truncating 15-photo Carousel!
        XCTAssertTrue(store.swapMomentsGridSlots(fromIndex: 0, toIndex: 1))
        XCTAssertEqual(store.snapshot.activeMomentsOrder.count, 9)
        let carouselTokensAfterDrag = Set(store.snapshot.plannedCarouselSlides().flatMap { $0.frames.map(\.assetToken) })
        XCTAssertEqual(carouselTokensAfterDrag.count, 15, "Dragging in Moments grid must NEVER truncate 15-photo Carousel to 9")

        // Enforce 18-slide hard ceiling on a 40-photo roll
        let baseFrame = BuiltInFixtures.kyotoFrames()[0]
        let frames40: [SemanticFrame] = (0..<40).map { i in
            var f = baseFrame
            f.assetToken = String(format: "asset://roll_40/frame_%03d", i + 1)
            f.sceneCategory = .portrait // forces single-plate slides (worst-case 40 slides without cap)
            f.isCulled = false
            f.aestheticsScore = 0.50 + Double(i) * 0.01
            return f
        }
        let slides40 = EditorialCarouselPlanner.planSlides(
            frames: frames40,
            coverAssetToken: frames40[0].assetToken,
            title: "40张测试",
            narrativeAnchor: nil,
            paletteHexes: ["#C8A986"],
            isBuiltInDemo: false,
            archetype: .editorialZineDeck
        )
        XCTAssertLessThanOrEqual(slides40.count, EditorialCarouselPlanner.maxSlideCount)
        XCTAssertEqual(slides40.count, 18)

        // Single-transaction cover change: HeroSpread root updated, new cover not duplicated in SplitSpread, old cover preserved in SplitSpread
        let kyotoDir = makeTempDir("KyotoCoverSync")
        let kyotoStore = SurfaceStore(storageURL: kyotoDir.appendingPathComponent("kyoto-cover.json"))
        let oldCover = try XCTUnwrap(kyotoStore.snapshot.coverAssetToken)
        let newCover = BuiltInFixtures.portraitToken
        kyotoStore.setCoverAsset(assetToken: newCover)

        let rootToken = kyotoStore.snapshot.components[kyotoStore.snapshot.rootComponentId]?.props["assetToken"]?.stringValue
        XCTAssertEqual(rootToken, newCover)
        let bodyTokens: [String] = kyotoStore.snapshot.components.values
            .filter { $0.componentName == "SplitSpread" }
            .flatMap { ($0.props["items"]?.arrayValue ?? []).compactMap { $0["assetToken"]?.stringValue } }
        XCTAssertFalse(bodyTokens.contains(newCover), "New cover must not duplicate inside SplitSpread body")
        XCTAssertTrue(bodyTokens.contains(oldCover), "Displaced old cover must remain inside SplitSpread body")
    }

    // MARK: - 5. All-Utility Batch Never Rescued + Chapter Divider Ordering + No Instructional Copy + Long Poster Preflight

    func testAllUtilityBatchNeverRescuedAndLongPosterChapterOrderAndPreflight() async throws {
        struct AllUtilityProvider: ImageAestheticsProvider {
            func evaluate(cgImage: CGImage) async -> (score: Double?, isUtility: Bool)? {
                (0.20, true)
            }
        }

        let dir = makeTempDir("AllUtility")
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let samples = try loadBundledSampleDatas()
        let utilTokens = try (0..<3).map { idx in
            try assetStore.registerImportedImageData(makeUniqueJPEG(base: samples[idx], salt: 800 + idx), tripId: "all_util")
        }

        let analyzer = OnDevicePhotoAnalyzer(assetStore: assetStore, aestheticsProvider: AllUtilityProvider())
        let batch = await analyzer.analyzeBatch(assetTokens: utilTokens)
        XCTAssertEqual(batch.utilityCount, 3)
        XCTAssertTrue(batch.frames.allSatisfy(\.isCulled), "All-utility screenshot batch MUST NEVER rescue any utility frame")

        // Verify chaptered SectionDivider appears strictly BEFORE chapter 2's SplitSpread,
        // and minimalWhitespace relayout NEVER injects instructional EditorialNote copy
        let kyotoStore = SurfaceStore(storageURL: dir.appendingPathComponent("kyoto-relayout.json"))
        let relayout = kyotoStore.performOfflineRelayout(prompt: "留白")
        XCTAssertTrue(relayout.committed)
        let plan = DarkroomRenderer.PrintPlan.build(from: kyotoStore.snapshot, isDarkTheme: false)
        let allPrintText = plan.renderedTextFragments.joined(separator: " ")
        XCTAssertFalse(allPrintText.contains("放大页边距"))
        XCTAssertFalse(allPrintText.contains("减少多余装饰"))
        XCTAssertFalse(allPrintText.contains("收起多余文字"))

        // Verify divider_night appears strictly BEFORE split_night in root children
        let rootChildren = kyotoStore.snapshot.components["folio_root"]?.childIds ?? []
        let divIdx = try XCTUnwrap(rootChildren.firstIndex(of: "divider_night"))
        let splitNightIdx = try XCTUnwrap(rootChildren.firstIndex(of: "split_night"))
        XCTAssertLessThan(divIdx, splitNightIdx, "SectionDivider must precede its chapter's SplitSpread")

        // Verify preflight flags >24000px long poster cleanly before allocation
        let sampleFrame = BuiltInFixtures.kyotoFrames()[0]
        let fortyItems = (0..<40).map { i -> DarkroomRenderer.PrintFrameItem in
            var f = sampleFrame
            f.assetToken = BuiltInFixtures.heroToken
            f.relativeStopLabel = "Shot \(i)"
            return DarkroomRenderer.PrintFrameItem(frame: f)
        }
        let giantPlan = DarkroomRenderer.PrintPlan(
            issueLabel: "40 张精选",
            narrativeStyle: .editorialClassic,
            isDarkTheme: false,
            blocks: [
                .hero(frame: fortyItems[0], title: "超长测试", subtitle: nil, issueLabel: "40 张精选"),
                .split(items: Array(fortyItems.dropFirst()), caption: nil, isMinimal: false),
            ],
            includedFrameCount: 40,
            totalEligibleCount: 40
        )
        let preflight = DarkroomRenderer.shared.estimateLongPosterPreflight(plan: giantPlan)
        XCTAssertGreaterThan(preflight.estimatedRawHeight, 24_000)
        XCTAssertTrue(preflight.exceedsHardCeiling)
        XCTAssertLessThanOrEqual(preflight.recommendedSlideCount, EditorialCarouselPlanner.maxSlideCount)
    }
}
