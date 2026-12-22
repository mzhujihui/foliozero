import SwiftUI

#if canImport(UIKit)
import PhotosUI
import UIKit

/// FolioZero 100x Editorial Darkroom Root View.
/// Distilled into 3 restrained surfaces:
/// 1) Editorial Folio Canvas  2) Darkroom Grading Deck Sheet  3) Zero-Pixel Wire Audit & Local Cull Sheet.
public struct FolioZeroRootView: View {
    @StateObject private var store: SurfaceStore
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var darkroomTargetToken: String?
    @State private var showPrivacyAuditSheet: Bool = false
    @State private var showRelayoutComposer: Bool = false
    @State private var relayoutPrompt: String = "改成极简留白风，保留封面"
    @State private var anchorDraft: String = ""
    @State private var anchorWarning: String?
    @State private var isExporting: Bool = false

    private static let narrativeAnchorPresets: [String] = [
        "京都雨后建筑散步",
        "午后胶片漫步",
        "建筑几何与光影",
        "雨夜石板与灯火",
    ]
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

    public var body: some View {
        ZStack(alignment: .bottom) {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                minimalTopBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    EditorialCanvasView(
                        store: store,
                        palette: palette,
                        onOpenDarkroom: { token in
                            darkroomTargetToken = token
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomFloatingNarrativeDock
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 10)
                        .background(
                            LinearGradient(
                                colors: [
                                    palette.canvas.opacity(0),
                                    palette.canvas.opacity(0.94),
                                    palette.canvas,
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .ignoresSafeArea(edges: .bottom)
                        )
                }
            }

            if store.isBusy || isExporting {
                busyOverlay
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
                await importSelectedPhotos(newItems)
                selectedPhotoItems = []
            }
        }
        .sheet(
            isPresented: Binding(
                get: { darkroomTargetToken != nil },
                set: { if !$0 { darkroomTargetToken = nil } }
            )
        ) {
            if let token = darkroomTargetToken {
                DarkroomGradingDeckView(store: store, assetToken: token, palette: palette)
                    .preferredColorScheme(preferredScheme)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $showPrivacyAuditSheet) {
            PrivacyAuditSheetView(
                store: store,
                palette: palette,
                onTriggerExport: {
                    triggerPosterExport()
                },
                onTestServerConnection: {
                    Task {
                        let ok = await agUiClient.checkHealth(baseURLString: store.snapshot.serverBaseURL)
                        store.setServerConnected(ok)
                        store.setStatusBanner(ok ? "已连接本地 8787 服务端（零像素摘要通道就绪）" : "8787 未运行，继续使用零 Key 离线暗房引擎")
                    }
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
    }

    // MARK: - Minimal Top Navigation Bar

    private var minimalTopBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("FOLIOZERO")
                    .font(.system(size: 12.5, weight: .bold, design: .default))
                    .tracking(2.0)
                    .foregroundStyle(palette.brandWord)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Button {
                    cycleThemePreference()
                } label: {
                    Image(systemName: resolvedIsDark ? "moon.fill" : "sun.max.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .padding(5.5)
                        .background(palette.surface)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(palette.border, lineWidth: 0.75))
                }
                .accessibilityLabel("切换暗房或展馆浅色主题")
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                // Green 0 KB Privacy X-Ray Pill
                Button {
                    showPrivacyAuditSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(palette.emeraldDot)
                            .frame(width: 5.5, height: 5.5)
                        Text("0 KB")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.emeraldText)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(palette.emeraldFill)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.emeraldStroke, lineWidth: 0.8))
                }
                .accessibilityIdentifier("privacy_zero_kb_pill")

                // Foreground PhotosPicker (max 24, zero full-library permission)
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 24,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(palette.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 0.8))
                }
                .accessibilityLabel("选择最多 24 张照片导入")

                // Export 2048px Editorial Poster CTA
                Button {
                    triggerPosterExport()
                } label: {
                    Text("导出长图")
                        .font(.system(size: 11, weight: .bold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(Capsule())
                }
            }
        }
    }

    // MARK: - Bottom Floating Narrative Dock (No Chatbox!)

    private var bottomFloatingNarrativeDock: some View {
        VStack(spacing: 8) {
            if let banner = store.statusBanner {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.emeraldText)
                    Text(banner)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        store.setStatusBanner(nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(palette.dockSurface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(palette.border, lineWidth: 0.75))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showRelayoutComposer {
                VStack(alignment: .leading, spacing: 9) {
                    // Stage 3: Restrained 3-Second Optional Theme Anchor
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("THEME ANCHOR · 可选")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .tracking(1.1)
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            if let activeAnchor = store.snapshot.narrativeAnchor, !activeAnchor.isEmpty {
                                Button("清除") {
                                    anchorDraft = ""
                                    anchorWarning = nil
                                    _ = store.setNarrativeAnchor(nil)
                                }
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Self.narrativeAnchorPresets, id: \.self) { preset in
                                    let isSelected = store.snapshot.narrativeAnchor == preset
                                    Button {
                                        if isSelected {
                                            anchorDraft = ""
                                            anchorWarning = nil
                                            _ = store.setNarrativeAnchor(nil)
                                        } else {
                                            anchorDraft = preset
                                            applyNarrativeAnchorDraft(preset)
                                        }
                                    } label: {
                                        Text(preset)
                                            .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                                            .lineLimit(1)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(isSelected ? palette.amberFill : palette.ghostButtonBg)
                                            .foregroundStyle(isSelected ? palette.amberText : palette.primaryText)
                                            .clipShape(Capsule())
                                            .overlay(
                                                Capsule().stroke(
                                                    isSelected ? palette.amberStroke : Color.clear,
                                                    lineWidth: 0.75
                                                )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            TextField("一句可选主题锚点（如：京都雨后建筑散步）", text: $anchorDraft)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                                .submitLabel(.done)
                                .onSubmit {
                                    applyNarrativeAnchorDraft(anchorDraft)
                                }

                            Button("锚定") {
                                applyNarrativeAnchorDraft(anchorDraft)
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(Capsule())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.border, lineWidth: 0.75)
                        )

                        if let anchorWarning {
                            Text(anchorWarning)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.dangerText)
                                .lineLimit(2)
                        }
                    }

                    Rectangle()
                        .fill(palette.border)
                        .frame(height: 0.75)

                    HStack(spacing: 6) {
                        ForEach(
                            [
                                "改成极简留白风，保留封面",
                                "切换经典杂志风，保留封面",
                                "改成建筑画册风，保留封面",
                            ],
                            id: \.self
                        ) { preset in
                            Button(preset.replacingOccurrences(of: "，保留封面", with: "")) {
                                relayoutPrompt = preset
                                executeRelayout(prompt: preset)
                                showRelayoutComposer = false
                            }
                            .font(.system(size: 10.5, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("输入一句话重排指令…", text: $relayoutPrompt)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.primaryText)
                            .submitLabel(.go)
                            .onSubmit {
                                executeRelayout(prompt: relayoutPrompt)
                                showRelayoutComposer = false
                            }

                        Button("执行") {
                            executeRelayout(prompt: relayoutPrompt)
                            showRelayoutComposer = false
                        }
                        .font(.system(size: 11.5, weight: .bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(Capsule())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.strongBorder, lineWidth: 0.8)
                    )
                }
                .padding(11)
                .background(palette.dockSurface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(palette.strongBorder, lineWidth: 0.8)
                )
            }

            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        if !showRelayoutComposer {
                            anchorDraft = store.snapshot.narrativeAnchor ?? ""
                            anchorWarning = nil
                        }
                        showRelayoutComposer.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("✦")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.isDark ? palette.amberText : palette.primaryText)
                        Text("“\(relayoutPrompt)”")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                if store.canUndoLayout {
                    Button {
                        _ = store.undoLastLayout()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(7)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("撤销上一次重排")
                }

                Button {
                    executeRelayout(prompt: relayoutPrompt)
                } label: {
                    Text("原地重排")
                        .font(.system(size: 11.5, weight: .bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(palette.amberFill)
                        .foregroundStyle(palette.amberText)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.amberStroke, lineWidth: 0.8))
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(palette.dockSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(palette.strongBorder, lineWidth: 0.85)
            )
            .shadow(color: Color.black.opacity(resolvedIsDark ? 0.45 : 0.10), radius: 16, y: 8)
        }
    }

    private var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 10) {
                ProgressView()
                    .tint(Color(hex: "#F4F2ED"))
                Text(isExporting ? "正在离屏渲染 2048px 杂志成品长图…" : "端侧 Vision 正在分析光影与显著性…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: "#F4F2ED"))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(Color(hex: "#16171B"))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
        }
    }

    // MARK: - Actions

    private func applyNarrativeAnchorDraft(_ value: String) {
        let errs = store.setNarrativeAnchor(value)
        if errs.isEmpty {
            anchorWarning = nil
        } else {
            anchorWarning = "已拦截：主题锚点限 64 字以内且禁止包含手机号、邮箱、链接或坐标"
        }
    }

    private func cycleThemePreference() {
        switch store.snapshot.themePreference {
        case .dark:
            store.setThemePreference(.light)
        case .light:
            store.setThemePreference(.dark)
        case .system:
            store.setThemePreference(resolvedIsDark ? .light : .dark)
        }
    }

    private func executeRelayout(prompt: String) {
        if store.serverConnected {
            Task {
                let baseURL = store.snapshot.serverBaseURL
                do {
                    var runId = store.snapshot.activeRunId
                    if runId == nil {
                        let payload = store.buildOutboundPrivacyPayload(editorialGoal: prompt)
                        let streamRes = try await agUiClient.streamCurateRun(baseURLString: baseURL, payload: payload)
                        runId = streamRes.runId
                        _ = store.applyEventBatchAtomically(streamRes.events, recordUndo: true, persistAfter: true)
                    }
                    if let runId {
                        let events = try await agUiClient.sendRelayoutAction(
                            baseURLString: baseURL,
                            runId: runId,
                            threadId: store.snapshot.threadId,
                            surfaceId: store.snapshot.surfaceId,
                            prompt: prompt
                        )
                        let res = store.applyEventBatchAtomically(events, recordUndo: true, persistAfter: true)
                        if res.committed {
                            store.setStatusBanner("已通过本地 8787 服务端完成原地重排 · 锁图已保护")
                            return
                        }
                    }
                } catch {
                    store.setServerConnected(false)
                }
                _ = store.performOfflineRelayout(prompt: prompt)
            }
        } else {
            _ = store.performOfflineRelayout(prompt: prompt)
        }
    }

    private func importSelectedPhotos(_ items: [PhotosPickerItem]) async {
        var loaded: [(data: Data, fileExtension: String)] = []
        for item in items.prefix(24) {
            if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                loaded.append((data: data, fileExtension: ext))
            }
        }
        await store.importPhotoDataBatch(loaded)
    }

    private func triggerPosterExport() {
        guard !isExporting else { return }
        isExporting = true
        let snap = store.snapshot
        let isDark = resolvedIsDark
        let heroProps = snap.components[snap.rootComponentId]?.props ?? [:]
        let splitNote = snap.components["split_midday"]?.props["caption"]?.stringValue
            ?? "清水混凝土切开冷蓝天空，斜阳落进手冲杯沿。"
        let config = DarkroomRenderer.ExportConfiguration(
            title: heroProps["title"]?.stringValue ?? snap.title,
            subtitle: heroProps["subtitle"]?.stringValue ?? "FolioZero · 零像素外发暗房画册",
            issueLabel: heroProps["issueLabel"]?.stringValue ?? "ISSUE 04 · FOLIOZERO",
            editorialNote: splitNote,
            paletteHexes: snap.palette,
            frames: snap.frames,
            isDarkTheme: isDark
        )

        Task.detached(priority: .userInitiated) {
            do {
                let result = try DarkroomRenderer.shared.exportEditorialPoster2048(config: config)
                await MainActor.run {
                    isExporting = false
                    exportedResult = result
                    store.setStatusBanner("已离线合成 \(result.pixelWidth)×\(result.pixelHeight)px 杂志成品长图")
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    exportErrorText = error.localizedDescription
                }
            }
        }
    }
}

/// Preview & System Share Sheet for the rendered 2048px Editorial Poster PNG.
private struct ExportPosterPreviewSheet: View {
    let result: DarkroomRenderer.ExportResult
    let palette: DarkroomPalette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("2048px 杂志成品长图已生成")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.primaryText)
                                Text("\(result.pixelWidth) × \(result.pixelHeight) px · \(ByteCountFormatter.string(fromByteCount: Int64(result.pngData.count), countStyle: .file)) · 本地 CoreImage 渲染")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            Spacer()
                        }

                        if let img = UIImage(data: result.pngData) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(palette.border, lineWidth: 0.8)
                                )
                        }

                        ShareLink(item: result.fileURL) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                Text("保存或分享 2048px 成品长图")
                                    .font(.system(size: 13.5, weight: .bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                    }
                    .padding(16)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(palette.primaryText)
                }
            }
        }
    }
}
#endif
