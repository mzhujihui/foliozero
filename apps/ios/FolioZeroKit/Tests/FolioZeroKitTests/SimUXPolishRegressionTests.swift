import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class SimUXPolishRegressionTests: XCTestCase {
    private func makeTempDir(_ suffix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz_sim_ux_\(suffix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticJPEGData(width: Int = 800, height: Int = 1000, r: UInt8, g: UInt8, b: UInt8) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 255, count: height * bytesPerRow)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                pixels[offset] = r
                pixels[offset + 1] = g
                pixels[offset + 2] = b
                pixels[offset + 3] = 255
            }
        }
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage() else {
            throw NSError(domain: "SimUXPolishRegressionTests", code: 1)
        }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "SimUXPolishRegressionTests", code: 2)
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return mutableData as Data
    }

    // MARK: - 1. App Store Privacy Manifest Required Reason APIs (ITMS-91053 Guard)

    func testPrivacyManifestDeclaresFileTimestampAndUserDefaultsCA92_1() throws {
        // Locate apps/ios/FolioZeroApp/PrivacyInfo.xcprivacy relative to this test file
        let testFileURL = URL(fileURLWithPath: #filePath)
        let iosRoot = testFileURL
            .deletingLastPathComponent() // FolioZeroKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // FolioZeroKit
            .deletingLastPathComponent() // ios
        let manifestURL = iosRoot
            .appendingPathComponent("FolioZeroApp", isDirectory: true)
            .appendingPathComponent("PrivacyInfo.xcprivacy")

        XCTAssertTrue(FileManager.default.fileExists(atPath: manifestURL.path), "PrivacyInfo.xcprivacy must exist")
        let data = try Data(contentsOf: manifestURL)
        let plistObj = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let dict = try XCTUnwrap(plistObj as? [String: Any])

        XCTAssertEqual(dict["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((dict["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)

        let apiTypes = try XCTUnwrap(dict["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        var reasonsByCategory: [String: Set<String>] = [:]
        for entry in apiTypes {
            if let cat = entry["NSPrivacyAccessedAPIType"] as? String,
               let reasons = entry["NSPrivacyAccessedAPITypeReasons"] as? [String]
            {
                reasonsByCategory[cat] = Set(reasons)
            }
        }

        XCTAssertTrue(
            reasonsByCategory["NSPrivacyAccessedAPICategoryFileTimestamp"]?.contains("C617.1") == true,
            "PrivacyInfo.xcprivacy must declare FileTimestamp C617.1"
        )
        XCTAssertTrue(
            reasonsByCategory["NSPrivacyAccessedAPICategoryUserDefaults"]?.contains("CA92.1") == true,
            "PrivacyInfo.xcprivacy must declare UserDefaults CA92.1 for default colophon author persistence (ITMS-91053)"
        )
    }

    // MARK: - 2. hideAutoTitle Must Suppress narrativeAnchor on Both Poster and Multi-Page Deck

    @MainActor
    func testHideAutoTitleSuppressesNarrativeAnchorAcrossPosterAndDeck() throws {
        let dir = try makeTempDir("hide_title")
        defer { try? FileManager.default.removeItem(at: dir) }

        let frames = Array(BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }.prefix(5))
        let snap = FolioSnapshot(
            tripId: "hide_title_anchor_trip",
            title: "京都初秋",
            narrativeAnchor: "旧锚点标题",
            publishMode: .artboardPoster,
            frames: frames,
            frameLocalMetadata: BuiltInFixtures.kyotoLocalMetadata(),
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .magazinePage,
                customTitle: nil,
                hideAutoTitle: true,
                stylePack: .warmCotton
            )
        )

        // Poster must NOT render narrativeAnchor when hideAutoTitle == true
        let posterOut = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap))
        let posterTexts = posterOut.document.nodes.compactMap { node -> String? in
            if case .text(let t) = node { return t.text }
            return nil
        }
        XCTAssertFalse(posterTexts.contains("旧锚点标题"), "Poster must suppress narrativeAnchor when hideAutoTitle is true")

        // Multi-page deck cover & colophon must also suppress narrativeAnchor when hideAutoTitle == true
        var deckSnap = snap
        deckSnap.publishMode = .xiaohongshuCarousel
        let deckRes = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: deckSnap))
        for page in deckRes.pageOutputs {
            let pageTexts = page.document.nodes.compactMap { node -> String? in
                if case .text(let t) = node { return t.text }
                return nil
            }
            XCTAssertFalse(pageTexts.contains("旧锚点标题"), "Deck page \(page.document.id) must suppress narrativeAnchor when hideAutoTitle is true")
        }

        // Inline resolver must also reflect hidden title cleanly
        XCTAssertEqual(
            FolioStageTextDraftResolver.resolveInitialDraft(
                for: .posterTitle,
                draft: snap.resolvedArtboardDraft(),
                narrativeAnchor: snap.narrativeAnchor
            ),
            ""
        )

        // Setting a fresh narrative anchor via SurfaceStore resets hideAutoTitle so explicit edits take effect
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("state.json"),
            assetStore: .shared,
            autoLoadBuiltInIfEmpty: false
        )
        store.snapshot = snap
        let errs = store.setNarrativeAnchor("秋日散步")
        XCTAssertTrue(errs.isEmpty)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().hideAutoTitle, false)
    }

    // MARK: - 3. Tapping Stage / Colophon Text Resolves Authoritative Draft Without Rendered Prefixes

    func testStageTextTapResolverReadsAuthoritativeDraftWithoutConcatenatedDateOrPrefix() {
        let draft = RealPhotoArtboardDraft(
            layoutKind: .magazinePage,
            notesByAssetToken: ["asset://sample/1": "巷口微光"],
            customTitle: "京都六帧",
            hideAutoTitle: false,
            customFootNote: "鸭川畔",
            stylePack: .warmCotton,
            colophonDedication: "把十月傍晚吹过的风，折进这本小刊里。",
            colophonAuthor: "清风"
        )

        XCTAssertEqual(FolioStageTextDraftResolver.resolveInitialDraft(for: .footNote, draft: draft), "鸭川畔")
        XCTAssertEqual(FolioStageTextDraftResolver.resolveInitialDraft(for: .colophonAuthor, draft: draft), "清风")
        XCTAssertEqual(
            FolioStageTextDraftResolver.resolveInitialDraft(for: .colophonDedication, draft: draft),
            "把十月傍晚吹过的风，折进这本小刊里。"
        )
        XCTAssertEqual(FolioStageTextDraftResolver.resolveInitialDraft(for: .photoNote(assetToken: "asset://sample/1"), draft: draft), "巷口微光")

        // When customFootNote / colophonAuthor are nil, resolver MUST return empty string (never rendered date or "摄影 · ")
        let emptyDraft = RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        XCTAssertEqual(FolioStageTextDraftResolver.resolveInitialDraft(for: .footNote, draft: emptyDraft), "")
        XCTAssertEqual(FolioStageTextDraftResolver.resolveInitialDraft(for: .colophonAuthor, draft: emptyDraft), "")
        XCTAssertEqual(FolioStageTextDraftResolver.resolveInitialDraft(for: .colophonDedication, draft: emptyDraft), "")
    }

    // MARK: - 4. All Photo-Count Tiers (0 / 1 / 3 / 4 / 9 / 18) & Duplicate + Delete Safe Asset Isolation

    @MainActor
    func testPhotoCountTiersAndShelfDuplicateDeleteKeepsOriginalAssetsIntact() async throws {
        let dir = try makeTempDir("tiers_dup")
        defer { try? FileManager.default.removeItem(at: dir) }

        let allKyoto = BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }
        let kyotoMeta = BuiltInFixtures.kyotoLocalMetadata()

        // 0 photos: safe empty state (nil artboard & nil deck, 0 moments cells)
        let zeroSnap = FolioSnapshot(tripId: "tier_0", title: "空刊", publishMode: .artboardPoster, frames: [])
        XCTAssertNil(RealPhotoArtboardEngine.buildArtboard(from: zeroSnap))
        XCTAssertNil(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: zeroSnap))
        XCTAssertTrue(zeroSnap.plannedMomentsCells().isEmpty)

        // 1 photo: poster + solo natural-aspect moments cell (no multi-page deck)
        let oneSnap = FolioSnapshot(
            tripId: "tier_1",
            title: "单帧",
            publishMode: .artboardPoster,
            frames: Array(allKyoto.prefix(1)),
            frameLocalMetadata: kyotoMeta,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        )
        XCTAssertNotNil(RealPhotoArtboardEngine.buildArtboard(from: oneSnap))
        XCTAssertEqual(oneSnap.plannedMomentsCells().count, 1)
        XCTAssertFalse(RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: oneSnap))

        // 3 & 4 photos: multi-page deck unlocks with keepsake colophon
        for tierCount in [3, 4] {
            let subFrames = Array(allKyoto.prefix(tierCount))
            let deckSnap = FolioSnapshot(
                tripId: "tier_\(tierCount)",
                title: "\(tierCount)帧小刊",
                publishMode: .xiaohongshuCarousel,
                frames: subFrames,
                frameLocalMetadata: kyotoMeta,
                artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
            )
            XCTAssertTrue(RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: deckSnap))
            let deckRes = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: deckSnap))
            XCTAssertGreaterThanOrEqual(deckRes.pageOutputs.count, 4)
            XCTAssertTrue(deckRes.pageOutputs.last?.document.id.contains("colophon") == true)
        }

        // 9 photos: 3x3 Moments Grid
        let nineSnap = FolioSnapshot(
            tripId: "tier_9",
            title: "九宫格",
            publishMode: .momentsGrid,
            frames: Array(allKyoto.prefix(9)),
            frameLocalMetadata: kyotoMeta
        )
        XCTAssertEqual(nineSnap.plannedMomentsCells().count, 9)

        // 18 photos: full long multi-page deck <= 9 pages, 0 dropped photos
        let isolatedAssets = LocalAssetStore(baseDirectory: dir.appendingPathComponent("assets", isDirectory: true))
        var eighteenFrames: [SemanticFrame] = []
        for idx in 0..<18 {
            let jpeg = try makeSyntheticJPEGData(
                width: idx % 3 == 0 ? 1200 : 800,
                height: idx % 3 == 0 ? 800 : 1000,
                r: UInt8((40 + idx * 11) % 250),
                g: UInt8((80 + idx * 7) % 250),
                b: UInt8((120 + idx * 9) % 250)
            )
            let token = try XCTUnwrap(isolatedAssets.registerImportedImageData(jpeg, fileExtension: "jpg"))
            var frame = allKyoto[idx % allKyoto.count]
            frame.assetToken = token
            frame.aspectRatio = idx % 3 == 0 ? 1.5 : 0.8
            frame.orientation = idx % 3 == 0 ? .landscape : .portrait
            frame.isCulled = false
            frame.cullReason = nil
            frame.locked = false
            eighteenFrames.append(frame)
        }
        let eighteenSnap = FolioSnapshot(
            tripId: "tier_18",
            title: "十八帧长画刊",
            publishMode: .xiaohongshuCarousel,
            frames: eighteenFrames,
            artboardDraft: RealPhotoArtboardDraft(layoutKind: .magazinePage, stylePack: .warmCotton)
        )
        let eighteenDeck = try XCTUnwrap(RealPhotoArtboardEngine.buildOfflineNativeDeck(from: eighteenSnap, assetStore: isolatedAssets))
        XCTAssertLessThanOrEqual(eighteenDeck.pageOutputs.count, 9)
        XCTAssertTrue(eighteenDeck.pageOutputs.last?.document.id.contains("colophon") == true)

        // Duplicate project on shelf, then delete duplicate -> original project and ALL 18 working assets stay 100% intact!
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("state.json"),
            assetStore: isolatedAssets,
            autoLoadBuiltInIfEmpty: false
        )
        store.snapshot = eighteenSnap
        store.persistToDisk()
        let originalId = store.snapshot.tripId
        let duplicateId = try XCTUnwrap(store.duplicateProject(projectId: originalId))
        XCTAssertNotEqual(duplicateId, originalId)
        XCTAssertEqual(store.projectSummaries.count, 2)

        let deleted = store.deleteProject(projectId: duplicateId)
        XCTAssertTrue(deleted)
        // Allow async orphan-GC fence to settle
        try await Task.sleep(nanoseconds: 250_000_000)

        XCTAssertEqual(store.projectSummaries.count, 1)
        XCTAssertEqual(store.projectSummaries.first?.projectId, originalId)
        for frame in eighteenFrames {
            XCTAssertTrue(
                isolatedAssets.hasAsset(for: frame.assetToken),
                "Deleting a duplicated shelf edition MUST NEVER delete shared assets of the surviving original (\(frame.assetToken))"
            )
        }
    }

    // MARK: - 5. P1-1 IME Composition State Machine (No Latin Pinyin Commit, No Double Callback, No Cancel Write-Back)

    func testIMECommitMachinePreventsPinyinPrematureCommitDoubleCallbackAndEndEditingWriteBack() {
        var machine = FolioIMECommitMachine(initialCommitNonce: 0)

        // 1) Toolbar Done while Chinese Pinyin composition (`markedTextRange != nil`) is active:
        //    MUST unmark in-place and keep editing (never commit raw Latin Pinyin or close).
        let firstAction = machine.handleCommitNonce(1, hasMarkedText: true, textAfterUnmark: "jing du")
        XCTAssertEqual(firstAction, .unmarkAndKeepEditing(settledText: "jing du"))
        XCTAssertFalse(machine.isClosedOrCancelled)

        // 2) Before async SwiftUI binding catches up, stale external binding "" must NOT wipe unmarked field text.
        XCTAssertFalse(machine.shouldApplyExternalText("", currentFieldText: "jing du", hasMarkedText: false))
        // Once SwiftUI binding syncs to "jing du", pending protection clears cleanly.
        XCTAssertFalse(machine.shouldApplyExternalText("jing du", currentFieldText: "jing du", hasMarkedText: false))
        XCTAssertNil(machine.pendingConfirmedText)

        // 3) Keyboard Return/Done during another active IME composition also unmarks and keeps focus.
        let returnDuringIME = machine.handleKeyboardReturn(hasMarkedText: true, textAfterUnmark: "京都qiu ri")
        XCTAssertEqual(returnDuringIME, .unmarkAndKeepEditing(settledText: "京都qiu ri"))
        XCTAssertFalse(machine.isClosedOrCancelled)

        // 4) After user finishes selecting Chinese characters (`hasMarkedText == false`), Done commits ONCE.
        let commitAction = machine.handleCommitNonce(2, hasMarkedText: false, textAfterUnmark: "京都秋日")
        XCTAssertEqual(commitAction, .commitOnce(finalText: "京都秋日"))
        XCTAssertTrue(machine.isClosedOrCancelled)

        // 5) Rapid duplicate toolbar taps or keyboard Return after commit are strictly suppressed (zero double callbacks).
        XCTAssertEqual(machine.handleCommitNonce(3, hasMarkedText: false, textAfterUnmark: "京都秋日"), .ignore)
        XCTAssertEqual(machine.handleKeyboardReturn(hasMarkedText: false, textAfterUnmark: "京都秋日"), .ignore)

        // 6) Cancel / teardown protection: textFieldDidEndEditing must NEVER overwrite draft with discarded UITextField.text.
        var cancelledMachine = FolioIMECommitMachine(initialCommitNonce: 10)
        XCTAssertFalse(cancelledMachine.shouldWriteBackOnEndEditing)
        cancelledMachine.markCancelledOrDismantled()
        XCTAssertTrue(cancelledMachine.isClosedOrCancelled)
        XCTAssertEqual(cancelledMachine.handleCommitNonce(11, hasMarkedText: false, textAfterUnmark: "废弃文本"), .ignore)
        XCTAssertFalse(cancelledMachine.shouldApplyExternalText("原点文本", currentFieldText: "废弃文本", hasMarkedText: false))
    }

    // MARK: - 6. P1-2 Reveal Video Must Honor hideAutoTitle Across All Four Export Endpoints

    func testHideAutoTitleSuppressesRevealVideoStoryboardTitleForFourEndpointConsistency() {
        let frames = Array(BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }.prefix(5))
        let hiddenTitleSnap = FolioSnapshot(
            tripId: "video_hide_title_trip",
            title: "京都初秋",
            narrativeAnchor: "旧锚点标题",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            frameLocalMetadata: BuiltInFixtures.kyotoLocalMetadata(),
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .magazinePage,
                customTitle: nil,
                hideAutoTitle: true,
                stylePack: .warmCotton
            )
        )
        XCTAssertNil(
            FolioRevealVideoExporter.resolveStoryboardTitle(from: hiddenTitleSnap),
            "5.8s reveal video MUST suppress narrativeAnchor and snapshot.title when draft.hideAutoTitle is true"
        )

        var shownAnchorSnap = hiddenTitleSnap
        shownAnchorSnap.artboardDraft?.hideAutoTitle = false
        XCTAssertEqual(FolioRevealVideoExporter.resolveStoryboardTitle(from: shownAnchorSnap), "旧锚点标题")

        var customTitleSnap = hiddenTitleSnap
        customTitleSnap.artboardDraft?.customTitle = "京都六帧"
        XCTAssertEqual(FolioRevealVideoExporter.resolveStoryboardTitle(from: customTitleSnap), "京都六帧")
    }

    // MARK: - 7. P1-3 Clearing Default narrativeAnchor Title From Dial Sets hideAutoTitle Without Stale Origin Bug

    @MainActor
    func testDialPosterTitleOriginMatchesResolvedNarrativeAnchorSoClearingRemovesTitle() throws {
        let dir = try makeTempDir("p1_3_clear_anchor")
        defer { try? FileManager.default.removeItem(at: dir) }

        let frames = Array(BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }.prefix(5))
        let snap = FolioSnapshot(
            tripId: "clear_anchor_from_dial_trip",
            title: "京都初秋",
            narrativeAnchor: "京都初秋",
            publishMode: .artboardPoster,
            frames: frames,
            frameLocalMetadata: BuiltInFixtures.kyotoLocalMetadata(),
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .magazinePage,
                customTitle: nil,
                hideAutoTitle: false,
                stylePack: .warmCotton
            )
        )

        // Origin value resolved on opening posterTitle inline editor MUST match narrativeAnchor (not empty customTitle)
        let origin = FolioStageTextDraftResolver.resolveInitialDraft(
            for: .posterTitle,
            draft: snap.resolvedArtboardDraft(),
            narrativeAnchor: snap.narrativeAnchor
        )
        XCTAssertEqual(origin, "京都初秋")

        // Deleting all text (trimmed == "") now genuinely differs from origin ("京都初秋"), so commit clears the title!
        let clearedTrimmed = ""
        XCTAssertNotEqual(clearedTrimmed, origin)

        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("state.json"),
            assetStore: .shared,
            autoLoadBuiltInIfEmpty: false
        )
        store.snapshot = snap
        store.setArtboardCustomTitle(nil)

        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().hideAutoTitle, true)
        XCTAssertNil(store.snapshot.resolvedArtboardDraft().customTitle)
        XCTAssertNil(FolioRevealVideoExporter.resolveStoryboardTitle(from: store.snapshot))
        XCTAssertEqual(
            FolioStageTextDraftResolver.resolveInitialDraft(
                for: .posterTitle,
                draft: store.snapshot.resolvedArtboardDraft(),
                narrativeAnchor: store.snapshot.narrativeAnchor
            ),
            ""
        )
    }
}
