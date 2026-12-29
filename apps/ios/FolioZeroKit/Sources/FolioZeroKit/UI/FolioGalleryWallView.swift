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
    public let sampleZoomNamespace: Namespace.ID
    public let lastOpenedProjectId: String?
    public let frozenOrderDuringReturn: [FolioProjectSummary]?

    public let onOpenProject: (String) -> Void
    public let onShareProject: (String) -> Void
    public let onDeleteProject: (String) -> Void
    public let onOpenNewPhotoPicker: () -> Void
    public let onSelectRecommendation: (RecommendedAlbumCard) -> Void
    public let onRequestEnableRecommendation: () -> Void
    public let onInspectShowcasePack: (ArtboardPack) -> Void
    public let onInspectHonestSample: (FolioHonestFirstLaunchSample, Bool) -> Void
    public let onUseHonestSampleStyle: (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void
    public let onOpenConceptGallery: () -> Void
    public let onOpenPrivacy: () -> Void
    public let onOpenDemoShowcase: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var renderedWallThumbnails: [String: (summarySig: String, coverId: String, image: UIImage)] = [:]
    @State private var liveLayoutIdentityByProject: [String: (summarySig: String, layoutId: String)] = [:]
    @State private var longFormOverflowByProject: [String: Bool] = [:]
    @State private var resolvedWallPageCounts: [String: (layoutId: String, count: Int)] = [:]
    @State private var renderingCoverKeys: Set<String> = []
    @State private var visibleProjectIds: Set<String> = []
    @State private var isScrolledToTop: Bool = true
    @State private var fontRefreshGeneration: Int = ArtboardFontRegistry.fontGeneration
    @State private var renderedSampleThumbnails: [String: UIImage] = [:]
    @State private var renderingSampleIds: Set<String> = []
    @State private var pendingDeleteProject: FolioProjectSummary?

    public init(
        store: SurfaceStore,
        recommendationController: PhotoLibraryRecommendationController,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        hairline: CGFloat,
        sampleZoomNamespace: Namespace.ID,
        lastOpenedProjectId: String? = nil,
        frozenOrderDuringReturn: [FolioProjectSummary]? = nil,
        onOpenProject: @escaping (String) -> Void,
        onShareProject: @escaping (String) -> Void,
        onDeleteProject: @escaping (String) -> Void,
        onOpenNewPhotoPicker: @escaping () -> Void,
        onSelectRecommendation: @escaping (RecommendedAlbumCard) -> Void,
        onRequestEnableRecommendation: @escaping () -> Void,
        onInspectShowcasePack: @escaping (ArtboardPack) -> Void = { _ in },
        onInspectHonestSample: @escaping (FolioHonestFirstLaunchSample, Bool) -> Void = { _, _ in },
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
        self.sampleZoomNamespace = sampleZoomNamespace
        self.lastOpenedProjectId = lastOpenedProjectId
        self.frozenOrderDuringReturn = frozenOrderDuringReturn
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
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                galleryTopBar
                    .frame(height: FolioChromeLayout.topBarHeight)
                    .padding(.horizontal, wallHorizontalPadding)

                ScrollViewReader { scrollProxy in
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
                        // Generous bottom clearance covering the floating fading shutter + privacy footnote + safe area
                        // so the last card's title, quick share & privacy entry scroll completely into clear tappable space!
                        .padding(.bottom, 142)
                    }
                    .observeListTopIfAvailable { atTop in
                        isScrolledToTop = atTop
                    }
                    .observeScrollIdleIfAvailable {
                        FolioMemoryCoverCache.shared.trimPreserving(projectIds: visibleProjectIds)
                        FolioDiskCoverCache.shared.trimToBudget()
                    }
                    .onChange(of: frozenOrderDuringReturn == nil) { _, didReleaseFreeze in
                        guard didReleaseFreeze,
                              let targetId = lastOpenedProjectId,
                              store.projectSummaries.contains(where: { $0.projectId == targetId })
                        else { return }
                        withAnimation(reduceMotion ? .none : .easeInOut(duration: 0.28)) {
                            scrollProxy.scrollTo(targetId, anchor: .center)
                        }
                    }
                }
            }

            bottomShutterDock
        }
        .accessibilityIdentifier("gallery_wall_home")
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            let nextGen = ArtboardFontRegistry.fontGeneration
            if nextGen != fontRefreshGeneration {
                fontRefreshGeneration = nextGen
            }
        }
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
                    .font(FolioType.brandWordmark)
                    .tracking(2.2)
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
        // During return transition, freeze card layout order while showing each card's latest updated cover!
        let liveById = Dictionary(uniqueKeysWithValues: store.projectSummaries.map { ($0.projectId, $0) })
        let projects: [FolioProjectSummary] = {
            if let frozen = frozenOrderDuringReturn {
                return frozen.compactMap { liveById[$0.projectId] ?? $0 }
            }
            return store.projectSummaries
        }()
        let displayTitles = Self.disambiguatedWallTitles(for: projects)
        let leftItems = projects.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        let rightItems = projects.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let indexById = Dictionary(uniqueKeysWithValues: projects.enumerated().map { ($0.element.projectId, $0.offset) })

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的书架")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text("共 \(projects.count) 期")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, wallHorizontalPadding)

            HStack(alignment: .top, spacing: wallColumnSpacing) {
                LazyVStack(spacing: 18) {
                    ForEach(Array(leftItems.enumerated()), id: \.element.id) { idx, project in
                        savedProjectWallCard(
                            project: project,
                            displayTitle: displayTitles[project.projectId] ?? project.title,
                            width: wallColumnWidth,
                            isPriority: idx < 2,
                            orderedIndex: indexById[project.projectId] ?? (idx * 2),
                            allProjects: projects
                        )
                        .id(project.projectId)
                    }
                }
                .frame(maxWidth: .infinity)

                LazyVStack(spacing: 18) {
                    ForEach(Array(rightItems.enumerated()), id: \.element.id) { idx, project in
                        savedProjectWallCard(
                            project: project,
                            displayTitle: displayTitles[project.projectId] ?? project.title,
                            width: wallColumnWidth,
                            isPriority: idx < 2,
                            orderedIndex: indexById[project.projectId] ?? (idx * 2 + 1),
                            allProjects: projects
                        )
                        .id(project.projectId)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, rightItems.isEmpty ? 0 : 24)
            }
            .padding(.horizontal, wallHorizontalPadding)
        }
        .accessibilityIdentifier("gallery_wall_saved_works")
    }

    private func savedProjectWallCard(
        project: FolioProjectSummary,
        displayTitle: String,
        width: CGFloat,
        isPriority: Bool = false,
        orderedIndex: Int = 0,
        allProjects: [FolioProjectSummary] = []
    ) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let summarySig = "\(project.outputIdentity ?? "")|\(project.publishMode.rawValue)|\(project.updatedAt.timeIntervalSince1970)"
        let liveLayoutId: String = {
            if let live = liveLayoutIdentityByProject[project.projectId], live.summarySig == summarySig {
                return live.layoutId
            }
            return project.outputIdentity ?? ""
        }()
        let expectedCoverId: String = {
            if !liveLayoutId.isEmpty {
                return FolioOutputIdentity(
                    projectId: project.projectId,
                    projectRevision: 0,
                    publishMode: project.publishMode,
                    layoutIdentity: liveLayoutId
                ).coverIdentity(maxPixelEdge: 600)
            }
            return ""
        }()
        let cachedMemEntry: FolioMemoryCoverCache.Entry? = {
            guard !expectedCoverId.isEmpty else { return nil }
            return FolioMemoryCoverCache.shared.entry(forProjectId: project.projectId, coverIdentity: expectedCoverId)
        }()
        let renderedThumb: UIImage? = {
            if let entry = cachedMemEntry {
                return entry.image
            }
            if let local = renderedWallThumbnails[project.projectId],
               local.summarySig == summarySig,
               expectedCoverId.isEmpty || local.coverId == expectedCoverId
            {
                return local.image
            }
            return nil
        }()
        let realDeckPages: Int? = {
            if let memCount = cachedMemEntry?.resolvedPageCount, memCount > 0 {
                return memCount
            }
            if let local = resolvedWallPageCounts[project.projectId],
               liveLayoutId.isEmpty || local.layoutId == liveLayoutId
            {
                return local.count
            }
            if let storeCount = store.resolvedDeckPageCount(
                forProjectId: project.projectId,
                expectedIdentity: liveLayoutId.isEmpty ? nil : liveLayoutId
            ) {
                return storeCount
            }
            return project.resolvedPageCount
        }()
        let isLongFormOverflow = cachedMemEntry?.isLongFormOverflow ?? (longFormOverflowByProject[project.projectId] ?? false)
        let isDeckMode = project.publishMode == .xiaohongshuCarousel
        let isLongFormMode = project.publishMode == .longFormZine
        let countTag: String = {
            let eligibleCount = max(1, project.selectedPhotoCount)
            let includedCount = max(1, min(eligibleCount, project.effectiveIncludedPhotoCount))
            switch project.publishMode {
            case .xiaohongshuCarousel:
                if eligibleCount > includedCount {
                    if let pages = realDeckPages, pages > 0 {
                        return "可用 \(eligibleCount) · 入册 \(includedCount) · \(pages) 页"
                    }
                    return "可用 \(eligibleCount) · 入册 \(includedCount)"
                }
                if let pages = realDeckPages, pages > 0 {
                    return "\(includedCount) 张 · \(pages) 页"
                }
                return "\(includedCount) 张 · 编排中"
            case .artboardPoster:
                return "\(eligibleCount) 张 · 画报"
            case .momentsGrid:
                return eligibleCount > includedCount
                    ? "可用 \(eligibleCount) · 入册 \(includedCount)"
                    : "\(includedCount) 张 · 九宫格"
            case .longFormZine:
                return isLongFormOverflow ? "\(eligibleCount) 张 · 长图待调整" : "\(eligibleCount) 张 · 长图"
            }
        }()
        let dateStr = Self.shortDateFormatter.string(from: project.updatedAt)
        let taskKey = "\(project.projectId)|\(summarySig)|fg\(fontRefreshGeneration)"

        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Button {
                    onOpenProject(project.projectId)
                } label: {
                    Group {
                        if let rendered = renderedThumb {
                            Image(uiImage: rendered)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        } else {
                            // Never flash raw ungraded photo or wrong-mode cover: show clean same-size paper card while rendering
                            ZStack {
                                Rectangle()
                                    .fill(palette.surface)
                                VStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(palette.secondaryText)
                                    Text("更新中")
                                        .font(FolioType.micro)
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                    }
                    .frame(width: width, height: cardH)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .stroke(
                                palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.05),
                                lineWidth: 1.0 / max(1.0, displayScale)
                            )
                    )
                    .shadow(
                        color: Color.black.opacity(palette.isDark ? 0.36 : 0.10),
                        radius: 10,
                        x: 0,
                        y: 6
                    )
                }
                .buttonStyle(FolioPhotoPressStyle())

                // Top-right badge: genuine multi-page count OR long-form badge (never guessed page count!)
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
                } else if isLongFormMode {
                    VStack {
                        HStack {
                            Spacer()
                            Text(isLongFormOverflow ? "长图 · 待调整" : "长图")
                                .font(FolioType.monoSemibold)
                                .foregroundStyle(palette.studioPrimaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(isLongFormOverflow ? palette.copperAccent.opacity(0.92) : Color.black.opacity(0.62))
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .padding(8)
                        }
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: cardH)

            // Clean editorial catalog row below the artwork:
            // Row 1: Developing Copper sequential issue eyebrow (`No.009`) + date (`12.29`)
            // Row 2: Full-width readable title (zero truncation against issue number!) + metadata count
            HStack(alignment: .center, spacing: 2) {
                Button {
                    onOpenProject(project.projectId)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            if let issueTag = project.formattedIssueNumber {
                                Text(issueTag)
                                    .font(FolioType.monoSemibold)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.copperAccent)
                                    .lineLimit(1)
                                Text("·")
                                    .font(FolioType.micro)
                                    .foregroundStyle(palette.secondaryText.opacity(0.65))
                            }
                            Text(dateStr)
                                .font(FolioType.micro)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }

                        Text(displayTitle)
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)

                        Text(countTag)
                            .font(FolioType.micro)
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    onShareProject(project.projectId)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 34, height: 44, alignment: .trailing)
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
        .onAppear {
            visibleProjectIds.insert(project.projectId)
            prewarmAdjacentScreen(around: orderedIndex, in: allProjects)
        }
        .onDisappear {
            visibleProjectIds.remove(project.projectId)
        }
        .task(id: taskKey) {
            await renderProjectWallThumbnailIfNeeded(
                projectId: project.projectId,
                summarySig: summarySig,
                priority: isPriority ? .stageHero : .selectedOrVisibleThumb
            )
        }
        .accessibilityLabel("\(displayTitle)，\(countTag)")
        .accessibilityIdentifier("gallery_wall_project_\(project.projectId)")
    }

    /// Prewarms ONLY the immediate next ~1 screen (up to 4 neighbor cards) at lowest prefetch priority.
    private func prewarmAdjacentScreen(around index: Int, in allProjects: [FolioProjectSummary]) {
        guard !allProjects.isEmpty else { return }
        let start = max(0, index + 1)
        let end = min(allProjects.count - 1, index + 4)
        guard start <= end else { return }
        for neighborIdx in start...end {
            let neighbor = allProjects[neighborIdx]
            let nSig = "\(neighbor.outputIdentity ?? "")|\(neighbor.publishMode.rawValue)|\(neighbor.updatedAt.timeIntervalSince1970)"
            if renderedWallThumbnails[neighbor.projectId]?.summarySig == nSig { continue }
            Task {
                await renderProjectWallThumbnailIfNeeded(
                    projectId: neighbor.projectId,
                    summarySig: nSig,
                    priority: .adjacentPrefetch
                )
            }
        }
    }

    private func renderProjectWallThumbnailIfNeeded(
        projectId: String,
        summarySig: String,
        priority: FolioRenderPriority = .selectedOrVisibleThumb
    ) async {
        // Load persisted snapshot off main thread so disk I/O & identity hashing never block scrolling!
        let snapOpt: FolioSnapshot? = {
            if !store.isReadOnlyDemoSession && !store.isViewingEmptyLanding && store.snapshot.tripId == projectId {
                return store.snapshot
            }
            return store.loadPersistedSnapshot(projectId: projectId)
        }()
        guard let snap = snapOpt, !snap.eligibleFrames.isEmpty else { return }

        let identity = FolioOutputIdentity.compute(from: snap)
        let coverId = identity.coverIdentity(maxPixelEdge: 600)

        // Tier 1: 0ms hot hit from bounded 12 MiB root memory cache
        if let cached = FolioMemoryCoverCache.shared.entry(forProjectId: projectId, coverIdentity: coverId) {
            liveLayoutIdentityByProject[projectId] = (summarySig, identity.layoutIdentity)
            renderedWallThumbnails[projectId] = (summarySig, coverId, cached.image)
            longFormOverflowByProject[projectId] = cached.isLongFormOverflow
            if let pages = cached.resolvedPageCount, pages > 0 {
                resolvedWallPageCounts[projectId] = (identity.layoutIdentity, pages)
                store.recordResolvedDeckPageCount(pages, forProjectId: projectId, expectedIdentity: identity.layoutIdentity)
            }
            return
        }

        let inFlightKey = "\(projectId)|\(coverId)"
        guard !renderingCoverKeys.contains(inFlightKey) else { return }
        renderingCoverKeys.insert(inFlightKey)
        defer { renderingCoverKeys.remove(inFlightKey) }

        let writeToken = FolioDiskCoverCache.shared.captureWriteToken(forProjectId: projectId)
        let isEligibleForDisk = FolioDiskCoverCache.isEligibleForDiskCache(
            snapshot: snap,
            isReadOnlyDemoSession: store.isReadOnlyDemoSession
        )

        // Tier 2: Protected 64 MiB LRU Caches disk cover cache (strictly verified against live snapshot identity & fontGeneration!)
        if isEligibleForDisk {
            let diskHit: FolioDiskCoverLoadResult? = await FolioRenderScheduler.shared.schedule(
                dedupeKey: "disk_cover|\(coverId)",
                priority: priority,
                lane: .light
            ) {
                FolioDiskCoverCache.shared.loadVerifiedCover(
                    projectId: projectId,
                    layoutIdentity: identity.layoutIdentity,
                    coverIdentity: coverId
                )
            }
            guard !Task.isCancelled else { return }
            if let diskHit {
                guard store.projectSummaries.contains(where: { $0.projectId == projectId }) else { return }
                let uiImg = UIImage(cgImage: diskHit.cgImage)
                FolioMemoryCoverCache.shared.store(
                    image: uiImg,
                    projectId: projectId,
                    layoutIdentity: identity.layoutIdentity,
                    coverIdentity: coverId,
                    resolvedPageCount: diskHit.meta.resolvedPageCount,
                    isLongFormOverflow: diskHit.meta.isLongFormOverflow
                )
                liveLayoutIdentityByProject[projectId] = (summarySig, identity.layoutIdentity)
                renderedWallThumbnails[projectId] = (summarySig, coverId, uiImg)
                longFormOverflowByProject[projectId] = diskHit.meta.isLongFormOverflow
                if let pages = diskHit.meta.resolvedPageCount, pages > 0 {
                    resolvedWallPageCounts[projectId] = (identity.layoutIdentity, pages)
                    store.recordResolvedDeckPageCount(pages, forProjectId: projectId, expectedIdentity: identity.layoutIdentity)
                }
                return
            }
        }

        // Tier 3: Bounded priority render via FolioRenderScheduler (max 1 light lane) -> hot memory + serial atomic disk write
        let snapshotForRender = snap
        let result: FolioWallCoverResult? = await FolioRenderScheduler.shared.schedule(
            dedupeKey: "render_cover|\(coverId)",
            priority: priority,
            lane: .light
        ) {
            FolioWallCoverRenderer.renderCover(for: snapshotForRender, maxPixelEdge: 600)
        }

        guard !Task.isCancelled, let result else { return }
        guard store.projectSummaries.contains(where: { $0.projectId == projectId }) else { return }
        if let latest = store.loadPersistedSnapshot(projectId: projectId) {
            guard latest.projectRevision == snap.projectRevision,
                  latest.publishMode == snap.publishMode
            else { return }
        }

        if let cg = result.cgImage {
            let uiImg = UIImage(cgImage: cg)
            FolioMemoryCoverCache.shared.store(
                image: uiImg,
                projectId: projectId,
                layoutIdentity: result.layoutIdentity,
                coverIdentity: result.coverIdentity,
                resolvedPageCount: result.resolvedPageCount,
                isLongFormOverflow: result.isLongFormOverflow
            )
            if isEligibleForDisk {
                FolioDiskCoverCache.shared.storeCoverAsync(
                    cgImage: cg,
                    projectId: projectId,
                    layoutIdentity: result.layoutIdentity,
                    coverIdentity: result.coverIdentity,
                    resolvedPageCount: result.resolvedPageCount,
                    isLongFormOverflow: result.isLongFormOverflow,
                    writeToken: writeToken
                )
            }
            liveLayoutIdentityByProject[projectId] = (summarySig, result.layoutIdentity)
            renderedWallThumbnails[projectId] = (summarySig, result.coverIdentity, uiImg)
        }
        longFormOverflowByProject[projectId] = result.isLongFormOverflow
        if let pageCount = result.resolvedPageCount, pageCount > 0 {
            resolvedWallPageCounts[projectId] = (result.layoutIdentity, pageCount)
            store.recordResolvedDeckPageCount(pageCount, forProjectId: projectId, expectedIdentity: result.layoutIdentity)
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
                    Text("最近 · \(recommendationController.cards.count) 卷待付印")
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
                        Text("最近 · 自动发现待付印胶卷")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                        Text("按时间地点自动成卷，点一卷直进校样台")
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
        .accessibilityLabel("付印胶卷：\(card.title)，\(card.totalClusterPhotoCount) 张")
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
                Text("零印刊格样册")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text("3 种自有刊格")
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
                let useZoom = !reduceMotion
                onInspectHonestSample(sample, useZoom)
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
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .stroke(
                            palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.05),
                            lineWidth: 1.0 / max(1.0, displayScale)
                        )
                )
                .shadow(
                    color: Color.black.opacity(palette.isDark ? 0.44 : 0.14),
                    radius: 14,
                    x: 0,
                    y: 8
                )
            }
            .sampleSource(sample.id, in: sampleZoomNamespace, enabled: !reduceMotion)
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
                    Text("用这版印我的照片")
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
            .accessibilityLabel("用「\(sample.styleTag)」印我的照片")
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

    // MARK: - Bottom Floating Fading Shutter Dock (`＋`) + Single-Line Offline Privacy Footnote

    private var bottomShutterDock: some View {
        VStack(spacing: 8) {
            Button {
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
                            Circle().fill(palette.canvas.opacity(0.94))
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
            .accessibilityLabel("挑选照片，开始付印")
            .accessibilityIdentifier("gallery_wall_shutter_button")

            Button {
                onOpenPrivacy()
            } label: {
                Text("离线付印 · 原图不出手机")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("离线付印，原图不出手机，点此查看隐私详情")
            .accessibilityIdentifier("gallery_wall_privacy_footnote")
        }
        .padding(.top, 26)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            // Soft non-hit-testing gradient veil covering full dock + bottom safe area so scrolled cards never peek under the home indicator
            LinearGradient(
                stops: [
                    .init(color: palette.canvas.opacity(0.0), location: 0.0),
                    .init(color: palette.canvas.opacity(0.86), location: 0.36),
                    .init(color: palette.canvas.opacity(0.99), location: 0.68),
                    .init(color: palette.canvas, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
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
