import SwiftUI

#if canImport(UIKit)
import Photos
import PhotosUI
import UIKit

/// Stable wrapper for fullScreenCover(item:) Layer 2 fine-tune routing.
private struct FineTuneTargetItem: Identifiable, Equatable {
    let id: String
    let applyToGroupByDefault: Bool
    var token: String { id }
}

/// Wrapper for presenting the real UIActivityViewController share sheet bound to verified exported files.
private struct SharePayloadItem: Identifiable {
    let id = UUID()
    let fileURLs: [URL]
}

/// Precomputed live showcase item for the zero-gray-box Home Gallery (backed by real PageSpec & DNA).
private struct HomeShowcaseCardModel: Identifiable {
    let kind: BuiltInFixtures.DemoShowcaseKind
    let dna: CollectionStyleDNA
    let coverSpec: EditorialPageSpec
    let monochromeAssets: Set<String>

    var id: String { kind.id }

    static func buildAll() -> [HomeShowcaseCardModel] {
        BuiltInFixtures.DemoShowcaseKind.allCases.compactMap { kind in
            let frames = BuiltInFixtures.showcaseFrames(for: kind)
            let meta = BuiltInFixtures.showcaseLocalMetadata(for: kind)
            let palette = BuiltInFixtures.showcasePalette(for: kind)
            let dna = CollectionAtmosphereEngine.analyze(
                frames: frames,
                localMetadata: meta,
                paletteHexes: palette,
                isBuiltInDemo: true
            )
            let slides = EditorialCarouselPlanner.planSlides(
                frames: frames,
                coverAssetToken: frames.first?.assetToken,
                title: kind.fullTitle,
                narrativeAnchor: kind.fullTitle,
                paletteHexes: palette,
                localMetadata: meta,
                isBuiltInDemo: true,
                archetype: dna.archetype
            )
            guard let firstSlide = slides.first else { return nil }
            let spec = EditorialPageSpec.build(for: firstSlide, dna: dna)
            return HomeShowcaseCardModel(
                kind: kind,
                dna: dna,
                coverSpec: spec,
                monochromeAssets: []
            )
        }
    }
}

/// FolioZero V1.1 Root View.
/// - Zero gray-box landing: live real-engine 3-collection showcase gallery.
/// - Adaptive presentation DNA ("推荐画刊 / 朋友圈 / 长图" + one-tap "换个感觉 ↻") decoupled from device dark/light mode.
/// - Task-bound export & share pipeline eliminating cross-project stale file sharing.
public struct FolioZeroRootView: View {
    @StateObject private var store: SurfaceStore
    @StateObject private var recommendationController: PhotoLibraryRecommendationController
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Namespace private var modePillNamespace

    // Photo picker & streaming import state (up to 100 photos, cancellable)
    @State private var showPhotoPicker: Bool = false
    @State private var showInlinePickerSheet: Bool = false
    @State private var showRecommendationExplainerSheet: Bool = false
    @State private var pendingImportCreatesNewProject: Bool = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var recommendationImportTask: Task<Void, Never>?
    @State private var importReturnGuardUntil: Date = .distantPast

    // In-place selection, compare-original, and Layer 2 fine-tune
    @State private var selectedAssetToken: String?
    @State private var isComparingOriginal: Bool = false
    @State private var fineTuneTarget: FineTuneTargetItem?

    // Dedicated sheets (Unselected Pool is completely separate from Privacy!)
    @State private var showProjectsSheet: Bool = false
    @State private var showUnselectedPoolSheet: Bool = false
    @State private var showPrivacySheet: Bool = false
    @State private var pendingRemotePromptForAudit: String?
    @State private var pendingRemoteAnchorForAudit: String?

    // Long-Form Zine layout picker sheet
    @State private var showLayoutStyleSheet: Bool = false
    @State private var draftStyle: NarrativeStyle = .editorialClassic
    @State private var draftAnchor: String = ""
    @State private var draftError: String?
    @State private var isRelayoutRunning: Bool = false

    // Direct Save / Completion UI state (authoritative binding lives on SurfaceStore!)
    @State private var isSavingExport: Bool = false
    @State private var exportProgressMessage: String = "正在帮你整理图片…"
    @State private var showCompletionCard: Bool = false
    @State private var sharePayload: SharePayloadItem?
    @State private var copyStyleIndex: Int = 0
    @State private var copiedCaptionRecently: Bool = false

    // Home live showcase gallery models (computed once from bundled assets)
    @State private var homeShowcaseCards: [HomeShowcaseCardModel] = HomeShowcaseCardModel.buildAll()
    @State private var activeHomeGalleryIndex: Int? = 0
    @State private var activeArtboardPack: ArtboardPack?

    // Quiet auto-dismissing toast
    @State private var toastMessage: String?
    @State private var toastDismissTask: Task<Void, Never>?

    private let agUiClient = AgUiClient()

    public init(
        store: SurfaceStore? = nil,
        recommendationController: PhotoLibraryRecommendationController? = nil
    ) {
        _store = StateObject(wrappedValue: store ?? SurfaceStore.forAppLaunch())
        if let recommendationController {
            _recommendationController = StateObject(wrappedValue: recommendationController)
        } else {
            _recommendationController = StateObject(wrappedValue: Self.makeInitialRecommendationController())
        }
    }

    private static func makeInitialRecommendationController() -> PhotoLibraryRecommendationController {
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
    private var resolvedIsDark: Bool {
        switch store.snapshot.themePreference {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    private var preferredScheme: ColorScheme? {
        if !store.isViewingEmptyLanding && currentDNA.paperTheme.isDark {
            return .dark
        }
        switch store.snapshot.themePreference {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    /// Deterministic collection DNA decoupled from device dark/light mode.
    private var currentDNA: CollectionStyleDNA {
        store.snapshot.computedStyleDNA()
    }

    /// App shell palette (chrome controls follow system/user appearance; darkroom feels elevate canvas naturally).
    private var palette: DarkroomPalette {
        DarkroomPalette(isDark: resolvedIsDark)
    }

    /// Ambient workspace background gently tinted by collection DNA when viewing darkroom visual feels,
    /// while keeping chrome legible in both light & dark modes.
    private var workspaceCanvasColor: Color {
        if !store.isViewingEmptyLanding && currentDNA.paperTheme.isDark {
            return Color(hex: currentDNA.paperTheme.canvasHex)
        }
        return palette.canvas
    }

    /// Chrome palette used inside workspace when darkroom canvas takes over in light system mode.
    private var workspaceChromePalette: DarkroomPalette {
        if !store.isViewingEmptyLanding && currentDNA.paperTheme.isDark {
            return DarkroomPalette(isDark: true)
        }
        return palette
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var currentMomentsCells: [MomentsGridCell] {
        store.snapshot.plannedMomentsCells()
    }

    private var currentCarouselSlides: [EditorialCarouselSlide] {
        store.snapshot.plannedCarouselSlides()
    }

    private var longPosterPreflight: DarkroomRenderer.LongPosterPreflight? {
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

    private var activeCopyStyle: MomentsCopyStyle {
        let all = MomentsCopyStyle.allCases
        return all[copyStyleIndex % all.count]
    }

    private var currentPreparedCaption: String {
        switch store.snapshot.publishMode {
        case .xiaohongshuCarousel:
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

    /// Displayed publish tabs ordered by consumer intent: 推荐画刊 -> 朋友圈 -> 长图.
    private var orderedPublishModes: [PublishMode] {
        [.xiaohongshuCarousel, .momentsGrid, .longFormZine]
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
                } else if store.isViewingEmptyLanding {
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
                    StreamingImportPreviewOverlay(
                        preview: streamingPreview,
                        palette: palette,
                        onRequestEvictedImage: { idx in
                            Task {
                                _ = await store.loadOnDemandPreviewImage(forSlotIndex: idx)
                            }
                        },
                        onCancel: {
                            FolioHaptics.selection()
                            photoLoadTask?.cancel()
                            photoLoadTask = nil
                            store.cancelOngoingImport()
                        }
                    )
                } else if store.isBusy || isSavingExport {
                    busyOverlay
                }
            }
        }
        .preferredColorScheme(preferredScheme)
        .onAppear {
            applyLaunchOverridesIfPresent()
            // Passive status check ONLY (never triggers authorization alert on cold launch!)
            recommendationController.handleForegroundActive()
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
            showCompletionCard = false
            store.invalidateTransientExportState()
        }
        .onChange(of: store.snapshot.tripId) { _, _ in
            selectedAssetToken = nil
            showCompletionCard = false
            copiedCaptionRecently = false
            store.invalidateTransientExportState()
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
            ArtboardShowcaseView(pack: pack, palette: palette)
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
                    _ = store.performOfflineRelayout(prompt: prompt, preserveLockedCover: true)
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

    // MARK: - State ①: Warm Personal Album Home (Quiet Greeting + Inspiration Zines)

    private var timeBasedGreetingTitle: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11:
            return "早上好，想整理哪几张照片？"
        case 11..<14:
            return "中午好，挑几张照片整理一下？"
        case 14..<18:
            return "午后好，挑几张照片整理一下？"
        case 18..<23:
            return "今晚拍了什么好玩的？"
        default:
            return "夜深了，慢慢挑几张留下来"
        }
    }

    private func emptyLandingView(metrics: FolioMetrics, viewportHeight: CGFloat) -> some View {
        let showingRecommendations = recommendationController.accessStatus.canReadLibrary && recommendationController.isFeatureEnabled
        let cardW = min(
            max(206, metrics.containerWidth * (showingRecommendations ? 0.56 : 0.62)),
            min(showingRecommendations ? 236 : 256, (viewportHeight * (showingRecommendations ? 0.34 : 0.37)) * 0.75)
        )
        let sidePad = max(metrics.horizontalMargin, (metrics.containerWidth - cardW) * 0.5)

        return VStack(spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    FolioBrandMark(size: 22, color: palette.brandWord)
                    Text("FOLIOZERO")
                        .font(.system(size: 13.5, weight: .semibold))
                        .tracking(1.8)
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
            .frame(height: 50)
            .padding(.horizontal, metrics.horizontalMargin)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    // Surface any import notice cleanly on empty landing too
                    if let banner = store.statusBanner {
                        HStack(spacing: 8) {
                            Text(banner)
                                .font(.system(size: 12.5, weight: .medium))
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

                    // Quiet time-of-day greeting with breathing room
                    if showingRecommendations {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(timeBasedGreetingTitle)
                                .font(FolioFonts.chapterTitle())
                                .foregroundStyle(palette.primaryText)
                            Text("挑了几组最近一起拍的照片，点开就能看看效果")
                                .font(FolioFonts.secondary())
                                .foregroundStyle(palette.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .padding(.top, 4)

                        RecommendedAlbumCarouselSection(
                            controller: recommendationController,
                            palette: palette,
                            containerWidth: metrics.containerWidth,
                            horizontalMargin: metrics.horizontalMargin,
                            hairline: hairline,
                            compact: false,
                            onSelectCard: { card in
                                triggerRecommendationImport(card)
                            },
                            onManualPickFallback: {
                                openInlineZeroPermissionPicker(createNewProject: true)
                            }
                        )
                    } else if recommendationController.accessStatus == .notDetermined {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(timeBasedGreetingTitle)
                                .font(FolioFonts.chapterTitle())
                                .foregroundStyle(palette.primaryText)

                            Text("不用费心挑图排版，把喜欢的瞬间安安静静收好")
                                .font(FolioFonts.secondary())
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .padding(.top, 6)

                        RecommendationOptInBannerCard(
                            palette: palette,
                            title: "帮你从最近的照片里理一理",
                            subtitle: "自动跳过截图和模糊图，原图稳稳留在相册",
                            buttonTitle: "试试看",
                            hairline: hairline,
                            onTapAction: {
                                showRecommendationExplainerSheet = true
                            }
                        )
                        .padding(.horizontal, metrics.horizontalMargin)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(timeBasedGreetingTitle)
                                .font(FolioFonts.chapterTitle())
                                .foregroundStyle(palette.primaryText)

                            Text("挑几张喜欢的照片进来，剩下的留白和配色交给我")
                                .font(FolioFonts.secondary())
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .padding(.top, 6)
                    }

                    // Inspiration Zines: 4 everyday life scenes × 3 contrasting moods
                    ArtboardHomeGallerySection(
                        palette: palette,
                        horizontalMargin: metrics.horizontalMargin,
                        hairline: hairline,
                        onSelectPack: { pack in
                            activeArtboardPack = pack
                        }
                    )

                    // Quiet Editorial Sample Sets (3 contrasting collections)
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("更多翻阅小样")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("点开任意一组，试试不同的排版和纸感")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(.horizontal, metrics.horizontalMargin)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(Array(homeShowcaseCards.enumerated()), id: \.element.id) { idx, card in
                                    Button {
                                        FolioHaptics.selection()
                                        store.openReadOnlyDemoShowcase(kind: card.kind)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            EditorialPageSpecCardView(
                                                spec: card.coverSpec,
                                                cardWidth: cardW,
                                                monochromeAssets: card.monochromeAssets,
                                                tier: .display,
                                                isInteractive: false
                                            )

                                            HStack(alignment: .center, spacing: 6) {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(card.kind.fullTitle)
                                                        .font(.system(size: 13.5, weight: .semibold))
                                                        .foregroundStyle(palette.primaryText)
                                                        .lineLimit(1)
                                                    Text(card.kind.gallerySubtitle)
                                                        .font(.system(size: 11, weight: .regular))
                                                        .foregroundStyle(palette.secondaryText)
                                                        .lineLimit(1)
                                                }
                                                Spacer(minLength: 4)
                                                Text("小样")
                                                    .font(.system(size: 10, weight: .medium))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(palette.ghostButtonBg)
                                                    .foregroundStyle(palette.secondaryText)
                                                    .clipShape(Capsule())
                                            }
                                            .frame(width: cardW)
                                        }
                                    }
                                    .buttonStyle(FolioPhotoPressStyle())
                                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                        content
                                            .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.94)
                                            .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.85)
                                    }
                                    .id(idx)
                                    .accessibilityLabel("翻看小样：\(card.kind.fullTitle)，\(card.kind.gallerySubtitle)")
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal, showingRecommendations ? metrics.horizontalMargin : sidePad)
                            .padding(.vertical, 4)
                        }
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $activeHomeGalleryIndex)

                        // Subtle 3-dot indicator
                        HStack(spacing: 6) {
                            ForEach(0..<homeShowcaseCards.count, id: \.self) { idx in
                                let isCurrent = idx == (activeHomeGalleryIndex ?? 0)
                                Capsule()
                                    .fill(isCurrent ? palette.copperAccent : palette.border)
                                    .frame(width: isCurrent ? 18 : 6, height: 4)
                                    .animation(.easeOut(duration: 0.18), value: activeHomeGalleryIndex)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 18)
            }

            // Thumb-zone 52pt CTA + Quick Picker Entry + Discreet Privacy Reassurance
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        FolioHaptics.selection()
                        openPhotoPicker(createNewProject: true)
                    } label: {
                        Text("选照片，开始整理")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选照片，开始整理，单次最多可选 100 张")

                    Button {
                        FolioHaptics.selection()
                        openInlineZeroPermissionPicker(createNewProject: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 13.5, weight: .semibold))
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

                HStack(spacing: 14) {
                    Button {
                        FolioHaptics.selection()
                        let currentIdx = activeHomeGalleryIndex ?? 0
                        let kind = homeShowcaseCards.indices.contains(currentIdx)
                            ? homeShowcaseCards[currentIdx].kind
                            : .concreteAndSun
                        store.openReadOnlyDemoShowcase(kind: kind)
                    } label: {
                        Text("翻翻小样")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.copperAccent)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)

                    Text("·")
                        .foregroundStyle(palette.border)

                    Button {
                        FolioHaptics.selection()
                        showPrivacySheet = true
                    } label: {
                        Text("照片稳稳留在你手机里 ›")
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(palette.secondaryText)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, metrics.horizontalMargin)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(workspaceCanvasColor)
            .frame(maxWidth: metrics.contentWidth + metrics.horizontalMargin * 2)
        }
    }

    // MARK: - State ②: Corrupted Archive Safe Recovery (Preserves Disk File Untouched)

    private func corruptedArchiveRecoveryView(message: String, metrics: FolioMetrics) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "doc.badge.exclamationmark")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(palette.copperAccent)
            Text("上次的草稿暂时打不开")
                .font(FolioFonts.chapterTitle())
                .foregroundStyle(palette.primaryText)
            Text(message)
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            VStack(spacing: 10) {
                Button {
                    FolioHaptics.selection()
                    _ = store.retryLoadCorruptedArchive()
                } label: {
                    Text("重试读取")
                        .font(.system(size: 15.5, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    FolioHaptics.selection()
                    openPhotoPicker(createNewProject: true)
                } label: {
                    Text("选照片新建一组")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, metrics.horizontalMargin)
            Spacer()
        }
    }

    // MARK: - State ③: Adaptive Main Workspace

    private func mainWorkspaceView(metrics: FolioMetrics, viewportHeight: CGFloat) -> some View {
        let chromePalette = workspaceChromePalette
        let paperPalette = DarkroomPalette(isDark: currentDNA.paperTheme.isDark)

        return VStack(spacing: 0) {
            minimalTopBar(metrics: metrics, chromePalette: chromePalette)
                .frame(height: 46)
                .padding(.horizontal, metrics.horizontalMargin)

            // Quiet 3-Showcase Quick-Switch Capsules (replaces warning-style copper demo banner!)
            if store.isReadOnlyDemoSession {
                demoShowcaseQuickSwitchRow(chromePalette: chromePalette)
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 6)
            }

            // Intent-driven format switcher (推荐画刊 / 朋友圈 / 长图)
            quietFormatSegmentedRow(chromePalette: chromePalette)
                .padding(.horizontal, metrics.horizontalMargin)
                .padding(.bottom, 6)

            // Adaptive DNA badge + one-tap "换个感觉 ↻"
            if !store.snapshot.eligibleFrames.isEmpty {
                adaptiveDNAShuffleRow(chromePalette: chromePalette)
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 6)
            }

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    Group {
                        switch store.snapshot.publishMode {
                        case .momentsGrid:
                            MomentsGridView(
                                store: store,
                                palette: chromePalette,
                                metrics: metrics,
                                selectedAssetToken: $selectedAssetToken,
                                isComparingOriginal: isComparingOriginal,
                                onOpenFineTune: { token in
                                    fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                                },
                                onOpenUnselectedPool: {
                                    showUnselectedPoolSheet = true
                                },
                                onShowToast: { msg in
                                    presentToast(msg)
                                }
                            )
                        case .xiaohongshuCarousel:
                            EditorialCarouselView(
                                store: store,
                                palette: chromePalette,
                                metrics: metrics,
                                selectedAssetToken: $selectedAssetToken,
                                isComparingOriginal: isComparingOriginal,
                                onOpenFineTune: { token in
                                    fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                                },
                                onOpenUnselectedPool: {
                                    showUnselectedPoolSheet = true
                                },
                                onShowToast: { msg in
                                    presentToast(msg)
                                }
                            )
                        case .longFormZine:
                            VStack(spacing: 14) {
                                if let preflight = longPosterPreflight, preflight.exceedsHardCeiling {
                                    longPosterOverflowWarningCard(preflight: preflight, chromePalette: chromePalette)
                                        .padding(.horizontal, metrics.horizontalMargin)
                                }

                                EditorialCanvasView(
                                    store: store,
                                    palette: paperPalette,
                                    metrics: metrics,
                                    viewportHeight: viewportHeight,
                                    isComparingOriginal: isComparingOriginal,
                                    disableParallax: false,
                                    onOpenDarkroom: { token in
                                        selectedAssetToken = token
                                    },
                                    onOpenCullBasket: {
                                        showUnselectedPoolSheet = true
                                    },
                                    onScrollToToken: { token in
                                        withAnimation(.easeOut(duration: 0.25)) {
                                            scrollProxy.scrollTo(token, anchor: .center)
                                        }
                                    }
                                )
                                .padding(.vertical, 12)
                                .background(Color(hex: currentDNA.paperTheme.canvasHex))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .padding(.horizontal, 6)

                                if !store.snapshot.eligibleFrames.isEmpty {
                                    OneTapStyleStripView(
                                        store: store,
                                        palette: chromePalette,
                                        onOpenFineTune: {
                                            if let token = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken {
                                                fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                                            }
                                        }
                                    )
                                    .padding(.horizontal, metrics.horizontalMargin)
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                    .padding(.bottom, 20)
                }
                // Batch 0: Bind folio_scroll coordinateSpace so parallax works properly!
                .coordinateSpace(name: "folio_scroll")
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomThumbZoneDock(metrics: metrics, chromePalette: chromePalette)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                        .background(
                            VStack(spacing: 0) {
                                LinearGradient(
                                    colors: [workspaceCanvasColor.opacity(0), workspaceCanvasColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: 12)
                                workspaceCanvasColor
                            }
                            .ignoresSafeArea(edges: .bottom)
                        )
                }
            }
        }
    }

    // MARK: - Minimal Top Bar

    private func minimalTopBar(metrics: FolioMetrics, chromePalette: DarkroomPalette) -> some View {
        let unselectedCount = store.snapshot.culledFrames.count
        let topTitle = store.isReadOnlyDemoSession ? "返回首页" : "我的作品"

        return HStack(spacing: 8) {
            if store.isReadOnlyDemoSession {
                Button {
                    FolioHaptics.selection()
                    selectedAssetToken = nil
                    store.exitReadOnlyDemo()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text(store.projectSummaries.isEmpty ? topTitle : "回到我的作品")
                            .font(.system(size: 14.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(chromePalette.primaryText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    FolioHaptics.selection()
                    selectedAssetToken = nil
                    showProjectsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        FolioBrandMark(size: 19, color: chromePalette.brandWord)
                        Text(topTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(chromePalette.primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(chromePalette.secondaryText)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换或管理我的作品")
            }

            Spacer(minLength: 8)

            // Hold-to-compare original pill (now works genuinely across Moments, Carousel, AND Long Zine!)
            if store.snapshot.hasAnyActiveColorGrade && selectedAssetToken == nil {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isComparingOriginal ? chromePalette.copperAccent : chromePalette.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.01, maximumDistance: 30, pressing: { pressing in
                        if pressing != isComparingOriginal {
                            if pressing { FolioHaptics.selection() }
                            isComparingOriginal = pressing
                        }
                    }, perform: {})
                    .accessibilityLabel("按住对比原图")
            }

            Menu {
                Button {
                    openPhotoPicker(createNewProject: false)
                } label: {
                    Label("加照片到这组", systemImage: "photo.badge.plus")
                }

                Button {
                    openPhotoPicker(createNewProject: true)
                } label: {
                    Label("新建一组照片", systemImage: "plus.rectangle.on.folder")
                }

                Divider()

                Button {
                    showUnselectedPoolSheet = true
                } label: {
                    Label(
                        unselectedCount > 0 ? "备选照片（\(unselectedCount)）" : "备选照片",
                        systemImage: "photo.stack"
                    )
                }

                if store.snapshot.publishMode == .longFormZine {
                    Button {
                        draftStyle = store.snapshot.narrativeStyle
                        draftAnchor = store.snapshot.narrativeAnchor ?? ""
                        draftError = nil
                        showLayoutStyleSheet = true
                    } label: {
                        Label("换长图版式", systemImage: "rectangle.grid.1x2")
                    }
                }

                Divider()

                Menu("外观") {
                    ForEach(FolioThemePreference.allCases, id: \.self) { pref in
                        Button {
                            FolioHaptics.selection()
                            store.setThemePreference(pref)
                        } label: {
                            if store.snapshot.themePreference == pref {
                                Label(pref.label, systemImage: "checkmark")
                            } else {
                                Text(pref.label)
                            }
                        }
                    }
                }

                if !store.savedSceneStylePreferences.isEmpty {
                    Button {
                        store.clearSavedStylePreferences()
                    } label: {
                        Label("重置常用风格", systemImage: "arrow.counterclockwise")
                    }
                }

                Button {
                    showPrivacySheet = true
                } label: {
                    Label("隐私与安心", systemImage: "checkmark.shield")
                }

                if !store.isReadOnlyDemoSession {
                    Button {
                        store.openReadOnlyDemoShowcase(kind: .concreteAndSun)
                    } label: {
                        Label("翻翻 3 组小样", systemImage: "sparkles.rectangle.stack")
                    }
                } else {
                    Button {
                        store.exitReadOnlyDemo()
                    } label: {
                        Label("退出小样", systemImage: "xmark.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(chromePalette.primaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多选项")
        }
    }

    // MARK: - Quiet 3-Showcase Quick-Switch Capsules (Zero Warning Chrome)

    private func demoShowcaseQuickSwitchRow(chromePalette: DarkroomPalette) -> some View {
        HStack(spacing: 6) {
            ForEach(BuiltInFixtures.DemoShowcaseKind.allCases) { kind in
                let isSelected = store.activeDemoShowcaseKind == kind
                Button {
                    guard store.activeDemoShowcaseKind != kind else { return }
                    FolioHaptics.selection()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.36)) {
                        store.openReadOnlyDemoShowcase(kind: kind)
                    }
                } label: {
                    Text(kind.shortChipTitle)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? chromePalette.primaryButtonFg : chromePalette.secondaryText)
                        .padding(.horizontal, 11)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(isSelected ? chromePalette.primaryButtonBg : chromePalette.ghostButtonBg.opacity(0.65))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: - Intent-Driven Format Switcher (画刊 / 朋友圈 / 长图)

    private func quietFormatSegmentedRow(chromePalette: DarkroomPalette) -> some View {
        HStack(spacing: 4) {
            ForEach(orderedPublishModes) { mode in
                let isSelected = store.snapshot.publishMode == mode
                let label: String = switch mode {
                case .xiaohongshuCarousel:
                    "发小红书"
                case .momentsGrid:
                    "发朋友圈"
                case .longFormZine:
                    "长图"
                }
                Button {
                    guard store.snapshot.publishMode != mode else { return }
                    FolioHaptics.selection()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.86)) {
                        store.setPublishMode(mode)
                    }
                } label: {
                    Text(label)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? chromePalette.primaryText : chromePalette.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(chromePalette.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(chromePalette.border, lineWidth: hairline)
                                    )
                                    .matchedGeometryEffect(id: "quiet_mode_bg", in: modePillNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("publish_mode_\(mode.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(chromePalette.ghostButtonBg.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Adaptive DNA Badge + One-Tap "换个感觉 ↻"

    private func adaptiveDNAShuffleRow(chromePalette: DarkroomPalette) -> some View {
        let dna = currentDNA
        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text("✦")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: dna.paperTheme.accentHex))
                Text(dna.badgeTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(chromePalette.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button {
                FolioHaptics.selection()
                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.36)) {
                    let next = store.cycleAdaptiveArchetype()
                    presentToast("换了一种感觉 · \(next.archetype.displayName)")
                }
            } label: {
                HStack(spacing: 4) {
                    Text("换个感觉")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(chromePalette.copperAccent)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .background(chromePalette.copperFill)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("换个感觉，切换另一种推荐版式")
        }
    }

    // MARK: - Long Poster Preflight Overflow Warning

    private func longPosterOverflowWarningCard(
        preflight: DarkroomRenderer.LongPosterPreflight,
        chromePalette: DarkroomPalette
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(chromePalette.copperAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text("照片比较多，做成长图可能会有点糊")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(chromePalette.primaryText)
                Text("改存 \(preflight.recommendedSlideCount) 页画刊会更清楚")
                    .font(.system(size: 11.5))
                    .foregroundStyle(chromePalette.secondaryText)
            }
            Spacer(minLength: 4)
            Button("切分页") {
                FolioHaptics.selection()
                store.setPublishMode(.xiaohongshuCarousel)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(chromePalette.primaryButtonBg)
            .foregroundStyle(chromePalette.primaryButtonFg)
            .clipShape(Capsule())
        }
        .padding(12)
        .background(chromePalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(chromePalette.copperStroke, lineWidth: hairline)
        )
    }

    // MARK: - Bottom Thumb-Zone Dock

    private func bottomThumbZoneDock(metrics: FolioMetrics, chromePalette: DarkroomPalette) -> some View {
        VStack(spacing: 8) {
            if let toastMessage {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(chromePalette.emeraldText)
                    Text(toastMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(chromePalette.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(chromePalette.dockSurface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(chromePalette.border, lineWidth: hairline))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let banner = store.statusBanner, selectedAssetToken == nil, !showCompletionCard {
                HStack(spacing: 8) {
                    Text(banner)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(chromePalette.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if store.canUndo, let undoLabel = store.lastUndoActionLabel {
                        Button(undoLabel) {
                            FolioHaptics.selection()
                            _ = store.undoLastAction()
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(chromePalette.copperAccent)
                        .frame(minWidth: 44, minHeight: 36)
                    }
                    Button {
                        store.setStatusBanner(nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(chromePalette.secondaryText)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel("关闭提示")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(chromePalette.dockSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(chromePalette.border, lineWidth: hairline)
                )
            }

            if let selectedToken = selectedAssetToken {
                InPlaceTileActionDockView(
                    store: store,
                    assetToken: selectedToken,
                    palette: chromePalette,
                    onFineTune: { token in
                        fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: false)
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.18)) {
                            selectedAssetToken = nil
                        }
                    },
                    onSwapPerformed: { newToken in
                        withAnimation(.easeOut(duration: 0.22)) {
                            selectedAssetToken = newToken
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                if store.exportPermissionDenied
                    || store.exportPermissionRestrictedMessage != nil
                    || store.exportFailureMessage != nil
                {
                    inlineNotSavedFallbackCard(chromePalette: chromePalette)
                }

                if showCompletionCard,
                   let bundle = store.pendingShareBundle,
                   bundle.binding == store.currentExportBindingKey,
                   store.hasAlreadySavedCurrentExport()
                {
                    inlineSavedCompletionCard(bundle: bundle, chromePalette: chromePalette)
                }

                primaryThumbButton(chromePalette: chromePalette)

                HStack(spacing: 16) {
                    Button {
                        FolioHaptics.selection()
                        showPrivacySheet = true
                    } label: {
                        Text("照片稳稳留在你手机里 ›")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(chromePalette.secondaryText)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("privacy_zero_kb_pill")

                    Spacer(minLength: 4)

                    if !store.isReadOnlyDemoSession {
                        Button {
                            FolioHaptics.selection()
                            openPhotoPicker(createNewProject: false)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("加照片")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(chromePalette.primaryText)
                            .frame(minHeight: 32)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: metrics.contentWidth)
    }

    // MARK: - Single 52pt Solid Primary CTA (Honest Deliverable Label)

    private var primaryButtonTitle: String {
        if store.isReadOnlyDemoSession {
            return "用我的照片开始"
        }
        if store.snapshot.eligibleFrames.isEmpty {
            return store.snapshot.culledFrames.isEmpty ? "选照片" : "找回照片"
        }
        let alreadySaved = store.hasAlreadySavedCurrentExport()
        switch store.snapshot.publishMode {
        case .momentsGrid:
            let count = currentMomentsCells.count
            return alreadySaved ? "已存 \(count) 张 · 查看与分享" : "保存 \(count) 张 · 发朋友圈"
        case .xiaohongshuCarousel:
            let slides = currentCarouselSlides
            if slides.count == 1, let first = slides.first, first.kind == .triptychPlate {
                let plateName = first.frames.count == 2 ? "双联展板" : "三联展板"
                return alreadySaved ? "已存 1 张\(plateName) · 查看与分享" : "保存 1 张\(plateName)"
            }
            let suffix = currentDNA.archetype == .cinemaDarkroom ? "页电影画刊" : "页画刊"
            return alreadySaved ? "已存 \(slides.count) \(suffix) · 查看与分享" : "保存 \(slides.count) \(suffix)"
        case .longFormZine:
            if let preflight = longPosterPreflight, preflight.exceedsHardCeiling {
                return "长图过长 · 改存 \(preflight.recommendedSlideCount) 页画刊"
            }
            return alreadySaved ? "已存 1 张长图 · 查看与分享" : "保存 1 张长图"
        }
    }

    private func primaryThumbButton(chromePalette: DarkroomPalette) -> some View {
        let alreadySaved = !store.isReadOnlyDemoSession && store.hasAlreadySavedCurrentExport()
        return Button {
            handlePrimaryButtonTap()
        } label: {
            HStack(spacing: 7) {
                if isSavingExport {
                    ProgressView()
                        .controlSize(.small)
                        .tint(chromePalette.primaryButtonFg)
                } else if alreadySaved {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(isSavingExport ? exportProgressMessage : primaryButtonTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(alreadySaved ? chromePalette.emeraldFill : chromePalette.primaryButtonBg)
            .foregroundStyle(alreadySaved ? chromePalette.emeraldText : chromePalette.primaryButtonFg)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(alreadySaved ? chromePalette.emeraldStroke : Color.clear, lineWidth: 1.0)
            )
        }
        .buttonStyle(.plain)
        .disabled(isSavingExport)
        .accessibilityLabel(primaryButtonTitle)
    }

    private func handlePrimaryButtonTap() {
        if Date() < importReturnGuardUntil {
            return
        }
        if store.isReadOnlyDemoSession {
            FolioHaptics.selection()
            openPhotoPicker(createNewProject: true)
            return
        }
        if store.snapshot.eligibleFrames.isEmpty {
            FolioHaptics.selection()
            if store.snapshot.culledFrames.isEmpty {
                openPhotoPicker(createNewProject: false)
            } else {
                showUnselectedPoolSheet = true
            }
            return
        }
        // Long poster exceeds hard 24000px ceiling -> switch cleanly to paginated carousel instead of throwing
        if store.snapshot.publishMode == .longFormZine,
           let preflight = longPosterPreflight,
           preflight.exceedsHardCeiling
        {
            FolioHaptics.selection()
            store.setPublishMode(.xiaohongshuCarousel)
            presentToast("改成了 \(preflight.recommendedSlideCount) 页画刊，会更清楚")
            return
        }
        if store.hasAlreadySavedCurrentExport(), store.validatedShareableFileURLs() != nil {
            FolioHaptics.selection()
            withAnimation(.easeOut(duration: 0.2)) {
                showCompletionCard.toggle()
            }
            return
        }
        triggerDirectSaveForCurrentMode(forceRepeatWrite: false)
    }

    // MARK: - Inline Confirmed Save Completion Card

    private func inlineSavedCompletionCard(bundle: RenderedExportBundle, chromePalette: DarkroomPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(chromePalette.emeraldText)
                    Text("已存进相册 · \(bundle.itemCount) \(bundle.unitLabel)，可以直接去发啦")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(chromePalette.primaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("收起") {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showCompletionCard = false
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(chromePalette.secondaryText)
                .frame(minWidth: 40, minHeight: 32)
            }

            if bundle.previewThumbURLs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(bundle.previewThumbURLs.enumerated()), id: \.offset) { idx, url in
                            ZStack(alignment: .topLeading) {
                                if let cg = LocalAssetStore.downsampleImage(at: url, maxPixelSize: 120) {
                                    Image(uiImage: UIImage(cgImage: cg))
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 42, height: 42)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                }
                                Text("\(idx + 1)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.black.opacity(0.62))
                                    .foregroundStyle(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .padding(2)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(currentPreparedCaption)
                    .font(.system(size: 12.5))
                    .foregroundStyle(chromePalette.bodyText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button {
                        FolioHaptics.selection()
                        // Double-verify ownership & on-disk file existence right before sharing
                        if let verifiedURLs = store.validatedShareableFileURLs() {
                            sharePayload = SharePayloadItem(fileURLs: verifiedURLs)
                        } else {
                            presentToast("文件已过期，请重新生成")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("分享")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(chromePalette.primaryButtonBg)
                        .foregroundStyle(chromePalette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIPasteboard.general.string = currentPreparedCaption
                        FolioHaptics.lightImpact()
                        copiedCaptionRecently = true
                        presentToast("配文复制好啦")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedCaptionRecently ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                            Text(copiedCaptionRecently ? "已复制" : "复制配文")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 42)
                        .background(copiedCaptionRecently ? chromePalette.emeraldFill : chromePalette.ghostButtonBg)
                        .foregroundStyle(copiedCaptionRecently ? chromePalette.emeraldText : chromePalette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if store.snapshot.publishMode != .xiaohongshuCarousel {
                        Button("换一句") {
                            FolioHaptics.selection()
                            copyStyleIndex = (copyStyleIndex + 1) % MomentsCopyStyle.allCases.count
                            copiedCaptionRecently = false
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(chromePalette.copperAccent)
                        .frame(minWidth: 44, minHeight: 42)
                    }
                }
            }

            HStack {
                Text("打开微信或小红书，按顺序选刚存好的图")
                    .font(.system(size: 11.5))
                    .foregroundStyle(chromePalette.secondaryText)
                Spacer()
                Button("再存一份") {
                    triggerDirectSaveForCurrentMode(forceRepeatWrite: true)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(chromePalette.secondaryText)
            }
        }
        .padding(14)
        .background(chromePalette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(chromePalette.emeraldStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Inline Permission-Denied / Failure Fallback Card (Strictly Guarded Against Stale Cross-Project Sharing!)

    private func inlineNotSavedFallbackCard(chromePalette: DarkroomPalette) -> some View {
        let verifiedURLs = store.validatedShareableFileURLs()
        let pendingBundle = (store.pendingShareBundle?.binding == store.currentExportBindingKey) ? store.pendingShareBundle : nil

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(chromePalette.copperAccent)
                Text("未存到系统相册")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(chromePalette.primaryText)
                Spacer()
                Button {
                    store.invalidateTransientExportState()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(chromePalette.secondaryText)
                        .frame(width: 32, height: 32)
                }
            }

            Text(
                store.exportPermissionRestrictedMessage
                    ?? store.exportFailureMessage
                    ?? "还没打开「存到相册」权限，图片已经做好了，可以直接发给朋友，或去设置开启权限。"
            )
            .font(.system(size: 12))
            .foregroundStyle(chromePalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                // CRITICAL ANTI-CROSS-CONTAMINATION GUARD:
                // Only offer "直接分享成片" when THIS exact export task succeeded and its files exist on disk!
                if let verifiedURLs, let bundle = pendingBundle {
                    Button {
                        FolioHaptics.selection()
                        if let rechecked = store.validatedShareableFileURLs() {
                            sharePayload = SharePayloadItem(fileURLs: rechecked)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.up")
                            Text("直接分享成片（\(bundle.itemCount) \(bundle.unitLabel)）")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(chromePalette.primaryButtonBg)
                        .foregroundStyle(chromePalette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if store.exportPermissionDenied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Text("去设置开启")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(chromePalette.ghostButtonBg)
                            .foregroundStyle(chromePalette.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(chromePalette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(chromePalette.copperStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Simplified Layer 3 Long-Form Layout Picker Sheet

    private var simplifiedLayoutStyleSheet: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    Text("选一种长图排布（已固定的照片永远保留）")
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(NarrativeStyle.allCases, id: \.self) { style in
                            let selected = draftStyle == style
                            Button {
                                FolioHaptics.selection()
                                draftStyle = style
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(style.displayName)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                    Text(style.layoutHint)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(selected ? palette.copperFill : palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(selected ? palette.copperAccent : palette.border, lineWidth: selected ? 1.2 : hairline)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    TextField("标题（选填，不填按拍摄时间命名）", text: $draftAnchor)
                        .font(.system(size: 14))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )

                    if let draftError {
                        Text(draftError)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.dangerText)
                    }

                    Spacer()

                    Button {
                        applyLayoutStyleSelection()
                    } label: {
                        Text("应用版式")
                            .font(FolioFonts.action())
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isRelayoutRunning)
                }
                .padding(18)
            }
            .navigationTitle("换长图版式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showLayoutStyleSheet = false }
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
    }

    // MARK: - Busy Overlay

    private var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .tint(Color(hex: "#F4F2ED"))
                Text(
                    isSavingExport
                        ? exportProgressMessage
                        : (store.busyMessage ?? "正在挑出最清楚的几张…")
                )
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Color(hex: "#F4F2ED"))
                .multilineTextAlignment(.center)

                if store.isBusy && !isSavingExport {
                    Button("取消") {
                        FolioHaptics.selection()
                        photoLoadTask?.cancel()
                        photoLoadTask = nil
                        store.cancelOngoingImport()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#F6C383"))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(Color(hex: "#16171B"))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
            )
        }
    }

    // MARK: - Actions: Direct Save Pipeline (Task-Bound, Paper-DNA-Decoupled, Zero Cross-Contamination)

    private func openPhotoPicker(createNewProject: Bool) {
        pendingImportCreatesNewProject = createNewProject
        showPhotoPicker = true
    }

    private func openInlineZeroPermissionPicker(createNewProject: Bool) {
        pendingImportCreatesNewProject = createNewProject
        showInlinePickerSheet = true
    }

    private func triggerRecommendationImport(_ card: RecommendedAlbumCard) {
        recommendationImportTask?.cancel()
        recommendationImportTask = Task {
            let ok = await recommendationController.openOrImportRecommendation(card, into: store)
            if ok {
                importReturnGuardUntil = Date().addingTimeInterval(0.40)
                selectedAssetToken = nil
                FolioHaptics.notifySuccess()
            }
        }
    }

    private func triggerDirectSaveForCurrentMode(forceRepeatWrite: Bool) {
        guard !isSavingExport, !store.snapshot.eligibleFrames.isEmpty else { return }
        if !forceRepeatWrite && store.hasAlreadySavedCurrentExport() && store.validatedShareableFileURLs() != nil {
            showCompletionCard = true
            return
        }

        // Immediately clear any prior project's pending share bundle & errors!
        let (taskID, binding) = store.beginExportTask()
        isSavingExport = true
        showCompletionCard = false

        let mode = store.snapshot.publishMode
        let snap = store.snapshot
        let dna = snap.computedStyleDNA()
        let paper = dna.paperTheme

        switch mode {
        case .momentsGrid:
            let cells = snap.plannedMomentsCells()
            exportProgressMessage = "正在生成 \(cells.count) 张成片…"
            let mono = snap.monochromeAssets
            Task.detached(priority: .userInitiated) {
                do {
                    let result = try DarkroomRenderer.shared.exportMomentsGridBatch(
                        cells: cells,
                        monochromeAssets: mono,
                        isDarkTheme: paper.isDark,
                        paperTheme: paper,
                        preserveNaturalAspectForSingle: cells.count == 1
                    )
                    let bundle = RenderedExportBundle(
                        id: taskID,
                        binding: binding,
                        fileURLs: result.allFileURLs,
                        previewThumbURLs: result.allFileURLs,
                        itemCount: result.tiles.count,
                        unitLabel: "张"
                    )
                    await MainActor.run {
                        self.handleRenderedBundle(bundle, taskID: taskID)
                    }
                } catch {
                    await MainActor.run {
                        self.isSavingExport = false
                        self.store.recordExportFailure(forTaskID: taskID, message: error.localizedDescription, clearPendingBundle: true)
                        FolioHaptics.notifyError()
                    }
                }
            }

        case .xiaohongshuCarousel:
            let slides = snap.plannedCarouselSlides()
            let isTriptych = slides.count == 1 && slides.first?.kind == .triptychPlate
            exportProgressMessage = isTriptych ? "正在生成展板成片…" : "正在生成 \(slides.count) 页画刊…"
            let mono = snap.monochromeAssets
            Task.detached(priority: .userInitiated) {
                do {
                    let result = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
                        slides: slides,
                        monochromeAssets: mono,
                        isDarkTheme: paper.isDark,
                        styleDNA: dna
                    )
                    let unit = isTriptych ? "张展板" : "页"
                    let bundle = RenderedExportBundle(
                        id: taskID,
                        binding: binding,
                        fileURLs: result.allFileURLs,
                        previewThumbURLs: result.allFileURLs,
                        itemCount: result.slides.count,
                        unitLabel: unit
                    )
                    await MainActor.run {
                        self.handleRenderedBundle(bundle, taskID: taskID)
                    }
                } catch {
                    await MainActor.run {
                        self.isSavingExport = false
                        self.store.recordExportFailure(forTaskID: taskID, message: error.localizedDescription, clearPendingBundle: true)
                        FolioHaptics.notifyError()
                    }
                }
            }

        case .longFormZine:
            exportProgressMessage = "正在生成成品长图…"
            let plan = DarkroomRenderer.PrintPlan.build(
                from: snap,
                isDarkTheme: paper.isDark,
                paperTheme: paper
            )
            let heroProps = snap.components[snap.rootComponentId]?.props ?? [:]
            let config = DarkroomRenderer.ExportConfiguration(
                title: heroProps["title"]?.stringValue ?? snap.title,
                subtitle: "",
                issueLabel: plan.issueLabel,
                editorialNote: "",
                paletteHexes: snap.palette,
                frames: snap.frames,
                isDarkTheme: paper.isDark,
                printPlan: plan
            )
            Task.detached(priority: .userInitiated) {
                do {
                    let result = try DarkroomRenderer.shared.exportEditorialPoster2048(config: config)
                    let bundle = RenderedExportBundle(
                        id: taskID,
                        binding: binding,
                        fileURLs: [result.fileURL],
                        previewThumbURLs: [result.fileURL],
                        itemCount: 1,
                        unitLabel: "张长图"
                    )
                    await MainActor.run {
                        self.handleRenderedBundle(bundle, taskID: taskID)
                    }
                } catch {
                    await MainActor.run {
                        self.isSavingExport = false
                        self.store.recordExportFailure(forTaskID: taskID, message: error.localizedDescription, clearPendingBundle: true)
                        FolioHaptics.notifyError()
                    }
                }
            }
        }
    }

    /// Validates task ownership and on-disk existence before committing to Photos library.
    private func handleRenderedBundle(_ bundle: RenderedExportBundle, taskID: UUID) {
        guard store.acceptRenderedExportBundle(bundle, forTaskID: taskID) else {
            // User switched project / mode / revision while rendering: discard silently
            isSavingExport = false
            return
        }
        exportProgressMessage = "正在存入系统相册…"

        BatchPhotoKitSaver.save(
            fileURLs: bundle.fileURLs,
            onDenied: {
                isSavingExport = false
                store.recordExportPermissionOutcome(forTaskID: taskID, denied: true, restrictedMessage: nil)
                showCompletionCard = false
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                isSavingExport = false
                store.recordExportPermissionOutcome(forTaskID: taskID, denied: false, restrictedMessage: msg)
                showCompletionCard = false
                FolioHaptics.notifyError()
            },
            onComplete: { res in
                isSavingExport = false
                guard store.activeExportTaskID == taskID,
                      bundle.binding == store.currentExportBindingKey
                else {
                    return
                }
                switch res {
                case .success(let savedCount):
                    store.markExportSavedToPhotos(
                        mode: bundle.mode,
                        fileURLs: bundle.fileURLs,
                        count: savedCount,
                        expectedBinding: bundle.binding
                    )
                    copiedCaptionRecently = false
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        showCompletionCard = true
                    }
                    FolioHaptics.notifySuccess()
                case .failure(let err):
                    store.recordExportFailure(forTaskID: taskID, message: err.localizedDescription, clearPendingBundle: false)
                    showCompletionCard = false
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    // MARK: - Streaming Photo Picker Loader (Fast First-Frame <=0.5s, Bounded Concurrency <=2, Epoch-Safe)

    private func startManualPhotoImport(_ items: [PhotosPickerItem], createNewProject: Bool) {
        let capped = Array(items.prefix(SurfaceStore.maxBatchImportCount))
        guard !capped.isEmpty else { return }

        // Passive read-only check of existing Photos permission — NEVER triggers a new permission prompt!
        let authStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let canFastProbeLocalLibrary = (authStatus == .authorized || authStatus == .limited)

        let sources: [StreamingImportItemSource] = capped.enumerated().map { idx, item in
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let fastPreview: (@Sendable () async -> CGImage?)? = {
                guard canFastProbeLocalLibrary,
                      let localId = item.itemIdentifier,
                      !localId.isEmpty
                else {
                    return nil
                }
                return {
                    await Self.fetchFastLocalPreview384(localIdentifier: localId)
                }
            }()
            return StreamingImportItemSource(
                originalIndex: idx,
                fileExtension: ext,
                loadData: {
                    (try? await item.loadTransferable(type: Data.self))
                },
                loadFastLocalPreview: fastPreview
            )
        }

        photoLoadTask?.cancel()
        let task = store.startStreamingImport(
            sources: sources,
            createNewProject: createNewProject
        )
        let startedEpoch = store.currentImportEpoch
        photoLoadTask = Task {
            await task.value
            await MainActor.run {
                guard store.currentImportEpoch == startedEpoch else { return }
                importReturnGuardUntil = Date().addingTimeInterval(0.40)
                selectedAssetToken = nil
            }
        }
    }

    /// Passive fast-path 384px local thumbnail fetch using existing read permission only (no iCloud network, no prompt).
    private static func fetchFastLocalPreview384(localIdentifier: String) async -> CGImage? {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = assets.firstObject else { return nil }

        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        options.isSynchronous = false

        return await withCheckedContinuation { continuation in
            let resumeLock = NSLock()
            var resumed = false
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 384, height: 384),
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil
                let isCloud = (info?[PHImageResultIsInCloudKey] as? Bool) ?? false
                let cg = image?.cgImage

                if isDegraded && cg == nil && !isCancelled && !hasError && !isCloud {
                    return
                }

                resumeLock.lock()
                defer { resumeLock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: (isCancelled || hasError) ? nil : cg)
            }
        }
    }

    // MARK: - Long-Form Layout Apply

    private func applyLayoutStyleSelection() {
        guard !isRelayoutRunning else { return }
        draftError = nil
        let trimmedAnchor = draftAnchor.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAnchor.isEmpty {
            let errs = PrivacyFirewall.validateSensitiveText(trimmedAnchor, fieldLabel: "narrativeAnchor", maxLength: 64)
            if !errs.isEmpty {
                draftError = "标题限 64 字以内，且不能包含手机号、邮箱、链接或坐标"
                FolioHaptics.notifyError()
                return
            }
        }

        let effectivePrompt = draftStyle.relayoutKeyword
        let eligibleCount = store.snapshot.eligibleFrames.count
        if store.serverConnected && eligibleCount > 0 && eligibleCount <= 60 && !store.hasValidSessionConsent(editorialGoal: effectivePrompt) {
            showLayoutStyleSheet = false
            pendingRemotePromptForAudit = effectivePrompt
            pendingRemoteAnchorForAudit = (trimmedAnchor != (store.snapshot.narrativeAnchor ?? "")) ? trimmedAnchor : nil
            showPrivacySheet = true
            return
        }

        if trimmedAnchor != (store.snapshot.narrativeAnchor ?? "") {
            _ = store.setNarrativeAnchor(trimmedAnchor.isEmpty ? nil : trimmedAnchor)
        }

        if store.serverConnected && eligibleCount > 0 && eligibleCount <= 60 {
            showLayoutStyleSheet = false
            executeApprovedRemoteRelayout(prompt: effectivePrompt)
        } else {
            let res = store.performOfflineRelayout(prompt: effectivePrompt, preserveLockedCover: true)
            if res.committed {
                FolioHaptics.selection()
                showLayoutStyleSheet = false
            } else {
                draftError = store.statusBanner ?? "切换版式失败"
                FolioHaptics.notifyError()
            }
        }
    }

    private func executeApprovedRemoteRelayout(prompt: String) {
        guard !isRelayoutRunning else { return }
        let eligibleCount = store.snapshot.eligibleFrames.count
        guard eligibleCount > 0 && eligibleCount <= 60 else {
            store.setOutboundState(.blocked(reasons: ["INVALID_FRAMES_COUNT"]))
            _ = store.performOfflineRelayout(prompt: prompt, preserveLockedCover: true)
            return
        }
        let baseRevision = store.currentProjectRevision
        let isRelayoutAction = store.hasActiveVerifiedRemoteSessionForCurrentHost
        let actionId = isRelayoutAction ? "relayout_narrative" : "curate_stream"
        guard let grant = store.activeConsentGrant,
              store.hasValidSessionConsent(editorialGoal: prompt, actionId: actionId)
        else {
            store.setOutboundState(.blocked(reasons: ["CONSENT_DIGEST_MISMATCH"]))
            return
        }

        isRelayoutRunning = true
        let baseURL = store.snapshot.serverBaseURL
        let host = store.normalizedServerHost
        store.setOutboundState(.sending(host: host))

        Task {
            defer { isRelayoutRunning = false }
            do {
                var runId = store.hasActiveVerifiedRemoteSessionForCurrentHost ? store.verifiedRemoteRunId : nil
                var totalSentBytes = 0

                if runId == nil {
                    let payload = store.buildOutboundPrivacyPayload(editorialGoal: prompt, confirmedOverride: true)
                    let streamRes = try await agUiClient.streamCurateRun(
                        baseURLString: baseURL,
                        payload: payload,
                        consentGrant: grant,
                        requireConsentGrant: true
                    )
                    totalSentBytes += streamRes.audit.structuredPayloadBytes
                    let applied = store.applyEventBatchAtomically(
                        streamRes.events,
                        recordUndo: true,
                        persistAfter: true,
                        expectedRevision: baseRevision
                    )
                    guard applied.committed else {
                        store.setOutboundState(.blocked(reasons: applied.errors))
                        FolioHaptics.notifyError()
                        return
                    }
                    runId = streamRes.runId ?? store.snapshot.activeRunId
                    store.markVerifiedRemoteSession(runId: runId, host: host)
                    store.setOutboundState(.serverConfirmed(host: host, sentBytes: totalSentBytes, frameCount: eligibleCount, at: Date()))
                }

                if let runId {
                    let nextExpectedRevision = store.currentProjectRevision
                    let actionResult = try await agUiClient.sendRelayoutActionWithMetrics(
                        baseURLString: baseURL,
                        runId: runId,
                        threadId: store.snapshot.threadId,
                        surfaceId: store.snapshot.surfaceId,
                        prompt: prompt,
                        userConfirmed: true
                    )
                    totalSentBytes += actionResult.sentBytes
                    let res = store.applyEventBatchAtomically(
                        actionResult.events,
                        recordUndo: true,
                        persistAfter: true,
                        expectedRevision: nextExpectedRevision
                    )
                    if res.committed {
                        store.setOutboundState(.serverConfirmed(
                            host: host,
                            sentBytes: totalSentBytes,
                            frameCount: eligibleCount,
                            at: Date()
                        ))
                        store.setStatusBanner("已通过 \(host) 完成重排 · 已保护固定照片")
                        FolioHaptics.notifySuccess()
                        return
                    } else {
                        store.setOutboundState(.blocked(reasons: res.errors))
                        FolioHaptics.notifyError()
                        return
                    }
                }
            } catch let error as AgUiClient.ClientError {
                switch error {
                case .privacyFirewallBlocked(let errs):
                    store.setOutboundState(.blocked(reasons: errs))
                default:
                    store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                }
                store.setStatusBanner("远端服务未响应，原作品保持不变")
                FolioHaptics.notifyError()
            } catch {
                store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                store.setStatusBanner("远端请求未完成，原作品保持不变")
                FolioHaptics.notifyError()
            }
        }
    }

    // MARK: - Launch Arguments (For 1:1 Simulator Visual QA across All Required Screens)

    private func applyLaunchOverridesIfPresent() {
        let args = ProcessInfo.processInfo.arguments
        for arg in args {
            if arg == "--folio-landing=1" {
                if store.isReadOnlyDemoSession {
                    store.exitReadOnlyDemo()
                }
            } else if arg == "--folio-showcase=concrete" {
                store.openReadOnlyDemoShowcase(kind: .concreteAndSun)
            } else if arg == "--folio-showcase=cinema" {
                store.openReadOnlyDemoShowcase(kind: .rainyNightCinema)
            } else if arg == "--folio-showcase=kyoto" {
                store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
            } else if arg == "--folio-demo=1" {
                store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
            } else if arg == "--folio-mode=moments" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                store.setPublishMode(.momentsGrid)
            } else if arg == "--folio-mode=carousel" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                store.setPublishMode(.xiaohongshuCarousel)
            } else if arg == "--folio-mode=zine" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                store.setPublishMode(.longFormZine)
            } else if arg == "--folio-theme=dark" {
                store.setThemePreference(.dark)
            } else if arg == "--folio-theme=light" {
                store.setThemePreference(.light)
            } else if arg == "--folio-select-slot=0" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                if let firstToken = store.snapshot.plannedMomentsCells().first?.frame.assetToken {
                    selectedAssetToken = firstToken
                }
            } else if arg == "--folio-open-projects=1" {
                showProjectsSheet = true
            } else if arg == "--folio-sheet=cull" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                showUnselectedPoolSheet = true
            } else if arg == "--folio-sheet=privacy" {
                showPrivacySheet = true
            } else if arg.hasPrefix("--folio-artboard=") {
                let targetId = String(arg.dropFirst("--folio-artboard=".count))
                let packs = ArtboardShowcaseStore.shared.packs
                if let matched = packs.first(where: { $0.id == targetId }) ?? packs.first {
                    activeArtboardPack = matched
                }
            } else if arg == "--folio-open-darkroom=1" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                if let token = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken {
                    fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                }
            }
        }
    }

    private func presentToast(_ message: String) {
        toastDismissTask?.cancel()
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
    }
}

// MARK: - Shared PhotoKit Add-Only Batch Save Helper (Monotonic +1s CreationDate Ordering)

@MainActor
private enum BatchPhotoKitSaver {
    static func save(
        fileURLs: [URL],
        onDenied: @escaping () -> Void,
        onRestricted: @escaping (String) -> Void,
        onComplete: @escaping (Result<Int, Error>) -> Void
    ) {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            writeBatch(fileURLs: fileURLs, onComplete: onComplete)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { next in
                Task { @MainActor in
                    if next == .authorized || next == .limited {
                        writeBatch(fileURLs: fileURLs, onComplete: onComplete)
                    } else if next == .restricted {
                        onRestricted("系统限制写入相册，可直接点下方「分享」保存或发给朋友。")
                    } else {
                        onDenied()
                    }
                }
            }
        case .denied:
            onDenied()
        case .restricted:
            onRestricted("系统限制写入相册，可直接点下方「分享」保存或发给朋友。")
        @unknown default:
            onComplete(.failure(NSError(domain: "FolioZero", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "当前无法写入相册，可直接点下方「分享」。",
            ])))
        }
    }

    private static func writeBatch(fileURLs: [URL], onComplete: @escaping (Result<Int, Error>) -> Void) {
        let baseDate = Date()
        var createdLocalIds: [String] = []
        PHPhotoLibrary.shared().performChanges({
            for (idx, url) in fileURLs.enumerated() {
                let req = PHAssetCreationRequest.forAsset()
                // Increment creationDate by +1s per slide/tile so Photos Recents keeps exact 1 -> N reading order
                req.creationDate = baseDate.addingTimeInterval(Double(idx))
                req.addResource(with: .photo, fileURL: url, options: nil)
                if let placeholderId = req.placeholderForCreatedAsset?.localIdentifier {
                    createdLocalIds.append(placeholderId)
                }
            }
        }) { success, error in
            Task { @MainActor in
                if success {
                    // Record self-exported localIdentifiers so exported grids/posters are NEVER re-recommended back!
                    SelfExportLedger.shared.recordExportedAssetIdentifiers(createdLocalIds)
                    onComplete(.success(fileURLs.count))
                } else {
                    onComplete(.failure(error ?? NSError(domain: "FolioZero", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "写入系统相册失败，请重试或改用直接分享。",
                    ])))
                }
            }
        }
    }
}

// MARK: - Lightweight Interactive First-Frame Streaming Preview Overlay

private struct StreamingImportPreviewOverlay: View {
    let preview: StreamingImportPreviewState
    let palette: DarkroomPalette
    let onRequestEvictedImage: (Int) -> Void
    let onCancel: () -> Void

    @State private var activeSlotIndex: Int?
    @State private var inspectedSlotIndex: Int?
    @State private var hasAutoFocusedFirstArrived: Bool = false

    private var focusedIndex: Int {
        if let active = activeSlotIndex, active >= 0, active < preview.slots.count {
            return active
        }
        if let first = preview.firstArrivedIndex, first >= 0, first < preview.slots.count {
            return first
        }
        return 0
    }

    var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            VStack(spacing: 14) {
                // Header: Live counter ("已读 x/N · 已分析 y/M") + always-responsive Cancel button
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(palette.copperAccent)
                            Text(preview.progressCounterText)
                                .font(.system(size: 14, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                        }
                        Text(preview.phase == .analyzing || preview.phase == .finalizing
                            ? "正在挑出最清楚的几张，完成后自动排版"
                            : "已可滑动和点开查看，原作品不会被覆盖")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Button("取消") {
                        onCancel()
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                    .accessibilityLabel("取消导入")
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

                // Swipeable interactive preview stage (shows first real 384px photo immediately)
                GeometryReader { geo in
                    let cardWidth = min(geo.size.width - 44, 348)
                    let cardHeight = min(geo.size.height - 16, cardWidth * 1.25)
                    let sidePad = max(20, (geo.size.width - cardWidth) * 0.5)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(preview.slots) { slot in
                                previewSlotCard(slot: slot, width: cardWidth, height: cardHeight)
                                    .id(slot.index)
                                    .onAppear {
                                        if slot.previewImage == nil && slot.registeredToken != nil {
                                            onRequestEvictedImage(slot.index)
                                        }
                                    }
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, sidePad)
                        .padding(.vertical, 6)
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $activeSlotIndex)
                }

                // Bottom slot filmstrip strip for quick tapping in original picker order
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(preview.slots) { slot in
                            let isCurrent = slot.index == focusedIndex
                            Button {
                                activeSlotIndex = slot.index
                            } label: {
                                ZStack {
                                    if let cg = slot.previewImage {
                                        Image(uiImage: UIImage(cgImage: cg))
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Rectangle()
                                            .fill(palette.surface)
                                            .overlay(
                                                Text("\(slot.index + 1)")
                                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                    .foregroundStyle(palette.secondaryText)
                                            )
                                    }
                                }
                                .frame(width: 48, height: 48)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isCurrent ? palette.copperAccent : palette.border, lineWidth: isCurrent ? 2 : 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .frame(height: 54)
                .padding(.bottom, 16)
            }

            // Lightweight tap-to-inspect lightbox
            if let inspectIdx = inspectedSlotIndex,
               inspectIdx >= 0, inspectIdx < preview.slots.count,
               let cg = preview.slots[inspectIdx].previewImage
            {
                ZStack(alignment: .topTrailing) {
                    Color.black.opacity(0.92)
                        .ignoresSafeArea()
                        .onTapGesture { inspectedSlotIndex = nil }

                    Image(uiImage: UIImage(cgImage: cg))
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(18)
                        .onTapGesture { inspectedSlotIndex = nil }

                    Button {
                        inspectedSlotIndex = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(Color.white.opacity(0.88))
                            .padding(20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onChange(of: preview.firstArrivedIndex) { _, newFirst in
            if !hasAutoFocusedFirstArrived, let idx = newFirst {
                hasAutoFocusedFirstArrived = true
                activeSlotIndex = idx
            }
        }
    }

    private func previewSlotCard(slot: StreamingPreviewSlot, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let cg = slot.previewImage {
                Image(uiImage: UIImage(cgImage: cg))
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        inspectedSlotIndex = slot.index
                    }
            } else {
                VStack(spacing: 10) {
                    if slot.failed {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(palette.secondaryText)
                        Text("第 \(slot.index + 1) 张无法读取")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.secondaryText)
                    } else {
                        ProgressView()
                            .tint(palette.copperAccent)
                        Text("正在读取第 \(slot.index + 1) 张…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .frame(width: width, height: height)
                .background(palette.surface)
            }

            HStack(spacing: 6) {
                Text(String(format: "%02d / %02d", slot.index + 1, preview.totalCount))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.white)
                if slot.deduplicated {
                    Text("已存在")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color(hex: "#F6C383"))
                } else if slot.previewImage != nil {
                    Text("点开查看")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.8))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.55))
            .clipShape(Capsule())
            .padding(12)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
    }
}
#endif
