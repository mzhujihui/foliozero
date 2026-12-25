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
struct SharePayloadItem: Identifiable {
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
    @Environment(\.colorScheme) var systemColorScheme
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.openURL) var openURL
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.displayScale) var displayScale
    @Namespace var modePillNamespace

    // Photo picker & streaming import state (up to 100 photos, cancellable)
    @State var showPhotoPicker: Bool = false
    @State var showInlinePickerSheet: Bool = false
    @State var showRecommendationExplainerSheet: Bool = false
    @State var pendingImportCreatesNewProject: Bool = false
    @State var selectedPhotoItems: [PhotosPickerItem] = []
    @State var photoLoadTask: Task<Void, Never>?
    @State var recommendationImportTask: Task<Void, Never>?
    @State var importReturnGuardUntil: Date = .distantPast

    // In-place selection, compare-original, and Layer 2 fine-tune
    @State var selectedAssetToken: String?
    @State var isComparingOriginal: Bool = false
    @State var fineTuneTarget: FineTuneTargetItem?

    // Phase 1B Unified 4-Tab Darkroom Dial Rail & Stage Coordination
    @State var activeDialTab: FolioDialTab? = nil
    @State var inlineTextSlot: FolioInlineTextSlot? = nil
    @State var inlineTextDraft: String = ""
    @State var highlightedTextTarget: ArtboardEditableTextTarget? = nil
    @State var activeSuggestedTitles: [String] = []
    @State var activeIncludedTokens: [String] = []
    @State var cachedPackThumbnails: [FolioStylePack: UIImage] = [:]
    @State var showMoreLayoutsSheet: Bool = false
    @State var showCustomComposeSheet: Bool = false
    @State var customComposePromptDraft: String = ""
    @State var customComposePromptError: String?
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
    @State var relayoutStatusMessage: String = "大模型正在自由现画…"

    // Direct Save / Completion UI state (authoritative binding lives on SurfaceStore!)
    @State var isSavingExport: Bool = false
    @State var exportProgressMessage: String = "正在帮你整理图片…"
    @State var showCompletionCard: Bool = false
    @State var sharePayload: SharePayloadItem?
    @State var copyStyleIndex: Int = 0
    @State var copiedCaptionRecently: Bool = false

    // Home live raw-input artboard showcase modal
    @State var activeArtboardPack: ArtboardPack?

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

    /// Unified gallery wall background strictly aligned with Paper Day (#F3F0E9) & Gallery Night (#0B0B0C).
    var workspaceCanvasColor: Color {
        palette.canvas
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

    var currentPreparedCaption: String {
        switch store.snapshot.publishMode {
        case .artboardPoster:
            let draft = store.snapshot.resolvedArtboardDraft()
            let userParts = [draft.customTitle, draft.customFootNote]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !userParts.isEmpty {
                return userParts.joined(separator: " · ")
            }
            if let postCopy = store.snapshot.curatedArtboardDocument?.post?.formattedSocialCopy,
               !postCopy.isEmpty
            {
                return postCopy
            }
            return SocialCopyGenerator.momentsCaption(
                style: activeCopyStyle,
                narrativeAnchor: store.snapshot.narrativeAnchor,
                title: store.snapshot.title,
                frames: RealPhotoArtboardEngine.selectPosterFrames(from: store.snapshot, draft: draft).frames,
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo
            )
        case .xiaohongshuCarousel:
            if let deckCopy = store.snapshot.curatedArtboardDeck?.post?.formattedSocialCopy,
               !deckCopy.isEmpty
            {
                return deckCopy
            }
            if RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: store.snapshot) {
                let capped = Array(store.snapshot.eligibleFrames.prefix(RealPhotoArtboardEngine.offlineDeckMaxPhotoCount))
                return SocialCopyGenerator.xiaohongshuCopy(
                    narrativeAnchor: store.snapshot.narrativeAnchor,
                    title: store.snapshot.title,
                    frames: capped,
                    slideCount: max(3, min(9, (capped.count + 1) / 2)),
                    totalInputCount: store.snapshot.frames.count,
                    localMetadata: store.snapshot.frameLocalMetadata,
                    isBuiltInDemo: store.snapshot.isBuiltInDemo
                ).fullCopyText
            }
            return SocialCopyGenerator.xiaohongshuCopy(
                narrativeAnchor: store.snapshot.narrativeAnchor,
                title: store.snapshot.title,
                frames: currentCarouselSlides.flatMap(\.frames),
                slideCount: max(1, currentCarouselSlides.count),
                totalInputCount: store.snapshot.frames.count,
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo
            ).fullCopyText
        case .momentsGrid, .longFormZine:
            return SocialCopyGenerator.momentsCaption(
                style: activeCopyStyle,
                narrativeAnchor: store.snapshot.narrativeAnchor,
                title: store.snapshot.title,
                frames: store.snapshot.publishMode == .longFormZine ? store.snapshot.eligibleFrames : currentMomentsCells.map(\.frame),
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo
            )
        }
    }

    /// Unified 4-Tab publish strip: 画报 · 多页刊 · 九宫格 · 长图.
    var orderedPublishModes: [PublishMode] {
        [.artboardPoster, .xiaohongshuCarousel, .momentsGrid, .longFormZine]
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let metrics = FolioMetrics(containerWidth: rootGeo.size.width)

            ZStack(alignment: .bottom) {
                workspaceCanvasColor
                    .ignoresSafeArea()
                    .animation(reduceMotion ? .none : .easeInOut(duration: 0.36), value: currentDNA.paperTheme.themeHash)
                    .animation(reduceMotion ? .none : .easeInOut(duration: 0.36), value: store.snapshot.publishMode)

                if let corruptMsg = store.corruptedArchiveError {
                    corruptedArchiveRecoveryView(message: corruptMsg, metrics: metrics)
                } else if store.isViewingEmptyLanding && store.streamingImportPreview == nil {
                    emptyLandingView(metrics: metrics, viewportHeight: rootGeo.size.height)
                } else {
                    mainWorkspaceView(metrics: metrics, viewportHeight: rootGeo.size.height)
                }

                if let recProgress = recommendationController.activeImportProgress {
                    RecommendationImportProgressOverlay(
                        progress: recProgress,
                        onChooseDownloadCloud: {
                            recommendationController.resolveCloudImportChoice(.downloadFromCloud)
                        },
                        onChooseLocalOnly: {
                            recommendationController.resolveCloudImportChoice(.localOnly)
                        },
                        onCancel: {
                            recommendationImportTask?.cancel()
                            recommendationImportTask = nil
                            recommendationController.cancelActiveImport()
                            store.cancelOngoingImport()
                        }
                    )
                } else if let streamingPreview = store.streamingImportPreview, !isSavingExport {
                    // Phase 2A: Non-blocking stage developing status pill (replaces heavy full-screen import cover).
                    // The 384px first frame develops directly inside the 3:4 gallery stage behind this quiet floating capsule.
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(palette.studioCopperInk)
                        Text(streamingPreview.progressCounterText)
                            .font(FolioType.label)
                            .monospacedDigit()
                            .foregroundStyle(palette.studioPrimaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Button("取消") {
                            FolioHaptics.trigger(.detent)
                            photoLoadTask?.cancel()
                            photoLoadTask = nil
                            store.cancelOngoingImport()
                        }
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.studioCopperInk)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 30)
                        .background(palette.copperFill)
                        .clipShape(Capsule())
                        .accessibilityLabel("取消导入")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.studioOverlaySurface.opacity(0.94))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.dialHairline, lineWidth: 0.75)
                    )
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 92)
                    .transition(.opacity)
                    .accessibilityIdentifier("streaming_developing_status_pill")
                } else if store.isBusy || isSavingExport {
                    busyOverlay
                } else if isRelayoutRunning {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(palette.studioCopperInk)
                        Text(relayoutStatusMessage)
                            .font(FolioType.label)
                            .foregroundStyle(palette.studioPrimaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button("取消") {
                            activeRelayoutTask?.cancel()
                            activeRelayoutTask = nil
                            isRelayoutRunning = false
                            store.setStatusBanner("已取消重排")
                        }
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.studioCopperInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.studioOverlaySurface.opacity(0.95))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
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
            // Passive status check ONLY (never triggers authorization alert on cold launch!)
            recommendationController.handleForegroundActive()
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
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                recommendationController.handleForegroundActive()
                if store.exportPermissionDenied {
                    let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
                    if status == .authorized || status == .limited {
                        store.invalidateTransientExportState()
                    }
                }
            case .inactive, .background:
                recommendationController.handleSceneBackgrounded()
            @unknown default:
                break
            }
        }
        .onChange(of: store.currentProjectRevision) { _, _ in
            showCompletionCard = false
            copiedCaptionRecently = false
            store.invalidateTransientExportState()
        }
        .onChange(of: store.snapshot.publishMode) { _, _ in
            selectedAssetToken = nil
            highlightedTextTarget = nil
            inlineTextSlot = nil
            showCompletionCard = false
            store.invalidateTransientExportState()
        }
        .onChange(of: store.snapshot.tripId) { _, _ in
            selectedAssetToken = nil
            highlightedTextTarget = nil
            inlineTextSlot = nil
            activeDialTab = nil
            cachedPackThumbnails = [:]
            showCompletionCard = false
            copiedCaptionRecently = false
            store.invalidateTransientExportState()
        }
        .onChange(of: activeDialTab) { _, newTab in
            if newTab != .text {
                highlightedTextTarget = nil
            }
        }
        // Batch 0: Exclude system screenshots by default in the photo picker!
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: SurfaceStore.maxBatchImportCount,
            matching: .all(of: [.images, .not(.screenshots)]),
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let createNew = pendingImportCreatesNewProject
            let itemsSnapshot = newItems
            selectedPhotoItems = []
            startManualPhotoImport(itemsSnapshot, createNewProject: createNew)
        }
        .fullScreenCover(item: $activeArtboardPack) { pack in
            ArtboardShowcaseView(
                pack: pack,
                palette: palette,
                onUseMyPhotos: {
                    openPhotoPicker(createNewProject: true)
                }
            )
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showRecommendationExplainerSheet) {
            RecommendationConsentExplainerSheet(
                palette: palette,
                hairline: hairline,
                onConfirmAuthorize: {
                    Task {
                        let status = await recommendationController.requestAuthorizationAndEnable()
                        if status == .denied {
                            presentToast("没关系，随时直接挑照片一样好用")
                        }
                    }
                },
                onChooseManuallyInstead: {
                    openInlineZeroPermissionPicker(createNewProject: true)
                }
            )
            .preferredColorScheme(preferredScheme)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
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
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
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
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showCustomComposeSheet) {
            customComposePromptSheet
                .preferredColorScheme(preferredScheme)
                .presentationDetents([.height(320), .medium])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "这张照片上写了旁注，换图后怎么处理？",
            isPresented: Binding(
                get: { pendingNoteSwap != nil },
                set: { if !$0 { pendingNoteSwap = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = pendingNoteSwap {
                Button("留给新照片：「\(pending.existingNote)」") {
                    store.replaceArtboardPhoto(oldToken: pending.oldToken, with: pending.newToken, keepNote: true)
                    selectedAssetToken = pending.newToken
                    pendingNoteSwap = nil
                    presentToast("已换好图，并保留旁注")
                }
                Button("换图并清空这句旁注", role: .destructive) {
                    store.replaceArtboardPhoto(oldToken: pending.oldToken, with: pending.newToken, keepNote: false)
                    selectedAssetToken = pending.newToken
                    pendingNoteSwap = nil
                    presentToast("已换好图")
                }
                Button("取消", role: .cancel) {
                    pendingNoteSwap = nil
                }
            }
        }
        .sheet(isPresented: $showLayoutStyleSheet) {
            simplifiedLayoutStyleSheet
                .preferredColorScheme(preferredScheme)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $sharePayload) { payload in
            SystemShareSheetView(activityItems: payload.fileURLs) { completed in
                if completed {
                    presentToast("发出去啦")
                }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - State ①: Live Raw-Input → Morphing Artboard Home (Zero Duplicate Template Walls)

    func emptyLandingView(metrics: FolioMetrics, viewportHeight: CGFloat) -> some View {
        let showingRecommendations = recommendationController.accessStatus.canReadLibrary && recommendationController.isFeatureEnabled

        return VStack(spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    FolioBrandMark(size: 22, color: palette.brandWord)
                    Text("零印 · FOLIOZERO")
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(palette.brandWord)
                }
                Spacer()
                if !store.projectSummaries.isEmpty {
                    Button {
                        FolioHaptics.selection()
                        showProjectsSheet = true
                    } label: {
                        Text("我的作品")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 46)
            .padding(.horizontal, metrics.horizontalMargin)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // Surface any import notice cleanly on empty landing too
                    if let banner = store.statusBanner {
                        HStack(spacing: 8) {
                            Text(banner)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            Button {
                                store.setStatusBanner(nil)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(palette.secondaryText)
                                    .frame(width: 30, height: 30)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.copperStroke, lineWidth: hairline))
                        .padding(.horizontal, metrics.horizontalMargin)
                    }

                    // Warm & sharp single-sentence positioning
                    VStack(alignment: .leading, spacing: 5) {
                        Text("不套模板，把刚拍的照片丢进来")
                            .font(FolioFonts.chapterTitle())
                            .foregroundStyle(palette.primaryText)
                        Text("读懂你的画面，为你现画一版 · 原图永不离开手机")
                            .font(FolioFonts.secondary())
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.top, 2)

                    // Sole Centerpiece: Live Raw-Input Tray → Morphing 3:4 Artboard Stage (4 Scenes × 3 Moods)
                    ArtboardLiveRawInputStageView(
                        palette: palette,
                        containerWidth: metrics.containerWidth,
                        horizontalMargin: metrics.horizontalMargin,
                        hairline: hairline,
                        onInspectPack: { pack in
                            activeArtboardPack = pack
                        },
                        onUseMyPhotos: {
                            openPhotoPicker(createNewProject: true)
                        }
                    )

                    // Optional compact recent-photos recommendation strip (secondary, never steals hero stage)
                    if showingRecommendations {
                        RecommendedAlbumCarouselSection(
                            controller: recommendationController,
                            palette: palette,
                            containerWidth: metrics.containerWidth,
                            horizontalMargin: metrics.horizontalMargin,
                            hairline: hairline,
                            compact: true,
                            onSelectCard: { card in
                                triggerRecommendationImport(card)
                            },
                            onManualPickFallback: {
                                openInlineZeroPermissionPicker(createNewProject: true)
                            }
                        )
                    } else if recommendationController.accessStatus == .notDetermined {
                        Button {
                            FolioHaptics.selection()
                            showRecommendationExplainerSheet = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.copperAccent)
                                Text("帮我从最近照片里挑一组 · 试试看")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 40)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(palette.border, lineWidth: hairline)
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, metrics.horizontalMargin)
                    }
                }
                .padding(.top, 2)
                .padding(.bottom, 14)
            }

            // Thumb-zone 52pt Primary CTA + Compact Quick Picker + Confident Offline Privacy Line
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        openPhotoPicker(createNewProject: true)
                    } label: {
                        Text("选照片，开始冲洗")
                            .font(FolioType.bodySemibold)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选照片，开始冲洗，单次最多可选 100 张")

                    Button {
                        FolioHaptics.selection()
                        openInlineZeroPermissionPicker(createNewProject: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 13, weight: .semibold))
                            Text("快选")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 52)
                        .background(palette.surface)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("在当前页面直接点选照片")
                }

                Button {
                    FolioHaptics.selection()
                    showPrivacySheet = true
                } label: {
                    Text("原图不出手机 · 开飞行模式也能用 ›")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(palette.secondaryText)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, metrics.horizontalMargin)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(workspaceCanvasColor)
            .frame(maxWidth: metrics.contentWidth + metrics.horizontalMargin * 2)
        }
    }

}
#endif
