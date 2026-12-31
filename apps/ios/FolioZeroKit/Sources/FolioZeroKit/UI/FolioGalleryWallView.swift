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
                : fzL("gallery.empty.no_rolls")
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
            case 5..<11: return fzL("time.dawn")
            case 11..<14: return fzL("time.noon")
            case 14..<18: return fzL("time.afternoon")
            case 18..<21: return fzL("time.dusk")
            default: return fzL("time.evening")
            }
        }()
        if calendar.isDate(date, inSameDayAs: now) {
            return fzL("time.today_period", period)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday)
        {
            return fzL("time.yesterday_period", period)
        }
        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day ?? 99
        let weekdayIdx = calendar.component(.weekday, from: date)
        if dayDiff > 1 && dayDiff < 7, let wd = FolioL10n.weekday(weekdayIdx) {
            return FolioL10n.isEnglish ? "\(wd) · \(period)" : "\(wd)\(period)"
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
            return fzL("gallery.roll.headline_burst", clusterCount, curatedCount)
        }
        return fzL("gallery.roll.headline_recent", card.title, curatedCount)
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
    public let unsealResetNonce: UInt64

    public let onOpenProject: (String) -> Void
    public let onShareProject: (String) -> Void
    public let onDeleteProject: (String) -> Void
    public let onOpenNewPhotoPicker: () -> Void
    public let onSelectRecommendation: (RecommendedAlbumCard) -> Void
    public let onCancelRecommendationImport: () -> Void
    public let onRequestEnableRecommendation: () -> Void
    public let onInspectHonestSample: (FolioHonestFirstLaunchSample, Bool) -> Void
    public let onUseHonestSampleStyle: (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void
    public let onOpenPrivacy: () -> Void
    public let onOpenDemoShowcase: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    /// Lightweight cover-identity revision token per project (zero UIImage retained in `@State`;
    /// all decoded bitmaps live strictly in bounded 12 MiB `FolioMemoryCoverCache.shared`).
    @State private var wallCoverIdentityByProject: [String: (summarySig: String, coverId: String)] = [:]
    @State private var liveLayoutIdentityByProject: [String: (summarySig: String, layoutId: String)] = [:]
    @State private var longFormOverflowByProject: [String: Bool] = [:]
    @State private var resolvedWallPageCounts: [String: (layoutId: String, count: Int)] = [:]
    @State private var visibleProjectIds: Set<String> = []
    @State private var isScrolledToTop: Bool = true
    @State private var fontRefreshGeneration: Int = ArtboardFontRegistry.fontGeneration
    @State private var renderedSampleThumbnails: [String: UIImage] = [:]
    @State private var renderingSampleIds: Set<String> = []
    @State private var pendingDeleteProject: FolioProjectSummary?
    @State private var pendingRenameProject: FolioProjectSummary?
    @State private var renameDraftText: String = ""
    @State private var unsealLockState = FolioUnsealCardLockState()
    @State private var activeHeroRollId: String? = nil
    private static let sharedSampleThumbCache = NSCache<NSString, UIImage>()

    public init(
        store: SurfaceStore,
        recommendationController: PhotoLibraryRecommendationController,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        hairline: CGFloat,
        sampleZoomNamespace: Namespace.ID,
        lastOpenedProjectId: String? = nil,
        frozenOrderDuringReturn: [FolioProjectSummary]? = nil,
        unsealResetNonce: UInt64 = 0,
        onOpenProject: @escaping (String) -> Void,
        onShareProject: @escaping (String) -> Void,
        onDeleteProject: @escaping (String) -> Void,
        onOpenNewPhotoPicker: @escaping () -> Void,
        onSelectRecommendation: @escaping (RecommendedAlbumCard) -> Void,
        onCancelRecommendationImport: @escaping () -> Void = {},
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
        self.unsealResetNonce = unsealResetNonce
        self.onOpenProject = onOpenProject
        self.onShareProject = onShareProject
        self.onDeleteProject = onDeleteProject
        self.onOpenNewPhotoPicker = onOpenNewPhotoPicker
        self.onSelectRecommendation = onSelectRecommendation
        self.onCancelRecommendationImport = onCancelRecommendationImport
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
                            case .unsealRecommendedRoll(let primary, _):
                                glassineUnsealHeroDeckSection(primary: primary)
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
                        .padding(.bottom, showsFloatingShutter ? 212 : 76)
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
        .onChange(of: recommendationController.activeImportProgress?.cardId) { _, _ in
            syncUnsealLockLifecycle(animated: true)
        }
        .onChange(of: store.streamingImportPreview != nil) { _, _ in
            syncUnsealLockLifecycle(animated: true)
        }
        .onChange(of: store.isViewingGalleryWall) { _, onWall in
            if onWall && recommendationController.activeImportProgress == nil && store.streamingImportPreview == nil {
                resetCommittedUnsealState(animated: false)
            }
        }
        .onChange(of: store.isViewingEmptyLanding) { _, onEmpty in
            if onEmpty && recommendationController.activeImportProgress == nil && store.streamingImportPreview == nil {
                resetCommittedUnsealState(animated: false)
            }
        }
        .onChange(of: unsealResetNonce) { _, _ in
            if recommendationController.activeImportProgress == nil && store.streamingImportPreview == nil {
                resetCommittedUnsealState(animated: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            let nextGen = ArtboardFontRegistry.fontGeneration
            if nextGen != fontRefreshGeneration {
                fontRefreshGeneration = nextGen
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("FolioZeroDebugDriveUnsealTear"))) { note in
            guard let firstCard = recommendationController.cards.first else { return }
            if let commit = note.userInfo?["commit"] as? Bool, commit {
                commitUnsealCard(firstCard, viaTap: false)
            } else if let holdUnsealing = note.userInfo?["holdUnsealing"] as? Bool, holdUnsealing {
                withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                    unsealLockState.beginCommit(cardId: firstCard.id)
                }
            } else if let p = note.userInfo?["progress"] as? CGFloat {
                let clamped = min(1.0, max(0.0, p))
                withAnimation(reduceMotion ? .none : .easeOut(duration: 0.14)) {
                    if clamped <= 0.001 {
                        unsealLockState.tearProgressByCard.removeValue(forKey: firstCard.id)
                    } else {
                        unsealLockState.tearProgressByCard[firstCard.id] = clamped
                    }
                }
            }
        }
        #endif
        .confirmationDialog(
            fzL("gallery.delete.title"),
            isPresented: Binding(
                get: { pendingDeleteProject != nil },
                set: { if !$0 { pendingDeleteProject = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = pendingDeleteProject {
                Button(fzL("gallery.delete.confirm", target.title), role: .destructive) {
                    onDeleteProject(target.projectId)
                    pendingDeleteProject = nil
                }
                Button(fzL("common.cancel"), role: .cancel) {
                    pendingDeleteProject = nil
                }
            }
        } message: {
            Text(fzL("gallery.delete.message"))
        }
        .alert(
            fzL("gallery.rename.title"),
            isPresented: Binding(
                get: { pendingRenameProject != nil },
                set: { if !$0 { pendingRenameProject = nil } }
            )
        ) {
            TextField(fzL("gallery.rename.placeholder"), text: $renameDraftText)
            Button(fzL("common.cancel"), role: .cancel) {
                pendingRenameProject = nil
            }
            Button(fzL("common.save")) {
                if let target = pendingRenameProject {
                    let trimmed = renameDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        _ = store.renameProject(projectId: target.projectId, newTitle: trimmed)
                    }
                }
                pendingRenameProject = nil
            }
        } message: {
            Text(fzL("gallery.rename.message", renameDraftText.count))
        }
    }

    // MARK: - Minimal Top Bar (`零印` + Right 36pt Circular `⋯`)

    private var galleryTopBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 9) {
                FolioBrandMark(size: 24, color: palette.brandWord)
                Text(fzL("brand.name"))
                    .font(FolioType.brandWordmark)
                    .tracking(FolioL10n.isEnglish ? 0.6 : 2.2)
                    .foregroundStyle(palette.brandWord)
            }
            .accessibilityIdentifier("gallery_wall_brand_title")

            Spacer(minLength: 8)

            Menu {
                Menu(fzL("common.appearance"), systemImage: "circle.lefthalf.filled") {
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
                    Label(fzL("gallery.menu.privacy"), systemImage: "checkmark.shield")
                }

                if recommendationController.accessStatus == .notDetermined {
                    Button {
                        onRequestEnableRecommendation()
                    } label: {
                        Label(fzL("gallery.menu.enable_scan"), systemImage: "film.stack")
                    }
                } else if recommendationController.accessStatus.canReadLibrary && !recommendationController.isFeatureEnabled {
                    Button {
                        recommendationController.enableRecommendationsIfAuthorized()
                    } label: {
                        Label(fzL("gallery.menu.resume_scan"), systemImage: "film.stack")
                    }
                }

                if recommendationController.accessStatus == .limited {
                    Button {
                        recommendationController.presentLimitedLibraryPicker()
                    } label: {
                        Label(fzL("gallery.menu.manage_visible"), systemImage: "photo.on.rectangle.angled")
                    }
                }

                Divider()

                Button {
                    onOpenDemoShowcase()
                } label: {
                    Label(fzL("gallery.menu.samples"), systemImage: "sparkles.rectangle.stack")
                }

                if !store.savedSceneStylePreferences.isEmpty {
                    Button {
                        store.clearSavedStylePreferences()
                    } label: {
                        Label(fzL("gallery.menu.reset_style"), systemImage: "arrow.counterclockwise")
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
            .accessibilityLabel(fzL("common.more_settings"))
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
                Text(fzL("gallery.shelf_title"))
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text(fzL("common.issue_count", projects.count))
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
        let summarySig = "\(project.outputIdentity ?? "")|\(project.publishMode.rawValue)|\(project.updatedAt.timeIntervalSince1970)|\(FolioOutputIdentity.currentRenderVersion)"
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
            if !expectedCoverId.isEmpty,
               let exact = FolioMemoryCoverCache.shared.entry(forProjectId: project.projectId, coverIdentity: expectedCoverId)
            {
                return exact
            }
            if let recorded = wallCoverIdentityByProject[project.projectId],
               !recorded.coverId.isEmpty,
               let fallback = FolioMemoryCoverCache.shared.entry(forProjectId: project.projectId, coverIdentity: recorded.coverId)
            {
                return fallback
            }
            return nil
        }()
        let renderedThumb: UIImage? = cachedMemEntry?.image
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
                                Text(fzL("gallery.developing"))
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
                            lineWidth: palette.isDark ? 1.0 : (1.0 / max(1.0, displayScale))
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
                                Text(fzL("gallery.needs_check"))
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
                .accessibilityLabel(fzL("gallery.card.share_a11y", displayTitle))
                .accessibilityIdentifier("gallery_wall_share_\(project.projectId)")
            }
            .padding(.leading, 2)
        }
        .contextMenu {
            Button {
                onOpenProject(project.projectId)
            } label: {
                Label(fzL("gallery.card.preview"), systemImage: "rectangle.portrait")
            }

            Button {
                onShareProject(project.projectId)
            } label: {
                Label(fzL("gallery.card.share"), systemImage: "square.and.arrow.up")
            }

            Divider()

            Button {
                renameDraftText = project.title
                pendingRenameProject = project
            } label: {
                Label(fzL("gallery.card.rename"), systemImage: "pencil")
            }

            Button {
                if store.duplicateProject(projectId: project.projectId) != nil {
                    store.setStatusBanner(fzL("gallery.card.duplicated_banner"))
                    FolioHaptics.trigger(.detent)
                }
            } label: {
                Label(fzL("gallery.card.duplicate"), systemImage: "plus.square.on.square")
            }

            Divider()

            Button(role: .destructive) {
                pendingDeleteProject = project
            } label: {
                Label(fzL("gallery.card.delete"), systemImage: "trash")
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
            let nSig = "\(neighbor.outputIdentity ?? "")|\(neighbor.publishMode.rawValue)|\(neighbor.updatedAt.timeIntervalSince1970)|\(FolioOutputIdentity.currentRenderVersion)"
            if let rec = wallCoverIdentityByProject[neighbor.projectId],
               rec.summarySig == nSig,
               FolioMemoryCoverCache.shared.entry(forProjectId: neighbor.projectId, coverIdentity: rec.coverId) != nil
            {
                continue
            }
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
            wallCoverIdentityByProject[projectId] = (summarySig, coverId)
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
                wallCoverIdentityByProject[projectId] = (summarySig, coverId)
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
            wallCoverIdentityByProject[projectId] = (summarySig, result.coverIdentity)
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
                Text(fzL("gallery.empty.issue_badge"))
                    .font(FolioType.monoSemibold)
                    .tracking(1.1)
                    .monospacedDigit()
                    .foregroundStyle(palette.copperAccent)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Button {
                    onOpenPrivacy()
                } label: {
                    Text(fzL("brand.offline_badge"))
                        .font(FolioType.mono)
                        .tracking(0.6)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("gallery_welcome_zero_bytes_badge")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(fzL("gallery.empty.headline"))
                    .font(FolioType.editorialTitle)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                Text(fzL("gallery.empty.rule_hint"))
                    .font(FolioType.label)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.90)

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
                    Text(fzL("gallery.empty.cta"))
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
                        Text(fzL("gallery.empty.scan_prompt"))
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
                        Text(fzL("gallery.empty.rescan_prompt"))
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
                        Text(fzL("gallery.empty.manage_visible"))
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

    // MARK: - P0-1 & P1-2: Tactile Glassine Unseal Deck (Scheme A Tear-Strip + Horizontal Stacked Rolls)

    private func syncUnsealLockLifecycle(animated: Bool) {
        var next = unsealLockState
        let didUnlock = next.syncImportLifecycle(
            activeRecommendationCardId: recommendationController.activeImportProgress?.cardId,
            hasStreamingImportPreview: store.streamingImportPreview != nil,
            isViewingGalleryOrEmptyLanding: store.isViewingGalleryWall || store.isViewingEmptyLanding
        )
        if didUnlock && animated && !reduceMotion {
            withAnimation(FolioMotion.snap) {
                unsealLockState = next
            }
        } else {
            unsealLockState = next
        }
    }

    private func resetCommittedUnsealState(animated: Bool) {
        if animated && !reduceMotion {
            withAnimation(FolioMotion.snap) {
                unsealLockState.reset()
            }
        } else {
            unsealLockState.reset()
        }
    }

    private func commitUnsealCard(_ card: RecommendedAlbumCard, viaTap: Bool) {
        guard !unsealLockState.isLocked,
              recommendationController.activeImportProgress == nil,
              store.streamingImportPreview == nil
        else { return }
        let alreadyCrossed = unsealLockState.crossedThresholdCardIds.contains(card.id)
        if viaTap {
            FolioHaptics.trigger(.detent)
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeOut(duration: FolioUnsealTearStripPolicy.tapRevealDuration)) {
                unsealLockState.beginCommit(cardId: card.id)
            }
        } else {
            if !alreadyCrossed {
                FolioRatchetHapticsEngine.shared.fireImmediate(isZero: true, isMajor: false)
            }
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : FolioMotion.snap) {
                unsealLockState.beginCommit(cardId: card.id)
            }
        }
        onSelectRecommendation(card)
    }

    private func glassineUnsealHeroDeckSection(primary: RecommendedAlbumCard) -> some View {
        let rolls = recommendationController.cards.isEmpty ? [primary] : recommendationController.cards
        let isMultiRoll = rolls.count > 1
        let singleFullWidth = max(260, metrics.containerWidth - wallHorizontalPadding * 2)
        // Right edge peek (12pt) reveals the next stacked glassine sleeve without pushing down the shelf below.
        let cardWidth: CGFloat = isMultiRoll ? max(256, singleFullWidth - 16) : singleFullWidth

        return VStack(alignment: .leading, spacing: 10) {
            if isMultiRoll {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(rolls.enumerated()), id: \.element.id) { idx, card in
                            glassineUnsealCard(
                                card: card,
                                rollIndex: idx,
                                totalRolls: rolls.count,
                                cardWidth: cardWidth
                            )
                            .id(card.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, wallHorizontalPadding)
                    .padding(.vertical, 4)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeHeroRollId)
                .scrollDisabled(unsealLockState.isLocked || !unsealLockState.tearProgressByCard.isEmpty)
                .accessibilityIdentifier("gallery_unseal_hero_deck")
            } else {
                glassineUnsealCard(
                    card: primary,
                    rollIndex: 0,
                    totalRolls: 1,
                    cardWidth: cardWidth
                )
                .padding(.horizontal, wallHorizontalPadding)
            }

            // Quiet secondary row: show manual picker capsule ONLY when bottom floating shutter is absent (prevents duplicate create CTAs!)
            let showManualCapsule = !hasSavedProjects
            let showRightIndicator = isMultiRoll || recommendationController.accessStatus == .limited
            if showManualCapsule || showRightIndicator {
                HStack(spacing: 10) {
                    if showManualCapsule {
                        Button {
                            onOpenNewPhotoPicker()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(fzL("gallery.new_manual"))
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
                    }

                    Spacer(minLength: 6)

                    if isMultiRoll {
                        let currentIdx = rolls.firstIndex(where: { $0.id == (activeHeroRollId ?? rolls.first?.id) }) ?? 0
                        HStack(spacing: 5) {
                            ForEach(0..<min(rolls.count, 5), id: \.self) { dotIdx in
                                Capsule()
                                    .fill(dotIdx == currentIdx ? palette.copperAccent : palette.border)
                                    .frame(width: dotIdx == currentIdx ? 14 : 5, height: 3.5)
                            }
                        }
                        .animation(reduceMotion ? .none : FolioMotion.snap, value: currentIdx)
                        .accessibilityLabel(fzL("gallery.roll.a11y_index", currentIdx + 1, rolls.count))
                        .accessibilityIdentifier("gallery_unseal_deck_dots")
                    } else if recommendationController.accessStatus == .limited {
                        Button {
                            recommendationController.presentLimitedLibraryPicker()
                        } label: {
                            Text(fzL("gallery.roll.manage_short"))
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.copperAccent)
                                .frame(minHeight: 36)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, wallHorizontalPadding)
            }
        }
    }

    private func glassineUnsealCard(
        card: RecommendedAlbumCard,
        rollIndex: Int,
        totalRolls: Int,
        cardWidth: CGFloat
    ) -> some View {
        let peekCG = recommendationController.cachedThumbnail(for: card.coverLocalIdentifier)
        let curatedCount = max(1, card.assetLocalIdentifiers.count)
        let periodLabel = Self.unsealHeroBadgePeriod(for: card)
        let headline = Self.unsealHeroHeadline(for: card)
        let activeImport = recommendationController.activeImportProgress
        let isUnsealingThisCard = (unsealLockState.committedCardId == card.id) || (activeImport?.cardId == card.id)
        let progress: CGFloat = isUnsealingThisCard ? 1.0 : (unsealLockState.tearProgressByCard[card.id] ?? 0.0)
        let cardScale = FolioUnsealTearStripPolicy.cardScale(for: progress, reduceMotion: reduceMotion)

        return VStack(alignment: .leading, spacing: 0) {
            // Minimalist 2.5-layer editorial body (eyebrow + count + sincere headline; zero redundant boilerplate)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text(totalRolls > 1 ? fzL("gallery.roll.unseal_multi", periodLabel, rollIndex + 1, totalRolls) : fzL("gallery.roll.unseal_single", periodLabel))
                        .font(FolioType.monoSemibold)
                        .tracking(0.8)
                        .monospacedDigit()
                        .foregroundStyle(palette.copperAccent)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text(fzL("common.photo_count", curatedCount))
                        .font(FolioType.monoSemibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(palette.surface.opacity(palette.isDark ? 0.74 : 0.86))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(palette.border.opacity(0.75), lineWidth: hairline)
                        )
                }

                Text(headline)
                    .font(FolioType.editorialTitle)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 16)
            .contentShape(Rectangle())
            .onTapGesture {
                commitUnsealCard(card, viaTap: true)
            }

            // Copper micro-perforation dashed tear rule (1.5pt dashed rhythm)
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height * 0.5))
                p.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
                ctx.stroke(
                    p,
                    with: .color(palette.copperStroke.opacity(isUnsealingThisCard ? 0.75 : 0.55)),
                    style: StrokeStyle(lineWidth: 1.0, dash: [3.0, 2.5])
                )
            }
            .frame(height: 1.5)
            .allowsHitTesting(false)

            // Independent 52pt tactile tear-strip footer (in-place copper progress rail once unsealed -> zero bounce-back!)
            glassineTearStripFooter(
                card: card,
                curatedCount: curatedCount,
                progress: progress,
                isUnsealing: isUnsealingThisCard,
                activeImport: activeImport?.cardId == card.id ? activeImport : nil
            )
            .frame(height: FolioUnsealTearStripPolicy.stripHeight)
        }
        .frame(width: cardWidth, alignment: .leading)
        .background(glassineSleeveBackground(peekImage: peekCG, unsealProgress: progress))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    palette.isDark ? palette.copperStroke.opacity(0.62) : palette.copperStroke.opacity(0.50),
                    lineWidth: max(0.75, hairline)
                )
        )
        .scaleEffect(cardScale)
        .animation(reduceMotion ? .none : FolioMotion.snap, value: progress >= FolioUnsealTearStripPolicy.commitProgressThreshold)
        .folioPrintShadow(isDark: palette.isDark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(fzL("gallery.roll.unseal_a11y", periodLabel, curatedCount))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            commitUnsealCard(card, viaTap: true)
        }
        .accessibilityIdentifier(rollIndex == 0 ? "gallery_unseal_hero_card" : "gallery_unseal_hero_card_\(rollIndex)")
    }

    private func glassineTearStripFooter(
        card: RecommendedAlbumCard,
        curatedCount: Int,
        progress: CGFloat,
        isUnsealing: Bool,
        activeImport: RecommendationImportProgress?
    ) -> some View {
        GeometryReader { geo in
            let insetX: CGFloat = 10
            let handleW = FolioUnsealTearStripPolicy.handleWidth
            let handleH = FolioUnsealTearStripPolicy.handleHeight
            let usableTrackW = max(48, geo.size.width - insetX * 2 - handleW)
            let clampedP = min(1.0, max(0.0, progress))
            let handleOffsetX = insetX + usableTrackW * clampedP
            let labelOpacity = FolioUnsealTearStripPolicy.trackLabelOpacity(for: clampedP)

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(palette.envelopeSurface.opacity(palette.isDark ? 0.88 : 0.90))

                if isUnsealing {
                    let importRatio: CGFloat = {
                        guard let imp = activeImport, imp.totalCount > 0 else { return 0.28 }
                        return min(1.0, max(0.16, CGFloat(imp.currentIndex) / CGFloat(imp.totalCount)))
                    }()
                    let statusText: String = {
                        if let imp = activeImport, !imp.message.isEmpty {
                            return imp.message
                        }
                        return fzL("gallery.roll.preparing", curatedCount)
                    }()

                    VStack(spacing: 0) {
                        // In-place 2pt copper developing progress hairline
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(palette.copperFill)
                                .frame(height: 2)
                            Rectangle()
                                .fill(palette.copperAccent)
                                .frame(width: max(24, geo.size.width * importRatio), height: 2)
                                .animation(reduceMotion ? .none : .easeOut(duration: 0.20), value: importRatio)
                        }

                        HStack(spacing: 8) {
                            FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)
                            Text(statusText)
                                .font(FolioType.mono)
                                .monospacedDigit()
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            Button(fzL("common.cancel")) {
                                onCancelRecommendationImport()
                                resetCommittedUnsealState(animated: true)
                            }
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(minWidth: 40, minHeight: 36, alignment: .trailing)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("gallery_unseal_cancel_button")
                        }
                        .padding(.horizontal, 16)
                        .frame(maxHeight: .infinity)
                    }
                    .transition(.opacity)
                    .accessibilityIdentifier("gallery_unseal_inline_progress")
                } else {
                    // Left torn-open copper slit rail following the pull tab 1:1
                    if clampedP > 0.01 {
                        Rectangle()
                            .fill(palette.copperAccent.opacity(0.24))
                            .frame(width: max(0, handleOffsetX + handleW * 0.5), height: geo.size.height)
                            .allowsHitTesting(false)

                        Rectangle()
                            .fill(palette.copperAccent.opacity(0.75))
                            .frame(width: max(0, handleOffsetX), height: 1.5)
                            .offset(y: 0)
                            .allowsHitTesting(false)
                    }

                    // Restrained 4-char cue ("滑动拆封") fading out cleanly as pull tab glides over it
                    HStack {
                        Spacer(minLength: insetX + handleW + 10)
                        Text(fzL("gallery.roll.slide_cta"))
                            .font(FolioType.labelSemibold)
                            .tracking(1.0)
                            .foregroundStyle(palette.copperAccent.opacity(0.88))
                            .opacity(labelOpacity)
                            .lineLimit(1)
                        Spacer(minLength: 16)
                    }
                    .allowsHitTesting(false)

                    // Tactile copper pull tab (44x36pt) tracking finger 1:1
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.copperAccent)
                            .shadow(
                                color: Color.black.opacity(palette.isDark ? 0.35 : 0.14),
                                radius: 3,
                                x: 0,
                                y: 1
                            )
                        HStack(spacing: -2) {
                            Image(systemName: "chevron.right")
                            Image(systemName: "chevron.right")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.heroPinFg)
                    }
                    .frame(width: handleW, height: handleH)
                    .offset(x: handleOffsetX)
                    .allowsHitTesting(false)

                    // Localized UIKit single-direction horizontal pan + tap layer (100% conflict-free with vertical shelf ScrollView)
                    FolioHorizontalTearStripPanView(
                        isEnabled: !unsealLockState.isLocked
                            && recommendationController.activeImportProgress == nil
                            && store.streamingImportPreview == nil,
                        usableTrackWidth: usableTrackW,
                        onProgressChanged: { nextP in
                            var tx = Transaction()
                            tx.disablesAnimations = true
                            withTransaction(tx) {
                                unsealLockState.tearProgressByCard[card.id] = nextP
                            }

                            let bucket = FolioUnsealTearStripPolicy.ratchetBucket(for: nextP)
                            let prevBucket = unsealLockState.lastTearBucketByCard[card.id] ?? 0
                            if bucket != prevBucket {
                                unsealLockState.lastTearBucketByCard[card.id] = bucket
                                if bucket > 0 && nextP < FolioUnsealTearStripPolicy.commitProgressThreshold {
                                    FolioRatchetHapticsEngine.shared.fireImmediate(isZero: false, isMajor: false)
                                }
                            }

                            let crossed = nextP >= FolioUnsealTearStripPolicy.commitProgressThreshold
                            if crossed && !unsealLockState.crossedThresholdCardIds.contains(card.id) {
                                unsealLockState.crossedThresholdCardIds.insert(card.id)
                                FolioRatchetHapticsEngine.shared.fireImmediate(isZero: true, isMajor: false)
                            } else if !crossed && unsealLockState.crossedThresholdCardIds.contains(card.id) {
                                unsealLockState.crossedThresholdCardIds.remove(card.id)
                            }
                        },
                        onCancelled: {
                            unsealLockState.crossedThresholdCardIds.remove(card.id)
                            unsealLockState.lastTearBucketByCard.removeValue(forKey: card.id)
                            withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                                unsealLockState.tearProgressByCard.removeValue(forKey: card.id)
                            }
                        },
                        onCommit: {
                            commitUnsealCard(card, viaTap: false)
                        },
                        onTap: {
                            commitUnsealCard(card, viaTap: true)
                        }
                    )
                    .frame(width: geo.size.width, height: geo.size.height)
                    .accessibilityIdentifier("gallery_unseal_tear_strip")
                }
            }
        }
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
                    Text(fzL("gallery.new_manual"))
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

    private func honestAutoScanCompactEntry(action: FolioGalleryWelcomeSecondaryAction) -> some View {
        let copy: (title: String, subtitle: String, icon: String) = {
            switch action {
            case .requestAutoScan:
                return (fzL("gallery.scan_card.enable_title"), fzL("gallery.scan_card.enable_sub"), "film.stack")
            case .reenableAutoScan:
                return (fzL("gallery.scan_card.resume_title"), fzL("gallery.scan_card.resume_sub"), "film.stack")
            case .manageLimitedPhotos:
                return (fzL("gallery.scan_card.limited_title"), fzL("gallery.scan_card.limited_sub"), "photo.on.rectangle.angled")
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

    private func glassineSleeveBackground(peekImage: CGImage?, unsealProgress: CGFloat = 0.0) -> some View {
        let p = min(1.0, max(0.0, unsealProgress))
        let vellumAlpha = FolioUnsealTearStripPolicy.vellumOpacity(for: p)
        let blurRadius = FolioUnsealTearStripPolicy.peekImageBlurRadius(for: p, reduceMotion: reduceMotion)
        let imgScale = FolioUnsealTearStripPolicy.peekImageScale(for: p, reduceMotion: reduceMotion)
        let baseImgAlpha: Double = (palette.isDark ? 0.44 : 0.56) + (1.0 - (palette.isDark ? 0.44 : 0.56)) * Double(p)

        return ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [palette.envelopeInnerSurface, palette.envelopeSurface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let peekImage {
                GeometryReader { geo in
                    let revealFrac = 0.68 + 0.32 * p
                    Image(uiImage: UIImage(cgImage: peekImage))
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .scaleEffect(imgScale)
                        .frame(width: geo.size.width * revealFrac, height: geo.size.height)
                        .clipped()
                        .blur(radius: blurRadius)
                        .opacity(baseImgAlpha)
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    // Real-time peeling glassine vellum mask: slides rightward & thins out 1:1 with finger tear progress
                    LinearGradient(
                        stops: [
                            .init(color: palette.envelopeInnerSurface.opacity(min(0.98, vellumAlpha + 0.06)), location: 0.0),
                            .init(color: palette.envelopeSurface.opacity(vellumAlpha), location: 0.46),
                            .init(color: palette.envelopeSurface.opacity(max(0.08, vellumAlpha * (palette.isDark ? 0.56 : 0.48))), location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .offset(x: reduceMotion ? 0 : geo.size.width * p * 0.62)
                    .opacity(reduceMotion ? vellumAlpha : 1.0)

                    // Subtle readability scrim behind left editorial title when vellum peels open
                    if p > 0.12 {
                        LinearGradient(
                            stops: [
                                .init(color: palette.envelopeInnerSurface.opacity(Double(min(1.0, p)) * 0.72), location: 0.0),
                                .init(color: palette.envelopeInnerSurface.opacity(Double(min(1.0, p)) * 0.36), location: 0.52),
                                .init(color: Color.clear, location: 0.82),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
                }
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
                .opacity(max(0.15, 1.0 - Double(p) * 0.75))
        }
    }

    // MARK: - Compact Horizontal Official Edition Specimens Shelf (Includes Daylight Press)

    private var compactOfficialSpecimensSection: some View {
        let samples = honestFirstLaunchSamples
        let cardW: CGFloat = min(116, max(100, (metrics.containerWidth - wallHorizontalPadding * 2 - 20) / 3.15))

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(fzL("gallery.samples.header"))
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Text(fzL("common.pack_count", samples.count))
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
        .task(id: "prewarm_samples|\(FolioOutputIdentity.currentRenderVersion)|\(fontRefreshGeneration)|\(FolioL10n.currentLanguage().rawValue)") {
            await prewarmAllHonestSampleThumbnailsConcurrently(samples)
        }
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
            .task(id: "\(sample.id)|\(fontRefreshGeneration)|\(FolioL10n.currentLanguage().rawValue)") {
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
            .accessibilityLabel(fzL("gallery.samples.a11y", editionIndex, sample.title, sample.styleTag))
            .accessibilityIdentifier("honest_sample_card_\(sample.stylePack.rawValue)")
        }
    }

    private func prewarmAllHonestSampleThumbnailsConcurrently(_ samples: [FolioHonestFirstLaunchSample]) async {
        let renderVer = FolioOutputIdentity.currentRenderVersion
        let fontGen = fontRefreshGeneration
        let lang = FolioL10n.currentLanguage().rawValue
        var missing: [FolioHonestFirstLaunchSample] = []
        for sample in samples {
            let cacheKey = "\(sample.id)|\(renderVer)|\(fontGen)|\(lang)"
            if let cached = Self.sharedSampleThumbCache.object(forKey: cacheKey as NSString) {
                renderedSampleThumbnails[sample.id] = cached
            } else if !renderingSampleIds.contains(cacheKey) {
                renderingSampleIds.insert(cacheKey)
                missing.append(sample)
            }
        }
        guard !missing.isEmpty else { return }
        defer {
            for sample in missing {
                renderingSampleIds.remove("\(sample.id)|\(renderVer)|\(fontGen)|\(lang)")
            }
        }

        await withTaskGroup(of: (String, UIImage?).self) { group in
            for sample in missing {
                let sampleId = sample.id
                let snap = sample.makeSnapshot()
                group.addTask(priority: .userInitiated) {
                    guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else {
                        return (sampleId, nil)
                    }
                    let (cg, _) = RealPhotoArtboardEngine.render(
                        output: output,
                        scale: 0.34,
                        strict: false,
                        preferAnalysisTier: true
                    )
                    return (sampleId, cg.map { UIImage(cgImage: $0) })
                }
            }
            for await (sampleId, img) in group {
                if let img {
                    let cacheKey = "\(sampleId)|\(renderVer)|\(fontGen)|\(lang)" as NSString
                    Self.sharedSampleThumbCache.setObject(img, forKey: cacheKey)
                    if renderedSampleThumbnails[sampleId] == nil || fontGen == fontRefreshGeneration {
                        renderedSampleThumbnails[sampleId] = img
                    }
                }
            }
        }
    }

    private func renderHonestSampleThumbnailIfNeeded(_ sample: FolioHonestFirstLaunchSample) async {
        let renderVer = FolioOutputIdentity.currentRenderVersion
        let fontGen = fontRefreshGeneration
        let lang = FolioL10n.currentLanguage().rawValue
        let cacheKey = "\(sample.id)|\(renderVer)|\(fontGen)|\(lang)"
        if let cached = Self.sharedSampleThumbCache.object(forKey: cacheKey as NSString) {
            if renderedSampleThumbnails[sample.id] == nil {
                renderedSampleThumbnails[sample.id] = cached
            }
            return
        }
        guard !renderingSampleIds.contains(cacheKey) else { return }
        renderingSampleIds.insert(cacheKey)
        defer { renderingSampleIds.remove(cacheKey) }

        let snap = sample.makeSnapshot()
        let uiImg: UIImage? = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else { return nil }
            let (cg, _) = RealPhotoArtboardEngine.render(
                output: output,
                scale: 0.34,
                strict: false,
                preferAnalysisTier: true
            )
            return cg.map { UIImage(cgImage: $0) }
        }.value

        if let uiImg {
            Self.sharedSampleThumbCache.setObject(uiImg, forKey: cacheKey as NSString)
            if renderedSampleThumbnails[sample.id] == nil || fontGen == fontRefreshGeneration {
                renderedSampleThumbnails[sample.id] = uiImg
            }
        }
    }

    // MARK: - Bottom Floating Minimal Physical Copper-Ring Shutter (`＋`) + Single-Line Offline Privacy Footnote

    private var bottomPrivacyOnlyDock: some View {
        Button {
            onOpenPrivacy()
        } label: {
            Text(fzL("brand.offline_footer"))
                .font(FolioType.micro)
                .tracking(FolioType.microTracking)
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 14)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fzL("brand.offline_footer_a11y"))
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
            .accessibilityLabel(fzL("gallery.fab.a11y"))
            .accessibilityIdentifier("gallery_wall_shutter_button")

            Button {
                onOpenPrivacy()
            } label: {
                Text(fzL("brand.offline_footer"))
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fzL("brand.offline_footer_a11y"))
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
