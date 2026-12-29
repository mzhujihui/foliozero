import Foundation
import SwiftUI

/// Secondary action surfaced inside the manual glassine welcome card / home shelf header.
public enum FolioGalleryWelcomeSecondaryAction: Equatable, Sendable {
    case none
    /// Library authorization is `.notDetermined`: invite opt-in auto-scan explainer.
    case requestAutoScan
    /// User already authorized library access (full or limited) but paused auto-scan: offer one-tap re-enable.
    case reenableAutoScan
    /// User granted `.limited` access with auto-scan enabled, but 0 qualifying rolls matched: offer limited picker management.
    case manageLimitedPhotos
}

/// Honest first-screen hero routing state for `FolioGalleryWallView`.
/// Strictly enforces the zero-fabrication guardrail: when library access is unauthorized,
/// never claim unverified photo-roll counts.
public enum FolioGalleryHomeHeroState: Equatable, Sendable {
    case unsealRecommendedRoll(primary: RecommendedAlbumCard, remainingCount: Int)
    case scanningRecentRoll
    case manualGlassineWelcome(
        secondaryAction: FolioGalleryWelcomeSecondaryAction,
        authorizedEmptyHint: String?
    )

    public static func resolve(
        accessStatus: PhotoRecommendationAccessStatus,
        isFeatureEnabled: Bool,
        isMaskedInBackground: Bool,
        isScanning: Bool,
        cards: [RecommendedAlbumCard],
        emptyStateMessage: String?
    ) -> FolioGalleryHomeHeroState {
        let canRead = accessStatus.canReadLibrary && isFeatureEnabled && !isMaskedInBackground
        if canRead {
            if let first = cards.first {
                return .unsealRecommendedRoll(primary: first, remainingCount: max(0, cards.count - 1))
            }
            if isScanning {
                return .scanningRecentRoll
            }
            let cleaned = emptyStateMessage?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hint = (cleaned?.isEmpty == false)
                ? cleaned
                : "最近相册里暂未发现成组拍摄，随时手动选几张即可成刊。"
            let secondary: FolioGalleryWelcomeSecondaryAction = (accessStatus == .limited) ? .manageLimitedPhotos : .none
            return .manualGlassineWelcome(secondaryAction: secondary, authorizedEmptyHint: hint)
        }
        if accessStatus == .notDetermined {
            return .manualGlassineWelcome(secondaryAction: .requestAutoScan, authorizedEmptyHint: nil)
        }
        if accessStatus.canReadLibrary && !isFeatureEnabled && !isMaskedInBackground {
            return .manualGlassineWelcome(secondaryAction: .reenableAutoScan, authorizedEmptyHint: nil)
        }
        return .manualGlassineWelcome(secondaryAction: .none, authorizedEmptyHint: nil)
    }

    /// Honest relative period label for the translucent glassine unseal card eyebrow (e.g. `昨天傍晚` / `周五午后` / `05.14 傍晚`).
    public static func unsealHeroBadgePeriod(
        for card: RecommendedAlbumCard,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let date = card.earliestCreationDate
        let hour = calendar.component(.hour, from: date)
        let period: String = {
            switch hour {
            case 5..<11: return "清晨"
            case 11..<14: return "午间"
            case 14..<18: return "午后"
            case 18..<21: return "傍晚"
            default: return "夜里"
            }
        }()
        if calendar.isDate(date, inSameDayAs: now) {
            return "今天\(period)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "昨天\(period)"
        }
        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day ?? 99
        let weekdayIdx = calendar.component(.weekday, from: date)
        let weekdays = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        if dayDiff > 1 && dayDiff < 7, weekdayIdx >= 1, weekdayIdx < weekdays.count {
            return "\(weekdays[weekdayIdx])\(period)"
        }
        let m = calendar.component(.month, from: date)
        let d = calendar.component(.day, from: date)
        return String(format: "%02d.%02d %@", m, d, period)
    }

    /// Honest headline for the translucent glassine unseal card, never fabricating unverified counts.
    public static func unsealHeroHeadline(for card: RecommendedAlbumCard) -> String {
        let curatedCount = max(1, card.assetLocalIdentifiers.count)
        let clusterCount = max(curatedCount, card.totalClusterPhotoCount)
        if clusterCount > curatedCount {
            return "替你从 \(clusterCount) 张连拍里\n挑出了 \(curatedCount) 张高光"
        }
        return "最近拍的「\(card.title)」\n已理好 \(curatedCount) 张高光"
    }
}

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

/// Phase 2B / V1 Wave 2 Gallery Wall Home:
/// - Top bar: sole `零印` brand wordmark + right `⋯` menu (appearance, privacy, demo, recommendation settings)
/// - Host-guest inversion: user's own photos occupy the primary top slot via translucent glassine sleeve hero cards
///   (unauthorized empty state -> manual picker CTA + optional auto-scan link; authorized with curated roll ->
///   translucent glassine unseal card peeking the authentic first frame)
/// - Official edition specimens (including Daylight Press) tuck cleanly into a compact horizontal shelf below.
public struct FolioGalleryWallView: View {
    @ObservedObject public var store: SurfaceStore
    @ObservedObject public var recommendationController: PhotoLibraryRecommendationController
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
    public let onInspectHonestSample: (FolioHonestFirstLaunchSample, Bool) -> Void
    public let onUseHonestSampleStyle: (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void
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
    @State private var showExtraRecommendedRolls: Bool = false
    @State private var unsealDragOffsetX: CGFloat = 0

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
        onInspectHonestSample: @escaping (FolioHonestFirstLaunchSample, Bool) -> Void = { _, _ in },
        onUseHonestSampleStyle: @escaping (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void = { _, _ in },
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
        self.onInspectHonestSample = onInspectHonestSample
        self.onUseHonestSampleStyle = onUseHonestSampleStyle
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

    /// Compact, non-redundant metadata line for 35mm film canister cards (e.g. `6 张 · 17:20`).
    /// Eliminates duplicate photo-count wording and prevents trailing ellipsis clipping on any screen width.
    public static func filmCanisterMetaLine(for card: RecommendedAlbumCard) -> String {
        card.compactFilmCanisterMeta()
    }

    /// Honest relative period label for the translucent glassine unseal card eyebrow (e.g. `昨天傍晚` / `周五午后` / `05.14 傍晚`).
    public static func unsealHeroBadgePeriod(
        for card: RecommendedAlbumCard,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        FolioGalleryHomeHeroState.unsealHeroBadgePeriod(for: card, now: now, calendar: calendar)
    }

    /// Honest headline for the translucent glassine unseal card, never fabricating unverified counts.
    public static func unsealHeroHeadline(for card: RecommendedAlbumCard) -> String {
        FolioGalleryHomeHeroState.unsealHeroHeadline(for: card)
    }

    private var heroState: FolioGalleryHomeHeroState {
        FolioGalleryHomeHeroState.resolve(
            accessStatus: recommendationController.accessStatus,
            isFeatureEnabled: recommendationController.isFeatureEnabled,
            isMaskedInBackground: recommendationController.isMaskedInBackground,
            isScanning: recommendationController.isScanning,
            cards: recommendationController.cards,
            emptyStateMessage: recommendationController.emptyStateMessage
        )
    }

    public var body: some View {
        let currentHeroState = heroState
        let showsFloatingShutter = hasSavedProjects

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

                            switch currentHeroState {
                            case .unsealRecommendedRoll(let primary, let remainingCount):
                                glassineUnsealHeroSection(primary: primary, remainingCount: remainingCount)
                                if showExtraRecommendedRolls && remainingCount > 0 {
                                    extraRecommendedRollsStrip
                                }
                                if hasSavedProjects {
                                    savedWorksStaggeredWall
                                }
                                compactOfficialSpecimensSection

                            case .scanningRecentRoll:
                                scanningGlassineHeroSection
                                if hasSavedProjects {
                                    savedWorksStaggeredWall
                                }
                                compactOfficialSpecimensSection

                            case .manualGlassineWelcome(let secondaryAction, let authorizedEmptyHint):
                                if hasSavedProjects {
                                    if secondaryAction != .none {
                                        honestAutoScanCompactEntry(action: secondaryAction)
                                            .padding(.horizontal, wallHorizontalPadding)
                                    }
                                    savedWorksStaggeredWall
                                    compactOfficialSpecimensSection
                                } else {
                                    manualGlassineWelcomeHeroCard(
                                        secondaryAction: secondaryAction,
                                        authorizedEmptyHint: authorizedEmptyHint
                                    )
                                    .padding(.horizontal, wallHorizontalPadding)
                                    compactOfficialSpecimensSection
                                }
                            }
                        }
                        .padding(.top, 8)
                        .padding(.bottom, showsFloatingShutter ? 168 : 76)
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

            if showsFloatingShutter {
                bottomShutterDock
            } else {
                bottomPrivacyOnlyDock
            }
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
                        Label("开启本机相册扫描", systemImage: "film.stack")
                    }
                } else if recommendationController.accessStatus.canReadLibrary && !recommendationController.isFeatureEnabled {
                    Button {
                        recommendationController.enableRecommendationsIfAuthorized()
                    } label: {
                        Label("重新开启本机相册扫描", systemImage: "film.stack")
                    }
                }

                if recommendationController.accessStatus == .limited {
                    Button {
                        recommendationController.presentLimitedLibraryPicker()
                    } label: {
                        Label("管理可见照片", systemImage: "photo.on.rectangle.angled")
                    }
                }

                Divider()

                Button {
                    onOpenDemoShowcase()
                } label: {
                    Label("翻看官方样册", systemImage: "sparkles.rectangle.stack")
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

    // MARK: - V1 Wave 2 Host-Guest Inversion: Translucent Glassine Hero Cards (Unauthorized Empty & Authorized Unseal)

    private func manualGlassineWelcomeHeroCard(
        secondaryAction: FolioGalleryWelcomeSecondaryAction,
        authorizedEmptyHint: String?
    ) -> some View {
        let hasSecondary = (secondaryAction != .none)
        return VStack(alignment: .leading, spacing: 16) {
            // Top editorial sleeve eyebrow
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("NO.001 · 待成刊")
                    .font(FolioType.monoSemibold)
                    .tracking(1.1)
                    .monospacedDigit()
                    .foregroundStyle(palette.copperAccent)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Button {
                    onOpenPrivacy()
                } label: {
                    Text("0 字节离机")
                        .font(FolioType.mono)
                        .tracking(0.6)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("gallery_welcome_zero_bytes_badge")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("把手机里的好照片\n排成一本自己的小画刊")
                    .font(FolioType.editorialTitle)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                Text("选 1 张做画报 · 5 张起自动分章成册")
                    .font(FolioType.label)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if let authorizedEmptyHint, !authorizedEmptyHint.isEmpty {
                    Text(authorizedEmptyHint)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .padding(.top, 4)

            VStack(spacing: 10) {
                Button {
                    onOpenNewPhotoPicker()
                } label: {
                    Text("选我的照片，做第一本")
                        .font(FolioType.bodySemibold)
                        .foregroundStyle(palette.primaryButtonFg)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.primaryButtonBg)
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous))
                }
                .buttonStyle(FolioPhotoPressStyle())
                .accessibilityIdentifier("gallery_welcome_pick_photos_button")

                switch secondaryAction {
                case .none:
                    EmptyView()
                case .requestAutoScan:
                    Button {
                        onRequestEnableRecommendation()
                    } label: {
                        Text("或开启本机相册扫描，自动挑最近一卷 ›")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gallery_welcome_enable_scan_link")
                case .reenableAutoScan:
                    Button {
                        recommendationController.enableRecommendationsIfAuthorized()
                    } label: {
                        Text("重新开启本机相册扫描，自动挑最近一卷 ›")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gallery_welcome_reenable_scan_link")
                case .manageLimitedPhotos:
                    Button {
                        recommendationController.presentLimitedLibraryPicker()
                    } label: {
                        Text("管理可见照片 ›")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gallery_welcome_manage_limited_link")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, hasSecondary ? 12 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glassineSleeveBackground(peekImage: nil))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    palette.isDark ? palette.copperStroke.opacity(0.55) : palette.copperStroke.opacity(0.45),
                    lineWidth: max(0.75, hairline)
                )
        )
        .folioPrintShadow(isDark: palette.isDark)
        .accessibilityIdentifier("gallery_welcome_glassine_card")
    }

    private func glassineUnsealHeroSection(primary: RecommendedAlbumCard, remainingCount: Int) -> some View {
        let peekCG = recommendationController.cachedThumbnail(for: primary.coverLocalIdentifier)
        let curatedCount = max(1, primary.assetLocalIdentifiers.count)
        let periodLabel = Self.unsealHeroBadgePeriod(for: primary)
        let headline = Self.unsealHeroHeadline(for: primary)

        return VStack(alignment: .leading, spacing: 10) {
            // Translucent glassine private-issue unseal card
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("待拆封 · \(periodLabel)")
                            .font(FolioType.monoSemibold)
                            .tracking(0.8)
                            .foregroundStyle(palette.copperAccent)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        Text("\(curatedCount) 帧精选")
                            .font(FolioType.monoSemibold)
                            .monospacedDigit()
                            .foregroundStyle(palette.primaryText)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(palette.surface.opacity(palette.isDark ? 0.72 : 0.84))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.border.opacity(0.75), lineWidth: hairline)
                            )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(headline)
                            .font(FolioType.editorialTitle)
                            .foregroundStyle(palette.primaryText)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("已自动滤掉模糊与重复 · 本机离线完成")
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 16)

                Rectangle()
                    .fill(palette.copperStroke.opacity(0.42))
                    .frame(height: hairline)

                // Interactive tear-strip footer (tap or swipe right to unseal directly into stage)
                HStack(spacing: 8) {
                    Text("轻点或横滑拆封，直接看成刊")
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.copperAccent)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text("拆开 ›")
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.copperAccent)
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 46)
                .background(palette.copperFill.opacity(palette.isDark ? 0.45 : 0.72))
                .offset(x: min(26, max(0, unsealDragOffsetX * 0.35)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(glassineSleeveBackground(peekImage: peekCG))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        palette.isDark ? palette.copperStroke.opacity(0.62) : palette.copperStroke.opacity(0.50),
                        lineWidth: max(0.75, hairline)
                    )
            )
            .folioPrintShadow(isDark: palette.isDark)
            .contentShape(Rectangle())
            .onTapGesture {
                FolioHaptics.trigger(.detent)
                onSelectRecommendation(primary)
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        if value.translation.width > 0 && abs(value.translation.width) > abs(value.translation.height) * 1.1 {
                            unsealDragOffsetX = min(96, value.translation.width)
                        }
                    }
                    .onEnded { value in
                        let committed = value.translation.width >= 44 && abs(value.translation.width) > abs(value.translation.height)
                        withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                            unsealDragOffsetX = 0
                        }
                        if committed {
                            FolioHaptics.trigger(.detent)
                            onSelectRecommendation(primary)
                        }
                    }
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel("待拆封，\(periodLabel)，\(curatedCount) 帧精选，轻点或横滑拆封直接看成刊")
            .accessibilityIdentifier("gallery_unseal_hero_card")

            // Quiet secondary row: manual picker entry + remaining rolls toggle
            HStack(spacing: 10) {
                Button {
                    onOpenNewPhotoPicker()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                        Text("手动选照片新建")
                            .font(FolioType.labelSemibold)
                    }
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("gallery_unseal_manual_pick_button")

                Spacer(minLength: 6)

                if remainingCount > 0 {
                    Button {
                        withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                            showExtraRecommendedRolls.toggle()
                        }
                    } label: {
                        Text(showExtraRecommendedRolls ? "收起其余 \(remainingCount) 卷" : "还有 \(remainingCount) 卷 ›")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.secondaryText)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gallery_unseal_more_rolls_button")
                } else if recommendationController.accessStatus == .limited {
                    Button {
                        recommendationController.presentLimitedLibraryPicker()
                    } label: {
                        Text("管理可见 ›")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, wallHorizontalPadding)
    }

    private var scanningGlassineHeroSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Folio35mmScanningStripView(palette: palette)

            Button {
                onOpenNewPhotoPicker()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                    Text("手动选照片新建")
                        .font(FolioType.labelSemibold)
                }
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                        .stroke(palette.border, lineWidth: hairline)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, wallHorizontalPadding)
        .accessibilityIdentifier("gallery_scanning_hero_section")
    }

    private var extraRecommendedRollsStrip: some View {
        let extras = Array(recommendationController.cards.dropFirst())
        let stripWidth: CGFloat = min(max(276, metrics.containerWidth * 0.78), 328)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(extras.enumerated()), id: \.element.id) { idx, card in
                    let thumbs: [CGImage] = {
                        var list: [CGImage] = []
                        var seen = Set<String>()
                        for id in ([card.coverLocalIdentifier] + card.previewLocalIdentifiers + card.assetLocalIdentifiers) where seen.insert(id).inserted {
                            if let cg = recommendationController.cachedThumbnail(for: id) {
                                list.append(cg)
                                if list.count >= 6 { break }
                            }
                        }
                        return list
                    }()
                    Folio35mmRollCardView(
                        card: card,
                        rollNumber: idx + 2,
                        thumbnails: thumbs,
                        palette: palette,
                        stripWidth: stripWidth,
                        onTap: { onSelectRecommendation(card) },
                        onDismissCard: { recommendationController.dismissRecommendationCard(card) }
                    )
                }
            }
            .padding(.horizontal, wallHorizontalPadding)
            .padding(.vertical, 2)
        }
        .folioHorizontalEdgeFade(trailing: 14)
    }

    private func honestAutoScanCompactEntry(action: FolioGalleryWelcomeSecondaryAction) -> some View {
        let copy: (title: String, subtitle: String, icon: String) = {
            switch action {
            case .requestAutoScan:
                return ("开启本机相册扫描", "自动挑出最近一卷待拆封高光 · 0 字节离机", "film.stack")
            case .reenableAutoScan:
                return ("重新开启本机相册扫描", "已暂停自动选卷，点此随时恢复 · 0 字节离机", "film.stack")
            case .manageLimitedPhotos:
                return ("管理可见照片", "可补充更多允许读取的照片以自动成卷", "photo.on.rectangle.angled")
            case .none:
                return ("", "", "film.stack")
            }
        }()

        return Button {
            switch action {
            case .requestAutoScan:
                onRequestEnableRecommendation()
            case .reenableAutoScan:
                recommendationController.enableRecommendationsIfAuthorized()
            case .manageLimitedPhotos:
                recommendationController.presentLimitedLibraryPicker()
            case .none:
                break
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: copy.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.copperAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(copy.title)
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.primaryText)
                    Text(copy.subtitle)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(palette.envelopeSurface)
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous)
                    .stroke(palette.copperStroke.opacity(0.45), lineWidth: hairline)
            )
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityIdentifier("gallery_wall_rec_opt_in")
    }

    private func glassineSleeveBackground(peekImage: CGImage?) -> some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [palette.envelopeInnerSurface, palette.envelopeSurface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let peekImage {
                GeometryReader { geo in
                    Image(uiImage: UIImage(cgImage: peekImage))
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geo.size.width * 0.62, height: geo.size.height)
                        .clipped()
                        .blur(radius: 3.5)
                        .opacity(palette.isDark ? 0.34 : 0.42)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                // Translucent vellum gradient protecting editorial typography on the left while letting photo tones peek through on the right
                LinearGradient(
                    stops: [
                        .init(color: palette.envelopeInnerSurface.opacity(0.96), location: 0.0),
                        .init(color: palette.envelopeSurface.opacity(0.88), location: 0.44),
                        .init(color: palette.envelopeSurface.opacity(palette.isDark ? 0.54 : 0.48), location: 1.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            } else {
                // Soft translucent diagonal glassine sheen for empty welcome sleeve
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(palette.isDark ? 0.04 : 0.36), location: 0.0),
                        .init(color: Color.clear, location: 0.48),
                        .init(color: palette.copperAccent.opacity(palette.isDark ? 0.05 : 0.04), location: 1.0),
                    ],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
            }

            FolioPaperGrainOverlay(palette: palette)
        }
    }

    // MARK: - Compact Horizontal Official Edition Specimens Shelf (Includes Daylight Press)

    private var compactOfficialSpecimensSection: some View {
        let samples = honestFirstLaunchSamples
        let cardW: CGFloat = min(116, max(100, (metrics.containerWidth - wallHorizontalPadding * 2 - 20) / 3.15))

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("翻看官方样册")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text("\(samples.count) 套")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, wallHorizontalPadding)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 11) {
                    ForEach(Array(samples.enumerated()), id: \.element.id) { idx, sample in
                        compactHonestSampleCard(sample: sample, editionIndex: idx + 1, width: cardW)
                    }
                }
                .padding(.horizontal, wallHorizontalPadding)
                .padding(.vertical, 2)
            }
            .folioHorizontalEdgeFade(trailing: 16)
        }
        .accessibilityIdentifier("gallery_wall_first_launch_samples")
    }

    private func compactHonestSampleCard(
        sample: FolioHonestFirstLaunchSample,
        editionIndex: Int,
        width: CGFloat
    ) -> some View {
        let cardH = (width * (4.0 / 3.0)).rounded()
        let image = renderedSampleThumbnails[sample.id]

        return VStack(alignment: .leading, spacing: 6) {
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
                            FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)
                        }
                    }
                }
                .frame(width: width, height: cardH)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous)
                        .stroke(
                            palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07),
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
                VStack(alignment: .leading, spacing: 1) {
                    Text(sample.styleTag)
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Text(sample.title)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                .frame(width: width, alignment: .leading)
                .padding(.horizontal, 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("翻阅样册 \(String(format: "%02d", editionIndex))「\(sample.title)」，\(sample.styleTag)")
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

    private var bottomPrivacyOnlyDock: some View {
        Button {
            onOpenPrivacy()
        } label: {
            Text("本机离线生成 · 原图不出手机")
                .font(FolioType.micro)
                .tracking(FolioType.microTracking)
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 14)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("本机离线生成，原图不出手机，点此查看隐私详情")
        .accessibilityIdentifier("gallery_wall_privacy_footnote")
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            LinearGradient(
                stops: [
                    .init(color: palette.canvas.opacity(0.0), location: 0.0),
                    .init(color: palette.canvas.opacity(0.92), location: 0.45),
                    .init(color: palette.canvas, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }

    private var bottomShutterDock: some View {
        VStack(spacing: 6) {
            Button {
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
            .accessibilityLabel("挑选照片，生成画刊")
            .accessibilityIdentifier("gallery_wall_shutter_button")

            Button {
                onOpenPrivacy()
            } label: {
                Text("本机离线生成 · 原图不出手机")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("本机离线生成，原图不出手机，点此查看隐私详情")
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
