import SwiftUI

#if canImport(UIKit)
import Photos
import PhotosUI
import UIKit

/// Stable wrapper for fullScreenCover(item:) darkroom routing.
private struct DarkroomTargetItem: Identifiable, Equatable {
    let id: String
    var token: String { id }
}

/// Unified export sheet payload across all three publishing formats.
private enum ActiveExportResult: Identifiable {
    case poster(DarkroomRenderer.ExportResult)
    case moments(DarkroomRenderer.MomentsGridExportResult)
    case carousel(DarkroomRenderer.CarouselExportResult)

    var id: String {
        switch self {
        case .poster(let r): return "poster_\(r.fileURL.lastPathComponent)"
        case .moments(let r): return "moments_\(r.compositeFileURL.lastPathComponent)"
        case .carousel(let r): return "carousel_\(r.slides.first?.id ?? "empty")"
        }
    }
}

/// FolioZero Editorial Darkroom Root View.
/// Unifies three high-frequency publishing formats (Moments 9-Grid, Xiaohongshu 3:4 Carousel, Long-Form Zine)
/// alongside the Full-Screen Darkroom Studio and Privacy Booth / Cull Basket.
public struct FolioZeroRootView: View {
    @StateObject private var store: SurfaceStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Namespace private var dockNamespace
    @Namespace private var modePillNamespace

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var darkroomTarget: DarkroomTargetItem?
    @State private var showPrivacyAuditSheet: Bool = false
    @State private var privacyInitialTab: PrivacyAuditSheetView.Tab = .summary
    @State private var pendingRemotePromptForAudit: String?
    @State private var pendingExportAfterAuditDismiss: Bool = false

    // Relayout composer draft state (canceling never mutates store!)
    @State private var showRelayoutComposer: Bool = false
    @State private var draftStyle: NarrativeStyle = .editorialClassic
    @State private var draftAnchor: String = ""
    @State private var showAnchorField: Bool = false
    @State private var draftCustomPrompt: String = ""
    @State private var draftPreserveLocked: Bool = true
    @State private var draftError: String?
    @State private var isRelayoutRunning: Bool = false

    // Reset confirmation, toast & export state
    @State private var showResetDemoConfirm: Bool = false
    @State private var isExporting: Bool = false
    @State private var exportProgressMessage: String = "正在生成成品…"
    @State private var activeExportResult: ActiveExportResult?
    @State private var exportErrorText: String?
    @State private var toastMessage: String?
    @State private var toastDismissTask: Task<Void, Never>?

    private let agUiClient = AgUiClient()

    public init(store: SurfaceStore? = nil) {
        _store = StateObject(wrappedValue: store ?? SurfaceStore())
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

    public var body: some View {
        GeometryReader { rootGeo in
            let metrics = FolioMetrics(containerWidth: rootGeo.size.width)

            ZStack(alignment: .bottom) {
                palette.canvas.ignoresSafeArea()

                VStack(spacing: 0) {
                    editorialTopBar(metrics: metrics)
                        .frame(height: 52)
                        .padding(.horizontal, metrics.horizontalMargin)

                    ScrollViewReader { scrollProxy in
                        ScrollView(showsIndicators: false) {
                            Group {
                                switch store.snapshot.publishMode {
                                case .momentsGrid:
                                    MomentsGridView(
                                        store: store,
                                        palette: palette,
                                        metrics: metrics,
                                        onOpenDarkroom: { token in
                                            darkroomTarget = DarkroomTargetItem(id: token)
                                        },
                                        onOpenCullBasket: {
                                            privacyInitialTab = .cullBasket
                                            pendingRemotePromptForAudit = nil
                                            showPrivacyAuditSheet = true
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
                                        onOpenDarkroom: { token in
                                            darkroomTarget = DarkroomTargetItem(id: token)
                                        },
                                        onOpenCullBasket: {
                                            privacyInitialTab = .cullBasket
                                            pendingRemotePromptForAudit = nil
                                            showPrivacyAuditSheet = true
                                        },
                                        onShowToast: { msg in
                                            presentToast(msg)
                                        }
                                    )
                                case .longFormZine:
                                    EditorialCanvasView(
                                        store: store,
                                        palette: palette,
                                        metrics: metrics,
                                        viewportHeight: rootGeo.size.height,
                                        onOpenDarkroom: { token in
                                            darkroomTarget = DarkroomTargetItem(id: token)
                                        },
                                        onOpenCullBasket: {
                                            privacyInitialTab = .cullBasket
                                            pendingRemotePromptForAudit = nil
                                            showPrivacyAuditSheet = true
                                        },
                                        onScrollToToken: { token in
                                            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.36, dampingFraction: 0.88)) {
                                                scrollProxy.scrollTo(token, anchor: .center)
                                            }
                                        }
                                    )
                                }
                            }
                            .padding(.top, 8)
                            .padding(.bottom, 28)
                        }
                        .coordinateSpace(name: "folio_scroll")
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            bottomFloatingDock(metrics: metrics)
                                .padding(.horizontal, metrics.horizontalMargin)
                                .padding(.top, 10)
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

                if store.isBusy || isExporting {
                    busyOverlay
                }
            }
        }
        .preferredColorScheme(preferredScheme)
        .onAppear {
            applyLaunchOverridesIfPresent()
        }
        .task {
            let healthy = await agUiClient.checkHealth(baseURLString: store.snapshot.serverBaseURL)
            store.setServerConnected(healthy)
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                await importSelectedPhotosSequentially(newItems)
                selectedPhotoItems = []
            }
        }
        .fullScreenCover(item: $darkroomTarget) { item in
            DarkroomGradingDeckView(
                store: store,
                assetToken: item.token,
                palette: palette,
                onSwitchToFrame: { nextToken in
                    darkroomTarget = DarkroomTargetItem(id: nextToken)
                }
            )
            .id(item.token)
        }
        .sheet(isPresented: $showPrivacyAuditSheet, onDismiss: {
            pendingRemotePromptForAudit = nil
            if pendingExportAfterAuditDismiss {
                pendingExportAfterAuditDismiss = false
                triggerCurrentModeExport()
            }
        }) {
            PrivacyAuditSheetView(
                store: store,
                palette: palette,
                initialTab: privacyInitialTab,
                pendingRemotePrompt: pendingRemotePromptForAudit,
                onApproveRemoteSend: { prompt in
                    executeApprovedRemoteRelayout(prompt: prompt)
                },
                onUseLocalRelayoutOnly: { prompt in
                    _ = store.performOfflineRelayout(prompt: prompt, preserveLockedCover: draftPreserveLocked)
                },
                onTriggerExport: {
                    pendingExportAfterAuditDismiss = true
                },
                onTestServerConnection: { url in
                    await agUiClient.checkHealth(baseURLString: url)
                }
            )
            .preferredColorScheme(preferredScheme)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeExportResult) { item in
            Group {
                switch item {
                case .poster(let result):
                    ExportPosterPreviewSheet(result: result, palette: palette)
                case .moments(let result):
                    MomentsExportPreviewSheet(result: result, palette: palette)
                case .carousel(let result):
                    CarouselExportPreviewSheet(result: result, palette: palette)
                }
            }
            .preferredColorScheme(preferredScheme)
        }
        .alert("导出失败", isPresented: Binding(
            get: { exportErrorText != nil },
            set: { if !$0 { exportErrorText = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(exportErrorText ?? "")
        }
        .confirmationDialog(
            "恢复示例会替换当前的排版与选片，相册里的原图不受影响。",
            isPresented: $showResetDemoConfirm,
            titleVisibility: .visible
        ) {
            Button("恢复示例", role: .destructive) {
                store.resetToBuiltInDemo()
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Editorial Top Navigation Bar (BrandMark + Wordmark Menu | Privacy · Import · Export)

    private func editorialTopBar(metrics: FolioMetrics) -> some View {
        let isNarrow = metrics.containerWidth < 375
        let culledCount = store.snapshot.culledFrames.count
        let canExport = !store.snapshot.eligibleFrames.isEmpty

        return HStack(spacing: isNarrow ? 6 : 10) {
            // Left: BrandMark + FOLIOZERO dropdown menu (3-state Appearance + Cull Basket + Reset Demo)
            Menu {
                Section("外观") {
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

                Divider()

                Button {
                    privacyInitialTab = .cullBasket
                    pendingRemotePromptForAudit = nil
                    showPrivacyAuditSheet = true
                } label: {
                    Label(culledCount > 0 ? "暂未选中（\(culledCount)）" : "暂未选中", systemImage: "tray")
                }

                if !store.snapshot.isBuiltInDemo {
                    Button {
                        showResetDemoConfirm = true
                    } label: {
                        Label("看看示例", systemImage: "arrow.counterclockwise")
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    FolioBrandMark(size: 22, color: palette.brandWord)
                    Text("FOLIOZERO")
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(1.9)
                        .foregroundStyle(palette.brandWord)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("FolioZero 菜单，切换深浅外观或查看暂未选中")

            Spacer(minLength: 4)

            // Right: Privacy, Pick Photos, Export (all >= 44pt hit height; only Export uses solid ink fill)
            HStack(spacing: isNarrow ? 6 : 10) {
                Button {
                    FolioHaptics.selection()
                    privacyInitialTab = .summary
                    pendingRemotePromptForAudit = nil
                    showPrivacyAuditSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 14, weight: .medium))
                        if !isNarrow {
                            Text("隐私")
                                .font(.system(size: 14, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(palette.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("privacy_zero_kb_pill")
                .accessibilityLabel("隐私与权限，原图不离手机")

                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 24,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 14, weight: .medium))
                        if !isNarrow {
                            Text("选照片")
                                .font(.system(size: 14, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(palette.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("选照片，单次最多 24 张")

                Button {
                    FolioHaptics.selection()
                    triggerCurrentModeExport()
                } label: {
                    Text("导出")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(canExport ? palette.primaryButtonBg : palette.ghostButtonBg)
                        .foregroundStyle(canExport ? palette.primaryButtonFg : palette.secondaryText)
                        .clipShape(Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canExport)
                .accessibilityLabel("导出当前\(store.snapshot.publishMode.fullTitle)成片")
            }
        }
    }

    // MARK: - Bottom Floating Dock (3-Format Capsule Switcher + Optional Relayout Composer)

    private func bottomFloatingDock(metrics: FolioMetrics) -> some View {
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
                .padding(.vertical, 9)
                .background(dockMaterialBackground(cornerRadius: 16))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let banner = store.statusBanner {
                HStack(spacing: 8) {
                    Text(banner)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if store.canUndoLayout, let undoLabel = store.lastUndoLabel {
                        Button(undoLabel) {
                            FolioHaptics.selection()
                            _ = store.undoLastLayout()
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                    }
                    Button {
                        store.setStatusBanner(nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("关闭提示")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(dockMaterialBackground(cornerRadius: 14))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showRelayoutComposer {
                relayoutComposerPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .bottom)))
            } else {
                collapsedModeCapsuleBar
            }
        }
        .frame(maxWidth: metrics.contentWidth)
    }

    private var collapsedModeCapsuleBar: some View {
        HStack(spacing: 8) {
            // Minimalist 3-format floating capsule
            HStack(spacing: 2) {
                ForEach(PublishMode.allCases) { mode in
                    let isSelected = store.snapshot.publishMode == mode
                    Button {
                        guard store.snapshot.publishMode != mode else { return }
                        FolioHaptics.selection()
                        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.84)) {
                            store.setPublishMode(mode)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: mode.systemIcon)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                            Text(mode.shortTitle)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 40)
                        .foregroundStyle(isSelected ? palette.primaryButtonFg : palette.secondaryText)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(palette.primaryButtonBg)
                                    .matchedGeometryEffect(id: "active_mode_pill", in: modePillNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("publish_mode_\(mode.rawValue)")
                    .accessibilityLabel("切换至\(mode.fullTitle)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(dockMaterialBackground(cornerRadius: 24))
            .matchedGeometryEffect(id: "dock_plate", in: dockNamespace)

            // Editorial Zine relayout trigger (visible in Long-Form Zine mode)
            if store.snapshot.publishMode == .longFormZine {
                Button {
                    FolioHaptics.selection()
                    openRelayoutComposer()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("重排")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 12)
                    .frame(height: 48)
                    .background(dockMaterialBackground(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开画册版式重排编辑器")
            }

            if store.canUndoLayout {
                let undoTitle = store.lastUndoLabel ?? "撤销上一步"
                Button {
                    FolioHaptics.selection()
                    _ = store.undoLastLayout()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .frame(width: 44, height: 48)
                        .background(dockMaterialBackground(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(undoTitle)
            }
        }
    }

    private var relayoutComposerPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Row 1: Title / Cancel
            HStack {
                Text("重排画册")
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Button("取消") {
                    FolioHaptics.selection()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.88)) {
                        showRelayoutComposer = false
                        draftError = nil
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .frame(minWidth: 44, minHeight: 36, alignment: .trailing)
            }

            // Row 2: 4 equal-width wireframe style specimens
            HStack(spacing: 8) {
                ForEach(NarrativeStyle.allCases, id: \.self) { style in
                    let isSelected = draftStyle == style
                    Button {
                        FolioHaptics.selection()
                        draftStyle = style
                        draftError = nil
                    } label: {
                        VStack(spacing: 6) {
                            StyleWireframePreview(
                                style: style,
                                ink: isSelected ? palette.copperAccent : palette.secondaryText,
                                line: palette.border
                            )
                            .frame(height: 40)

                            Text(style.shortName)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? palette.primaryText : palette.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(isSelected ? palette.copperFill : palette.canvas.opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isSelected ? palette.copperAccent : palette.border, lineWidth: isSelected ? 1.2 : hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(style.displayName)，\(style.layoutHint)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            // Row 3: Collapsible optional theme + single-line instruction
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showAnchorField.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(draftAnchor.isEmpty ? "主题（选填）" : "主题：\(draftAnchor)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                        Image(systemName: showAnchorField ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .buttonStyle(.plain)

                if showAnchorField {
                    TextField("一句画册主题（≤64 字，不含手机号或坐标）", text: $draftAnchor)
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 40)
                        .background(palette.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                        .submitLabel(.done)
                }

                TextField("补充排版想法（选填，本机支持大图/留白/一览/对称）", text: $draftCustomPrompt)
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(palette.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                    .submitLabel(.go)
                    .onSubmit {
                        submitRelayoutComposer()
                    }

                if let draftError {
                    Text(draftError)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.dangerText)
                }
            }

            // Row 4: Preserve pinned toggle + Apply CTA
            HStack(spacing: 12) {
                Toggle(isOn: $draftPreserveLocked) {
                    Text("保留已钉住的照片")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                }
                .tint(palette.copperAccent)

                Button {
                    submitRelayoutComposer()
                } label: {
                    Text(isRelayoutRunning ? "应用中…" : "应用版式")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(isRelayoutRunning)
            }
        }
        .padding(16)
        .background(dockMaterialBackground(cornerRadius: 22))
        .matchedGeometryEffect(id: "dock_plate", in: dockNamespace)
    }

    @ViewBuilder
    private func dockMaterialBackground(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            shape
                .fill(palette.dockSurface)
                .overlay(shape.stroke(palette.border, lineWidth: hairline))
                .shadow(color: Color.black.opacity(resolvedIsDark ? 0.24 : 0.09), radius: 14, y: 5)
        } else {
            shape
                .fill(.regularMaterial)
                .overlay(shape.fill(palette.dockSurface.opacity(resolvedIsDark ? 0.72 : 0.78)))
                .overlay(shape.stroke(palette.border, lineWidth: hairline))
                .shadow(color: Color.black.opacity(resolvedIsDark ? 0.24 : 0.09), radius: 14, y: 5)
        }
    }

    private var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 10) {
                ProgressView()
                    .tint(Color(hex: "#F4F2ED"))
                Text(
                    isExporting
                        ? exportProgressMessage
                        : (store.busyMessage ?? "正在本机分析照片光影与构图…")
                )
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: "#F4F2ED"))
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(Color(hex: "#16171B"))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
            )
        }
    }

    // MARK: - Actions & Launch Overrides

    private func applyLaunchOverridesIfPresent() {
        let args = ProcessInfo.processInfo.arguments
        for arg in args {
            if arg == "--folio-mode=moments" {
                store.setPublishMode(.momentsGrid)
            } else if arg == "--folio-mode=carousel" {
                store.setPublishMode(.xiaohongshuCarousel)
            } else if arg == "--folio-mode=zine" {
                store.setPublishMode(.longFormZine)
            } else if arg == "--folio-theme=dark" {
                store.setThemePreference(.dark)
            } else if arg == "--folio-theme=light" {
                store.setThemePreference(.light)
            } else if arg == "--folio-sheet=cull" {
                privacyInitialTab = .cullBasket
                pendingRemotePromptForAudit = nil
                showPrivacyAuditSheet = true
            } else if arg == "--folio-sheet=privacy" {
                privacyInitialTab = .summary
                pendingRemotePromptForAudit = nil
                showPrivacyAuditSheet = true
            } else if arg == "--folio-open-darkroom=1" {
                if let token = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken {
                    darkroomTarget = DarkroomTargetItem(id: token)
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
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
    }

    private func openRelayoutComposer() {
        draftStyle = store.snapshot.narrativeStyle
        draftAnchor = store.snapshot.narrativeAnchor ?? ""
        showAnchorField = !draftAnchor.isEmpty
        draftCustomPrompt = ""
        draftPreserveLocked = true
        draftError = nil
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 0.88)) {
            showRelayoutComposer = true
        }
    }

    private func submitRelayoutComposer() {
        guard !isRelayoutRunning else { return }
        draftError = nil

        let trimmedAnchor = draftAnchor.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAnchor.isEmpty {
            let anchorViolations = PrivacyFirewall.validateSensitiveText(trimmedAnchor, fieldLabel: "narrativeAnchor", maxLength: 64)
            if !anchorViolations.isEmpty {
                draftError = "主题限 64 字以内，且不能包含手机号、邮箱、链接或坐标"
                FolioHaptics.notifyError()
                return
            }
        }

        let trimmedPrompt = draftCustomPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPrompt.isEmpty {
            let promptViolations = PrivacyFirewall.validateSensitiveText(trimmedPrompt, fieldLabel: "prompt", maxLength: 200)
            if !promptViolations.isEmpty {
                draftError = "指令不能包含手机号、邮箱、链接或坐标"
                FolioHaptics.notifyError()
                return
            }
        }

        // Apply optional theme anchor only upon explicit submit (canceling never mutates store)
        if trimmedAnchor != (store.snapshot.narrativeAnchor ?? "") {
            let errs = store.setNarrativeAnchor(trimmedAnchor.isEmpty ? nil : trimmedAnchor)
            if !errs.isEmpty {
                draftError = "主题未通过隐私校验"
                return
            }
        }

        let effectivePrompt = trimmedPrompt.isEmpty ? draftStyle.relayoutKeyword : trimmedPrompt

        // If a remote server is reachable and frames <= 60, require explicit per-request privacy review first
        if store.serverConnected && store.snapshot.frames.count <= 60 && !store.hasValidSessionConsent(editorialGoal: effectivePrompt) {
            withAnimation(.easeOut(duration: 0.16)) {
                showRelayoutComposer = false
            }
            privacyInitialTab = .summary
            pendingRemotePromptForAudit = effectivePrompt
            showPrivacyAuditSheet = true
            return
        }

        if store.serverConnected && store.snapshot.frames.count <= 60 {
            withAnimation(.easeOut(duration: 0.16)) {
                showRelayoutComposer = false
            }
            executeApprovedRemoteRelayout(prompt: effectivePrompt)
        } else {
            let res = store.performOfflineRelayout(prompt: effectivePrompt, preserveLockedCover: draftPreserveLocked)
            if res.committed {
                FolioHaptics.selection()
                withAnimation(.easeOut(duration: 0.18)) {
                    showRelayoutComposer = false
                }
            } else {
                draftError = store.statusBanner ?? "未能识别该排版指令，请先选择上方四种版式之一"
                FolioHaptics.notifyError()
            }
        }
    }

    private func executeApprovedRemoteRelayout(prompt: String) {
        guard !isRelayoutRunning else { return }
        guard store.hasValidSessionConsent(editorialGoal: prompt) else {
            store.setOutboundState(.blocked(reasons: ["AUDIT_NOT_CONFIRMED"]))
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
                let totalFrames = store.snapshot.frames.count

                if runId == nil {
                    let payload = store.buildOutboundPrivacyPayload(editorialGoal: prompt, confirmedOverride: true)
                    let streamRes = try await agUiClient.streamCurateRun(baseURLString: baseURL, payload: payload)
                    totalSentBytes += streamRes.audit.structuredPayloadBytes
                    let applied = store.applyEventBatchAtomically(streamRes.events, recordUndo: true, persistAfter: true)
                    guard applied.committed else {
                        store.setOutboundState(.blocked(reasons: applied.errors))
                        FolioHaptics.notifyError()
                        return
                    }
                    runId = streamRes.runId ?? store.snapshot.activeRunId
                    store.markVerifiedRemoteSession(runId: runId, host: host)
                    store.setOutboundState(.serverConfirmed(host: host, sentBytes: totalSentBytes, frameCount: totalFrames, at: Date()))
                }

                if let runId {
                    let actionResult = try await agUiClient.sendRelayoutActionWithMetrics(
                        baseURLString: baseURL,
                        runId: runId,
                        threadId: store.snapshot.threadId,
                        surfaceId: store.snapshot.surfaceId,
                        prompt: prompt,
                        userConfirmed: true
                    )
                    totalSentBytes += actionResult.sentBytes
                    let res = store.applyEventBatchAtomically(actionResult.events, recordUndo: true, persistAfter: true)
                    if res.committed {
                        store.setOutboundState(.serverConfirmed(
                            host: host,
                            sentBytes: totalSentBytes,
                            frameCount: totalFrames,
                            at: Date()
                        ))
                        store.setStatusBanner("已通过 \(host) 完成重排 · 锁图已保护")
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
                store.setStatusBanner("远端服务未确认，可在隐私页选择仅在本机重排")
                FolioHaptics.notifyError()
            } catch {
                store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                store.setStatusBanner("远端请求超时或失败，原画册保持不变")
                FolioHaptics.notifyError()
            }
        }
    }

    private func importSelectedPhotosSequentially(_ items: [PhotosPickerItem]) async {
        let capped = Array(items.prefix(24))
        store.setBusyState(true, message: "正在读取 1/\(capped.count)…")
        var loaded: [(data: Data, fileExtension: String)] = []
        var failedCount = 0

        for (idx, item) in capped.enumerated() {
            store.setBusyState(true, message: "正在读取 \(idx + 1)/\(capped.count)…")
            if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                loaded.append((data: data, fileExtension: ext))
            } else {
                failedCount += 1
            }
        }

        if loaded.isEmpty {
            store.setBusyState(false)
            store.setStatusBanner("未能读取所选照片（\(failedCount) 张失败），原画册保持不变")
            FolioHaptics.notifyError()
            return
        }

        await store.importPhotoDataBatch(loaded)
        if failedCount > 0 {
            store.setStatusBanner((store.statusBanner ?? "") + " · 另有 \(failedCount) 张读取失败")
        }
    }

    // MARK: - Mode-Aware Export Routing

    private func triggerCurrentModeExport() {
        switch store.snapshot.publishMode {
        case .momentsGrid:
            triggerMomentsExport()
        case .xiaohongshuCarousel:
            triggerCarouselExport()
        case .longFormZine:
            triggerPosterExport()
        }
    }

    private func triggerMomentsExport() {
        guard !isExporting, !store.snapshot.eligibleFrames.isEmpty else { return }
        isExporting = true
        exportProgressMessage = "正在生成九宫格成片…"
        let snap = store.snapshot
        let isDark = resolvedIsDark
        // Strictly reuse the SAME frozen grid selection shown on screen & used by copy generator
        let cells = snap.plannedMomentsCells()
        let mono = snap.monochromeAssets

        Task.detached(priority: .userInitiated) {
            do {
                let result = try DarkroomRenderer.shared.exportMomentsGridBatch(
                    cells: cells,
                    monochromeAssets: mono,
                    isDarkTheme: isDark
                )
                await MainActor.run {
                    isExporting = false
                    activeExportResult = .moments(result)
                    FolioHaptics.notifySuccess()
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    exportErrorText = error.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    private func triggerCarouselExport() {
        guard !isExporting, !store.snapshot.eligibleFrames.isEmpty else { return }
        isExporting = true
        exportProgressMessage = "正在生成 3:4 轮播卡片…"
        let snap = store.snapshot
        let isDark = resolvedIsDark
        let slides = snap.plannedCarouselSlides()
        let mono = snap.monochromeAssets

        Task.detached(priority: .userInitiated) {
            do {
                let result = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
                    slides: slides,
                    monochromeAssets: mono,
                    isDarkTheme: isDark
                )
                await MainActor.run {
                    isExporting = false
                    activeExportResult = .carousel(result)
                    FolioHaptics.notifySuccess()
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    exportErrorText = error.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    private func triggerPosterExport() {
        guard !isExporting, !store.snapshot.eligibleFrames.isEmpty else { return }
        isExporting = true
        exportProgressMessage = "正在合成 2048 像素宽成品长图…"
        let snap = store.snapshot
        let isDark = resolvedIsDark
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
                await MainActor.run {
                    isExporting = false
                    activeExportResult = .poster(result)
                    FolioHaptics.notifySuccess()
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    exportErrorText = error.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        }
    }
}

// MARK: - Miniature Wireframe Previews for the 4 Editorial Styles

private struct StyleWireframePreview: View {
    let style: NarrativeStyle
    let ink: Color
    let line: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let fillMain = ink.opacity(0.75)
            let fillSub = ink.opacity(0.35)

            switch style {
            case .editorialClassic:
                ctx.fill(Path(CGRect(x: 4, y: 2, width: w - 8, height: h * 0.44)), with: .color(fillMain))
                ctx.fill(Path(CGRect(x: 4, y: h * 0.52, width: (w - 11) * 0.58, height: h * 0.42)), with: .color(fillSub))
                ctx.fill(Path(CGRect(x: 7 + (w - 11) * 0.58, y: h * 0.52, width: (w - 11) * 0.42, height: h * 0.22)), with: .color(fillSub))
                ctx.fill(Path(CGRect(x: 7 + (w - 11) * 0.58, y: h * 0.80, width: (w - 11) * 0.34, height: 2.5)), with: .color(line))

            case .minimalWhitespace:
                ctx.fill(Path(CGRect(x: 11, y: 4, width: w - 22, height: h * 0.40)), with: .color(fillMain))
                ctx.fill(Path(CGRect(x: 14, y: h * 0.56, width: w - 28, height: 2.5)), with: .color(fillSub))
                ctx.fill(Path(CGRect(x: 18, y: h * 0.66, width: w - 36, height: 2.5)), with: .color(line))
                ctx.fill(Path(CGRect(x: 11, y: h * 0.78, width: w - 22, height: h * 0.18)), with: .color(fillSub))

            case .architecturalZine:
                ctx.stroke(Path(CGRect(x: 4, y: 2, width: w - 8, height: h * 0.42)), with: .color(fillMain), lineWidth: 1.4)
                ctx.fill(Path(CGRect(x: 4, y: h * 0.50, width: w - 8, height: 1.5)), with: .color(fillMain))
                ctx.fill(Path(CGRect(x: 4, y: h * 0.56, width: (w - 12) * 0.5, height: h * 0.38)), with: .color(fillSub))
                ctx.fill(Path(CGRect(x: 8 + (w - 12) * 0.5, y: h * 0.56, width: (w - 12) * 0.5, height: h * 0.38)), with: .color(fillSub))

            case .cinematicContact:
                ctx.fill(Path(CGRect(x: 4, y: 2, width: w - 8, height: h * 0.32)), with: .color(fillMain))
                let stripY = h * 0.44
                let cellW = (w - 14) / 3
                for i in 0..<3 {
                    ctx.fill(Path(CGRect(x: 4 + CGFloat(i) * (cellW + 3), y: stripY, width: cellW, height: h * 0.44)), with: .color(fillSub))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Shared PhotoKit Add-Only Batch Save Helper

@MainActor
private enum BatchPhotoKitSaver {
    static func save(
        fileURLs: [URL],
        onDenied: @escaping () -> Void,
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
                    } else {
                        onDenied()
                    }
                }
            }
        case .denied:
            onDenied()
        case .restricted:
            onComplete(.failure(NSError(domain: "FolioZero", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "系统限制写入相册，请改用右侧「分享」按钮。",
            ])))
        @unknown default:
            onComplete(.failure(NSError(domain: "FolioZero", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "当前无法写入相册，请改用右侧「分享」按钮。",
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
                        NSLocalizedDescriptionKey: "保存失败，请重试或改用分享。",
                    ])))
                }
            }
        }
    }
}

// MARK: - Export Preview ①: Moments 9-Grid Batch Preview (Board Overview & Single-Tile Swipe)

private struct MomentsExportPreviewSheet: View {
    enum PreviewTab: String, CaseIterable, Identifiable {
        case board = "9 图拼盘"
        case individual = "逐张翻看"
        var id: String { rawValue }
    }

    let result: DarkroomRenderer.MomentsGridExportResult
    let palette: DarkroomPalette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var previewTab: PreviewTab = .board
    @State private var activeIndex: Int = 0
    @State private var isSaving: Bool = false
    @State private var savedCount: Int?
    @State private var saveErrorMessage: String?
    @State private var showPermissionDeniedAlert: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(spacing: 14) {
                    // Segment switcher
                    HStack(spacing: 6) {
                        ForEach(PreviewTab.allCases) { tab in
                            let selected = previewTab == tab
                            Button {
                                FolioHaptics.selection()
                                previewTab = tab
                            } label: {
                                Text(tab.rawValue)
                                    .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(selected ? palette.surface : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(palette.ghostButtonBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    Text("\(result.tiles.count) 张成片 · 每张 \(result.tilePixelSize) × \(result.tilePixelSize) px · 主体居中裁切")
                        .font(FolioFonts.indexMono())
                        .foregroundStyle(palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)

                    if previewTab == .board {
                        if let img = UIImage(data: result.compositePngData) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.12), radius: 14, y: 6)
                                .padding(.horizontal, 16)
                        }
                        Spacer(minLength: 8)
                    } else {
                        TabView(selection: $activeIndex) {
                            ForEach(Array(result.tiles.enumerated()), id: \.element.id) { idx, tile in
                                VStack(spacing: 10) {
                                    if let img = UIImage(data: tile.pngData) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFit()
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.12), radius: 12, y: 5)
                                    }
                                    Text(tile.title)
                                        .font(FolioFonts.indexMono())
                                        .foregroundStyle(palette.secondaryText)
                                }
                                .padding(.horizontal, 20)
                                .tag(idx)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .automatic))
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        if let saveErrorMessage {
                            Text(saveErrorMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.dangerText)
                        }

                        HStack(spacing: 10) {
                            Button {
                                saveAllTiles()
                            } label: {
                                HStack(spacing: 6) {
                                    if isSaving {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(palette.primaryButtonFg)
                                    } else {
                                        Image(systemName: savedCount != nil ? "checkmark" : "square.and.arrow.down.on.square")
                                    }
                                    Text(savedCount.map { "已存到相册 · \($0) 张" } ?? "存到相册（\(result.tiles.count) 张）")
                                        .font(FolioFonts.action())
                                }
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(savedCount != nil ? palette.emeraldText : palette.primaryButtonBg)
                                .foregroundStyle(savedCount != nil ? Color.black : palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .disabled(isSaving)

                            ShareLink(items: result.allFileURLs) {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享")
                                        .font(FolioFonts.action())
                                }
                                .padding(.horizontal, 18)
                                .frame(minHeight: 50)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .background(palette.canvas.opacity(0.96).ignoresSafeArea(edges: .bottom))
                }
            }
            .navigationTitle("九宫格成品导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                }
            }
        }
        .alert("未获相册添加权限", isPresented: $showPermissionDeniedAlert) {
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("继续使用分享", role: .cancel) {}
        } message: {
            Text("FolioZero 仅申请「仅添加照片」权限以批量写入 9 张成品，不会读取你的系统相册。")
        }
    }

    private func saveAllTiles() {
        guard !isSaving else { return }
        isSaving = true
        saveErrorMessage = nil
        BatchPhotoKitSaver.save(
            fileURLs: result.allFileURLs,
            onDenied: {
                isSaving = false
                showPermissionDeniedAlert = true
            },
            onComplete: { res in
                isSaving = false
                switch res {
                case .success(let count):
                    savedCount = count
                    FolioHaptics.notifySuccess()
                case .failure(let err):
                    saveErrorMessage = err.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        )
    }
}

// MARK: - Export Preview ②: Xiaohongshu 3:4 Carousel Batch Preview

private struct CarouselExportPreviewSheet: View {
    let result: DarkroomRenderer.CarouselExportResult
    let palette: DarkroomPalette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var activeIndex: Int = 0
    @State private var isSaving: Bool = false
    @State private var savedCount: Int?
    @State private var saveErrorMessage: String?
    @State private var showPermissionDeniedAlert: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                VStack(spacing: 12) {
                    Text("\(result.slides.count) 页 3:4 杂志卡片 · 每页 \(result.pixelWidth) × \(result.pixelHeight) px")
                        .font(FolioFonts.indexMono())
                        .foregroundStyle(palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    TabView(selection: $activeIndex) {
                        ForEach(Array(result.slides.enumerated()), id: \.element.id) { idx, slide in
                            VStack(spacing: 10) {
                                if let img = UIImage(data: slide.pngData) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.12), radius: 14, y: 6)
                                }
                                Text(slide.title)
                                    .font(FolioFonts.indexMono())
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .padding(.horizontal, 22)
                            .tag(idx)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .automatic))
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        if let saveErrorMessage {
                            Text(saveErrorMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.dangerText)
                        }

                        HStack(spacing: 10) {
                            Button {
                                saveAllSlides()
                            } label: {
                                HStack(spacing: 6) {
                                    if isSaving {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(palette.primaryButtonFg)
                                    } else {
                                        Image(systemName: savedCount != nil ? "checkmark" : "square.and.arrow.down.on.square")
                                    }
                                    Text(savedCount.map { "已存到相册 · \($0) 页" } ?? "存到相册（\(result.slides.count) 页）")
                                        .font(FolioFonts.action())
                                }
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(savedCount != nil ? palette.emeraldText : palette.primaryButtonBg)
                                .foregroundStyle(savedCount != nil ? Color.black : palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .disabled(isSaving)

                            ShareLink(items: result.allFileURLs) {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享")
                                        .font(FolioFonts.action())
                                }
                                .padding(.horizontal, 18)
                                .frame(minHeight: 50)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .background(palette.canvas.opacity(0.96).ignoresSafeArea(edges: .bottom))
                }
            }
            .navigationTitle("3:4 轮播成品导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                }
            }
        }
        .alert("未获相册添加权限", isPresented: $showPermissionDeniedAlert) {
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("继续使用分享", role: .cancel) {}
        } message: {
            Text("FolioZero 仅申请「仅添加照片」权限以批量写入 3:4 轮播成品，不会读取你的系统相册。")
        }
    }

    private func saveAllSlides() {
        guard !isSaving else { return }
        isSaving = true
        saveErrorMessage = nil
        BatchPhotoKitSaver.save(
            fileURLs: result.allFileURLs,
            onDenied: {
                isSaving = false
                showPermissionDeniedAlert = true
            },
            onComplete: { res in
                isSaving = false
                switch res {
                case .success(let count):
                    savedCount = count
                    FolioHaptics.notifySuccess()
                case .failure(let err):
                    saveErrorMessage = err.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        )
    }
}

// MARK: - Export Preview ③: Museum-Grade 2048px Poster Preview

private struct ExportPosterPreviewSheet: View {
    let result: DarkroomRenderer.ExportResult
    let palette: DarkroomPalette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var previewImage: UIImage?
    @State private var isZoomed: Bool = false
    @State private var isSaving: Bool = false
    @State private var didSaveToPhotos: Bool = false
    @State private var saveErrorMessage: String?
    @State private var showPermissionDeniedAlert: Bool = false

    private var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(result.pngData.count), countStyle: .file)
    }

    private var countSummary: String {
        if result.totalEligibleCount > 0 && result.includedFrameCount < result.totalEligibleCount {
            return "收录 \(result.includedFrameCount) / \(result.totalEligibleCount) 张"
        }
        return "收录 \(max(result.includedFrameCount, result.totalEligibleCount)) 张"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView([.vertical, .horizontal], showsIndicators: false) {
                    VStack(spacing: 14) {
                        Text("\(result.pixelWidth) × \(result.pixelHeight) px · \(fileSizeText) · \(countSummary)")
                            .font(FolioFonts.indexMono())
                            .foregroundStyle(palette.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.top, 4)

                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: isZoomed ? UIScreen.main.bounds.width * 2.0 : UIScreen.main.bounds.width - 24)
                                .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.12), radius: 14, y: 6)
                                .onTapGesture(count: 2) {
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                                        isZoomed.toggle()
                                    }
                                }
                                .accessibilityLabel("成品长图预览，双击可放大查看排印细节")
                        } else {
                            ProgressView()
                                .frame(height: 320)
                        }

                        Text("提示：双击成品图可放大查看中文排印与色彩细节")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .padding(.bottom, 16)
                    }
                    .padding(.horizontal, 12)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        if let saveErrorMessage {
                            Text(saveErrorMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.dangerText)
                        }

                        HStack(spacing: 10) {
                            Button {
                                saveToPhotoLibraryAddOnly()
                            } label: {
                                HStack(spacing: 6) {
                                    if isSaving {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(palette.primaryButtonFg)
                                    } else {
                                        Image(systemName: didSaveToPhotos ? "checkmark" : "square.and.arrow.down")
                                    }
                                    Text(didSaveToPhotos ? "已存到相册" : "存到相册")
                                        .font(FolioFonts.action())
                                }
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(didSaveToPhotos ? palette.emeraldText : palette.primaryButtonBg)
                                .foregroundStyle(didSaveToPhotos ? Color.black : palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .disabled(isSaving)

                            ShareLink(item: result.fileURL) {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享")
                                        .font(FolioFonts.action())
                                }
                                .padding(.horizontal, 20)
                                .frame(minHeight: 50)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .background(palette.canvas.opacity(0.96).ignoresSafeArea(edges: .bottom))
                }
            }
            .navigationTitle("成品预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                }
            }
        }
        .task {
            let url = result.fileURL
            let screenWidthPx = Int(UIScreen.main.bounds.width * UIScreen.main.scale * 2.0)
            let img: UIImage? = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    if let cg = LocalAssetStore.downsampleImage(at: url, maxPixelSize: max(1600, screenWidthPx)) {
                        cont.resume(returning: UIImage(cgImage: cg))
                    } else {
                        cont.resume(returning: UIImage(contentsOfFile: url.path))
                    }
                }
            }
            previewImage = img
        }
        .alert("未获相册添加权限", isPresented: $showPermissionDeniedAlert) {
            Button("前往设置") {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    openURL(settingsURL)
                }
            }
            Button("继续使用分享", role: .cancel) {}
        } message: {
            Text("FolioZero 仅申请「仅添加照片」权限来保存导出的长图，不会读取你的系统相册。你也可以直接点击右侧「分享」保存。")
        }
    }

    private func saveToPhotoLibraryAddOnly() {
        guard !isSaving else { return }
        isSaving = true
        saveErrorMessage = nil
        BatchPhotoKitSaver.save(
            fileURLs: [result.fileURL],
            onDenied: {
                isSaving = false
                showPermissionDeniedAlert = true
            },
            onComplete: { res in
                isSaving = false
                switch res {
                case .success:
                    didSaveToPhotos = true
                    FolioHaptics.notifySuccess()
                case .failure(let err):
                    saveErrorMessage = err.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        )
    }
}
#endif
