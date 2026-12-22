import Foundation

// MARK: - Appearance & Fallback Error Models

public enum FolioThemePreference: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark

    public var label: String {
        switch self {
        case .dark: return "深色"
        case .light: return "浅色"
        case .system: return "跟随系统"
        }
    }
}

public enum UndoActionKind: String, Sendable, Equatable {
    case relayout
    case lock
    case cull
    case restore
    case swap
    case reorder
    case groupGrade
    case singleGrade
    case importBatch
    case reset

    public var undoTitle: String {
        switch self {
        case .relayout: return "撤销重排"
        case .lock: return "撤销固定"
        case .cull: return "撤销收起"
        case .restore: return "撤销找回"
        case .swap: return "撤销换图"
        case .reorder: return "撤销换位"
        case .groupGrade: return "撤销整组效果"
        case .singleGrade: return "撤销调色"
        case .importBatch: return "撤销导入"
        case .reset: return "撤销恢复示例"
        }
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
    public var publishMode: PublishMode
    public var updatedAt: Date
    public var isBuiltInDemo: Bool

    public init(
        projectId: String,
        title: String,
        coverAssetToken: String?,
        totalPhotoCount: Int,
        selectedPhotoCount: Int,
        publishMode: PublishMode,
        updatedAt: Date = Date(),
        isBuiltInDemo: Bool = false
    ) {
        self.projectId = projectId
        self.title = title
        self.coverAssetToken = coverAssetToken
        self.totalPhotoCount = totalPhotoCount
        self.selectedPhotoCount = selectedPhotoCount
        self.publishMode = publishMode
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

/// Tracks the last genuinely confirmed Photos library save keyed by `(projectId, projectRevision, publishMode)`.
/// Prevents accidental duplicate writes when tapping a "saved" button again.
public struct SavedExportRecord: Sendable, Equatable {
    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    public let fileURLs: [URL]
    public let savedCount: Int
    public let savedAt: Date

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        fileURLs: [URL],
        savedCount: Int,
        savedAt: Date = Date()
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.fileURLs = fileURLs
        self.savedCount = savedCount
        self.savedAt = savedAt
    }
}

public enum OutboundTransmissionState: Sendable, Equatable {
    case localPreflight
    case blocked(reasons: [String])
    case sending(host: String)
    case unconfirmedTimeout(host: String, reason: String)
    case serverConfirmed(host: String, sentBytes: Int, frameCount: Int, at: Date)

    public var statusTitle: String {
        switch self {
        case .localPreflight: return "本机运行 · 尚未联网"
        case .blocked: return "已拦下发送"
        case .sending: return "正在发送文字信息…"
        case .unconfirmedTimeout: return "未收到响应"
        case .serverConfirmed: return "服务已响应"
        }
    }
}

public struct ChaosSelfTestItemResult: Sendable, Equatable, Identifiable {
    public var id: String { testCase.rawValue }
    public let testCase: BuiltInFixtures.ChaosCase
    public let passed: Bool
    public let primaryErrorCode: String?
    public let snapshotPreserved: Bool
    public let detail: String

    public init(
        testCase: BuiltInFixtures.ChaosCase,
        passed: Bool,
        primaryErrorCode: String?,
        snapshotPreserved: Bool,
        detail: String
    ) {
        self.testCase = testCase
        self.passed = passed
        self.primaryErrorCode = primaryErrorCode
        self.snapshotPreserved = snapshotPreserved
        self.detail = detail
    }
}

public struct FallbackErrorAlert: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let code: String
    public let title: String
    public let detail: String
    public let rolledBack: Bool
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        code: String,
        title: String,
        detail: String,
        rolledBack: Bool = true,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.detail = detail
        self.rolledBack = rolledBack
        self.timestamp = timestamp
    }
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
    /// Local-only metadata (true EXIF timestamps, utility flags, face quality, plain reasons).
    /// Never serialized into OutboundPrivacyPayload.
    public var frameLocalMetadata: [String: FrameLocalMetadata]
    /// Monotonically increasing revision guarding against stale background tasks & expired remote patches.
    public var projectRevision: UInt64
    /// Independently persisted Moments grid member set & slot order (up to 9 frames).
    public var activeMomentsOrder: [String]
    /// Independently persisted 3:4 Carousel member set & slide ordering.
    public var activeCarouselOrder: [String]
    /// Last user edit timestamp for multi-project sorting.
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case tripId, threadId, surfaceId, rootComponentId, title, narrativeAnchor, narrativeStyle, publishMode
        case whitespaceScale, frames, palette, components, dataModel, lockedAssets, gradeStrategy
        case lastAssistantSummary, lastReasoning, userConfirmedAudit, themePreference
        case serverBaseURL, activeRunId, monochromeAssets
        case userLockedCoverToken, frameLocalMetadata
        case projectRevision, activeMomentsOrder, activeCarouselOrder, updatedAt
    }

    public init(
        tripId: String = BuiltInFixtures.tripId,
        threadId: String = BuiltInFixtures.threadId,
        surfaceId: String = BuiltInFixtures.surfaceId,
        rootComponentId: String = "folio_root",
        title: String = "午后杉木与斜阳",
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
        serverBaseURL: String = "http://127.0.0.1:8787",
        activeRunId: String? = nil,
        monochromeAssets: Set<String> = [],
        userLockedCoverToken: String? = nil,
        frameLocalMetadata: [String: FrameLocalMetadata] = [:],
        projectRevision: UInt64 = 1,
        activeMomentsOrder: [String] = [],
        activeCarouselOrder: [String] = [],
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
        self.frameLocalMetadata = frameLocalMetadata
        self.projectRevision = projectRevision
        self.activeMomentsOrder = activeMomentsOrder
        self.activeCarouselOrder = activeCarouselOrder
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
        frameLocalMetadata = try c.decodeIfPresent([String: FrameLocalMetadata].self, forKey: .frameLocalMetadata) ?? [:]
        projectRevision = try c.decodeIfPresent(UInt64.self, forKey: .projectRevision) ?? 1
        activeMomentsOrder = try c.decodeIfPresent([String].self, forKey: .activeMomentsOrder) ?? []
        activeCarouselOrder = try c.decodeIfPresent([String].self, forKey: .activeCarouselOrder) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    public var isBuiltInDemo: Bool {
        tripId == BuiltInFixtures.tripId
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
    /// Uses independently persisted `activeCarouselOrder` when customized, otherwise stays aligned with the
    /// active Moments member selection so switching modes never drifts members.
    public func plannedCarouselSlides() -> [EditorialCarouselSlide] {
        let resolvedOrder: [String]? = {
            if !activeCarouselOrder.isEmpty { return activeCarouselOrder }
            if !activeMomentsOrder.isEmpty { return activeMomentsOrder }
            return nil
        }()
        return EditorialCarouselPlanner.planSlides(
            frames: frames,
            coverAssetToken: coverAssetToken,
            title: title,
            narrativeAnchor: narrativeAnchor,
            paletteHexes: palette,
            userLockedCoverToken: userLockedCoverToken,
            localMetadata: frameLocalMetadata,
            isBuiltInDemo: isBuiltInDemo,
            pinnedOrder: resolvedOrder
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
        if let matched = (frame.manualGrade ?? .neutral).matchedPreset(isMonochrome: mono) {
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
}

public struct BatchValidationResult: Sendable, Equatable {
    public let committed: Bool
    public let errors: [String]
    public let appliedEventCount: Int
}

/// Local-First A2UI Surface Store with Atomic Patch-in-Place Transactions,
/// Locked Cover Protection, Single-Step Undo, and Disk Persistence.
@MainActor
public final class SurfaceStore: ObservableObject {
    public static let maxBatchImportCount = 100

    @Published public private(set) var snapshot: FolioSnapshot
    @Published public private(set) var fallbackAlert: FallbackErrorAlert?
    @Published public private(set) var lastAuditReport: PrivacyAuditReport
    @Published public private(set) var isBusy: Bool = false
    @Published public private(set) var busyMessage: String?
    @Published public private(set) var statusBanner: String?
    @Published public private(set) var serverConnected: Bool = false
    @Published public private(set) var outboundState: OutboundTransmissionState = .localPreflight
    @Published public private(set) var verifiedRemoteRunId: String?
    @Published public private(set) var verifiedRemoteHost: String?
    @Published public private(set) var mutationGeneration: Int = 0

    // Wave 2: Multi-project, Safe Draft, Read-Only Demo, Style Memory, Anti-Duplicate Save
    @Published public private(set) var projectSummaries: [FolioProjectSummary] = []
    @Published public private(set) var isViewingEmptyLanding: Bool = false
    @Published public private(set) var isReadOnlyDemoSession: Bool = false
    @Published public private(set) var corruptedArchiveError: String?
    @Published public private(set) var corruptedArchiveURL: URL?
    @Published public private(set) var lastSavedExport: SavedExportRecord?
    @Published public private(set) var savedSceneStylePreferences: [String: String] = [:] // SceneCategory.rawValue -> DarkroomPreset.rawValue
    @Published public private(set) var activeConsentGrant: ConsentGrant?
    @Published public private(set) var includeAmbientKeywordsInRemote: Bool = false

    private struct UndoEntry {
        let snapshot: FolioSnapshot
        let kind: UndoActionKind
        let label: String
    }

    private struct GradeSyncRecord {
        let undoSnapshot: GradeUndoSnapshot
        let previousMonochrome: [String: Bool]
        let tripId: String
    }

    private var undoStack: [UndoEntry] = []
    private var gradeUndoStack: [GradeSyncRecord] = []
    private var importEpoch: UInt64 = 0
    private var activeImportTask: Task<Void, Never>?
    private let baseDirectory: URL
    private let storageURL: URL
    private let projectsIndexURL: URL
    private let foliosDirectoryURL: URL
    private let stylePreferencesURL: URL
    private let assetStore: LocalAssetStore
    private let analyzer: OnDevicePhotoAnalyzer

    /// Unified single undo stack exposed to the consumer UI (replaces conflicting layout vs grade undo stacks).
    public var canUndo: Bool { !undoStack.isEmpty }
    public var lastUndoActionLabel: String? { undoStack.last?.label }

    public var canUndoLayout: Bool {
        guard let last = undoStack.last else { return false }
        return last.kind != .groupGrade && last.kind != .singleGrade
    }
    public var lastUndoKind: UndoActionKind? { undoStack.last?.kind }
    public var lastUndoLabel: String? { undoStack.last?.label }
    public var canUndoGrade: Bool {
        if let last = gradeUndoStack.last, last.tripId == snapshot.tripId {
            return true
        }
        return undoStack.last?.kind == .groupGrade
    }
    public var lastGradeSyncTargetCount: Int {
        gradeUndoStack.last?.undoSnapshot.affectedTokens.count ?? 0
    }
    public var currentProjectRevision: UInt64 { snapshot.projectRevision }

    /// Convenience factory for the iOS App root: opens empty landing (zero demo confusion) when no user projects exist.
    public static func forAppLaunch(assetStore: LocalAssetStore = .shared) -> SurfaceStore {
        SurfaceStore(
            storageURL: nil,
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
    }

    public init(
        storageURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        autoLoadBuiltInIfEmpty: Bool = true,
        startWithEmptyLandingWhenNoUserProject: Bool = false
    ) {
        self.assetStore = assetStore
        self.analyzer = OnDevicePhotoAnalyzer(assetStore: assetStore)

        let resolvedLegacyURL: URL
        if let customURL = storageURL {
            resolvedLegacyURL = customURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            resolvedLegacyURL = appSupport
                .appendingPathComponent("FolioZero", isDirectory: true)
                .appendingPathComponent("folio-snapshot.json")
        }
        self.storageURL = resolvedLegacyURL
        self.baseDirectory = resolvedLegacyURL.deletingLastPathComponent()
        self.projectsIndexURL = self.baseDirectory.appendingPathComponent("projects-index.json")
        self.foliosDirectoryURL = self.baseDirectory.appendingPathComponent("Folios", isDirectory: true)
        self.stylePreferencesURL = self.baseDirectory.appendingPathComponent("style-preferences.json")

        self.snapshot = FolioSnapshot()
        self.lastAuditReport = Self.buildAuditReport(for: FolioSnapshot())
        self.savedSceneStylePreferences = Self.loadStylePreferences(from: self.stylePreferencesURL)

        bootstrapFromDisk(
            autoLoadBuiltInIfEmpty: autoLoadBuiltInIfEmpty,
            startWithEmptyLandingWhenNoUserProject: startWithEmptyLandingWhenNoUserProject
        )
    }

    // MARK: - Safe Disk Bootstrap & Legacy Migration (Never Overwrites Empty Draft or Corrupted File!)

    private func bootstrapFromDisk(
        autoLoadBuiltInIfEmpty: Bool,
        startWithEmptyLandingWhenNoUserProject: Bool
    ) {
        let fm = FileManager.default

        // 1. Check multi-project index first
        if fm.fileExists(atPath: projectsIndexURL.path) {
            do {
                let indexData = try Data(contentsOf: projectsIndexURL)
                let index = try JSONDecoder().decode(ProjectsIndex.self, from: indexData)
                projectSummaries = index.projects.filter { !$0.isBuiltInDemo }.sorted { $0.updatedAt > $1.updatedAt }

                if let activeId = index.activeProjectId,
                   let activeSnapURL = snapshotFileURL(forProjectId: activeId),
                   fm.fileExists(atPath: activeSnapURL.path)
                {
                    switch Self.loadFromDiskDetailed(url: activeSnapURL) {
                    case .loaded(let loaded):
                        snapshot = loaded
                        isViewingEmptyLanding = false
                        isReadOnlyDemoSession = loaded.isBuiltInDemo && startWithEmptyLandingWhenNoUserProject
                        lastAuditReport = Self.buildAuditReport(for: loaded)
                        return
                    case .corrupted(let fileURL, let detail):
                        // CRITICAL: Preserve corrupt file untouched on disk; never overwrite with demo!
                        corruptedArchiveURL = fileURL
                        corruptedArchiveError = "上次的作品存档读取失败（\(detail)），原文件已原样保留，可点重试或新建一组照片。"
                        snapshot = FolioSnapshot(tripId: activeId, title: "未恢复的草稿")
                        isViewingEmptyLanding = false
                        isReadOnlyDemoSession = false
                        lastAuditReport = Self.buildAuditReport(for: snapshot)
                        return
                    case .notFound:
                        break
                    }
                }
            } catch {
                corruptedArchiveURL = projectsIndexURL
                corruptedArchiveError = "作品列表文件暂时无法读取，原文件已保留，未覆盖任何数据。"
                snapshot = FolioSnapshot(tripId: "corrupted_index", title: "未恢复的作品")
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
                    isReadOnlyDemoSession = false
                    snapshot = FolioSnapshot(
                        tripId: "empty_landing",
                        title: "选照片开始",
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
                isReadOnlyDemoSession = false
                lastAuditReport = Self.buildAuditReport(for: snapshot)
                if !snapshot.isBuiltInDemo {
                    syncSnapshotIntoMultiProjectIndex()
                }
                return

            case .corrupted(let fileURL, let detail):
                // CRITICAL: NEVER overwrite a corrupted user file or substitute Kyoto demo!
                corruptedArchiveURL = fileURL
                corruptedArchiveError = "作品存档已损坏（\(detail)），原文件已原样保留，未用示例覆盖。"
                snapshot = FolioSnapshot(tripId: "corrupted_draft", title: "无法读取的作品")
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
            isReadOnlyDemoSession = false
            snapshot = FolioSnapshot(tripId: "empty_landing", title: "选照片开始")
            lastAuditReport = Self.buildAuditReport(for: snapshot)
            return
        }

        if autoLoadBuiltInIfEmpty {
            loadSeededBuiltInDemo(readOnly: false, persistToLegacyPath: true)
        } else {
            snapshot = FolioSnapshot(tripId: "empty_draft", title: "这组照片")
            lastAuditReport = Self.buildAuditReport(for: snapshot)
        }
    }

    private func loadSeededBuiltInDemo(readOnly: Bool, persistToLegacyPath: Bool) {
        let seedFrames = BuiltInFixtures.kyotoFrames()
        var fresh = FolioSnapshot(
            narrativeAnchor: "京都雨后半日建筑散步",
            publishMode: snapshot.publishMode,
            themePreference: snapshot.themePreference,
            serverBaseURL: snapshot.serverBaseURL,
            frameLocalMetadata: BuiltInFixtures.kyotoLocalMetadata()
        )
        fresh.frames = seedFrames
        snapshot = fresh
        isViewingEmptyLanding = false
        isReadOnlyDemoSession = readOnly
        _ = applyEventBatchAtomically(BuiltInFixtures.initialKyotoEvents(), recordUndo: false, persistAfter: false)
        snapshot.frames = seedFrames
        snapshot.frameLocalMetadata = BuiltInFixtures.kyotoLocalMetadata()
        recomputeGradeStrategy()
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
            statusBanner = "已恢复作品草稿"
            return true
        case .corrupted(_, let detail):
            corruptedArchiveError = "重试仍无法读取（\(detail)），原文件继续保留。"
            return false
        case .notFound:
            corruptedArchiveError = "原存档文件已不存在"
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

    private static func writeAtomically(_ data: Data, to destination: URL) throws {
        let dir = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent("\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        try data.write(to: tmp, options: [.atomic])
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: destination)
        }
    }

    public func persistToDisk() {
        // Read-only demo session, empty landing, or corrupted recovery state MUST NEVER overwrite user data on disk!
        guard !isReadOnlyDemoSession, !isViewingEmptyLanding, corruptedArchiveError == nil else {
            return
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
    }

    private func syncSnapshotIntoMultiProjectIndex() {
        guard !snapshot.isBuiltInDemo else { return }
        let summary = FolioProjectSummary(
            projectId: snapshot.tripId,
            title: displayTitleForProjectSummary(snapshot),
            coverAssetToken: snapshot.coverAssetToken ?? snapshot.frames.first?.assetToken,
            totalPhotoCount: snapshot.frames.count,
            selectedPhotoCount: snapshot.eligibleFrames.count,
            publishMode: snapshot.publishMode,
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

    private func displayTitleForProjectSummary(_ snap: FolioSnapshot) -> String {
        if let anchor = snap.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
            return anchor
        }
        if let firstDate = snap.frames.compactMap({ snap.frameLocalMetadata[$0.assetToken]?.capturedDate }).min() {
            let cal = Calendar.current
            let m = cal.component(.month, from: firstDate)
            let d = cal.component(.day, from: firstDate)
            return "\(m)月\(d)日 · \(snap.eligibleFrames.count) 张"
        }
        let trimmed = snap.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != "午后杉木与斜阳" {
            return trimmed
        }
        return "这组照片 · \(snap.eligibleFrames.count) 张"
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

    /// Opens the built-in Kyoto sample as an isolated READ-ONLY showcase (never overwrites user projects).
    public func openReadOnlyDemoShowcase() {
        importEpoch &+= 1
        activeImportTask?.cancel()
        undoStack.removeAll()
        gradeUndoStack.removeAll()
        invalidateRemoteSession()
        corruptedArchiveError = nil
        corruptedArchiveURL = nil
        loadSeededBuiltInDemo(readOnly: true, persistToLegacyPath: false)
        statusBanner = nil
    }

    /// Switches to a persisted user project by ID, incrementing projectRevision to invalidate stale tasks.
    @discardableResult
    public func switchToProject(projectId: String) -> Bool {
        if projectId == BuiltInFixtures.tripId {
            openReadOnlyDemoShowcase()
            return true
        }
        guard let url = snapshotFileURL(forProjectId: projectId) else { return false }
        switch Self.loadFromDiskDetailed(url: url) {
        case .loaded(var loaded):
            importEpoch &+= 1
            activeImportTask?.cancel()
            undoStack.removeAll()
            gradeUndoStack.removeAll()
            invalidateRemoteSession()
            corruptedArchiveError = nil
            corruptedArchiveURL = nil
            loaded.projectRevision = max(1, loaded.projectRevision)
            snapshot = loaded
            isViewingEmptyLanding = false
            isReadOnlyDemoSession = false
            mutationGeneration += 1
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
            corruptedArchiveError = "该作品存档无法读取（\(detail)），原文件已保留。"
            return false
        case .notFound:
            return false
        }
    }

    /// Deletes a user project directory and updates the index (read-only demo cannot be deleted).
    @discardableResult
    public func deleteProject(projectId: String) -> Bool {
        guard projectId != BuiltInFixtures.tripId else { return false }
        projectSummaries.removeAll { $0.projectId == projectId }
        if let dir = snapshotFileURL(forProjectId: projectId)?.deletingLastPathComponent() {
            try? FileManager.default.removeItem(at: dir)
        }
        let nextActiveId: String? = (snapshot.tripId == projectId) ? projectSummaries.first?.projectId : (isViewingEmptyLanding || isReadOnlyDemoSession ? projectSummaries.first?.projectId : snapshot.tripId)
        let index = ProjectsIndex(version: 1, activeProjectId: nextActiveId, projects: projectSummaries)
        if let data = try? JSONEncoder().encode(index) {
            try? Self.writeAtomically(data, to: projectsIndexURL)
        }
        if snapshot.tripId == projectId {
            if let nextId = nextActiveId {
                _ = switchToProject(projectId: nextId)
            } else {
                isViewingEmptyLanding = true
                isReadOnlyDemoSession = false
                snapshot = FolioSnapshot(tripId: "empty_landing", title: "选照片开始", themePreference: snapshot.themePreference)
                refreshAuditReport()
            }
        }
        return true
    }

    /// Leaves the read-only demo showcase back to the user's most recent project or clean empty landing.
    public func exitReadOnlyDemo() {
        guard isReadOnlyDemoSession else { return }
        if let latest = projectSummaries.first {
            _ = switchToProject(projectId: latest.projectId)
        } else {
            isViewingEmptyLanding = true
            isReadOnlyDemoSession = false
            snapshot = FolioSnapshot(tripId: "empty_landing", title: "选照片开始", themePreference: snapshot.themePreference)
            refreshAuditReport()
        }
    }

    public func resetToBuiltInDemo() {
        openReadOnlyDemoShowcase()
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
        statusBanner = "已清空常用风格记忆"
    }

    private static func dominantSceneCategory(in frames: [SemanticFrame]) -> SceneCategory? {
        guard !frames.isEmpty else { return nil }
        var counts: [SceneCategory: Int] = [:]
        for frame in frames {
            counts[frame.sceneCategory, default: 0] += 1
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    private func persistStylePreferences() {
        if let data = try? JSONEncoder().encode(savedSceneStylePreferences) {
            try? Self.writeAtomically(data, to: stylePreferencesURL)
        }
    }

    private static func loadStylePreferences(from url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    // MARK: - Anti-Duplicate Save State Tracking

    public func hasAlreadySavedCurrentExport(for mode: PublishMode? = nil) -> Bool {
        let targetMode = mode ?? snapshot.publishMode
        guard let record = lastSavedExport else { return false }
        return record.projectId == snapshot.tripId
            && record.projectRevision == snapshot.projectRevision
            && record.publishMode == targetMode
    }

    public func markExportSavedToPhotos(mode: PublishMode, fileURLs: [URL], count: Int) {
        lastSavedExport = SavedExportRecord(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: mode,
            fileURLs: fileURLs,
            savedCount: count
        )
    }

    public func clearSavedExportRecord() {
        lastSavedExport = nil
    }

    // MARK: - Atomic Transactional Event Validation & Commit

    @discardableResult
    public func applyEventBatchAtomically(
        _ events: [AgUiEvent],
        recordUndo: Bool = true,
        persistAfter: Bool = true,
        expectedRevision: UInt64? = nil
    ) -> BatchValidationResult {
        if let expectedRevision, expectedRevision != snapshot.projectRevision {
            return BatchValidationResult(committed: false, errors: ["STALE_PROJECT_REVISION"], appliedEventCount: 0)
        }
        guard !events.isEmpty else {
            return triggerRollback(errors: ["EMPTY_EVENT_STREAM"], title: "空事件流被拦截")
        }

        var working = snapshot
        var errors: [String] = []
        var expectedSeq = 1
        var createdSurfaceRoots: [String: String] = [:]
        var deletedSurfaces = Set<String>()

        // Snapshot existing locked cover before applying incoming patch
        var enforcedLockedAssets = working.lockedAssets
        if let existingCover = working.coverAssetToken,
           let coverFrame = working.frames.first(where: { $0.assetToken == existingCover }),
           coverFrame.locked
        {
            enforcedLockedAssets[existingCover] = LockedAssetRecord(
                locked: true,
                role: "cover",
                manualGrade: coverFrame.manualGrade
            )
        }

        let allowedAgUiTypes: Set<String> = [
            "RUN_STARTED", "RUN_FINISHED", "RUN_ERROR",
            "TEXT_MESSAGE_START", "TEXT_MESSAGE_CONTENT", "TEXT_MESSAGE_END",
            "STATE_SNAPSHOT", "STATE_DELTA", "CUSTOM",
        ]
        let allowedPatchOps: Set<String> = ["add", "replace", "remove", "move", "copy", "test"]

        var streamedText = ""

        for ev in events {
            if !allowedAgUiTypes.contains(ev.type) {
                errors.append("UNKNOWN_AG_UI_EVENT:\(ev.type)")
            }

            if ev.seq > expectedSeq {
                errors.append("SEQ_GAP_DETECTED:expected_\(expectedSeq)_got_\(ev.seq)")
            } else if ev.seq < expectedSeq {
                errors.append("NON_MONOTONIC_SEQ:expected_\(expectedSeq)_got_\(ev.seq)")
            }
            expectedSeq = ev.seq + 1

            if let ts = ev.timestamp, ts < 0 {
                errors.append("INVALID_TIMESTAMP_FORMAT")
            }

            if let threadId = ev.threadId, !threadId.isEmpty {
                working.threadId = threadId
            }
            if let runId = ev.runId, !runId.isEmpty {
                working.activeRunId = runId
            }

            switch ev.type {
            case "TEXT_MESSAGE_CONTENT":
                if let chunk = ev.delta?.stringValue {
                    streamedText += chunk
                } else {
                    errors.append("INVALID_TEXT_MESSAGE_DELTA")
                }

            case "STATE_SNAPSHOT":
                guard let snapObj = ev.snapshot?.objectValue else {
                    errors.append("INVALID_STATE_SNAPSHOT")
                    continue
                }
                if let trip = snapObj["tripId"]?.stringValue { working.tripId = trip }
                if let sid = snapObj["surfaceId"]?.stringValue { working.surfaceId = sid }
                if let styleRaw = snapObj["narrativeStyle"]?.stringValue,
                   let style = NarrativeStyle(rawValue: styleRaw)
                {
                    working.narrativeStyle = style
                }
                if let lockedMap = snapObj["lockedAssets"]?.objectValue {
                    for (token, recVal) in lockedMap {
                        if let rec = try? recVal.decode(LockedAssetRecord.self), rec.locked {
                            enforcedLockedAssets[token] = rec
                            working.lockedAssets[token] = rec
                        }
                    }
                }

            case "STATE_DELTA":
                guard let ops = ev.delta?.arrayValue, !ops.isEmpty else {
                    errors.append("INVALID_STATE_DELTA_ARRAY")
                    continue
                }
                for opVal in ops {
                    guard let obj = opVal.objectValue,
                          let op = obj["op"]?.stringValue,
                          let path = obj["path"]?.stringValue,
                          allowedPatchOps.contains(op),
                          path.hasPrefix("/")
                    else {
                        errors.append("INVALID_RFC6902_PATCH_OP")
                        continue
                    }
                    if path == "/narrativeStyle", let styleRaw = obj["value"]?.stringValue,
                       let style = NarrativeStyle(rawValue: styleRaw)
                    {
                        working.narrativeStyle = style
                    } else if path == "/whitespaceScale", let scale = obj["value"]?.doubleValue {
                        working.whitespaceScale = scale
                    }
                }

            case "CUSTOM":
                guard let ns = ev.name else {
                    errors.append("UNKNOWN_CUSTOM_NAMESPACE:missing")
                    continue
                }
                if ns == CatalogRegistry.reasoningNamespace {
                    if let delta = ev.value?["delta"]?.stringValue {
                        working.lastReasoning = delta
                    }
                    continue
                }
                guard ns == CatalogRegistry.a2uiNamespace else {
                    errors.append("UNKNOWN_CUSTOM_NAMESPACE:\(ns)")
                    continue
                }
                guard let envelope = ev.value?.objectValue, envelope.count == 1,
                      let kind = envelope.keys.first
                else {
                    errors.append("A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY")
                    continue
                }

                if CatalogRegistry.legacyEnvelopeMessages.contains(kind) {
                    errors.append("LEGACY_A2UI_ENVELOPE_FORBIDDEN:\(kind)")
                    continue
                }
                guard CatalogRegistry.allowedEnvelopeMessages.contains(kind) else {
                    errors.append("UNKNOWN_A2UI_ENVELOPE:\(kind)")
                    continue
                }

                let body = envelope[kind]?.objectValue ?? [:]

                switch kind {
                case "createSurface":
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty else {
                        errors.append("MISSING_SURFACE_ID")
                        continue
                    }
                    if body["catalogId"]?.stringValue != CatalogRegistry.catalogId {
                        errors.append("CATALOG_ID_MISMATCH:\(body["catalogId"]?.stringValue ?? "nil")")
                    }
                    if body["sendDataModel"]?.boolValue == true {
                        errors.append("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN")
                    }
                    guard let rootId = body["rootComponentId"]?.stringValue, !rootId.isEmpty else {
                        errors.append("MISSING_ROOT_COMPONENT:\(sid)")
                        continue
                    }
                    working.surfaceId = sid
                    working.rootComponentId = rootId
                    if let title = body["title"]?.stringValue { working.title = title }
                    createdSurfaceRoots[sid] = rootId

                case "updateComponents":
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty,
                          let compArray = body["components"]?.arrayValue, !compArray.isEmpty
                    else {
                        errors.append("INVALID_UPDATE_COMPONENTS")
                        continue
                    }
                    let lockedCover = enforcedLockedAssets.first(where: { $0.value.role == "cover" && $0.value.locked })

                    for rawNode in compArray {
                        guard let node = try? rawNode.decode(A2UIComponentNode.self),
                              let compName = node.componentName
                        else {
                            errors.append("INVALID_COMPONENT_WRAPPER")
                            continue
                        }
                        if CatalogRegistry.isHostChrome(compName) {
                            errors.append("HOST_CHROME_FORBIDDEN_IN_CATALOG:\(compName)")
                            continue
                        }
                        guard CatalogRegistry.isAllowedEditorialComponent(compName) else {
                            errors.append("UNKNOWN_A2UI_COMPONENT:\(compName)")
                            continue
                        }
                        let missing = CatalogRegistry.missingRequiredProps(for: compName, props: node.props)
                        for m in missing {
                            errors.append("MISSING_REQUIRED_PROP:\(compName).\(m)")
                        }
                        if let token = node.props["assetToken"]?.stringValue, !PrivacyFirewall.isValidAssetToken(token) {
                            errors.append("INVALID_ASSET_TOKEN:\(token)")
                        }

                        // Guard against overwriting locked HeroSpread cover
                        if compName == "HeroSpread", let (lockedToken, _) = lockedCover {
                            let incomingToken = node.props["assetToken"]?.stringValue
                            let incomingLocked = node.props["locked"]?.boolValue
                            if incomingToken != lockedToken || incomingLocked == false {
                                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedToken)")
                                continue
                            }
                        }

                        working.components[node.id] = node
                        if compName == "HeroSpread", let t = node.props["title"]?.stringValue {
                            working.title = t
                        }
                    }

                case "updateDataModel":
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty,
                          let ptr = body["path"]?.stringValue, ptr.hasPrefix("/")
                    else {
                        errors.append("INVALID_JSON_POINTER:\(body["path"]?.stringValue ?? "nil")")
                        continue
                    }
                    _ = sid
                    let op = body["op"]?.stringValue ?? "replace"
                    let val = body["value"]

                    if ptr == "/frames", let incomingFrames = try? val?.decode([SemanticFrame].self) {
                        for f in incomingFrames {
                            if !PrivacyFirewall.isValidAssetToken(f.assetToken) {
                                errors.append("INVALID_ASSET_TOKEN:\(f.assetToken)")
                            }
                            if let lockRec = enforcedLockedAssets[f.assetToken], lockRec.locked {
                                if !f.locked {
                                    errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(f.assetToken)")
                                }
                                if let lockedGrade = lockRec.manualGrade, f.manualGrade != lockedGrade {
                                    errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(f.assetToken).manualGrade")
                                }
                            }
                        }
                        // Merge eligible frames while preserving local culled frames
                        let culledLocal = working.frames.filter(\.isCulled)
                        let incomingTokens = Set(incomingFrames.map(\.assetToken))
                        working.frames = incomingFrames + culledLocal.filter { !incomingTokens.contains($0.assetToken) }
                    } else if ptr == "/palette", let hexes = val?.arrayValue?.compactMap(\.stringValue) {
                        working.palette = hexes
                    } else if ptr == "/gradeStrategy", let plan = try? val?.decode(GroupGradePlan.self) {
                        working.gradeStrategy = plan
                    } else if ptr == "/layoutMeta", let meta = val?.objectValue {
                        if let (lockedToken, lockRec) = enforcedLockedAssets.first(where: { $0.value.role == "cover" && $0.value.locked }) {
                            if let preserved = meta["preservedCoverToken"]?.stringValue, preserved != lockedToken {
                                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedToken)")
                            }
                            if let lockedGrade = lockRec.manualGrade,
                               let preservedGrade = try? meta["preservedManualGrade"]?.decode(ManualGrade.self),
                               preservedGrade != lockedGrade
                            {
                                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedToken).manualGrade")
                            }
                        }
                        if let styleRaw = meta["narrativeStyle"]?.stringValue,
                           let style = NarrativeStyle(rawValue: styleRaw)
                        {
                            working.narrativeStyle = style
                        }
                        if let ws = meta["whitespaceScale"]?.doubleValue {
                            working.whitespaceScale = ws
                        }
                    }

                    if op == "remove" {
                        working.dataModel = working.dataModel.setting(value: nil, atPointer: ptr)
                    } else if let val {
                        working.dataModel = working.dataModel.setting(value: val, atPointer: ptr)
                    }

                case "deleteSurface":
                    if let sid = body["surfaceId"]?.stringValue, !sid.isEmpty {
                        deletedSurfaces.insert(sid)
                    } else {
                        errors.append("MISSING_SURFACE_ID")
                    }

                default:
                    break
                }

            default:
                break
            }
        }

        // Post-batch surface integrity verification (explicit root + no dangling children)
        for (sid, rootId) in createdSurfaceRoots where !deletedSurfaces.contains(sid) {
            if working.components[rootId] == nil {
                errors.append("MISSING_ROOT_COMPONENT:\(sid).\(rootId)")
            }
        }
        for (id, node) in working.components {
            for childId in node.childIds where working.components[childId] == nil {
                errors.append("DANGLING_CHILD_REF:\(id)->\(childId)")
            }
        }

        if !errors.isEmpty {
            return triggerRollback(errors: errors, title: "这次改动已拦下")
        }

        if !streamedText.isEmpty {
            working.lastAssistantSummary = streamedText
        }

        if recordUndo {
            pushUndoSnapshot(kind: .relayout, label: "撤销重排")
        }
        working.projectRevision = snapshot.projectRevision &+ 1
        snapshot = working
        mutationGeneration += 1
        invalidateSessionConsent()
        fallbackAlert = nil
        refreshAuditReport()
        if persistAfter {
            persistToDisk()
        }

        return BatchValidationResult(committed: true, errors: [], appliedEventCount: events.count)
    }

    private func triggerRollback(errors: [String], title: String) -> BatchValidationResult {
        let unique = Array(NSOrderedSet(array: errors)) as? [String] ?? errors
        let primaryCode = unique.first ?? "PROTOCOL_VIOLATION"
        let humanReason = Self.humanReadableReason(for: primaryCode)
        fallbackAlert = FallbackErrorAlert(
            code: primaryCode,
            title: title,
            detail: "\(humanReason)（原画册封面、排版与手调参数保持原样）",
            rolledBack: true
        )
        return BatchValidationResult(committed: false, errors: unique, appliedEventCount: 0)
    }

    public func dismissFallbackAlert() {
        fallbackAlert = nil
    }

    // MARK: - Cover Lock, Darkroom Grading & Group Sync

    public func toggleCoverLock() {
        guard let token = snapshot.coverAssetToken else { return }
        setFrameLocked(assetToken: token, locked: !snapshot.isCoverLocked, isCover: true)
    }

    public func setFrameLocked(assetToken: String, locked: Bool, isCover: Bool = false) {
        pushUndoSnapshot(kind: .lock, label: locked ? "撤销固定" : "撤销取消固定")
        var updated = snapshot
        guard let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        updated.frames[idx].locked = locked
        let targetIsCover = isCover || assetToken == updated.coverAssetToken

        if locked {
            updated.lockedAssets[assetToken] = LockedAssetRecord(
                locked: true,
                role: targetIsCover ? "cover" : "frame",
                manualGrade: updated.frames[idx].manualGrade
            )
            if targetIsCover {
                updated.userLockedCoverToken = assetToken
            }
        } else {
            updated.lockedAssets.removeValue(forKey: assetToken)
            if updated.userLockedCoverToken == assetToken {
                updated.userLockedCoverToken = nil
            }
        }

        if let root = updated.components[updated.rootComponentId],
           root.props["assetToken"]?.stringValue == assetToken
        {
            var props = root.props
            props["locked"] = .bool(locked)
            updated.components[updated.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
        }

        invalidateGradeUndoIfTargetMutated(assetToken)
        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateSessionConsent()
        recomputeGradeStrategy()
        refreshAuditReport()
        persistToDisk()
    }

    public func isMonochrome(assetToken: String) -> Bool {
        snapshot.monochromeAssets.contains(assetToken)
    }

    public func updateManualGrade(for assetToken: String, grade: ManualGrade) {
        commitDarkroomGrade(for: assetToken, grade: grade, isMonochrome: isMonochrome(assetToken: assetToken))
    }

    /// Commits a darkroom edit for a single frame. Passing `grade == nil` and `isMonochrome == false` keeps the frame ungraded.
    public func commitDarkroomGrade(
        for assetToken: String,
        grade: ManualGrade?,
        isMonochrome: Bool,
        recordUndo: Bool = true
    ) {
        if recordUndo {
            pushUndoSnapshot(kind: .singleGrade, label: "撤销调色")
        }
        var updated = snapshot
        guard let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        let normalizedGrade: ManualGrade? = grade.map { GradingEngine.clampGrade($0) }
        updated.frames[idx].manualGrade = normalizedGrade
        if isMonochrome {
            updated.monochromeAssets.insert(assetToken)
        } else {
            updated.monochromeAssets.remove(assetToken)
        }
        if var lockRec = updated.lockedAssets[assetToken] {
            lockRec.manualGrade = normalizedGrade
            updated.lockedAssets[assetToken] = lockRec
        }
        invalidateGradeUndoIfTargetMutated(assetToken)
        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
    }

    /// One-tap whole-group style capsule from the main canvas (`原图 / 清透 / 暖阳 / 柔雾 / 黑白`).
    /// Applies cleanly to the current active selection with automatic portrait/night protection,
    /// pushes ONE unified undo entry (reverting reference + all targets + monochrome state together),
    /// and remembers the preferred style locally by dominant scene category.
    @discardableResult
    public func applyOneTapStylePreset(_ preset: DarkroomPreset) -> Int {
        let activeCells = snapshot.plannedMomentsCells()
        guard !activeCells.isEmpty else { return 0 }
        let activeTokens = Set(activeCells.map(\.frame.assetToken))
        let refToken = snapshot.coverAssetToken ?? activeCells.first!.frame.assetToken

        pushUndoSnapshot(kind: .groupGrade, label: "撤销整组效果")
        gradeUndoStack.removeAll()

        var working = snapshot

        if preset == .original {
            var clearedCount = 0
            for idx in working.frames.indices where activeTokens.contains(working.frames[idx].assetToken) {
                let token = working.frames[idx].assetToken
                let hadGrade = working.frames[idx].manualGrade != nil || working.monochromeAssets.contains(token)
                working.frames[idx].manualGrade = nil
                working.monochromeAssets.remove(token)
                if var lockRec = working.lockedAssets[token] {
                    lockRec.manualGrade = nil
                    working.lockedAssets[token] = lockRec
                }
                if hadGrade { clearedCount += 1 }
            }
            working.gradeStrategy = nil
            working.dataModel = working.dataModel.setting(value: nil, atPointer: "/gradeStrategy")
            working.projectRevision &+= 1
            snapshot = working
            mutationGeneration += 1
            invalidateSessionConsent()
            refreshAuditReport()
            persistToDisk()
            statusBanner = "已还原为原图"
            return clearedCount
        }

        let targetGrade = preset.baseGrade
        let isMono = preset.isMonochrome
        var appliedCount = 0
        var protectedPortraitCount = 0
        var protectedNightCount = 0

        for idx in working.frames.indices where activeTokens.contains(working.frames[idx].assetToken) {
            let frame = working.frames[idx]
            let token = frame.assetToken
            let isRef = (token == refToken)

            // Automatically protect portrait skin tones & night warm glow (unless user selected monochrome or it's the reference itself)
            let isPortrait = frame.sceneCategory == .portrait || frame.containsPortrait == true
            let isNight = frame.sceneCategory == .nightScene

            if !isRef && !isMono {
                if isPortrait {
                    protectedPortraitCount += 1
                    continue
                }
                if isNight {
                    protectedNightCount += 1
                    continue
                }
            }

            // Cross-lighting gentle damping (0.85x) for golden hour/indoor vs reference
            let refScene = working.frames.first(where: { $0.assetToken == refToken })?.sceneCategory
            let damping: Double = (isRef || frame.sceneCategory == refScene) ? 1.0 : 0.85
            let adjusted = GradingEngine.clampGrade(ManualGrade(
                tempDeltaK: Int((Double(targetGrade.tempDeltaK) * damping).rounded()),
                contrast: GradingEngine.roundTo(targetGrade.contrast * damping, decimals: 2),
                fade: GradingEngine.roundTo(targetGrade.fade * damping, decimals: 2),
                grain: targetGrade.grain,
                exposureEv: frame.manualGrade?.exposureEv
            ))

            working.frames[idx].manualGrade = adjusted
            if isMono {
                working.monochromeAssets.insert(token)
            } else {
                working.monochromeAssets.remove(token)
            }
            if var lockRec = working.lockedAssets[token] {
                lockRec.manualGrade = adjusted
                working.lockedAssets[token] = lockRec
            }
            appliedCount += 1
        }

        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: refToken, overrideGrade: targetGrade)
        recordPreferredStyle(preset, for: activeCells.map(\.frame))
        refreshAuditReport()
        persistToDisk()

        var protectedNotes: [String] = []
        if protectedPortraitCount > 0 { protectedNotes.append("人像保持自然肤色") }
        if protectedNightCount > 0 { protectedNotes.append("夜景保留原本暖光") }
        if protectedNotes.isEmpty {
            statusBanner = "已换成「\(preset.displayName)」"
        } else {
            statusBanner = "已换成「\(preset.displayName)」· \(protectedNotes.joined(separator: "、"))"
        }
        return appliedCount
    }

    /// Unified single undo action reverting the most recent user mutation (swap, one-tap style, single grade, cull, reorder, relayout).
    @discardableResult
    public func undoLastAction() -> Bool {
        guard let entry = undoStack.popLast() else { return false }
        var restored = entry.snapshot
        restored.projectRevision = snapshot.projectRevision &+ 1
        snapshot = restored
        mutationGeneration += 1
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已\(entry.label)"
        return true
    }

    /// Computes a deterministic local group grade plan without silently injecting a default filter when ungraded.
    public func recomputeGradeStrategy(
        referenceToken: String? = nil,
        overrideGrade: ManualGrade? = nil,
        includeIndoor: Bool = false,
        excludedTargetTokens: [String] = []
    ) {
        let ref = referenceToken ?? snapshot.coverAssetToken ?? snapshot.eligibleFrames.first?.assetToken
        guard let ref,
              let refFrame = snapshot.frames.first(where: { $0.assetToken == ref })
        else {
            snapshot.gradeStrategy = nil
            return
        }
        guard let grade = overrideGrade ?? refFrame.manualGrade else {
            snapshot.gradeStrategy = nil
            snapshot.dataModel = snapshot.dataModel.setting(value: nil, atPointer: "/gradeStrategy")
            return
        }
        if let plan = try? GradingEngine.computeGroupGradePlan(
            frames: snapshot.frames,
            referenceAssetToken: ref,
            options: .init(
                referenceGrade: grade,
                includeIndoor: includeIndoor,
                userExcludedAssetTokens: excludedTargetTokens
            )
        ) {
            snapshot.gradeStrategy = plan
            if let encoded = try? JSONValue.fromEncodable(plan) {
                snapshot.dataModel = snapshot.dataModel.setting(value: encoded, atPointer: "/gradeStrategy")
            }
        }
    }

    /// Single atomic transaction: saves the edited reference frame (including lock record & monochrome flag)
    /// and syncs all eligible targets using deterministic cross-lighting damping. Records a single grade undo entry.
    @discardableResult
    public func commitDarkroomGradeAndSync(
        referenceToken: String,
        grade: ManualGrade,
        isMonochrome: Bool,
        excludedTargetTokens: Set<String> = []
    ) -> Int {
        let clampedRef = GradingEngine.clampGrade(grade)
        var working = snapshot
        guard let refIdx = working.frames.firstIndex(where: { $0.assetToken == referenceToken }) else { return 0 }

        working.frames[refIdx].manualGrade = clampedRef
        if isMonochrome {
            working.monochromeAssets.insert(referenceToken)
        } else {
            working.monochromeAssets.remove(referenceToken)
        }
        if var lockRec = working.lockedAssets[referenceToken] {
            lockRec.manualGrade = clampedRef
            working.lockedAssets[referenceToken] = lockRec
        }

        guard let plan = try? GradingEngine.computeGroupGradePlan(
            frames: working.frames,
            referenceAssetToken: referenceToken,
            options: .init(
                referenceGrade: clampedRef,
                userExcludedAssetTokens: Array(excludedTargetTokens)
            )
        ), !plan.targets.isEmpty else {
            snapshot = working
            mutationGeneration += 1
            recomputeGradeStrategy(referenceToken: referenceToken)
            refreshAuditReport()
            persistToDisk()
            return 0
        }

        var prevMono: [String: Bool] = [:]
        for target in plan.targets {
            prevMono[target.assetToken] = working.monochromeAssets.contains(target.assetToken)
            if isMonochrome {
                working.monochromeAssets.insert(target.assetToken)
            } else {
                working.monochromeAssets.remove(target.assetToken)
            }
        }

        let applied = GradingEngine.applyGradePlanWithUndo(frames: working.frames, plan: plan)
        working.frames = applied.nextFrames
        working.gradeStrategy = plan
        if let encoded = try? JSONValue.fromEncodable(plan) {
            working.dataModel = working.dataModel.setting(value: encoded, atPointer: "/gradeStrategy")
        }

        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        gradeUndoStack.append(GradeSyncRecord(
            undoSnapshot: applied.undoSnapshot,
            previousMonochrome: prevMono,
            tripId: working.tripId
        ))
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = Self.gradeSyncBanner(plan: plan, frames: working.frames)
        return plan.targets.count
    }

    @discardableResult
    public func applyGroupGradeStrategy() -> Int {
        guard let plan = snapshot.gradeStrategy, !plan.targets.isEmpty else { return 0 }
        let refMono = isMonochrome(assetToken: plan.referenceAssetToken)
        var prevMono: [String: Bool] = [:]
        var working = snapshot
        for target in plan.targets {
            prevMono[target.assetToken] = working.monochromeAssets.contains(target.assetToken)
            if refMono {
                working.monochromeAssets.insert(target.assetToken)
            } else {
                working.monochromeAssets.remove(target.assetToken)
            }
        }
        let result = GradingEngine.applyGradePlanWithUndo(frames: working.frames, plan: plan)
        working.frames = result.nextFrames
        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        gradeUndoStack.append(GradeSyncRecord(
            undoSnapshot: result.undoSnapshot,
            previousMonochrome: prevMono,
            tripId: working.tripId
        ))
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = Self.gradeSyncBanner(plan: plan, frames: working.frames)
        return plan.targets.count
    }

    public static func gradeSyncBanner(plan: GroupGradePlan, frames: [SemanticFrame]) -> String {
        let frameMap = Dictionary(uniqueKeysWithValues: frames.map { ($0.assetToken, $0) })
        let portraitCount = plan.excluded.filter {
            $0.reasonCode == .autoExcludedPortrait && !(frameMap[$0.assetToken]?.isCulled ?? true)
        }.count
        let nightCount = plan.excluded.filter {
            $0.reasonCode == .autoExcludedNightScene && !(frameMap[$0.assetToken]?.isCulled ?? true)
        }.count
        var protectedParts: [String] = []
        if portraitCount > 0 { protectedParts.append("\(portraitCount) 张人像保持原样") }
        if nightCount > 0 { protectedParts.append("\(nightCount) 张夜景保持原样") }
        if protectedParts.isEmpty {
            return "已统一 \(plan.targets.count) 张照片的颜色"
        }
        return "已统一 \(plan.targets.count) 张照片颜色，\(protectedParts.joined(separator: "，"))"
    }

    @discardableResult
    public func undoLastGradeSync(keepingReferenceToken: String? = nil) -> Bool {
        guard let record = gradeUndoStack.popLast(), record.tripId == snapshot.tripId else {
            return false
        }
        var working = snapshot
        working.frames = GradingEngine.undoGradePlan(frames: working.frames, snapshot: record.undoSnapshot)
        for (token, wasMono) in record.previousMonochrome {
            if wasMono {
                working.monochromeAssets.insert(token)
            } else {
                working.monochromeAssets.remove(token)
            }
        }
        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        recomputeGradeStrategy(referenceToken: keepingReferenceToken ?? record.undoSnapshot.referenceAssetToken)
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已撤销 \(record.undoSnapshot.affectedTokens.count) 张照片的批量调色，当前这张保留"
        return true
    }

    @discardableResult
    public func undoLastLayout() -> Bool {
        undoLastAction()
    }

    // MARK: - Unselected Pool ("备选照片"), In-Place Swap & Dual-Format Ordering

    public func cullFrame(assetToken: String, reason: String = "先收起") {
        guard snapshot.lockedAssets[assetToken]?.locked != true,
              snapshot.frames.first(where: { $0.assetToken == assetToken })?.locked != true
        else {
            _ = triggerRollback(
                errors: ["LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(assetToken)"],
                title: "这张已固定，先取消固定才可收起"
            )
            return
        }
        pushUndoSnapshot(kind: .cull, label: "撤销收起")
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        snapshot.frames[idx].isCulled = true
        snapshot.frames[idx].cullReason = reason
        var meta = snapshot.frameLocalMetadata[assetToken] ?? FrameLocalMetadata()
        meta.cullReasonTag = reason
        snapshot.frameLocalMetadata[assetToken] = meta
        if snapshot.userLockedCoverToken == assetToken {
            snapshot.userLockedCoverToken = nil
        }
        snapshot.activeMomentsOrder.removeAll { $0 == assetToken }
        snapshot.activeCarouselOrder.removeAll { $0 == assetToken }
        snapshot.projectRevision &+= 1
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = "已先收起，原图还在你的相册里"
    }

    @discardableResult
    public func restoreCulledFrame(assetToken: String) -> Bool {
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return false }
        guard assetStore.hasAsset(for: assetToken) else {
            statusBanner = "这张照片缺少本机文件，请重新选择原片"
            return false
        }
        pushUndoSnapshot(kind: .restore, label: "撤销找回")
        snapshot.frames[idx].isCulled = false
        snapshot.frames[idx].cullReason = nil
        if var meta = snapshot.frameLocalMetadata[assetToken] {
            meta.cullReasonTag = nil
            snapshot.frameLocalMetadata[assetToken] = meta
        }
        // If user has an explicit Moments order with <9 slots, append cleanly so restored frame appears immediately
        if !snapshot.activeMomentsOrder.isEmpty,
           snapshot.activeMomentsOrder.count < 9,
           !snapshot.activeMomentsOrder.contains(assetToken)
        {
            snapshot.activeMomentsOrder.append(assetToken)
        }
        if !snapshot.activeCarouselOrder.isEmpty,
           !snapshot.activeCarouselOrder.contains(assetToken)
        {
            snapshot.activeCarouselOrder.append(assetToken)
        }
        snapshot.projectRevision &+= 1
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = "已找回这张照片"
        return true
    }

    /// Replaces one frame in-place at its exact slot in both Moments Grid and Carousel so switching modes never drifts members.
    @discardableResult
    public func swapFrameInGrid(replacing oldToken: String, with newToken: String) -> Bool {
        guard oldToken != newToken,
              let oldIdx = snapshot.frames.firstIndex(where: { $0.assetToken == oldToken }),
              let newIdx = snapshot.frames.firstIndex(where: { $0.assetToken == newToken }),
              assetStore.hasAsset(for: newToken)
        else {
            return false
        }
        pushUndoSnapshot(kind: .swap, label: "撤销换图")
        var working = snapshot
        let wasCover = (working.coverAssetToken == oldToken) || (working.userLockedCoverToken == oldToken)

        // Freeze current visual grid & carousel orders before modifying members so slot index stays rock-solid
        var momentsOrder = working.activeMomentsOrder.isEmpty
            ? working.plannedMomentsCells().map(\.frame.assetToken)
            : working.activeMomentsOrder
        var carouselOrder = working.activeCarouselOrder.isEmpty
            ? momentsOrder
            : working.activeCarouselOrder

        if let slotPos = momentsOrder.firstIndex(of: oldToken) {
            // If incoming token was somehow elsewhere in the list, swap cleanly; otherwise replace in-place
            if let existingNewPos = momentsOrder.firstIndex(of: newToken) {
                momentsOrder.swapAt(slotPos, existingNewPos)
            } else {
                momentsOrder[slotPos] = newToken
            }
        }
        if let cPos = carouselOrder.firstIndex(of: oldToken) {
            if let existingNewPos = carouselOrder.firstIndex(of: newToken) {
                carouselOrder.swapAt(cPos, existingNewPos)
            } else {
                carouselOrder[cPos] = newToken
            }
        }

        // Ensure incoming candidate is active and retained
        working.frames[newIdx].isCulled = false
        working.frames[newIdx].cullReason = nil
        if var newMeta = working.frameLocalMetadata[newToken] {
            newMeta.cullReasonTag = nil
            working.frameLocalMetadata[newToken] = newMeta
        }

        // Move replaced frame cleanly into unselected pool (reversible via Undo or 备选照片)
        working.frames[oldIdx].locked = false
        working.lockedAssets.removeValue(forKey: oldToken)
        working.frames[oldIdx].isCulled = true
        working.frames[oldIdx].cullReason = "手动替换"
        var oldMeta = working.frameLocalMetadata[oldToken] ?? FrameLocalMetadata()
        oldMeta.cullReasonTag = "手动替换"
        working.frameLocalMetadata[oldToken] = oldMeta

        if wasCover {
            working.frames[newIdx].locked = true
            working.userLockedCoverToken = newToken
            working.lockedAssets[newToken] = LockedAssetRecord(
                locked: true,
                role: "cover",
                manualGrade: working.frames[newIdx].manualGrade
            )
        }

        working.activeMomentsOrder = momentsOrder
        working.activeCarouselOrder = carouselOrder
        working.projectRevision &+= 1

        snapshot = working
        mutationGeneration += 1
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = wasCover ? "已更换主图" : "已原地换好这张"
        return true
    }

    /// Swaps two tile positions inside the Moments grid and persists `activeMomentsOrder` independently from Carousel.
    @discardableResult
    public func swapMomentsGridSlots(fromIndex: Int, toIndex: Int) -> Bool {
        let currentCells = snapshot.plannedMomentsCells()
        guard fromIndex != toIndex,
              fromIndex >= 0, fromIndex < currentCells.count,
              toIndex >= 0, toIndex < currentCells.count
        else {
            return false
        }
        pushUndoSnapshot(kind: .reorder, label: "撤销换位")
        var working = snapshot
        var order = currentCells.map(\.frame.assetToken)
        order.swapAt(fromIndex, toIndex)
        working.activeMomentsOrder = order

        // If dragged into the center slot of a full 9-grid (index 4), promote to cover automatically
        if order.count == 9 && (toIndex == 4 || fromIndex == 4) {
            let centerToken = order[4]
            working.userLockedCoverToken = centerToken
            if let idx = working.frames.firstIndex(where: { $0.assetToken == centerToken }) {
                working.frames[idx].locked = true
                working.lockedAssets[centerToken] = LockedAssetRecord(
                    locked: true,
                    role: "cover",
                    manualGrade: working.frames[idx].manualGrade
                )
            }
        }

        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已互换位置"
        return true
    }

    /// Updates 3:4 Carousel frame order independently without disturbing the user's Moments grid layout.
    public func reorderCarouselFrames(_ newOrder: [String]) {
        let eligibleSet = Set(snapshot.eligibleFrames.map(\.assetToken))
        let filtered = newOrder.filter { eligibleSet.contains($0) }
        guard !filtered.isEmpty else { return }
        pushUndoSnapshot(kind: .reorder, label: "撤销调整页序")
        var working = snapshot
        // Freeze Moments order first if not yet explicit so Moments stays completely independent
        if working.activeMomentsOrder.isEmpty {
            working.activeMomentsOrder = working.plannedMomentsCells().map(\.frame.assetToken)
        }
        working.activeCarouselOrder = filtered
        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已调整轮播页序"
    }

    // MARK: - Streaming Photo Import Pipeline (Up to 100 Photos, SHA-256 Dedup, Atomic Batch Registry, Cancellable)

    public func setBusyState(_ busy: Bool, message: String? = nil) {
        isBusy = busy
        busyMessage = busy ? message : nil
    }

    /// Cancels any ongoing photo import; late results from previous epochs are silently discarded.
    public func cancelOngoingImport() {
        importEpoch &+= 1
        activeImportTask?.cancel()
        activeImportTask = nil
        isBusy = false
        busyMessage = nil
        statusBanner = "已取消导入，当前作品未改动"
    }

    public func importPhotoDataBatch(
        _ items: [(data: Data, fileExtension: String)],
        createNewProject: Bool = false,
        externalFailedCount: Int = 0
    ) async {
        await importStreamingPhotoBatch(
            items: items,
            createNewProject: createNewProject,
            externalFailedCount: externalFailedCount
        )
    }

    /// Streams up to 100 photos one-by-one into Display P3 2048px working copies with SHA-256 deduplication,
    /// committing the asset registry in a single atomic write at the end of the batch.
    public func importStreamingPhotoBatch(
        items: [(data: Data, fileExtension: String)],
        createNewProject: Bool = false,
        externalFailedCount: Int = 0
    ) async {
        guard !items.isEmpty else { return }
        let cappedItems = Array(items.prefix(Self.maxBatchImportCount))
        importEpoch &+= 1
        let myEpoch = importEpoch

        isBusy = true
        busyMessage = "正在整理选中的 \(cappedItems.count) 张照片…"
        defer {
            if myEpoch == importEpoch {
                isBusy = false
                busyMessage = nil
            }
        }

        let shouldStartFreshProject = createNewProject
            || isViewingEmptyLanding
            || isReadOnlyDemoSession
            || snapshot.isBuiltInDemo
            || corruptedArchiveError != nil
            || snapshot.frames.isEmpty

        let targetTripId: String
        if shouldStartFreshProject {
            if projectSummaries.isEmpty && !createNewProject {
                targetTripId = "local_roll_01"
            } else {
                let ts = Int(Date().timeIntervalSince1970)
                let suffix = String(UUID().uuidString.prefix(4)).lowercased()
                targetTripId = "roll_\(ts)_\(suffix)"
            }
        } else {
            targetTripId = snapshot.tripId
        }

        let existingTokenSet = shouldStartFreshProject ? Set<String>() : Set(snapshot.frames.map(\.assetToken))
        var newTokens: [String] = []
        var deduplicatedCount = 0
        var failedCount = externalFailedCount

        for (index, item) in cappedItems.enumerated() {
            if Task.isCancelled || myEpoch != importEpoch {
                return
            }
            busyMessage = "正在读取 \(index + 1)/\(cappedItems.count)…"
            do {
                let reg = try assetStore.registerStreamingImageData(
                    item.data,
                    tripId: targetTripId,
                    commitRegistryImmediately: false
                )
                if reg.deduplicated && (existingTokenSet.contains(reg.token) || newTokens.contains(reg.token)) {
                    deduplicatedCount += 1
                } else if !newTokens.contains(reg.token) && !existingTokenSet.contains(reg.token) {
                    newTokens.append(reg.token)
                } else {
                    deduplicatedCount += 1
                }
            } catch {
                failedCount += 1
            }
        }

        guard !Task.isCancelled, myEpoch == importEpoch else { return }

        if !newTokens.isEmpty {
            do {
                try assetStore.commitRegistry()
            } catch {
                statusBanner = "保存本机照片索引失败，当前作品保持不变"
                return
            }
        }

        guard !newTokens.isEmpty else {
            if deduplicatedCount > 0 && failedCount == 0 {
                statusBanner = "这 \(deduplicatedCount) 张照片已经在这组里了"
            } else {
                statusBanner = "所选的 \(cappedItems.count + externalFailedCount) 张照片都无法读取，原作品保持不变"
            }
            return
        }

        busyMessage = "正在挑出最清楚的几张…"
        let existingNonBuiltIn = shouldStartFreshProject ? [] : snapshot.frames
        let startingStop = existingNonBuiltIn.count + 1
        let analysis = await analyzer.analyzeBatch(
            assetTokens: newTokens,
            startingStopIndex: existingNonBuiltIn.isEmpty ? 1 : startingStop,
            existingFrames: existingNonBuiltIn
        )

        guard !Task.isCancelled, myEpoch == importEpoch else { return }

        // Remove any registered files that unexpectedly failed downstream decoding
        let decodedTokens = Set(analysis.frames.map(\.assetToken))
        for token in newTokens where !decodedTokens.contains(token) {
            assetStore.removeRegisteredAsset(for: token)
            failedCount += 1
        }

        // Critical invariant: if ALL imports fail to decode, keep the original work 100% intact
        guard !analysis.frames.isEmpty else {
            statusBanner = "所选的 \(cappedItems.count + externalFailedCount) 张照片都无法读取，原作品保持不变"
            return
        }

        if !shouldStartFreshProject {
            pushUndoSnapshot(kind: .importBatch, label: "撤销加照片")
        } else {
            undoStack.removeAll()
        }
        gradeUndoStack.removeAll()
        invalidateRemoteSession()
        corruptedArchiveError = nil
        corruptedArchiveURL = nil

        if shouldStartFreshProject {
            let newSnap = FolioSnapshot(
                tripId: targetTripId,
                threadId: "thread_\(targetTripId)",
                surfaceId: "surf_\(targetTripId)",
                title: "这组照片",
                narrativeAnchor: nil,
                narrativeStyle: .editorialClassic,
                publishMode: .momentsGrid,
                frames: analysis.frames,
                palette: OnDevicePhotoAnalyzer.aggregateDominantPalette(from: analysis.frames.filter { !$0.isCulled }),
                themePreference: snapshot.themePreference,
                serverBaseURL: snapshot.serverBaseURL,
                userLockedCoverToken: nil,
                frameLocalMetadata: analysis.localMetadataByToken,
                projectRevision: 1
            )
            snapshot = newSnap
            isViewingEmptyLanding = false
            isReadOnlyDemoSession = false
        } else {
            // Preserve all existing user decisions: locked cover, manual grades, culled frames, Moments & Carousel orders
            let priorMomentsOrder = snapshot.activeMomentsOrder.isEmpty
                ? snapshot.plannedMomentsCells().map(\.frame.assetToken)
                : snapshot.activeMomentsOrder
            let priorCarouselOrder = snapshot.activeCarouselOrder.isEmpty
                ? priorMomentsOrder
                : snapshot.activeCarouselOrder

            snapshot.frames.append(contentsOf: analysis.frames)
            for (token, meta) in analysis.localMetadataByToken {
                snapshot.frameLocalMetadata[token] = meta
            }
            snapshot.activeMomentsOrder = priorMomentsOrder
            snapshot.activeCarouselOrder = priorCarouselOrder
            snapshot.projectRevision &+= 1
        }

        snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: snapshot.eligibleFrames)
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()

        let decodedCount = analysis.frames.count
        let folded = analysis.duplicateCount + analysis.blurryCount + analysis.utilityCount
        var parts: [String] = ["已读好 \(decodedCount) 张"]
        if folded > 0 { parts.append("\(folded) 张放入备选") }
        if deduplicatedCount > 0 { parts.append("\(deduplicatedCount) 张重复已跳过") }
        if failedCount > 0 { parts.append("\(failedCount) 张无法读取") }
        statusBanner = parts.joined(separator: " · ")
    }

    // MARK: - Offline Patch-in-Place Relayout (Strict Protocol Transaction)

    public static func parseOfflineStyle(from prompt: String) -> NarrativeStyle? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if trimmed.contains("留白") || trimmed.contains("极简") || lowered.contains("minimal") {
            return .minimalWhitespace
        }
        if trimmed.contains("建筑") || trimmed.contains("对称") || trimmed.contains("规整") || lowered.contains("architect") {
            return .architecturalZine
        }
        if trimmed.contains("胶片") || trimmed.contains("接触") || trimmed.contains("一览") || lowered.contains("contact") {
            return .cinematicContact
        }
        if trimmed.contains("经典") || trimmed.contains("大图") || trimmed.contains("恢复") || lowered.contains("classic") {
            return .editorialClassic
        }
        return nil
    }

    @discardableResult
    public func performOfflineRelayout(prompt: String, preserveLockedCover: Bool = true) -> BatchValidationResult {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetStyle: NarrativeStyle
        if let parsed = Self.parseOfflineStyle(from: trimmed) {
            targetStyle = parsed
        } else if trimmed.isEmpty {
            targetStyle = snapshot.narrativeStyle
        } else {
            statusBanner = "本机排版支持「大图开场 / 留白 / 全部一览 / 规整对称」四种版式，请先点选样式"
            return BatchValidationResult(committed: false, errors: ["UNRECOGNIZED_OFFLINE_STYLE"], appliedEventCount: 0)
        }

        let whitespaceScale: Double = switch targetStyle {
        case .minimalWhitespace: 1.6
        case .architecturalZine: 1.35
        case .cinematicContact: 1.0
        case .editorialClassic: 1.0
        }

        let eligible = snapshot.eligibleFrames
        let resolvedCoverToken: String? = {
            if let pinned = snapshot.userLockedCoverToken,
               eligible.contains(where: { $0.assetToken == pinned })
            {
                return pinned
            }
            if let current = snapshot.coverAssetToken,
               eligible.contains(where: { $0.assetToken == current })
            {
                return current
            }
            return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: snapshot.frameLocalMetadata)?.assetToken
                ?? eligible.first?.assetToken
        }()
        guard let coverToken = resolvedCoverToken else {
            return triggerRollback(errors: ["NO_ELIGIBLE_FRAMES"], title: "没有可排版的照片")
        }
        let previousCover = snapshot.coverAssetToken
        let coverFrame = snapshot.frames.first(where: { $0.assetToken == coverToken })
        let isLocked = preserveLockedCover ? snapshot.isCoverLocked : false
        let preservedGrade = coverFrame?.manualGrade
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let isDemo = snapshot.isBuiltInDemo
        let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeAnchor = (anchor?.isEmpty == false) ? anchor : nil
        let chapters = isDemo ? [] : snapshot.realTimeChapters()

        let countLabel = isDemo ? "示例 · \(eligible.count) 张" : "精选 · \(eligible.count) 张"
        let defaultUserTitle: String = {
            if let firstChapter = chapters.first {
                return "\(firstChapter.title) · \(eligible.count) 张精选"
            }
            return "这组照片"
        }()

        let heroTitle: String
        let heroSub: String = ""
        let issueLabel: String = countLabel

        switch targetStyle {
        case .minimalWhitespace:
            heroTitle = activeAnchor ?? (isDemo ? "午后杉木与斜阳" : defaultUserTitle)
        case .architecturalZine:
            heroTitle = activeAnchor ?? (isDemo ? "光影与几何" : defaultUserTitle)
        case .cinematicContact:
            heroTitle = activeAnchor ?? (isDemo ? "午后杉木与斜阳" : defaultUserTitle)
        case .editorialClassic:
            heroTitle = activeAnchor ?? (isDemo ? "午后杉木与斜阳" : defaultUserTitle)
        }

        let secondary = eligible.filter { $0.assetToken != coverToken }
        let splitItems: [JSONValue] = secondary.map { f in
            var captionParts: [String] = []
            if let localCap = f.localCaption, !localCap.isEmpty {
                captionParts.append(localCap)
            } else if isDemo {
                if f.assetToken == BuiltInFixtures.archToken {
                    captionParts.append("清水混凝土切开冷蓝天空。")
                } else if f.assetToken == BuiltInFixtures.coffeeToken {
                    captionParts.append("斜阳落进手冲杯沿。")
                } else {
                    captionParts.append(f.sceneCategory.displayName)
                }
            } else {
                captionParts.append(f.sceneCategory.displayName)
                if let timeText = FrameLocalMetadata.displayTimeText(
                    for: f,
                    metadata: snapshot.frameLocalMetadata[f.assetToken],
                    isBuiltInDemo: false
                ) {
                    captionParts.append(timeText)
                }
            }
            return .object([
                "assetToken": .string(f.assetToken),
                "caption": .string(captionParts.joined(separator: " · ")),
            ])
        }

        var children: [JSONValue] = []
        var components: [JSONValue] = []

        if targetStyle == .minimalWhitespace {
            children = [
                .string("palette_strip"),
                .string("divider_minimal"),
                .string("note_opening"),
                .string("split_midday"),
                .string("filmstrip_sequence"),
                .string("grade_strategy_card"),
            ]
            let openingLabel = isDemo ? "清晨到夜色" : (chapters.first?.title ?? "这组精选")
            let openingTime = isDemo ? "07:30-20:30" : (chapters.first?.timeRangeText ?? "")
            components.append(.object([
                "id": .string("divider_minimal"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string(openingLabel),
                        "chapterIndex": .int(1),
                        "timeBucket": .string(openingTime),
                        "style": .string("spacious"),
                        "whitespaceScale": .double(whitespaceScale),
                    ]),
                ]),
            ]))
            components.append(.object([
                "id": .string("note_opening"),
                "component": .object([
                    "EditorialNote": .object([
                        "kicker": .string(""),
                        "headline": .string("留白即呼吸"),
                        "body": .string(
                            isDemo
                                ? "收起多余文字、放大四周留白，让石板巷、清水墙与夜灯各自安静呈现。"
                                : "放大页边距，减少多余装饰，让每一张照片的光线与构图成为主角。"
                        ),
                        "tone": .string("minimal"),
                        "align": .string("center"),
                    ]),
                ]),
            ]))
        } else if targetStyle == .cinematicContact {
            children = [
                .string("palette_strip"),
                .string("filmstrip_sequence"),
                .string("split_midday"),
                .string("grade_strategy_card"),
            ]
        } else {
            children = [
                .string("palette_strip"),
                .string("split_midday"),
                .string("divider_night"),
                .string("filmstrip_sequence"),
                .string("grade_strategy_card"),
            ]
            let secondChapter = chapters.count >= 2 ? chapters[1] : chapters.first
            let dividerLabel = isDemo ? "雨后夜色" : (secondChapter?.title ?? "精选细节")
            let dividerTime = isDemo ? "19:45-21:00" : (secondChapter?.timeRangeText ?? "")
            components.append(.object([
                "id": .string("divider_night"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string(dividerLabel),
                        "chapterIndex": .int(2),
                        "timeBucket": .string(dividerTime),
                        "style": .string("hairline"),
                    ]),
                ]),
            ]))
        }

        components.insert(.object([
            "id": .string("folio_root"),
            "component": .object([
                "HeroSpread": .object([
                    "title": .string(heroTitle),
                    "subtitle": .string(heroSub),
                    "issueLabel": .string(issueLabel),
                    "assetToken": .string(coverToken),
                    "aspectRatio": .double(coverFrame?.aspectRatio ?? 0.75),
                    "locked": .bool(isLocked),
                    "gradeBindingPath": .string("/frames/0/manualGrade"),
                    "layoutDensity": .string(targetStyle.rawValue),
                    "children": .array(children),
                ]),
            ]),
        ]), at: 0)

        components.append(.object([
            "id": .string("palette_strip"),
            "component": .object([
                "PaletteStrip": .object([
                    "title": .string("这组配色"),
                    "palettePath": .string("/palette"),
                    "showHexLabels": .bool(targetStyle == .architecturalZine),
                ]),
            ]),
        ]))

        let splitCaption: String = {
            if isDemo {
                return targetStyle == .minimalWhitespace
                    ? "大留白装裱，让混凝土与斜阳各自呼吸。"
                    : "斜阳落进手冲杯沿。"
            }
            return secondary.dropFirst().first?.localCaption ?? ""
        }()

        components.append(.object([
            "id": .string("split_midday"),
            "component": .object([
                "SplitSpread": .object([
                    "layout": .string(targetStyle == .minimalWhitespace ? "minimal_framed" : "asymmetric_60_40"),
                    "title": .string(isDemo ? "光影对位" : "画面呼应"),
                    "caption": .string(splitCaption),
                    "ratio": .string(targetStyle == .minimalWhitespace ? "1:1" : "3:2"),
                    "spacing": .int(targetStyle == .minimalWhitespace ? 20 : 12),
                    "whitespaceScale": .double(whitespaceScale),
                    "items": .array(splitItems),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("filmstrip_sequence"),
            "component": .object([
                "FilmStrip": .object([
                    "title": .string("全部照片"),
                    "itemsPath": .string("/frames"),
                    "showExposureBadges": .bool(targetStyle != .minimalWhitespace),
                    "highlightLocked": .bool(true),
                    "maxVisible": .int(12),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("grade_strategy_card"),
            "component": .object([
                "GradeStrategyCard": .object([
                    "title": .string("统一颜色"),
                    "strategyPath": .string("/gradeStrategy"),
                    "actionId": .string("grade_strategy"),
                    "showExcludedReasons": .bool(true),
                ]),
            ]),
        ]))

        var layoutMeta: [String: JSONValue] = [
            "narrativeStyle": .string(targetStyle.rawValue),
            "whitespaceScale": .double(whitespaceScale),
            "preservedCoverToken": .string(coverToken),
        ]
        if let preservedGrade, let encodedGrade = try? JSONValue.fromEncodable(preservedGrade) {
            layoutMeta["preservedManualGrade"] = encodedGrade
        }

        let runId = "run_relayout_\(nowMs % 100_000)"
        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: runId),
            AgUiEvent(
                type: "STATE_DELTA",
                seq: 2,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: runId,
                delta: .array([
                    .object(["op": .string("replace"), "path": .string("/narrativeStyle"), "value": .string(targetStyle.rawValue)]),
                    .object(["op": .string("add"), "path": .string("/whitespaceScale"), "value": .double(whitespaceScale)]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 3,
                timestamp: nowMs + 80,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateDataModel": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "path": .string("/layoutMeta"),
                        "op": .string("replace"),
                        "value": .object(layoutMeta),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 4,
                timestamp: nowMs + 120,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateComponents": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "components": .array(components),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 5, timestamp: nowMs + 160, threadId: snapshot.threadId, runId: runId),
        ]

        let result = applyEventBatchAtomically(events, recordUndo: true, persistAfter: true)
        if result.committed {
            let coverUnchanged = previousCover == snapshot.coverAssetToken
            statusBanner = coverUnchanged
                ? "已切换为「\(targetStyle.displayName)」· 封面未变"
                : "已切换为「\(targetStyle.displayName)」"
        }
        return result
    }

    // MARK: - Chaos Security Self-Tests (Isolated & Non-Destructive)

    /// Runs a single chaos case against this store without ever mutating lock state if the live cover is unlocked.
    @discardableResult
    public func runChaosSelfTest(_ testCase: BuiltInFixtures.ChaosCase) -> BatchValidationResult {
        if testCase == .privacyBase64AndGpsLeak {
            let report = PrivacyFirewall.inspectJSONValue(BuiltInFixtures.maliciousPrivacyJSON())
            return triggerRollback(
                errors: report.violations,
                title: "这次改动已拦下"
            )
        }

        let coverToken = snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
        if testCase == .overwriteLockedCover && !snapshot.isCoverLocked {
            // Do not mutate user's live unlock state; verify against an isolated sample store instead.
            let isolatedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroChaosSingle-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("snapshot.json")
            let isolated = SurfaceStore(storageURL: isolatedURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: true)
            let chaosEvents = BuiltInFixtures.chaosEvents(
                for: testCase,
                surfaceId: isolated.snapshot.surfaceId,
                lockedCoverToken: isolated.snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
            )
            let res = isolated.applyEventBatchAtomically(chaosEvents, recordUndo: false, persistAfter: false)
            try? FileManager.default.removeItem(at: isolatedURL.deletingLastPathComponent())
            if !res.committed {
                return triggerRollback(errors: res.errors, title: "这次改动已拦下")
            }
            return res
        }

        let chaosEvents = BuiltInFixtures.chaosEvents(
            for: testCase,
            surfaceId: snapshot.surfaceId,
            lockedCoverToken: coverToken
        )
        return applyEventBatchAtomically(chaosEvents, recordUndo: false, persistAfter: false)
    }

    /// Runs all 5 ChaosCase tests against fresh isolated sample stores so the user's live store, lock state,
    /// disk snapshot, and undo stack are never touched.
    public func runIsolatedChaosSuite() -> [ChaosSelfTestItemResult] {
        var results: [ChaosSelfTestItemResult] = []
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroChaosSuite-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        for testCase in BuiltInFixtures.ChaosCase.allCases {
            let caseURL = tempRoot
                .appendingPathComponent(testCase.rawValue, isDirectory: true)
                .appendingPathComponent("folio-snapshot.json")
            let sandbox = SurfaceStore(storageURL: caseURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: true)
            let before = sandbox.snapshot

            if testCase == .privacyBase64AndGpsLeak {
                let report = PrivacyFirewall.inspectJSONValue(BuiltInFixtures.maliciousPrivacyJSON())
                let hasPrefix = report.violations.contains(where: { $0.hasPrefix(testCase.expectedErrorPrefix) })
                let preserved = sandbox.snapshot == before
                let passed = !report.isAllowed && hasPrefix && preserved
                results.append(ChaosSelfTestItemResult(
                    testCase: testCase,
                    passed: passed,
                    primaryErrorCode: report.violations.first,
                    snapshotPreserved: preserved,
                    detail: passed ? "已拦截原图与经纬度偷渡" : "自测未通过：安全校验未返回预期结果"
                ))
            } else {
                let lockedToken = sandbox.snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
                let events = BuiltInFixtures.chaosEvents(
                    for: testCase,
                    surfaceId: sandbox.snapshot.surfaceId,
                    lockedCoverToken: lockedToken
                )
                let res = sandbox.applyEventBatchAtomically(events, recordUndo: false, persistAfter: false)
                let hasPrefix = res.errors.contains(where: { $0.hasPrefix(testCase.expectedErrorPrefix) })
                let preserved = sandbox.snapshot == before
                let passed = !res.committed && res.appliedEventCount == 0 && hasPrefix && preserved
                results.append(ChaosSelfTestItemResult(
                    testCase: testCase,
                    passed: passed,
                    primaryErrorCode: res.errors.first,
                    snapshotPreserved: preserved,
                    detail: passed ? "已拦截并保持样片原样" : "自测异常：committed=\(res.committed), applied=\(res.appliedEventCount)"
                ))
            }
        }
        return results
    }

    // MARK: - Theme, Anchor & Honest Outbound Consent State

    public func setThemePreference(_ pref: FolioThemePreference) {
        snapshot.themePreference = pref
        persistToDisk()
    }

    public func setPublishMode(_ mode: PublishMode) {
        guard snapshot.publishMode != mode else { return }
        snapshot.publishMode = mode
        persistToDisk()
    }

    public func setCoverAsset(assetToken: String) {
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken && !$0.isCulled }) else { return }
        pushUndoSnapshot(kind: .relayout, label: "撤回更换封面")
        var updated = snapshot
        // Unlock previous cover role entry if different
        if let prevCover = updated.coverAssetToken, prevCover != assetToken {
            if let prevIdx = updated.frames.firstIndex(where: { $0.assetToken == prevCover }) {
                updated.frames[prevIdx].locked = false
            }
            updated.lockedAssets.removeValue(forKey: prevCover)
        }
        updated.frames[idx].locked = true
        updated.userLockedCoverToken = assetToken
        updated.lockedAssets[assetToken] = LockedAssetRecord(
            locked: true,
            role: "cover",
            manualGrade: updated.frames[idx].manualGrade
        )
        if let root = updated.components[updated.rootComponentId], root.componentName == "HeroSpread" {
            var props = root.props
            props["assetToken"] = .string(assetToken)
            props["aspectRatio"] = .double(updated.frames[idx].aspectRatio)
            props["locked"] = .bool(true)
            updated.components[updated.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
        }
        // Keep persisted Moments & Carousel orders synchronized with newly pinned cover
        if !updated.activeMomentsOrder.isEmpty {
            if let existingPos = updated.activeMomentsOrder.firstIndex(of: assetToken) {
                let targetIdx = MomentsGridLayoutSpec.heroSlotIndex(for: updated.activeMomentsOrder.count)
                if existingPos != targetIdx && targetIdx < updated.activeMomentsOrder.count {
                    updated.activeMomentsOrder.swapAt(existingPos, targetIdx)
                }
            }
        }
        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
        statusBanner = updated.plannedMomentsCells().count >= 9 ? "已设为主图，九宫格居中显示" : "已设为主图"
    }

    /// Sets or clears the optional 3-second thematic anchor (≤ 64 chars) after PrivacyFirewall PII/GPS/Base64 auditing.
    @discardableResult
    public func setNarrativeAnchor(_ rawAnchor: String?) -> [String] {
        let trimmed = rawAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            snapshot.narrativeAnchor = nil
            snapshot.projectRevision &+= 1
            invalidateSessionConsent()
            refreshAuditReport()
            persistToDisk()
            statusBanner = "已清除主题"
            return []
        }

        let violations = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "narrativeAnchor", maxLength: 64)
        if !violations.isEmpty {
            _ = triggerRollback(
                errors: violations,
                title: "主题包含敏感信息，已拦下"
            )
            return violations
        }

        snapshot.narrativeAnchor = trimmed
        if let root = snapshot.components[snapshot.rootComponentId],
           root.componentName == "HeroSpread"
        {
            var props = root.props
            props["title"] = .string(trimmed)
            snapshot.components[snapshot.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
            snapshot.title = trimmed
        }
        snapshot.projectRevision &+= 1
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已更新主题「\(trimmed)」"
        return []
    }

    public func setUserConfirmedAudit(_ confirmed: Bool) {
        snapshot.userConfirmedAudit = confirmed
        if !confirmed {
            activeConsentGrant = nil
        }
        refreshAuditReport()
        persistToDisk()
    }

    public func setIncludeAmbientKeywordsInRemote(_ enabled: Bool) {
        guard includeAmbientKeywordsInRemote != enabled else { return }
        includeAmbientKeywordsInRemote = enabled
        invalidateSessionConsent()
        refreshAuditReport()
    }

    public func setServerBaseURL(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != snapshot.serverBaseURL else { return }
        snapshot.serverBaseURL = trimmed
        invalidateRemoteSession()
        persistToDisk()
    }

    public func setServerConnected(_ connected: Bool) {
        serverConnected = connected
        if !connected {
            verifiedRemoteRunId = nil
            verifiedRemoteHost = nil
        }
    }

    public func setOutboundState(_ state: OutboundTransmissionState) {
        outboundState = state
    }

    public func markVerifiedRemoteSession(runId: String?, host: String) {
        verifiedRemoteRunId = runId
        verifiedRemoteHost = host
    }

    public func invalidateRemoteSession() {
        serverConnected = false
        verifiedRemoteRunId = nil
        verifiedRemoteHost = nil
        activeConsentGrant = nil
        outboundState = .localPreflight
    }

    /// Issues a single-use cryptographic ConsentGrant bound to the exact JSON bytes of the current outbound payload.
    @discardableResult
    public func grantSessionConsent(editorialGoal: String?, actionId: String = "curate_stream") -> ConsentGrant? {
        snapshot.userConfirmedAudit = true
        let payload = buildOutboundPrivacyPayload(editorialGoal: editorialGoal, confirmedOverride: true)
        let (wireData, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        guard report.isAllowed, let wireData else {
            activeConsentGrant = nil
            refreshAuditReport()
            return nil
        }
        let grant = PrivacyFirewall.issueConsentGrant(
            host: normalizedServerHost,
            actionId: actionId,
            wireData: wireData,
            frameCount: payload.frames.count
        )
        activeConsentGrant = grant
        refreshAuditReport()
        return grant
    }

    public func revokeSessionConsent() {
        activeConsentGrant = nil
        outboundState = .localPreflight
    }

    public func hasValidSessionConsent(editorialGoal: String?, actionId: String = "curate_stream") -> Bool {
        guard let grant = activeConsentGrant else { return false }
        let payload = buildOutboundPrivacyPayload(editorialGoal: editorialGoal, confirmedOverride: true)
        let (wireData, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        guard report.isAllowed, let wireData else { return false }
        return PrivacyFirewall.verifyConsentGrant(
            grant,
            host: normalizedServerHost,
            actionId: actionId,
            wireData: wireData
        ).isEmpty
    }

    public var hasActiveVerifiedRemoteSessionForCurrentHost: Bool {
        guard let runId = verifiedRemoteRunId, !runId.isEmpty,
              let host = verifiedRemoteHost,
              host == normalizedServerHost
        else { return false }
        return true
    }

    public var normalizedServerHost: String {
        AgUiClient.normalizedHost(from: snapshot.serverBaseURL)
    }

    public func setStatusBanner(_ text: String?) {
        statusBanner = text
    }

    /// Builds the outbound zero-raw-image payload.
    /// Defaults: ONLY active non-culled frames (never exceeding 60 via auto-splitting) and NO OCR ambientKeywords unless explicitly opted in.
    public func buildOutboundPrivacyPayload(
        editorialGoal: String? = nil,
        confirmedOverride: Bool? = nil,
        eligibleOnly: Bool = true,
        includeAmbientKeywords: Bool? = nil
    ) -> OutboundPrivacyPayload {
        let includeOCR = includeAmbientKeywords ?? includeAmbientKeywordsInRemote
        let baseFrames = eligibleOnly ? snapshot.eligibleFrames : snapshot.frames
        let sanitizedFrames: [SemanticFrame] = baseFrames.map { frame in
            var copy = frame
            if !includeOCR {
                copy.ambientKeywords = nil
            }
            return copy
        }
        return OutboundPrivacyPayload(
            tripId: snapshot.tripId,
            userConfirmedAudit: confirmedOverride ?? snapshot.userConfirmedAudit,
            editorialGoal: editorialGoal ?? "以克制留白杂志感编排这组照片，并保留已钉住的封面与手动调色",
            narrativeAnchor: snapshot.narrativeAnchor,
            narrativeStyle: snapshot.narrativeStyle,
            frames: sanitizedFrames
        )
    }

    // MARK: - Helpers

    private func invalidateSessionConsent() {
        activeConsentGrant = nil
        if case .serverConfirmed = outboundState {
            outboundState = .localPreflight
        }
    }

    private func invalidateGradeUndoIfTargetMutated(_ assetToken: String) {
        if let last = gradeUndoStack.last,
           last.undoSnapshot.affectedTokens.contains(assetToken)
        {
            gradeUndoStack.removeAll()
        }
    }

    private func pushUndoSnapshot(kind: UndoActionKind, label: String) {
        undoStack.append(UndoEntry(snapshot: snapshot, kind: kind, label: label))
        if undoStack.count > 12 {
            undoStack.removeFirst()
        }
    }

    private func rebuildEditorialSurfaceFromFrames(narrativeStyle: NarrativeStyle) {
        let eligible = snapshot.eligibleFrames
        let hero: SemanticFrame? = {
            if let pinned = snapshot.userLockedCoverToken,
               let matched = eligible.first(where: { $0.assetToken == pinned })
            {
                return matched
            }
            if let current = snapshot.coverAssetToken,
               let matched = eligible.first(where: { $0.assetToken == current && $0.locked })
            {
                return matched
            }
            return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: snapshot.frameLocalMetadata)
                ?? eligible.first
        }()
        guard let hero else {
            snapshot.components = [:]
            snapshot.gradeStrategy = nil
            snapshot.palette = []
            refreshAuditReport()
            return
        }
        snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: eligible)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let isDemo = snapshot.isBuiltInDemo
        let chapters = isDemo ? [] : snapshot.realTimeChapters()

        let secondary = eligible.filter { $0.assetToken != hero.assetToken }
        let splitItems: [JSONValue] = secondary.map { f in
            let cap: String
            if let localCap = f.localCaption, !localCap.isEmpty {
                cap = localCap
            } else if isDemo && f.assetToken == BuiltInFixtures.coffeeToken {
                cap = "斜阳落进手冲杯沿。"
            } else if let timeText = FrameLocalMetadata.displayTimeText(
                for: f,
                metadata: snapshot.frameLocalMetadata[f.assetToken],
                isBuiltInDemo: isDemo
            ) {
                cap = "\(f.sceneCategory.displayName) · \(timeText)"
            } else {
                cap = f.sceneCategory.displayName
            }
            return .object([
                "assetToken": .string(f.assetToken),
                "caption": .string(cap),
            ])
        }

        let defaultUserTitle = chapters.first.map { "\($0.title) · \(eligible.count) 张精选" } ?? "这组照片"
        let defaultTitle = snapshot.narrativeAnchor ?? (isDemo ? "午后杉木与斜阳" : defaultUserTitle)
        let countLabel = isDemo ? "示例 · \(eligible.count) 张" : "精选 · \(eligible.count) 张"

        var children: [JSONValue] = [
            .string("palette_strip"),
            .string("split_midday"),
        ]
        var components: [JSONValue] = [
            .object([
                "id": .string("folio_root"),
                "component": .object([
                    "HeroSpread": .object([
                        "title": .string(defaultTitle),
                        "subtitle": .string(""),
                        "issueLabel": .string(countLabel),
                        "assetToken": .string(hero.assetToken),
                        "aspectRatio": .double(hero.aspectRatio),
                        "locked": .bool(hero.locked),
                        "gradeBindingPath": .string("/frames/0/manualGrade"),
                        "layoutDensity": .string(narrativeStyle.rawValue),
                        "children": .array([]),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("palette_strip"),
                "component": .object([
                    "PaletteStrip": .object([
                        "title": .string("这组配色"),
                        "palettePath": .string("/palette"),
                        "showHexLabels": .bool(false),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("split_midday"),
                "component": .object([
                    "SplitSpread": .object([
                        "layout": .string("asymmetric_60_40"),
                        "title": .string("画面呼应"),
                        "caption": .string(isDemo ? "斜阳落进手冲杯沿。" : (secondary.dropFirst().first?.localCaption ?? "")),
                        "ratio": .string("3:2"),
                        "spacing": .int(12),
                        "items": .array(splitItems),
                    ]),
                ]),
            ]),
        ]

        // Add real EXIF chapter divider when >= 2 time chapters are detected
        if !isDemo && chapters.count >= 2 {
            let second = chapters[1]
            children.append(.string("divider_chapter_2"))
            components.append(.object([
                "id": .string("divider_chapter_2"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string(second.title),
                        "chapterIndex": .int(2),
                        "timeBucket": .string(second.timeRangeText ?? ""),
                        "style": .string("hairline"),
                    ]),
                ]),
            ]))
        }

        children.append(contentsOf: [.string("filmstrip_sequence"), .string("grade_strategy_card")])

        // Update root children array
        if var rootObj = components[0].objectValue,
           var compObj = rootObj["component"]?.objectValue,
           var heroProps = compObj["HeroSpread"]?.objectValue
        {
            heroProps["children"] = .array(children)
            compObj["HeroSpread"] = .object(heroProps)
            rootObj["component"] = .object(compObj)
            components[0] = .object(rootObj)
        }

        components.append(contentsOf: [
            .object([
                "id": .string("filmstrip_sequence"),
                "component": .object([
                    "FilmStrip": .object([
                        "title": .string("全部照片"),
                        "itemsPath": .string("/frames"),
                        "showExposureBadges": .bool(true),
                        "highlightLocked": .bool(true),
                        "maxVisible": .int(12),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("grade_strategy_card"),
                "component": .object([
                    "GradeStrategyCard": .object([
                        "title": .string("统一颜色"),
                        "strategyPath": .string("/gradeStrategy"),
                        "actionId": .string("grade_strategy"),
                        "showExcludedReasons": .bool(true),
                    ]),
                ]),
            ]),
        ])

        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: "run_local_rebuild"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: nowMs + 20,
                threadId: snapshot.threadId,
                runId: "run_local_rebuild",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "createSurface": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "catalogId": .string(CatalogRegistry.catalogId),
                        "rootComponentId": .string("folio_root"),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 3,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: "run_local_rebuild",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateComponents": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "components": .array(components),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 4, timestamp: nowMs + 60, threadId: snapshot.threadId, runId: "run_local_rebuild"),
        ]

        _ = applyEventBatchAtomically(events, recordUndo: false, persistAfter: false)
        recomputeGradeStrategy(referenceToken: hero.assetToken)
        refreshAuditReport()
    }

    private func refreshAuditReport() {
        lastAuditReport = Self.buildAuditReport(for: snapshot)
    }

    private static func buildAuditReport(for snap: FolioSnapshot) -> PrivacyAuditReport {
        let eligible = snap.eligibleFrames
        let payload = OutboundPrivacyPayload(
            tripId: snap.tripId,
            userConfirmedAudit: snap.userConfirmedAudit,
            editorialGoal: "以克制留白杂志感编排这组照片，并保留已钉住的封面与手动调色",
            narrativeAnchor: snap.narrativeAnchor,
            narrativeStyle: snap.narrativeStyle,
            frames: eligible.map { frame in
                var copy = frame
                copy.ambientKeywords = nil
                return copy
            }
        )
        return PrivacyFirewall.inspectOutboundPayload(payload)
    }

    private static func humanReadableReason(for code: String) -> String {
        if code.hasPrefix("HOST_CHROME_FORBIDDEN_IN_CATALOG") {
            return "检测到企图接管调色或隐私面板，已自动拦下"
        }
        if code.hasPrefix("UNKNOWN_A2UI_COMPONENT") {
            return "检测到未允许的版面元素，已拒绝显示"
        }
        if code.hasPrefix("SEQ_GAP_DETECTED") || code.hasPrefix("NON_MONOTONIC_SEQ") {
            return "检测到更新顺序不连续，已中止本次改动"
        }
        if code.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") {
            return "已保护你钉住的照片和调色，未允许覆盖"
        }
        if code.hasPrefix("FORBIDDEN_IMAGE_OR_RAW_CONTENT") || code.hasPrefix("FORBIDDEN_GPS_COORDINATES") {
            return "检测到包含原图数据或精确位置，已在手机端拦下"
        }
        if code.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") {
            return "检测到手机号、邮箱、证件号或链接等敏感信息，已拦下"
        }
        if code.hasPrefix("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN") {
            return "检测到违规的整包回传请求，已拦下"
        }
        return "检测到不符合安全规则的更新：\(code)"
    }
}
