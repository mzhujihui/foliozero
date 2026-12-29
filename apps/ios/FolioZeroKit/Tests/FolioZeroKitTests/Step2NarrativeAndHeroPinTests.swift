import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import FolioZeroKit

final class Step2NarrativeAndHeroPinTests: XCTestCase {

    // MARK: - Helpers

    private func makeSolidImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let off = i * 4
            pixels[off] = r
            pixels[off + 1] = g
            pixels[off + 2] = b
            pixels[off + 3] = 255
        }
        let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }

    private func collectTexts(in nodes: [ArtboardNode]) -> [ArtboardTextNode] {
        var result: [ArtboardTextNode] = []
        for node in nodes {
            switch node {
            case .text(let t): result.append(t)
            case .group(let g): result.append(contentsOf: collectTexts(in: g.children))
            default: break
            }
        }
        return result
    }

    private func makeFrame(
        token: String,
        aspectRatio: Double = 1.33,
        aesthetics: Double = 0.82,
        sharpness: Double = 0.84,
        scene: SceneCategory = .daylight,
        tags: [String],
        palette: [String] = ["#B87A4B", "#E5DDD2", "#3A4958"],
        toneMood: ToneKeyMood = .balanced
    ) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio > 1.05 ? .landscape : (aspectRatio < 0.95 ? .portrait : .square),
            aestheticsScore: aesthetics,
            sharpnessScore: sharpness,
            sceneCategory: scene,
            semanticTags: tags,
            dominantPalette: palette,
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: token,
            relativeStopLabel: token,
            capturedTimeBucket: OnDevicePhotoAnalyzer.unknownTimeBucket,
            toneProfile: ToneProfile(
                highlightRatio: toneMood == .lowKey ? 0.04 : 0.28,
                midtoneRatio: toneMood == .lowKey ? 0.16 : 0.46,
                shadowRatio: toneMood == .lowKey ? 0.80 : 0.26,
                keyMood: toneMood
            )
        )
    }

    // MARK: - 1. Street + Food Interleaved Roll Splits into Separate Chapters (Zero Cross-Scene Page Mashing)

    func testStreetAndDiningInterleavedRollSeparatesIntoCleanChaptersWithoutMixing() {
        let street1 = makeFrame(token: "asset://d15/street_1", aesthetics: 0.84, tags: ["street", "building", "sidewalk", "sky", "car"])
        let food1 = makeFrame(token: "asset://d15/food_1", aesthetics: 0.80, scene: .indoor, tags: ["food", "dish", "steak", "meat", "plate"])
        let street2 = makeFrame(token: "asset://d15/street_2", aesthetics: 0.91, tags: ["street", "road", "blue_sky", "pedestrian", "building"])
        let street3 = makeFrame(token: "asset://d15/street_3", aesthetics: 0.78, tags: ["street", "car", "motorsport", "outdoor", "asphalt"])
        let food2 = makeFrame(token: "asset://d15/food_2", aesthetics: 0.82, scene: .indoor, tags: ["food", "meal", "steak", "fries", "plate", "wine"])

        let frames = [street1, food1, street2, street3, food2]
        let meta: [String: FrameLocalMetadata] = Dictionary(uniqueKeysWithValues: frames.map { f in
            (f.assetToken, FrameLocalMetadata(
                capturedTimestamp: nil,
                hasReliableCaptureTime: false,
                classifiedTags: f.semanticTags.map { ClassifiedSceneTag(identifier: $0, confidence: 0.88) }
            ))
        })
        let images: [String: CGImage] = [
            street1.assetToken: makeSolidImage(width: 1600, height: 1200, r: 155, g: 175, b: 205),
            food1.assetToken: makeSolidImage(width: 1200, height: 1500, r: 178, g: 122, b: 86),
            street2.assetToken: makeSolidImage(width: 1600, height: 1200, r: 130, g: 178, b: 220),
            street3.assetToken: makeSolidImage(width: 1600, height: 1200, r: 165, g: 168, b: 172),
            food2.assetToken: makeSolidImage(width: 1200, height: 1500, r: 168, g: 112, b: 78),
        ]

        let snap = FolioSnapshot(
            tripId: "step2_d15_mixed",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            palette: ["#B87A4B", "#E5DDD2"],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 15
        )

        guard let deck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: snap,
            imageProvider: { images[$0] }
        ) else {
            return XCTFail("Expected multi-page deck for 5-photo mixed scene set")
        }

        // 1. Must produce 2 distinct chapters: street & dining
        XCTAssertEqual(deck.narrativeChapters.count, 2)
        XCTAssertEqual(Set(deck.narrativeChapters.map(\.sceneDomain)), Set([.outdoorStreet, .dining]))
        XCTAssertEqual(deck.droppedPhotoCount, 0)
        XCTAssertEqual(deck.adjacentRepeatCount, 0)

        // 2. NO single page may mix a street photo with a food photo!
        let streetTokens = Set([street1.assetToken, street2.assetToken, street3.assetToken])
        let foodTokens = Set([food1.assetToken, food2.assetToken])
        for (pageIdx, pageOut) in deck.pageOutputs.enumerated() {
            let pageSet = Set(pageOut.includedTokens)
            let hasStreet = !pageSet.isDisjoint(with: streetTokens)
            let hasFood = !pageSet.isDisjoint(with: foodTokens)
            XCTAssertFalse(
                hasStreet && hasFood,
                "Page \(pageIdx + 1) illegally mashed street and food photos together: \(pageOut.includedTokens)"
            )
        }

        // 3. Finale (the page immediately before Colophon) follows the final narrative chapter (dining)
        let finalePage = deck.pageOutputs[deck.pageOutputs.count - 2]
        XCTAssertTrue(
            foodTokens.contains(finalePage.heroToken),
            "Finale should close naturally inside the final dining chapter, got \(finalePage.heroToken)"
        )
    }

    // MARK: - 2. Real EXIF Time Gaps Segment Chronologically & Never Mislabel Daytime as Night

    func testChronologicalExifTimeChaptersAndDaylightNeverMislabeledAsNight() {
        let cal = Calendar(identifier: .gregorian)
        let tMorning = cal.date(from: DateComponents(year: 2026, month: 5, day: 10, hour: 10, minute: 15))!
        let tAfternoon = cal.date(from: DateComponents(year: 2026, month: 5, day: 10, hour: 14, minute: 40))!
        let tNight = cal.date(from: DateComponents(year: 2026, month: 5, day: 10, hour: 20, minute: 50))!

        let f1 = makeFrame(token: "asset://t/m1", aesthetics: 0.86, tags: ["street", "building", "sunlight"])
        let f2 = makeFrame(token: "asset://t/m2", aesthetics: 0.82, tags: ["street", "alley", "sky"])
        let f3 = makeFrame(token: "asset://t/a1", aesthetics: 0.84, tags: ["park", "tree", "lake", "sunlight"])
        let f4 = makeFrame(token: "asset://t/n1", aesthetics: 0.80, scene: .nightScene, tags: ["food", "ramen", "bowl", "dish"], palette: ["#261B16", "#6D462C"], toneMood: .lowKey)
        let f5 = makeFrame(token: "asset://t/n2", aesthetics: 0.79, scene: .nightScene, tags: ["food", "skewer", "grill", "plate"], palette: ["#1F1714", "#5F3E28"], toneMood: .lowKey)

        let frames = [f1, f2, f3, f4, f5]
        let times: [String: Date] = [
            f1.assetToken: tMorning,
            f2.assetToken: tMorning.addingTimeInterval(300),
            f3.assetToken: tAfternoon,
            f4.assetToken: tNight,
            f5.assetToken: tNight.addingTimeInterval(600),
        ]
        let meta: [String: FrameLocalMetadata] = Dictionary(uniqueKeysWithValues: frames.map { f in
            (f.assetToken, FrameLocalMetadata(
                capturedTimestamp: times[f.assetToken]!.timeIntervalSince1970,
                hasReliableCaptureTime: true,
                classifiedTags: f.semanticTags.map { ClassifiedSceneTag(identifier: $0, confidence: 0.85) }
            ))
        })

        let chapters = RealPhotoArtboardEngine.buildNarrativeChapters(
            frames: frames,
            localMetadata: meta,
            calendar: cal
        )
        XCTAssertEqual(chapters.count, 3)
        XCTAssertEqual(chapters[0].timePart, "上午")
        XCTAssertEqual(chapters[1].timePart, "午后")
        XCTAssertEqual(chapters[2].timePart, "夜晚")
        XCTAssertFalse(chapters[0].badgeTitle.contains("夜"))
        XCTAssertFalse(chapters[1].badgeTitle.contains("夜"))
        XCTAssertTrue(chapters[2].badgeTitle.contains("夜晚"))

        // High-contrast sunlit daytime alley with 55% dark shadows must NEVER be classified as `.nightScene`
        let sunlitAlleyCat = OnDevicePhotoAnalyzer.inferSceneCategory(
            tags: ["street", "alley", "building", "sunlight"],
            containsPrimaryPortrait: false,
            averageLuminance: 0.41,
            warmthRatio: 1.22,
            darkPixelFraction: 0.56,
            toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.34, shadowRatio: 0.42, keyMood: .highContrast),
            containsPet: false,
            captureDate: tAfternoon
        )
        XCTAssertNotEqual(sunlitAlleyCat, .nightScene, "Warm sunlit alley with shadows must not be classified as nightScene")

        // Even WITHOUT EXIF captureDate, sunlit street with bright highlights must NEVER become `.nightScene`
        let untimedSunlitCat = OnDevicePhotoAnalyzer.inferSceneCategory(
            tags: ["architecture", "concrete", "shadow"],
            containsPrimaryPortrait: false,
            averageLuminance: 0.38,
            warmthRatio: 1.20,
            darkPixelFraction: 0.54,
            toneProfile: ToneProfile(highlightRatio: 0.22, midtoneRatio: 0.35, shadowRatio: 0.43, keyMood: .highContrast),
            containsPet: false,
            captureDate: nil
        )
        XCTAssertNotEqual(untimedSunlitCat, .nightScene, "Bright warm contrast frame without EXIF must not fall into nightScene")
    }

    // MARK: - 3. Honest Bookshelf Title & Zero Fabricated EXIF Lens Params

    @MainActor
    func testHonestBookshelfTitleAndNoFabricatedExifPlate() {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroStep2Honesty-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SurfaceStore(storageURL: tmpDir.appendingPathComponent("snap.json"))

        // 4 daylight street frames + 1 dark shadow frame must NOT label the whole project "夜色片段"
        let frames = [
            makeFrame(token: "asset://h/1", scene: .daylight, tags: ["street", "sky", "building"]),
            makeFrame(token: "asset://h/2", scene: .daylight, tags: ["street", "alley", "sunlight"]),
            makeFrame(token: "asset://h/3", scene: .daylight, tags: ["street", "facade", "tree"]),
            makeFrame(token: "asset://h/4", scene: .nightScene, tags: ["shadow", "corner"], palette: ["#1B1D20"], toneMood: .lowKey),
        ]
        let meta: [String: FrameLocalMetadata] = Dictionary(uniqueKeysWithValues: frames.map {
            ($0.assetToken, FrameLocalMetadata(capturedTimestamp: nil, hasReliableCaptureTime: false))
        })
        let snap = FolioSnapshot(
            tripId: "step2_daylight_wall",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            issueNumber: 8
        )
        let wallTitle = store.displayTitleForProjectSummary(snap)
        XCTAssertFalse(wallTitle.contains("夜色"), "Daylight majority album must never get bookshelf title '夜色片段': \(wallTitle)")
        XCTAssertFalse(wallTitle.contains("张"), "Bookshelf title must not append redundant photo count: \(wallTitle)")
        XCTAssertLessThanOrEqual(wallTitle.count, 10, "Bookshelf title should remain concise to avoid truncation: \(wallTitle)")

        // No EXIF focal length or aperture -> formatAuthenticExifPlate MUST NOT fabricate "mm" or "f/"
        let plateNoExif = RealPhotoArtboardEngine.formatAuthenticExifPlate(
            frame: frames[0],
            localMetadata: meta,
            authenticDate: nil,
            frameCount: 4
        )
        XCTAssertFalse(plateNoExif.contains("mm"), "Must never fabricate focal length: \(plateNoExif)")
        XCTAssertFalse(plateNoExif.contains("f/"), "Must never fabricate aperture: \(plateNoExif)")

        let dateOnly = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 4, day: 22, hour: 15, minute: 30))!
        let plateDateOnly = RealPhotoArtboardEngine.formatAuthenticExifPlate(
            frame: frames[0],
            localMetadata: meta,
            authenticDate: dateOnly,
            frameCount: 4
        )
        XCTAssertTrue(plateDateOnly.contains("04.22"))
        XCTAssertFalse(plateDateOnly.contains("mm"))
        XCTAssertFalse(plateDateOnly.contains("f/"))

        // With genuine EXIF optics -> honestly formats focal length & aperture
        let metaWithOptics: [String: FrameLocalMetadata] = [
            frames[0].assetToken: FrameLocalMetadata(
                capturedTimestamp: dateOnly.timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 35.0,
                exifAperture: 2.0
            ),
        ]
        let plateWithOptics = RealPhotoArtboardEngine.formatAuthenticExifPlate(
            frame: frames[0],
            localMetadata: metaWithOptics,
            authenticDate: dateOnly,
            frameCount: 4
        )
        XCTAssertTrue(plateWithOptics.contains("35mm"))
        XCTAssertTrue(plateWithOptics.contains("f/2"))
        XCTAssertTrue(plateWithOptics.contains("04.22"))

        // Weak signal untimed chapter -> restrained ordinal badge ("01"), zero fabricated clichés
        let weakFrames = [
            makeFrame(token: "asset://w/1", tags: ["object"]),
            makeFrame(token: "asset://w/2", tags: ["texture"]),
        ]
        let weakChapters = RealPhotoArtboardEngine.buildNarrativeChapters(frames: weakFrames, localMetadata: [:])
        XCTAssertEqual(weakChapters.count, 1)
        XCTAssertEqual(weakChapters[0].badgeTitle, "01")
    }

    // MARK: - 4. Soul Hero Pinning Locks Cover, Shifts Deck Arc & Survives Pack/Density/Disk Reload

    @MainActor
    func testSoulHeroPinLocksCoverPersistsAcrossStyleDensityAndReload() {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroStep2HeroPin-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storageURL = tmpDir.appendingPathComponent("snapshot.json")

        let street1 = makeFrame(token: "asset://pin/s1", aesthetics: 0.92, tags: ["street", "building", "sky"], palette: ["#3A6EA5", "#E8EEF2"])
        let street2 = makeFrame(token: "asset://pin/s2", aesthetics: 0.85, tags: ["street", "alley", "road"], palette: ["#4A7298", "#E5E8EC"])
        let street3 = makeFrame(token: "asset://pin/s3", aesthetics: 0.80, tags: ["street", "car", "sidewalk"], palette: ["#566D82", "#E2E4E6"])
        let food1 = makeFrame(token: "asset://pin/f1", aesthetics: 0.78, scene: .indoor, tags: ["food", "steak", "plate", "dish"], palette: ["#B85D32", "#F1E3CE"])
        let food2 = makeFrame(token: "asset://pin/f2", aesthetics: 0.76, scene: .indoor, tags: ["food", "coffee", "cup", "dessert"], palette: ["#A9643D", "#EFE4D4"])
        let frames = [street1, street2, street3, food1, food2]
        let meta: [String: FrameLocalMetadata] = Dictionary(uniqueKeysWithValues: frames.map { f in
            (f.assetToken, FrameLocalMetadata(
                capturedTimestamp: nil,
                hasReliableCaptureTime: false,
                classifiedTags: f.semanticTags.map { ClassifiedSceneTag(identifier: $0, confidence: 0.86) }
            ))
        })
        let images: [String: CGImage] = [
            street1.assetToken: makeSolidImage(width: 1600, height: 1200, r: 90, g: 140, b: 205),
            street2.assetToken: makeSolidImage(width: 1600, height: 1200, r: 105, g: 145, b: 195),
            street3.assetToken: makeSolidImage(width: 1600, height: 1200, r: 115, g: 145, b: 185),
            food1.assetToken: makeSolidImage(width: 1200, height: 1500, r: 196, g: 118, b: 74),
            food2.assetToken: makeSolidImage(width: 1200, height: 1500, r: 184, g: 124, b: 86),
        ]

        let store = SurfaceStore(storageURL: storageURL)
        store.snapshot = FolioSnapshot(
            tripId: "step2_pin_lifecycle",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            palette: ["#3A6EA5", "#E8EEF2"],
            frameLocalMetadata: meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 21
        )
        store.isViewingEmptyLanding = false
        store.isReadOnlyDemoSession = false
        store.persistToDisk()

        // Baseline auto deck opens with street chapter (highest score = street1)
        let beforeDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: store.snapshot,
            imageProvider: { images[$0] }
        )!
        XCTAssertEqual(beforeDeck.pageOutputs[0].heroToken, street1.assetToken)
        XCTAssertEqual(beforeDeck.narrativeChapters.first?.sceneDomain, .outdoorStreet)

        // Pin food1 as Soul Hero -> immediately becomes P1 Cover and flips opening chapter to `.dining`!
        store.pinArtboardHero(assetToken: food1.assetToken)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, food1.assetToken)

        let pinnedDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: store.snapshot,
            imageProvider: { images[$0] }
        )!
        XCTAssertEqual(pinnedDeck.pageOutputs[0].heroToken, food1.assetToken)
        XCTAssertEqual(pinnedDeck.narrativeChapters.first?.sceneDomain, .dining)
        XCTAssertEqual(pinnedDeck.droppedPhotoCount, 0)

        // Switch style packs & whitespace densities -> pinned Soul Hero MUST remain intact!
        store.setStylePack(.darkroomNoir)
        store.setArtboardLayoutDensity(.airy)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, food1.assetToken)
        let noirDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: store.snapshot,
            imageProvider: { images[$0] }
        )!
        XCTAssertEqual(noirDeck.pageOutputs[0].heroToken, food1.assetToken)

        store.setStylePack(.silverScope)
        store.setArtboardLayoutDensity(.dense)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, food1.assetToken)
        let scopeDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: store.snapshot,
            imageProvider: { images[$0] }
        )!
        XCTAssertEqual(scopeDeck.pageOutputs[0].heroToken, food1.assetToken)

        // Disk reload into a fresh SurfaceStore restores pinned Soul Hero identically
        let reloaded = SurfaceStore(storageURL: storageURL)
        XCTAssertTrue(reloaded.switchToProject(projectId: "step2_pin_lifecycle"))
        XCTAssertEqual(reloaded.snapshot.userLockedCoverToken, food1.assetToken)

        // One-tap unpin restores automatic cover selection cleanly
        reloaded.unpinArtboardHero()
        XCTAssertNil(reloaded.snapshot.userLockedCoverToken)
        let restoredDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: reloaded.snapshot,
            imageProvider: { images[$0] }
        )!
        XCTAssertEqual(restoredDeck.pageOutputs[0].heroToken, street1.assetToken)
    }

    // MARK: - 5. Env-Gated Real-Dataset Visual QA Exporter (Uses Real OnDevicePhotoAnalyzer, Zero Fake EXIF!)

    func testExportStep2RealDatasetVisualQAWhenEnvEnabled() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let inputRoot = env["FOLIO_STEP2_QA_INPUT_ROOT"], !inputRoot.isEmpty,
              let outDirPath = env["FOLIO_STEP2_QA_OUT_DIR"], !outDirPath.isEmpty
        else {
            return
        }

        let fm = FileManager.default
        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

        let tmpAssetsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroStep2QAAssets-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmpAssetsDir) }
        let assetStore = LocalAssetStore(baseDirectory: tmpAssetsDir)
        let analyzer = OnDevicePhotoAnalyzer(assetStore: assetStore)

        func analyzeRealFolder(_ relativePath: String, tripId: String) async throws -> (
            frames: [SemanticFrame],
            meta: [String: FrameLocalMetadata],
            images: [String: CGImage],
            fileNamesByToken: [String: String]
        ) {
            let folder = URL(fileURLWithPath: inputRoot, isDirectory: true).appendingPathComponent(relativePath, isDirectory: true)
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .filter { ["jpg", "jpeg", "png", "heic"].contains($0.pathExtension.lowercased()) }
                .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) ?? []

            var tokens: [String] = []
            var images: [String: CGImage] = [:]
            var fileNamesByToken: [String: String] = [:]
            for fileURL in files {
                let reg = try assetStore.registerStreamingImageFile(
                    at: fileURL,
                    tripId: tripId,
                    deduplicateByContentHash: false,
                    commitRegistryImmediately: false
                )
                tokens.append(reg.token)
                fileNamesByToken[reg.token] = fileURL.lastPathComponent
                if let cg = assetStore.loadDownsampledCGImage(for: reg.token, tier: .export) {
                    images[reg.token] = cg
                }
            }
            try assetStore.commitRegistry()
            let batch = await analyzer.analyzeBatch(assetTokens: tokens)
            return (batch.frames, batch.localMetadataByToken, images, fileNamesByToken)
        }

        func saveJPEG(_ cg: CGImage, name: String) throws {
            let url = outDir.appendingPathComponent(name)
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
                XCTFail("Failed creating JPEG dest for \(name)")
                return
            }
            CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(dest), "Failed finalizing JPEG \(name)")
        }

        var reportLines: [String] = ["# Step 2 Real-Dataset Visual QA Manifest", ""]

        // 1. D15 — Street + Steak Multi-Scene Deck (Auto Hero vs Pinned Food Soul Hero)
        let d15 = try await analyzeRealFolder("dev/D15", tripId: "qa_step2_d15")
        let d15SnapAuto = FolioSnapshot(
            tripId: "qa_step2_d15_auto",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: d15.frames,
            palette: OnDevicePhotoAnalyzer.aggregateDominantPalette(from: d15.frames.filter { !$0.isCulled }),
            frameLocalMetadata: d15.meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 15
        )
        if let deckAuto = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: d15SnapAuto,
            assetStore: assetStore,
            imageProvider: { d15.images[$0] }
        ) {
            reportLines.append("## D15 Auto (eligible=\(deckAuto.eligiblePhotoCount), culled=\(deckAuto.culledPhotoCount), pages=\(deckAuto.pageOutputs.count))")
            for ch in deckAuto.narrativeChapters {
                let names = ch.frames.map { d15.fileNamesByToken[$0.assetToken] ?? $0.assetToken }
                reportLines.append("- Chapter \(ch.index): `\(ch.badgeTitle)` domain=`\(ch.sceneDomain.rawValue)` frames=\(names)")
            }
            for (idx, pageOut) in deckAuto.pageOutputs.enumerated() {
                let names = pageOut.includedTokens.map { d15.fileNamesByToken[$0] ?? $0 }
                let texts = collectTexts(in: pageOut.document.nodes).map(\.text)
                reportLines.append("  - P\(idx + 1) [\(pageOut.layoutKind.rawValue)] files=\(names) texts=\(texts)")
                let joined = texts.joined(separator: " ")
                XCTAssertFalse(joined.contains("28mm"), "D15 has no EXIF optics, must not fabricate 28mm: \(joined)")
                XCTAssertFalse(joined.contains("f/1.8"), "D15 has no EXIF optics, must not fabricate f/1.8: \(joined)")
                if let cg = RealPhotoArtboardEngine.render(output: pageOut, scale: 1.0, strict: true, assetStore: assetStore, imageProvider: { d15.images[$0] }).0 {
                    try saveJPEG(cg, name: String(format: "D15_auto_p%02d.jpg", idx + 1))
                }
            }

            // Pin a dining photo (02_fluorescent_tint.jpg or any `.dining` chapter photo) as Soul Hero
            if let diningHero = deckAuto.narrativeChapters.first(where: { $0.sceneDomain == .dining })?.frames.first {
                var d15SnapPinned = d15SnapAuto
                d15SnapPinned.userLockedCoverToken = diningHero.assetToken
                if let deckPinned = RealPhotoArtboardEngine.buildOfflineNativeDeck(
                    from: d15SnapPinned,
                    assetStore: assetStore,
                    imageProvider: { d15.images[$0] }
                ) {
                    reportLines.append("")
                    reportLines.append("## D15 Pinned Hero (\(d15.fileNamesByToken[diningHero.assetToken] ?? diningHero.assetToken), pages=\(deckPinned.pageOutputs.count))")
                    for ch in deckPinned.narrativeChapters {
                        let names = ch.frames.map { d15.fileNamesByToken[$0.assetToken] ?? $0.assetToken }
                        reportLines.append("- Chapter \(ch.index): `\(ch.badgeTitle)` domain=`\(ch.sceneDomain.rawValue)` frames=\(names)")
                    }
                    for (idx, pageOut) in deckPinned.pageOutputs.enumerated() {
                        let names = pageOut.includedTokens.map { d15.fileNamesByToken[$0] ?? $0 }
                        let texts = collectTexts(in: pageOut.document.nodes).map(\.text)
                        reportLines.append("  - P\(idx + 1) [\(pageOut.layoutKind.rawValue)] files=\(names) texts=\(texts)")
                        if let cg = RealPhotoArtboardEngine.render(output: pageOut, scale: 1.0, strict: true, assetStore: assetStore, imageProvider: { d15.images[$0] }).0 {
                            try saveJPEG(cg, name: String(format: "D15_pinned_p%02d.jpg", idx + 1))
                        }
                    }
                }
            }
        }

        // 2. D12 — Multi-Scene 6-Photo Deck (Auto vs Pinned Hero)
        let d12 = try await analyzeRealFolder("dev/D12", tripId: "qa_step2_d12")
        let d12Snap = FolioSnapshot(
            tripId: "qa_step2_d12",
            title: "这组照片",
            publishMode: .xiaohongshuCarousel,
            frames: d12.frames,
            palette: OnDevicePhotoAnalyzer.aggregateDominantPalette(from: d12.frames.filter { !$0.isCulled }),
            frameLocalMetadata: d12.meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 12
        )
        if let d12Auto = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: d12Snap,
            assetStore: assetStore,
            imageProvider: { d12.images[$0] }
        ) {
            reportLines.append("")
            reportLines.append("## D12 Auto (eligible=\(d12Auto.eligiblePhotoCount), pages=\(d12Auto.pageOutputs.count))")
            for ch in d12Auto.narrativeChapters {
                let names = ch.frames.map { d12.fileNamesByToken[$0.assetToken] ?? $0.assetToken }
                reportLines.append("- Chapter \(ch.index): `\(ch.badgeTitle)` domain=`\(ch.sceneDomain.rawValue)` frames=\(names)")
            }
            for (idx, pageOut) in d12Auto.pageOutputs.enumerated() {
                let names = pageOut.includedTokens.map { d12.fileNamesByToken[$0] ?? $0 }
                let texts = collectTexts(in: pageOut.document.nodes).map(\.text)
                reportLines.append("  - P\(idx + 1) [\(pageOut.layoutKind.rawValue)] files=\(names) texts=\(texts)")
                let joined = texts.joined(separator: " ")
                XCTAssertFalse(joined.contains("28mm"), "D12 has no EXIF optics, must not fabricate 28mm: \(joined)")
                if let cg = RealPhotoArtboardEngine.render(output: pageOut, scale: 1.0, strict: true, assetStore: assetStore, imageProvider: { d12.images[$0] }).0 {
                    try saveJPEG(cg, name: String(format: "D12_auto_p%02d.jpg", idx + 1))
                }
            }
            if let altHero = d12.frames.filter({ !$0.isCulled && $0.assetToken != d12Auto.pageOutputs[0].heroToken }).last {
                var d12PinnedSnap = d12Snap
                d12PinnedSnap.userLockedCoverToken = altHero.assetToken
                if let d12Pinned = RealPhotoArtboardEngine.buildOfflineNativeDeck(
                    from: d12PinnedSnap,
                    assetStore: assetStore,
                    imageProvider: { d12.images[$0] }
                ), let cg = RealPhotoArtboardEngine.render(output: d12Pinned.pageOutputs[0], scale: 1.0, strict: true, assetStore: assetStore, imageProvider: { d12.images[$0] }).0 {
                    reportLines.append("- D12 Pinned Hero Cover: \(d12.fileNamesByToken[altHero.assetToken] ?? altHero.assetToken) (chapters=\(d12Pinned.narrativeChapters.map(\.badgeTitle)))")
                    try saveJPEG(cg, name: "D12_pinned_p01_cover.jpg")
                }
            }
        }

        // 3. D06 — Sunset / Warm Backlight (Honest Non-Night + Zero Fake EXIF)
        let d06 = try await analyzeRealFolder("dev/D06", tripId: "qa_step2_d06")
        let d06Snap = FolioSnapshot(
            tripId: "qa_step2_d06",
            title: "这组照片",
            publishMode: .artboardPoster,
            frames: d06.frames,
            palette: OnDevicePhotoAnalyzer.aggregateDominantPalette(from: d06.frames.filter { !$0.isCulled }),
            frameLocalMetadata: d06.meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 6
        )
        if let out = RealPhotoArtboardEngine.buildArtboard(from: d06Snap, stylePackOverride: .warmCotton, assetStore: assetStore, imageProvider: { d06.images[$0] }),
           let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, assetStore: assetStore, imageProvider: { d06.images[$0] }).0 {
            let texts = collectTexts(in: out.document.nodes).map(\.text)
            reportLines.append("")
            reportLines.append("## D06 Warm Cotton texts=\(texts) scenes=\(d06.frames.map(\.sceneCategory.rawValue))")
            XCTAssertFalse(texts.joined(separator: " ").contains("28mm"))
            try saveJPEG(cg, name: "D06_warm_cotton_honest.jpg")
        }

        // 4. H08 — Everyday Casual (Honest Non-Night + Zero Fake EXIF)
        let h08 = try await analyzeRealFolder("holdout/H08", tripId: "qa_step2_h08")
        let h08Snap = FolioSnapshot(
            tripId: "qa_step2_h08",
            title: "这组照片",
            publishMode: .artboardPoster,
            frames: h08.frames,
            palette: OnDevicePhotoAnalyzer.aggregateDominantPalette(from: h08.frames.filter { !$0.isCulled }),
            frameLocalMetadata: h08.meta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton),
            issueNumber: 8
        )
        if let out = RealPhotoArtboardEngine.buildArtboard(from: h08Snap, stylePackOverride: .warmCotton, assetStore: assetStore, imageProvider: { h08.images[$0] }),
           let cg = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, assetStore: assetStore, imageProvider: { h08.images[$0] }).0 {
            let texts = collectTexts(in: out.document.nodes).map(\.text)
            reportLines.append("## H08 Warm Cotton texts=\(texts) scenes=\(h08.frames.map(\.sceneCategory.rawValue))")
            XCTAssertFalse(texts.joined(separator: " ").contains("28mm"))
            try saveJPEG(cg, name: "H08_warm_cotton_honest.jpg")
        }

        try reportLines.joined(separator: "\n").write(
            to: outDir.appendingPathComponent("manifest.md"),
            atomically: true,
            encoding: .utf8
        )
    }
}
