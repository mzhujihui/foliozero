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

/// FolioZero Editorial Darkroom Root View.
/// Distilled into 3 cohesive surfaces:
/// 1) Editorial Canvas  2) Full-Screen Darkroom Studio  3) Privacy Booth & Cull Basket.
public struct FolioZeroRootView: View {
    @StateObject private var store: SurfaceStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Namespace private var dockNamespace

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

    // Reset confirmation & Export state
    @State private var showResetDemoConfirm: Bool = false
    @State private var isExporting: Bool = false
    @State private var exportedResult: DarkroomRenderer.ExportResult?
    @State private var exportErrorText: String?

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
                            .padding(.top, 8)
                            .padding(.bottom, 24)
                        }
                        .coordinateSpace(name: "folio_scroll")
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            bottomFloatingDock(metrics: metrics)
                                .padding(.horizontal, metrics.horizontalMargin)
                                .padding(.top, 12)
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
            DarkroomGradingDeckView(store: store, assetToken: item.token, palette: palette)
        }
        .sheet(isPresented: $showPrivacyAuditSheet, onDismiss: {
            pendingRemotePromptForAudit = nil
            if pendingExportAfterAuditDismiss {
                pendingExportAfterAuditDismiss = false
                triggerPosterExport()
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
        .sheet(
            isPresented: Binding(
                get: { exportedResult != nil },
                set: { if !$0 { exportedResult = nil } }
            )
        ) {
            if let result = exportedResult {
                ExportPosterPreviewSheet(result: result, palette: palette)
                    .preferredColorScheme(preferredScheme)
            }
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
            "恢复示例画册将替换当前画册排版与选片，相册原图不受影响。",
            isPresented: $showResetDemoConfirm,
            titleVisibility: .visible
        ) {
            Button("恢复示例画册", role: .destructive) {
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
                    Label(culledCount > 0 ? "废片篮（\(culledCount)）" : "废片篮", systemImage: "tray")
                }

                if !store.snapshot.isBuiltInDemo {
                    Button {
                        showResetDemoConfirm = true
                    } label: {
                        Label("恢复示例画册", systemImage: "arrow.counterclockwise")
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
            .accessibilityLabel("FolioZero 菜单，切换外观或查看废片篮")

            Spacer(minLength: 4)

            // Right: Privacy, Import, Export (all >= 44pt hit height; only Export uses solid ink fill)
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
                .accessibilityLabel("隐私与摘要检查，原图 0 字节外发")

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
                            Text("导入")
                                .font(.system(size: 14, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(palette.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("导入照片，最多 24 张")

                Button {
                    FolioHaptics.selection()
                    triggerPosterExport()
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
                .accessibilityLabel("导出 2048 像素宽长图")
            }
        }
    }

    // MARK: - Bottom Floating Dock (Collapsed Pill & In-Place Expanded Layout Composer)

    private func bottomFloatingDock(metrics: FolioMetrics) -> some View {
        VStack(spacing: 8) {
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
                collapsedDockBar
            }
        }
        .frame(maxWidth: metrics.contentWidth)
    }

    private var collapsedDockBar: some View {
        HStack(spacing: 10) {
            Button {
                FolioHaptics.selection()
                openRelayoutComposer()
            } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 5) {
                        Text("版式 · \(store.snapshot.narrativeStyle.shortName)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.primaryText)
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                    }

                    Rectangle()
                        .fill(palette.border)
                        .frame(width: hairline, height: 18)

                    Text("重排画册")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                }
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(dockMaterialBackground(cornerRadius: 22))
                .matchedGeometryEffect(id: "dock_plate", in: dockNamespace)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开重排画册编辑器，当前版式\(store.snapshot.narrativeStyle.shortName)")

            if store.canUndoLayout {
                let undoTitle = store.lastUndoLabel ?? "撤销上一步"
                Button {
                    FolioHaptics.selection()
                    _ = store.undoLastLayout()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .frame(width: 44, height: 44)
                        .background(dockMaterialBackground(cornerRadius: 22))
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

                TextField("补充排版说明（选填，本机支持经典/留白/建筑/接触）", text: $draftCustomPrompt)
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

            // Row 4: Preserve locked toggle + Apply CTA
            HStack(spacing: 12) {
                Toggle(isOn: $draftPreserveLocked) {
                    Text("保留已锁定照片")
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
                        ? "正在合成 2048 像素宽成品长图…"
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

    // MARK: - Actions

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
                var sentBytes = 0
                let totalFrames = store.snapshot.frames.count

                if runId == nil {
                    let payload = store.buildOutboundPrivacyPayload(editorialGoal: prompt, confirmedOverride: true)
                    let streamRes = try await agUiClient.streamCurateRun(baseURLString: baseURL, payload: payload)
                    sentBytes = streamRes.audit.structuredPayloadBytes
                    let applied = store.applyEventBatchAtomically(streamRes.events, recordUndo: true, persistAfter: true)
                    guard applied.committed else {
                        store.setOutboundState(.blocked(reasons: applied.errors))
                        FolioHaptics.notifyError()
                        return
                    }
                    runId = streamRes.runId ?? store.snapshot.activeRunId
                    store.markVerifiedRemoteSession(runId: runId, host: host)
                    store.setOutboundState(.serverConfirmed(host: host, sentBytes: sentBytes, frameCount: totalFrames, at: Date()))
                }

                if let runId {
                    let events = try await agUiClient.sendRelayoutAction(
                        baseURLString: baseURL,
                        runId: runId,
                        threadId: store.snapshot.threadId,
                        surfaceId: store.snapshot.surfaceId,
                        prompt: prompt,
                        userConfirmed: true
                    )
                    let res = store.applyEventBatchAtomically(events, recordUndo: true, persistAfter: true)
                    if res.committed {
                        store.setOutboundState(.serverConfirmed(host: host, sentBytes: max(sentBytes, prompt.utf8.count), frameCount: totalFrames, at: Date()))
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

    private func triggerPosterExport() {
        guard !isExporting, !store.snapshot.eligibleFrames.isEmpty else { return }
        isExporting = true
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
                    exportedResult = result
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

// MARK: - Museum-Grade Export Preview with Zoom, On-Demand Add-Only PhotoKit Save & ShareLink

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
                                    Text(didSaveToPhotos ? "已保存到相册" : "保存到相册")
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

        let currentStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch currentStatus {
        case .authorized, .limited:
            performPhotoLibraryWrite()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
                Task { @MainActor in
                    if newStatus == .authorized || newStatus == .limited {
                        performPhotoLibraryWrite()
                    } else {
                        isSaving = false
                        showPermissionDeniedAlert = true
                    }
                }
            }
        case .denied:
            isSaving = false
            showPermissionDeniedAlert = true
        case .restricted:
            isSaving = false
            saveErrorMessage = "系统限制写入相册，请改用右侧「分享」按钮。"
        @unknown default:
            isSaving = false
            saveErrorMessage = "当前无法写入相册，请改用右侧「分享」按钮。"
        }
    }

    private func performPhotoLibraryWrite() {
        let fileURL = result.fileURL
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: fileURL, options: nil)
        }) { success, error in
            Task { @MainActor in
                isSaving = false
                if success {
                    didSaveToPhotos = true
                    FolioHaptics.notifySuccess()
                } else {
                    saveErrorMessage = error?.localizedDescription ?? "保存失败，请重试或改用分享。"
                    FolioHaptics.notifyError()
                }
            }
        }
    }
}
#endif
