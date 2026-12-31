import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import FolioZeroKit

final class FolioEditorialMockupRendererTests: XCTestCase {

    // MARK: - Helpers

    private func makeSnapshotWithBuiltInPhotos(
        stylePack: FolioStylePack,
        publishMode: PublishMode,
        photoCount: Int,
        title: String,
        useWideSpreadPhoto: Bool = false
    ) -> FolioSnapshot {
        let allFrames = BuiltInFixtures.kyotoFrames()
        let selectedFrames = Array(allFrames.prefix(max(1, min(photoCount, allFrames.count)))).enumerated().map { idx, raw -> SemanticFrame in
            var f = raw
            f.isCulled = false
            f.locked = (idx == 0)
            if useWideSpreadPhoto && idx == 2 {
                f.aspectRatio = 1.60
            }
            return f
        }
        let allowed = Set(selectedFrames.map(\.assetToken))
        let meta = BuiltInFixtures.kyotoLocalMetadata().filter { allowed.contains($0.key) }

        var draft = RealPhotoArtboardDraft(
            layoutKind: stylePack.primaryLayout,
            selectedTokens: selectedFrames.map(\.assetToken),
            customTitle: title,
            toneVariantIndex: stylePack.defaultToneVariant,
            stylePack: stylePack,
            enableQuartzDateImprint: stylePack == .silverScope
        )
        draft.filmLUTOverride = nil

        return FolioSnapshot(
            tripId: "mockup_test_\(stylePack.rawValue)_\(photoCount)",
            threadId: "thread_mockup_test",
            surfaceId: "surf_mockup_test",
            title: title,
            narrativeAnchor: title,
            narrativeStyle: .editorialClassic,
            publishMode: publishMode,
            frames: selectedFrames,
            palette: BuiltInFixtures.showcasePalette(for: stylePack.isDarkBackdrop ? .concreteAndSun : .kyotoFullWalk),
            userLockedCoverToken: selectedFrames.first?.assetToken,
            frameLocalMetadata: meta,
            projectRevision: 1,
            artboardDraft: draft
        )
    }

    private func verifyValid2048x2560PNG(at url: URL) throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Mockup PNG missing at \(url.path)")
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else {
            XCTFail("Failed to decode mockup PNG at \(url.path)")
            return
        }
        XCTAssertEqual(cg.width, 2048)
        XCTAssertEqual(cg.height, 2560)
    }

    // MARK: - 4 Required Real Tabletop Mockup Renders (Light Spread, Dark Spread, Single Plate, 3-Panel Triptych)

    func testExportsFourEditorialMockupVariantsAt2048x2560() throws {
        let outDir: URL
        let keepArtifacts: Bool
        if let envDir = ProcessInfo.processInfo.environment["FOLIOZERO_MOCKUP_OUT_DIR"], !envDir.isEmpty {
            outDir = URL(fileURLWithPath: envDir, isDirectory: true)
            keepArtifacts = true
        } else {
            outDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroMockupTests-\(UUID().uuidString)", isDirectory: true)
            keepArtifacts = false
        }
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer {
            if !keepArtifacts {
                try? FileManager.default.removeItem(at: outDir)
            }
        }

        // 1. Light warm linen tabletop + open double-page magazine spread (素棉日刊)
        let lightSpreadSnap = makeSnapshotWithBuiltInPhotos(
            stylePack: .warmCotton,
            publishMode: .xiaohongshuCarousel,
            photoCount: 6,
            title: "午后杉木",
            useWideSpreadPhoto: true
        )
        let lightSpreadURL = outDir.appendingPathComponent("01-warm-linen-open-spread.png")
        let lightSpreadRes = try FolioEditorialMockupRenderer.exportDesktopMockup(
            from: lightSpreadSnap,
            configuration: .init(deskSurfaceOverride: nil, presentationOverride: .openMagazineSpread),
            outputURL: lightSpreadURL
        )
        XCTAssertEqual(lightSpreadRes.deskSurface, .warmLinen)
        XCTAssertEqual(lightSpreadRes.presentation, .openMagazineSpread)
        XCTAssertEqual(lightSpreadRes.width, 2048)
        XCTAssertEqual(lightSpreadRes.height, 2560)
        XCTAssertGreaterThan(lightSpreadRes.fileSizeBytes, 50_000)
        try verifyValid2048x2560PNG(at: lightSpreadURL)

        // 2. Darkroom charcoal matboard + open double-page magazine spread (暗房黑刊)
        let darkSpreadSnap = makeSnapshotWithBuiltInPhotos(
            stylePack: .darkroomNoir,
            publishMode: .xiaohongshuCarousel,
            photoCount: 6,
            title: "清水与斜阳",
            useWideSpreadPhoto: true
        )
        let darkSpreadURL = outDir.appendingPathComponent("02-darkroom-charcoal-open-spread.png")
        let darkSpreadRes = try FolioEditorialMockupRenderer.exportDesktopMockup(
            from: darkSpreadSnap,
            configuration: .init(deskSurfaceOverride: nil, presentationOverride: .openMagazineSpread),
            outputURL: darkSpreadURL
        )
        XCTAssertEqual(darkSpreadRes.deskSurface, .darkroomCharcoal)
        XCTAssertEqual(darkSpreadRes.presentation, .openMagazineSpread)
        XCTAssertEqual(darkSpreadRes.width, 2048)
        XCTAssertEqual(darkSpreadRes.height, 2560)
        try verifyValid2048x2560PNG(at: darkSpreadURL)

        // 3. Single-plate archival mounted poster on warm linen (日光画报)
        let singlePlateSnap = makeSnapshotWithBuiltInPhotos(
            stylePack: .daylightPress,
            publishMode: .artboardPoster,
            photoCount: 2,
            title: "白川日光"
        )
        let singlePlateURL = outDir.appendingPathComponent("03-single-mounted-plate.png")
        let singlePlateRes = try FolioEditorialMockupRenderer.exportDesktopMockup(
            from: singlePlateSnap,
            configuration: .automatic,
            outputURL: singlePlateURL
        )
        XCTAssertEqual(singlePlateRes.deskSurface, .warmLinen)
        XCTAssertEqual(singlePlateRes.presentation, .mountedEditorialPlate)
        try verifyValid2048x2560PNG(at: singlePlateURL)

        // 4. Three-panel accordion fold zine mockup (3 张折页样机 — verified via .automatic stripping colophon!)
        let triptychSnap = makeSnapshotWithBuiltInPhotos(
            stylePack: .warmCotton,
            publishMode: .xiaohongshuCarousel,
            photoCount: 3,
            title: "三联折页手记"
        )
        let triptychURL = outDir.appendingPathComponent("04-triptych-accordion-fold.png")
        let triptychRes = try FolioEditorialMockupRenderer.exportDesktopMockup(
            from: triptychSnap,
            configuration: .automatic,
            outputURL: triptychURL
        )
        XCTAssertEqual(triptychRes.deskSurface, .warmLinen)
        XCTAssertEqual(triptychRes.presentation, .triptychAccordionSpread)
        try verifyValid2048x2560PNG(at: triptychURL)
    }

    func testThreePhotoDeckWithColophonAutoSelectsTriptychAndExcludesPrivateColophon() throws {
        var snap = makeSnapshotWithBuiltInPhotos(
            stylePack: .warmCotton,
            publishMode: .xiaohongshuCarousel,
            photoCount: 3,
            title: "三帧自动三联"
        )
        var draft = snap.resolvedArtboardDraft()
        draft.colophonDedication = "私人藏书票献词绝不可印上公开样机图"
        draft.colophonAuthor = "私密署名"
        snap.artboardDraft = draft

        let resolved = RealPhotoArtboardEngine.resolvePublishScopedOutputs(from: snap)
        // 3 photo pages + 1 trailing keepsake colophon = 4 total deck pages
        XCTAssertEqual(resolved.outputs.count, 4)
        XCTAssertTrue(
            resolved.outputs.contains(where: { $0.document.direction.axes.layout == "colophon" || $0.document.id.contains("_colophon_") }),
            "Fixture must include a trailing colophon page to exercise filtering"
        )

        let selection = FolioEditorialMockupRenderer.selectOutputsAndPresentation(
            from: resolved.outputs,
            publishMode: .xiaohongshuCarousel,
            presentationOverride: nil
        )
        XCTAssertEqual(selection.presentation, .triptychAccordionSpread)
        XCTAssertEqual(selection.outputs.count, 3)
        XCTAssertFalse(
            selection.outputs.contains(where: { $0.document.direction.axes.layout == "colophon" || $0.document.id.contains("_colophon_") }),
            "Private colophon page must never be included in social tabletop mockup"
        )

        let res = try FolioEditorialMockupRenderer.exportDesktopMockup(from: snap, configuration: .automatic)
        defer { try? FileManager.default.removeItem(at: res.fileURL.deletingLastPathComponent()) }
        XCTAssertEqual(res.presentation, .triptychAccordionSpread)
        try verifyValid2048x2560PNG(at: res.fileURL)
    }

    // MARK: - Temp Directory LRU Management & Export Router / Binding Isolation

    func testDefaultExportWritesIntoManagedFolioZeroExportsDirectory() throws {
        let snap = makeSnapshotWithBuiltInPhotos(
            stylePack: .warmCotton,
            publishMode: .artboardPoster,
            photoCount: 2,
            title: "LRU 测试"
        )
        let res = try FolioEditorialMockupRenderer.exportDesktopMockup(from: snap)
        defer { try? FileManager.default.removeItem(at: res.fileURL.deletingLastPathComponent()) }

        XCTAssertTrue(res.fileURL.path.contains("/FolioZeroExports/DesktopMockup-"))
        XCTAssertEqual(res.fileURL.pathExtension.lowercased(), "png")
        try verifyValid2048x2560PNG(at: res.fileURL)
    }

    @MainActor
    func testDesktopMockupPreviewRoutingAndBindingIsolation() throws {
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(for: .desktopMockup, publishMode: .xiaohongshuCarousel),
            .previewStage(.desktopMockup)
        )
        XCTAssertEqual(
            FolioExportPreviewRouter.resolveRoute(for: .desktopMockup, publishMode: .artboardPoster),
            .previewStage(.desktopMockup)
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-mockup-binding-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let tempArchive = tempDir.appendingPathComponent("folio-snapshot.json")

        let snap = makeSnapshotWithBuiltInPhotos(
            stylePack: .darkroomNoir,
            publishMode: .xiaohongshuCarousel,
            photoCount: 6,
            title: "隔离测试"
        )
        let store = SurfaceStore(
            storageURL: tempArchive,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        store.snapshot = snap
        store.isReadOnlyDemoSession = false
        let splitBinding = store.currentExportBindingKey
        let spreadBinding = store.spreadImagesExportBindingKey()
        let mockupBinding = store.desktopMockupExportBindingKey()

        XCTAssertEqual(mockupBinding.artifactKind, ExportArtifactKind.desktopMockupImage)
        XCTAssertNotEqual(mockupBinding, splitBinding)
        XCTAssertNotEqual(mockupBinding, spreadBinding)

        let reqID = UUID()
        let fakeURL = FileManager.default.temporaryDirectory.appendingPathComponent("fz-mockup-dummy.png")
        XCTAssertEqual(store.desktopMockupSaveDecision(for: mockupBinding, saveRequestID: reqID), .writeToPhotos)
        store.recordDesktopMockupCommitStarted(binding: mockupBinding, fileURL: fakeURL, requestID: reqID)
        XCTAssertEqual(
            store.desktopMockupSaveDecision(for: mockupBinding, saveRequestID: reqID),
            .alreadySubmittedPendingConfirmation
        )
        store.recordDesktopMockupCommitSettled(binding: mockupBinding, fileURL: fakeURL, requestID: reqID, succeeded: true)
        XCTAssertEqual(
            store.desktopMockupSaveDecision(for: mockupBinding, saveRequestID: reqID),
            .alreadySavedWithFiles
        )
        // Must NEVER pollute split-page save state
        XCTAssertFalse(store.hasAlreadySavedCurrentExport())
    }
}
