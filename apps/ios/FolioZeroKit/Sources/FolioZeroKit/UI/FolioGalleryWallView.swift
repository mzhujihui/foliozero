import SwiftUI

#if canImport(UIKit)
import UIKit

/// Mechanical press style for the sole 64pt circular shutter button at the bottom of the Gallery Wall.
private struct FolioShutterButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.92 : 1.0)
            .opacity(reduceMotion && configuration.isPressed ? 0.82 : 1.0)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.12)
                    : (configuration.isPressed
                        ? .easeOut(duration: 0.08)
                        : .spring(response: 0.28, dampingFraction: 0.72)),
                value: configuration.isPressed
            )
    }
}

/// Phase 2B Gallery Wall Home:
/// - Top bar: sole `零印` brand wordmark + right `⋯` menu (appearance, privacy, demo, recommendation settings)
/// - Returning users (with saved works): staggered 2-column 3:4 gallery wall (tap -> full-screen stage;
///   long-press -> preview / share / delete) + horizontal 35mm film-canister recommendation strip
/// - Fresh install (empty state): 3 staggered curated showcase prints on the wall, each with one-tap
///   「用这种冲我的照片 →」 (zero duplicate CTA buttons, zero 200pt empty dead zones)
/// - Bottom: sole centered 64pt circular shutter button (`＋`) with Developing Copper halo + single-line
///   `离线冲洗 · 原图不出手机` privacy entry
public struct FolioGalleryWallView: View {
    @ObservedObject public var store: SurfaceStore
    @ObservedObject public var recommendationController: PhotoLibraryRecommendationController
    @ObservedObject private var showcaseStore = ArtboardShowcaseStore.shared
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let hairline: CGFloat

    public let onOpenProject: (String) -> Void
    public let onShareProject: (String) -> Void
    public let onDeleteProject: (String) -> Void
    public let onOpenNewPhotoPicker: () -> Void
    public let onSelectRecommendation: (RecommendedAlbumCard) -> Void
    public let onRequestEnableRecommendation: () -> Void
    public let onInspectShowcasePack: (ArtboardPack) -> Void
    public let onUseShowcaseStyleForMyPhotos: (ArtboardPack) -> Void
    public let onOpenPrivacy: () -> Void
    public let onOpenDemoShowcase: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renderedWallThumbnails: [String: UIImage] = [:]
    @State private var renderingProjectIds: Set<String> = []
    @State private var pendingDeleteProject: FolioProjectSummary?

    public init(
        store: SurfaceStore,
        recommendationController: PhotoLibraryRecommendationController,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        hairline: CGFloat,
        onOpenProject: @escaping (String) -> Void,
        onShareProject: @escaping (String) -> Void,
        onDeleteProject: @escaping (String) -> Void,
        onOpenNewPhotoPicker: @escaping () -> Void,
        onSelectRecommendation: @escaping (RecommendedAlbumCard) -> Void,
        onRequestEnableRecommendation: @escaping () -> Void,
        onInspectShowcasePack: @escaping (ArtboardPack) -> Void,
        onUseShowcaseStyleForMyPhotos: @escaping (ArtboardPack) -> Void,
        onOpenPrivacy: @escaping () -> Void,
        onOpenDemoShowcase: @escaping () -> Void
    ) {
        self.store = store
        self.recommendationController = recommendationController
        self.palette = palette
        self.metrics = metrics
        self.hairline = hairline
        self.onOpenProject = onOpenProject
        self.onShareProject = onShareProject
        self.onDeleteProject = onDeleteProject
        self.onOpenNewPhotoPicker = onOpenNewPhotoPicker
        self.onSelectRecommendation = onSelectRecommendation
        self.onRequestEnableRecommendation = onRequestEnableRecommendation
        self.onInspectShowcasePack = onInspectShowcasePack
        self.onUseShowcaseStyleForMyPhotos = onUseShowcaseStyleForMyPhotos
        self.onOpenPrivacy = onOpenPrivacy
        self.onOpenDemoShowcase = onOpenDemoShowcase
    }

    private var hasSavedProjects: Bool {
        !store.projectSummaries.isEmpty
    }

    private var wallColumnSpacing: CGFloat { 14 }
    private var wallHorizontalPadding: CGFloat { FolioChromeLayout.horizontalPadding }

    private var wallColumnWidth: CGFloat {
        max(132, ((metrics.containerWidth - wallHorizontalPadding * 2 - wallColumnSpacing) * 0.5).rounded(.down))
    }

    /// Picks 3 iconic curated prints for fresh-install empty state (receipt, magazine cover, park ticket).
    private var featuredShowcaseItems: [(pack: ArtboardPack, doc: ArtboardDocument, styleTag: String, caption: String)] {
        let packs = showcaseStore.packs
        let preferredIds: [(packId: String, docId: String, tag: String, title: String)] = [
            ("dinner", "dinner-receipt", "剧场小票", "今晚的小票"),
            ("checkin", "checkin-cover", "封面杂志", "午后拱窗"),
            ("park", "park-ticket", "纪念票根", "一日入场券"),
        ]
        var result: [(ArtboardPack, ArtboardDocument, String, String)] = []
        for pref in preferredIds {
            if let pack = packs.first(where: { $0.id == pref.packId }) {
                let doc = pack.documents.first(where: { $0.id == pref.docId }) ?? pack.documents.first
                if let doc {
                    result.append((pack, doc, pref.tag, pref.title))
                }
            }
        }
        if result.count < 3 {
            for pack in packs where !result.contains(where: { $0.0.id == pack.id }) {
                if let doc = pack.documents.first {
                    result.append((pack, doc, pack.scene.title, doc.direction.title))
                }
                if result.count == 3 { break }
            }
        }
        return Array(result.prefix(3))
    }

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM.dd"
        return f
    }()

    /// Compact, non-redundant metadata line for 35mm film canister cards (e.g. `06 EXP · 17:20`).
    /// Eliminates duplicate photo-count wording and prevents trailing ellipsis clipping on any screen width.
    public static func filmCanisterMetaLine(for card: RecommendedAlbumCard) -> String {
        card.compactFilmCanisterMeta()
    }

    public var body: some View {
        VStack(spacing: 0) {
            galleryTopBar
                .frame(height: FolioChromeLayout.topBarHeight)
                .padding(.horizontal, wallHorizontalPadding)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if let banner = store.statusBanner {
                        quietNoticeStrip(banner)
                            .padding(.horizontal, wallHorizontalPadding)
                    }

                    if hasSavedProjects {
                        filmCanisterRecommendationSection
                        savedWorksStaggeredWall
                    } else {
                        freshInstallShowcaseWall
                        if recommendationController.accessStatus.canReadLibrary && recommendationController.isFeatureEnabled && !recommendationController.cards.isEmpty {
                            filmCanisterRecommendationSection
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 18)
            }

            bottomShutterDock
        }
        .accessibilityIdentifier("gallery_wall_home")
        .confirmationDialog(
            "删除这组作品？",
            isPresented: Binding(
                get: { pendingDeleteProject != nil },
                set: { if !$0 { pendingDeleteProject = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = pendingDeleteProject {
                Button("删除「\(target.title)」", role: .destructive) {
                    FolioHaptics.trigger(.detent)
                    onDeleteProject(target.projectId)
                    pendingDeleteProject = nil
                }
                Button("取消", role: .cancel) {
                    pendingDeleteProject = nil
                }
            }
        } message: {
            Text("只会移除零印里的排版草稿，手机系统相册里的原图完全不受影响。")
        }
    }

    // MARK: - Minimal Top Bar (`零印` + Right 36pt Circular `⋯`)

    private var galleryTopBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 9) {
                FolioBrandMark(size: 24, color: palette.brandWord)
                Text("零印")
                    .font(FolioType.title)
                    .tracking(2.0)
                    .foregroundStyle(palette.brandWord)
            }
            .accessibilityIdentifier("gallery_wall_brand_title")

            Spacer(minLength: 8)

            Menu {
                Menu("外观") {
                    ForEach(FolioThemePreference.allCases, id: \.self) { pref in
                        Button {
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

                Button {
                    onOpenPrivacy()
                } label: {
                    Label("隐私与安心", systemImage: "checkmark.shield")
                }

                if recommendationController.accessStatus == .notDetermined {
                    Button {
                        onRequestEnableRecommendation()
                    } label: {
                        Label("开启最近胶卷推荐", systemImage: "film.stack")
                    }
                }

                Divider()

                Button {
                    onOpenDemoShowcase()
                } label: {
                    Label("翻翻 3 组小样", systemImage: "sparkles.rectangle.stack")
                }

                if !store.savedSceneStylePreferences.isEmpty {
                    Button {
                        store.clearSavedStylePreferences()
                    } label: {
                        Label("重置常用风格", systemImage: "arrow.counterclockwise")
                    }
                }
            } label: {
                FolioTopBarCircleGlyph(
                    systemName: "ellipsis",
                    palette: palette,
                    iconSize: 15,
                    iconWeight: .semibold,
                    hitAlignment: .trailing
                )
            }
            .accessibilityLabel("更多设置")
            .accessibilityIdentifier("gallery_wall_more_menu")
        }
    }

    // MARK: - Returning User: Staggered 2-Column 3:4 Gallery Wall

    private var savedWorksStaggeredWall: some View {
        let projects = store.projectSummaries
        let leftItems = projects.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        let rightItems = projects.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("展墙作品")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text("\(projects.count) 组作品")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, wallHorizontalPadding)

            HStack(alignment: .top, spacing: wallColumnSpacing) {
                VStack(spacing: 18) {
                    ForEach(leftItems) { project in
                        let slotIdx = projects.firstIndex(where: { $0.projectId == project.projectId }) ?? 0
                        savedProjectWallCard(project: project, projectIndex: slotIdx, width: wallColumnWidth)
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 18) {
                    ForEach(rightItems) { project in
                        let slotIdx = projects.firstIndex(where: { $0.projectId == project.projectId }) ?? 0
                        savedProjectWallCard(project: project, projectIndex: slotIdx, width: wallColumnWidth)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, rightItems.isEmpty ? 0 : 24)
            }
            .padding(.horizontal, wallHorizontalPadding)
        }
        .accessibilityIdentifier("gallery_wall_saved_works")
    }

    private func savedProjectWallCard(project: FolioProjectSummary, projectIndex: Int, width: CGFloat) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let countTag = project.selectedPhotoCount >= RealPhotoArtboardEngine.offlineDeckMinPhotoCount
            ? "\(project.selectedPhotoCount) 张 · 画刊"
            : "\(max(1, project.selectedPhotoCount)) 张"
        let dateStr = Self.shortDateFormatter.string(from: project.updatedAt)

        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Button {
                    FolioHaptics.trigger(.detent)
                    onOpenProject(project.projectId)
                } label: {
                    Group {
                        if let rendered = renderedWallThumbnails[project.projectId] {
                            Image(uiImage: rendered)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        } else if let coverToken = project.coverAssetToken,
                                  LocalAssetStore.shared.hasAsset(for: coverToken)
                        {
                            GradedPhotoView(
                                assetToken: coverToken,
                                grade: nil,
                                tier: .analysis
                            )
                        } else {
                            Rectangle()
                                .fill(palette.surface)
                                .overlay(
                                    Image(systemName: "photo.on.rectangle")
                                        .font(.system(size: 20, weight: .light))
                                        .foregroundStyle(palette.secondaryText)
                                )
                        }
                    }
                    .frame(width: width, height: cardH)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .shadow(
                        color: Color.black.opacity(palette.isDark ? 0.52 : 0.16),
                        radius: 16,
                        x: 0,
                        y: 10
                    )
                }
                .buttonStyle(FolioPhotoPressStyle())

                // Top-right page count badge for multi-page decks (plain Chinese: `3 页`)
                if project.selectedPhotoCount >= RealPhotoArtboardEngine.offlineDeckMinPhotoCount {
                    VStack {
                        HStack {
                            Spacer()
                            Text("\(max(3, min(9, (project.selectedPhotoCount + 1) / 2))) 页")
                                .font(FolioType.monoSemibold)
                                .monospacedDigit()
                                .foregroundStyle(palette.studioPrimaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.62))
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .padding(8)
                        }
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                // Bottom-right direct share button (subtle frosted circle, zero guesswork)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            FolioHaptics.trigger(.detent)
                            onShareProject(project.projectId)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.studioPrimaryInk)
                                .frame(width: 28, height: 28)
                                .background(Color.black.opacity(0.56))
                                .clipShape(Circle())
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(0.24), lineWidth: 0.5)
                                )
                                .padding(8)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("分享「\(project.title)」")
                        .accessibilityIdentifier("gallery_wall_share_\(project.projectId)")
                    }
                }
            }
            .frame(width: width, height: cardH)

            Button {
                FolioHaptics.trigger(.detent)
                onOpenProject(project.projectId)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.title)
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(countTag)
                            .font(FolioType.mono)
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                        Spacer(minLength: 4)
                        Text(dateStr)
                            .font(FolioType.mono)
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button {
                onOpenProject(project.projectId)
            } label: {
                Label("全屏预览", systemImage: "rectangle.portrait")
            }

            Button {
                onShareProject(project.projectId)
            } label: {
                Label("分享成片", systemImage: "square.and.arrow.up")
            }

            Divider()

            Button(role: .destructive) {
                pendingDeleteProject = project
            } label: {
                Label("删除作品", systemImage: "trash")
            }
        }
        .task(id: "\(project.projectId)|\(project.updatedAt.timeIntervalSince1970)|\(projectIndex)") {
            await renderProjectWallThumbnailIfNeeded(projectId: project.projectId, projectIndex: projectIndex)
        }
        .accessibilityLabel("\(project.title)，\(countTag)")
        .accessibilityIdentifier("gallery_wall_project_\(project.projectId)")
    }

    private func renderProjectWallThumbnailIfNeeded(projectId: String, projectIndex: Int) async {
        guard renderedWallThumbnails[projectId] == nil, !renderingProjectIds.contains(projectId) else { return }
        guard var snap = store.loadPersistedSnapshot(projectId: projectId),
              !snap.eligibleFrames.isEmpty
        else { return }

        // Avoid identical-looking adjacent wall covers when multiple saved rolls share the same default cover photo & pack.
        let projects = store.projectSummaries
        if projectIndex > 0, let myCover = snap.coverAssetToken ?? snap.eligibleFrames.first?.assetToken {
            let myHash = LocalAssetStore.shared.contentHash(for: myCover) ?? myCover
            let curDraft = snap.resolvedArtboardDraft()
            let myPack = curDraft.stylePack ?? FolioStylePack.inferred(from: curDraft.layoutKind)
            var earlierMatches = 0
            for prevIdx in 0..<projectIndex {
                let prevSummary = projects[prevIdx]
                let prevHash = prevSummary.coverAssetToken.flatMap { LocalAssetStore.shared.contentHash(for: $0) } ?? prevSummary.coverAssetToken
                if prevHash == myHash {
                    earlierMatches += 1
                }
            }
            if earlierMatches > 0 {
                // First try alternating to another distinct eligible frame inside this roll if user hasn't locked the cover
                let eligible = snap.eligibleFrames
                if snap.userLockedCoverToken == nil, eligible.count > 1 {
                    let altFrame = eligible[earlierMatches % eligible.count]
                    snap.userLockedCoverToken = altFrame.assetToken
                }
                // Also diversify visual style pack on display card if default pack collided
                let allPacks = FolioStylePack.allCases
                if let curIdx = allPacks.firstIndex(of: myPack) {
                    var draft = snap.resolvedArtboardDraft()
                    let nextPack = allPacks[(curIdx + earlierMatches) % allPacks.count]
                    draft.stylePack = nextPack
                    draft.layoutKind = nextPack.primaryLayout
                    snap.artboardDraft = draft
                }
            }
        }

        renderingProjectIds.insert(projectId)
        defer { renderingProjectIds.remove(projectId) }

        let snapshotForRender = snap
        let uiImg: UIImage? = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snapshotForRender) else { return nil }
            let (cg, _) = RealPhotoArtboardEngine.render(
                output: output,
                scale: 0.36,
                strict: false,
                preferAnalysisTier: true
            )
            return cg.map { UIImage(cgImage: $0) }
        }.value

        if let uiImg {
            renderedWallThumbnails[projectId] = uiImg
        }
    }

    // MARK: - Horizontal 35mm Film Canister Strip ("最近 · 可冲洗胶卷")

    @ViewBuilder
    private var filmCanisterRecommendationSection: some View {
        let canRead = recommendationController.accessStatus.canReadLibrary && recommendationController.isFeatureEnabled
        if canRead && !recommendationController.cards.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("最近 · \(recommendationController.cards.count) 卷可冲洗")
                        .font(FolioType.micro)
                        .tracking(FolioType.microTracking)
                        .foregroundStyle(palette.secondaryText)
                    Rectangle()
                        .fill(palette.border)
                        .frame(height: hairline)
                }
                .padding(.horizontal, wallHorizontalPadding)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(recommendationController.cards.enumerated()), id: \.element.id) { idx, card in
                            filmCanisterCard(card: card, rollNumber: idx + 1)
                        }
                    }
                    .padding(.horizontal, wallHorizontalPadding)
                    .padding(.vertical, 2)
                }
            }
            .accessibilityIdentifier("gallery_wall_film_canisters")
        } else if recommendationController.accessStatus == .notDetermined {
            Button {
                FolioHaptics.trigger(.detent)
                onRequestEnableRecommendation()
            } label: {
                HStack(spacing: 10) {
                    filmSpoolGlyph
                    VStack(alignment: .leading, spacing: 2) {
                        Text("最近 · 自动发现可冲洗胶卷")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                        Text("按时间地点自动成卷，点一卷直进舞台")
                            .font(FolioType.micro)
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.border, lineWidth: hairline)
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, wallHorizontalPadding)
            .accessibilityIdentifier("gallery_wall_rec_opt_in")
        }
    }

    private func filmCanisterCard(card: RecommendedAlbumCard, rollNumber: Int) -> some View {
        Button {
            FolioHaptics.trigger(.detent)
            onSelectRecommendation(card)
        } label: {
            HStack(spacing: 0) {
                // Left darkroom film canister cap (clean sprocket markers without cryptic `R01` jargon)
                VStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(palette.studioPrimaryInk.opacity(0.28))
                            .frame(width: 6, height: 4)
                    }
                    Spacer(minLength: 2)
                    Text(String(format: "%02d", rollNumber))
                        .font(FolioType.monoSemibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.studioCopperInk)
                }
                .padding(.vertical, 8)
                .frame(width: 30, height: 76)
                .background(palette.filmStripRail)

                // Film tongue preview strip
                HStack(spacing: 10) {
                    Group {
                        if let thumbCG = recommendationController.cachedThumbnail(for: card.coverLocalIdentifier) {
                            Image(uiImage: UIImage(cgImage: thumbCG))
                                .resizable()
                                .scaledToFill()
                        } else {
                            Rectangle()
                                .fill(palette.ghostButtonBg)
                                .overlay(
                                    Image(systemName: "film")
                                        .font(.system(size: 14, weight: .light))
                                        .foregroundStyle(palette.secondaryText)
                                )
                        }
                    }
                    .frame(width: 48, height: 60)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        Text(card.title)
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)

                        Text(Self.filmCanisterMetaLine(for: card))
                            .font(FolioType.mono)
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(minWidth: 108, alignment: .leading)
                    .padding(.trailing, 4)
                }
                .padding(.horizontal, 10)
                .frame(height: 76)
                .background(palette.surface)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.34 : 0.08),
                radius: 10,
                x: 0,
                y: 5
            )
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel("冲洗胶卷：\(card.title)，\(card.totalClusterPhotoCount) 张")
    }

    private var filmSpoolGlyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.filmStripRail)
                .frame(width: 30, height: 34)
            Circle()
                .stroke(palette.studioCopperInk, lineWidth: 1.5)
                .frame(width: 14, height: 14)
            Circle()
                .fill(palette.studioCopperInk)
                .frame(width: 4, height: 4)
        }
    }

    // MARK: - Fresh Install Empty State: 3 Staggered Curated Prints on the Wall (Zero Dead Space, Zero Duplicate CTAs)

    private var freshInstallShowcaseWall: some View {
        let items = featuredShowcaseItems
        let colW = wallColumnWidth

        return VStack(alignment: .leading, spacing: 14) {
            // Concise gallery header (no verbose manual copy, no duplicate buttons)
            HStack(alignment: .firstTextBaseline) {
                Text("展墙样片")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text("3 组样片")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, wallHorizontalPadding)

            if items.count >= 3 {
                // Staggered 2-column wall hanging 3 curated 3:4 prints:
                // Left column: Print #1 + Print #3; Right column (offset +28pt): Print #2
                HStack(alignment: .top, spacing: wallColumnSpacing) {
                    VStack(spacing: 18) {
                        showcaseWallPrintCard(
                            pack: items[0].pack,
                            doc: items[0].doc,
                            styleTag: items[0].styleTag,
                            caption: items[0].caption,
                            width: colW
                        )
                        showcaseWallPrintCard(
                            pack: items[2].pack,
                            doc: items[2].doc,
                            styleTag: items[2].styleTag,
                            caption: items[2].caption,
                            width: colW
                        )
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 18) {
                        showcaseWallPrintCard(
                            pack: items[1].pack,
                            doc: items[1].doc,
                            styleTag: items[1].styleTag,
                            caption: items[1].caption,
                            width: colW
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 28)
                }
                .padding(.horizontal, wallHorizontalPadding)
            } else {
                HStack(alignment: .top, spacing: wallColumnSpacing) {
                    ForEach(Array(items.enumerated()), id: \.element.doc.id) { _, item in
                        showcaseWallPrintCard(
                            pack: item.pack,
                            doc: item.doc,
                            styleTag: item.styleTag,
                            caption: item.caption,
                            width: colW
                        )
                    }
                }
                .padding(.horizontal, wallHorizontalPadding)
            }
        }
        .accessibilityIdentifier("gallery_wall_first_launch_samples")
    }

    private func showcaseWallPrintCard(
        pack: ArtboardPack,
        doc: ArtboardDocument,
        styleTag: String,
        caption: String,
        width: CGFloat
    ) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let image = showcaseStore.stageImages[doc.id] ?? showcaseStore.thumbnails[doc.id]

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                FolioHaptics.trigger(.detent)
                onInspectShowcasePack(pack)
            } label: {
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(palette.surface)
                            ProgressView().tint(palette.copperAccent)
                        }
                    }
                }
                .frame(width: width, height: cardH)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .shadow(
                    color: Color.black.opacity(palette.isDark ? 0.54 : 0.16),
                    radius: 18,
                    x: 0,
                    y: 10
                )
            }
            .buttonStyle(FolioPhotoPressStyle())
            .onAppear {
                showcaseStore.ensureThumbnail(pack: pack, doc: doc)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(caption)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(styleTag)
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)

            Button {
                FolioHaptics.trigger(.detent)
                onUseShowcaseStyleForMyPhotos(pack)
            } label: {
                HStack(spacing: 4) {
                    Text("用这种冲我的照片")
                        .font(FolioType.micro)
                        .lineLimit(1)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(palette.copperAccent)
                .padding(.horizontal, 9)
                .frame(minHeight: 28)
                .background(palette.copperFill)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(palette.copperStroke, lineWidth: hairline)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("用「\(caption)」风格冲我的照片")
        }
    }

    // MARK: - Bottom Sole 64pt Circular Shutter Button (`＋`) + Single-Line Offline Privacy Footnote

    private var bottomShutterDock: some View {
        VStack(spacing: 10) {
            Button {
                FolioHaptics.trigger(.detent)
                onOpenNewPhotoPicker()
            } label: {
                ZStack {
                    // Subtle Developing Copper optical glow halo
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    palette.copperAccent.opacity(palette.isDark ? 0.28 : 0.18),
                                    Color.clear,
                                ],
                                center: .center,
                                startRadius: 22,
                                endRadius: 42
                            )
                        )
                        .frame(width: 82, height: 82)

                    // Outer 64pt Developing Copper shutter ring
                    Circle()
                        .stroke(palette.copperAccent, lineWidth: 1.8)
                        .frame(width: 64, height: 64)
                        .background(
                            Circle().fill(palette.canvas.opacity(0.92))
                        )

                    // Inner 52pt mechanical shutter plunger
                    Circle()
                        .fill(palette.primaryButtonBg)
                        .frame(width: 52, height: 52)
                        .shadow(
                            color: Color.black.opacity(palette.isDark ? 0.48 : 0.18),
                            radius: 10,
                            x: 0,
                            y: 5
                        )

                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(palette.primaryButtonFg)
                }
                .frame(width: 72, height: 72)
                .contentShape(Circle())
            }
            .buttonStyle(FolioShutterButtonStyle())
            .accessibilityLabel("挑选照片，开始冲洗")
            .accessibilityIdentifier("gallery_wall_shutter_button")

            Button {
                onOpenPrivacy()
            } label: {
                Text("离线冲洗 · 原图不出手机")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                    .frame(minHeight: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("离线冲洗，原图不出手机，点此查看隐私详情")
            .accessibilityIdentifier("gallery_wall_privacy_footnote")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(palette.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.border.opacity(0.45))
                .frame(height: hairline)
        }
    }

    private func quietNoticeStrip(_ text: String) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(FolioType.label)
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                store.setStatusBanner(nil)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.copperStroke, lineWidth: hairline)
        )
    }
}
#endif
