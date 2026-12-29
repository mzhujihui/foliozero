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
/// - Fresh install (empty state): 3 staggered curated showcase prints on the wall (tap any volume for full preview)
/// - Bottom: sole centered 60pt circular copper-ring shutter button (`＋`) + single-line
///   `离线付印 · 原图不出手机` privacy entry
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
                        // Generous bottom clearance covering the floating copper-ring shutter + privacy footnote + safe area
                        // so the last card's title & quick share always scroll completely above the shutter with zero ghosting!
                        .padding(.bottom, 168)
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
                Menu("外观", systemImage: "circle.lefthalf.filled") {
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
            if let local = renderedWallThumbnails[project.projectId] {
                if local.summarySig == summarySig && (expectedCoverId.isEmpty || local.coverId == expectedCoverId) {
                    return local.image
                }
                // Keep previous valid cover visible while refreshed cover renders asynchronously (zero white-box flash!)
                return local.image
            }
            return nil
        }()
        let isLongFormOverflow = cachedMemEntry?.isLongFormOverflow ?? (longFormOverflowByProject[project.projectId] ?? false)
        let isLongFormMode = project.publishMode == .longFormZine
        let dateStr = Self.shortDateFormatter.string(from: project.updatedAt)
        let taskKey = "\(project.projectId)|\(summarySig)|fg\(fontRefreshGeneration)"

        return VStack(alignment: .leading, spacing: 7) {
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
                        // Calm darkroom developing plate (warm paper / charcoal envelope + grain, never harsh white block)
                        ZStack {
                            Rectangle()
                                .fill(palette.envelopeSurface)
                            FolioPaperGrainOverlay(palette: palette)
                            VStack(spacing: 8) {
                                FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                                Text("显影中")
                                    .font(FolioType.mono)
                                    .tracking(0.8)
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }
                    }
                }
                .frame(width: width, height: cardH)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                        .stroke(
                            palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.06),
                            lineWidth: 1.0 / max(1.0, displayScale)
                        )
                )
                .folioPrintShadow(isDark: palette.isDark)
            }
            .buttonStyle(FolioPhotoPressStyle())
            .frame(width: width, height: cardH)

            // Clean editorial catalog row below the artwork:
            // Row 1: Developing Copper sequential issue eyebrow (`No.050 · 12.29`)
            // Row 2: Full-width readable publication title (zero dashboard noise!)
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
                                    .font(FolioType.mono)
                                    .foregroundStyle(palette.secondaryText.opacity(0.65))
                            }
                            Text(dateStr)
                                .font(FolioType.mono)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                            if isLongFormMode && isLongFormOverflow {
                                Text("· 待调整")
                                    .font(FolioType.micro)
                                    .foregroundStyle(palette.copperAccent)
                                    .lineLimit(1)
                            }
                        }

                        Text(displayTitle)
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    onShareProject(project.projectId)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 34, height: 40, alignment: .trailing)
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
        .accessibilityLabel("\(displayTitle)，\(project.formattedIssueNumber ?? "") \(dateStr)")
        .accessibilityIdentifier("gallery_wall_project_\(project.projectId)")
    }

    /// Prewarms ONLY off-screen neighbor cards (strictly skipping already-visible cards so visible `.task` never competes with prefetch).
    private func prewarmAdjacentScreen(around index: Int, in allProjects: [FolioProjectSummary]) {
        guard !allProjects.isEmpty else { return }
        let start = max(0, index + 2)
        let end = min(allProjects.count - 1, index + 5)
        guard start <= end else { return }
        for neighborIdx in start...end {
            let neighbor = allProjects[neighborIdx]
            if visibleProjectIds.contains(neighbor.projectId) { continue }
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

        // Delegate same-input coalescing & priority elevation directly to FolioRenderScheduler
        // (avoids stale local key-locks stranding visible cards behind paused prefetches on cold return).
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

    // MARK: - Unified 35mm Film Strip & Film Tongue Entry ("最近 · 待付印胶卷")

    @ViewBuilder
    private var filmCanisterRecommendationSection: some View {
        let canRead = recommendationController.accessStatus.canReadLibrary
            && recommendationController.isFeatureEnabled
            && !recommendationController.isMaskedInBackground
        if canRead && (recommendationController.isScanning || !recommendationController.cards.isEmpty) {
            RecommendedAlbumCarouselSection(
                controller: recommendationController,
                palette: palette,
                containerWidth: metrics.containerWidth,
                horizontalMargin: wallHorizontalPadding,
                hairline: hairline,
                compact: false,
                onSelectCard: onSelectRecommendation,
                onManualPickFallback: onOpenNewPhotoPicker
            )
            .accessibilityIdentifier("gallery_wall_film_canisters")
        } else if recommendationController.accessStatus == .notDetermined {
            Folio35mmFilmTongueEntryView(
                palette: palette,
                headline: "相册里有几卷没付印的胶卷",
                edgeLeftCode: "FOLIO 400 · 待付印",
                edgeRightCode: "AUTO ROLL",
                onTap: onRequestEnableRecommendation
            )
            .padding(.horizontal, wallHorizontalPadding)
            .accessibilityIdentifier("gallery_wall_rec_opt_in")
        }
    }

    // MARK: - Fresh Install Empty State: 3 Pure Artbook Showcase Volumes (Zero E-Commerce Pills / FAQ Clutter)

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
                Text("轻点翻阅 · 3 种刊格")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, wallHorizontalPadding)

            if samples.count >= 3 {
                HStack(alignment: .top, spacing: wallColumnSpacing) {
                    VStack(spacing: 22) {
                        honestSampleWallPrintCard(sample: samples[0], editionIndex: 1, width: colW)
                        honestSampleWallPrintCard(sample: samples[2], editionIndex: 3, width: colW)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 22) {
                        honestSampleWallPrintCard(sample: samples[1], editionIndex: 2, width: colW)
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
        editionIndex: Int,
        width: CGFloat
    ) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let image = renderedSampleThumbnails[sample.id]

        return VStack(alignment: .leading, spacing: 7) {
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
                            Rectangle().fill(palette.envelopeSurface)
                            FolioPaperGrainOverlay(palette: palette)
                            FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                        }
                    }
                }
                .frame(width: width, height: cardH)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                        .stroke(
                            palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.06),
                            lineWidth: 1.0 / max(1.0, displayScale)
                        )
                )
                .folioPrintShadow(isDark: palette.isDark)
            }
            .sampleSource(sample.id, in: sampleZoomNamespace, enabled: !reduceMotion)
            .buttonStyle(FolioPhotoPressStyle())
            .task(id: sample.id) {
                await renderHonestSampleThumbnailIfNeeded(sample)
            }

            Button {
                let useZoom = !reduceMotion
                onInspectHonestSample(sample, useZoom)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(String(format: "SPECIMEN %02d", editionIndex))
                            .font(FolioType.monoSemibold)
                            .monospacedDigit()
                            .foregroundStyle(palette.copperAccent)
                            .lineLimit(1)
                        Text("·")
                            .font(FolioType.mono)
                            .foregroundStyle(palette.secondaryText.opacity(0.65))
                        Text(sample.styleTag)
                            .font(FolioType.mono)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }

                    Text(sample.title)
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("翻阅样册「\(sample.title)」，\(sample.styleTag)")
            .accessibilityIdentifier("honest_sample_card_\(sample.stylePack.rawValue)")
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

    // MARK: - Bottom Floating Minimal Physical Copper-Ring Shutter (`＋`) + Single-Line Offline Privacy Footnote

    private var bottomShutterDock: some View {
        VStack(spacing: 6) {
            Button {
                FolioHaptics.trigger(.detent)
                onOpenNewPhotoPicker()
            } label: {
                ZStack {
                    // Precision outer 60pt Developing Copper mechanical ring
                    Circle()
                        .fill(palette.canvas.opacity(palette.isDark ? 0.92 : 0.96))
                        .frame(width: 60, height: 60)
                        .overlay(
                            Circle()
                                .stroke(palette.copperAccent, lineWidth: 1.5)
                        )
                        .shadow(
                            color: Color.black.opacity(palette.isDark ? 0.45 : 0.10),
                            radius: 3,
                            x: 0,
                            y: 2
                        )
                        .shadow(
                            color: Color.black.opacity(palette.isDark ? 0.36 : 0.12),
                            radius: 14,
                            x: 0,
                            y: 7
                        )

                    // Inner 48pt matte mechanical shutter plunger
                    Circle()
                        .fill(palette.primaryButtonBg)
                        .frame(width: 48, height: 48)

                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(palette.primaryButtonFg)
                }
                .frame(width: 64, height: 64)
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
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("离线付印，原图不出手机，点此查看隐私详情")
            .accessibilityIdentifier("gallery_wall_privacy_footnote")
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            // Compact bottom veil covering full shutter dock + bottom safe area so scrolled cards never peek below the home indicator
            LinearGradient(
                stops: [
                    .init(color: palette.canvas.opacity(0.0), location: 0.0),
                    .init(color: palette.canvas.opacity(0.92), location: 0.36),
                    .init(color: palette.canvas, location: 0.64),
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
