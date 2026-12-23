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

// MARK: - Home Gallery Section (4 Living Scenes × 3 Contrasting Directions)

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
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("大模型自由画布")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("4 组生活场景实渲染")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(palette.copperFill)
                                .foregroundStyle(palette.copperAccent)
                                .clipShape(Capsule())
                        }
                        Text("每组 3 种完全不同的视觉表达 · 原生 Core Graphics / Display P3")
                            .font(.system(size: 11.5))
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
        let cleanTitle = pack.scene.title.replacingOccurrences(of: "（主动拓展）", with: "")

        return Button {
            FolioHaptics.selection()
            onSelectPack(pack)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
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
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.32 : 0.10), radius: 8, x: 0, y: 4)

                    Text("\(pack.documents.count) 种感觉")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.62))
                        .clipShape(Capsule())
                        .padding(8)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(cleanTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Text(pack.documents.map(\.direction.title).joined(separator: " / "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                .frame(width: cardW, alignment: .leading)
            }
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel("打开自由画布场景：\(cleanTitle)，包含 \(pack.documents.count) 种视觉方向")
    }
}

// MARK: - Immersive Freeform Artboard Stage View

private struct ArtboardShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

public struct ArtboardShowcaseView: View {
    @ObservedObject private var showcaseStore = ArtboardShowcaseStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let initialPack: ArtboardPack
    public let palette: DarkroomPalette

    @State private var currentPack: ArtboardPack
    @State private var directionIndex: Int = 0
    @State private var showWhyDetails: Bool = false
    @State private var showPhysicsSheet: Bool = false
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

    private var cleanSceneTitle: String {
        currentPack.scene.title.replacingOccurrences(of: "（主动拓展）", with: "")
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            Color(hex: "#0D0D0F")
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if !isFullScreenInspect {
                    topHeaderBar
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 8)
                }

                // Main rendered Display P3 canvas stage
                stageCanvasArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !isFullScreenInspect {
                    bottomControlDeck
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 14)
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
                    }
                    Spacer()
                    Text("点击画面退出全屏预览")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .padding(.bottom, 22)
                }
            }

            if let toastText {
                Text(toastText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.84))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.75))
                    .padding(.bottom, isFullScreenInspect ? 44 : 152)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .preferredColorScheme(.dark)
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
        .sheet(isPresented: $showPhysicsSheet) {
            physicsReportSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $shareItem) { item in
            ArtboardActivityShareView(items: [item.url])
                .ignoresSafeArea()
        }
    }

    // MARK: - Top Header (Scene + Direction + Why + Physics Guard Badge)

    private var topHeaderBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    FolioHaptics.selection()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭自由画布展台")

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cleanSceneTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(hex: "#F6C383"))
                        Text("·")
                            .foregroundStyle(Color.white.opacity(0.35))
                        Text(currentDoc.direction.voice)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.white.opacity(0.68))
                    }
                    Text(currentDoc.direction.title)
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                // Scene quick-switcher menu
                if showcaseStore.packs.count > 1 {
                    Menu {
                        ForEach(showcaseStore.packs) { pack in
                            Button {
                                FolioHaptics.selection()
                                currentPack = pack
                            } label: {
                                let name = pack.scene.title.replacingOccurrences(of: "（主动拓展）", with: "")
                                if pack.id == currentPack.id {
                                    Label(name, systemImage: "checkmark")
                                } else {
                                    Text(name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("切场景")
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.10))
                        .clipShape(Capsule())
                    }
                }
            }

            // Physics Guard Badge + Design Rationale Toggle
            HStack(spacing: 8) {
                Button {
                    FolioHaptics.selection()
                    showPhysicsSheet = true
                } label: {
                    HStack(spacing: 5) {
                        let violations = currentReport?.unresolvedViolations.count ?? 0
                        let faceCount = currentReport?.protectedFaceCount ?? 0
                        Image(systemName: violations == 0 ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(
                            violations == 0
                                ? (faceCount > 0
                                    ? "物理法则 0 违规 · 避脸保护(\(faceCount)) · Display P3"
                                    : "物理法则 0 违规 · 原图保护 · Display P3")
                                : "检测到 \(violations) 项待调优 · Display P3"
                        )
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    }
                    .foregroundStyle(Color(hex: "#6EE7B7"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: "#6EE7B7").opacity(0.13))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color(hex: "#6EE7B7").opacity(0.32), lineWidth: 0.75))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showWhyDetails.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(showWhyDetails ? "收起理由" : "设计理由")
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: showWhyDetails ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.76))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if showWhyDetails {
                VStack(alignment: .leading, spacing: 6) {
                    Text(currentDoc.direction.why)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)

                    let axes = currentDoc.direction.axes
                    Text("版式：\(axes.layout)  ·  材质：\(axes.material)  ·  字体：\(axes.type)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#F6C383").opacity(0.9))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Main Canvas Stage

    private var stageCanvasArea: some View {
        GeometryReader { geo in
            let availW = max(160, geo.size.width - (isFullScreenInspect ? 12 : 32))
            let availH = max(200, geo.size.height - 8)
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
                        .shadow(color: Color.black.opacity(0.55), radius: 22, x: 0, y: 12)
                        .id(currentDoc.id)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.965)),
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
                        .fill(Color.white.opacity(0.06))
                        .frame(width: fitW, height: fitH)
                        .overlay(
                            VStack(spacing: 10) {
                                ProgressView()
                                    .tint(Color(hex: "#F6C383"))
                                Text("原生渲染中…")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Color.white.opacity(0.7))
                            }
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.86), value: currentDoc.id)
        }
    }

    // MARK: - Bottom Deck (3-Direction Pills + Shuffle + Save 1200x1600 P3 + Share)

    private var bottomControlDeck: some View {
        VStack(spacing: 10) {
            // 3 contrasting direction capsules + one-tap "换个感觉 ↻"
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(currentPack.documents.enumerated()), id: \.element.id) { idx, doc in
                            let selected = idx == (directionIndex % currentPack.documents.count)
                            Button {
                                FolioHaptics.selection()
                                withAnimation(reduceMotion ? .none : .spring(response: 0.32, dampingFraction: 0.85)) {
                                    directionIndex = idx
                                }
                            } label: {
                                Text(doc.direction.title)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color(hex: "#0D0D0F") : Color.white.opacity(0.84))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(selected ? Color(hex: "#F4F2ED") : Color.white.opacity(0.10))
                                    .clipShape(Capsule())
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
                } label: {
                    HStack(spacing: 4) {
                        Text("换个感觉")
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: "#F6C383"))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: "#F6C383").opacity(0.16))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color(hex: "#F6C383").opacity(0.42), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }

            // Primary Save (1200x1600 Display P3) + System Share
            HStack(spacing: 10) {
                Button {
                    saveFullResolutionToPhotos()
                } label: {
                    HStack(spacing: 7) {
                        if isExporting {
                            ProgressView()
                                .tint(Color(hex: "#0D0D0F"))
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(isExporting ? "正在渲染 1200×1600 P3…" : "保存到相册（1200×1600 P3）")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color(hex: "#F4F2ED"))
                    .foregroundStyle(Color(hex: "#0D0D0F"))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)

                Button {
                    shareFullResolutionJPEG()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 52, height: 50)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
                .accessibilityLabel("分享 1200×1600 Display P3 成片")
            }
        }
    }

    // MARK: - Physics Guard Report Sheet

    private var physicsReportSheet: some View {
        NavigationStack {
            List {
                Section("物理法则 R1–R4 实测结果") {
                    LabeledContent("未修复违规", value: "\(currentReport?.unresolvedViolations.count ?? 0) 项")
                    LabeledContent("人脸/宠物安全区", value: "\(currentReport?.protectedFaceCount ?? 0) 处受保护")
                    LabeledContent("色彩空间与分辨率", value: "Display P3 · \(Int(currentDoc.canvas.width))×\(Int(currentDoc.canvas.height))")
                    LabeledContent("自动修正记录", value: "\(currentReport?.changes.count ?? 0) 条")
                }

                if let fallbacks = currentReport?.fontFallbacks, !fallbacks.isEmpty {
                    Section("字体安全回退") {
                        ForEach(fallbacks, id: \.self) { fb in
                            Text(fb)
                                .font(.system(size: 13))
                        }
                    }
                }

                if let changes = currentReport?.changes, !changes.isEmpty {
                    Section("自动修正明细") {
                        ForEach(Array(changes.enumerated()), id: \.offset) { _, ch in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("[\(ch.rule.rawValue)] \(ch.nodeId) · \(ch.action)")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(ch.detail)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if let post = currentDoc.post {
                    Section("配文建议") {
                        Text(post.caption)
                            .font(.system(size: 13.5))
                        if let tags = post.hashtags, !tags.isEmpty {
                            Text(tags.joined(separator: " "))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("物理法则守卫报告")
            .navigationBarTitleDisplayMode(.inline)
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
                    showToast("请先在系统设置中允许添加到相册")
                }
                return
            }
            guard let exported = await showcaseStore.renderExportJPEG(pack: pack, doc: doc) else {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("渲染成片失败，请重试")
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
                    showToast("已保存 \(Int(exported.size.width))×\(Int(exported.size.height)) Display P3 成片到相册")
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    FolioHaptics.notifyError()
                    showToast("保存失败：\(error.localizedDescription)")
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
                    showToast("生成分享文件失败")
                }
                return
            }
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZero-\(doc.id)-1200x1600-P3.jpg")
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
                    showToast("写入分享文件失败")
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
