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

/// Real rendered export bundle backing direct save, inline completion card, and permission-denied System Share Sheet.
private struct RenderedExportBundle: Identifiable, Equatable {
    let id: UUID = UUID()
    let mode: PublishMode
    let fileURLs: [URL]
    let previewThumbURLs: [URL]
    let itemCount: Int
    let unitLabel: String // "张" or "页"
    let projectRevision: UInt64
}

/// Wrapper for presenting the real UIActivityViewController share sheet bound to exported files.
private struct SharePayloadItem: Identifiable {
    let id = UUID()
    let fileURLs: [URL]
}

/// FolioZero V1.0 Wave 2 Root View.
/// Streamlined 3-step zero-brain-overhead workflow:
/// 1. Empty Landing / Read-Only Demo -> 52pt thumb-zone CTA to pick up to 100 photos (0 full-library read permission, 0 launch network).
/// 2. Clean 1–9 Adaptive Grid / 3:4 Carousel / Long Zine + 5 live-thumbnail one-tap styles + in-place bottom swap drawer.
/// 3. Direct 52pt thumb-zone Save -> real Photos confirmation haptic -> inline completion card with Share + Copy Caption + order thumbs,
///    plus genuine system ShareSheet fallback when Photos Add-Only permission is denied.
public struct FolioZeroRootView: View {
    @StateObject private var store: SurfaceStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Namespace private var modePillNamespace

    // Photo picker & streaming import state (up to 100 photos, cancellable)
    @State private var showPhotoPicker: Bool = false
    @State private var pendingImportCreatesNewProject: Bool = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var photoLoadTask: Task<Void, Never>?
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

    // Direct Save / Completion / Permission-Denied Share state (Codex #9 & #10)
    @State private var isSavingExport: Bool = false
    @State private var exportProgressMessage: String = "正在生成成片…"
    @State private var latestExportBundle: RenderedExportBundle?
    @State private var showCompletionCard: Bool = false
    @State private var photoPermissionDeniedState: Bool = false
    @State private var photoPermissionRestrictedMessage: String?
    @State private var saveFailureMessage: String?
    @State private var sharePayload: SharePayloadItem?
    @State private var copyStyleIndex: Int = 0
    @State private var copiedCaptionRecently: Bool = false

    // Quiet auto-dismissing toast
    @State private var toastMessage: String?
    @State private var toastDismissTask: Task<Void, Never>?

    private let agUiClient = AgUiClient()

    public init(store: SurfaceStore? = nil) {
        _store = StateObject(wrappedValue: store ?? SurfaceStore.forAppLaunch())
    }

    private var resolvedIsDark: Bool {
        switch store.snapshot.themePreference {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    private var preferredScheme: ColorScheme? {
        switch store.snapshot.themePreference {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    private var palette: DarkroomPalette {
        DarkroomPalette(isDark: resolvedIsDark)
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
                frames: currentMomentsCells.map(\.frame),
                localMetadata: store.snapshot.frameLocalMetadata,
                isBuiltInDemo: store.snapshot.isBuiltInDemo
            )
        }
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let metrics = FolioMetrics(containerWidth: rootGeo.size.width)

            ZStack(alignment: .bottom) {
                palette.canvas.ignoresSafeArea()

                if let corruptMsg = store.corruptedArchiveError {
                    corruptedArchiveRecoveryView(message: corruptMsg, metrics: metrics)
                } else if store.isViewingEmptyLanding {
                    emptyLandingView(metrics: metrics)
                } else {
                    mainWorkspaceView(metrics: metrics, viewportHeight: rootGeo.size.height)
                }

                if store.isBusy || isSavingExport {
                    busyOverlay
                }
            }
        }
        .preferredColorScheme(preferredScheme)
        .onAppear {
            applyLaunchOverridesIfPresent()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && photoPermissionDeniedState {
                let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
                if status == .authorized || status == .limited {
                    photoPermissionDeniedState = false
                    photoPermissionRestrictedMessage = nil
                }
            }
        }
        .onChange(of: store.currentProjectRevision) { _, _ in
            // Invalidate transient save banners when content changes
            showCompletionCard = false
            photoPermissionDeniedState = false
            saveFailureMessage = nil
            copiedCaptionRecently = false
        }
        .onChange(of: store.snapshot.publishMode) { _, _ in
            selectedAssetToken = nil
            showCompletionCard = false
            photoPermissionDeniedState = false
            saveFailureMessage = nil
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: SurfaceStore.maxBatchImportCount,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let createNew = pendingImportCreatesNewProject
            let itemsSnapshot = newItems
            selectedPhotoItems = []
            photoLoadTask?.cancel()
            photoLoadTask = Task {
                await streamImportSelectedPhotos(itemsSnapshot, createNewProject: createNew)
            }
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
                }
            )
            .preferredColorScheme(preferredScheme)
            .presentationDetents([.medium, .large])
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
            // Exiting privacy review MUST NOT send any request or mutate project title/anchor (Codex #8)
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
                    triggerDirectSaveForCurrentMode(forceRepeatWrite: false)
                },
                onTestServerConnection: { url in
                    await agUiClient.checkHealth(baseURLString: url)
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
                // Canceling share NEVER marks the export as saved or published (Codex #10)
                if completed {
                    presentToast("已完成分享")
                }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - State ①: Clean Empty Landing (First Launch with Zero Demo Confusion)

    private func emptyLandingView(metrics: FolioMetrics) -> some View {
        VStack(spacing: 0) {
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
            .frame(height: 52)
            .padding(.horizontal, metrics.horizontalMargin)

            Spacer(minLength: 24)

            VStack(spacing: 22) {
                // Restrained gallery paper frames silhouette (zero cheesy icons)
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.surface)
                        .frame(width: 68, height: 88)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                        .rotationEffect(.degrees(-4))

                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.surface)
                        .frame(width: 82, height: 106)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(palette.copperAccent.opacity(0.65), lineWidth: 1.2)
                        )
                        .shadow(color: Color.black.opacity(resolvedIsDark ? 0.30 : 0.08), radius: 12, y: 5)

                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.surface)
                        .frame(width: 68, height: 88)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                        .rotationEffect(.degrees(4))
                }
                .accessibilityHidden(true)

                VStack(spacing: 10) {
                    Text("把一堆照片，变成一组能发的成片")
                        .font(FolioFonts.chapterTitle())
                        .foregroundStyle(palette.primaryText)
                        .multilineTextAlignment(.center)

                    Text("选好照片，自动挑出最清楚的几张、排好顺序、统一色调。")
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                }
                .padding(.horizontal, 12)
            }
            .frame(maxWidth: metrics.contentWidth)

            Spacer(minLength: 28)

            // Thumb-zone single solid 52pt CTA + quiet sample & privacy links
            VStack(spacing: 14) {
                Button {
                    FolioHaptics.selection()
                    openPhotoPicker(createNewProject: true)
                } label: {
                    Text("选照片")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("选照片开始，单次最多选 100 张")

                HStack(spacing: 18) {
                    Button {
                        FolioHaptics.selection()
                        store.openReadOnlyDemoShowcase()
                    } label: {
                        Text("先看看示例")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.copperAccent)
                            .frame(minHeight: 40)
                    }
                    .buttonStyle(.plain)

                    Text("·")
                        .foregroundStyle(palette.border)

                    Button {
                        FolioHaptics.selection()
                        showPrivacySheet = true
                    } label: {
                        Text("照片只在你手机里 ›")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(palette.secondaryText)
                            .frame(minHeight: 40)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, metrics.horizontalMargin)
            .padding(.bottom, 16)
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

    // MARK: - State ③: Streamlined Main Workspace (≤12 Tappable Items on Layer 0)

    private func mainWorkspaceView(metrics: FolioMetrics, viewportHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            minimalTopBar(metrics: metrics)
                .frame(height: 48)
                .padding(.horizontal, metrics.horizontalMargin)

            // Quiet read-only demo banner (never confuses sample photos with user's own photos)
            if store.isReadOnlyDemoSession {
                readOnlyDemoBanner
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 6)
            }

            // Quiet secondary format switcher (九宫格 / 轮播 / 长图)
            quietFormatSegmentedRow
                .padding(.horizontal, metrics.horizontalMargin)
                .padding(.bottom, 8)

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    Group {
                        switch store.snapshot.publishMode {
                        case .momentsGrid:
                            MomentsGridView(
                                store: store,
                                palette: palette,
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
                                palette: palette,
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
                                EditorialCanvasView(
                                    store: store,
                                    palette: palette,
                                    metrics: metrics,
                                    viewportHeight: viewportHeight,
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

                                if !store.snapshot.eligibleFrames.isEmpty {
                                    OneTapStyleStripView(
                                        store: store,
                                        palette: palette,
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
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomThumbZoneDock(metrics: metrics)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                        .background(
                            VStack(spacing: 0) {
                                LinearGradient(
                                    colors: [palette.canvas.opacity(0), palette.canvas],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: 12)
                                palette.canvas
                            }
                            .ignoresSafeArea(edges: .bottom)
                        )
                }
            }
        }
    }

    // MARK: - Minimal Top Bar (Only 2 Entries: "我的作品 ▾" & "…")

    private func minimalTopBar(metrics: FolioMetrics) -> some View {
        let unselectedCount = store.snapshot.culledFrames.count
        let topTitle = store.isReadOnlyDemoSession ? "示例作品" : "我的作品"

        return HStack(spacing: 8) {
            Button {
                FolioHaptics.selection()
                selectedAssetToken = nil
                showProjectsSheet = true
            } label: {
                HStack(spacing: 6) {
                    FolioBrandMark(size: 19, color: palette.brandWord)
                    Text(topTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换或管理我的作品")

            Spacer(minLength: 8)

            // Hold-to-compare original pill appears subtly ONLY when a non-original grade is active
            if store.snapshot.hasAnyActiveColorGrade && selectedAssetToken == nil {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isComparingOriginal ? palette.copperAccent : palette.secondaryText)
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

            // Quiet Layer 3 "…" menu (≥ 44×44pt hit target)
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
                        Label("清空常用风格记忆", systemImage: "arrow.counterclockwise")
                    }
                }

                Button {
                    showPrivacySheet = true
                } label: {
                    Label("隐私与权限", systemImage: "checkmark.shield")
                }

                if !store.isReadOnlyDemoSession {
                    Button {
                        store.openReadOnlyDemoShowcase()
                    } label: {
                        Label("看看示例", systemImage: "sparkles.rectangle.stack")
                    }
                } else {
                    Button {
                        store.exitReadOnlyDemo()
                    } label: {
                        Label("退出示例", systemImage: "xmark.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多选项")
        }
    }

    private var readOnlyDemoBanner: some View {
        HStack(spacing: 8) {
            Text("示例 · 这些不是你的照片")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.copperAccent)
            Spacer()
            if !store.projectSummaries.isEmpty {
                Button("回到我的作品") {
                    FolioHaptics.selection()
                    store.exitReadOnlyDemo()
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.primaryText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(palette.copperFill)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.copperStroke, lineWidth: hairline)
        )
    }

    private var quietFormatSegmentedRow: some View {
        let momentsLabel = currentMomentsCells.count >= 9 ? "九宫格" : "单图"
        return HStack(spacing: 4) {
            ForEach(PublishMode.allCases) { mode in
                let isSelected = store.snapshot.publishMode == mode
                let label: String = switch mode {
                case .momentsGrid: momentsLabel
                case .xiaohongshuCarousel: "轮播"
                case .longFormZine: "长图"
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
                        .foregroundStyle(isSelected ? palette.primaryText : palette.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(palette.border, lineWidth: hairline)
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
        .background(palette.ghostButtonBg.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Bottom Thumb-Zone Dock (In-Place Swap Drawer OR 52pt Primary CTA + Inline Result/Denied Fallback)

    private func bottomThumbZoneDock(metrics: FolioMetrics) -> some View {
        VStack(spacing: 8) {
            if let toastMessage {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.emeraldText)
                    Text(toastMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.dockSurface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Unified single undo banner (appears right above primary CTA without shifting buttons awkwardly)
            if let banner = store.statusBanner, selectedAssetToken == nil, !showCompletionCard {
                HStack(spacing: 8) {
                    Text(banner)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if store.canUndo, let undoLabel = store.lastUndoActionLabel {
                        Button(undoLabel) {
                            FolioHaptics.selection()
                            _ = store.undoLastAction()
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                        .frame(minWidth: 44, minHeight: 36)
                    }
                    Button {
                        store.setStatusBanner(nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel("关闭提示")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette.dockSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.border, lineWidth: hairline)
                )
            }

            if let selectedToken = selectedAssetToken {
                // Layer 1: In-place lightweight action & swap drawer
                InPlaceTileActionDockView(
                    store: store,
                    assetToken: selectedToken,
                    palette: palette,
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
                // Permission-denied / error inline fallback card with REAL system share sheet (Codex #10)
                if photoPermissionDeniedState || photoPermissionRestrictedMessage != nil || saveFailureMessage != nil {
                    inlineNotSavedFallbackCard
                }

                // Confirmed save completion card with Share + Copy Caption + Order Thumbs (Codex #9)
                if showCompletionCard, let bundle = latestExportBundle, store.hasAlreadySavedCurrentExport() {
                    inlineSavedCompletionCard(bundle: bundle)
                }

                // Single 52pt high-contrast thumb-zone primary CTA
                primaryThumbButton

                // Quiet bottom secondary row (Privacy receipt + Add Photos)
                HStack(spacing: 16) {
                    Button {
                        FolioHaptics.selection()
                        showPrivacySheet = true
                    } label: {
                        Text("照片只在你手机里 ›")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(palette.secondaryText)
                            .frame(minHeight: 34)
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
                            .foregroundStyle(palette.primaryText)
                            .frame(minHeight: 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: metrics.contentWidth)
    }

    // MARK: - Single 52pt Solid Primary CTA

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
            return alreadySaved ? "已存 \(count) 张单图 · 查看与分享" : "保存 \(count) 张单图"
        case .xiaohongshuCarousel:
            let count = currentCarouselSlides.count
            return alreadySaved ? "已存 \(count) 页 · 查看与分享" : "保存 \(count) 页"
        case .longFormZine:
            return alreadySaved ? "已存 1 张长图 · 查看与分享" : "保存 1 张长图"
        }
    }

    private var primaryThumbButton: some View {
        let alreadySaved = !store.isReadOnlyDemoSession && store.hasAlreadySavedCurrentExport()
        return Button {
            handlePrimaryButtonTap()
        } label: {
            HStack(spacing: 7) {
                if isSavingExport {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.primaryButtonFg)
                } else if alreadySaved {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(isSavingExport ? exportProgressMessage : primaryButtonTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(alreadySaved ? palette.emeraldFill : palette.primaryButtonBg)
            .foregroundStyle(alreadySaved ? palette.emeraldText : palette.primaryButtonFg)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(alreadySaved ? palette.emeraldStroke : Color.clear, lineWidth: 1.0)
            )
        }
        .buttonStyle(.plain)
        .disabled(isSavingExport)
        .accessibilityLabel(primaryButtonTitle)
    }

    private func handlePrimaryButtonTap() {
        // Prevent accidental double-tap right as PhotosPicker dismisses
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
        // Prevent accidental duplicate Photos write when this (revision, mode) was already saved!
        if store.hasAlreadySavedCurrentExport(), latestExportBundle != nil {
            FolioHaptics.selection()
            withAnimation(.easeOut(duration: 0.2)) {
                showCompletionCard.toggle()
            }
            return
        }
        triggerDirectSaveForCurrentMode(forceRepeatWrite: false)
    }

    // MARK: - Inline Confirmed Save Completion Card (Share + Copy Caption + Order Thumbs + Guide)

    private func inlineSavedCompletionCard(bundle: RenderedExportBundle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.emeraldText)
                    Text("已存到系统相册 · \(bundle.itemCount) \(bundle.unitLabel)（尚未发布）")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("收起") {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showCompletionCard = false
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .frame(minWidth: 40, minHeight: 32)
            }

            // Ordered thumbnail strip so user can verify exact sequence in Photos
            if bundle.previewThumbURLs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(bundle.previewThumbURLs.enumerated()), id: \.offset) { idx, url in
                            ZStack(alignment: .topLeading) {
                                if let img = UIImage(contentsOfFile: url.path) {
                                    Image(uiImage: img)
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

            // Caption preview + "换一句"
            VStack(alignment: .leading, spacing: 5) {
                Text(currentPreparedCaption)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.bodyText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button {
                        FolioHaptics.selection()
                        sharePayload = SharePayloadItem(fileURLs: bundle.fileURLs)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("分享")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIPasteboard.general.string = currentPreparedCaption
                        FolioHaptics.lightImpact()
                        copiedCaptionRecently = true
                        presentToast("配文已复制")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedCaptionRecently ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                            Text(copiedCaptionRecently ? "已复制" : "复制配文")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 42)
                        .background(copiedCaptionRecently ? palette.emeraldFill : palette.ghostButtonBg)
                        .foregroundStyle(copiedCaptionRecently ? palette.emeraldText : palette.primaryText)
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
                        .foregroundStyle(palette.copperAccent)
                        .frame(minWidth: 44, minHeight: 42)
                    }
                }
            }

            HStack {
                Text("打开微信或小红书，按顺序选刚存好的图")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button("再存一份") {
                    triggerDirectSaveForCurrentMode(forceRepeatWrite: true)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(14)
        .background(palette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.emeraldStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Inline Permission-Denied / Failure Fallback Card (Fixes Codex #10 Empty Share Callback!)

    private var inlineNotSavedFallbackCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(palette.copperAccent)
                Text("未存到系统相册")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Button {
                    photoPermissionDeniedState = false
                    photoPermissionRestrictedMessage = nil
                    saveFailureMessage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 32, height: 32)
                }
            }

            Text(
                photoPermissionRestrictedMessage
                    ?? saveFailureMessage
                    ?? "尚未开启「仅添加照片」权限，成片已在本机生成，可以直接分享发出去，或去设置开启权限。"
            )
            .font(.system(size: 12))
            .foregroundStyle(palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if let bundle = latestExportBundle, !bundle.fileURLs.isEmpty {
                    Button {
                        FolioHaptics.selection()
                        // Directly opens REAL UIActivityViewController with the generated files (never empty callback!)
                        sharePayload = SharePayloadItem(fileURLs: bundle.fileURLs)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.up")
                            Text("直接分享成片（\(bundle.itemCount) \(bundle.unitLabel)）")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if photoPermissionDeniedState {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Text("去设置开启")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(palette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.copperStroke, lineWidth: 1.0)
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

    // MARK: - Busy Overlay (With Cancellable Streaming Import!)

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

    // MARK: - Actions: Direct Save Pipeline (Render -> Real Photos Write -> Confirm Haptic)

    private func openPhotoPicker(createNewProject: Bool) {
        pendingImportCreatesNewProject = createNewProject
        showPhotoPicker = true
    }

    private func triggerDirectSaveForCurrentMode(forceRepeatWrite: Bool) {
        guard !isSavingExport, !store.snapshot.eligibleFrames.isEmpty else { return }
        if !forceRepeatWrite && store.hasAlreadySavedCurrentExport() {
            showCompletionCard = true
            return
        }

        isSavingExport = true
        photoPermissionDeniedState = false
        photoPermissionRestrictedMessage = nil
        saveFailureMessage = nil
        let mode = store.snapshot.publishMode
        let snap = store.snapshot
        let isDark = resolvedIsDark
        let revision = snap.projectRevision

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
                        isDarkTheme: isDark
                    )
                    let bundle = RenderedExportBundle(
                        mode: .momentsGrid,
                        fileURLs: result.allFileURLs,
                        previewThumbURLs: result.allFileURLs,
                        itemCount: result.tiles.count,
                        unitLabel: "张",
                        projectRevision: revision
                    )
                    await MainActor.run {
                        self.writeExportBundleToPhotos(bundle)
                    }
                } catch {
                    await MainActor.run {
                        self.isSavingExport = false
                        self.saveFailureMessage = error.localizedDescription
                        FolioHaptics.notifyError()
                    }
                }
            }

        case .xiaohongshuCarousel:
            let slides = snap.plannedCarouselSlides()
            exportProgressMessage = "正在生成 \(slides.count) 页卡片…"
            let mono = snap.monochromeAssets
            Task.detached(priority: .userInitiated) {
                do {
                    let result = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
                        slides: slides,
                        monochromeAssets: mono,
                        isDarkTheme: isDark
                    )
                    let bundle = RenderedExportBundle(
                        mode: .xiaohongshuCarousel,
                        fileURLs: result.allFileURLs,
                        previewThumbURLs: result.allFileURLs,
                        itemCount: result.slides.count,
                        unitLabel: "页",
                        projectRevision: revision
                    )
                    await MainActor.run {
                        self.writeExportBundleToPhotos(bundle)
                    }
                } catch {
                    await MainActor.run {
                        self.isSavingExport = false
                        self.saveFailureMessage = error.localizedDescription
                        FolioHaptics.notifyError()
                    }
                }
            }

        case .longFormZine:
            exportProgressMessage = "正在生成成品长图…"
            let plan = DarkroomRenderer.PrintPlan.build(from: snap, isDarkTheme: isDark)
            let heroProps = snap.components[snap.rootComponentId]?.props ?? [:]
            let config = DarkroomRenderer.ExportConfiguration(
                title: heroProps["title"]?.stringValue ?? snap.title,
                subtitle: "",
                issueLabel: plan.issueLabel,
                editorialNote: "",
                paletteHexes: snap.palette,
                frames: snap.frames,
                isDarkTheme: isDark,
                printPlan: plan
            )
            Task.detached(priority: .userInitiated) {
                do {
                    let result = try DarkroomRenderer.shared.exportEditorialPoster2048(config: config)
                    let bundle = RenderedExportBundle(
                        mode: .longFormZine,
                        fileURLs: [result.fileURL],
                        previewThumbURLs: [result.fileURL],
                        itemCount: 1,
                        unitLabel: "张长图",
                        projectRevision: revision
                    )
                    await MainActor.run {
                        self.writeExportBundleToPhotos(bundle)
                    }
                } catch {
                    await MainActor.run {
                        self.isSavingExport = false
                        self.saveFailureMessage = error.localizedDescription
                        FolioHaptics.notifyError()
                    }
                }
            }
        }
    }

    /// Only celebrates with haptics & completion UI AFTER PHPhotoLibrary genuinely commits the write.
    private func writeExportBundleToPhotos(_ bundle: RenderedExportBundle) {
        latestExportBundle = bundle
        exportProgressMessage = "正在存入系统相册…"

        BatchPhotoKitSaver.save(
            fileURLs: bundle.fileURLs,
            onDenied: {
                isSavingExport = false
                photoPermissionDeniedState = true
                showCompletionCard = false
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                isSavingExport = false
                photoPermissionRestrictedMessage = msg
                showCompletionCard = false
                FolioHaptics.notifyError()
            },
            onComplete: { res in
                isSavingExport = false
                switch res {
                case .success(let savedCount):
                    // Genuine confirmed write -> NOW celebrate!
                    store.markExportSavedToPhotos(mode: bundle.mode, fileURLs: bundle.fileURLs, count: savedCount)
                    photoPermissionDeniedState = false
                    photoPermissionRestrictedMessage = nil
                    saveFailureMessage = nil
                    copiedCaptionRecently = false
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        showCompletionCard = true
                    }
                    FolioHaptics.notifySuccess()
                case .failure(let err):
                    saveFailureMessage = err.localizedDescription
                    showCompletionCard = false
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    // MARK: - Streaming Photo Picker Loader (Up to 100 Photos, Cancellable, Guard Against Immediate Tap-Through)

    private func streamImportSelectedPhotos(_ items: [PhotosPickerItem], createNewProject: Bool) async {
        let capped = Array(items.prefix(SurfaceStore.maxBatchImportCount))
        store.setBusyState(true, message: "正在读取 1/\(capped.count)…")
        var loaded: [(data: Data, fileExtension: String)] = []
        var failedCount = 0

        for (idx, item) in capped.enumerated() {
            if Task.isCancelled {
                store.setBusyState(false)
                return
            }
            store.setBusyState(true, message: "正在读取 \(idx + 1)/\(capped.count)…")
            if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                loaded.append((data: data, fileExtension: ext))
            } else {
                failedCount += 1
            }
        }

        guard !Task.isCancelled else {
            store.setBusyState(false)
            return
        }

        if loaded.isEmpty {
            store.setBusyState(false)
            store.setStatusBanner("未能读取所选的 \(failedCount) 张照片，原作品保持不变")
            FolioHaptics.notifyError()
            return
        }

        await store.importStreamingPhotoBatch(
            items: loaded,
            createNewProject: createNewProject,
            externalFailedCount: failedCount
        )
        // Brief guard so returning from PhotosPicker never accidentally taps Save on the first frame
        importReturnGuardUntil = Date().addingTimeInterval(0.40)
        selectedAssetToken = nil
    }

    // MARK: - Long-Form Layout Apply (Never Mutates Anchor Before Remote Consent)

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

        // If user explicitly connected a remote server and count <= 60, request per-request ConsentGrant first
        // WITHOUT mutating store.snapshot.narrativeAnchor before user confirms!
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

    // MARK: - Launch Arguments (For Simulator Visual QA across All Required Screens)

    private func applyLaunchOverridesIfPresent() {
        let args = ProcessInfo.processInfo.arguments
        for arg in args {
            if arg == "--folio-demo=1" {
                store.openReadOnlyDemoShowcase()
            } else if arg == "--folio-mode=moments" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase() }
                store.setPublishMode(.momentsGrid)
            } else if arg == "--folio-mode=carousel" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase() }
                store.setPublishMode(.xiaohongshuCarousel)
            } else if arg == "--folio-mode=zine" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase() }
                store.setPublishMode(.longFormZine)
            } else if arg == "--folio-theme=dark" {
                store.setThemePreference(.dark)
            } else if arg == "--folio-theme=light" {
                store.setThemePreference(.light)
            } else if arg == "--folio-select-slot=0" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase() }
                if let firstToken = store.snapshot.plannedMomentsCells().first?.frame.assetToken {
                    selectedAssetToken = firstToken
                }
            } else if arg == "--folio-open-projects=1" {
                showProjectsSheet = true
            } else if arg == "--folio-sheet=cull" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase() }
                showUnselectedPoolSheet = true
            } else if arg == "--folio-sheet=privacy" {
                showPrivacySheet = true
            } else if arg == "--folio-open-darkroom=1" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase() }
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

// MARK: - Shared PhotoKit Add-Only Batch Save Helper (Zero Full-Library Read Permission)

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
        PHPhotoLibrary.shared().performChanges({
            for url in fileURLs {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, fileURL: url, options: nil)
            }
        }) { success, error in
            Task { @MainActor in
                if success {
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
#endif
