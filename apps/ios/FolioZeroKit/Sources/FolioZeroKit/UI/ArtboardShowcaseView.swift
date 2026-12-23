import SwiftUI

#if canImport(UIKit)
import Photos
import UIKit

/// Async cache & renderer coordinator for the 4 built-in Scheme C artboard packs (12 freeform canvases).
@MainActor
public final class ArtboardShowcaseStore: ObservableObject {
    public static let shared = ArtboardShowcaseStore()

    @Published public private(set) var packs: [ArtboardPack] = []
    @Published public private(set) var thumbnails: [String: UIImage] = [:]
    @Published public private(set) var stageImages: [String: UIImage] = [:]
    @Published public private(set) var reports: [String: ArtboardSolverResult] = [:]

    private var inFlightKeys = Set<String>()

    private init() {
        self.packs = ArtboardBuiltInLibrary.loadAllPacks()
        ArtboardFontRegistry.prefetchOnDemandChineseFonts()
    }

    public func ensureThumbnail(pack: ArtboardPack, doc: ArtboardDocument) {
        let key = "thumb|\(doc.id)"
        guard thumbnails[doc.id] == nil, !inFlightKeys.contains(key) else { return }
        inFlightKeys.insert(key)

        let assets = pack.assets
        Task.detached(priority: .userInitiated) {
            let result = ArtboardNativeRenderer.shared.solveAndRender(
                document: doc,
                assets: assets,
                scale: 0.42
            )
            let uiImg = result.image.map { UIImage(cgImage: $0) }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlightKeys.remove(key)
                if let uiImg {
                    self.thumbnails[doc.id] = uiImg
                }
                self.reports[doc.id] = result.report
            }
        }
    }

    public func ensureStageImage(pack: ArtboardPack, doc: ArtboardDocument) {
        let key = "stage|\(doc.id)"
        guard stageImages[doc.id] == nil, !inFlightKeys.contains(key) else { return }
        inFlightKeys.insert(key)

        let assets = pack.assets
        Task.detached(priority: .userInitiated) {
            let result = ArtboardNativeRenderer.shared.solveAndRender(
                document: doc,
                assets: assets,
                scale: 0.85
            )
            let uiImg = result.image.map { UIImage(cgImage: $0) }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlightKeys.remove(key)
                if let uiImg {
                    self.stageImages[doc.id] = uiImg
                    if self.thumbnails[doc.id] == nil {
                        self.thumbnails[doc.id] = uiImg
                    }
                }
                self.reports[doc.id] = result.report
            }
        }
    }

    /// Exports a full-resolution 1200x1600 Display P3 JPEG for saving to Photos or sharing.
    public func renderExportJPEG(pack: ArtboardPack, doc: ArtboardDocument) async -> (data: Data, size: CGSize)? {
        let assets = pack.assets
        return await Task.detached(priority: .userInitiated) { () -> (Data, CGSize)? in
            let res = ArtboardNativeRenderer.shared.solveAndRender(
                document: doc,
                assets: assets,
                scale: 1.0
            )
            guard let cg = res.image,
                  let jpeg = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.93)
            else {
                return nil
            }
            return (jpeg, CGSize(width: cg.width, height: cg.height))
        }.value
    }
}

// MARK: - Human-Warmth Display Mapping (Keeps Underlying Schema & IDs Untouched)

private enum ArtboardWarmCopy {
    static func cardTitle(for scene: ArtboardSceneMeta) -> String {
        switch scene.id {
        case "dinner": return "今晚的小票 · 朋友聚餐"
        case "park": return "游乐园一日券"
        case "checkin": return "午后拱窗咖啡馆"
        case "pet": return "周末公园的小狗"
        default:
            return scene.title.replacingOccurrences(of: "（主动拓展）", with: "")
        }
    }

    static func sceneShortName(for scene: ArtboardSceneMeta) -> String {
        switch scene.id {
        case "dinner": return "朋友聚餐"
        case "park": return "游乐园一日"
        case "checkin": return "午后咖啡馆"
        case "pet": return "周末公园的小狗"
        default:
            return scene.title.replacingOccurrences(of: "（主动拓展）", with: "")
        }
    }

    static func cardMoodSummary(for pack: ArtboardPack) -> String {
        switch pack.scene.id {
        case "dinner": return "小票 · 招牌 · 拍立得"
        case "park": return "票根 · 漫画 · 明信片"
        case "checkin": return "攻略 · 封面 · 建筑手记"
        case "pet": return "旧报 · 电影 · 狗狗日记"
        default:
            return pack.documents.map { directionShortName(for: $0) }.joined(separator: " · ")
        }
    }

    static func directionShortName(for doc: ArtboardDocument) -> String {
        switch doc.id {
        case "dinner-receipt": return "今晚的小票"
        case "dinner-menu": return "本店招牌"
        case "dinner-fridge": return "冰箱拍立得"
        case "park-ticket": return "入场票根"
        case "park-comic": return "童年漫画"
        case "park-postcard": return "当一天小孩"
        case "checkin-guide": return "漫游攻略"
        case "checkin-cover": return "杂志封面"
        case "checkin-blueprint": return "建筑手记"
        case "pet-wanted": return "旧报寻狗"
        case "pet-cinema": return "黄金时刻"
        case "pet-journal": return "狗狗日记"
        default:
            return doc.direction.title
        }
    }
}

// MARK: - Home Gallery Section (Inspiration Zines · 4 Everyday Life Scenes)

public struct ArtboardHomeGallerySection: View {
    @ObservedObject private var showcaseStore = ArtboardShowcaseStore.shared
    public let palette: DarkroomPalette
    public let horizontalMargin: CGFloat
    public let hairline: CGFloat
    public let onSelectPack: (ArtboardPack) -> Void

    public init(
        palette: DarkroomPalette,
        horizontalMargin: CGFloat,
        hairline: CGFloat,
        onSelectPack: @escaping (ArtboardPack) -> Void
    ) {
        self.palette = palette
        self.horizontalMargin = horizontalMargin
        self.hairline = hairline
        self.onSelectPack = onSelectPack
    }

    public var body: some View {
        if showcaseStore.packs.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("灵感样刊")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                        Text("看看日常照片可以变成什么样")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, horizontalMargin)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(showcaseStore.packs) { pack in
                            if let firstDoc = pack.documents.first {
                                sceneCard(pack: pack, firstDoc: firstDoc)
                                    .onAppear {
                                        showcaseStore.ensureThumbnail(pack: pack, doc: firstDoc)
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, horizontalMargin)
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func sceneCard(pack: ArtboardPack, firstDoc: ArtboardDocument) -> some View {
        let cardW: CGFloat = 176
        let previewH: CGFloat = cardW * (4.0 / 3.0)
        let cardTitle = ArtboardWarmCopy.cardTitle(for: pack.scene)
        let moodSummary = ArtboardWarmCopy.cardMoodSummary(for: pack)

        return Button {
            FolioHaptics.selection()
            onSelectPack(pack)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let img = showcaseStore.thumbnails[firstDoc.id] {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: cardW, height: previewH)
                            .clipped()
                    } else {
                        ZStack {
                            Rectangle()
                                .fill(palette.surface)
                            ProgressView()
                                .tint(palette.copperAccent)
                        }
                        .frame(width: cardW, height: previewH)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.border, lineWidth: hairline)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.30 : 0.08), radius: 8, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 3) {
                    Text(cardTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Text("\(pack.documents.count) 种感觉 · \(moodSummary)")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                .frame(width: cardW, alignment: .leading)
            }
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel("翻看灵感样刊：\(cardTitle)，共有 \(pack.documents.count) 种感觉")
    }
}

// MARK: - Immersive Inspiration Zine Stage View (Canvas First · Human Warmth)

private struct ArtboardShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

public struct ArtboardShowcaseView: View {
    @ObservedObject private var showcaseStore = ArtboardShowcaseStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    public let initialPack: ArtboardPack
    public let palette: DarkroomPalette

    @State private var currentPack: ArtboardPack
    @State private var directionIndex: Int = 0
    @State private var showInfoDrawer: Bool = false
    @State private var isFullScreenInspect: Bool = false
    @State private var isExporting: Bool = false
    @State private var shareItem: ArtboardShareFileItem?
    @State private var toastText: String?
    @State private var toastTask: Task<Void, Never>?

    public init(pack: ArtboardPack, palette: DarkroomPalette) {
        self.initialPack = pack
        self.palette = palette
        _currentPack = State(initialValue: pack)
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var currentDoc: ArtboardDocument {
        let docs = currentPack.documents
        guard !docs.isEmpty else {
            return initialPack.documents[0]
        }
        return docs[directionIndex % docs.count]
    }

    private var currentReport: ArtboardSolverResult? {
        showcaseStore.reports[currentDoc.id]
    }

    private var sceneShortTitle: String {
        ArtboardWarmCopy.sceneShortName(for: currentPack.scene)
    }

    private var currentDirectionTitle: String {
        ArtboardWarmCopy.directionShortName(for: currentDoc)
    }

    private var stageBg: Color {
        isFullScreenInspect ? Color(hex: "#0D0D0F") : palette.canvas
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            stageBg
                .ignoresSafeArea()
                .animation(reduceMotion ? .none : .easeInOut(duration: 0.22), value: isFullScreenInspect)

            VStack(spacing: 0) {
                if !isFullScreenInspect {
                    topHeaderBar
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                }

                // Main canvas stage — absolute focal point with generous breathing room
                stageCanvasArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !isFullScreenInspect {
                    bottomControlDeck
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                }
            }

            if isFullScreenInspect {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                isFullScreenInspect = false
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(Color.white.opacity(0.88))
                                .padding(18)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("退出全屏查看")
                    }
                    Spacer()
                    Text("轻点画面返回")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .padding(.bottom, 24)
                }
            }

            if let toastText {
                Text(toastText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.isDark || isFullScreenInspect ? Color.white : palette.primaryText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        (palette.isDark || isFullScreenInspect)
                            ? Color.black.opacity(0.84)
                            : palette.dockSurface
                    )
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(
                            (palette.isDark || isFullScreenInspect) ? Color.white.opacity(0.14) : palette.border,
                            lineWidth: hairline
                        )
                    )
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.10), radius: 10, y: 4)
                    .padding(.bottom, isFullScreenInspect ? 48 : 154)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .preferredColorScheme(palette.isDark ? .dark : .light)
        .onAppear {
            preloadCurrentPack()
        }
        .onChange(of: directionIndex) { _, _ in
            showcaseStore.ensureStageImage(pack: currentPack, doc: currentDoc)
        }
        .onChange(of: currentPack.id) { _, _ in
            directionIndex = 0
            preloadCurrentPack()
        }
        .sheet(isPresented: $showInfoDrawer) {
            storyAndGuardDetailsSheet
                .preferredColorScheme(palette.isDark ? .dark : .light)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $shareItem) { item in
            ArtboardActivityShareView(items: [item.url])
                .ignoresSafeArea()
        }
    }

    // MARK: - Quiet Minimal Top Bar (Zero Engineering Metrics · Discreet Info Icon)

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            Button {
                FolioHaptics.selection()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .frame(width: 38, height: 38)
                    .background(palette.ghostButtonBg)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回首页")

            VStack(alignment: .leading, spacing: 2) {
                Text(sceneShortTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                Text(currentDirectionTitle)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if showcaseStore.packs.count > 1 {
                Menu {
                    ForEach(showcaseStore.packs) { pack in
                        Button {
                            FolioHaptics.selection()
                            currentPack = pack
                        } label: {
                            let name = ArtboardWarmCopy.cardTitle(for: pack.scene)
                            if pack.id == currentPack.id {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("换一组")
                            .font(.system(size: 12.5, weight: .medium))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 34)
                    .background(palette.ghostButtonBg)
                    .clipShape(Capsule())
                }
            }

            Button {
                FolioHaptics.selection()
                showInfoDrawer = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看设计说明与画面守护详情")
        }
    }

    // MARK: - Main Canvas Stage

    private var stageCanvasArea: some View {
        GeometryReader { geo in
            let availW = max(160, geo.size.width - (isFullScreenInspect ? 12 : 36))
            let availH = max(200, geo.size.height - 12)
            let aspect = CGFloat(currentDoc.canvas.width / max(1, currentDoc.canvas.height))
            let fitW = min(availW, availH * aspect)
            let fitH = fitW / aspect

            ZStack {
                if let img = showcaseStore.stageImages[currentDoc.id] ?? showcaseStore.thumbnails[currentDoc.id] {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: fitW, height: fitH)
                        .clipShape(RoundedRectangle(cornerRadius: isFullScreenInspect ? 6 : 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: isFullScreenInspect ? 6 : 14, style: .continuous)
                                .stroke(palette.border.opacity(isFullScreenInspect ? 0 : 0.7), lineWidth: hairline)
                        )
                        .shadow(
                            color: Color.black.opacity(palette.isDark || isFullScreenInspect ? 0.50 : 0.14),
                            radius: isFullScreenInspect ? 24 : 18,
                            x: 0,
                            y: 10
                        )
                        .id(currentDoc.id)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                    removal: .opacity
                                )
                        )
                        .onTapGesture {
                            FolioHaptics.lightImpact()
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isFullScreenInspect.toggle()
                            }
                        }
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.surface)
                        .frame(width: fitW, height: fitH)
                        .overlay(
                            VStack(spacing: 10) {
                                ProgressView()
                                    .tint(palette.copperAccent)
                                Text("正在铺开画面…")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.secondaryText)
                            }
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.86), value: currentDoc.id)
        }
    }

    // MARK: - Bottom Deck (3 Warm Mood Pills + Shuffle + Simple Save & Share)

    private var bottomControlDeck: some View {
        VStack(spacing: 12) {
            // 3 contrasting mood pills + gentle "换个感觉"
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(currentPack.documents.enumerated()), id: \.element.id) { idx, doc in
                            let selected = idx == (directionIndex % currentPack.documents.count)
                            Button {
                                guard !selected else { return }
                                FolioHaptics.selection()
                                withAnimation(reduceMotion ? .none : .spring(response: 0.32, dampingFraction: 0.85)) {
                                    directionIndex = idx
                                }
                            } label: {
                                Text(ArtboardWarmCopy.directionShortName(for: doc))
                                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? palette.primaryButtonFg : palette.primaryText)
                                    .padding(.horizontal, 13)
                                    .frame(minHeight: 36)
                                    .background(selected ? palette.primaryButtonBg : palette.surface)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().stroke(
                                            selected ? Color.clear : palette.border,
                                            lineWidth: hairline
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    FolioHaptics.lightImpact()
                    withAnimation(reduceMotion ? .none : .spring(response: 0.32, dampingFraction: 0.85)) {
                        directionIndex = (directionIndex + 1) % max(1, currentPack.documents.count)
                    }
                    showToast("换了一种感觉")
                } label: {
                    HStack(spacing: 4) {
                        Text("换个感觉")
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.copperStroke, lineWidth: hairline))
                }
                .buttonStyle(.plain)
            }

            // Simple, warm primary actions: 存到相册 + 发给朋友
            HStack(spacing: 10) {
                Button {
                    saveFullResolutionToPhotos()
                } label: {
                    HStack(spacing: 7) {
                        if isExporting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(palette.primaryButtonFg)
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(isExporting ? "正在存进相册…" : "存到相册")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(palette.primaryButtonBg)
                    .foregroundStyle(palette.primaryButtonFg)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)

                Button {
                    shareFullResolutionJPEG()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "paperplane")
                            .font(.system(size: 14, weight: .semibold))
                        Text("发给朋友")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 50)
                    .background(palette.surface)
                    .foregroundStyle(palette.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
                .accessibilityLabel("把这张样刊发给朋友")
            }
        }
    }

    // MARK: - Secondary Info Drawer (Design Rationale + Complete Guard Details)

    private var storyAndGuardDetailsSheet: some View {
        NavigationStack {
            List {
                Section("为什么这样排") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(currentDoc.direction.title)
                            .font(.system(size: 15, weight: .semibold))
                        Text(currentDoc.direction.why)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)

                    let axes = currentDoc.direction.axes
                    LabeledContent("版式节奏", value: axes.layout)
                    LabeledContent("纸感气质", value: axes.material)
                    LabeledContent("字体搭配", value: axes.type)
                }

                if let post = currentDoc.post {
                    Section("顺手配一句话") {
                        Text(post.caption)
                            .font(.system(size: 13.5))
                        if let tags = post.hashtags, !tags.isEmpty {
                            Text(tags.joined(separator: " "))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("画面守护详情") {
                    let violations = currentReport?.unresolvedViolations.count ?? 0
                    let faceCount = currentReport?.protectedFaceCount ?? 0
                    LabeledContent("画面完整性检查", value: violations == 0 ? "全部通过" : "发现 \(violations) 处待微调")
                    LabeledContent("人物与宠物避让", value: faceCount > 0 ? "已守护 \(faceCount) 处" : "原图完整保留")
                    LabeledContent("成片画质", value: "\(Int(currentDoc.canvas.width))×\(Int(currentDoc.canvas.height)) · Display P3 广色域")
                    LabeledContent("自动排版微调", value: "\(currentReport?.changes.count ?? 0) 处")
                }

                if let fallbacks = currentReport?.fontFallbacks, !fallbacks.isEmpty {
                    Section("字体回退记录") {
                        ForEach(fallbacks, id: \.self) { fb in
                            Text(fb)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let changes = currentReport?.changes, !changes.isEmpty {
                    Section("排版守护明细") {
                        ForEach(Array(changes.enumerated()), id: \.offset) { _, ch in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("[\(ch.rule.rawValue)] \(ch.nodeId) · \(ch.action)")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(ch.detail)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("设计说明与画面守护")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showInfoDrawer = false }
                }
            }
        }
    }

    // MARK: - Actions

    private func preloadCurrentPack() {
        for doc in currentPack.documents {
            showcaseStore.ensureStageImage(pack: currentPack, doc: doc)
        }
    }

    private func saveFullResolutionToPhotos() {
        guard !isExporting else { return }
        FolioHaptics.selection()
        isExporting = true
        let pack = currentPack
        let doc = currentDoc

        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("请先在系统设置里打开相册保存权限")
                }
                return
            }
            guard let exported = await showcaseStore.renderExportJPEG(pack: pack, doc: doc) else {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("这次没能存好，再试一次看看")
                }
                return
            }

            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: .photo, data: exported.data, options: nil)
                }
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifySuccess()
                    showToast("已存进相册，可以直接去发啦")
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("保存没成功，请稍后再试")
                }
            }
        }
    }

    private func shareFullResolutionJPEG() {
        guard !isExporting else { return }
        FolioHaptics.selection()
        isExporting = true
        let pack = currentPack
        let doc = currentDoc

        Task {
            guard let exported = await showcaseStore.renderExportJPEG(pack: pack, doc: doc) else {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("图片还没准备好，请稍后再试")
                }
                return
            }
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZero-\(doc.id).jpg")
            do {
                try exported.data.write(to: tmpURL, options: [.atomic])
                await MainActor.run {
                    isExporting = false
                    shareItem = ArtboardShareFileItem(url: tmpURL)
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("暂时无法分享，请再试一次")
                }
            }
        }
    }

    private func showToast(_ msg: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toastText = msg
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.2)) {
                    toastText = nil
                }
            }
        }
    }
}

private struct ArtboardActivityShareView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
