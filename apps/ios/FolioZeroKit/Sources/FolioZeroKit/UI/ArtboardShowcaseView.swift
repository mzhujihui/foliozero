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
        let key = "thumb|\(pack.id)|\(doc.id)"
        guard thumbnails[doc.id] == nil, !inFlightKeys.contains(key) else { return }
        inFlightKeys.insert(key)

        let assets = pack.assets
        Task.detached(priority: .userInitiated) {
            let result = ArtboardNativeRenderer.shared.solveAndRender(
                document: doc,
                assets: assets,
                scale: 0.48,
                allowPlaceholderFallback: true,
                cacheNamespace: "showcase|\(pack.id)|\(doc.id)|thumb"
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
        let key = "stage|\(pack.id)|\(doc.id)"
        guard stageImages[doc.id] == nil, !inFlightKeys.contains(key) else { return }
        inFlightKeys.insert(key)

        let assets = pack.assets
        Task.detached(priority: .userInitiated) {
            let result = ArtboardNativeRenderer.shared.solveAndRender(
                document: doc,
                assets: assets,
                scale: 0.85,
                allowPlaceholderFallback: true,
                cacheNamespace: "showcase|\(pack.id)|\(doc.id)|stage"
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

    /// Loads the authentic raw source thumbnails of a built-in scene pack for the Home Raw Input Tray.
    public func rawSourceThumbnails(for pack: ArtboardPack) -> [UIImage] {
        let sortedMeta = pack.assets
            .sorted { $0.key < $1.key }
            .map(\.value)
        var seenFiles = Set<String>()
        var images: [UIImage] = []
        for meta in sortedMeta where seenFiles.insert(meta.file).inserted {
            if let cg = ArtboardBuiltInLibrary.loadCGImage(for: meta.file) {
                images.append(UIImage(cgImage: cg))
            }
        }
        return Array(images.prefix(3))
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

// MARK: - Home Sole Centerpiece: Live Raw-Input → Morphing Artboard Stage

public struct ArtboardLiveRawInputStageView: View {
    @ObservedObject private var showcaseStore = ArtboardShowcaseStore.shared
    public let palette: DarkroomPalette
    public let containerWidth: CGFloat
    public let horizontalMargin: CGFloat
    public let hairline: CGFloat
    public let onInspectPack: (ArtboardPack) -> Void
    public let onUseMyPhotos: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeSceneIndex: Int = 0
    @State private var directionIndexByPack: [String: Int] = [:]
    @State private var rawGlowPulse: Bool = false
    @State private var rawThumbsCache: [String: [UIImage]] = [:]

    public init(
        palette: DarkroomPalette,
        containerWidth: CGFloat,
        horizontalMargin: CGFloat,
        hairline: CGFloat,
        onInspectPack: @escaping (ArtboardPack) -> Void,
        onUseMyPhotos: @escaping () -> Void
    ) {
        self.palette = palette
        self.containerWidth = containerWidth
        self.horizontalMargin = horizontalMargin
        self.hairline = hairline
        self.onInspectPack = onInspectPack
        self.onUseMyPhotos = onUseMyPhotos
    }

    private var packs: [ArtboardPack] {
        showcaseStore.packs
    }

    private var activePack: ArtboardPack? {
        guard !packs.isEmpty else { return nil }
        return packs[min(max(0, activeSceneIndex), packs.count - 1)]
    }

    private func selectedDoc(for pack: ArtboardPack) -> ArtboardDocument {
        let idx = directionIndexByPack[pack.id] ?? 0
        guard !pack.documents.isEmpty else { return pack.documents[0] }
        return pack.documents[idx % pack.documents.count]
    }

    public var body: some View {
        if let pack = activePack {
            let contentW = max(240, containerWidth - horizontalMargin * 2)
            let posterW = min(contentW - 24, 304)
            let posterH = (posterW * (4.0 / 3.0)).rounded()
            let currentDoc = selectedDoc(for: pack)
            let rawThumbs = rawThumbsCache[pack.id] ?? showcaseStore.rawSourceThumbnails(for: pack)

            VStack(spacing: 10) {
                // 1. Swipeable 3:4 Focal Artboard Stage across 4 everyday life scenes
                TabView(selection: $activeSceneIndex) {
                    ForEach(Array(packs.enumerated()), id: \.element.id) { idx, scenePack in
                        let doc = selectedDoc(for: scenePack)
                        Button {
                            FolioHaptics.selection()
                            onInspectPack(scenePack)
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Group {
                                    if let img = showcaseStore.stageImages[doc.id] ?? showcaseStore.thumbnails[doc.id] {
                                        Image(uiImage: img)
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFill()
                                            .frame(width: posterW, height: posterH)
                                            .clipped()
                                            .id(doc.id)
                                            .transition(
                                                reduceMotion
                                                    ? .opacity
                                                    : .asymmetric(
                                                        insertion: .opacity.combined(with: .scale(scale: 0.975)),
                                                        removal: .opacity
                                                    )
                                            )
                                    } else {
                                        ZStack {
                                            Rectangle().fill(palette.surface)
                                            ProgressView().tint(palette.copperAccent)
                                        }
                                        .frame(width: posterW, height: posterH)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(palette.border, lineWidth: hairline)
                                )
                                .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.12), radius: 14, x: 0, y: 7)
                                .animation(
                                    reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 0.85),
                                    value: doc.id
                                )

                                // Discreet scene tag at bottom-right
                                Text(ArtboardWarmCopy.sceneShortName(for: scenePack.scene))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.92))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.52))
                                    .clipShape(Capsule())
                                    .padding(10)
                            }
                        }
                        .buttonStyle(.plain)
                        .tag(idx)
                        .onAppear {
                            preloadPack(scenePack)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: posterH + 14)

                // 2. Raw Input Tray hugging the bottom edge: tilted real raw snapshots -> morphing mood capsules
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        // Tilted real raw source thumbnails (stay stationary & softly glow when mood morphs)
                        HStack(spacing: -8) {
                            ForEach(Array(rawThumbs.enumerated()), id: \.offset) { idx, thumb in
                                let tilt: Double = idx == 0 ? -6.0 : (idx == 1 ? 5.0 : -3.0)
                                Image(uiImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 34, height: 42)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .stroke(
                                                rawGlowPulse ? palette.copperAccent : Color.white.opacity(0.85),
                                                lineWidth: rawGlowPulse ? 1.8 : 1.2
                                            )
                                    )
                                    .shadow(color: Color.black.opacity(palette.isDark ? 0.38 : 0.14), radius: 4, y: 2)
                                    .rotationEffect(.degrees(tilt))
                                    .scaleEffect(rawGlowPulse && !reduceMotion ? 1.05 : 1.0)
                                    .animation(.easeOut(duration: 0.24), value: rawGlowPulse)
                            }
                        }
                        .padding(.leading, 2)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.copperAccent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("就这 \(max(1, rawThumbs.count)) 张随手拍")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                            Text("原图不动，点下面变身")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }
                        .layoutPriority(1)

                        Spacer(minLength: 4)

                        Button {
                            FolioHaptics.selection()
                            onUseMyPhotos()
                        } label: {
                            Text("用我的照片做一张")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.copperAccent)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 30)
                                .background(palette.copperFill)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(palette.copperStroke, lineWidth: hairline))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }

                    // Directly tappable mood morphology capsules right on the Home screen!
                    HStack(spacing: 7) {
                        ForEach(Array(pack.documents.enumerated()), id: \.element.id) { idx, doc in
                            let isSelected = (doc.id == currentDoc.id)
                            Button {
                                guard !isSelected else { return }
                                FolioHaptics.selection()
                                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.85)) {
                                    directionIndexByPack[pack.id] = idx
                                }
                                showcaseStore.ensureStageImage(pack: pack, doc: doc)
                                triggerRawInputPulse()
                            } label: {
                                Text(ArtboardWarmCopy.directionShortName(for: doc))
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? palette.primaryButtonFg : palette.primaryText)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(isSelected ? palette.primaryButtonBg : palette.ghostButtonBg)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home_mood_\(doc.id)")
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(palette.border, lineWidth: hairline)
                )
                .padding(.horizontal, horizontalMargin)

                // 3. Compact 4-scene indicator dots + quick tap to switch scenes
                HStack(spacing: 6) {
                    ForEach(Array(packs.enumerated()), id: \.element.id) { idx, scenePack in
                        let isCurrent = (idx == activeSceneIndex)
                        Button {
                            guard idx != activeSceneIndex else { return }
                            FolioHaptics.selection()
                            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.22)) {
                                activeSceneIndex = idx
                            }
                            preloadPack(scenePack)
                        } label: {
                            Capsule()
                                .fill(isCurrent ? palette.copperAccent : palette.border)
                                .frame(width: isCurrent ? 18 : 6, height: 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("切换到示例场景：\(ArtboardWarmCopy.sceneShortName(for: scenePack.scene))")
                    }
                }
                .padding(.top, 1)
            }
            .onAppear {
                preloadPack(pack)
                if packs.count > 1 {
                    preloadPack(packs[1])
                }
            }
            .onChange(of: activeSceneIndex) { _, newIdx in
                if packs.indices.contains(newIdx) {
                    preloadPack(packs[newIdx])
                }
            }
        }
    }

    private func preloadPack(_ pack: ArtboardPack) {
        if rawThumbsCache[pack.id] == nil {
            rawThumbsCache[pack.id] = showcaseStore.rawSourceThumbnails(for: pack)
        }
        for doc in pack.documents {
            showcaseStore.ensureStageImage(pack: pack, doc: doc)
        }
    }

    private func triggerRawInputPulse() {
        rawGlowPulse = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 340_000_000)
            rawGlowPulse = false
        }
    }
}

// MARK: - Home Gallery Section (Retained for Secondary / Reference Callers)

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
                        .font(.system(size: 13, weight: .semibold))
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
    public let onUseMyPhotos: (() -> Void)?

    @State private var currentPack: ArtboardPack
    @State private var directionIndex: Int = 0
    @State private var showInfoDrawer: Bool = false
    @State private var isFullScreenInspect: Bool = false
    @State private var isExporting: Bool = false
    @State private var shareItem: ArtboardShareFileItem?
    @State private var toastText: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var pullDownOffsetY: CGFloat = 0

    public init(
        pack: ArtboardPack,
        palette: DarkroomPalette,
        onUseMyPhotos: (() -> Void)? = nil
    ) {
        self.initialPack = pack
        self.palette = palette
        self.onUseMyPhotos = onUseMyPhotos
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
        isFullScreenInspect ? palette.studioInspectBg : palette.canvas
    }

    public var body: some View {
        GeometryReader { rootGeo in
            ZStack(alignment: .bottom) {
                stageBg
                    .opacity(max(0.35, 1.0 - Double(pullDownOffsetY) / Double(max(240, rootGeo.size.height * 0.65))))
                    .ignoresSafeArea()
                    .animation(reduceMotion ? .none : .easeInOut(duration: 0.22), value: isFullScreenInspect)

                VStack(spacing: 0) {
                    if !isFullScreenInspect {
                        topHeaderBar
                            .frame(height: FolioChromeLayout.topBarHeight)
                            .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                    }

                    // Main canvas stage — absolute focal point with generous breathing room + pull-down dismiss
                    stageCanvasArea
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            FolioPullDownPanSurface(
                                isEnabled: !isExporting && !showInfoDrawer && shareItem == nil,
                                availableHeight: rootGeo.size.height,
                                onOffsetChanged: { dy in
                                    pullDownOffsetY = dy
                                },
                                onCancelled: {
                                    withAnimation(.easeOut(duration: 0.22)) {
                                        pullDownOffsetY = 0
                                    }
                                },
                                onCommit: {
                                    FolioHaptics.trigger(.detent)
                                    if isFullScreenInspect {
                                        withAnimation(.easeOut(duration: 0.20)) {
                                            pullDownOffsetY = 0
                                            isFullScreenInspect = false
                                        }
                                    } else {
                                        dismiss()
                                    }
                                }
                            )
                        )

                    if !isFullScreenInspect {
                        bottomControlDeck
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                            .padding(.bottom, 16)
                    }
                }
                .offset(y: pullDownOffsetY)
                .scaleEffect(max(0.90, 1.0 - (pullDownOffsetY / max(600, rootGeo.size.height)) * 0.10))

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
                        Text("轻点画面或下拉返回")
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
        }
        .accessibilityAction(.escape) {
            if isFullScreenInspect {
                isFullScreenInspect = false
            } else {
                dismiss()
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
                .folioSheetChrome(palette: palette, detents: [.medium, .large])
        }
        .sheet(item: $shareItem) { item in
            ArtboardActivityShareView(items: [item.url])
                .ignoresSafeArea()
        }
    }

    // MARK: - Quiet Minimal 52pt Top Bar (Unified Circle Buttons & 6-Tier Type Scale)

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            Button {
                FolioHaptics.trigger(.detent)
                dismiss()
            } label: {
                FolioTopBarCircleGlyph(
                    systemName: "chevron.down",
                    palette: palette,
                    iconSize: 14,
                    iconWeight: .semibold,
                    hitAlignment: .leading
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回画廊")

            VStack(alignment: .leading, spacing: 1) {
                Text("灵感展 · 概念预览 · \(sceneShortTitle)")
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                Text(currentDirectionTitle)
                    .font(FolioType.bodySemibold)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if showcaseStore.packs.count > 1 {
                Menu {
                    ForEach(showcaseStore.packs) { pack in
                        Button {
                            FolioHaptics.trigger(.detent)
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
                            .font(FolioType.labelSemibold)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: FolioChromeLayout.topBarCircleSize)
                    .background(palette.surface.opacity(palette.isDark ? 0.92 : 0.88))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.border.opacity(0.85), lineWidth: hairline)
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }

            Button {
                FolioHaptics.trigger(.detent)
                showInfoDrawer = true
            } label: {
                FolioTopBarCircleGlyph(
                    systemName: "info",
                    palette: palette,
                    iconSize: 14,
                    iconWeight: .semibold,
                    iconColor: palette.secondaryText,
                    hitAlignment: .trailing
                )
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
                                    .font(.system(size: 13))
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
                            .font(.system(size: 13, weight: .semibold))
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

            // Primary action: jump straight into user's own photos when available, plus save/share sample
            HStack(spacing: 10) {
                if let onUseMyPhotos {
                    Button {
                        FolioHaptics.selection()
                        dismiss()
                        onUseMyPhotos()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 14, weight: .semibold))
                            Text("用我的照片做一张")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        shareFullResolutionJPEG()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "paperplane")
                                .font(.system(size: 13, weight: .semibold))
                            Text("发示例")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .padding(.horizontal, 16)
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
                } else {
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
                                .font(.system(size: 15, weight: .semibold))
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
    }

    // MARK: - Secondary Info Drawer (Gallery Darkroom Sheet — Design Rationale + Guard Details)

    private var storyAndGuardDetailsSheet: some View {
        let axes = currentDoc.direction.axes
        let faceCount = currentReport?.protectedFaceCount ?? 0

        return VStack(spacing: 0) {
            FolioSheetHeader(
                title: "设计说明与画面守护",
                subtitle: currentDoc.direction.title,
                palette: palette,
                onDismiss: { showInfoDrawer = false }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("为什么这样排")
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.secondaryText)

                        VStack(alignment: .leading, spacing: 12) {
                            Text(currentDoc.direction.why)
                                .font(FolioType.body)
                                .foregroundStyle(palette.bodyText)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)

                            Rectangle().fill(palette.border).frame(height: hairline)

                            storyDetailRow(label: "版式节奏", value: axes.layout)
                            storyDetailRow(label: "纸感气质", value: axes.material)
                            storyDetailRow(label: "字体搭配", value: axes.type)
                        }
                        .padding(16)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                    }

                    if let post = currentDoc.post {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("顺手配一句话")
                                .font(FolioType.micro)
                                .tracking(FolioType.microTracking)
                                .foregroundStyle(palette.secondaryText)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(post.caption)
                                    .font(FolioType.body)
                                    .foregroundStyle(palette.primaryText)
                                if let tags = post.hashtags, !tags.isEmpty {
                                    Text(tags.joined(separator: " "))
                                        .font(FolioType.label)
                                        .foregroundStyle(palette.copperAccent)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(palette.border, lineWidth: hairline)
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("画面守护")
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.secondaryText)

                        VStack(alignment: .leading, spacing: 12) {
                            storyDetailRow(
                                label: "笑脸与宠物避让",
                                value: faceCount > 0 ? "已悄悄让开 \(faceCount) 处" : "原图完整保留"
                            )
                            storyDetailRow(label: "原图零重绘", value: "仅做留白、取景与排版")
                            storyDetailRow(
                                label: "成片画质",
                                value: "\(Int(currentDoc.canvas.width))×\(Int(currentDoc.canvas.height)) 高清广色域"
                            )
                        }
                        .padding(16)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                    }
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func storyDetailRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(FolioType.labelSemibold)
                .foregroundStyle(palette.primaryText)
                .multilineTextAlignment(.trailing)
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

// MARK: - P0-2 Honest First-Launch Flagship Sample Detail View (Engine-Rendered, 100% Reproducible)

public struct HonestFlagshipSampleDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    public let sample: FolioHonestFirstLaunchSample
    public let palette: DarkroomPalette
    public let useNativeZoomTransition: Bool
    public let onUseThisStyle: (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void

    @State private var renderedImage: UIImage?
    @State private var isLoading: Bool = false
    @State private var pullDownOffsetY: CGFloat = 0

    public init(
        sample: FolioHonestFirstLaunchSample,
        palette: DarkroomPalette,
        useNativeZoomTransition: Bool = false,
        onUseThisStyle: @escaping (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void
    ) {
        self.sample = sample
        self.palette = palette
        self.useNativeZoomTransition = useNativeZoomTransition
        self.onUseThisStyle = onUseThisStyle
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    public var body: some View {
        GeometryReader { rootGeo in
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        FolioTopBarCircleGlyph(
                            systemName: "chevron.down",
                            palette: palette,
                            iconSize: 14,
                            iconWeight: .semibold,
                            hitAlignment: .leading
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回书架")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(sample.styleTag)
                            .font(FolioType.micro)
                            .foregroundStyle(palette.copperAccent)
                        Text(sample.title)
                            .font(FolioType.bodySemibold)
                            .foregroundStyle(palette.primaryText)
                    }

                    Spacer(minLength: 8)
                }
                .frame(height: FolioChromeLayout.topBarHeight)
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)

                GeometryReader { geo in
                    let availW = max(160, geo.size.width - 36)
                    let availH = max(200, geo.size.height - 12)
                    let fitW = min(availW, availH * 0.75)
                    let fitH = fitW / 0.75

                    ZStack {
                        if let renderedImage {
                            Image(uiImage: renderedImage)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: fitW, height: fitH)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .shadow(
                                    color: Color.black.opacity(palette.isDark ? 0.54 : 0.16),
                                    radius: 22,
                                    x: 0,
                                    y: 12
                                )
                        } else {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(palette.surface)
                                .frame(width: fitW, height: fitH)
                                .overlay(
                                    VStack(spacing: 10) {
                                        ProgressView().tint(palette.copperAccent)
                                        Text("正在付印高清样片…")
                                            .font(FolioType.label)
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .background(
                        FolioPullDownPanSurface(
                            isEnabled: !useNativeZoomTransition,
                            availableHeight: rootGeo.size.height,
                            onOffsetChanged: { dy in
                                pullDownOffsetY = dy
                            },
                            onCancelled: {
                                withAnimation(.easeOut(duration: 0.22)) {
                                    pullDownOffsetY = 0
                                }
                            },
                            onCommit: {
                                dismiss()
                            }
                        )
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 10) {
                    Text(sample.subtitle)
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)

                    Text(FolioHonestFirstLaunchSample.photoCountRuleHint)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.copperAccent)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.copperFill)
                        .clipShape(Capsule())

                    Button {
                        FolioHaptics.trigger(.detent)
                        // Record intent only; root view opens picker in fullScreenCover onDismiss to avoid modal collision!
                        onUseThisStyle(sample, .sampleDetailSheet)
                        dismiss()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 14, weight: .semibold))
                            Text("用「\(sample.styleTag)」冲我的照片")
                                .font(FolioType.bodySemibold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("honest_sample_detail_use_button")
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 10)
                .padding(.bottom, 18)
            }
            .offset(y: pullDownOffsetY)
            .scaleEffect(max(0.92, 1.0 - (pullDownOffsetY / max(600, rootGeo.size.height)) * 0.08))
            .background(
                palette.canvas
                    .opacity(max(0.35, 1.0 - Double(pullDownOffsetY) / Double(max(240, rootGeo.size.height * 0.65))))
                    .ignoresSafeArea()
            )
        }
        .accessibilityAction(.escape) {
            dismiss()
        }
        .preferredColorScheme(palette.isDark ? .dark : .light)
        .task(id: sample.id) {
            guard renderedImage == nil, !isLoading else { return }
            isLoading = true
            let snap = sample.makeSnapshot()
            let img: UIImage? = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else { return nil }
                let (cg, _) = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: false)
                return cg.map { UIImage(cgImage: $0) }
            }.value
            renderedImage = img
            isLoading = false
        }
    }
}
#endif
