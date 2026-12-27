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
    public let onInspectHonestSample: (FolioHonestFirstLaunchSample) -> Void
    public let onUseHonestSampleStyle: (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void
    public let onOpenConceptGallery: () -> Void
    public let onOpenPrivacy: () -> Void
    public let onOpenDemoShowcase: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renderedWallThumbnails: [String: UIImage] = [:]
    @State private var resolvedWallPageCounts: [String: Int] = [:]
    @State private var renderingProjectIds: Set<String> = []
    @State private var renderedSampleThumbnails: [String: UIImage] = [:]
    @State private var renderingSampleIds: Set<String> = []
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
        onInspectShowcasePack: @escaping (ArtboardPack) -> Void = { _ in },
        onInspectHonestSample: @escaping (FolioHonestFirstLaunchSample) -> Void = { _ in },
        onUseHonestSampleStyle: @escaping (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void = { _, _ in },
        onOpenConceptGallery: @escaping () -> Void = {},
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
        self.onInspectHonestSample = onInspectHonestSample
        self.onUseHonestSampleStyle = onUseHonestSampleStyle
        self.onOpenConceptGallery = onOpenConceptGallery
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

    /// Three engine-rendered flagship samples for fresh-install empty state (100% reproducible on user photos).
    private var honestFirstLaunchSamples: [FolioHonestFirstLaunchSample] {
        FolioHonestFirstLaunchSample.flagshipSamples
    }

    /// Disambiguates duplicate gallery wall titles deterministically so same-scene works stay distinguishable.
    public static func disambiguatedWallTitles(for projects: [FolioProjectSummary]) -> [String: String] {
        var totalsByBase: [String: Int] = [:]
        for project in projects {
            totalsByBase[project.title, default: 0] += 1
        }
        var seenByBase: [String: Int] = [:]
        var result: [String: String] = [:]
        for project in projects {
            let base = project.title
            if (totalsByBase[base] ?? 0) > 1 {
                let order = (seenByBase[base] ?? 0) + 1
                seenByBase[base] = order
                result[project.projectId] = order == 1 ? base : "\(base) · \(order)"
            } else {
                result[project.projectId] = base
            }
        }
        return result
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
                        if recommendationController.accessStatus.canReadLibrary
                            && recommendationController.isFeatureEnabled
                            && !recommendationController.isMaskedInBackground
                            && !recommendationController.cards.isEmpty {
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

                if !showcaseStore.packs.isEmpty {
                    Button {
                        onOpenConceptGallery()
                    } label: {
                        Label("灵感展（概念预览）", systemImage: "ticket")
                    }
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
        let displayTitles = Self.disambiguatedWallTitles(for: projects)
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
                        savedProjectWallCard(
                            project: project,
                            displayTitle: displayTitles[project.projectId] ?? project.title,
                            width: wallColumnWidth
                        )
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 18) {
                    ForEach(rightItems) { project in
                        savedProjectWallCard(
                            project: project,
                            displayTitle: displayTitles[project.projectId] ?? project.title,
                            width: wallColumnWidth
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, rightItems.isEmpty ? 0 : 24)
            }
            .padding(.horizontal, wallHorizontalPadding)
        }
        .accessibilityIdentifier("gallery_wall_saved_works")
    }

    private func savedProjectWallCard(project: FolioProjectSummary, displayTitle: String, width: CGFloat) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let realDeckPages = resolvedWallPageCounts[project.projectId]
            ?? store.resolvedDeckPageCountByProject[project.projectId]
            ?? project.resolvedPageCount
        let isDeckMode = project.publishMode == .xiaohongshuCarousel
        let countTag: String = {
            let eligibleCount = max(1, project.selectedPhotoCount)
            let includedCount = max(1, min(eligibleCount, project.effectiveIncludedPhotoCount))
            switch project.publishMode {
            case .xiaohongshuCarousel:
                if eligibleCount > includedCount {
                    return "可用 \(eligibleCount) · 入册 \(includedCount)"
                }
                if let pages = realDeckPages, pages > 0 {
                    return "\(includedCount) 张 · \(pages) 页"
                }
                return "\(includedCount) 张 · 画刊"
            case .artboardPoster:
                return "\(eligibleCount) 张 · 画报"
            case .momentsGrid:
                return eligibleCount > includedCount
                    ? "可用 \(eligibleCount) · 入册 \(includedCount)"
                    : "\(includedCount) 张 · 九宫格"
            case .longFormZine:
                return "\(eligibleCount) 张 · 长图"
            }
        }()
        let dateStr = Self.shortDateFormatter.string(from: project.updatedAt)

        return VStack(alignment: .leading, spacing: 6) {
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

                // Top-right badge ONLY when mode is multi-page deck AND genuine page count is known (zero guessed page counts!)
                if isDeckMode, let pages = realDeckPages, pages > 1 {
                    VStack {
                        HStack {
                            Spacer()
                            Text("\(pages) 页")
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
            }
            .frame(width: width, height: cardH)

            // Clean metadata row below the artwork: left = title + format/date, right = 44pt share button (never covers the photo!)
            HStack(alignment: .center, spacing: 4) {
                Button {
                    FolioHaptics.trigger(.detent)
                    onOpenProject(project.projectId)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayTitle)
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)

                        HStack(spacing: 4) {
                            Text(countTag)
                                .font(FolioType.micro)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                            Text("·")
                                .font(FolioType.micro)
                                .foregroundStyle(palette.secondaryText.opacity(0.7))
                            Text(dateStr)
                                .font(FolioType.micro)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    FolioHaptics.trigger(.detent)
                    onShareProject(project.projectId)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 30, height: 30)
                        .background(palette.surface.opacity(palette.isDark ? 0.85 : 0.92))
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(palette.border, lineWidth: hairline)
                        )
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("分享「\(displayTitle)」")
                .accessibilityIdentifier("gallery_wall_share_\(project.projectId)")
            }
            .padding(.leading, 2)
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
        .task(id: "\(project.projectId)|\(project.updatedAt.timeIntervalSince1970)|\(project.publishMode.rawValue)") {
            await renderProjectWallThumbnailIfNeeded(projectId: project.projectId)
        }
        .accessibilityLabel("\(displayTitle)，\(countTag)")
        .accessibilityIdentifier("gallery_wall_project_\(project.projectId)")
    }

    private func renderProjectWallThumbnailIfNeeded(projectId: String) async {
        guard !renderingProjectIds.contains(projectId) else { return }
        guard let snap = store.loadPersistedSnapshot(projectId: projectId),
              !snap.eligibleFrames.isEmpty
        else { return }

        // Single source of truth: NEVER mutate cover photo or style pack on the wall!
        // Always render the genuine active artifact (deck page 1 for multi-page deck, resolved single artboard otherwise).
        renderingProjectIds.insert(projectId)
        defer { renderingProjectIds.remove(projectId) }

        let snapshotForRender = snap
        let result: (image: UIImage?, realDeckPageCount: Int?) = await Task.detached(priority: .utility) { () -> (UIImage?, Int?) in
            let isNativeDeck = snapshotForRender.publishMode == .xiaohongshuCarousel
                && ((snapshotForRender.curatedArtboardDeck?.pages.isEmpty == false)
                    || RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: snapshotForRender))
            if isNativeDeck,
               let deckOutputs = RealPhotoArtboardEngine.buildDeckOutputs(from: snapshotForRender),
               let firstPage = deckOutputs.first
            {
                let (cg, _) = RealPhotoArtboardEngine.render(
                    output: firstPage,
                    scale: 0.36,
                    strict: false,
                    preferAnalysisTier: true
                )
                return (cg.map { UIImage(cgImage: $0) }, deckOutputs.count)
            }
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snapshotForRender) else {
                return (nil, nil)
            }
            let (cg, _) = RealPhotoArtboardEngine.render(
                output: output,
                scale: 0.36,
                strict: false,
                preferAnalysisTier: true
            )
            let slideCount: Int? = snapshotForRender.publishMode == .xiaohongshuCarousel
                ? RealPhotoArtboardEngine.resolvedDeckPageCount(for: snapshotForRender, renderedPageCount: nil)
                : nil
            return (cg.map { UIImage(cgImage: $0) }, slideCount)
        }.value

        if let uiImg = result.image {
            renderedWallThumbnails[projectId] = uiImg
        }
        if let pageCount = result.realDeckPageCount, pageCount > 0 {
            resolvedWallPageCounts[projectId] = pageCount
            store.recordResolvedDeckPageCount(pageCount, forProjectId: projectId)
        }
    }

    // MARK: - Horizontal 35mm Film Canister Strip ("最近 · 可冲洗胶卷")

    @ViewBuilder
    private var filmCanisterRecommendationSection: some View {
        let canRead = recommendationController.accessStatus.canReadLibrary
            && recommendationController.isFeatureEnabled
            && !recommendationController.isMaskedInBackground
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

    // MARK: - Fresh Install Empty State: 3 Honest Flagship Samples Directly Rendered by Core Engine

    private var freshInstallShowcaseWall: some View {
        let samples = honestFirstLaunchSamples
        let colW = wallColumnWidth

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("可复刻样片")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text("3 套旗舰流派")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, wallHorizontalPadding)

            if samples.count >= 3 {
                HStack(alignment: .top, spacing: wallColumnSpacing) {
                    VStack(spacing: 18) {
                        honestSampleWallPrintCard(sample: samples[0], width: colW)
                        honestSampleWallPrintCard(sample: samples[2], width: colW)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 18) {
                        honestSampleWallPrintCard(sample: samples[1], width: colW)
                        firstLaunchPhotoCountRuleCard(width: colW)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 28)
                }
                .padding(.horizontal, wallHorizontalPadding)
            }
        }
        .accessibilityIdentifier("gallery_wall_first_launch_samples")
    }

    private func honestSampleWallPrintCard(
        sample: FolioHonestFirstLaunchSample,
        width: CGFloat
    ) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let image = renderedSampleThumbnails[sample.id]

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                FolioHaptics.trigger(.detent)
                onInspectHonestSample(sample)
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
            .task(id: sample.id) {
                await renderHonestSampleThumbnailIfNeeded(sample)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(sample.title)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(sample.styleTag)
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)

            Button {
                FolioHaptics.trigger(.detent)
                onUseHonestSampleStyle(sample, .galleryWallCard)
            } label: {
                HStack(spacing: 4) {
                    Text("用这种冲我的照片")
                        .font(FolioType.micro)
                        .lineLimit(1)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(palette.copperAccent)
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(palette.copperFill)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(palette.copperStroke, lineWidth: hairline)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("用「\(sample.styleTag)」冲我的照片")
            .accessibilityIdentifier("honest_sample_use_\(sample.stylePack.rawValue)")
        }
    }

    private func firstLaunchPhotoCountRuleCard(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("选图规则")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.copperAccent)

                Text(FolioHonestFirstLaunchSample.photoCountRuleHint)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                Text(FolioHonestFirstLaunchSample.photoCountRuleFootnote)
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: width, alignment: .leading)
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )
            .accessibilityIdentifier("first_launch_photo_rule_card")

            if !showcaseStore.packs.isEmpty {
                Button {
                    FolioHaptics.trigger(.detent)
                    onOpenConceptGallery()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                        Text("灵感展 · 概念预览")
                            .font(FolioType.micro)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .frame(width: width, height: 36)
                    .background(palette.surface.opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("first_launch_concept_gallery_entry")
            }
        }
    }

    private func renderHonestSampleThumbnailIfNeeded(_ sample: FolioHonestFirstLaunchSample) async {
        guard renderedSampleThumbnails[sample.id] == nil, !renderingSampleIds.contains(sample.id) else { return }
        renderingSampleIds.insert(sample.id)
        defer { renderingSampleIds.remove(sample.id) }

        let snap = sample.makeSnapshot()
        let uiImg: UIImage? = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else { return nil }
            let (cg, _) = RealPhotoArtboardEngine.render(
                output: output,
                scale: 0.44,
                strict: false,
                preferAnalysisTier: true
            )
            return cg.map { UIImage(cgImage: $0) }
        }.value

        if let uiImg {
            renderedSampleThumbnails[sample.id] = uiImg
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
