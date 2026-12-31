import CoreGraphics
import Foundation

// MARK: - Multi-Project Archive & Snapshot Persistence Subsystem

/// Single local-only saved favorite film stock + effective concentration (0...100%).
/// Strictly scoped to built-in `ArtboardFilmLUT` stocks; never stores external `.cube` paths or multi-slot presets.
public struct SavedFavoriteFilmSetting: Codable, Equatable, Sendable {
    public var filmLUT: ArtboardFilmLUT
    public var intensityPercent: Int
    public var savedAt: Date

    public var intensityScale: Double {
        Double(intensityPercent) / 100.0
    }

    public var shortSummary: String {
        "\(filmLUT.displayName) · \(intensityPercent)%"
    }

    public init(
        filmLUT: ArtboardFilmLUT,
        intensityPercent: Int,
        savedAt: Date = Date()
    ) {
        self.filmLUT = filmLUT.canonicalFlagshipStock
        self.intensityPercent = max(0, min(100, intensityPercent))
        self.savedAt = savedAt
    }

    private enum CodingKeys: String, CodingKey {
        case filmLUT, intensityPercent, savedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawLUT = try c.decode(ArtboardFilmLUT.self, forKey: .filmLUT)
        let rawPercent = try c.decode(Int.self, forKey: .intensityPercent)
        let decodedDate = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
        self.filmLUT = rawLUT.canonicalFlagshipStock
        self.intensityPercent = max(0, min(100, rawPercent))
        self.savedAt = decodedDate
    }
}

/// Persistent monotonic issue counter (`issue-counter.json`) assigning genuine sequential issue numbers (`No.001`, `No.002`...).
public struct IssueCounterState: Codable, Equatable, Sendable {
    public var nextIssueNumber: Int

    public init(nextIssueNumber: Int = 1) {
        self.nextIssueNumber = max(1, nextIssueNumber)
    }
}

/// Error raised when persisting the monotonic sequential issue counter (`issue-counter.json`) fails.
public enum IssueCounterError: LocalizedError, Sendable, Equatable {
    case persistenceFailed(String)

    public var errorDescription: String? {
        switch self {
        case .persistenceFailed(let reason):
            return fzL("store.archive.counter_failed", reason)
        }
    }
}

/// Atomic disk persistence and multi-project index facade for `SurfaceStore`.
public enum ProjectArchiveStore {
    public static let favoriteFilmSettingFilename = "favorite-film-setting.json"
    public static let issueCounterFilename = "issue-counter.json"
    private static let issueCounterLock = NSLock()

    public static func formatIssueNumber(_ number: Int) -> String {
        String(format: "No.%03d", max(1, number))
    }

    public static func issueCounterURL(in baseDirectory: URL) -> URL {
        baseDirectory.appendingPathComponent(issueCounterFilename)
    }

    /// Reads the next issue number without advancing it.
    public static func peekNextIssueNumber(in baseDirectory: URL) -> Int {
        issueCounterLock.lock()
        defer { issueCounterLock.unlock() }
        let url = issueCounterURL(in: baseDirectory)
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(IssueCounterState.self, from: data)
        else {
            return 1
        }
        return max(1, state.nextIssueNumber)
    }

    /// Atomically allocates and persists the next sequential issue number (`1, 2, 3...`).
    /// Never overwrites lower than `minimumNext` so existing indexed projects never collide.
    /// Throws `IssueCounterError.persistenceFailed` if reading an existing counter or persisting the updated counter fails,
    /// guaranteeing we never silently hand out duplicate issue numbers on disk errors.
    @discardableResult
    public static func allocateNextIssueNumber(in baseDirectory: URL, minimumNext: Int = 1) throws -> Int {
        issueCounterLock.lock()
        defer { issueCounterLock.unlock() }
        let fm = FileManager.default
        let url = issueCounterURL(in: baseDirectory)
        let currentNext: Int
        if fm.fileExists(atPath: url.path) {
            do {
                let data = try Data(contentsOf: url)
                let state = try JSONDecoder().decode(IssueCounterState.self, from: data)
                currentNext = max(1, state.nextIssueNumber)
            } catch {
                throw IssueCounterError.persistenceFailed(fzL("store.archive.counter_read_failed", error.localizedDescription))
            }
        } else {
            currentNext = 1
        }
        let allocated = max(currentNext, max(1, minimumNext))
        let updated = IssueCounterState(nextIssueNumber: allocated + 1)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(updated)
        } catch {
            throw IssueCounterError.persistenceFailed(error.localizedDescription)
        }
        let dir = url.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            LocalAssetStore.applyBackupExclusionPolicy(to: dir)
            try data.write(to: tmp, options: [.atomic])
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
            LocalAssetStore.applyBackupExclusionPolicy(to: url)
        } catch {
            try? fm.removeItem(at: tmp)
            throw IssueCounterError.persistenceFailed(error.localizedDescription)
        }
        return allocated
    }

    @MainActor
    public static func loadSnapshotDetailed(from url: URL) -> DiskLoadOutcome {
        SurfaceStore.loadFromDiskDetailed(url: url)
    }

    @MainActor
    public static func loadSnapshot(from url: URL) -> FolioSnapshot? {
        SurfaceStore.loadFromDisk(url: url)
    }

    public static func favoriteFilmSettingURL(in baseDirectory: URL) -> URL {
        baseDirectory.appendingPathComponent(favoriteFilmSettingFilename)
    }

    public static func loadFavoriteFilmSetting(from baseDirectory: URL) -> SavedFavoriteFilmSetting? {
        let url = favoriteFilmSettingURL(in: baseDirectory)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(SavedFavoriteFilmSetting.self, from: data) {
            return decoded
        }
        return try? JSONDecoder().decode(SavedFavoriteFilmSetting.self, from: data)
    }

    public static func saveFavoriteFilmSetting(_ setting: SavedFavoriteFilmSetting, to baseDirectory: URL) {
        let normalized = SavedFavoriteFilmSetting(
            filmLUT: setting.filmLUT,
            intensityPercent: setting.intensityPercent,
            savedAt: setting.savedAt
        )
        let url = favoriteFilmSettingURL(in: baseDirectory)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(normalized) else { return }
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        LocalAssetStore.applyBackupExclusionPolicy(to: dir)
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try data.write(to: tmp, options: [.atomic])
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
            LocalAssetStore.applyBackupExclusionPolicy(to: url)
        } catch {
            try? fm.removeItem(at: tmp)
        }
    }

    public static func clearFavoriteFilmSetting(in baseDirectory: URL) {
        let url = favoriteFilmSettingURL(in: baseDirectory)
        try? FileManager.default.removeItem(at: url)
    }
}

/// Summary entry stored in `projects-index.json` for fast multi-project listing.
public struct FolioProjectSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { projectId }
    public var projectId: String
    public var title: String
    public var coverAssetToken: String?
    public var totalPhotoCount: Int
    public var selectedPhotoCount: Int
    /// Actual photo count included in the active artifact (e.g. 18 in a 50-photo multi-page deck); nil in legacy indexes.
    public var includedPhotoCount: Int?
    public var publishMode: PublishMode
    /// Authoritative rendered multi-page count once computed; `nil` when not yet rendered or not a multi-page deck.
    public var resolvedPageCount: Int?
    /// Deterministic output identity matching the last persisted snapshot (optional for backward compatibility).
    public var outputIdentity: String?
    /// Genuine sequential issue number (`1 -> No.001`, `2 -> No.002`); `nil` in legacy indexes until backfilled.
    public var issueNumber: Int?
    /// Cached referenced asset tokens owned by this project so `deleteProject` performs O(N) in-memory reference counting
    /// without decoding every surviving project JSON on the main thread (`nil` in legacy indexes).
    public var assetTokens: [String]?
    public var updatedAt: Date
    public var isBuiltInDemo: Bool

    public var formattedIssueNumber: String? {
        guard let issueNumber, issueNumber > 0 else { return nil }
        return ProjectArchiveStore.formatIssueNumber(issueNumber)
    }

    public var effectiveIncludedPhotoCount: Int {
        if let includedPhotoCount {
            return max(0, min(selectedPhotoCount, includedPhotoCount))
        }
        if publishMode == .xiaohongshuCarousel && selectedPhotoCount > RealPhotoArtboardEngine.offlineDeckMaxPhotoCount {
            return RealPhotoArtboardEngine.offlineDeckMaxPhotoCount
        }
        return selectedPhotoCount
    }

    public init(
        projectId: String,
        title: String,
        coverAssetToken: String?,
        totalPhotoCount: Int,
        selectedPhotoCount: Int,
        includedPhotoCount: Int? = nil,
        publishMode: PublishMode,
        resolvedPageCount: Int? = nil,
        outputIdentity: String? = nil,
        issueNumber: Int? = nil,
        assetTokens: [String]? = nil,
        updatedAt: Date = Date(),
        isBuiltInDemo: Bool = false
    ) {
        self.projectId = projectId
        self.title = title
        self.coverAssetToken = coverAssetToken
        self.totalPhotoCount = totalPhotoCount
        self.selectedPhotoCount = selectedPhotoCount
        self.includedPhotoCount = includedPhotoCount
        self.publishMode = publishMode
        self.resolvedPageCount = resolvedPageCount
        self.outputIdentity = outputIdentity
        self.issueNumber = issueNumber
        self.assetTokens = assetTokens
        self.updatedAt = updatedAt
        self.isBuiltInDemo = isBuiltInDemo
    }
}

/// Persisted multi-project directory index (`projects-index.json`).
public struct ProjectsIndex: Codable, Sendable, Equatable {
    public var version: Int
    public var activeProjectId: String?
    public var projects: [FolioProjectSummary]

    public init(version: Int = 1, activeProjectId: String? = nil, projects: [FolioProjectSummary] = []) {
        self.version = version
        self.activeProjectId = activeProjectId
        self.projects = projects
    }
}

/// Detailed disk load outcome distinguishing empty/missing from corrupted files (never overwrites user drafts!).
public enum DiskLoadOutcome: Sendable, Equatable {
    case loaded(FolioSnapshot)
    case notFound
    case corrupted(fileURL: URL, detail: String)
}


// MARK: - Transactional Persisted Folio Snapshot

public struct FolioSnapshot: Codable, Sendable, Equatable {
    public var tripId: String
    public var threadId: String
    public var surfaceId: String
    public var rootComponentId: String
    public var title: String
    public var narrativeAnchor: String?
    public var narrativeStyle: NarrativeStyle
    public var publishMode: PublishMode
    public var whitespaceScale: Double
    public var frames: [SemanticFrame]
    public var palette: [String]
    public var components: [String: A2UIComponentNode]
    public var dataModel: JSONValue
    public var lockedAssets: [String: LockedAssetRecord]
    public var gradeStrategy: GroupGradePlan?
    public var lastAssistantSummary: String
    public var lastReasoning: String
    public var userConfirmedAudit: Bool
    public var themePreference: FolioThemePreference
    public var serverBaseURL: String
    public var activeRunId: String?
    /// Local-only monochrome flags keyed by assetToken (never serialized into OutboundPrivacyPayload).
    public var monochromeAssets: Set<String>
    /// Explicitly distinguishes a user-pinned cover from an automatically chosen cover.
    public var userLockedCoverToken: String?
    /// Explicitly distinguishes a user-pinned closing (finale) page photo in multi-page decks.
    public var userLockedClosingToken: String?
    /// Local-only metadata (true EXIF timestamps, utility flags, face quality, plain reasons).
    /// Never serialized into OutboundPrivacyPayload.
    public var frameLocalMetadata: [String: FrameLocalMetadata]
    /// Monotonically increasing revision guarding against stale background tasks & expired remote patches.
    public var projectRevision: UInt64
    /// Independently persisted Moments grid member set & slot order (up to 9 frames).
    public var activeMomentsOrder: [String]
    /// Independently persisted 3:4 Carousel member set & slide ordering.
    public var activeCarouselOrder: [String]
    /// Optional user-selected adaptive presentation archetype ("换个感觉 ↻"); nil means automatic DNA choice.
    public var preferredAdaptiveArchetype: AdaptivePresentationArchetype?
    /// Optional real-photo freeform artboard draft state (backward-compatible; nil in legacy snapshots).
    public var artboardDraft: RealPhotoArtboardDraft?
    /// Optional director-streamed `foliozero.artboard/1.0` document committed via AG-UI `foliozero.artboard.v1`.
    public var curatedArtboardDocument: ArtboardDocument?
    /// Optional director-streamed multi-page `foliozero.artboard-deck/1.0` zine deck committed via AG-UI `foliozero.artboard.v1`.
    public var curatedArtboardDeck: ArtboardDeck?
    /// Genuine sequential issue number allocated by `ProjectArchiveStore` (`1 -> No.001`, `2 -> No.002`).
    public var issueNumber: Int?
    /// Last user edit timestamp for multi-project sorting.
    public var updatedAt: Date

    public var formattedIssueNumber: String {
        if let issueNumber, issueNumber > 0 {
            return ProjectArchiveStore.formatIssueNumber(issueNumber)
        }
        return isBuiltInDemo ? "SAMPLE" : "EDITION"
    }

    enum CodingKeys: String, CodingKey {
        case tripId, threadId, surfaceId, rootComponentId, title, narrativeAnchor, narrativeStyle, publishMode
        case whitespaceScale, frames, palette, components, dataModel, lockedAssets, gradeStrategy
        case lastAssistantSummary, lastReasoning, userConfirmedAudit, themePreference
        case serverBaseURL, activeRunId, monochromeAssets
        case userLockedCoverToken, userLockedClosingToken, frameLocalMetadata
        case projectRevision, activeMomentsOrder, activeCarouselOrder, preferredAdaptiveArchetype, artboardDraft, curatedArtboardDocument, curatedArtboardDeck, issueNumber, updatedAt
    }

    public static let fallbackLoopbackServerURL = "http://127.0.0.1:8787"

    public static func isLoopbackServerURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return trimmed.contains("127.0.0.1") || trimmed.contains("localhost")
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }

    public static func configuredBundleDefaultServerURL(bundle: Bundle = .main) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: "FolioZeroDefaultServerURL") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty
        else {
            return nil
        }
        return trimmed
    }

    public static func defaultServerBaseURL(bundle: Bundle = .main) -> String {
        configuredBundleDefaultServerURL(bundle: bundle) ?? fallbackLoopbackServerURL
    }

    public init(
        tripId: String = BuiltInFixtures.tripId,
        threadId: String = BuiltInFixtures.threadId,
        surfaceId: String = BuiltInFixtures.surfaceId,
        rootComponentId: String = "folio_root",
        title: String = BuiltInFixtures.defaultDemoTitle,
        narrativeAnchor: String? = nil,
        narrativeStyle: NarrativeStyle = .editorialClassic,
        publishMode: PublishMode = .momentsGrid,
        whitespaceScale: Double = 1.0,
        frames: [SemanticFrame] = [],
        palette: [String] = [],
        components: [String: A2UIComponentNode] = [:],
        dataModel: JSONValue = .object([:]),
        lockedAssets: [String: LockedAssetRecord] = [:],
        gradeStrategy: GroupGradePlan? = nil,
        lastAssistantSummary: String = "",
        lastReasoning: String = "",
        userConfirmedAudit: Bool = true,
        themePreference: FolioThemePreference = .system,
        serverBaseURL: String = FolioSnapshot.defaultServerBaseURL(),
        activeRunId: String? = nil,
        monochromeAssets: Set<String> = [],
        userLockedCoverToken: String? = nil,
        userLockedClosingToken: String? = nil,
        frameLocalMetadata: [String: FrameLocalMetadata] = [:],
        projectRevision: UInt64 = 1,
        activeMomentsOrder: [String] = [],
        activeCarouselOrder: [String] = [],
        preferredAdaptiveArchetype: AdaptivePresentationArchetype? = nil,
        artboardDraft: RealPhotoArtboardDraft? = nil,
        curatedArtboardDocument: ArtboardDocument? = nil,
        curatedArtboardDeck: ArtboardDeck? = nil,
        issueNumber: Int? = nil,
        updatedAt: Date = Date()
    ) {
        self.tripId = tripId
        self.threadId = threadId
        self.surfaceId = surfaceId
        self.rootComponentId = rootComponentId
        self.title = title
        self.narrativeAnchor = narrativeAnchor
        self.narrativeStyle = narrativeStyle
        self.publishMode = publishMode
        self.whitespaceScale = whitespaceScale
        self.frames = frames
        self.palette = palette
        self.components = components
        self.dataModel = dataModel
        self.lockedAssets = lockedAssets
        self.gradeStrategy = gradeStrategy
        self.lastAssistantSummary = lastAssistantSummary
        self.lastReasoning = lastReasoning
        self.userConfirmedAudit = userConfirmedAudit
        self.themePreference = themePreference
        self.serverBaseURL = serverBaseURL
        self.activeRunId = activeRunId
        self.monochromeAssets = monochromeAssets
        self.userLockedCoverToken = userLockedCoverToken
        self.userLockedClosingToken = userLockedClosingToken
        self.frameLocalMetadata = frameLocalMetadata
        self.projectRevision = projectRevision
        self.activeMomentsOrder = activeMomentsOrder
        self.activeCarouselOrder = activeCarouselOrder
        self.preferredAdaptiveArchetype = preferredAdaptiveArchetype
        self.artboardDraft = artboardDraft
        self.curatedArtboardDocument = curatedArtboardDocument
        self.curatedArtboardDeck = curatedArtboardDeck
        self.issueNumber = issueNumber
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tripId = try c.decode(String.self, forKey: .tripId)
        threadId = try c.decode(String.self, forKey: .threadId)
        surfaceId = try c.decode(String.self, forKey: .surfaceId)
        rootComponentId = try c.decode(String.self, forKey: .rootComponentId)
        title = try c.decode(String.self, forKey: .title)
        narrativeAnchor = try c.decodeIfPresent(String.self, forKey: .narrativeAnchor)
        narrativeStyle = try c.decode(NarrativeStyle.self, forKey: .narrativeStyle)
        publishMode = try c.decodeIfPresent(PublishMode.self, forKey: .publishMode) ?? .momentsGrid
        whitespaceScale = try c.decode(Double.self, forKey: .whitespaceScale)
        frames = try c.decode([SemanticFrame].self, forKey: .frames)
        palette = try c.decode([String].self, forKey: .palette)
        components = try c.decode([String: A2UIComponentNode].self, forKey: .components)
        dataModel = try c.decode(JSONValue.self, forKey: .dataModel)
        lockedAssets = try c.decode([String: LockedAssetRecord].self, forKey: .lockedAssets)
        gradeStrategy = try c.decodeIfPresent(GroupGradePlan.self, forKey: .gradeStrategy)
        lastAssistantSummary = try c.decode(String.self, forKey: .lastAssistantSummary)
        lastReasoning = try c.decode(String.self, forKey: .lastReasoning)
        userConfirmedAudit = try c.decode(Bool.self, forKey: .userConfirmedAudit)
        themePreference = try c.decode(FolioThemePreference.self, forKey: .themePreference)
        serverBaseURL = try c.decode(String.self, forKey: .serverBaseURL)
        activeRunId = try c.decodeIfPresent(String.self, forKey: .activeRunId)
        monochromeAssets = try c.decodeIfPresent(Set<String>.self, forKey: .monochromeAssets) ?? []
        userLockedCoverToken = try c.decodeIfPresent(String.self, forKey: .userLockedCoverToken)
        userLockedClosingToken = try c.decodeIfPresent(String.self, forKey: .userLockedClosingToken)
        frameLocalMetadata = try c.decodeIfPresent([String: FrameLocalMetadata].self, forKey: .frameLocalMetadata) ?? [:]
        projectRevision = try c.decodeIfPresent(UInt64.self, forKey: .projectRevision) ?? 1
        activeMomentsOrder = try c.decodeIfPresent([String].self, forKey: .activeMomentsOrder) ?? []
        activeCarouselOrder = try c.decodeIfPresent([String].self, forKey: .activeCarouselOrder) ?? []
        preferredAdaptiveArchetype = try c.decodeIfPresent(AdaptivePresentationArchetype.self, forKey: .preferredAdaptiveArchetype)
        artboardDraft = try c.decodeIfPresent(RealPhotoArtboardDraft.self, forKey: .artboardDraft)
        curatedArtboardDocument = try c.decodeIfPresent(ArtboardDocument.self, forKey: .curatedArtboardDocument)
        curatedArtboardDeck = try c.decodeIfPresent(ArtboardDeck.self, forKey: .curatedArtboardDeck)
        issueNumber = try c.decodeIfPresent(Int.self, forKey: .issueNumber)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    public func resolvedArtboardDraft() -> RealPhotoArtboardDraft {
        if let draft = artboardDraft {
            return draft
        }
        let recommended = RealPhotoArtboardEngine.detectScene(
            frames: eligibleFrames,
            localMetadata: frameLocalMetadata
        ).recommendedLayout
        return RealPhotoArtboardDraft(
            layoutKind: recommended,
            selectedTokens: [],
            notesByAssetToken: [:],
            customTitle: nil,
            customFootNote: nil,
            useAsCarouselCover: eligibleFrames.count >= RealPhotoArtboardEngine.offlineDeckMinPhotoCount,
            toneVariantIndex: 0
        )
    }

    /// Pure deterministic resolution of the active 33^3 Display-P3 film LUT & intensity percentage (0...100%),
    /// shared identically across Poster, Multi-Page Deck, Moments 3x3 Grid, and `FolioOutputIdentity`.
    public func resolvedEffectiveFilmSetting(pendingIntensityPercent: Int? = nil) -> (filmLUT: ArtboardFilmLUT, intensityPercent: Int) {
        let draft = resolvedArtboardDraft()
        let eligible = eligibleFrames
        let heroToken = userLockedCoverToken ?? coverAssetToken
        let hero = eligible.first(where: { $0.assetToken == heroToken }) ?? eligible.first

        let effectiveStock: RealPhotoArtboardEngine.GroupFilmStock = {
            if let overrideLUT = draft.filmLUTOverride {
                let isDarkroom = draft.layoutKind == .cinemaSequence || draft.layoutKind == .contactSheet
                return RealPhotoArtboardEngine.filmStock(for: overrideLUT, isDarkroom: isDarkroom)
            }
            if let pack = draft.stylePack {
                return RealPhotoArtboardEngine.filmStock(for: pack)
            }
            if let hero {
                return RealPhotoArtboardEngine.recommendedGroupFilmStock(
                    frames: eligible,
                    heroFrame: hero,
                    layoutKind: draft.layoutKind,
                    stylePack: nil,
                    lutOverride: nil
                )
            }
            let inferred = FolioStylePack.inferred(from: draft.layoutKind)
            return RealPhotoArtboardEngine.filmStock(for: inferred)
        }()

        let effectivePercent: Int = {
            if let pending = pendingIntensityPercent {
                return max(0, min(100, pending))
            }
            if let explicitScale = draft.filmIntensityScale {
                return Int((max(0.0, min(1.0, explicitScale)) * 100.0).rounded())
            }
            return Int((max(0.0, min(1.0, effectiveStock.intensity)) * 100.0).rounded())
        }()

        return (effectiveStock.lut.canonicalFlagshipStock, effectivePercent)
    }

    public var isBuiltInDemo: Bool {
        BuiltInFixtures.isBuiltInDemoTripId(tripId)
    }

    /// Deterministic CollectionStyleDNA derived purely from collection frames (never system dark/light mode).
    public func computedStyleDNA() -> CollectionStyleDNA {
        CollectionAtmosphereEngine.analyze(
            frames: frames,
            localMetadata: frameLocalMetadata,
            paletteHexes: palette,
            overrideArchetype: preferredAdaptiveArchetype,
            isBuiltInDemo: isBuiltInDemo
        )
    }

    public var eligibleFrames: [SemanticFrame] {
        frames.filter { !$0.isCulled }
    }

    public var culledFrames: [SemanticFrame] {
        frames.filter(\.isCulled)
    }

    public var coverAssetToken: String? {
        let eligible = eligibleFrames
        if let pinned = userLockedCoverToken,
           eligible.contains(where: { $0.assetToken == pinned })
        {
            return pinned
        }
        if publishMode == .xiaohongshuCarousel,
           RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: self)
        {
            let activeDeck = RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: self)
            let coverCandidates: [SemanticFrame] = {
                if let closing = userLockedClosingToken, activeDeck.count >= 2 {
                    let filtered = activeDeck.filter { $0.assetToken != closing }
                    if !filtered.isEmpty { return filtered }
                }
                return activeDeck
            }()
            return MomentsGridPlanner.selectAutoCover(from: coverCandidates, localMetadata: frameLocalMetadata)?.assetToken
                ?? coverCandidates.first?.assetToken
        }
        if let root = components[rootComponentId],
           let token = root.props["assetToken"]?.stringValue,
           eligible.contains(where: { $0.assetToken == token })
        {
            return token
        }
        return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: frameLocalMetadata)?.assetToken
            ?? eligible.first?.assetToken
    }

    public var isCoverLocked: Bool {
        guard let token = coverAssetToken else { return false }
        if userLockedCoverToken == token { return true }
        if lockedAssets[token]?.locked == true { return true }
        return frames.first(where: { $0.assetToken == token })?.locked == true
    }

    /// Single frozen Moments grid selection shared identically across preview, copy generation, and export.
    public func plannedMomentsCells() -> [MomentsGridCell] {
        MomentsGridPlanner.planGrid(
            frames: frames,
            coverAssetToken: coverAssetToken,
            userLockedCoverToken: userLockedCoverToken,
            localMetadata: frameLocalMetadata,
            pinnedOrder: activeMomentsOrder.isEmpty ? nil : activeMomentsOrder
        )
    }

    /// Single frozen 3:4 carousel slide sequence shared across preview, copy generation, and export.
    /// Decoupled from 9-slot `activeMomentsOrder` when eligibleFrames > 9 so dragging in Moments Grid
    /// NEVER truncates a 15-photo carousel down to 9 photos!
    public func plannedCarouselSlides() -> [EditorialCarouselSlide] {
        let eligible = eligibleFrames
        let resolvedOrder: [String]? = {
            if !activeCarouselOrder.isEmpty { return activeCarouselOrder }
            // Only mirror activeMomentsOrder when the whole roll fits inside <= 9 photos
            if !activeMomentsOrder.isEmpty && eligible.count <= 9 && activeMomentsOrder.count == eligible.count {
                return activeMomentsOrder
            }
            return nil
        }()
        let dna = computedStyleDNA()
        return EditorialCarouselPlanner.planSlides(
            frames: frames,
            coverAssetToken: coverAssetToken,
            title: title,
            narrativeAnchor: narrativeAnchor,
            paletteHexes: palette,
            userLockedCoverToken: userLockedCoverToken,
            localMetadata: frameLocalMetadata,
            isBuiltInDemo: isBuiltInDemo,
            pinnedOrder: resolvedOrder,
            archetype: dna.archetype
        )
    }

    /// Currently active curated preset matched across the cover / reference frame.
    public var activeOneTapPreset: DarkroomPreset {
        guard let ref = coverAssetToken ?? eligibleFrames.first?.assetToken,
              let frame = frames.first(where: { $0.assetToken == ref })
        else {
            return .original
        }
        let mono = monochromeAssets.contains(ref)
        if let matched = (frame.manualGrade ?? .neutral).matchedPreset(
            isMonochrome: mono,
            requireNeutralExposure: false
        ) {
            return matched
        }
        return mono ? .silverMono : .original
    }

    /// True if any eligible frame currently carries a non-neutral grade or monochrome look.
    public var hasAnyActiveColorGrade: Bool {
        eligibleFrames.contains { frame in
            monochromeAssets.contains(frame.assetToken) || (frame.manualGrade.map { !$0.isNeutral } ?? false)
        }
    }

    /// Real EXIF time chapters (>2h gap or cross-day). Empty when no reliable capture timestamps exist.
    public func realTimeChapters() -> [PhotoTimeChapter] {
        OnDevicePhotoAnalyzer.buildRealTimeChapters(
            frames: eligibleFrames,
            metadataByToken: frameLocalMetadata
        )
    }

    /// Reusable local-only L1 SceneBrief aggregating top-15 1,303-class Vision tags, people buckets, OCR & EXIF times.
    public func localSceneBrief() -> CollectionSceneBrief {
        OnDevicePhotoAnalyzer.buildCollectionSceneBrief(
            frames: frames,
            metadataByToken: frameLocalMetadata
        )
    }
}


@MainActor
extension SurfaceStore {
    // MARK: - Safe Disk Bootstrap & Legacy Migration (Never Overwrites Empty Draft or Corrupted File!)

    func bootstrapFromDisk(
        autoLoadBuiltInIfEmpty: Bool,
        startWithEmptyLandingWhenNoUserProject: Bool
    ) {
        let fm = FileManager.default

        // 1. Check multi-project index first.
        // Once `projects-index.json` exists and decodes cleanly, it is the sole authoritative
        // source of truth for user projects — NEVER fall through to legacy `folio-snapshot.json`
        // or auto-seed built-in demo when the user explicitly deleted all projects (0 projects).
        if fm.fileExists(atPath: projectsIndexURL.path) {
            do {
                let indexData = try Data(contentsOf: projectsIndexURL)
                let index = try JSONDecoder().decode(ProjectsIndex.self, from: indexData)
                projectSummaries = index.projects.filter { !$0.isBuiltInDemo }.sorted { $0.updatedAt > $1.updatedAt }

                if projectSummaries.isEmpty {
                    isViewingEmptyLanding = true
                    isViewingGalleryWall = true
                    isReadOnlyDemoSession = false
                    snapshot = FolioSnapshot(tripId: "empty_landing", title: fzL("store.default.empty_title"))
                    lastAuditReport = Self.buildAuditReport(for: snapshot)
                    return
                }

                // Deterministically backfill unique sequential issue numbers for unnumbered legacy projects
                // BEFORE any snapshot is read, rendered, or exported so legacy rolls never collide on "No.001".
                backfillMissingIssueNumbersForLegacyProjectsIfNeeded(activeProjectId: index.activeProjectId)

                var candidateIds: [String] = []
                if let activeId = index.activeProjectId,
                   projectSummaries.contains(where: { $0.projectId == activeId })
                {
                    candidateIds.append(activeId)
                }
                for summary in projectSummaries where !candidateIds.contains(summary.projectId) {
                    candidateIds.append(summary.projectId)
                }

                for candidateId in candidateIds {
                    guard let snapURL = snapshotFileURL(forProjectId: candidateId),
                          fm.fileExists(atPath: snapURL.path)
                    else {
                        continue
                    }
                    switch Self.loadFromDiskDetailed(url: snapURL) {
                    case .loaded(var loaded):
                        ensurePersistedIssueNumber(for: &loaded)
                        snapshot = loaded
                        isViewingEmptyLanding = false
                        // Phase 2B: Returning users cold-launch cleanly onto the Gallery Wall Home instead of being dropped into last workspace.
                        isViewingGalleryWall = startWithEmptyLandingWhenNoUserProject
                        isReadOnlyDemoSession = loaded.isBuiltInDemo && startWithEmptyLandingWhenNoUserProject
                        lastAuditReport = Self.buildAuditReport(for: loaded)
                        return
                    case .corrupted(let fileURL, let detail):
                        // CRITICAL: Preserve corrupt file untouched on disk; never overwrite with demo!
                        corruptedArchiveURL = fileURL
                        corruptedArchiveError = fzL("store.archive.load_failed", detail)
                        snapshot = FolioSnapshot(tripId: candidateId, title: fzL("store.default.unrecovered_draft"))
                        isViewingEmptyLanding = false
                        isReadOnlyDemoSession = false
                        lastAuditReport = Self.buildAuditReport(for: snapshot)
                        return
                    case .notFound:
                        continue
                    }
                }

                // All indexed project files are missing on disk; stay cleanly empty rather than resurrecting legacy files.
                projectSummaries = []
                isViewingEmptyLanding = true
                isViewingGalleryWall = true
                isReadOnlyDemoSession = false
                snapshot = FolioSnapshot(tripId: "empty_landing", title: fzL("store.default.empty_title"))
                lastAuditReport = Self.buildAuditReport(for: snapshot)
                return
            } catch {
                corruptedArchiveURL = projectsIndexURL
                corruptedArchiveError = fzL("store.archive.index_failed")
                snapshot = FolioSnapshot(tripId: "corrupted_index", title: fzL("store.default.unrecovered_issue"))
                isViewingEmptyLanding = false
                isReadOnlyDemoSession = false
                lastAuditReport = Self.buildAuditReport(for: snapshot)
                return
            }
        }

        // 2. Check legacy single-file `folio-snapshot.json` (backup + safe load without overwriting empty/corrupt)
        if fm.fileExists(atPath: storageURL.path) {
            switch Self.loadFromDiskDetailed(url: storageURL) {
            case .loaded(let legacy):
                // If user emptied all frames (components.isEmpty), KEEP the user's empty draft!
                // Only upgrade an outdated <12-frame built-in demo seed.
                let isOutdatedDemoSeed = legacy.isBuiltInDemo && legacy.frames.count < 12 && !legacy.frames.isEmpty
                if isOutdatedDemoSeed && autoLoadBuiltInIfEmpty {
                    loadSeededBuiltInDemo(readOnly: startWithEmptyLandingWhenNoUserProject, persistToLegacyPath: !startWithEmptyLandingWhenNoUserProject)
                    return
                }
                if legacy.isBuiltInDemo && startWithEmptyLandingWhenNoUserProject {
                    // Clean transition for App launch: do not confuse fresh users with legacy built-in Kyoto seed
                    isViewingEmptyLanding = true
                    isViewingGalleryWall = true
                    isReadOnlyDemoSession = false
                    snapshot = FolioSnapshot(
                        tripId: "empty_landing",
                        title: fzL("store.default.empty_title"),
                        themePreference: legacy.themePreference,
                        serverBaseURL: legacy.serverBaseURL
                    )
                    lastAuditReport = Self.buildAuditReport(for: snapshot)
                    return
                }
                // Safe backup of legacy single file before registering in multi-project directory
                let backupURL = baseDirectory.appendingPathComponent("folio-snapshot.backup.json")
                if !fm.fileExists(atPath: backupURL.path) {
                    try? fm.copyItem(at: storageURL, to: backupURL)
                }
                snapshot = legacy
                if snapshot.isBuiltInDemo && snapshot.frameLocalMetadata.isEmpty {
                    snapshot.frameLocalMetadata = BuiltInFixtures.kyotoLocalMetadata()
                }
                isViewingEmptyLanding = false
                isViewingGalleryWall = startWithEmptyLandingWhenNoUserProject
                isReadOnlyDemoSession = false
                if !snapshot.isBuiltInDemo {
                    var migrated = snapshot
                    ensurePersistedIssueNumber(for: &migrated)
                    snapshot = migrated
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    if let data = try? encoder.encode(snapshot) {
                        if let projectURL = snapshotFileURL(forProjectId: snapshot.tripId) {
                            try? Self.writeAtomically(data, to: projectURL)
                        }
                        try? Self.writeAtomically(data, to: storageURL)
                    }
                    syncSnapshotIntoMultiProjectIndex()
                }
                lastAuditReport = Self.buildAuditReport(for: snapshot)
                return

            case .corrupted(let fileURL, let detail):
                // CRITICAL: NEVER overwrite a corrupted user file or substitute Kyoto demo!
                corruptedArchiveURL = fileURL
                corruptedArchiveError = fzL("store.archive.corrupted", detail)
                snapshot = FolioSnapshot(tripId: "corrupted_draft", title: fzL("store.default.unreadable_issue"))
                isViewingEmptyLanding = false
                isReadOnlyDemoSession = false
                lastAuditReport = Self.buildAuditReport(for: snapshot)
                return

            case .notFound:
                break
            }
        }

        // 3. Brand new launch with no disk files at all
        if startWithEmptyLandingWhenNoUserProject {
            isViewingEmptyLanding = true
            isViewingGalleryWall = true
            isReadOnlyDemoSession = false
            snapshot = FolioSnapshot(tripId: "empty_landing", title: fzL("store.default.empty_title"))
            lastAuditReport = Self.buildAuditReport(for: snapshot)
            return
        }

        if autoLoadBuiltInIfEmpty {
            loadSeededBuiltInDemo(readOnly: false, persistToLegacyPath: true)
        } else {
            snapshot = FolioSnapshot(tripId: "empty_draft", title: fzL("store.default.issue_title"))
            lastAuditReport = Self.buildAuditReport(for: snapshot)
        }
    }

    func loadSeededBuiltInDemo(
        kind: BuiltInFixtures.DemoShowcaseKind = .kyotoFullWalk,
        readOnly: Bool,
        persistToLegacyPath: Bool
    ) {
        activeDemoShowcaseKind = kind
        let seedFrames = BuiltInFixtures.showcaseFrames(for: kind)
        let seedMeta = BuiltInFixtures.showcaseLocalMetadata(for: kind)
        let seedPalette = BuiltInFixtures.showcasePalette(for: kind)
        let dna = CollectionAtmosphereEngine.analyze(
            frames: seedFrames,
            localMetadata: seedMeta,
            paletteHexes: seedPalette,
            isBuiltInDemo: true
        )
        let preferredMode: PublishMode = readOnly ? dna.recommendedPublishMode : snapshot.publishMode
        let demoTitle = kind.fullTitle

        let fresh = FolioSnapshot(
            tripId: kind.tripId,
            threadId: "thread_\(kind.tripId)",
            surfaceId: "surf_\(kind.tripId)",
            title: demoTitle,
            narrativeAnchor: demoTitle,
            publishMode: preferredMode,
            frames: seedFrames,
            palette: seedPalette,
            themePreference: snapshot.themePreference,
            serverBaseURL: snapshot.serverBaseURL,
            userLockedCoverToken: kind == .kyotoFullWalk ? nil : seedFrames.first?.assetToken,
            frameLocalMetadata: seedMeta
        )
        fallbackAlert = nil
        snapshot = fresh
        isViewingEmptyLanding = false
        isViewingGalleryWall = false
        isReadOnlyDemoSession = readOnly
        invalidateTransientExportState()

        if kind == .kyotoFullWalk {
            _ = applyEventBatchAtomically(BuiltInFixtures.initialKyotoEvents(), recordUndo: false, persistAfter: false)
            snapshot.frames = seedFrames
            snapshot.frameLocalMetadata = seedMeta
            snapshot.palette = seedPalette
            snapshot.title = demoTitle
            snapshot.narrativeAnchor = demoTitle
            snapshot.publishMode = preferredMode
            recomputeGradeStrategy()
        } else {
            rebuildEditorialSurfaceFromFrames(narrativeStyle: .editorialClassic)
            if let first = seedFrames.first {
                snapshot.lockedAssets[first.assetToken] = LockedAssetRecord(
                    locked: true,
                    role: "cover",
                    manualGrade: first.manualGrade
                )
            }
            snapshot.title = demoTitle
            snapshot.narrativeAnchor = demoTitle
            snapshot.publishMode = preferredMode
        }
        refreshAuditReport()
        if persistToLegacyPath && !readOnly {
            persistToDisk()
        }
    }

    /// Retries loading a corrupted archive from disk without mutating it.
    @discardableResult
    public func retryLoadCorruptedArchive() -> Bool {
        guard let url = corruptedArchiveURL else { return false }
        switch Self.loadFromDiskDetailed(url: url) {
        case .loaded(let loaded):
            corruptedArchiveError = nil
            corruptedArchiveURL = nil
            snapshot = loaded
            isViewingEmptyLanding = false
            isReadOnlyDemoSession = false
            refreshAuditReport()
            statusBanner = fzL("store.banner.draft_restored")
            return true
        case .corrupted(_, let detail):
            corruptedArchiveError = fzL("store.archive.retry_failed", detail)
            return false
        case .notFound:
            corruptedArchiveError = fzL("store.archive.not_found")
            return false
        }
    }

    // MARK: - Persistence (Atomic Tmp-Then-Replace, Multi-Project Folios/<projectId>/snapshot.json)

    public func snapshotFileURL(forProjectId projectId: String) -> URL? {
        let safe = projectId.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !safe.isEmpty else { return nil }
        return foliosDirectoryURL
            .appendingPathComponent(safe, isDirectory: true)
            .appendingPathComponent("snapshot.json")
    }

    static func writeAtomically(_ data: Data, to destination: URL) throws {
        let dir = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        LocalAssetStore.applyBackupExclusionPolicy(to: dir)
        let tmp = dir.appendingPathComponent("\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        try data.write(to: tmp, options: [.atomic])
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: destination)
        }
        LocalAssetStore.applyBackupExclusionPolicy(to: destination)
    }

    /// Allocates the next persistent sequential issue number (`No.001`, `No.002`...) in this store's archive directory.
    /// Throws if persisting `issue-counter.json` fails so duplicate issue numbers are never handed out silently.
    public func allocateNextIssueNumber() throws -> Int {
        let maxExisting = max(
            projectSummaries.compactMap(\.issueNumber).max() ?? 0,
            snapshot.issueNumber ?? 0
        )
        return try ProjectArchiveStore.allocateNextIssueNumber(
            in: storageURL.deletingLastPathComponent(),
            minimumNext: maxExisting + 1
        )
    }

    /// Assigns and persists unique sequential issue numbers in stable chronological order (`updatedAt` asc, then `projectId` asc)
    /// for all legacy user projects that do not yet carry an `issueNumber`.
    func backfillMissingIssueNumbersForLegacyProjectsIfNeeded(activeProjectId: String?) {
        guard !projectSummaries.isEmpty else { return }
        var updatedSummaries = projectSummaries
        var indexDirty = false
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        // Pass 1: Adopt any valid issueNumber already stored in a project's snapshot.json but absent from the index.
        for idx in updatedSummaries.indices {
            if let existing = updatedSummaries[idx].issueNumber, existing > 0 { continue }
            let projectId = updatedSummaries[idx].projectId
            if let snapURL = snapshotFileURL(forProjectId: projectId),
               case .loaded(let snap) = Self.loadFromDiskDetailed(url: snapURL),
               let snapIssue = snap.issueNumber, snapIssue > 0
            {
                updatedSummaries[idx].issueNumber = snapIssue
                indexDirty = true
            }
        }

        // Pass 2: Deterministically allocate unique issue numbers for truly unnumbered legacy projects (oldest first).
        var usedNumbers = Set(updatedSummaries.compactMap(\.issueNumber).filter { $0 > 0 })
        let unnumberedIndices = updatedSummaries.indices
            .filter { (updatedSummaries[$0].issueNumber ?? 0) <= 0 }
            .sorted { lhs, rhs in
                let a = updatedSummaries[lhs]
                let b = updatedSummaries[rhs]
                if a.updatedAt != b.updatedAt { return a.updatedAt < b.updatedAt }
                return a.projectId < b.projectId
            }

        for idx in unnumberedIndices {
            let nextMin = (usedNumbers.max() ?? 0) + 1
            let assigned: Int
            do {
                assigned = try ProjectArchiveStore.allocateNextIssueNumber(
                    in: storageURL.deletingLastPathComponent(),
                    minimumNext: nextMin
                )
            } catch {
                statusBanner = error.localizedDescription
                break
            }
            usedNumbers.insert(assigned)
            updatedSummaries[idx].issueNumber = assigned
            indexDirty = true

            let projectId = updatedSummaries[idx].projectId
            if let snapURL = snapshotFileURL(forProjectId: projectId),
               case .loaded(var snap) = Self.loadFromDiskDetailed(url: snapURL)
            {
                snap.issueNumber = assigned
                if let data = try? encoder.encode(snap) {
                    try? Self.writeAtomically(data, to: snapURL)
                }
            }
        }

        if indexDirty {
            projectSummaries = updatedSummaries
            let index = ProjectsIndex(
                version: 1,
                activeProjectId: activeProjectId ?? updatedSummaries.first?.projectId,
                projects: updatedSummaries
            )
            if let data = try? encoder.encode(index) {
                try? Self.writeAtomically(data, to: projectsIndexURL)
            }
        }
    }

    /// Ensures a non-demo snapshot has a unique persisted issue number on first load/output,
    /// adopting any valid index assignment or allocating & persisting a new monotonic issue number.
    func ensurePersistedIssueNumber(for target: inout FolioSnapshot) {
        guard !target.isBuiltInDemo else { return }
        if let existing = target.issueNumber, existing > 0 { return }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        if let summaryIssue = projectSummaries.first(where: { $0.projectId == target.tripId })?.issueNumber,
           summaryIssue > 0
        {
            target.issueNumber = summaryIssue
            if let snapURL = snapshotFileURL(forProjectId: target.tripId),
               let data = try? encoder.encode(target)
            {
                try? Self.writeAtomically(data, to: snapURL)
            }
            return
        }

        do {
            let assigned = try allocateNextIssueNumber()
            target.issueNumber = assigned
            if let snapURL = snapshotFileURL(forProjectId: target.tripId),
               let data = try? encoder.encode(target)
            {
                try? Self.writeAtomically(data, to: snapURL)
            }
            if let idx = projectSummaries.firstIndex(where: { $0.projectId == target.tripId }) {
                projectSummaries[idx].issueNumber = assigned
                let index = ProjectsIndex(
                    version: 1,
                    activeProjectId: snapshot.isBuiltInDemo ? projectSummaries.first?.projectId : snapshot.tripId,
                    projects: projectSummaries
                )
                if let indexData = try? encoder.encode(index) {
                    try? Self.writeAtomically(indexData, to: projectsIndexURL)
                }
            }
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    public func persistToDisk() {
        // Read-only demo session, empty landing, or corrupted recovery state MUST NEVER overwrite user data on disk!
        guard !isReadOnlyDemoSession, !isViewingEmptyLanding, corruptedArchiveError == nil else {
            return
        }
        if !snapshot.isBuiltInDemo && snapshot.issueNumber == nil {
            if let existingSummaryIssue = projectSummaries.first(where: { $0.projectId == snapshot.tripId })?.issueNumber,
               existingSummaryIssue > 0
            {
                snapshot.issueNumber = existingSummaryIssue
            } else {
                do {
                    snapshot.issueNumber = try allocateNextIssueNumber()
                } catch {
                    statusBanner = error.localizedDescription
                }
            }
        }
        snapshot.updatedAt = Date()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }

        if snapshot.isBuiltInDemo {
            // Test compatibility path when SurfaceStore(storageURL:) runs built-in demo in non-readonly mode
            try? Self.writeAtomically(data, to: storageURL)
            return
        }

        // Persist into isolated project directory Folios/<projectId>/snapshot.json + atomic projects-index.json
        if let projectURL = snapshotFileURL(forProjectId: snapshot.tripId) {
            try? Self.writeAtomically(data, to: projectURL)
        }
        // Keep legacy storageURL updated for backward compatibility with direct file-based tests
        try? Self.writeAtomically(data, to: storageURL)
        syncSnapshotIntoMultiProjectIndex()
        bumpArchiveMutationGeneration()
        bumpAssetReferenceMutationGeneration()
    }

    func syncSnapshotIntoMultiProjectIndex() {
        guard !snapshot.isBuiltInDemo else { return }
        let currentIdentity = FolioOutputIdentity.compute(from: snapshot, assetStore: assetStore).layoutIdentity
        // Invalidate mismatched cached page counts immediately when output identity changed
        if let cachedId = resolvedDeckPageIdentityByProject[snapshot.tripId], cachedId != currentIdentity {
            resolvedDeckPageCountByProject.removeValue(forKey: snapshot.tripId)
            resolvedDeckPageIdentityByProject.removeValue(forKey: snapshot.tripId)
        }
        let matchingSummaryCount: Int? = {
            guard let prev = projectSummaries.first(where: { $0.projectId == snapshot.tripId }),
                  prev.outputIdentity == currentIdentity
            else { return nil }
            return prev.resolvedPageCount
        }()
        let existingResolvedPages = resolvedDeckPageCount(forProjectId: snapshot.tripId, expectedIdentity: currentIdentity)
            ?? matchingSummaryCount
        let resolvedPages: Int? = {
            guard snapshot.publishMode == .xiaohongshuCarousel else { return nil }
            return RealPhotoArtboardEngine.resolvedDeckPageCount(
                for: snapshot,
                renderedPageCount: existingResolvedPages
            )
        }()
        let includedCount: Int = {
            switch snapshot.publishMode {
            case .xiaohongshuCarousel:
                return RealPhotoArtboardEngine.activeCarouselTokens(for: snapshot).count
            case .momentsGrid:
                return snapshot.plannedMomentsCells().count
            case .artboardPoster:
                return RealPhotoArtboardEngine.selectPosterFrames(
                    from: snapshot,
                    draft: snapshot.resolvedArtboardDraft()
                ).frames.count
            case .longFormZine:
                return snapshot.eligibleFrames.count
            }
        }()
        let summary = FolioProjectSummary(
            projectId: snapshot.tripId,
            title: displayTitleForProjectSummary(snapshot),
            coverAssetToken: snapshot.coverAssetToken ?? snapshot.frames.first?.assetToken,
            totalPhotoCount: snapshot.frames.count,
            selectedPhotoCount: snapshot.eligibleFrames.count,
            includedPhotoCount: includedCount,
            publishMode: snapshot.publishMode,
            resolvedPageCount: resolvedPages,
            outputIdentity: currentIdentity,
            issueNumber: snapshot.issueNumber,
            assetTokens: Array(Set(snapshot.frames.map(\.assetToken))).sorted(),
            updatedAt: snapshot.updatedAt,
            isBuiltInDemo: false
        )
        var updatedList = projectSummaries.filter { $0.projectId != snapshot.tripId }
        updatedList.insert(summary, at: 0)
        updatedList.sort { $0.updatedAt > $1.updatedAt }
        projectSummaries = updatedList

        let index = ProjectsIndex(
            version: 1,
            activeProjectId: snapshot.tripId,
            projects: updatedList
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(index) {
            try? Self.writeAtomically(data, to: projectsIndexURL)
        }
    }

    func displayTitleForProjectSummary(_ snap: FolioSnapshot) -> String {
        if let custom = snap.artboardDraft?.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty
        {
            return custom
        }
        if let anchor = snap.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
            return anchor
        }
        let eligible = snap.eligibleFrames
        let reliableDates: [Date] = snap.frames.compactMap { frame in
            guard let meta = snap.frameLocalMetadata[frame.assetToken],
                  meta.hasReliableCaptureTime,
                  let ts = meta.capturedTimestamp
            else { return nil }
            return Date(timeIntervalSince1970: ts)
        }
        let cal = Calendar(identifier: .gregorian)
        let daytimeExifCount = reliableDates.filter {
            let h = cal.component(.hour, from: $0)
            return h >= 6 && h < 18
        }.count
        let isDaytimeMajorityByExif = !reliableDates.isEmpty && daytimeExifCount * 2 >= reliableDates.count

        let heroFrame: SemanticFrame? = {
            if let pinned = snap.userLockedCoverToken,
               let f = eligible.first(where: { $0.assetToken == pinned })
            {
                return f
            }
            return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: snap.frameLocalMetadata) ?? eligible.first
        }()
        let genuineNightCount = eligible.filter { RealPhotoArtboardEngine.isGenuinelyNightLightFrame($0) }.count
        let heroIsGenuineNight = heroFrame.map { RealPhotoArtboardEngine.isGenuinelyNightLightFrame($0) } ?? false
        let isVerifiedNightCollection = !isDaytimeMajorityByExif
            && !eligible.isEmpty
            && ((eligible.count == 1 && heroIsGenuineNight)
                || (genuineNightCount >= 2 && genuineNightCount * 2 >= eligible.count))

        let detected = RealPhotoArtboardEngine.detectScene(
            frames: eligible,
            localMetadata: snap.frameLocalMetadata
        )
        let subjectTag: String = {
            if detected.kind != .general {
                return detected.kind.shortLabel
            }
            if isVerifiedNightCollection {
                return fzL("store.wall.night")
            }
            let goldenCount = eligible.filter { $0.sceneCategory == .goldenHour }.count
            if goldenCount >= 2 && goldenCount * 2 >= max(1, eligible.count) {
                return fzL("store.wall.dusk")
            }
            let chapters = RealPhotoArtboardEngine.buildNarrativeChapters(
                frames: eligible,
                localMetadata: snap.frameLocalMetadata,
                heroToken: heroFrame?.assetToken
            )
            if chapters.count >= 2 {
                let distinctLabels = chapters.compactMap(\.sceneDomain.shortTopicWord)
                let unique = distinctLabels.reduce(into: [String]()) { acc, item in
                    if !acc.contains(item) { acc.append(item) }
                }
                if unique.count >= 2 {
                    return fzL("store.wall.pair", unique[0], unique[1])
                }
            }
            if let primaryTopic = chapters.first?.sceneDomain.conciseDeckTitle {
                return primaryTopic
            }
            return fzL("store.wall.daily")
        }()

        if let firstDate = reliableDates.min() {
            let m = cal.component(.month, from: firstDate)
            let d = cal.component(.day, from: firstDate)
            return fzL("time.date_period", FolioL10n.monthDay(month: m, day: d), subjectTag)
        }
        let trimmed = snap.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != "午后杉木与斜阳" && trimmed != "这组照片" && trimmed != "Untitled Issue" {
            return trimmed
        }
        return subjectTag
    }

    /// Detailed disk loader that NEVER treats an empty-components user draft as missing/corrupted.
    public static func loadFromDiskDetailed(url: URL) -> DiskLoadOutcome {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .notFound
        }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(FolioSnapshot.self, from: data)
            return .loaded(decoded)
        } catch {
            return .corrupted(fileURL: url, detail: error.localizedDescription)
        }
    }

    public static func loadFromDisk(url: URL) -> FolioSnapshot? {
        if case .loaded(let snap) = loadFromDiskDetailed(url: url) {
            return snap
        }
        return nil
    }

    // MARK: - Multi-Project Switching & Read-Only Demo Showcase

    /// Opens one of the 3 curated showcase collections as an isolated READ-ONLY session
    /// (never overwrites user projects, and remembers the exact pre-demo project to return to).
    public func openReadOnlyDemoShowcase(kind: BuiltInFixtures.DemoShowcaseKind = .kyotoFullWalk) {
        if !isReadOnlyDemoSession {
            wasEmptyLandingBeforeDemo = isViewingEmptyLanding
            projectIdBeforeDemo = (!isViewingEmptyLanding && !snapshot.isBuiltInDemo) ? snapshot.tripId : nil
        }
        importEpoch &+= 1
        activeImportTask?.cancel()
        activeImportTask = nil
        streamingImportPreview = nil
        isBusy = false
        busyMessage = nil
        undoStack.removeAll()
        gradeUndoStack.removeAll()
        invalidateRemoteSession()
        invalidateTransientExportState()
        corruptedArchiveError = nil
        corruptedArchiveURL = nil
        loadSeededBuiltInDemo(kind: kind, readOnly: true, persistToLegacyPath: false)
        statusBanner = nil
    }

    /// Persists a pending debounced VernierRuler film-intensity tweak strictly to `targetTripId`
    /// even if `snapshot.tripId` has already transitioned to another project (prevents losing the last tweak on switch).
    public func flushPendingFilmIntensity(forTripId targetTripId: String, scale: Double) {
        let clamped = max(0.0, min(1.0, scale))
        if snapshot.tripId == targetTripId {
            setFilmIntensityScale(clamped)
            return
        }
        guard !BuiltInFixtures.isBuiltInDemoTripId(targetTripId),
              let url = snapshotFileURL(forProjectId: targetTripId),
              case .loaded(var oldSnap) = Self.loadFromDiskDetailed(url: url)
        else {
            return
        }
        var draft = oldSnap.resolvedArtboardDraft()
        let prev = draft.filmIntensityScale ?? 1.0
        guard abs(prev - clamped) > 0.001 else { return }
        draft.filmIntensityScale = clamped
        oldSnap.artboardDraft = draft
        oldSnap.projectRevision &+= 1
        oldSnap.updatedAt = Date()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(oldSnap) {
            try? Self.writeAtomically(data, to: url)
        }
    }

    /// Switches to a persisted user project by ID, incrementing projectRevision to invalidate stale tasks.
    @discardableResult
    public func switchToProject(projectId: String) -> Bool {
        pendingDialFlushHandler?()
        if let demoKind = BuiltInFixtures.demoShowcaseKind(forTripId: projectId) {
            openReadOnlyDemoShowcase(kind: demoKind)
            return true
        }
        guard let url = snapshotFileURL(forProjectId: projectId) else { return false }
        switch Self.loadFromDiskDetailed(url: url) {
        case .loaded(var loaded):
            importEpoch &+= 1
            activeImportTask?.cancel()
            activeImportTask = nil
            streamingImportPreview = nil
            isBusy = false
            busyMessage = nil
            undoStack.removeAll()
            gradeUndoStack.removeAll()
            invalidateRemoteSession()
            invalidateTransientExportState()
            corruptedArchiveError = nil
            corruptedArchiveURL = nil
            loaded.projectRevision = max(1, loaded.projectRevision)
            ensurePersistedIssueNumber(for: &loaded)
            snapshot = loaded
            applyBundleDefaultServerURLIfNeeded()
            isViewingEmptyLanding = false
            isViewingGalleryWall = false
            isReadOnlyDemoSession = false
            mutationGeneration += 1
            bumpArchiveMutationGeneration()
            refreshAuditReport()
            // Update activeProjectId in index
            let index = ProjectsIndex(version: 1, activeProjectId: loaded.tripId, projects: projectSummaries)
            if let data = try? JSONEncoder().encode(index) {
                try? Self.writeAtomically(data, to: projectsIndexURL)
            }
            statusBanner = nil
            return true
        case .corrupted(let fileURL, let detail):
            corruptedArchiveURL = fileURL
            corruptedArchiveError = fzL("store.archive.switch_failed", detail)
            return false
        case .notFound:
            return false
        }
    }

    /// Returns from the full-screen stage to the Gallery Wall Home without mutating user data.
    public func openGalleryWall() {
        if isReadOnlyDemoSession {
            let priorId = projectIdBeforeDemo
            projectIdBeforeDemo = nil
            wasEmptyLandingBeforeDemo = false
            invalidateTransientExportState()
            isReadOnlyDemoSession = false
            if let priorId, projectSummaries.contains(where: { $0.projectId == priorId }),
               let url = snapshotFileURL(forProjectId: priorId),
               case .loaded(let loaded) = Self.loadFromDiskDetailed(url: url)
            {
                snapshot = loaded
                isViewingEmptyLanding = false
                refreshAuditReport()
            } else if projectSummaries.isEmpty {
                isViewingEmptyLanding = true
                snapshot = FolioSnapshot(
                    tripId: "empty_landing",
                    title: fzL("store.default.empty_title"),
                    themePreference: snapshot.themePreference,
                    serverBaseURL: snapshot.serverBaseURL
                )
                refreshAuditReport()
            }
        }
        invalidateTransientExportState()
        isViewingGalleryWall = true
        statusBanner = nil
    }

    /// Updates strictly local display titles (`title`, `artboardDraft.customTitle`, local root component title).
    /// Privacy firewall invariant: NEVER writes user-entered private shelf/rename titles into `narrativeAnchor`,
    /// because `narrativeAnchor` is part of the allowlisted `OutboundPrivacyPayload`.
    private func applySyncedProjectTitle(_ newTitle: String, to snap: inout FolioSnapshot) {
        snap.title = newTitle
        var draft = snap.resolvedArtboardDraft()
        draft.customTitle = newTitle
        draft.hideAutoTitle = false
        snap.artboardDraft = draft
        for (compId, existingComp) in snap.components {
            guard let compName = existingComp.componentName else { continue }
            var updatedProps = existingComp.props
            if (compId == snap.rootComponentId && updatedProps["title"] != nil)
                || compName == "HeroSpread"
                || compName == "EditorialSpread"
                || compName == "LongFormZine"
            {
                updatedProps["title"] = .string(newTitle)
                var nextComp = existingComp
                nextComp.component[compName] = .object(updatedProps)
                snap.components[compId] = nextComp
            }
        }
    }

    /// Renames a persisted user project title on shelf & disk (read-only demo cannot be renamed).
    /// Atomic fail-safe: rolls back disk & in-memory state if either project JSON or index persistence fails.
    @discardableResult
    public func renameProject(projectId: String, newTitle: String) -> Bool {
        guard !BuiltInFixtures.isBuiltInDemoTripId(projectId) else { return false }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let bounded = String(trimmed.prefix(32))

        let isActiveOpen = (!isReadOnlyDemoSession && !isViewingEmptyLanding && snapshot.tripId == projectId)
        guard var targetSnap = isActiveOpen ? snapshot : loadPersistedSnapshot(projectId: projectId) else {
            return false
        }
        applySyncedProjectTitle(bounded, to: &targetSnap)
        targetSnap.projectRevision &+= 1
        targetSnap.updatedAt = Date()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(targetSnap),
              let snapURL = snapshotFileURL(forProjectId: projectId)
        else { return false }

        let previousSnapData = try? Data(contentsOf: snapURL)
        let previousStorageData = isActiveOpen ? (try? Data(contentsOf: storageURL)) : nil

        do {
            try Self.writeAtomically(data, to: snapURL)
        } catch {
            return false
        }

        if isActiveOpen {
            do {
                try Self.writeAtomically(data, to: storageURL)
            } catch {
                if let previousSnapData {
                    try? Self.writeAtomically(previousSnapData, to: snapURL)
                }
                return false
            }
        }

        let newIdentity = FolioOutputIdentity.compute(from: targetSnap, assetStore: assetStore).layoutIdentity
        var nextSummaries = projectSummaries
        if let idx = nextSummaries.firstIndex(where: { $0.projectId == projectId }) {
            let old = nextSummaries[idx]
            nextSummaries[idx] = FolioProjectSummary(
                projectId: old.projectId,
                title: bounded,
                coverAssetToken: old.coverAssetToken,
                totalPhotoCount: old.totalPhotoCount,
                selectedPhotoCount: old.selectedPhotoCount,
                includedPhotoCount: old.includedPhotoCount,
                publishMode: old.publishMode,
                resolvedPageCount: old.resolvedPageCount,
                outputIdentity: newIdentity,
                issueNumber: targetSnap.issueNumber ?? old.issueNumber,
                assetTokens: Array(Set(targetSnap.frames.map(\.assetToken))).sorted(),
                updatedAt: targetSnap.updatedAt,
                isBuiltInDemo: false
            )
            nextSummaries.sort { $0.updatedAt > $1.updatedAt }
        }

        let activeId = (!isReadOnlyDemoSession && !isViewingEmptyLanding) ? targetSnap.tripId : nextSummaries.first?.projectId
        let index = ProjectsIndex(
            version: 1,
            activeProjectId: activeId,
            projects: nextSummaries
        )
        do {
            let idxData = try JSONEncoder().encode(index)
            try Self.writeAtomically(idxData, to: projectsIndexURL)
        } catch {
            if let previousSnapData {
                try? Self.writeAtomically(previousSnapData, to: snapURL)
            }
            if isActiveOpen, let previousStorageData {
                try? Self.writeAtomically(previousStorageData, to: storageURL)
            }
            return false
        }

        if isActiveOpen {
            snapshot = targetSnap
            mutationGeneration += 1
            invalidateTransientExportState()
        }
        projectSummaries = nextSummaries
        #if canImport(UIKit)
        FolioMemoryCoverCache.shared.invalidate(projectId: projectId)
        #endif
        FolioDiskCoverCache.shared.invalidate(projectId: projectId)
        bumpArchiveMutationGeneration()
        return true
    }

    /// Zero-copy duplicates an existing user project into a new shelf edition reusing all existing `asset://` working-copy tokens.
    /// Strictly bumps `assetReferenceMutationGeneration` BEFORE and AFTER disk write so concurrent orphan GC
    /// never deletes shared assets; deleting the duplicate later leaves the original project 100% intact.
    /// Atomic fail-safe: removes created duplicate folder and keeps in-memory state untouched if index write fails.
    @discardableResult
    public func duplicateProject(projectId: String) -> String? {
        guard !BuiltInFixtures.isBuiltInDemoTripId(projectId) else { return nil }
        guard let sourceSnap = loadPersistedSnapshot(projectId: projectId) else { return nil }

        // Fence concurrent background orphan GC immediately BEFORE adding new references on disk
        bumpAssetReferenceMutationGeneration()

        let newId = "folio_\(UUID().uuidString.prefix(8).lowercased())"
        let highestIssue = projectSummaries.compactMap(\.issueNumber).max() ?? 0
        let nextIssue = (try? allocateNextIssueNumber()) ?? (highestIssue + 1)
        let baseDisplayTitle = displayTitleForProjectSummary(sourceSnap)
        let copyTitle = (baseDisplayTitle.hasSuffix("副本") || baseDisplayTitle.hasSuffix("Copy")) ? baseDisplayTitle : String(fzL("common.copy_suffix", baseDisplayTitle).prefix(32))

        var copiedSnap = sourceSnap
        copiedSnap.tripId = newId
        copiedSnap.threadId = "thread_\(newId)"
        copiedSnap.surfaceId = "surf_\(newId)"
        copiedSnap.issueNumber = nextIssue
        copiedSnap.projectRevision = 1
        copiedSnap.updatedAt = Date()
        applySyncedProjectTitle(copyTitle, to: &copiedSnap)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(copiedSnap),
              let newURL = snapshotFileURL(forProjectId: newId)
        else { return nil }

        do {
            try Self.writeAtomically(data, to: newURL)
        } catch {
            return nil
        }

        let newIdentity = FolioOutputIdentity.compute(from: copiedSnap, assetStore: assetStore).layoutIdentity
        let resolvedPages: Int? = copiedSnap.publishMode == .xiaohongshuCarousel
            ? RealPhotoArtboardEngine.resolvedDeckPageCount(for: copiedSnap, renderedPageCount: nil)
            : nil
        let includedCount: Int = {
            switch copiedSnap.publishMode {
            case .xiaohongshuCarousel:
                return RealPhotoArtboardEngine.activeCarouselTokens(for: copiedSnap).count
            case .momentsGrid:
                return copiedSnap.plannedMomentsCells().count
            case .artboardPoster:
                return RealPhotoArtboardEngine.selectPosterFrames(from: copiedSnap, draft: copiedSnap.resolvedArtboardDraft()).frames.count
            case .longFormZine:
                return copiedSnap.eligibleFrames.count
            }
        }()

        let newSummary = FolioProjectSummary(
            projectId: newId,
            title: copyTitle,
            coverAssetToken: copiedSnap.coverAssetToken ?? copiedSnap.frames.first?.assetToken,
            totalPhotoCount: copiedSnap.frames.count,
            selectedPhotoCount: copiedSnap.eligibleFrames.count,
            includedPhotoCount: includedCount,
            publishMode: copiedSnap.publishMode,
            resolvedPageCount: resolvedPages,
            outputIdentity: newIdentity,
            issueNumber: nextIssue,
            assetTokens: Array(Set(copiedSnap.frames.map(\.assetToken))).sorted(),
            updatedAt: copiedSnap.updatedAt,
            isBuiltInDemo: false
        )
        var updatedList = projectSummaries.filter { $0.projectId != newId }
        updatedList.insert(newSummary, at: 0)
        updatedList.sort { $0.updatedAt > $1.updatedAt }

        let activeId = (!isReadOnlyDemoSession && !isViewingEmptyLanding) ? snapshot.tripId : updatedList.first?.projectId
        let index = ProjectsIndex(
            version: 1,
            activeProjectId: activeId,
            projects: updatedList
        )
        do {
            let idxData = try JSONEncoder().encode(index)
            try Self.writeAtomically(idxData, to: projectsIndexURL)
        } catch {
            try? FileManager.default.removeItem(at: newURL.deletingLastPathComponent())
            return nil
        }

        projectSummaries = updatedList
        bumpArchiveMutationGeneration()
        bumpAssetReferenceMutationGeneration()
        return newId
    }

    /// Loads a persisted user project snapshot from disk for quick gallery-wall preview or sharing.
    public func loadPersistedSnapshot(projectId: String) -> FolioSnapshot? {
        if !isReadOnlyDemoSession && !isViewingEmptyLanding && snapshot.tripId == projectId {
            if !snapshot.isBuiltInDemo && snapshot.issueNumber == nil {
                var updated = snapshot
                ensurePersistedIssueNumber(for: &updated)
                snapshot = updated
            }
            return snapshot
        }
        guard let url = snapshotFileURL(forProjectId: projectId),
              var loaded = Self.loadFromDisk(url: url)
        else { return nil }
        ensurePersistedIssueNumber(for: &loaded)
        return loaded
    }

    private static let legacyOrphanCleanupQueue = DispatchQueue(
        label: "foliozero.archive.legacy-orphan-cleanup",
        qos: .utility
    )

    private struct LegacySnapshotTokenEnvelope: Decodable {
        struct FrameRef: Decodable {
            let assetToken: String
        }
        let frames: [FrameRef]
    }

    private nonisolated static func decodeLegacyAssetTokens(from url: URL) -> [String]? {
        guard let data = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(LegacySnapshotTokenEnvelope.self, from: data)
        else {
            return nil
        }
        return envelope.frames.map(\.assetToken)
    }

    /// Collects all asset tokens currently referenced in memory (active open project + active streaming imports)
    /// so project deletion NEVER evicts assets still alive in RAM or mid-import.
    func collectLiveInMemoryProtectedAssetTokens(excludingProjectId: String? = nil) -> Set<String> {
        var tokens: Set<String> = []
        if !isReadOnlyDemoSession && !isViewingEmptyLanding && snapshot.tripId != excludingProjectId {
            tokens.formUnion(snapshot.frames.map(\.assetToken))
        }
        if let preview = streamingImportPreview, preview.targetTripId != excludingProjectId {
            for slot in preview.slots {
                if let token = slot.registeredToken {
                    tokens.insert(token)
                }
            }
        }
        for epochTokens in activeImportReferencedTokensByEpoch.values {
            tokens.formUnion(epochTokens)
        }
        return tokens
    }

    /// Test-only helper that drains the legacy orphan cleanup serial queue and awaits the MainActor handoff.
    internal func waitForLegacyOrphanCleanupForTesting() async {
        await withCheckedContinuation { continuation in
            Self.legacyOrphanCleanupQueue.async {
                continuation.resume()
            }
        }
        // Yield once on MainActor so any Task { @MainActor in ... } enqueued by the cleanup queue finishes.
        await Task.yield()
    }

    /// Scans `Folios/` on disk to see whether any surviving project directories remain outside `excludedProjectIds`.
    /// Returns `nil` if `foliosDir` (or its parent path) is unreachable, hits any permission/IO error,
    /// cannot be enumerated, or if ANY entry's `.isDirectoryKey` cannot be read
    /// (caller MUST fail-safe and abort orphan asset deletion!).
    /// Returns `[]` ONLY when the parent directory is verified accessible and `foliosDir` genuinely does not exist (`ENOENT`)
    /// or is an empty readable directory.
    internal nonisolated static func enumerateSurvivingDiskSnapshotURLs(
        in foliosDir: URL,
        excludingProjectIds: Set<String>
    ) -> [URL]? {
        let fm = FileManager.default
        let entries: [URL]
        do {
            entries = try fm.contentsOfDirectory(
                at: foliosDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch let error as NSError {
            let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
            let isNoSuchFile = (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError)
                || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT))
                || (underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(ENOENT))
            guard isNoSuchFile else {
                return nil
            }
            // Double-check via POSIX lstat/access so an unreadable parent directory (EACCES/EPERM)
            // is NEVER mistaken for a legitimately absent Folios directory!
            var st = stat()
            if lstat(foliosDir.path, &st) == 0 {
                // Path actually exists on disk despite contentsOfDirectory failing -> fail-safe abort!
                return nil
            }
            let statErr = errno
            guard statErr == ENOENT else {
                return nil
            }
            let parentPath = foliosDir.deletingLastPathComponent().path
            guard access(parentPath, R_OK | X_OK) == 0 else {
                return nil
            }
            return []
        }
        var urls: [URL] = []
        for entry in entries {
            let pid = entry.lastPathComponent
            if excludingProjectIds.contains(pid) { continue }
            guard let values = try? entry.resourceValues(forKeys: [.isDirectoryKey]),
                  let isDir = values.isDirectory
            else {
                return nil
            }
            if isDir {
                urls.append(entry.appendingPathComponent("snapshot.json"))
            }
        }
        return urls
    }

    /// Deletes a user project directory, cleans up orphaned working-copy assets not referenced by other projects,
    /// and updates the index (read-only demo cannot be deleted).
    ///
    /// Security & correctness invariants:
    /// - NEVER trusts secondary index `summary.assetTokens` to decide deletions (index write may lag behind project JSON).
    /// - Always scans real on-disk surviving project JSONs (disk `Folios/*` union index surviving IDs) off main thread.
    /// - Fail-safe: ANY read/decode error on a surviving archive immediately aborts orphan asset deletion (0 false removals).
    /// - Fences background completion against `assetReferenceMutationGeneration` (bumped on persist/import, NOT read-only switch).
    @discardableResult
    public func deleteProject(projectId: String) -> Bool {
        guard !BuiltInFixtures.isBuiltInDemoTripId(projectId) else { return false }
        let stayOnGalleryWall = isViewingGalleryWall

        if snapshot.tripId == projectId || streamingImportPreview?.targetTripId == projectId {
            importEpoch &+= 1
            activeImportTask?.cancel()
            activeImportTask = nil
            streamingImportPreview = nil
            isBusy = false
            busyMessage = nil
        }

        let deletedSummary = projectSummaries.first { $0.projectId == projectId }
        let deletedSnapURL = snapshotFileURL(forProjectId: projectId)
        let deletedDirURL = deletedSnapURL?.deletingLastPathComponent()

        let hasAuthoritativeInMemoryDeletedTokens = (!isReadOnlyDemoSession && !isViewingEmptyLanding && snapshot.tripId == projectId)
        var candidateTokensToClean: Set<String> = []
        if hasAuthoritativeInMemoryDeletedTokens {
            candidateTokensToClean.formUnion(snapshot.frames.map(\.assetToken))
        }
        if let cached = deletedSummary?.assetTokens {
            candidateTokensToClean.formUnion(cached)
        }
        let needsDiskDeletedRead = !hasAuthoritativeInMemoryDeletedTokens && deletedSnapURL != nil

        projectSummaries.removeAll { $0.projectId == projectId }
        bumpArchiveMutationGeneration()
        // NOTE: Do NOT bump `assetReferenceMutationGeneration` here (nor on read-only switchToProject below),
        // because deleting a project & switching to the next surviving project adds zero new asset references.
        let expectedAssetRefGeneration = assetReferenceMutationGeneration

        resolvedDeckPageCountByProject.removeValue(forKey: projectId)
        resolvedDeckPageIdentityByProject.removeValue(forKey: projectId)
        #if canImport(UIKit)
        FolioMemoryCoverCache.shared.invalidate(projectId: projectId)
        #endif
        FolioDiskCoverCache.shared.invalidate(projectId: projectId)
        if activeGalleryQuickShareRequest?.projectId == projectId {
            cancelGalleryQuickShare()
        }
        if projectIdBeforeDemo == projectId {
            projectIdBeforeDemo = nil
        }
        RecommendationLocalPreferenceStore.shared.removeProjectMapping(projectId: projectId)

        var survivingIndexSnapURLs: [URL] = []
        var hasUnresolvableSurvivingProject = false
        for summary in projectSummaries {
            if let snapURL = snapshotFileURL(forProjectId: summary.projectId) {
                survivingIndexSnapURLs.append(snapURL)
            } else {
                hasUnresolvableSurvivingProject = true
            }
        }

        let liveMemoryProtected = collectLiveInMemoryProtectedAssetTokens(excludingProjectId: projectId)
        var excludedFromDiskScan = deletingProjectIdsInFlight
        excludedFromDiskScan.insert(projectId)

        // Fast empty-library path ONLY when 0 indexed projects remain, 0 other project directories exist on disk,
        // 0 in-memory/importing frames are alive, and we already have the deleted project's authoritative tokens.
        let diskSurvivingCheck: [URL]? = projectSummaries.isEmpty
            ? Self.enumerateSurvivingDiskSnapshotURLs(in: foliosDirectoryURL, excludingProjectIds: excludedFromDiskScan)
            : nil
        let abortedByUnreachableArchiveDir = projectSummaries.isEmpty && (diskSurvivingCheck == nil)
        let isVerifiedCompletelyEmpty = projectSummaries.isEmpty
            && !hasUnresolvableSurvivingProject
            && !abortedByUnreachableArchiveDir
            && !needsDiskDeletedRead
            && liveMemoryProtected.isEmpty
            && diskSurvivingCheck?.isEmpty == true

        if hasUnresolvableSurvivingProject || abortedByUnreachableArchiveDir {
            if let dir = deletedDirURL {
                try? FileManager.default.removeItem(at: dir)
            }
        } else if isVerifiedCompletelyEmpty {
            if let dir = deletedDirURL {
                try? FileManager.default.removeItem(at: dir)
            }
            let allOrphans = candidateTokensToClean
                .union(pendingOrphanCandidateTokens)
                .filter { !$0.hasPrefix("asset://\(LocalAssetStore.builtInTripId)/") }
            pendingOrphanCandidateTokens.removeAll()
            if !allOrphans.isEmpty {
                assetStore.removeRegisteredAssets(for: Array(allOrphans), commitRegistry: true)
            }
        } else {
            // If we already captured authoritative deleted tokens from memory, remove the deleted directory now
            // so a rapid follow-up delete won't see a stale folder; otherwise read deleted snapshot first off main thread.
            if !needsDiskDeletedRead, let dir = deletedDirURL {
                try? FileManager.default.removeItem(at: dir)
            } else {
                deletingProjectIdsInFlight.insert(projectId)
            }
            pendingOrphanCandidateTokens.formUnion(candidateTokensToClean)

            let capturedCandidates = candidateTokensToClean
            let capturedDeletedSnapURL = deletedSnapURL
            let capturedDeletedDirURL = deletedDirURL
            let capturedNeedsDeletedRead = needsDiskDeletedRead
            let capturedFoliosDir = foliosDirectoryURL
            let capturedIndexSurvivingURLs = survivingIndexSnapURLs
            let capturedExcludedIds = excludedFromDiskScan
            let beforeScanHook = onBeforeLegacyOrphanDiskScanForTesting

            Self.legacyOrphanCleanupQueue.async { [weak self] in
                beforeScanHook?()
                var candidates = capturedCandidates
                var abortedByReadFailure = false
                if capturedNeedsDeletedRead, let snapURL = capturedDeletedSnapURL {
                    if let decodedDeleted = Self.decodeLegacyAssetTokens(from: snapURL) {
                        candidates.formUnion(decodedDeleted)
                    } else if FileManager.default.fileExists(atPath: snapURL.path) {
                        abortedByReadFailure = true
                    }
                    if let dir = capturedDeletedDirURL {
                        try? FileManager.default.removeItem(at: dir)
                    }
                }
                guard !abortedByReadFailure, !candidates.isEmpty else {
                    Task { @MainActor [weak self] in
                        self?.deletingProjectIdsInFlight.remove(projectId)
                    }
                    return
                }

                // Real on-disk source-of-truth scan: union disk `Folios/*` snapshot files + indexed surviving snapshot URLs.
                // NEVER trust secondary index `summary.assetTokens`!
                guard let diskSurvivingURLs = Self.enumerateSurvivingDiskSnapshotURLs(
                    in: capturedFoliosDir,
                    excludingProjectIds: capturedExcludedIds
                ) else {
                    // Fail-safe: unable to enumerate Folios directory -> abort orphan deletion.
                    Task { @MainActor [weak self] in
                        self?.deletingProjectIdsInFlight.remove(projectId)
                    }
                    return
                }

                var uniqueSurvivingURLsByPath: [String: URL] = [:]
                for url in capturedIndexSurvivingURLs + diskSurvivingURLs {
                    let key = url.standardizedFileURL.resolvingSymlinksInPath().path
                    uniqueSurvivingURLsByPath[key] = url
                }

                var survivingFromDisk: Set<String> = []
                for url in uniqueSurvivingURLsByPath.values {
                    // Fail-safe: if ANY surviving project archive fails to read or decode, abort immediately!
                    guard let decodedTokens = Self.decodeLegacyAssetTokens(from: url) else {
                        Task { @MainActor [weak self] in
                            self?.deletingProjectIdsInFlight.remove(projectId)
                        }
                        return
                    }
                    survivingFromDisk.formUnion(decodedTokens)
                }

                let candidateOrphans = candidates.filter {
                    !survivingFromDisk.contains($0) && !$0.hasPrefix("asset://\(LocalAssetStore.builtInTripId)/")
                }
                guard !candidateOrphans.isEmpty else {
                    Task { @MainActor [weak self] in
                        self?.deletingProjectIdsInFlight.remove(projectId)
                    }
                    return
                }

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.deletingProjectIdsInFlight.remove(projectId)
                    // Fence ONLY on asset-reference-adding mutations (persist/import), NOT read-only project switches.
                    guard self.assetReferenceMutationGeneration == expectedAssetRefGeneration else {
                        return
                    }
                    // Union with current live in-memory open project & active streaming import tokens right before deletion.
                    let liveProtected = self.collectLiveInMemoryProtectedAssetTokens(excludingProjectId: projectId)
                    let finalOrphans = candidateOrphans.filter {
                        !liveProtected.contains($0) && !$0.hasPrefix("asset://\(LocalAssetStore.builtInTripId)/")
                    }
                    self.pendingOrphanCandidateTokens.subtract(candidateOrphans)
                    guard !finalOrphans.isEmpty else { return }
                    self.assetStore.removeRegisteredAssets(for: Array(finalOrphans), commitRegistry: true)
                }
            }
        }
        let nextActiveId: String? = (snapshot.tripId == projectId) ? projectSummaries.first?.projectId : (isViewingEmptyLanding || isReadOnlyDemoSession ? projectSummaries.first?.projectId : snapshot.tripId)
        let index = ProjectsIndex(version: 1, activeProjectId: nextActiveId, projects: projectSummaries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(index) {
            try? Self.writeAtomically(data, to: projectsIndexURL)
        }

        let fm = FileManager.default
        if projectSummaries.isEmpty {
            FolioDiskCoverCache.shared.clearAll()
            // All user projects deleted: remove legacy compatibility snapshot & backup so cold relaunch
            // stays cleanly at 0 projects and can NEVER resurrect a deleted project.
            if fm.fileExists(atPath: storageURL.path) {
                try? fm.removeItem(at: storageURL)
            }
            let backupURL = baseDirectory.appendingPathComponent("folio-snapshot.backup.json")
            if fm.fileExists(atPath: backupURL.path) {
                try? fm.removeItem(at: backupURL)
            }
            undoStack.removeAll()
            gradeUndoStack.removeAll()
            invalidateRemoteSession()
            invalidateTransientExportState()
            isViewingEmptyLanding = true
            isViewingGalleryWall = true
            isReadOnlyDemoSession = false
            snapshot = FolioSnapshot(
                tripId: "empty_landing",
                title: fzL("store.default.empty_title"),
                themePreference: snapshot.themePreference,
                serverBaseURL: snapshot.serverBaseURL
            )
            mutationGeneration += 1
            refreshAuditReport()
            statusBanner = nil
            return true
        }

        // If the deleted project was mirrored in legacy `storageURL`, clear or refresh it immediately.
        if fm.fileExists(atPath: storageURL.path),
           case .loaded(let legacySnap) = Self.loadFromDiskDetailed(url: storageURL),
           legacySnap.tripId == projectId
        {
            try? fm.removeItem(at: storageURL)
        }

        if snapshot.tripId == projectId {
            invalidateTransientExportState()
            if let nextId = nextActiveId {
                _ = switchToProject(projectId: nextId)
                if stayOnGalleryWall {
                    isViewingGalleryWall = true
                }
                if !isViewingEmptyLanding, !isReadOnlyDemoSession,
                   let data = try? encoder.encode(snapshot)
                {
                    try? Self.writeAtomically(data, to: storageURL)
                }
            } else {
                isViewingEmptyLanding = true
                isViewingGalleryWall = true
                isReadOnlyDemoSession = false
                snapshot = FolioSnapshot(
                    tripId: "empty_landing",
                    title: fzL("store.default.empty_title"),
                    themePreference: snapshot.themePreference,
                    serverBaseURL: snapshot.serverBaseURL
                )
                mutationGeneration += 1
                refreshAuditReport()
            }
        }
        return true
    }

    /// Leaves the read-only demo showcase back to the EXACT project (or landing screen) the user came from.
    public func exitReadOnlyDemo() {
        guard isReadOnlyDemoSession else { return }
        invalidateTransientExportState()
        let priorId = projectIdBeforeDemo
        let wasEmpty = wasEmptyLandingBeforeDemo
        projectIdBeforeDemo = nil
        wasEmptyLandingBeforeDemo = false

        if !wasEmpty, let priorId, projectSummaries.contains(where: { $0.projectId == priorId }) {
            if switchToProject(projectId: priorId) {
                return
            }
        }
        if wasEmpty || projectSummaries.isEmpty {
            isViewingEmptyLanding = true
            isViewingGalleryWall = true
            isReadOnlyDemoSession = false
            snapshot = FolioSnapshot(tripId: "empty_landing", title: fzL("store.default.empty_title"), themePreference: snapshot.themePreference)
            refreshAuditReport()
        } else if let latest = projectSummaries.first {
            _ = switchToProject(projectId: latest.projectId)
        }
    }

    public func resetToBuiltInDemo() {
        openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
    }

    /// Cycles to the next distinct visual aesthetic feel ("换个感觉 ↻") while strictly preserving `publishMode`.
    @discardableResult
    public func cycleAdaptiveArchetype() -> CollectionStyleDNA {
        let currentDNA = snapshot.computedStyleDNA()
        let nextArchetype = currentDNA.nextShuffledArchetype()
        return setAdaptiveArchetype(nextArchetype)
    }

    /// Sets the visual aesthetic feel ("换个感觉") ONLY — strictly decoupled from `publishMode`.
    /// Top segmented control owns publishing format (Moments / 3:4 / Long-Form); this method NEVER changes it.
    @discardableResult
    public func setAdaptiveArchetype(_ archetype: AdaptivePresentationArchetype) -> CollectionStyleDNA {
        if snapshot.curatedArtboardDeck != nil {
            pushUndoSnapshot(kind: .relayout, label: fzL("undo.deck_layout"))
            snapshot.curatedArtboardDeck = nil
        }
        snapshot.preferredAdaptiveArchetype = archetype
        let nextDNA = snapshot.computedStyleDNA()
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
        return nextDNA
    }

    // MARK: - Scene Style Memory (Local Only + One-Tap Clear)

    public func recordPreferredStyle(_ preset: DarkroomPreset, for frames: [SemanticFrame]) {
        guard !isReadOnlyDemoSession else { return }
        guard let dominantScene = Self.dominantSceneCategory(in: frames) else { return }
        savedSceneStylePreferences[dominantScene.rawValue] = preset.rawValue
        persistStylePreferences()
    }

    public func recommendedPresetForCurrentRoll() -> DarkroomPreset? {
        guard !isReadOnlyDemoSession else { return nil }
        guard let dominantScene = Self.dominantSceneCategory(in: snapshot.eligibleFrames),
              let raw = savedSceneStylePreferences[dominantScene.rawValue],
              let preset = DarkroomPreset(rawValue: raw),
              preset != .original
        else {
            return nil
        }
        return preset
    }

    public func clearSavedStylePreferences() {
        savedSceneStylePreferences.removeAll()
        try? FileManager.default.removeItem(at: stylePreferencesURL)
        statusBanner = fzL("store.banner.styles_cleared")
    }

    static func dominantSceneCategory(in frames: [SemanticFrame]) -> SceneCategory? {
        guard !frames.isEmpty else { return nil }
        var counts: [SceneCategory: Int] = [:]
        for frame in frames {
            counts[frame.sceneCategory, default: 0] += 1
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    func persistStylePreferences() {
        if let data = try? JSONEncoder().encode(savedSceneStylePreferences) {
            try? Self.writeAtomically(data, to: stylePreferencesURL)
        }
    }

    static func loadStylePreferences(from url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    // MARK: - Local Favorite Film & Concentration (Single Built-In Slot + Atomic Apply + Undo)

    /// Single source of truth gating where "记住这卷 / 套用常用 / 清除" is allowed.
    /// Strictly limited to native single-page poster & offline multi-page deck drafts;
    /// excludes read-only demos, curated AI documents/decks, Moments Grid, and Long-Form Zine.
    public var supportsFavoriteFilmActions: Bool {
        guard !isReadOnlyDemoSession,
              !snapshot.isBuiltInDemo,
              !isViewingEmptyLanding,
              !snapshot.eligibleFrames.isEmpty
        else {
            return false
        }
        switch snapshot.publishMode {
        case .artboardPoster:
            return snapshot.curatedArtboardDocument == nil
        case .xiaohongshuCarousel:
            return snapshot.curatedArtboardDeck == nil
        case .momentsGrid, .longFormZine:
            return false
        }
    }

    /// Resolves the actual effective built-in film LUT and concentration percentage (0...100%)
    /// matching the native artboard, offline deck, and Moments 3x3 grid renderer.
    public func resolvedEffectiveFilmSetting(pendingIntensityPercent: Int? = nil) -> (filmLUT: ArtboardFilmLUT, intensityPercent: Int) {
        snapshot.resolvedEffectiveFilmSetting(pendingIntensityPercent: pendingIntensityPercent)
    }

    @discardableResult
    public func loadFavoriteFilmSetting() -> SavedFavoriteFilmSetting? {
        let loaded = ProjectArchiveStore.loadFavoriteFilmSetting(from: baseDirectory)
        savedFavoriteFilmSetting = loaded
        return loaded
    }

    public func saveFavoriteFilmSetting(_ setting: SavedFavoriteFilmSetting) {
        let normalized = SavedFavoriteFilmSetting(
            filmLUT: setting.filmLUT,
            intensityPercent: setting.intensityPercent,
            savedAt: setting.savedAt
        )
        if let existing = savedFavoriteFilmSetting,
           (existing.filmLUT != normalized.filmLUT || existing.intensityPercent != normalized.intensityPercent)
        {
            previousFavoriteFilmSettingForUndo = existing
        } else {
            previousFavoriteFilmSettingForUndo = nil
        }
        savedFavoriteFilmSetting = normalized
        ProjectArchiveStore.saveFavoriteFilmSetting(normalized, to: baseDirectory)
    }

    public func clearFavoriteFilmSetting() {
        guard let existing = savedFavoriteFilmSetting else {
            ProjectArchiveStore.clearFavoriteFilmSetting(in: baseDirectory)
            return
        }
        previousFavoriteFilmSettingForUndo = existing
        savedFavoriteFilmSetting = nil
        ProjectArchiveStore.clearFavoriteFilmSetting(in: baseDirectory)
        statusBanner = fzL("dial.fav_film.cleared")
    }

    /// Reverts the most recent favorite-film overwrite or clear without touching the project's edit undo stack.
    @discardableResult
    public func undoFavoriteFilmOverwrite() -> Bool {
        guard let previous = previousFavoriteFilmSettingForUndo else { return false }
        previousFavoriteFilmSettingForUndo = nil
        savedFavoriteFilmSetting = previous
        ProjectArchiveStore.saveFavoriteFilmSetting(previous, to: baseDirectory)
        statusBanner = fzL("store.banner.fav_restored", previous.shortSummary)
        return true
    }

    /// Captures the active draft's effective built-in film LUT & concentration (0...100%) as the local favorite.
    /// When `pendingIntensityPercent` is supplied (e.g. during VernierRuler 110ms debounce), flushes it into the draft first.
    @discardableResult
    public func saveCurrentFilmAsFavorite(pendingIntensityPercent: Int? = nil) -> SavedFavoriteFilmSetting? {
        guard supportsFavoriteFilmActions else { return nil }
        if let pending = pendingIntensityPercent {
            let clamped = max(0, min(100, pending))
            setFilmIntensityScale(Double(clamped) / 100.0)
        }
        let resolved = resolvedEffectiveFilmSetting(pendingIntensityPercent: nil)
        let next = SavedFavoriteFilmSetting(
            filmLUT: resolved.filmLUT,
            intensityPercent: resolved.intensityPercent,
            savedAt: Date()
        )
        let hadDifferentExisting = savedFavoriteFilmSetting.map {
            $0.filmLUT != next.filmLUT || $0.intensityPercent != next.intensityPercent
        } ?? false
        saveFavoriteFilmSetting(next)
        statusBanner = hadDifferentExisting
            ? fzL("store.banner.fav_updated", next.shortSummary)
            : fzL("store.banner.fav_saved", next.shortSummary)
        return next
    }

    /// Atomically applies the saved local favorite film LUT & concentration to the active native poster / offline deck.
    /// Single write, single undo entry, single render refresh, and immediate invalidation of stale export/save guards.
    /// Strictly preserves layout, style pack, titles, framing/focus, selected roster, cover/closing locks, single-photo manual grades & monochrome intent.
    @discardableResult
    public func applySavedFavoriteFilm() -> Bool {
        guard supportsFavoriteFilmActions,
              let favorite = savedFavoriteFilmSetting
        else {
            return false
        }
        let targetLUT = favorite.filmLUT.canonicalFlagshipStock
        let targetScale = favorite.intensityScale
        var draft = snapshot.resolvedArtboardDraft()
        if draft.filmLUTOverride == targetLUT,
           let currentScale = draft.filmIntensityScale,
           abs(currentScale - targetScale) < 0.005
        {
            return false
        }
        pushUndoSnapshot(kind: .groupGrade, label: fzL("undo.fav_film"))
        draft.filmLUTOverride = targetLUT
        draft.filmIntensityScale = targetScale
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        clearSavedExportRecord()
        persistToDisk()
        statusBanner = fzL("dial.fav_film.applied", favorite.shortSummary)
        return true
    }

}
