import XCTest
@testable import FolioZeroKit

final class FolioSampleStyleRecipeTests: XCTestCase {

    private func makeUserFrame(token: String, aspectRatio: Double = 0.75) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: 0.90,
            sharpnessScore: 0.91,
            sceneCategory: .daylight,
            semanticTags: ["street", "architecture"],
            dominantPalette: ["#C8B8A2", "#3A332C"],
            saliencyBox: SaliencyBox(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            clusterId: "user_\(token)",
            isCulled: false,
            relativeStopLabel: "Stop",
            capturedTimeBucket: "afternoon",
            locked: false,
            manualGrade: nil,
            toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.52, shadowRatio: 0.24, keyMood: .balanced),
            containsPortrait: false,
            localCaption: nil
        )
    }

    func testSampleCloneHookVisibilityStrictlyRestrictedToOfficialSampleWorkspace() {
        // Official sample in clean resting workspace -> visible
        XCTAssertTrue(
            FolioSampleCloneHookPolicy.shouldShowWorkspaceClonePill(
                isReadOnlyDemoSession: true,
                isBuiltInDemo: true,
                isShowingContactSheet: false,
                isImportInProgress: false,
                hasExpandedDialTab: false,
                isFramingPhoto: false,
                hasSelectedPhoto: false,
                hasInlineTextEditor: false
            )
        )

        // Real user project workspace -> NEVER visible
        XCTAssertFalse(
            FolioSampleCloneHookPolicy.shouldShowWorkspaceClonePill(
                isReadOnlyDemoSession: false,
                isBuiltInDemo: false,
                isShowingContactSheet: false,
                isImportInProgress: false,
                hasExpandedDialTab: false,
                isFramingPhoto: false,
                hasSelectedPhoto: false,
                hasInlineTextEditor: false
            )
        )

        // Official sample while expanded dial / framing / contact sheet / inline text -> hidden to keep stage clean
        XCTAssertFalse(
            FolioSampleCloneHookPolicy.shouldShowWorkspaceClonePill(
                isReadOnlyDemoSession: true,
                isBuiltInDemo: true,
                isShowingContactSheet: true,
                isImportInProgress: false,
                hasExpandedDialTab: false,
                isFramingPhoto: false,
                hasSelectedPhoto: false,
                hasInlineTextEditor: false
            )
        )
        XCTAssertFalse(
            FolioSampleCloneHookPolicy.shouldShowWorkspaceClonePill(
                isReadOnlyDemoSession: true,
                isBuiltInDemo: true,
                isShowingContactSheet: false,
                isImportInProgress: false,
                hasExpandedDialTab: true,
                isFramingPhoto: false,
                hasSelectedPhoto: false,
                hasInlineTextEditor: false
            )
        )
    }

    @MainActor
    func testSampleCloneInheritsDarkroomNoirFZ02At72PercentWithZeroSampleTextOrPhotosLeak() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-sample-recipe-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let tempArchive = tempDir.appendingPathComponent("folio-snapshot.json")

        let store = SurfaceStore(
            storageURL: tempArchive,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // 1. Open Kyoto official sample and customize to Darkroom Noir + FZ-02 + 72%
        store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
        XCTAssertTrue(store.isReadOnlyDemoSession)
        store.setStylePack(.darkroomNoir)
        store.setFilmLUTOverride(.kodakPortra400)
        store.setFilmIntensityScale(0.72)

        // Inject sample private text/notes on the demo snapshot to prove they NEVER leak
        store.setArtboardCustomTitle("样册专属标题禁止带入")
        if let firstSampleToken = store.snapshot.eligibleFrames.first?.assetToken {
            store.setArtboardNote("样册旁注禁止带入", forAssetToken: firstSampleToken)
        }
        store.setArtboardCustomFootNote("样册落款禁止带入")
        let sampleTokens = Set(store.snapshot.frames.map(\.assetToken))

        // 2. Capture recipe when tapping "用我的照片拍同款"
        let recipe = FolioSampleStyleRecipe.capture(from: store.snapshot)
        XCTAssertEqual(recipe.stylePack, .darkroomNoir)
        XCTAssertEqual(recipe.filmLUTOverride, .kodakPortra400)
        XCTAssertEqual(recipe.filmIntensityScale ?? -1, 0.72, accuracy: 0.0001)
        XCTAssertEqual(recipe.compactBadgeText, "暗房黑刊 · FZ-02 72%")
        XCTAssertEqual(FolioSampleStyleRecipe.maxRecommendedPickerCount, 18)

        // 3. Create a brand-new user project with user's own photos and apply captured recipe
        let userFrameA = makeUserFrame(token: "asset://user_test_proj/photo_001", aspectRatio: 0.75)
        let userFrameB = makeUserFrame(token: "asset://user_test_proj/photo_002", aspectRatio: 1.33)
        let userSnapshot = FolioSnapshot(
            tripId: "user_real_project_01",
            threadId: "thread_user_01",
            surfaceId: "surf_user_01",
            title: "我的周末扫街",
            narrativeAnchor: nil,
            narrativeStyle: .editorialClassic,
            publishMode: .artboardPoster,
            frames: [userFrameA, userFrameB],
            palette: ["#C8B8A2", "#3A332C"],
            userLockedCoverToken: nil,
            frameLocalMetadata: [:],
            projectRevision: 1,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: FolioStylePack.warmCotton.primaryLayout,
                selectedTokens: [userFrameA.assetToken, userFrameB.assetToken],
                stylePack: .warmCotton
            )
        )
        store.isReadOnlyDemoSession = false
        store.snapshot = userSnapshot
        store.applySampleStyleRecipe(recipe)

        // 4. Verify exact recipe inheritance & zero sample leakage
        let appliedDraft = store.snapshot.resolvedArtboardDraft()
        XCTAssertEqual(appliedDraft.stylePack, .darkroomNoir)
        XCTAssertEqual(appliedDraft.layoutKind, FolioStylePack.darkroomNoir.primaryLayout)
        XCTAssertEqual(appliedDraft.filmLUTOverride, .kodakPortra400)
        XCTAssertEqual(appliedDraft.filmIntensityScale ?? -1, 0.72, accuracy: 0.0001)

        // Zero sample text carry-over
        XCTAssertNil(appliedDraft.customTitle)
        XCTAssertNil(appliedDraft.customFootNote)
        XCTAssertTrue(appliedDraft.notesByAssetToken.isEmpty)
        XCTAssertNil(appliedDraft.customPostCaption)

        // Zero sample photo carry-over
        let userTokens = Set(store.snapshot.frames.map(\.assetToken))
        XCTAssertEqual(userTokens, Set([userFrameA.assetToken, userFrameB.assetToken]))
        XCTAssertTrue(userTokens.isDisjoint(with: sampleTokens))
        XCTAssertFalse(store.snapshot.isBuiltInDemo)
    }

    func testPendingSampleRecipeLifecyclePreventsLeakOnCancelAppendFailureAndNonCloneEntry() {
        let darkRecipe = FolioSampleStyleRecipe(
            stylePack: .darkroomNoir,
            filmLUTOverride: .kodakPortra400,
            filmIntensityScale: 0.72
        )

        var session = FolioPendingSampleRecipeSession()

        // 1. Arm from sample clone, then user cancels PhotosPicker -> cleared
        session.armForPicker(createNewProject: true, preferredRecipe: darkRecipe)
        XCTAssertEqual(session.pendingRecipe, darkRecipe)
        session.clear()
        XCTAssertNil(session.pendingRecipe)

        // 2. Arm from sample clone, then user opens a normal non-clone new project picker (e.g. "..." menu / sheet) -> cleared
        session.armForPicker(createNewProject: true, preferredRecipe: darkRecipe)
        session.armForPicker(createNewProject: true, preferredRecipe: nil)
        XCTAssertNil(session.pendingRecipe)
        XCTAssertNil(session.consumeForImportStart(createNewProject: true))

        // 3. Arm from sample clone, then user opens "append photos to current project" -> cleared & never applied
        session.armForPicker(createNewProject: true, preferredRecipe: darkRecipe)
        session.armForPicker(createNewProject: false, preferredRecipe: darkRecipe)
        XCTAssertNil(session.pendingRecipe)
        XCTAssertNil(session.consumeForImportStart(createNewProject: false))

        // 4. Import consumes recipe atomically, but if import fails/rolls back (tripId unchanged) -> MUST NOT apply
        session.armForPicker(createNewProject: true, preferredRecipe: darkRecipe)
        let consumed = session.consumeForImportStart(createNewProject: true)
        XCTAssertEqual(consumed, darkRecipe)
        XCTAssertNil(session.pendingRecipe, "Consuming must clear pending recipe immediately")

        XCTAssertFalse(
            FolioPendingSampleRecipeSession.shouldApplyConsumedRecipe(
                createNewProject: true,
                priorTripId: "existing_user_trip",
                currentTripId: "existing_user_trip",
                isViewingGalleryWall: false,
                isReadOnlyDemoSession: false,
                isBuiltInDemo: false
            ),
            "Failed import that rolled back to priorTripId must never overwrite existing project recipe"
        )
        XCTAssertFalse(
            FolioPendingSampleRecipeSession.shouldApplyConsumedRecipe(
                createNewProject: false,
                priorTripId: "trip_a",
                currentTripId: "trip_b",
                isViewingGalleryWall: false,
                isReadOnlyDemoSession: false,
                isBuiltInDemo: false
            ),
            "Append import must never apply sample recipe"
        )
        XCTAssertTrue(
            FolioPendingSampleRecipeSession.shouldApplyConsumedRecipe(
                createNewProject: true,
                priorTripId: "demo_kyoto",
                currentTripId: "new_user_trip_123",
                isViewingGalleryWall: false,
                isReadOnlyDemoSession: false,
                isBuiltInDemo: false
            ),
            "Genuine new user project created from sample clone must apply recipe"
        )
    }
}
