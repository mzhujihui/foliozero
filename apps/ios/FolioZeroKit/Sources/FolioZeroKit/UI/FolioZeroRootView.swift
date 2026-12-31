import SwiftUI

#if canImport(UIKit)
import Photos
import PhotosUI
import UIKit

/// Stable wrapper for fullScreenCover(item:) Layer 2 fine-tune routing.
struct FineTuneTargetItem: Identifiable, Equatable {
    let id: String
    let applyToGroupByDefault: Bool
    var token: String { id }
}

/// Wrapper for presenting the real UIActivityViewController share sheet bound to verified exported files.
struct SharePayloadItem: Identifiable, Equatable {
    let id = UUID()
    let fileURLs: [URL]
}

/// FolioZero Root View.
/// - Home live raw-input → morphing artboard stage (zero duplicate template walls).
/// - Unified 4-Tab workspace: 「画报 · 多页刊 · 九宫格 · 长图」 with 100% offline real-photo artboard engine.
/// - Task-bound strict export & share pipeline eliminating cross-project stale file sharing.
public struct FolioZeroRootView: View {
    @StateObject var store: SurfaceStore
    @StateObject var recommendationController: PhotoLibraryRecommendationController
    @StateObject var deckStageCache = DeckStageRenderCache()
    @State var rootModalPresenter = FolioPreviewModalPresenter()
    @Environment(\.colorScheme) var systemColorScheme
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.openURL) var openURL
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.displayScale) var displayScale
    @Namespace var modePillNamespace
    @Namespace var sampleZoomNamespace

    // Photo picker & streaming import state (up to 100 photos, cancellable)
    @State var showPhotoPicker: Bool = false
    @State var showInlinePickerSheet: Bool = false
    @State var showRecommendationExplainerSheet: Bool = false
    @State var recExplainerSheetHeight: CGFloat = 432
    @State var pendingImportCreatesNewProject: Bool = false
    @State var activePhotoPickerMaxSelectionCount: Int = SurfaceStore.maxBatchImportCount
    @State var selectedPhotoItems: [PhotosPickerItem] = []
    @State var photoLoadTask: Task<Void, Never>?
    @State var recommendationImportTask: Task<Void, Never>?
    @State var unsealResetNonce: UInt64 = 0
    @State var importReturnGuardUntil: Date = .distantPast

    // In-place selection, compare-original, live 0ms GPU film blend, and Layer 2 fine-tune
    @State var selectedAssetToken: String?
    @State var isFramingSelectedPhoto: Bool = false
    @State var isComparingOriginal: Bool = false
    @State var liveFilmBlendIntensity: Double? = nil
    @State var fineTuneTarget: FineTuneTargetItem?

    // Phase 1B/2B Unified Full-Screen Gallery Stage, Contact Sheet & Darkroom Dial Rail
    @State var activeDialTab: FolioDialTab? = nil
    @State var isShowingContactSheet: Bool = false
    @State var isShowingPhotoSwapStrip: Bool = false
    @State var activeMultiPageIndex: Int = 1
    @State var activeMultiPageTotal: Int? = nil
    @State var deckFlipEntryState: DeckFlipEntryState = .hidden
    @State var flipPreviewRequestToken: UUID? = nil
    @State var jumpToDeckPageRequest: Int? = nil
    @State var stageEdgeBackProgress: CGFloat = 0
    @State var contactSheetPullDownY: CGFloat = 0
    @State var pendingShowcaseRecipeSession = FolioPendingSampleRecipeSession()
    @State var pendingDetailSampleRecipe: FolioSampleStyleRecipe? = nil
    @State var shouldOpenPickerAfterSampleDismiss: Bool = false
    @State var activeHonestSample: FolioHonestFirstLaunchSample? = nil
    @State var activeHonestSampleUsesNativeZoom: Bool = false
    @State var lastOpenedGalleryProjectId: String? = nil
    @State var galleryOrderSnapshotBeforeOpen: [FolioProjectSummary]? = nil
    @State var frozenGalleryOrderDuringReturn: [FolioProjectSummary]? = nil
    @State var inlineTextSlot: FolioInlineTextSlot? = nil
    @State var inlineTextDraft: String = ""
    @State var inlineTextOriginProjectId: String = ""
    @State var inlineTextOriginValue: String = ""
    @State var inlineTextCommitNonce: UInt64 = 0
    @State var highlightedTextTarget: ArtboardEditableTextTarget? = nil
    @State var activeSuggestedTitles: [String] = []
    @State var activeIncludedTokens: [String] = []
    @State var cachedPackThumbnails: [FolioStylePack: UIImage] = [:]
    @State var showMoreLayoutsSheet: Bool = false
    @State var showCustomComposeSheet: Bool = false
    @State var showDiscardCustomComposeConfirm: Bool = false
    @State var customComposePromptDraft: String = ""
    @State var customComposePromptError: String?
    @FocusState var isCustomComposeFieldFocused: Bool
    @FocusState var isLayoutAnchorFieldFocused: Bool
    @State var pendingNoteSwap: PendingNoteSwapPrompt? = nil
    @State var exportShutterBounce: Bool = false
    @State var shouldAutoShareAfterSave: Bool = false

    // Dedicated sheets (Unselected Pool is completely separate from Privacy!)
    @State var showProjectsSheet: Bool = false
    @State var showUnselectedPoolSheet: Bool = false
    @State var showPrivacySheet: Bool = false
    @State var pendingRemotePromptForAudit: String?
    @State var pendingRemoteAnchorForAudit: String?

    // Long-Form Zine layout picker sheet
    @State var showLayoutStyleSheet: Bool = false
    @State var draftStyle: NarrativeStyle = .editorialClassic
    @State var draftAnchor: String = ""
    @State var draftError: String?
    @State var isRelayoutRunning: Bool = false
    @State var activeRelayoutTask: Task<Void, Never>?
    @State var relayoutGeneration: UInt64 = 0
    @State var relayoutStatusMessage: String = fzL("stage.relayout.running")

    // Direct Save / Completion UI state (authoritative binding lives on SurfaceStore!)
    @State var isSavingExport: Bool = false
    @State var activeExportTask: Task<Void, Never>?
    @State var exportProgressMessage: String = fzL("stage.export.preparing")
    @State var exportProgressFraction: Double? = nil
    @State var isExportProgressRailVisible: Bool = false
    @State var exportRailDelayTask: Task<Void, Never>?
    @State var showCompletionCard: Bool = false
    @State var showLongFormOverflowAlert: Bool = false
    @State var pendingLongFormOverflowProjectId: String? = nil
    @State var pendingLongFormOverflowMessage: String = ""
    @State var sharePayload: SharePayloadItem?
    @State var activeExportPreview: FolioExportPreviewPayload? = nil
    @State var readyRevealVideoURL: URL? = nil
    @State var readyRevealVideoBinding: ExportBindingKey? = nil
    @State var readyRevealVideoResult: FolioRevealVideoExporter.ExportResult? = nil
    @State var readyPrintPDFResult: FolioPrintPDFExporter.ExportResult? = nil
    @State var readyPrintPDFBinding: ExportBindingKey? = nil
    @State var readyDesktopMockupResult: FolioEditorialMockupRenderer.ExportResult? = nil
    @State var readyDesktopMockupBinding: ExportBindingKey? = nil
    @State var rootExportLease = LocalAssetStore.FolioExportLeaseHandle()
    @State var revealVideoIncludeMicroStamp: Bool = true
    @State var revealVideoIncludePaperAudio: Bool = true
    @State var copyStyleIndex: Int = 0
    @State var copiedCaptionRecently: Bool = false

    // Quiet auto-dismissing toast
    @State var toastMessage: String?
    @State var toastDismissTask: Task<Void, Never>?

    let agUiClient = AgUiClient()

    public init(
        store: SurfaceStore? = nil,
        recommendationController: PhotoLibraryRecommendationController? = nil
    ) {
        // Register bundled SIL OFL heavy Chinese serif & editorial fonts on cold-launch frame 0
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        ArtboardFontRegistry.prefetchOnDemandChineseFonts()

        _store = StateObject(wrappedValue: store ?? SurfaceStore.forAppLaunch())
        if let recommendationController {
            _recommendationController = StateObject(wrappedValue: recommendationController)
        } else {
            _recommendationController = StateObject(wrappedValue: Self.makeInitialRecommendationController())
        }
    }

    static func makeInitialRecommendationController() -> PhotoLibraryRecommendationController {
        let args = ProcessInfo.processInfo.arguments
        for arg in args {
            if arg == "--folio-rec-preview=authorized" {
                let prefs = RecommendationLocalPreferenceStore(
                    fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fz-rec-preview-auth-\(UUID().uuidString).json"),
                    defaultEnabled: true
                )
                return PhotoLibraryRecommendationController(
                    provider: DemoPreviewRecommendationProvider(status: .authorized),
                    prefStore: prefs
                )
            } else if arg == "--folio-rec-preview=limited" {
                let prefs = RecommendationLocalPreferenceStore(
                    fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fz-rec-preview-lim-\(UUID().uuidString).json"),
                    defaultEnabled: true
                )
                return PhotoLibraryRecommendationController(
                    provider: DemoPreviewRecommendationProvider(status: .limited),
                    prefStore: prefs
                )
            } else if arg == "--folio-rec-preview=notDetermined" {
                let prefs = RecommendationLocalPreferenceStore(
                    fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fz-rec-preview-nd-\(UUID().uuidString).json"),
                    defaultEnabled: false
                )
                return PhotoLibraryRecommendationController(
                    provider: DemoPreviewRecommendationProvider(status: .notDetermined),
                    prefStore: prefs
                )
            } else if arg == "--folio-rec-preview=denied" {
                let prefs = RecommendationLocalPreferenceStore(
                    fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fz-rec-preview-den-\(UUID().uuidString).json"),
                    defaultEnabled: false
                )
                return PhotoLibraryRecommendationController(
                    provider: DemoPreviewRecommendationProvider(status: .denied),
                    prefStore: prefs
                )
            }
        }
        return PhotoLibraryRecommendationController()
    }

    /// App chrome dark/light state (follows system or user appearance preference).
    var resolvedIsDark: Bool {
        switch store.snapshot.themePreference {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    var preferredScheme: ColorScheme? {
        switch store.snapshot.themePreference {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    /// Deterministic collection DNA decoupled from device dark/light mode.
    var currentDNA: CollectionStyleDNA {
        store.snapshot.computedStyleDNA()
    }

    /// App shell palette (chrome controls follow system/user appearance).
    var palette: DarkroomPalette {
        DarkroomPalette(isDark: resolvedIsDark)
    }

    /// Gallery Wall keeps warm paper (#F3F0E9 light / #0B0B0C dark);
    /// Stage switches to near-neutral light gray-white (#F5F5F3 light / #0B0B0C dark) for accurate color judging!
    var workspaceCanvasColor: Color {
        if (store.isViewingGalleryWall || store.isViewingEmptyLanding) && store.streamingImportPreview == nil {
            return palette.canvas
        }
        return palette.stageCanvas
    }

    /// Chrome palette used inside workspace (respects user light/dark choice consistently).
    var workspaceChromePalette: DarkroomPalette {
        palette
    }

    var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    var currentMomentsCells: [MomentsGridCell] {
        store.snapshot.plannedMomentsCells()
    }

    var currentCarouselSlides: [EditorialCarouselSlide] {
        store.snapshot.plannedCarouselSlides()
    }

    var longPosterPreflight: DarkroomRenderer.LongPosterPreflight? {
        guard store.snapshot.publishMode == .longFormZine, !store.snapshot.eligibleFrames.isEmpty else {
            return nil
        }
        let plan = DarkroomRenderer.PrintPlan.build(
            from: store.snapshot,
            isDarkTheme: currentDNA.paperTheme.isDark,
            paperTheme: currentDNA.paperTheme
        )
        return DarkroomRenderer.shared.estimateLongPosterPreflight(plan: plan)
    }

    var activeCopyStyle: MomentsCopyStyle {
        let all = MomentsCopyStyle.allCases
        return all[copyStyleIndex % all.count]
    }

    var currentRevealVideoConfiguration: FolioRevealVideoExporter.ExportConfiguration {
        FolioRevealVideoExporter.ExportConfiguration(
            includeMicroStamp: revealVideoIncludeMicroStamp,
            includePaperAudio: revealVideoIncludePaperAudio
        )
    }

    var currentRevealVideoBinding: ExportBindingKey {
        store.revealVideoExportBindingKey(configuration: currentRevealVideoConfiguration)
    }

    /// Authoritative real page count for the active multi-page deck (shared by Top Bar, Export Caption, and Gallery Wall).
    /// Strictly verifies live `layoutIdentity` + `fontGeneration` so photo additions/edits NEVER report a stale page count.
    var resolvedCurrentMultiPageTotal: Int? {
        let currentId = FolioOutputIdentity.compute(from: store.snapshot).layoutIdentity
        let currentFG = ArtboardFontRegistry.fontGeneration
        let cachedFromParent = deckStageCache.buffer.verifiedCommittedPageCount(
            forProjectId: store.snapshot.tripId,
            expectedLayoutIdentity: currentId,
            expectedFontGeneration: currentFG
        )
        let cached = cachedFromParent
            ?? activeMultiPageTotal
            ?? store.resolvedDeckPageCount(forProjectId: store.snapshot.tripId, expectedIdentity: currentId)
        return RealPhotoArtboardEngine.resolvedDeckPageCount(
            for: store.snapshot,
            renderedPageCount: cached
        )
    }

    var currentNavigationSnapshot: FolioNavigationStateSnapshot {
        FolioNavigationStateSnapshot(
            isViewingGalleryWall: store.isViewingGalleryWall || store.isViewingEmptyLanding,
            isBusyOrExportingOrImporting: isSavingExport || store.isBusy || isImportInProgress || isRelayoutRunning,
            hasInlineTextEditor: inlineTextSlot != nil,
            isFramingPhoto: isFramingSelectedPhoto,
            isShowingPhotoSwapStrip: isShowingPhotoSwapStrip,
            hasSelectedPhoto: selectedAssetToken != nil,
            hasExpandedDialTab: activeDialTab != nil,
            isShowingContactSheet: isShowingContactSheet
        )
    }

    /// Clears all stage transient overlays unconditionally (used when opening even the SAME project again!).
    func resetStageTransientState() {
        selectedAssetToken = nil
        isFramingSelectedPhoto = false
        isComparingOriginal = false
        liveFilmBlendIntensity = nil
        isShowingPhotoSwapStrip = false
        highlightedTextTarget = nil
        inlineTextSlot = nil
        inlineTextDraft = ""
        inlineTextOriginProjectId = ""
        inlineTextOriginValue = ""
        activeDialTab = nil
        isShowingContactSheet = false
        flipPreviewRequestToken = nil
        jumpToDeckPageRequest = nil
        stageEdgeBackProgress = 0
        contactSheetPullDownY = 0
        showCompletionCard = false
        activeExportPreview = nil
    }

    /// Single exit-to-gallery-wall path invoked by top-bar back button, left-edge swipe commit, and accessibility escape.
    func exitToGalleryWall() {
        // Warm cover memory + 64MiB disk cache for Moments / Long-Form before leaving stage (Artboard / Deck already hand off on render)
        if !store.isReadOnlyDemoSession && !store.snapshot.isBuiltInDemo && !store.snapshot.eligibleFrames.isEmpty {
            let snap = store.snapshot
            if snap.publishMode == .momentsGrid || snap.publishMode == .longFormZine {
                let writeToken = FolioDiskCoverCache.shared.captureWriteToken(forProjectId: snap.tripId)
                Task.detached(priority: .userInitiated) {
                    let cover = FolioWallCoverRenderer.renderCover(for: snap, maxPixelEdge: 600)
                    if let cg = cover.cgImage {
                        let uiImg = UIImage(cgImage: cg)
                        await MainActor.run {
                            FolioMemoryCoverCache.shared.store(
                                image: uiImg,
                                projectId: snap.tripId,
                                layoutIdentity: cover.layoutIdentity,
                                coverIdentity: cover.coverIdentity,
                                resolvedPageCount: cover.resolvedPageCount,
                                isLongFormOverflow: cover.isLongFormOverflow
                            )
                        }
                        if FolioDiskCoverCache.isEligibleForDiskCache(snapshot: snap) {
                            FolioDiskCoverCache.shared.storeCoverAsync(
                                cgImage: cg,
                                projectId: snap.tripId,
                                layoutIdentity: cover.layoutIdentity,
                                coverIdentity: cover.coverIdentity,
                                resolvedPageCount: cover.resolvedPageCount,
                                isLongFormOverflow: cover.isLongFormOverflow,
                                writeToken: writeToken
                            )
                        }
                    }
                }
            }
        }
        // Freeze prior gallery layout order briefly during return if edits shifted sort order/columns,
        // while still showing updated cover images; release after transition so gallery scrolls smoothly to new slot!
        let priorOrder = galleryOrderSnapshotBeforeOpen
        let shouldFreeze = (lastOpenedGalleryProjectId != nil && priorOrder != nil && !store.isReadOnlyDemoSession)
        if shouldFreeze {
            frozenGalleryOrderDuringReturn = priorOrder
        } else {
            frozenGalleryOrderDuringReturn = nil
        }
        // Atomically cancel any in-flight export or relayout and clear busy/rail state before leaving stage.
        pendingShowcaseRecipeSession.clear()
        pendingDetailSampleRecipe = nil
        cancelOngoingExport(showToast: false)
        cancelOngoingRelayout(showBanner: false)
        resetStageTransientState()
        store.openGalleryWall()
        if shouldFreeze {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: reduceMotion ? 60_000_000 : 260_000_000)
                withAnimation(reduceMotion ? .none : .easeInOut(duration: 0.24)) {
                    frozenGalleryOrderDuringReturn = nil
                }
            }
        }
    }

    /// Validates a one-shot whole-book share request AFTER Flip Preview `fullScreenCover(onDismiss:)` has settled.
    func handleWholeBookShareRequest(_ request: DeckFlipShareRequest) {
        let liveIdentity = FolioOutputIdentity.compute(from: store.snapshot).layoutIdentity
        switch DeckFlipShareValidator.validate(
            request: request,
            currentProjectId: store.snapshot.tripId,
            currentPublishMode: store.snapshot.publishMode,
            currentOutputIdentity: liveIdentity,
            isReadOnlyDemo: store.isReadOnlyDemoSession || store.snapshot.isBuiltInDemo
        ) {
        case .valid:
            handleDialDirectShareTap(deckShareMode: .spreadMerged)
        case .stale(let msg):
            presentToast(msg)
        case .forbiddenDemo:
            break
        }
    }

    var isImportInProgress: Bool {
        store.streamingImportPreview != nil || recommendationController.activeImportProgress != nil
    }

    var currentPreparedCaption: String {
        if activeCopyStyle == .whitespace {
            return ""
        }
        let draft = store.snapshot.resolvedArtboardDraft()
        let userCustomPostCaption = draft.customPostCaption?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let userCustomPostCaption, !userCustomPostCaption.isEmpty {
            return userCustomPostCaption
        }

        let effectiveAnchor: String? = {
            if let customTitle = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !customTitle.isEmpty {
                return customTitle
            }
            return store.snapshot.narrativeAnchor
        }()

        switch store.snapshot.publishMode {
        case .artboardPoster:
            return SocialCopyGenerator.momentsCaption(
                style: activeCopyStyle,
                narrativeAnchor: effectiveAnchor,
                title: store.snapshot.title,
                frames: RealPhotoArtboardEngine.selectPosterFrames(from: store.snapshot, draft: draft).frames,
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo,
                userCustomCaption: userCustomPostCaption
            )
        case .xiaohongshuCarousel:
            return SocialCopyGenerator.xiaohongshuCopy(
                style: activeCopyStyle,
                narrativeAnchor: effectiveAnchor,
                title: store.snapshot.title,
                frames: SocialCopyGenerator.resolvedCarouselCopyFrames(for: store.snapshot),
                slideCount: resolvedCurrentMultiPageTotal,
                totalInputCount: store.snapshot.frames.count,
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo,
                userCustomCaption: userCustomPostCaption
            ).fullCopyText
        case .momentsGrid, .longFormZine:
            return SocialCopyGenerator.momentsCaption(
                style: activeCopyStyle,
                narrativeAnchor: effectiveAnchor,
                title: store.snapshot.title,
                frames: store.snapshot.publishMode == .longFormZine ? store.snapshot.eligibleFrames : currentMomentsCells.map(\.frame),
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo,
                userCustomCaption: userCustomPostCaption
            )
        }
    }

    /// Unified 4-Tab publish strip: 画报 · 多页刊 · 九宫格 · 长图.
    var orderedPublishModes: [PublishMode] {
        [.artboardPoster, .xiaohongshuCarousel, .momentsGrid, .longFormZine]
    }

    public var body: some View {
        attachRootSharePresenter(to: rootBodyContent)
    }

    private func attachRootSharePresenter<Content: View>(to content: Content) -> some View {
        content
            .background(
                FolioPreviewPresenterAnchorView(presenter: rootModalPresenter)
                    .frame(width: 0, height: 0)
            )
            .onChange(of: sharePayload) { _, payload in
                guard let payload else { return }
                let presented = rootModalPresenter.presentActivityShare(items: payload.fileURLs) { activityType, completed in
                    self.sharePayload = nil
                    guard completed else { return }
                    presentToast(Self.honestShareCompletionToast(for: activityType))
                }
                if !presented {
                    self.sharePayload = nil
                }
            }
    }

    private var rootBodyContent: some View {
        GeometryReader { rootGeo in
            let metrics = FolioMetrics(containerWidth: rootGeo.size.width)

            ZStack(alignment: .bottom) {
                workspaceCanvasColor
                    .ignoresSafeArea()
                    .animation(reduceMotion ? .none : .easeInOut(duration: 0.36), value: currentDNA.paperTheme.themeHash)
                    .animation(reduceMotion ? .none : .easeInOut(duration: 0.36), value: store.snapshot.publishMode)

                let isOnGalleryWall = (store.isViewingGalleryWall || store.isViewingEmptyLanding) && store.streamingImportPreview == nil

                if let corruptMsg = store.corruptedArchiveError {
                    corruptedArchiveRecoveryView(message: corruptMsg, metrics: metrics)
                } else {
                    ZStack {
                        // Gallery shelf stays mounted underneath so scroll offset persists and stage zooms smoothly in/out
                        FolioGalleryWallView(
                            store: store,
                            recommendationController: recommendationController,
                            palette: palette,
                            metrics: metrics,
                            hairline: hairline,
                            sampleZoomNamespace: sampleZoomNamespace,
                            lastOpenedProjectId: lastOpenedGalleryProjectId,
                            frozenOrderDuringReturn: frozenGalleryOrderDuringReturn,
                            unsealResetNonce: unsealResetNonce,
                            onOpenProject: { projectId in
                                guard !isImportInProgress else { return }
                                pendingShowcaseRecipeSession.clear()
                                pendingDetailSampleRecipe = nil
                                cancelOngoingExport(showToast: false)
                                cancelOngoingRelayout(showBanner: false)
                                lastOpenedGalleryProjectId = projectId
                                galleryOrderSnapshotBeforeOpen = store.projectSummaries
                                frozenGalleryOrderDuringReturn = nil
                                resetStageTransientState()
                                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : FolioMotion.page) {
                                    _ = store.switchToProject(projectId: projectId)
                                }
                            },
                            onShareProject: { projectId in
                                sharePersistedProjectFromWall(projectId: projectId)
                            },
                            onDeleteProject: { projectId in
                                guard !isImportInProgress else { return }
                                if store.activeGalleryQuickShareRequest?.projectId == projectId
                                    || store.snapshot.tripId == projectId
                                {
                                    cancelOngoingExport(showToast: false)
                                }
                                if lastOpenedGalleryProjectId == projectId {
                                    lastOpenedGalleryProjectId = nil
                                    galleryOrderSnapshotBeforeOpen = nil
                                }
                                _ = store.deleteProject(projectId: projectId)
                            },
                            onOpenNewPhotoPicker: {
                                guard !isImportInProgress else { return }
                                lastOpenedGalleryProjectId = nil
                                galleryOrderSnapshotBeforeOpen = nil
                                openPhotoPicker(createNewProject: true)
                            },
                            onSelectRecommendation: { card in
                                guard !isImportInProgress else { return }
                                lastOpenedGalleryProjectId = nil
                                galleryOrderSnapshotBeforeOpen = nil
                                triggerRecommendationImport(card)
                            },
                            onCancelRecommendationImport: {
                                cancelAllOngoingImports()
                            },
                            onRequestEnableRecommendation: {
                                showRecommendationExplainerSheet = true
                            },
                            onInspectHonestSample: { sample, useNativeZoom in
                                if #available(iOS 18.0, *) {
                                    activeHonestSampleUsesNativeZoom = useNativeZoom && !reduceMotion
                                } else {
                                    activeHonestSampleUsesNativeZoom = false
                                }
                                activeHonestSample = sample
                            },
                            onUseHonestSampleStyle: { sample, entry in
                                guard !isImportInProgress else { return }
                                lastOpenedGalleryProjectId = nil
                                galleryOrderSnapshotBeforeOpen = nil
                                let pack = FolioHonestFirstLaunchSample.resolvedStylePack(
                                    for: sample,
                                    entry: entry
                                )
                                openPhotoPicker(
                                    createNewProject: true,
                                    maxSelectionCount: FolioSampleStyleRecipe.maxRecommendedPickerCount,
                                    preferredRecipe: FolioSampleStyleRecipe(stylePack: pack)
                                )
                            },
                            onOpenPrivacy: {
                                showPrivacySheet = true
                            },
                            onOpenDemoShowcase: {
                                guard !isImportInProgress else { return }
                                cancelOngoingExport(showToast: false)
                                cancelOngoingRelayout(showBanner: false)
                                lastOpenedGalleryProjectId = nil
                                galleryOrderSnapshotBeforeOpen = nil
                                isShowingContactSheet = false
                                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : FolioMotion.page) {
                                    store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
                                }
                            }
                        )
                        .scaleEffect(isOnGalleryWall ? 1.0 : (reduceMotion ? 1.0 : (0.96 + stageEdgeBackProgress * 0.04)))
                        .opacity(isOnGalleryWall ? 1.0 : min(1.0, Double(stageEdgeBackProgress) * 1.15))
                        .allowsHitTesting(
                            isOnGalleryWall && (
                                !isImportInProgress
                                    || (recommendationController.activeImportProgress != nil && !(recommendationController.activeImportProgress?.isAwaitingCloudChoice ?? false))
                            )
                        )
                        .accessibilityHidden(!isOnGalleryWall)

                        if !isOnGalleryWall {
                            mainWorkspaceView(metrics: metrics, viewportHeight: rootGeo.size.height)
                                .background(palette.stageCanvas.ignoresSafeArea())
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .asymmetric(
                                            insertion: .scale(scale: 0.96).combined(with: .opacity),
                                            removal: .scale(scale: 0.96).combined(with: .opacity)
                                        )
                                )
                                .zIndex(1)
                        }
                    }
                    .animation(reduceMotion ? .easeOut(duration: 0.14) : FolioMotion.page, value: isOnGalleryWall)
                }

                if let recProgress = recommendationController.activeImportProgress,
                   (recProgress.isAwaitingCloudChoice || !isOnGalleryWall)
                {
                    RecommendationImportProgressOverlay(
                        progress: recProgress,
                        onChooseDownloadCloud: {
                            recommendationController.resolveCloudImportChoice(.downloadFromCloud)
                        },
                        onChooseLocalOnly: {
                            recommendationController.resolveCloudImportChoice(.localOnly)
                        },
                        onCancel: {
                            cancelAllOngoingImports()
                        }
                    )
                } else if FolioExportPanelPresentation.shouldShowNonBlockingExportRail(
                    isSavingExport: isSavingExport,
                    delayElapsed: isExportProgressRailVisible
                ) || (store.isBusy && store.streamingImportPreview == nil) {
                    nonBlockingExportProgressRail(metrics: metrics)
                } else if isRelayoutRunning {
                    HStack(spacing: 10) {
                        FolioDarkroomDevelopingIndicator(color: palette.studioCopperInk, style: .compact)
                        Text(relayoutStatusMessage)
                            .font(FolioType.label)
                            .foregroundStyle(palette.studioPrimaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button(fzL("common.cancel")) {
                            cancelOngoingRelayout(showBanner: true)
                        }
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.studioCopperInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.studioOverlaySurface.opacity(0.95))
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
                    )
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 86)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .preferredColorScheme(preferredScheme)
        .onAppear {
            applyLaunchOverridesIfPresent()
            // Enforce unified 180MB LRU + TTL temporary disk guard on launch.
            scheduleTemporaryDiskBudgetSweep()
            // Passive status check ONLY (never triggers authorization alert on cold launch!)
            if scenePhase == .active {
                recommendationController.handleForegroundActive()
            }
            #if DEBUG
            let configuredURL = store.snapshot.serverBaseURL
            if !FolioSnapshot.isLoopbackServerURL(configuredURL), !store.serverConnected {
                Task {
                    let ok = await agUiClient.checkHealth(baseURLString: configuredURL)
                    await MainActor.run {
                        if store.snapshot.serverBaseURL == configuredURL {
                            store.setServerConnected(ok)
                        }
                    }
                }
            }
            #endif
        }
        .onChange(of: protectedTempExportLeaseKey) { _, _ in
            syncRootExportLeases()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                FolioGPUBackgroundGate.shared.setSceneActive(true)
                recommendationController.handleForegroundActive()
                if store.exportPermissionDenied {
                    let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
                    if status == .authorized || status == .limited {
                        store.invalidateTransientExportState()
                    }
                }
            case .inactive:
                FolioGPUBackgroundGate.shared.setSceneActive(false)
                deckStageCache.cancelActiveTask()
                store.pendingDialFlushHandler?()
                if inlineTextSlot != nil {
                    inlineTextCommitNonce &+= 1
                }
                recommendationController.handleSceneBackgrounded()
            case .background:
                FolioGPUBackgroundGate.shared.setSceneActive(false)
                deckStageCache.cancelActiveTask()
                store.pendingDialFlushHandler?()
                if inlineTextSlot != nil {
                    inlineTextCommitNonce &+= 1
                }
                recommendationController.handleSceneBackgrounded()
                scheduleTemporaryDiskBudgetSweep()
            @unknown default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            // Invalidate parent-lifted caches even when EditorialCarouselView is unmounted (e.g. while viewing Poster/Grid/Zine)
            ArtboardNativeRenderer.shared.clearCaches()
            deckStageCache.invalidateForFontUpdate()
            activeMultiPageTotal = nil
            deckFlipEntryState = .hidden
        }
        .onChange(of: store.isExportBusy) { _, busy in
            if !busy && store.activeExportTaskID == nil && store.activeGalleryQuickShareRequest == nil && isSavingExport {
                activeExportTask?.cancel()
                activeExportTask = nil
                isSavingExport = false
                resetExportProgressRailState()
                shouldAutoShareAfterSave = false
            }
        }
        .onChange(of: store.currentProjectRevision) { _, _ in
            cancelOngoingExport(showToast: false)
            showCompletionCard = false
            copiedCaptionRecently = false
            activeExportPreview = nil
            readyRevealVideoURL = nil
            readyRevealVideoBinding = nil
            readyRevealVideoResult = nil
            readyPrintPDFResult = nil
            readyPrintPDFBinding = nil
            readyDesktopMockupResult = nil
            readyDesktopMockupBinding = nil
            let currentId = FolioOutputIdentity.compute(from: store.snapshot).layoutIdentity
            activeMultiPageTotal = deckStageCache.buffer.verifiedCommittedPageCount(
                forProjectId: store.snapshot.tripId,
                expectedLayoutIdentity: currentId,
                expectedFontGeneration: ArtboardFontRegistry.fontGeneration
            )
            store.invalidateTransientExportState()
        }
        .onChange(of: store.snapshot.publishMode) { _, newMode in
            cancelOngoingExport(showToast: false)
            cancelOngoingRelayout(showBanner: false)
            selectedAssetToken = nil
            isFramingSelectedPhoto = false
            isShowingPhotoSwapStrip = false
            highlightedTextTarget = nil
            inlineTextSlot = nil
            isShowingContactSheet = false
            if newMode == .xiaohongshuCarousel {
                let currentId = FolioOutputIdentity.compute(from: store.snapshot).layoutIdentity
                activeMultiPageTotal = deckStageCache.buffer.verifiedCommittedPageCount(
                    forProjectId: store.snapshot.tripId,
                    expectedLayoutIdentity: currentId,
                    expectedFontGeneration: ArtboardFontRegistry.fontGeneration
                )
            } else {
                // Keep parent-lifted `deckStageCache` intact so returning to multi-page hits cache with zero flash!
                activeMultiPageTotal = nil
                deckFlipEntryState = .hidden
            }
            flipPreviewRequestToken = nil
            showCompletionCard = false
            activeExportPreview = nil
            readyRevealVideoURL = nil
            readyRevealVideoBinding = nil
            readyRevealVideoResult = nil
            readyPrintPDFResult = nil
            readyPrintPDFBinding = nil
            readyDesktopMockupResult = nil
            readyDesktopMockupBinding = nil
            store.invalidateTransientExportState()
        }
        .onChange(of: store.snapshot.tripId) { _, newTripId in
            FolioHapticsEngine.shared.resetDepthCoverLockTracking()
            cancelOngoingExport(showToast: false)
            cancelOngoingRelayout(showBanner: false)
            resetStageTransientState()
            deckStageCache.resetForProjectSwitch(projectId: newTripId)
            activeMultiPageIndex = 1
            activeMultiPageTotal = nil
            deckFlipEntryState = .hidden
            cachedPackThumbnails = [:]
            copiedCaptionRecently = false
            activeExportPreview = nil
            readyRevealVideoURL = nil
            readyRevealVideoBinding = nil
            readyRevealVideoResult = nil
            readyPrintPDFResult = nil
            readyPrintPDFBinding = nil
            readyDesktopMockupResult = nil
            readyDesktopMockupBinding = nil
            store.invalidateTransientExportState()
        }
        .onChange(of: activeDialTab) { _, newTab in
            if newTab != nil, store.statusBanner != nil {
                store.setStatusBanner(nil)
            }
            if newTab != .text {
                highlightedTextTarget = nil
            }
            if newTab != .film {
                liveFilmBlendIntensity = nil
                isComparingOriginal = false
            }
        }
        .onChange(of: inlineTextSlot) { oldSlot, newSlot in
            if oldSlot != newSlot, let slot = newSlot {
                inlineTextOriginProjectId = store.snapshot.tripId
                let draft = store.snapshot.resolvedArtboardDraft()
                switch slot {
                case .posterTitle:
                    inlineTextOriginValue = FolioStageTextDraftResolver.resolveInitialDraft(
                        for: .posterTitle,
                        draft: draft,
                        narrativeAnchor: store.snapshot.narrativeAnchor
                    )
                case .photoNote(let token):
                    inlineTextOriginValue = draft.notesByAssetToken[token] ?? ""
                case .footNote:
                    inlineTextOriginValue = draft.customFootNote ?? ""
                case .postCaption:
                    inlineTextOriginValue = draft.customPostCaption ?? ""
                case .colophonDedication:
                    inlineTextOriginValue = draft.colophonDedication ?? ""
                case .colophonAuthor:
                    inlineTextOriginValue = draft.colophonAuthor ?? ""
                }
            }
        }
        // Stream original HEIC/JPEG/DNG directly (`.current`, zero full-res transcoding) without swallowing screenshots.
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: activePhotoPickerMaxSelectionCount,
            matching: .images,
            preferredItemEncoding: .current,
            photoLibrary: .shared()
        )
        .onChange(of: showPhotoPicker) { _, isPresented in
            guard !isPresented else { return }
            Task { @MainActor in
                // Allow SwiftUI to deliver `selectedPhotoItems` when user tapped "Add";
                // if cancelled (no selection & no active import), clear any armed sample recipe immediately.
                try? await Task.sleep(nanoseconds: 250_000_000)
                if !showPhotoPicker && selectedPhotoItems.isEmpty && !isImportInProgress {
                    pendingShowcaseRecipeSession.clear()
                }
            }
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let createNew = pendingImportCreatesNewProject
            let itemsSnapshot = newItems
            selectedPhotoItems = []
            startManualPhotoImport(itemsSnapshot, createNewProject: createNew)
        }
        .fullScreenCover(item: $activeHonestSample, onDismiss: {
            activeHonestSampleUsesNativeZoom = false
            let detailRecipe = pendingDetailSampleRecipe
            pendingDetailSampleRecipe = nil
            if shouldOpenPickerAfterSampleDismiss {
                shouldOpenPickerAfterSampleDismiss = false
                openPhotoPicker(
                    createNewProject: true,
                    maxSelectionCount: FolioSampleStyleRecipe.maxRecommendedPickerCount,
                    preferredRecipe: detailRecipe
                )
            } else {
                pendingShowcaseRecipeSession.clear()
            }
        }) { sample in
            HonestFlagshipSampleDetailView(
                sample: sample,
                palette: palette,
                useNativeZoomTransition: activeHonestSampleUsesNativeZoom,
                onUseThisStyle: { chosenSample, entry in
                    let pack = FolioHonestFirstLaunchSample.resolvedStylePack(
                        for: chosenSample,
                        entry: entry
                    )
                    pendingDetailSampleRecipe = FolioSampleStyleRecipe(stylePack: pack)
                    shouldOpenPickerAfterSampleDismiss = true
                }
            )
            .sampleDestination(sample.id, in: sampleZoomNamespace, enabled: activeHonestSampleUsesNativeZoom)
        }
        .fullScreenCover(item: $fineTuneTarget) { item in
            DarkroomGradingDeckView(
                store: store,
                assetToken: item.token,
                palette: palette,
                defaultApplyToGroup: item.applyToGroupByDefault,
                onSwitchToFrame: { nextToken in
                    fineTuneTarget = FineTuneTargetItem(
                        id: nextToken,
                        applyToGroupByDefault: item.applyToGroupByDefault
                    )
                }
            )
            .id("\(item.token)_\(item.applyToGroupByDefault)")
        }
        .sheet(isPresented: $showProjectsSheet) {
            ProjectsLibrarySheetView(
                store: store,
                palette: palette,
                onCreateNewProject: {
                    openPhotoPicker(createNewProject: true)
                },
                onAppendToCurrentProject: {
                    openPhotoPicker(createNewProject: false)
                },
                recommendationController: recommendationController,
                onSelectRecommendation: { card in
                    triggerRecommendationImport(card)
                },
                onRequestEnableRecommendation: {
                    showRecommendationExplainerSheet = true
                }
            )
            .preferredColorScheme(preferredScheme)
            .folioSheetChrome(palette: palette, detents: [.medium, .large])
        }
        .sheet(isPresented: $showRecommendationExplainerSheet) {
            RecommendationConsentExplainerSheet(
                palette: palette,
                hairline: hairline,
                onConfirmAuthorize: {
                    Task {
                        let status = await recommendationController.requestAuthorizationAndEnable()
                        if status == .denied {
                            presentToast(fzL("stage.toast.pick_anytime"))
                        }
                    }
                },
                onChooseManuallyInstead: {
                    openInlineZeroPermissionPicker(createNewProject: true)
                },
                onMeasuredHeight: { measured in
                    let clamped = max(408, min(620, ceil(measured) + 4))
                    if abs(clamped - recExplainerSheetHeight) > 3 {
                        recExplainerSheetHeight = clamped
                    }
                }
            )
            .preferredColorScheme(preferredScheme)
            .folioSheetChrome(
                palette: palette,
                detents: [.height(max(408, min(620, recExplainerSheetHeight))), .large],
                backgroundColor: palette.envelopeSurface
            )
        }
        .sheet(isPresented: $showInlinePickerSheet) {
            InlineZeroPermissionPickerSheet(
                palette: palette,
                createNewProject: pendingImportCreatesNewProject,
                hairline: hairline,
                onConfirmItems: { items in
                    let createNew = pendingImportCreatesNewProject
                    startManualPhotoImport(items, createNewProject: createNew)
                }
            )
            .preferredColorScheme(preferredScheme)
            .folioSheetChrome(palette: palette, detents: [.large])
        }
        .sheet(isPresented: $showUnselectedPoolSheet) {
            UnselectedPoolSheetView(
                store: store,
                palette: palette,
                onRequestRepickPhotos: {
                    openPhotoPicker(createNewProject: false)
                }
            )
            .preferredColorScheme(preferredScheme)
            .folioSheetChrome(palette: palette, detents: [.medium, .large])
        }
        .sheet(isPresented: $showPrivacySheet, onDismiss: {
            pendingRemotePromptForAudit = nil
            pendingRemoteAnchorForAudit = nil
        }) {
            PrivacyAuditSheetView(
                store: store,
                palette: palette,
                initialTab: .summary,
                pendingRemotePrompt: pendingRemotePromptForAudit,
                onApproveRemoteSend: { prompt in
                    if let pendingAnchor = pendingRemoteAnchorForAudit {
                        _ = store.setNarrativeAnchor(pendingAnchor.isEmpty ? nil : pendingAnchor)
                    }
                    executeApprovedRemoteRelayout(prompt: prompt)
                },
                onUseLocalRelayoutOnly: { prompt in
                    if let pendingAnchor = pendingRemoteAnchorForAudit {
                        _ = store.setNarrativeAnchor(pendingAnchor.isEmpty ? nil : pendingAnchor)
                    }
                    if store.snapshot.publishMode == .artboardPoster {
                        runLocalArtboardDirectorFallback(prompt: prompt)
                    } else if store.snapshot.publishMode == .xiaohongshuCarousel {
                        runLocalArtboardDeckDirectorFallback(prompt: prompt)
                    } else {
                        _ = store.performOfflineRelayout(prompt: prompt, preserveLockedCover: true)
                    }
                },
                onTriggerExport: {
                    guard !store.isReadOnlyDemoSession else { return }
                    triggerDirectSaveForCurrentMode(forceRepeatWrite: false)
                },
                onTestServerConnection: { url in
                    await agUiClient.checkHealth(baseURLString: url)
                },
                recommendationController: recommendationController,
                onRequestEnableRecommendation: {
                    showRecommendationExplainerSheet = true
                }
            )
            .preferredColorScheme(preferredScheme)
            .folioSheetChrome(palette: palette, detents: [.large])
        }
        .sheet(isPresented: $showMoreLayoutsSheet) {
            FolioMoreLayoutsSheet(
                store: store,
                palette: palette,
                onRequestCustomCompose: {
                    customComposePromptError = nil
                    showCustomComposeSheet = true
                }
            )
            .preferredColorScheme(preferredScheme)
            .folioSheetChrome(palette: palette, detents: [.medium, .large])
        }
        .sheet(isPresented: $showCustomComposeSheet) {
            customComposePromptSheet
                .preferredColorScheme(preferredScheme)
                .folioSheetChrome(palette: palette, detents: [.height(340), .medium, .large])
        }
        .confirmationDialog(
            fzL("stage.note_swap.title"),
            isPresented: Binding(
                get: { pendingNoteSwap != nil },
                set: { if !$0 { pendingNoteSwap = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = pendingNoteSwap {
                Button(fzL("stage.note_swap.keep", pending.existingNote)) {
                    store.replaceArtboardPhoto(oldToken: pending.oldToken, with: pending.newToken, keepNote: true)
                    selectedAssetToken = pending.newToken
                    pendingNoteSwap = nil
                    presentToast(fzL("stage.photo_swapped_keep_note"))
                }
                Button(fzL("stage.note_swap.clear"), role: .destructive) {
                    store.replaceArtboardPhoto(oldToken: pending.oldToken, with: pending.newToken, keepNote: false)
                    selectedAssetToken = pending.newToken
                    pendingNoteSwap = nil
                    presentToast(fzL("stage.photo_swapped_short"))
                }
                Button(fzL("common.cancel"), role: .cancel) {
                    pendingNoteSwap = nil
                }
            }
        }
        .sheet(isPresented: $showLayoutStyleSheet) {
            simplifiedLayoutStyleSheet
                .preferredColorScheme(preferredScheme)
                .folioSheetChrome(palette: palette, detents: [.medium, .large])
        }
        .alert(fzL("stage.overflow.alert_title"), isPresented: $showLongFormOverflowAlert) {
            if let wallProjectId = pendingLongFormOverflowProjectId {
                Button(fzL("stage.overflow.alert_open")) {
                    let target = wallProjectId
                    pendingLongFormOverflowProjectId = nil
                    isShowingContactSheet = false
                    _ = store.switchToProject(projectId: target)
                }
                Button(fzL("common.cancel"), role: .cancel) {
                    pendingLongFormOverflowProjectId = nil
                }
            } else {
                Button(fzL("stage.overflow.alert_use_zine")) {
                    store.setPublishMode(.xiaohongshuCarousel)
                    presentToast(fzL("stage.overflow.switched_toast"))
                }
                Button(fzL("common.cancel"), role: .cancel) {}
            }
        } message: {
            Text(pendingLongFormOverflowMessage.isEmpty ? fzL("stage.overflow.default_msg") : pendingLongFormOverflowMessage)
        }
        .fullScreenCover(item: $activeExportPreview) { payload in
            FolioExportPreviewStageView(
                initialPayload: payload,
                store: store,
                preparedCaption: currentPreparedCaption,
                activeCopyStyle: activeCopyStyle,
                revealVideoIncludePaperAudio: $revealVideoIncludePaperAudio,
                revealVideoIncludeMicroStamp: $revealVideoIncludeMicroStamp,
                onSyncReadyRevealVideo: { url, binding, result in
                    readyRevealVideoURL = url
                    readyRevealVideoBinding = binding
                    readyRevealVideoResult = result
                },
                onOpenSystemSettings: {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                },
                onClose: {
                    activeExportPreview = nil
                }
            )
        }
    }

    static func honestShareCompletionToast(for activityType: UIActivity.ActivityType?) -> String {
        guard let activityType else { return fzL("stage.share.done") }
        if activityType == .saveToCameraRoll {
            return fzL("stage.share.saved_photos")
        }
        if activityType == .copyToPasteboard {
            return fzL("stage.share.copied")
        }
        if activityType == .airDrop {
            return fzL("stage.share.airdrop")
        }
        let raw = activityType.rawValue.lowercased()
        if raw.contains("savetofiles") || raw.contains("documentmanager") || raw.contains("files") {
            return fzL("stage.share.saved_files")
        }
        return fzL("stage.share.system_done")
    }

    func preferredStylePack(forShowcasePackId packId: String) -> FolioStylePack {
        switch packId {
        case "dinner": return .darkroomNoir
        case "checkin": return .warmCotton
        case "park": return .warmCotton
        default: return .warmCotton
        }
    }

}
#endif
