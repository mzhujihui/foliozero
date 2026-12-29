import AVFoundation
import CoreGraphics
import Foundation
import PDFKit
import XCTest
@testable import FolioZeroKit

final class AstraR1AuditRegressionTests: XCTestCase {

    // MARK: - Helpers

    private func makeTestCGImage(
        width: Int,
        height: Int,
        r: UInt8,
        g: UInt8,
        b: UInt8
    ) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let off = (y * width + x) * 4
                let shift = UInt8((x + y) % 24)
                pixels[off] = UInt8(min(255, Int(r) + Int(shift / 2)))
                pixels[off + 1] = UInt8(min(255, Int(g) + Int(shift / 3)))
                pixels[off + 2] = UInt8(min(255, Int(b) + Int(shift / 4)))
                pixels[off + 3] = 255
            }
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

    private func makeFramesAndImages(
        prefix: String,
        count: Int,
        wideIndex: Int? = nil
    ) -> ([SemanticFrame], [String: FrameLocalMetadata], [String: CGImage]) {
        var frames: [SemanticFrame] = []
        var meta: [String: FrameLocalMetadata] = [:]
        var images: [String: CGImage] = [:]
        let baseDate = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 6, day: 12, hour: 15, minute: 0)
        )!

        for i in 0..<count {
            let tok = "asset://\(prefix)/frame_\(i)"
            let isWide = (wideIndex == i)
            let w = isWide ? 1600 : 1200
            let h = isWide ? 960 : 1500
            frames.append(SemanticFrame(
                assetToken: tok,
                aspectRatio: Double(w) / Double(h),
                orientation: isWide ? .landscape : .portrait,
                aestheticsScore: 0.92 - Double(i) * 0.02,
                sharpnessScore: 0.88,
                sceneCategory: .daylight,
                semanticTags: ["street", "architecture", "sunlight"],
                dominantPalette: ["#C78A58", "#E6DED3", "#2E353B"],
                saliencyBox: SaliencyBox(x: 0.22, y: 0.20, width: 0.56, height: 0.60),
                clusterId: "\(prefix)_c_\(i)",
                relativeStopLabel: "第 \(i + 1) 张",
                capturedTimeBucket: "06-12 15:00"
            ))
            meta[tok] = FrameLocalMetadata(
                capturedTimestamp: baseDate.addingTimeInterval(Double(i) * 1800).timeIntervalSince1970,
                hasReliableCaptureTime: true,
                exifFocalLengthMm: 35.0,
                exifAperture: 2.0
            )
            images[tok] = makeTestCGImage(
                width: w,
                height: h,
                r: UInt8(75 + (i * 21) % 140),
                g: UInt8(85 + (i * 17) % 130),
                b: UInt8(95 + (i * 19) % 120)
            )
        }
        return (frames, meta, images)
    }

    // MARK: - P0-1: Export Scope Strictly Honors Current Selection (Zero Unselected Pool Leakage)

    func testP0_1_ExportScopeStrictlyRespectsArtboardPosterAndMomentsSelection() async throws {
        let (frames, meta, images) = makeFramesAndImages(prefix: "p0_1_scope", count: 7, wideIndex: 2)
        let selectedTokens = Array(frames.prefix(4).map(\.assetToken))
        let unselectedTokens = Set(frames.dropFirst(4).map(\.assetToken))

        var draft = RealPhotoArtboardDraft()
        draft.stylePack = .warmCotton
        draft.layoutKind = .magazinePage
        draft.selectedTokens = selectedTokens
        draft.customTitle = "精选四帧"

        let posterSnapshot = FolioSnapshot(
            tripId: "trip_p0_1_poster",
            title: "精选四帧",
            narrativeAnchor: "精选四帧",
            publishMode: .artboardPoster,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: draft,
            issueNumber: 4
        )

        // 1. Track every token requested during PDF export -> must NEVER touch unselected pool tokens!
        let lock = NSLock()
        var pdfRequestedTokens = Set<String>()
        let pdfResult = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: posterSnapshot,
            imageProvider: { token in
                lock.lock()
                pdfRequestedTokens.insert(token)
                lock.unlock()
                return images[token]
            }
        )
        defer { try? FileManager.default.removeItem(at: pdfResult.fileURL.deletingLastPathComponent()) }

        XCTAssertEqual(pdfResult.pageCount, 1, "Single-poster mode must export 1 page, never promote to multi-page deck")
        XCTAssertTrue(
            pdfRequestedTokens.isDisjoint(with: unselectedTokens),
            "PDF export leaked unselected pool photos: \(pdfRequestedTokens.intersection(unselectedTokens))"
        )

        // 2. Track every token requested during 4-second Reveal Video export -> must NEVER touch unselected pool tokens!
        var videoRequestedTokens = Set<String>()
        let videoResult = try await FolioRevealVideoExporter.exportRevealVideo(
            from: posterSnapshot,
            configuration: FolioRevealVideoExporter.ExportConfiguration(width: 540, height: 960, fps: 15, durationSeconds: 1.0, bitRate: 2_000_000),
            imageProvider: { token in
                lock.lock()
                videoRequestedTokens.insert(token)
                lock.unlock()
                return images[token]
            }
        )
        defer { try? FileManager.default.removeItem(at: videoResult.fileURL.deletingLastPathComponent()) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: videoResult.fileURL.path))
        XCTAssertTrue(
            videoRequestedTokens.isDisjoint(with: unselectedTokens),
            "Video export leaked unselected pool photos: \(videoRequestedTokens.intersection(unselectedTokens))"
        )

        // 3. Moments Grid mode with 12 eligible photos (9 planned cells, 3 unselected): scope must exclude unselected 3
        let (twelveFrames, twelveMeta, twelveImages) = makeFramesAndImages(prefix: "p0_1_moments", count: 12)
        let momentsSnap = FolioSnapshot(
            tripId: "trip_p0_1_moments",
            title: "九格选片",
            publishMode: .momentsGrid,
            frames: twelveFrames,
            frameLocalMetadata: twelveMeta,
            issueNumber: 5
        )
        let plannedSet = Set(momentsSnap.plannedMomentsCells().map(\.frame.assetToken))
        XCTAssertEqual(plannedSet.count, 9)
        let scoped = RealPhotoArtboardEngine.resolvePublishScopedOutputs(
            from: momentsSnap,
            imageProvider: { twelveImages[$0] }
        )
        let exportedTokens = Set(scoped.outputs.flatMap(\.includedTokens))
        XCTAssertFalse(exportedTokens.isEmpty)
        XCTAssertTrue(
            exportedTokens.isSubset(of: plannedSet),
            "Moments export included tokens outside planned 9-grid: \(exportedTokens.subtracting(plannedSet))"
        )
    }

    // MARK: - P0-2: Strict Rendering Aborts PDF & Video on Missing Assets (Never Draws X Placeholders)

    func testP0_2_MissingPhotoAbortsPDFAndVideoWithoutPlaceholderOrResidualFile() async throws {
        let (frames, meta, images) = makeFramesAndImages(prefix: "p0_2_missing", count: 6, wideIndex: 2)
        let missingToken = frames[3].assetToken
        var incompleteImages = images
        incompleteImages.removeValue(forKey: missingToken)

        var draft = RealPhotoArtboardDraft()
        draft.stylePack = .warmCotton
        draft.layoutKind = .magazinePage
        draft.customTitle = "缺图拦截"

        let snapshot = FolioSnapshot(
            tripId: "trip_p0_2_missing",
            title: "缺图拦截",
            narrativeAnchor: "缺图拦截",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: draft,
            issueNumber: 6
        )

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroP0_2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // 1. A5 Print PDF must throw missingPhotoAsset and leave ZERO output file
        let pdfOutURL = tmpDir.appendingPathComponent("should-not-exist.pdf")
        XCTAssertThrowsError(
            try FolioPrintPDFExporter.exportA5PrintPDF(
                from: snapshot,
                outputURL: pdfOutURL,
                imageProvider: { incompleteImages[$0] }
            )
        ) { error in
            guard case FolioPrintPDFExporter.ExportError.missingPhotoAsset = error else {
                XCTFail("Expected missingPhotoAsset error, got: \(error)")
                return
            }
            XCTAssertFalse((error.localizedDescription).isEmpty)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: pdfOutURL.path), "Failed PDF export must remove partial file")

        // 2. 4-second Reveal Video must throw missingPhotoAsset and leave ZERO output file
        let mp4OutURL = tmpDir.appendingPathComponent("should-not-exist.mp4")
        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: snapshot,
                outputURL: mp4OutURL,
                imageProvider: { incompleteImages[$0] }
            )
            XCTFail("Expected reveal video export to abort when a photo asset is missing")
        } catch let error as FolioRevealVideoExporter.ExportError {
            guard case .missingPhotoAsset = error else {
                XCTFail("Expected missingPhotoAsset error, got: \(error)")
                return
            }
            XCTAssertFalse((error.localizedDescription).isEmpty)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: mp4OutURL.path), "Failed video export must remove partial MP4")
    }

    // MARK: - P0-3: Export Failure Records Exact Failed Endpoint Action for In-Place Retry

    @MainActor
    func testP0_3_FailedExportActionIsRecordedAccuratelyForAllEndpoints() {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroP0_3-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SurfaceStore(storageURL: tmpDir.appendingPathComponent("snap.json"))

        let endpoints: [ExportActionKind] = [
            .directShare(deckShareMode: .spreadMerged),
            .directShare(deckShareMode: .carouselSplit),
            .saveToPhotos(forceRepeatWrite: false),
            .saveToPhotos(forceRepeatWrite: true),
            .revealVideo,
            .saveRevealVideoToPhotos,
            .printPDF,
        ]

        for action in endpoints {
            let (taskID, _) = store.beginExportTask(action: action)
            XCTAssertNil(store.lastFailedExportAction, "Starting a fresh task must clear prior failed action")
            XCTAssertEqual(store.activeExportAction, action)

            store.recordExportFailure(forTaskID: taskID, message: "模拟失败")
            XCTAssertEqual(store.lastFailedExportAction, action, "In-place retry must remember exact failed action \(action)")

            // Stale task ID must never clobber current failed action
            store.recordExportFailure(forTaskID: UUID(), message: "过期任务")
            XCTAssertEqual(store.lastFailedExportAction, action)

            store.invalidateTransientExportState()
            XCTAssertNil(store.lastFailedExportAction)
            XCTAssertNil(store.activeExportAction)
        }

        // Permission failure on saveRevealVideoToPhotos also captures exact failed action
        let (permTaskID, _) = store.beginExportTask(action: .saveRevealVideoToPhotos)
        store.recordExportPermissionOutcome(forTaskID: permTaskID, denied: true, restrictedMessage: nil)
        XCTAssertEqual(store.lastFailedExportAction, .saveRevealVideoToPhotos)
    }

    // MARK: - P1-4: A5 Print PDF Verso/Recto Cross-Spread Alignment, Paper Liner & Post-Write PDFDocument Verification

    func testP1_4_PrintPDFCrossSpreadStartsOnEvenPageAndInsertsLinerWhenOddAligned() throws {
        let (frames, meta, images) = makeFramesAndImages(prefix: "p1_4_impose", count: 6, wideIndex: 2)
        var draft = RealPhotoArtboardDraft()
        draft.stylePack = .warmCotton
        draft.layoutKind = .magazinePage
        draft.customTitle = "对页排版"

        let snapshot = FolioSnapshot(
            tripId: "trip_p1_4_impose",
            title: "对页排版",
            narrativeAnchor: "对页排版",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: draft,
            issueNumber: 9
        )

        // A. Natural deck -> cross-spread starts on EVEN 1-based page (verso/left)
        let naturalResult = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: snapshot,
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: naturalResult.fileURL.deletingLastPathComponent()) }

        XCTAssertFalse(naturalResult.crossSpreadStartPageNumbers.isEmpty, "Deck with wide landscape photo should contain a cross-spread")
        for startPage in naturalResult.crossSpreadStartPageNumbers {
            XCTAssertEqual(startPage % 2, 0, "Cross-spread left page must land on EVEN verso page, got page \(startPage)")
        }
        let naturalPDF = try XCTUnwrap(PDFDocument(url: naturalResult.fileURL))
        XCTAssertEqual(naturalPDF.pageCount, naturalResult.pageCount)

        // B. Synthetic odd-aligned deck [cover (P1), interior (P2), crossLeft (P3-ODD!), crossRight (P4), colophon (P5)]
        //    Imposition MUST insert a restrained paper liner at Page 3 and place cross-spread on Page 4 (verso) + Page 5 (recto)!
        let deckOutputs = try XCTUnwrap(
            RealPhotoArtboardEngine.buildDeckOutputs(from: snapshot, imageProvider: { images[$0] })
        )
        let contactItems = RealPhotoArtboardEngine.buildContactSheetItems(from: deckOutputs)
        guard let spreadItem = contactItems.first(where: {
            if case .crossSpreadPair = $0 { return true }
            return false
        }), case .crossSpreadPair(let leftIdx, let rightIdx, _) = spreadItem else {
            return XCTFail("Expected crossSpreadPair in test deck")
        }
        let singleIndices = deckOutputs.indices.filter { $0 != 0 && $0 != leftIdx && $0 != rightIdx }
        let interiorIdx = try XCTUnwrap(singleIndices.first)
        let colophonIdx = try XCTUnwrap(deckOutputs.indices.last)

        let oddAlignedOutputs = [
            deckOutputs[0],
            deckOutputs[interiorIdx],
            deckOutputs[leftIdx],
            deckOutputs[rightIdx],
            deckOutputs[colophonIdx],
        ]

        let oddResult = try FolioPrintPDFExporter.exportA5PrintPDF(
            fromOutputs: oddAlignedOutputs,
            titleText: "对页补衬页",
            issueText: "No.009",
            issueSlug: "no009",
            imageProvider: { images[$0] }
        )
        defer { try? FileManager.default.removeItem(at: oddResult.fileURL.deletingLastPathComponent()) }

        XCTAssertEqual(oddResult.insertedLinerPageNumbers, [3], "Odd-aligned cross-spread must insert 1 paper liner at Page 3")
        XCTAssertEqual(oddResult.crossSpreadStartPageNumbers, [4], "Cross-spread left page must shift to Page 4 (even/verso)")
        XCTAssertEqual(oddResult.pageCount, oddAlignedOutputs.count + 1)

        let verifiedOddPDF = try XCTUnwrap(PDFDocument(url: oddResult.fileURL))
        XCTAssertEqual(verifiedOddPDF.pageCount, oddResult.pageCount)
    }

    // MARK: - P1-5: Unpinning Hero Synchronizes SplitSpread Body Without Duplicate New Hero or Lost Old Hero

    @MainActor
    func testP1_5_UnpinArtboardHeroSynchronizesBodySplitsWithZeroDuplicatesOrDrops() {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroP1_5-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SurfaceStore(storageURL: tmpDir.appendingPathComponent("snap.json"))

        let (frames, meta, _) = makeFramesAndImages(prefix: "p1_5_unpin", count: 4)
        let f0 = frames[0].assetToken // highest aesthetics score -> auto cover
        let f1 = frames[1].assetToken
        let f2 = frames[2].assetToken
        let f3 = frames[3].assetToken

        let rootId = "folio_root"
        let splitId = "split_body_1"
        let components: [String: A2UIComponentNode] = [
            rootId: A2UIComponentNode(
                id: rootId,
                component: [
                    "HeroSpread": .object([
                        "assetToken": .string(f0),
                        "aspectRatio": .double(frames[0].aspectRatio),
                        "locked": .bool(false),
                        "children": .array([.string(splitId)]),
                    ]),
                ]
            ),
            splitId: A2UIComponentNode(
                id: splitId,
                component: [
                    "SplitSpread": .object([
                        "items": .array([
                            .object(["assetToken": .string(f1), "caption": .string("f1")]),
                            .object(["assetToken": .string(f2), "caption": .string("f2")]),
                            .object(["assetToken": .string(f3), "caption": .string("f3")]),
                        ]),
                    ]),
                ]
            ),
        ]

        store.snapshot = FolioSnapshot(
            tripId: "trip_p1_5_unpin",
            rootComponentId: rootId,
            title: "取消钉选同步",
            publishMode: .longFormZine,
            frames: frames,
            components: components,
            frameLocalMetadata: meta,
            activeMomentsOrder: [f1, f0, f2, f3],
            issueNumber: 11
        )
        store.isViewingEmptyLanding = false
        store.isReadOnlyDemoSession = false

        // 1. Pin f2 as Hero -> HeroSpread becomes f2, SplitSpread swaps f2 -> f0
        store.pinArtboardHero(assetToken: f2)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, f2)
        XCTAssertEqual(store.snapshot.components[rootId]?.props["assetToken"]?.stringValue, f2)
        let bodyAfterPin = (store.snapshot.components[splitId]?.props["items"]?.arrayValue ?? [])
            .compactMap { $0["assetToken"]?.stringValue }
        XCTAssertEqual(Set(bodyAfterPin), Set([f0, f1, f3]))
        XCTAssertFalse(bodyAfterPin.contains(f2))

        // 2. Unpin Hero -> HeroSpread reverts to auto cover f0 (locked: false),
        //    AND SplitSpread swaps f0 -> f2 so f2 returns and f0 is NOT duplicated!
        store.unpinArtboardHero()
        XCTAssertNil(store.snapshot.userLockedCoverToken)
        XCTAssertEqual(store.snapshot.components[rootId]?.props["assetToken"]?.stringValue, f0)
        XCTAssertEqual(store.snapshot.components[rootId]?.props["locked"]?.boolValue, false)

        let bodyAfterUnpin = (store.snapshot.components[splitId]?.props["items"]?.arrayValue ?? [])
            .compactMap { $0["assetToken"]?.stringValue }
        XCTAssertEqual(bodyAfterUnpin.count, 3, "Body slot count must stay 3 with zero duplicates")
        XCTAssertEqual(Set(bodyAfterUnpin), Set([f1, f2, f3]), "Displaced old pinned cover f2 must return and new auto cover f0 must not duplicate")
        XCTAssertFalse(bodyAfterUnpin.contains(f0), "Auto cover f0 must not appear in SplitSpread body")
    }

    // MARK: - P1-6: Legacy Projects Receive Stable Unique Persisted Issue Numbers & Counter Write Failure Throws

    @MainActor
    func testP1_6_LegacyProjectsGetUniqueStableIssueNumbersAndCounterFailureThrows() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroP1_6-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let foliosDir = tmpDir.appendingPathComponent("Folios", isDirectory: true)
        let indexURL = tmpDir.appendingPathComponent("projects-index.json")
        let storageURL = tmpDir.appendingPathComponent("folio-snapshot.json")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        // Seed 3 unnumbered legacy projects (issueNumber == nil) with distinct updatedAt timestamps
        let t1 = Date(timeIntervalSince1970: 1_700_000_100)
        let t2 = Date(timeIntervalSince1970: 1_700_000_200)
        let t3 = Date(timeIntervalSince1970: 1_700_000_300)
        let legacySpecs: [(id: String, title: String, updatedAt: Date)] = [
            ("legacy_oldest", "旧稿一", t1),
            ("legacy_middle", "旧稿二", t2),
            ("legacy_newest", "旧稿三", t3),
        ]

        var summaries: [FolioProjectSummary] = []
        for spec in legacySpecs {
            let (frames, meta, _) = makeFramesAndImages(prefix: spec.id, count: 3)
            let snap = FolioSnapshot(
                tripId: spec.id,
                title: spec.title,
                publishMode: .artboardPoster,
                frames: frames,
                frameLocalMetadata: meta,
                issueNumber: nil,
                updatedAt: spec.updatedAt
            )
            let projDir = foliosDir.appendingPathComponent(spec.id, isDirectory: true)
            try FileManager.default.createDirectory(at: projDir, withIntermediateDirectories: true)
            try encoder.encode(snap).write(to: projDir.appendingPathComponent("snapshot.json"))
            summaries.append(FolioProjectSummary(
                projectId: spec.id,
                title: spec.title,
                coverAssetToken: frames.first?.assetToken,
                totalPhotoCount: frames.count,
                selectedPhotoCount: frames.count,
                publishMode: .artboardPoster,
                issueNumber: nil,
                updatedAt: spec.updatedAt,
                isBuiltInDemo: false
            ))
        }

        let index = ProjectsIndex(version: 1, activeProjectId: "legacy_newest", projects: summaries)
        try encoder.encode(index).write(to: indexURL)

        // First bootstrap (WITHOUT editing any project) must assign unique persisted issue numbers in oldest-first order
        let store1 = SurfaceStore(storageURL: storageURL)
        let map1 = Dictionary(uniqueKeysWithValues: store1.projectSummaries.map { ($0.projectId, $0.issueNumber) })
        XCTAssertEqual(map1["legacy_oldest"] ?? nil, 1)
        XCTAssertEqual(map1["legacy_middle"] ?? nil, 2)
        XCTAssertEqual(map1["legacy_newest"] ?? nil, 3)

        // Verify each snapshot.json on disk persisted its unique issueNumber
        for (id, expected) in [("legacy_oldest", 1), ("legacy_middle", 2), ("legacy_newest", 3)] {
            let loaded = try XCTUnwrap(store1.loadPersistedSnapshot(projectId: id))
            XCTAssertEqual(loaded.issueNumber, expected)
            XCTAssertEqual(loaded.formattedIssueNumber, String(format: "No.%03d", expected))
        }

        // Second cold bootstrap preserves exact same numbers with zero re-allocation
        let store2 = SurfaceStore(storageURL: storageURL)
        let map2 = Dictionary(uniqueKeysWithValues: store2.projectSummaries.map { ($0.projectId, $0.issueNumber) })
        XCTAssertEqual(map2["legacy_oldest"] ?? nil, 1)
        XCTAssertEqual(map2["legacy_middle"] ?? nil, 2)
        XCTAssertEqual(map2["legacy_newest"] ?? nil, 3)
        XCTAssertEqual(ProjectArchiveStore.peekNextIssueNumber(in: tmpDir), 4)

        // Unassigned non-demo snapshot must NOT fabricate "No.001"
        let unassigned = FolioSnapshot(tripId: "unassigned_mem", title: "草稿", issueNumber: nil)
        XCTAssertNotEqual(unassigned.formattedIssueNumber, "No.001")

        // Counter persistence failure MUST throw instead of silently handing out duplicate numbers
        let brokenDir = tmpDir.appendingPathComponent("broken-counter-dir", isDirectory: true)
        let blockingCounterDir = ProjectArchiveStore.issueCounterURL(in: brokenDir)
        try FileManager.default.createDirectory(at: blockingCounterDir, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ProjectArchiveStore.allocateNextIssueNumber(in: brokenDir)) { error in
            guard case IssueCounterError.persistenceFailed = error else {
                XCTFail("Expected IssueCounterError.persistenceFailed, got: \(error)")
                return
            }
        }
    }

    // MARK: - P1-7: Cancelled Reveal Video Export Calls cancelWriting & Cleans Up Residual MP4

    func testP1_7_RevealVideoCancellationRemovesResidualMP4Cleanly() async throws {
        let (frames, meta, images) = makeFramesAndImages(prefix: "p1_7_cancel", count: 6, wideIndex: 2)
        var draft = RealPhotoArtboardDraft()
        draft.stylePack = .warmCotton
        draft.layoutKind = .magazinePage
        draft.customTitle = "取消清理"

        let snapshot = FolioSnapshot(
            tripId: "trip_p1_7_cancel",
            title: "取消清理",
            narrativeAnchor: "取消清理",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            artboardDraft: draft,
            issueNumber: 12
        )

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroP1_7-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let targetMP4 = tmpDir.appendingPathComponent("cancelled-reveal.mp4")

        // Start a full 4.2s 1080p export and cancel mid-encoding
        let task = Task {
            try await FolioRevealVideoExporter.exportRevealVideo(
                from: snapshot,
                configuration: .standardVertical,
                outputURL: targetMP4,
                imageProvider: { images[$0] }
            )
        }

        // Wait briefly so storyboard builds and AVAssetWriter begins writing frames, then cancel
        try await Task.sleep(nanoseconds: 120_000_000)
        task.cancel()

        do {
            _ = try await task.value
            // If a very fast machine somehow finished before 120ms, explicitly test pre-cancelled path too
        } catch is CancellationError {
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: targetMP4.path),
                "Cancelled video export must cancelWriting() and delete residual MP4"
            )
        }

        // Deterministic pre-cancelled check guarantees zero residual MP4
        let preCancelledMP4 = tmpDir.appendingPathComponent("pre-cancelled-reveal.mp4")
        let preCancelledTask = Task { () -> FolioRevealVideoExporter.ExportResult in
            try await Task.sleep(nanoseconds: 10_000_000)
            return try await FolioRevealVideoExporter.exportRevealVideo(
                from: snapshot,
                outputURL: preCancelledMP4,
                imageProvider: { images[$0] }
            )
        }
        preCancelledTask.cancel()
        do {
            _ = try await preCancelledTask.value
            XCTFail("Pre-cancelled export must throw CancellationError")
        } catch is CancellationError {
            XCTAssertFalse(FileManager.default.fileExists(atPath: preCancelledMP4.path))
        }
    }

    // MARK: - P2-8: Xiaohongshu Editorial Copy Eliminates Duplicate Frame Count Phrasing

    func testP2_8_XiaohongshuCopyHasZeroDuplicateFrameCount() {
        let (frames, meta, _) = makeFramesAndImages(prefix: "p2_8_copy", count: 6)

        // Case 1: No anchor, with reliable EXIF timestamps, with slide count — human copy must NEVER emit software frame/page jargon
        let withTimeAndPages = SocialCopyGenerator.xiaohongshuCopy(
            style: .minimal,
            narrativeAnchor: nil,
            title: "这组照片",
            frames: frames,
            slideCount: 6,
            totalInputCount: 6,
            localMetadata: meta,
            isBuiltInDemo: false
        )
        XCTAssertEqual(occurrences(of: "6 帧", in: withTimeAndPages.fullCopyText), 0, "Human copy must not emit frame counts: \(withTimeAndPages.fullCopyText)")
        XCTAssertFalse(withTimeAndPages.fullCopyText.contains("离线付印"))
        XCTAssertTrue(withTimeAndPages.title.contains("周五午后"), "Minimal copy should preserve authentic time: \(withTimeAndPages.title)")

        // Case 2: No anchor, without EXIF timestamps, without slide count
        let noTimeNoPages = SocialCopyGenerator.xiaohongshuCopy(
            style: .atmosphere,
            narrativeAnchor: nil,
            title: "这组照片",
            frames: frames,
            slideCount: nil,
            totalInputCount: 6,
            localMetadata: [:],
            isBuiltInDemo: false
        )
        XCTAssertEqual(occurrences(of: "6 帧", in: noTimeNoPages.fullCopyText), 0, "Human copy must not emit frame counts: \(noTimeNoPages.fullCopyText)")
        XCTAssertFalse(noTimeNoPages.body.contains("收录 6 帧"))
        XCTAssertFalse(noTimeNoPages.fullCopyText.contains("留此"))
    }

    // MARK: - R2-P0: Moments Grid Select A -> Append B (eligible <= 4) Must Never Backfill B into Reveal Video

    func testR2_P0_MomentsGridSelectAThenAppendBExcludesBFromRevealVideoAndPDF() async throws {
        let (frames, meta, images) = makeFramesAndImages(prefix: "r2_p0_moments_append", count: 2)
        let frameA = frames[0]
        let frameB = frames[1]

        // Simulate Moments Grid initially having only A, then appending B into candidate pool
        // (`activeMomentsOrder` keeps `[A]`, while `frames` now has `[A, B]` -> 2 eligible <= 4).
        // Also attach a stale curatedArtboardDocument referencing B to ensure out-of-scope pre-layouts are cleared.
        var staleSnapForCurated = FolioSnapshot(
            tripId: "trip_r2_stale_curated",
            title: "旧预排",
            publishMode: .artboardPoster,
            frames: [frameB],
            frameLocalMetadata: meta,
            issueNumber: 1
        )
        let staleDoc = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(from: staleSnapForCurated, imageProvider: { images[$0] })?.document
        )
        staleSnapForCurated.curatedArtboardDocument = staleDoc

        let momentsAfterAppend = FolioSnapshot(
            tripId: "trip_r2_moments_append",
            title: "九格追加不越界",
            narrativeAnchor: "九格追加不越界",
            publishMode: .momentsGrid,
            frames: [frameA, frameB],
            frameLocalMetadata: meta,
            activeMomentsOrder: [frameA.assetToken],
            curatedArtboardDocument: staleDoc,
            issueNumber: 14
        )
        XCTAssertEqual(momentsAfterAppend.plannedMomentsCells().map(\.frame.assetToken), [frameA.assetToken])

        let lock = NSLock()
        var videoRequestedTokens = Set<String>()
        let videoResult = try await FolioRevealVideoExporter.exportRevealVideo(
            from: momentsAfterAppend,
            configuration: FolioRevealVideoExporter.ExportConfiguration(width: 540, height: 960, fps: 15, durationSeconds: 1.0, bitRate: 2_000_000),
            imageProvider: { token in
                lock.lock()
                videoRequestedTokens.insert(token)
                lock.unlock()
                return images[token]
            }
        )
        defer { try? FileManager.default.removeItem(at: videoResult.fileURL.deletingLastPathComponent()) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: videoResult.fileURL.path))
        XCTAssertTrue(videoRequestedTokens.contains(frameA.assetToken))
        XCTAssertFalse(
            videoRequestedTokens.contains(frameB.assetToken),
            "Reveal video alternate plate must not backfill unselected appended photo B: \(videoRequestedTokens)"
        )

        var pdfRequestedTokens = Set<String>()
        let pdfResult = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: momentsAfterAppend,
            imageProvider: { token in
                lock.lock()
                pdfRequestedTokens.insert(token)
                lock.unlock()
                return images[token]
            }
        )
        defer { try? FileManager.default.removeItem(at: pdfResult.fileURL.deletingLastPathComponent()) }

        XCTAssertEqual(pdfResult.pageCount, 1)
        XCTAssertTrue(pdfRequestedTokens.contains(frameA.assetToken))
        XCTAssertFalse(
            pdfRequestedTokens.contains(frameB.assetToken),
            "PDF export must not include unselected appended photo B: \(pdfRequestedTokens)"
        )
    }

    // MARK: - R2-P1: Unpinning Cover B Preserves Independent Frame Lock on Restored Auto Cover A

    @MainActor
    func testR2_P1_UnpinCoverBPreservesIndependentFrameLockOnAutoCoverA() {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroR2_P1-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SurfaceStore(storageURL: tmpDir.appendingPathComponent("snap.json"))

        let (frames, meta, _) = makeFramesAndImages(prefix: "r2_p1_lock_preserve", count: 4)
        let tokenA = frames[0].assetToken // highest score -> auto cover
        let tokenB = frames[1].assetToken
        let tokenC = frames[2].assetToken
        let tokenD = frames[3].assetToken

        let rootId = "folio_root"
        let splitId = "split_body_1"
        let components: [String: A2UIComponentNode] = [
            rootId: A2UIComponentNode(
                id: rootId,
                component: [
                    "HeroSpread": .object([
                        "assetToken": .string(tokenA),
                        "aspectRatio": .double(frames[0].aspectRatio),
                        "locked": .bool(false),
                        "children": .array([.string(splitId)]),
                    ]),
                ]
            ),
            splitId: A2UIComponentNode(
                id: splitId,
                component: [
                    "SplitSpread": .object([
                        "items": .array([
                            .object(["assetToken": .string(tokenB), "caption": .string("B")]),
                            .object(["assetToken": .string(tokenC), "caption": .string("C")]),
                            .object(["assetToken": .string(tokenD), "caption": .string("D")]),
                        ]),
                    ]),
                ]
            ),
        ]

        store.snapshot = FolioSnapshot(
            tripId: "trip_r2_p1_lock_preserve",
            rootComponentId: rootId,
            title: "独立单图锁保护",
            publishMode: .longFormZine,
            frames: frames,
            components: components,
            frameLocalMetadata: meta,
            issueNumber: 15
        )
        store.isViewingEmptyLanding = false
        store.isReadOnlyDemoSession = false

        // 1. Pin B as cover -> A moves into SplitSpread body
        store.pinArtboardHero(assetToken: tokenB)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, tokenB)
        XCTAssertEqual(store.snapshot.lockedAssets[tokenB]?.role, "cover")

        // 2. Independently lock A in the long-form zine body (`isCover: false`)
        store.setFrameLocked(assetToken: tokenA, locked: true, isCover: false)
        XCTAssertEqual(store.snapshot.userLockedCoverToken, tokenB)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == tokenA })?.locked, true)
        XCTAssertEqual(store.snapshot.lockedAssets[tokenA]?.locked, true)
        XCTAssertEqual(store.snapshot.lockedAssets[tokenA]?.role, "frame")

        // 3. Unpin B -> B's cover lock clears, auto cover returns to A,
        //    AND A keeps its independent single-frame lock while HeroSpread root syncs `locked == true`!
        store.unpinArtboardHero()
        XCTAssertNil(store.snapshot.userLockedCoverToken)

        // B's cover lock is cleared
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == tokenB })?.locked, false)
        XCTAssertNil(store.snapshot.lockedAssets[tokenB])

        // A's independent single-frame lock is preserved
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == tokenA })?.locked, true)
        XCTAssertEqual(store.snapshot.lockedAssets[tokenA]?.locked, true)
        XCTAssertEqual(store.snapshot.lockedAssets[tokenA]?.role, "frame")

        // HeroSpread root is synced to A with locked == true
        XCTAssertEqual(store.snapshot.components[rootId]?.props["assetToken"]?.stringValue, tokenA)
        XCTAssertEqual(store.snapshot.components[rootId]?.props["locked"]?.boolValue, true)

        // SplitSpread body contains [B, C, D] with zero duplicates and zero drops
        let bodyTokens = (store.snapshot.components[splitId]?.props["items"]?.arrayValue ?? [])
            .compactMap { $0["assetToken"]?.stringValue }
        XCTAssertEqual(bodyTokens.count, 3)
        XCTAssertEqual(Set(bodyTokens), Set([tokenB, tokenC, tokenD]))
    }

    // MARK: - Codex R1 P1-②: Non-Original Film Preset + Exposure Adjustment Persists & Syncs Whole Group

    @MainActor
    func testCodexR1_P1_2_NonOriginalPresetWithExposureEditPersistsAndSyncsWholeGroup() throws {
        // 1. Unit-check `matchedPreset(isMonochrome:requireNeutralExposure:)`
        let kyotoPlusEv = ManualGrade(
            tempDeltaK: ManualGrade.kyotoGold.tempDeltaK,
            contrast: ManualGrade.kyotoGold.contrast,
            fade: ManualGrade.kyotoGold.fade,
            grain: ManualGrade.kyotoGold.grain,
            exposureEv: 0.65
        )
        let monoMinusEv = ManualGrade(
            tempDeltaK: ManualGrade.silverMonoBase.tempDeltaK,
            contrast: ManualGrade.silverMonoBase.contrast,
            fade: ManualGrade.silverMonoBase.fade,
            grain: ManualGrade.silverMonoBase.grain,
            exposureEv: -0.50
        )

        XCTAssertEqual(ManualGrade.kyotoGold.matchedPreset(isMonochrome: false), .kyotoGold)
        XCTAssertEqual(ManualGrade.silverMonoBase.matchedPreset(isMonochrome: true), .silverMono)
        XCTAssertNil(
            kyotoPlusEv.matchedPreset(isMonochrome: false),
            "Non-original preset with non-zero exposure must NOT match pure preset under default requireNeutralExposure"
        )
        XCTAssertNil(
            monoMinusEv.matchedPreset(isMonochrome: true),
            "Silver monochrome preset with non-zero exposure must NOT match pure preset under default requireNeutralExposure"
        )
        XCTAssertEqual(
            kyotoPlusEv.matchedPreset(isMonochrome: false, requireNeutralExposure: false),
            .kyotoGold,
            "Display helper with requireNeutralExposure=false still identifies base film family"
        )

        // 2. End-to-end Darkroom deck commit with `applyToWholeGroup: true` persists and syncs new exposure
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroCodexR1_P1_2-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storageURL = tmpDir.appendingPathComponent("snapshot.json")
        let store = SurfaceStore(storageURL: storageURL)

        let (rawFrames, meta, _) = makeFramesAndImages(prefix: "r1_p1_2_ev", count: 4)
        var frames = rawFrames
        frames[0].sceneCategory = .daylight
        frames[1].sceneCategory = .daylight
        frames[2].sceneCategory = .goldenHour
        frames[3].sceneCategory = .portrait

        let refToken = frames[0].assetToken
        let sameLightToken = frames[1].assetToken
        let crossLightToken = frames[2].assetToken
        let portraitToken = frames[3].assetToken

        store.snapshot = FolioSnapshot(
            tripId: "trip_codex_r1_p1_2",
            title: "暖阳叠加曝光",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: meta,
            issueNumber: 16
        )
        store.isViewingEmptyLanding = false
        store.isReadOnlyDemoSession = false

        // A. Select non-original preset `.kyotoGold` + dial exposure `+0.65` -> Done (applyToWholeGroup: true)
        let syncedCount = store.commitDarkroomDeckChanges(
            referenceToken: refToken,
            baselineGrade: nil,
            draftGrade: kyotoPlusEv,
            isMonochrome: false,
            applyToWholeGroup: true
        )
        XCTAssertEqual(syncedCount, 2, "Daylight + goldenHour targets should sync while portrait stays protected")

        let refGradeAfter = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade)
        let sameGradeAfter = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == sameLightToken })?.manualGrade)
        let crossGradeAfter = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == crossLightToken })?.manualGrade)
        let portraitGradeAfter = store.snapshot.frames.first(where: { $0.assetToken == portraitToken })?.manualGrade

        XCTAssertEqual(refGradeAfter.tempDeltaK, ManualGrade.kyotoGold.tempDeltaK)
        XCTAssertEqual(refGradeAfter.exposureEv ?? 0, 0.65, accuracy: 0.001, "Reference frame must keep new exposure")
        XCTAssertEqual(sameGradeAfter.exposureEv ?? 0, 0.65, accuracy: 0.001, "Same-lighting group target must sync new exposure")
        XCTAssertEqual(crossGradeAfter.exposureEv ?? 0, 0.55, accuracy: 0.001, "Cross-lighting group target must sync damped exposure")
        XCTAssertNil(portraitGradeAfter, "Portrait frame must remain auto-protected")
        XCTAssertEqual(store.snapshot.gradeStrategy?.referenceGrade.exposureEv ?? 0, 0.65, accuracy: 0.001)
        XCTAssertEqual(store.snapshot.activeOneTapPreset, .kyotoGold, "Main-canvas active film family should still identify kyotoGold")

        // Verify persistence to disk (reload fresh SurfaceStore)
        let reloaded = SurfaceStore(storageURL: storageURL)
        let reloadedRef = try XCTUnwrap(reloaded.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade)
        let reloadedSame = try XCTUnwrap(reloaded.snapshot.frames.first(where: { $0.assetToken == sameLightToken })?.manualGrade)
        XCTAssertEqual(reloadedRef.exposureEv ?? 0, 0.65, accuracy: 0.001, "Persisted snapshot must retain reference exposure")
        XCTAssertEqual(reloadedSame.exposureEv ?? 0, 0.65, accuracy: 0.001, "Persisted snapshot must retain synced target exposure")

        // B. Monochrome preset `.silverMono` + exposure `-0.50` -> Done (applyToWholeGroup: true)
        _ = store.commitDarkroomDeckChanges(
            referenceToken: refToken,
            baselineGrade: refGradeAfter,
            draftGrade: monoMinusEv,
            isMonochrome: true,
            applyToWholeGroup: true
        )
        XCTAssertTrue(store.isMonochrome(assetToken: refToken))
        XCTAssertTrue(store.isMonochrome(assetToken: sameLightToken))
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade?.exposureEv ?? 0, -0.50, accuracy: 0.001)
        XCTAssertEqual(store.snapshot.frames.first(where: { $0.assetToken == sameLightToken })?.manualGrade?.exposureEv ?? 0, -0.50, accuracy: 0.001)

        // C. Reset exposure back to 0 (`nil`) while staying on `.kyotoGold` -> must clear old exposure instead of keeping stale value!
        let preResetRef = store.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade
        _ = store.commitDarkroomDeckChanges(
            referenceToken: refToken,
            baselineGrade: preResetRef,
            draftGrade: .kyotoGold,
            isMonochrome: false,
            applyToWholeGroup: true
        )
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade?.exposureEv, "Resetting exposure to 0 on preset must clear old exposure")
        XCTAssertNil(store.snapshot.frames.first(where: { $0.assetToken == sameLightToken })?.manualGrade?.exposureEv, "Resetting exposure to 0 must sync cleared exposure to group")

        // D. Codex R2 P1: When reference already has non-zero exposure and user switches whole-group preset
        //    WITHOUT changing exposure (and with no exclusions), each frame must preserve its own existing exposure!
        store.commitDarkroomGrade(
            for: refToken,
            grade: ManualGrade(
                tempDeltaK: ManualGrade.kyotoGold.tempDeltaK,
                contrast: ManualGrade.kyotoGold.contrast,
                fade: ManualGrade.kyotoGold.fade,
                grain: ManualGrade.kyotoGold.grain,
                exposureEv: 0.45
            ),
            isMonochrome: false
        )
        store.commitDarkroomGrade(
            for: sameLightToken,
            grade: ManualGrade(
                tempDeltaK: ManualGrade.kyotoGold.tempDeltaK,
                contrast: ManualGrade.kyotoGold.contrast,
                fade: ManualGrade.kyotoGold.fade,
                grain: ManualGrade.kyotoGold.grain,
                exposureEv: -0.25
            ),
            isMonochrome: false
        )
        let baselineWithEv = store.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade
        let switchedPresetPreservingEv = DarkroomPreset.portraCool.applying(preservingExposureFrom: baselineWithEv)
        _ = store.commitDarkroomDeckChanges(
            referenceToken: refToken,
            baselineGrade: baselineWithEv,
            draftGrade: switchedPresetPreservingEv,
            isMonochrome: false,
            applyToWholeGroup: true
        )
        let refAfterPresetSwitch = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == refToken })?.manualGrade)
        let sameAfterPresetSwitch = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == sameLightToken })?.manualGrade)
        let crossAfterPresetSwitch = try XCTUnwrap(store.snapshot.frames.first(where: { $0.assetToken == crossLightToken })?.manualGrade)
        XCTAssertEqual(refAfterPresetSwitch.tempDeltaK, ManualGrade.portraCool.tempDeltaK)
        XCTAssertEqual(refAfterPresetSwitch.exposureEv ?? 0, 0.45, accuracy: 0.001, "Reference frame keeps its own exposure")
        XCTAssertEqual(sameAfterPresetSwitch.tempDeltaK, ManualGrade.portraCool.tempDeltaK)
        XCTAssertEqual(
            sameAfterPresetSwitch.exposureEv ?? 0,
            -0.25,
            accuracy: 0.001,
            "Switching preset without editing exposure must preserve other frames' existing exposure instead of overwriting with reference's"
        )
        XCTAssertNil(
            crossAfterPresetSwitch.exposureEv,
            "Other frames with neutral exposure must stay neutral when switching preset without editing exposure"
        )
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var searchStart = haystack.startIndex
        while let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex) {
            count += 1
            searchStart = range.upperBound
        }
        return count
    }
}
