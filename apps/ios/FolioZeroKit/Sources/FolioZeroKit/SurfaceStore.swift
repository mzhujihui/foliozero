import CoreGraphics
import Foundation

// MARK: - Appearance & Fallback Error Models

public enum FolioThemePreference: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark

    public var label: String {
        switch self {
        case .dark: return fzL("common.theme.dark")
        case .light: return fzL("common.theme.light")
        case .system: return fzL("common.theme.system")
        }
    }
}

public enum UndoActionKind: String, Sendable, Equatable {
    case relayout
    case framing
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
        case .relayout: return fzL("undo.relayout")
        case .framing: return fzL("undo.framing")
        case .lock: return fzL("undo.lock")
        case .cull: return fzL("undo.cull")
        case .restore: return fzL("undo.restore")
        case .swap: return fzL("undo.swap")
        case .reorder: return fzL("undo.reorder")
        case .groupGrade: return fzL("undo.group_grade")
        case .singleGrade: return fzL("undo.single_grade")
        case .importBatch: return fzL("undo.import")
        case .reset: return fzL("undo.reset")
        }
    }
}


/// Local-First A2UI Surface Store with Atomic Patch-in-Place Transactions,
/// Locked Cover Protection, Single-Step Undo, and Disk Persistence.
@MainActor
public final class SurfaceStore: ObservableObject {
    public static let maxBatchImportCount = 100

    @Published public internal(set) var snapshot: FolioSnapshot
    @Published public internal(set) var fallbackAlert: FallbackErrorAlert?
    @Published public internal(set) var lastAuditReport: PrivacyAuditReport
    @Published public internal(set) var isBusy: Bool = false
    @Published public internal(set) var busyMessage: String?
    @Published public internal(set) var streamingImportPreview: StreamingImportPreviewState?
    /// Transient 384px first-frame preview carried across the instant streaming import finishes,
    /// enabling a seamless 0.5s developing first-frame -> HD cross-dissolve on the stage without blank flashes.
    @Published public internal(set) var latestImportedPreviewSeed: CGImage?
    @Published public internal(set) var statusBanner: String?
    @Published public internal(set) var serverConnected: Bool = false
    /// Session-scoped record of actual remote sanitized-summary transmission (never cleared by local edits/grading).
    @Published public internal(set) var sessionRemoteTransmissionHistory: SessionRemoteTransmissionRecord? = nil
    @Published public internal(set) var outboundState: OutboundTransmissionState = .localPreflight {
        didSet {
            switch outboundState {
            case .serverConfirmed(let host, let sentBytes, let frameCount, let at):
                sessionRemoteTransmissionHistory = SessionRemoteTransmissionRecord(
                    host: host,
                    sentBytes: sentBytes,
                    frameCount: frameCount,
                    confirmedDelivery: true,
                    recordedAt: at
                )
            case .unconfirmedTimeout(let host, _):
                if sessionRemoteTransmissionHistory == nil {
                    sessionRemoteTransmissionHistory = SessionRemoteTransmissionRecord(
                        host: host,
                        sentBytes: nil,
                        frameCount: nil,
                        confirmedDelivery: false,
                        recordedAt: Date()
                    )
                }
            case .localPreflight, .blocked, .healthCheckUnreachable, .sending:
                break
            }
        }
    }
    @Published public internal(set) var verifiedRemoteRunId: String?
    @Published public internal(set) var verifiedRemoteHost: String?
    @Published public internal(set) var mutationGeneration: Int = 0
    /// Monotonic archive/project navigation & mutation counter.
    public internal(set) var archiveMutationGeneration: UInt64 = 0
    /// Monotonic counter bumped ONLY when asset references may be added/overwritten (persist/import),
    /// NOT on read-only project switching so deleting the active project still reclaims its orphan assets.
    public internal(set) var assetReferenceMutationGeneration: UInt64 = 0
    /// Candidate orphan tokens queued by recent deletions (drained immediately if all user projects are deleted).
    internal var pendingOrphanCandidateTokens: Set<String> = []
    /// Project IDs currently queued for background directory removal so consecutive deletes don't see them as surviving.
    internal var deletingProjectIdsInFlight: Set<String> = []
    /// Test-only synchronization hook invoked on the legacy orphan cleanup background queue right before scanning disk.
    internal var onBeforeLegacyOrphanDiskScanForTesting: (@Sendable () -> Void)? = nil

    func bumpArchiveMutationGeneration() {
        archiveMutationGeneration &+= 1
    }

    func bumpAssetReferenceMutationGeneration() {
        assetReferenceMutationGeneration &+= 1
    }

    // Wave 2: Multi-project, Safe Draft, Read-Only Demo, Style Memory, Anti-Duplicate Save
    @Published public internal(set) var projectSummaries: [FolioProjectSummary] = []
    /// Authoritative rendered multi-page deck counts keyed by projectId (shared by Top Bar, Export Copy, and Gallery Wall).
    @Published public internal(set) var resolvedDeckPageCountByProject: [String: Int] = [:]
    /// Identity-bound deck page counts (`projectId` -> `(layoutIdentity, pageCount)`) preventing stale counts after edits/switches.
    var resolvedDeckPageIdentityByProject: [String: String] = [:]
    @Published public internal(set) var isViewingEmptyLanding: Bool = false
    /// Phase 2B: Both returning users (with saved works) and fresh users land on the Gallery Wall Home on cold launch.
    @Published public internal(set) var isViewingGalleryWall: Bool = false
    @Published public internal(set) var isReadOnlyDemoSession: Bool = false
    @Published public internal(set) var activeDemoShowcaseKind: BuiltInFixtures.DemoShowcaseKind = .kyotoFullWalk
    @Published public internal(set) var corruptedArchiveError: String?
    @Published public internal(set) var corruptedArchiveURL: URL?
    @Published public internal(set) var lastSavedExport: SavedExportRecord?
    /// Tracks PhotoKit commit idempotency keyed by ExportBindingKey so cancellation or timeout after submission
    /// can never silently double-write Photos unless the user explicitly triggers "再存一份".
    public internal(set) var photosCommitStateByBinding: [ExportBindingKey: PhotosLibraryCommitState] = [:]
    /// Per-save-request idempotency ledger covering explicit "再存一份" and reveal-video saves across timeout/retry.
    public internal(set) var photosCommitStateByRequestID: [UUID: PhotosSaveRequestCommitState] = [:]
    /// Monotonic version bumped whenever the PhotoKit commit ledger changes so preview stages reconcile late settlements immediately.
    @Published public internal(set) var photosCommitLedgerVersion: UInt64 = 0
    // Batch 0 Anti-Cross-Contamination Export Session State (strictly separated from lastSavedExport)
    @Published public internal(set) var isExportBusy: Bool = false
    @Published public internal(set) var activeExportTaskID: UUID?
    @Published public internal(set) var activeSaveRequestID: UUID?
    @Published public internal(set) var activeExportAction: ExportActionKind?
    @Published public internal(set) var lastFailedExportAction: ExportActionKind?
    @Published public internal(set) var lastFailedSaveRequestID: UUID?
    @Published public internal(set) var activeGalleryQuickShareRequest: GalleryQuickShareRequest?
    @Published public internal(set) var pendingShareBundle: RenderedExportBundle?
    @Published public internal(set) var exportFailureMessage: String?
    @Published public internal(set) var exportPermissionDenied: Bool = false
    @Published public internal(set) var exportPermissionRestrictedMessage: String?
    @Published public internal(set) var savedSceneStylePreferences: [String: String] = [:] // SceneCategory.rawValue -> DarkroomPreset.rawValue
    @Published public internal(set) var savedFavoriteFilmSetting: SavedFavoriteFilmSetting?
    @Published public internal(set) var previousFavoriteFilmSettingForUndo: SavedFavoriteFilmSetting?
    @Published public internal(set) var activeConsentGrant: ConsentGrant?
    @Published public internal(set) var includeAmbientKeywordsInRemote: Bool = false

    var projectIdBeforeDemo: String?
    var wasEmptyLandingBeforeDemo: Bool = false
    /// Optional synchronous hook invoked right before `switchToProject` mutates `snapshot` so pending debounced UI edits flush into the outgoing project.
    public var pendingDialFlushHandler: (() -> Void)?

    struct UndoEntry {
        let snapshot: FolioSnapshot
        let kind: UndoActionKind
        let label: String
    }

    struct GradeSyncRecord {
        let undoSnapshot: GradeUndoSnapshot
        let previousMonochrome: [String: Bool]
        let tripId: String
    }

    var undoStack: [UndoEntry] = []
    var gradeUndoStack: [GradeSyncRecord] = []
    var importEpoch: UInt64 = 0
    var activeImportTask: Task<Void, Never>?
    var lastImportTask: Task<Void, Never>?
    var lastImportTaskEpoch: UInt64 = 0
    var pendingImportCleanupTask: Task<Void, Never>?
    var activeImportReferencedTokensByEpoch: [UInt64: Set<String>] = [:]
    let baseDirectory: URL
    let storageURL: URL
    let projectsIndexURL: URL
    let foliosDirectoryURL: URL
    let stylePreferencesURL: URL
    let favoriteFilmSettingURL: URL
    let assetStore: LocalAssetStore
    let registrationWriter: StreamingRegistrationWriter
    let analyzer: OnDevicePhotoAnalyzer

    public var currentImportEpoch: UInt64 { importEpoch }
    public static let maxConcurrentImportItems = 2
    public static let maxRetainedPreviewImages = 9

    /// Unified single undo stack exposed to the consumer UI (replaces conflicting layout vs grade undo stacks).
    public var canUndo: Bool { !undoStack.isEmpty }
    public var lastUndoActionLabel: String? { undoStack.last?.label }
    public var canUndoFavoriteFilmOverwrite: Bool { previousFavoriteFilmSettingForUndo != nil }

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
        self.registrationWriter = StreamingRegistrationWriter(assetStore: assetStore)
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
        self.favoriteFilmSettingURL = ProjectArchiveStore.favoriteFilmSettingURL(in: self.baseDirectory)

        try? FileManager.default.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: self.foliosDirectoryURL, withIntermediateDirectories: true)
        LocalAssetStore.applyBackupExclusionPolicy(to: self.baseDirectory)
        LocalAssetStore.applyBackupExclusionPolicy(to: self.foliosDirectoryURL)

        self.snapshot = FolioSnapshot()
        self.lastAuditReport = Self.buildAuditReport(for: FolioSnapshot())
        self.savedSceneStylePreferences = Self.loadStylePreferences(from: self.stylePreferencesURL)
        self.savedFavoriteFilmSetting = ProjectArchiveStore.loadFavoriteFilmSetting(from: self.baseDirectory)

        bootstrapFromDisk(
            autoLoadBuiltInIfEmpty: autoLoadBuiltInIfEmpty,
            startWithEmptyLandingWhenNoUserProject: startWithEmptyLandingWhenNoUserProject
        )
        applyBundleDefaultServerURLIfNeeded()
    }

    public func applyBundleDefaultServerURLIfNeeded(bundle: Bundle = .main) {
        guard let configured = FolioSnapshot.configuredBundleDefaultServerURL(bundle: bundle),
              FolioSnapshot.isLoopbackServerURL(snapshot.serverBaseURL)
        else {
            return
        }
        snapshot.serverBaseURL = configured
    }


    // MARK: - Cover Lock, Darkroom Grading & Group Sync

    public func toggleCoverLock() {
        guard let token = snapshot.coverAssetToken else { return }
        setFrameLocked(assetToken: token, locked: !snapshot.isCoverLocked, isCover: true)
    }

    public func setFrameLocked(assetToken: String, locked: Bool, isCover: Bool = false) {
        pushUndoSnapshot(kind: .lock, label: locked ? fzL("undo.lock") : fzL("undo.unlock"))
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
    /// Truly unchanged normalized values neither bump revision nor persist to disk.
    public func commitDarkroomGrade(
        for assetToken: String,
        grade: ManualGrade?,
        isMonochrome: Bool,
        recordUndo: Bool = true
    ) {
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        let normalizedGrade: ManualGrade? = grade.map {
            let clamped = GradingEngine.clampGrade($0)
            return clamped.isNeutral ? nil : clamped
        } ?? nil
        let existingNormalized: ManualGrade? = snapshot.frames[idx].manualGrade.map {
            let clamped = GradingEngine.clampGrade($0)
            return clamped.isNeutral ? nil : clamped
        } ?? nil
        let existingMono = snapshot.monochromeAssets.contains(assetToken)
        if existingNormalized == normalizedGrade && existingMono == isMonochrome {
            return
        }

        if recordUndo {
            pushUndoSnapshot(kind: .singleGrade, label: fzL("undo.single_grade"))
        }
        var updated = snapshot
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
        invalidateTransientExportState()
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
    }

    /// Single source of truth for whole-group grading scope across all 4 publish modes.
    /// Uses the exact active ordered roster of the current mode (never truncating Moments locked 19th frame or Long-Form >18 frames).
    public static func resolvedGroupGradeScopeFrames(for snapshot: FolioSnapshot) -> [SemanticFrame] {
        FolioOutputIdentity.resolvedActiveOrderedFrames(for: snapshot)
    }

    /// One-tap whole-group style capsule from the main canvas (`原图 / 清透 / 暖阳 / 柔雾 / 黑白`).
    /// Uses the current mode's exact active photo roster and order (no blind 18-photo truncation in Moments/Long-Form),
    /// protects portrait skin tones & night highlights via gentle damping, pushes ONE unified undo entry,
    /// and never wipes artboard/deck film settings when applying Original in Moments or Long-Form modes.
    @discardableResult
    public func applyOneTapStylePreset(_ preset: DarkroomPreset) -> Int {
        let activeFrames = Self.resolvedGroupGradeScopeFrames(for: snapshot)
        guard !activeFrames.isEmpty else { return 0 }
        let activeTokens = Set(activeFrames.map(\.assetToken))
        let refToken = (snapshot.coverAssetToken.flatMap { activeTokens.contains($0) ? $0 : nil }) ?? activeFrames[0].assetToken

        pushUndoSnapshot(kind: .groupGrade, label: fzL("undo.group_grade"))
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
            // Clear active 33^3 LUT & set explicit 0% intensity across Poster, Multi-Page Deck, and Moments Grid
            // so selecting "原图" truly restores raw ungraded pixels without falling back to the style pack's default LUT.
            if working.publishMode == .artboardPoster
                || working.publishMode == .xiaohongshuCarousel
                || working.publishMode == .momentsGrid
            {
                var draft = working.resolvedArtboardDraft()
                draft.filmLUTOverride = nil
                draft.filmIntensityScale = 0.0
                working.artboardDraft = draft
            }
            working.gradeStrategy = nil
            working.dataModel = working.dataModel.setting(value: nil, atPointer: "/gradeStrategy")
            working.projectRevision &+= 1
            snapshot = working
            mutationGeneration += 1
            invalidateTransientExportState()
            invalidateSessionConsent()
            refreshAuditReport()
            persistToDisk()
            statusBanner = fzL("store.banner.restored_orig")
            return clearedCount
        }

        let targetGrade = preset.baseGrade
        let isMono = preset.isMonochrome
        var appliedCount = 0
        var skinProtectedCount = 0

        let refScene = working.frames.first(where: { $0.assetToken == refToken })?.sceneCategory
        for idx in working.frames.indices where activeTokens.contains(working.frames[idx].assetToken) {
            let frame = working.frames[idx]
            let token = frame.assetToken
            let isRef = (token == refToken)

            // Apply unified film look to ALL active frames; protect portrait skin tones & night highlights via gentle damping
            let isPortrait = frame.sceneCategory == .portrait || frame.containsPortrait == true
            let isNight = frame.sceneCategory == .nightScene
            let sceneDamping: Double = (isRef || frame.sceneCategory == refScene) ? 1.0 : 0.85
            let tempDamping: Double = (!isMono && isPortrait) ? (sceneDamping * 0.62) : sceneDamping
            let contrastDamping: Double = (!isMono && isNight) ? (sceneDamping * 0.72) : sceneDamping
            if !isMono && isPortrait { skinProtectedCount += 1 }

            let adjusted = GradingEngine.clampGrade(ManualGrade(
                tempDeltaK: Int((Double(targetGrade.tempDeltaK) * tempDamping).rounded()),
                contrast: GradingEngine.roundTo(targetGrade.contrast * contrastDamping, decimals: 2),
                fade: GradingEngine.roundTo(targetGrade.fade * sceneDamping, decimals: 2),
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
        invalidateTransientExportState()
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: refToken, overrideGrade: targetGrade)
        recordPreferredStyle(preset, for: activeFrames)
        refreshAuditReport()
        persistToDisk()

        if skinProtectedCount > 0 {
            statusBanner = fzL("store.banner.group_preset_skin", appliedCount, preset.displayName)
        } else {
            statusBanner = fzL("store.banner.group_preset", appliedCount, preset.displayName)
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
        invalidateTransientExportState()
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = fzL("store.banner.undone", entry.label)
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

    /// Commits a Darkroom Grading Deck session for either the whole group or a single frame.
    /// Routes pure, unmodified-exposure preset selections (with no manual target exclusions) through
    /// `applyOneTapStylePreset`, while routing any exposure adjustment (adding, modifying, or clearing `exposureEv`),
    /// custom channel tweak, or target exclusion through `commitDarkroomGradeAndSync` so new exposure values
    /// are persisted and synced instead of overwritten by prior per-frame exposure.
    @discardableResult
    public func commitDarkroomDeckChanges(
        referenceToken: String,
        baselineGrade: ManualGrade?,
        draftGrade: ManualGrade,
        isMonochrome: Bool,
        applyToWholeGroup: Bool,
        excludedTargetTokens: Set<String> = []
    ) -> Int {
        let clampedDraft = GradingEngine.clampGrade(draftGrade)
        let normalizedDraft: ManualGrade? = clampedDraft.isNeutral ? nil : clampedDraft
        let baseEv = baselineGrade?.exposureEv ?? 0
        let draftEv = clampedDraft.exposureEv ?? 0
        let exposureChanged = abs(draftEv - baseEv) >= 0.005

        if applyToWholeGroup {
            if !exposureChanged,
               excludedTargetTokens.isEmpty,
               let matchedPreset = clampedDraft.matchedPreset(isMonochrome: isMonochrome, requireNeutralExposure: false)
            {
                return applyOneTapStylePreset(matchedPreset)
            }
            if normalizedDraft == nil && !isMonochrome && excludedTargetTokens.isEmpty {
                return applyOneTapStylePreset(.original)
            }
            return commitDarkroomGradeAndSync(
                referenceToken: referenceToken,
                grade: clampedDraft,
                isMonochrome: isMonochrome,
                excludedTargetTokens: excludedTargetTokens
            )
        } else {
            commitDarkroomGrade(
                for: referenceToken,
                grade: normalizedDraft,
                isMonochrome: isMonochrome
            )
            return 1
        }
    }

    /// Single atomic transaction: saves the edited reference frame (including lock record & monochrome flag)
    /// and syncs all eligible targets within the current mode's active scope using deterministic cross-lighting damping.
    /// When there are 0 other sync targets, delegates to single-frame commit semantics (bumps revision, pushes undo,
    /// invalidates consent & stale exports, skips disk write if truly unchanged) and still returns 0.
    @discardableResult
    public func commitDarkroomGradeAndSync(
        referenceToken: String,
        grade: ManualGrade,
        isMonochrome: Bool,
        excludedTargetTokens: Set<String> = []
    ) -> Int {
        let clampedRef = GradingEngine.clampGrade(grade)
        let normalizedRef: ManualGrade? = clampedRef.isNeutral ? nil : clampedRef
        guard let refIdx = snapshot.frames.firstIndex(where: { $0.assetToken == referenceToken }) else { return 0 }

        // Scope group grading to the active ordered roster of the current mode (always retaining referenceToken)
        let activeScopeTokens = Set(Self.resolvedGroupGradeScopeFrames(for: snapshot).map(\.assetToken))
        let scopedFrames = snapshot.frames.filter {
            $0.assetToken == referenceToken || activeScopeTokens.contains($0.assetToken)
        }

        let plan: GroupGradePlan
        do {
            plan = try GradingEngine.computeGroupGradePlan(
                frames: scopedFrames,
                referenceAssetToken: referenceToken,
                options: .init(
                    referenceGrade: clampedRef,
                    userExcludedAssetTokens: Array(excludedTargetTokens)
                )
            )
        } catch {
            statusBanner = fzL("store.banner.group_calc_failed")
            return 0
        }

        // No other sync targets -> single-frame commit semantics (bumps revision, undo, invalidates export & consent)
        if plan.targets.isEmpty {
            commitDarkroomGrade(
                for: referenceToken,
                grade: normalizedRef,
                isMonochrome: isMonochrome,
                recordUndo: true
            )
            return 0
        }

        var working = snapshot
        working.frames[refIdx].manualGrade = normalizedRef
        if isMonochrome {
            working.monochromeAssets.insert(referenceToken)
        } else {
            working.monochromeAssets.remove(referenceToken)
        }
        if var lockRec = working.lockedAssets[referenceToken] {
            lockRec.manualGrade = normalizedRef
            working.lockedAssets[referenceToken] = lockRec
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

        pushUndoSnapshot(kind: .groupGrade, label: fzL("undo.group_color"))
        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        gradeUndoStack.append(GradeSyncRecord(
            undoSnapshot: applied.undoSnapshot,
            previousMonochrome: prevMono,
            tripId: working.tripId
        ))
        invalidateTransientExportState()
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
        if portraitCount > 0 { protectedParts.append(fzL("store.banner.protected_portraits", portraitCount)) }
        if nightCount > 0 { protectedParts.append(fzL("store.banner.protected_nights", nightCount)) }
        if protectedParts.isEmpty {
            return fzL("store.banner.synced_simple", plan.targets.count)
        }
        let sep = FolioL10n.isEnglish ? ", " : "，"
        return fzL("store.banner.synced_protected", plan.targets.count, protectedParts.joined(separator: sep))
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
        statusBanner = fzL("store.banner.group_undone")
        return true
    }

    @discardableResult
    public func undoLastLayout() -> Bool {
        undoLastAction()
    }

    // MARK: - Unselected Pool ("备选照片"), In-Place Swap & Dual-Format Ordering

    public func cullFrame(assetToken: String, reason: String? = nil) {
        let resolvedReason = reason ?? fzL("cull.hide_for_now")
        guard snapshot.lockedAssets[assetToken]?.locked != true,
              snapshot.frames.first(where: { $0.assetToken == assetToken })?.locked != true
        else {
            _ = triggerRollback(
                errors: ["LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(assetToken)"],
                title: fzL("style_strip.locked_hint")
            )
            return
        }
        pushUndoSnapshot(kind: .cull, label: fzL("undo.cull"))
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        snapshot.frames[idx].isCulled = true
        snapshot.frames[idx].cullReason = resolvedReason
        var meta = snapshot.frameLocalMetadata[assetToken] ?? FrameLocalMetadata()
        meta.cullReasonTag = resolvedReason
        snapshot.frameLocalMetadata[assetToken] = meta
        if snapshot.userLockedCoverToken == assetToken {
            snapshot.userLockedCoverToken = nil
        }
        if snapshot.userLockedClosingToken == assetToken {
            snapshot.userLockedClosingToken = nil
        }
        snapshot.activeMomentsOrder.removeAll { $0 == assetToken }
        snapshot.activeCarouselOrder.removeAll { $0 == assetToken }
        snapshot.projectRevision &+= 1
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = fzL("store.banner.hidden_safe")
    }

    @discardableResult
    public func restoreCulledFrame(assetToken: String) -> Bool {
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return false }
        guard assetStore.hasAsset(for: assetToken) else {
            statusBanner = fzL("store.banner.missing_local")
            return false
        }
        pushUndoSnapshot(kind: .restore, label: fzL("undo.restore"))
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
        statusBanner = fzL("store.banner.restored_photo")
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
        pushUndoSnapshot(kind: .swap, label: fzL("undo.swap"))
        var working = snapshot
        let wasCover = (working.coverAssetToken == oldToken) || (working.userLockedCoverToken == oldToken)

        // Freeze current visual grid & carousel orders before modifying members so slot index stays rock-solid.
        // Never truncate a >9-photo carousel down to 9 slots when initializing carouselOrder!
        var momentsOrder = working.activeMomentsOrder.isEmpty
            ? working.plannedMomentsCells().map(\.frame.assetToken)
            : working.activeMomentsOrder
        var carouselOrder: [String] = {
            var base = working.activeCarouselOrder.isEmpty
                ? RealPhotoArtboardEngine.resolvedActiveDeckFrames(for: working).map(\.assetToken)
                : working.activeCarouselOrder
            var seen = Set(base)
            for f in working.eligibleFrames where seen.insert(f.assetToken).inserted {
                base.append(f.assetToken)
            }
            return base
        }()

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
        working.frames[oldIdx].cullReason = fzL("cull.manual_swap")
        var oldMeta = working.frameLocalMetadata[oldToken] ?? FrameLocalMetadata()
        oldMeta.cullReasonTag = fzL("cull.manual_swap")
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
        if working.userLockedClosingToken == oldToken {
            working.userLockedClosingToken = (newToken == working.userLockedCoverToken) ? nil : newToken
        }

        if var curatedDoc = working.curatedArtboardDocument {
            curatedDoc.nodes = Self.swapPhotoAssetInNodes(
                curatedDoc.nodes,
                replacing: oldToken,
                with: newToken,
                frames: working.frames
            )
            working.curatedArtboardDocument = curatedDoc
        }
        if var curatedDeck = working.curatedArtboardDeck {
            for idx in curatedDeck.pages.indices {
                curatedDeck.pages[idx].nodes = Self.swapPhotoAssetInNodes(
                    curatedDeck.pages[idx].nodes,
                    replacing: oldToken,
                    with: newToken,
                    frames: working.frames
                )
            }
            working.curatedArtboardDeck = curatedDeck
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
        statusBanner = wasCover ? fzL("store.banner.swapped_hero") : fzL("store.banner.swapped_photo")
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
        pushUndoSnapshot(kind: .reorder, label: fzL("undo.reorder"))
        var working = snapshot
        var order = currentCells.map(\.frame.assetToken)
        order.swapAt(fromIndex, toIndex)
        working.activeMomentsOrder = order

        // If dragged into the center slot of a full 9-grid (index 4), promote to cover in a single atomic transaction
        // that keeps HeroSpread root, old cover lock, and SplitSpread body in sync without truncating activeCarouselOrder.
        if order.count == 9 && (toIndex == 4 || fromIndex == 4) {
            let centerToken = order[4]
            Self.synchronizeCoverTransaction(to: centerToken, on: &working)
        }

        working.projectRevision &+= 1
        snapshot = working
        mutationGeneration += 1
        invalidateTransientExportState()
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = fzL("store.banner.reordered")
        return true
    }

    /// Updates 3:4 Carousel frame order independently without disturbing the user's Moments grid layout.
    public func reorderCarouselFrames(_ newOrder: [String]) {
        let eligibleSet = Set(snapshot.eligibleFrames.map(\.assetToken))
        let filtered = newOrder.filter { eligibleSet.contains($0) }
        guard !filtered.isEmpty else { return }
        pushUndoSnapshot(kind: .reorder, label: fzL("undo.page_order"))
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
        statusBanner = fzL("store.banner.page_reordered")
    }


    // MARK: - Theme, Anchor & Honest Outbound Consent State

    public func setThemePreference(_ pref: FolioThemePreference) {
        snapshot.themePreference = pref
        persistToDisk()
    }

    public func setPublishMode(_ mode: PublishMode) {
        guard snapshot.publishMode != mode else { return }
        snapshot.publishMode = mode
        invalidateResolvedDeckPageCount(forProjectId: snapshot.tripId)
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Invalidates cached multi-page count for a project when mode, layout, roster, or undo changes identity.
    public func invalidateResolvedDeckPageCount(forProjectId projectId: String) {
        resolvedDeckPageCountByProject.removeValue(forKey: projectId)
        resolvedDeckPageIdentityByProject.removeValue(forKey: projectId)
    }

    /// Returns the authoritative rendered multi-page deck count ONLY when it matches `expectedIdentity` (if provided).
    public func resolvedDeckPageCount(
        forProjectId projectId: String,
        expectedIdentity: String? = nil
    ) -> Int? {
        if let expectedIdentity, !expectedIdentity.isEmpty {
            if let recordedIdentity = resolvedDeckPageIdentityByProject[projectId] {
                guard recordedIdentity == expectedIdentity else { return nil }
                return resolvedDeckPageCountByProject[projectId]
            }
            if let summary = projectSummaries.first(where: { $0.projectId == projectId }),
               let summaryIdentity = summary.outputIdentity,
               summaryIdentity == expectedIdentity
            {
                return summary.resolvedPageCount
            }
            return nil
        }
        return resolvedDeckPageCountByProject[projectId]
            ?? projectSummaries.first(where: { $0.projectId == projectId })?.resolvedPageCount
    }

    /// Persists the genuine rendered multi-page deck count so Top Bar, Export Caption, and Gallery Wall never disagree.
    /// Rejects stale writes when `expectedIdentity` does not match the project's current identity, and NEVER mutates `updatedAt` sort order.
    public func recordResolvedDeckPageCount(
        _ count: Int?,
        forProjectId projectId: String,
        expectedIdentity: String? = nil
    ) {
        // Guard against stale async callbacks from an older generation overwriting a newer identity
        let currentIdentity: String? = {
            if !isViewingEmptyLanding && !isReadOnlyDemoSession && snapshot.tripId == projectId {
                return FolioOutputIdentity.compute(from: snapshot, assetStore: assetStore).layoutIdentity
            }
            if let summaryIdentity = projectSummaries.first(where: { $0.projectId == projectId })?.outputIdentity,
               !summaryIdentity.isEmpty
            {
                return summaryIdentity
            }
            if let persisted = loadPersistedSnapshot(projectId: projectId) {
                return FolioOutputIdentity.compute(from: persisted, assetStore: assetStore).layoutIdentity
            }
            return nil
        }()
        if let expectedIdentity, !expectedIdentity.isEmpty,
           let currentIdentity, !currentIdentity.isEmpty,
           expectedIdentity != currentIdentity
        {
            return
        }

        let effectiveIdentity = expectedIdentity ?? currentIdentity
        if let count, count > 0 {
            let sameMem = resolvedDeckPageCountByProject[projectId] == count
                && (effectiveIdentity == nil || resolvedDeckPageIdentityByProject[projectId] == effectiveIdentity)
            let sameSummary = projectSummaries.first(where: { $0.projectId == projectId }).map {
                $0.resolvedPageCount == count && (effectiveIdentity == nil || $0.outputIdentity == effectiveIdentity)
            } ?? true
            if sameMem && sameSummary {
                return
            }
            resolvedDeckPageCountByProject[projectId] = count
            if let effectiveIdentity {
                resolvedDeckPageIdentityByProject[projectId] = effectiveIdentity
            }
        } else {
            // Never allow a nil/cancel write from a mismatched generation to wipe a valid newer count
            resolvedDeckPageCountByProject.removeValue(forKey: projectId)
            resolvedDeckPageIdentityByProject.removeValue(forKey: projectId)
        }
        if let idx = projectSummaries.firstIndex(where: { $0.projectId == projectId }) {
            var updated = projectSummaries[idx]
            let nextCount = (updated.publishMode == .xiaohongshuCarousel) ? count : nil
            let nextIdentity = effectiveIdentity ?? updated.outputIdentity
            if updated.resolvedPageCount != nextCount || updated.outputIdentity != nextIdentity {
                updated.resolvedPageCount = nextCount
                updated.outputIdentity = nextIdentity
                // CRITICAL: Preserve `updated.updatedAt` untouched so reading/recording page count never reorders projects!
                projectSummaries[idx] = updated
                let index = ProjectsIndex(
                    version: 1,
                    activeProjectId: snapshot.tripId,
                    projects: projectSummaries
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(index) {
                    try? Self.writeAtomically(data, to: projectsIndexURL)
                }
            }
        }
    }

    // MARK: - Real-Photo Artboard Cooperative Light Editing (Persisted, Revision-Tracked & Undoable)

    public func setArtboardLayoutKind(_ kind: RealPhotoArtboardLayoutKind) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.layoutKind != kind || draft.stylePack != nil || snapshot.curatedArtboardDocument != nil else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.narrative"))
        draft.layoutKind = kind
        draft.stylePack = nil
        snapshot.artboardDraft = draft
        snapshot.curatedArtboardDocument = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Applies one of the 3 proprietary FolioZero paper & print editions (synchronizing Film LUT + Layout + Tactile Material + Typography)
    /// across both single-page poster and whole-book multi-page deck.
    public func setStylePack(_ pack: FolioStylePack) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.stylePack != pack || draft.layoutKind != pack.primaryLayout || snapshot.curatedArtboardDocument != nil || snapshot.curatedArtboardDeck != nil else {
            return
        }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.layout"))
        draft.stylePack = pack
        draft.layoutKind = pack.primaryLayout
        draft.toneVariantIndex = pack.defaultToneVariant
        draft.filmLUTOverride = nil
        snapshot.artboardDraft = draft
        snapshot.curatedArtboardDocument = nil
        snapshot.curatedArtboardDeck = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Updates the foreground whitespace density (`dense` 更满 / `balanced` 适中 / `airy` 更呼吸).
    public func setArtboardLayoutDensity(_ density: ArtboardDensity) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.resolvedLayoutDensity != density else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.density"))
        draft.layoutDensity = density
        snapshot.artboardDraft = draft
        snapshot.curatedArtboardDocument = nil
        snapshot.curatedArtboardDeck = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Toggles vertical Chinese title rendering preference for offline single-page & multi-page layouts.
    public func setPreferVerticalTitle(_ enabled: Bool) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.isVerticalTitlePreferred != enabled else { return }
        pushUndoSnapshot(kind: .relayout, label: enabled ? fzL("undo.vertical_on") : fzL("undo.vertical_off"))
        draft.preferVerticalTitle = enabled
        snapshot.artboardDraft = draft
        snapshot.curatedArtboardDocument = nil
        snapshot.curatedArtboardDeck = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Cycles through the 5 flagship Style Packs in-place (drives "换个感觉 ↻" for both single-page posters & multi-page decks).
    @discardableResult
    public func cycleStylePack() -> FolioStylePack {
        let draft = snapshot.resolvedArtboardDraft()
        let current = draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
        let nextPack = current.next
        setStylePack(nextPack)
        return nextPack
    }

    /// Persists a user-authored social post caption (`nil` or empty clears back to automatic 3-tier copy).
    /// Non-empty user-authored captions are NEVER overwritten by automatic copy styles.
    public func setCustomPostCaption(_ text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalized: String? = trimmed.isEmpty ? nil : trimmed
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.customPostCaption != normalized else { return }
        draft.customPostCaption = normalized
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        persistToDisk()
    }

    /// Sets or clears an explicit film stock LUT override (ready for Phase 1B darkroom film dial).
    public func setFilmLUTOverride(_ lut: ArtboardFilmLUT?) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.filmLUTOverride != lut else { return }
        pushUndoSnapshot(kind: .groupGrade, label: fzL("undo.film"))
        draft.filmLUTOverride = lut
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Adjusts global film LUT strength multiplier (`0.0...1.0`, wired for Phase 1B darkroom concentration dial).
    public func setFilmIntensityScale(_ scale: Double) {
        let clamped = max(0.0, min(1.0, scale))
        var draft = snapshot.resolvedArtboardDraft()
        if let prev = draft.filmIntensityScale, abs(prev - clamped) < 0.005 { return }
        draft.filmIntensityScale = clamped
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Applies a captured official-sample style recipe (Edition + Film LUT + Intensity + Paper Tone + Quartz Imprint)
    /// onto a freshly imported user project without carrying over any sample photos, titles, notes, or private text.
    public func applySampleStyleRecipe(_ recipe: FolioSampleStyleRecipe) {
        var draft = snapshot.resolvedArtboardDraft()
        draft.stylePack = recipe.stylePack
        draft.layoutKind = recipe.stylePack.primaryLayout
        draft.toneVariantIndex = recipe.toneVariantIndex ?? recipe.stylePack.defaultToneVariant
        draft.filmLUTOverride = recipe.filmLUTOverride?.canonicalFlagshipStock
        draft.filmIntensityScale = recipe.filmIntensityScale.map { min(1.0, max(0.0, $0)) }
        draft.enableQuartzDateImprint = recipe.isQuartzDateImprintEnabled
        snapshot.artboardDraft = draft
        snapshot.curatedArtboardDocument = nil
        snapshot.curatedArtboardDeck = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Toggles authentic EXIF quartz date back-imprint for darkroom/film style packs (never fabricates dates when EXIF is absent).
    public func setQuartzDateImprintEnabled(_ enabled: Bool) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.isQuartzDateImprintEnabled != enabled else { return }
        pushUndoSnapshot(kind: .groupGrade, label: enabled ? fzL("undo.date_on") : fzL("undo.date_off"))
        draft.enableQuartzDateImprint = enabled
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Sets explicit paper/ink tone variant (`0` warm cotton / `1` airy gallery / `2` darkroom charcoal) without blind cycling.
    public func setArtboardToneVariant(_ variant: Int) {
        let normalized = ((variant % 3) + 3) % 3
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.toneVariantIndex != normalized else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.paper"))
        draft.toneVariantIndex = normalized
        snapshot.artboardDraft = draft
        if var curated = snapshot.curatedArtboardDocument {
            Self.applyToneVariantShift(to: &curated, variant: normalized)
            snapshot.curatedArtboardDocument = curated
        }
        if var deck = snapshot.curatedArtboardDeck {
            for idx in deck.pages.indices {
                Self.applyToneVariantShift(to: &deck.pages[idx], variant: normalized)
            }
            snapshot.curatedArtboardDeck = deck
        }
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Updates ONLY the archive project list title without hijacking `narrativeAnchor` or the 3 factual artboard title candidates.
    public func setProjectTitle(_ rawTitle: String) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, snapshot.title != trimmed else { return }
        snapshot.title = String(trimmed.prefix(48))
        persistToDisk()
    }

    @discardableResult
    public func cycleArtboardLayoutKind() -> RealPhotoArtboardLayoutKind {
        let next = snapshot.resolvedArtboardDraft().layoutKind.next
        setArtboardLayoutKind(next)
        return next
    }

    public func cycleArtboardToneVariant() {
        var draft = snapshot.resolvedArtboardDraft()
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.paper"))
        draft.toneVariantIndex = (draft.toneVariantIndex + 1) % 3
        snapshot.artboardDraft = draft
        if var curated = snapshot.curatedArtboardDocument {
            Self.applyToneVariantShift(to: &curated, variant: draft.toneVariantIndex)
            snapshot.curatedArtboardDocument = curated
        }
        if var deck = snapshot.curatedArtboardDeck {
            for idx in deck.pages.indices {
                Self.applyToneVariantShift(to: &deck.pages[idx], variant: draft.toneVariantIndex)
            }
            snapshot.curatedArtboardDeck = deck
        }
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Binds or clears a photo-specific note keyed strictly by assetToken (preserves free-form AI artboards!).
    public func setArtboardNote(_ text: String?, forAssetToken token: String) {
        guard snapshot.frames.contains(where: { $0.assetToken == token }) else { return }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var draft = snapshot.resolvedArtboardDraft()
        let prev = draft.notesByAssetToken[token] ?? ""
        guard prev != trimmed else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.note"))
        if trimmed.isEmpty {
            draft.notesByAssetToken.removeValue(forKey: token)
        } else {
            draft.notesByAssetToken[token] = String(trimmed.prefix(48))
        }
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    public func setArtboardCustomTitle(_ text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var draft = snapshot.resolvedArtboardDraft()
        let prev = draft.customTitle ?? ""
        let nextHide = trimmed.isEmpty
        guard prev != trimmed || draft.hideAutoTitle != nextHide else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.title"))
        draft.customTitle = trimmed.isEmpty ? nil : String(trimmed.prefix(32))
        draft.hideAutoTitle = nextHide
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    public func setArtboardCustomFootNote(_ text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var draft = snapshot.resolvedArtboardDraft()
        let prev = draft.customFootNote ?? ""
        guard prev != trimmed else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.footnote"))
        draft.customFootNote = trimmed.isEmpty ? nil : String(trimmed.prefix(36))
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    public nonisolated static let defaultColophonAuthorUserDefaultsKey = "foliozero.colophon.default_author.v1"

    public nonisolated static func savedDefaultColophonAuthor(
        userDefaults: UserDefaults = .standard
    ) -> String? {
        let raw = userDefaults.string(forKey: defaultColophonAuthorUserDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? nil : String(raw.prefix(24))
    }

    public nonisolated static func persistDefaultColophonAuthor(
        _ author: String?,
        userDefaults: UserDefaults = .standard
    ) {
        let trimmed = author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            userDefaults.removeObject(forKey: defaultColophonAuthorUserDefaultsKey)
        } else {
            userDefaults.set(String(trimmed.prefix(24)), forKey: defaultColophonAuthorUserDefaultsKey)
        }
    }

    public func setArtboardColophonDedication(_ text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bounded = trimmed.isEmpty ? nil : String(trimmed.prefix(60))
        var draft = snapshot.resolvedArtboardDraft()
        let prev = draft.colophonDedication ?? ""
        guard prev != (bounded ?? "") else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.dedication"))
        draft.colophonDedication = bounded
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    public func setArtboardColophonAuthor(_ text: String?, persistAsDefault: Bool = true) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bounded = trimmed.isEmpty ? nil : String(trimmed.prefix(24))
        var draft = snapshot.resolvedArtboardDraft()
        let prev = draft.colophonAuthor ?? ""
        guard prev != (bounded ?? "") else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.author"))
        draft.colophonAuthor = bounded
        if persistAsDefault {
            Self.persistDefaultColophonAuthor(bounded)
        }
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    public func clearCuratedArtboardDocument() {
        guard snapshot.curatedArtboardDocument != nil else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.director_poster"))
        snapshot.curatedArtboardDocument = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    public func clearCuratedArtboardDeck() {
        guard snapshot.curatedArtboardDeck != nil else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.director_deck"))
        snapshot.curatedArtboardDeck = nil
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Pins a photo as the artboard Hero (preserving both free-form AI artboards, multi-page decks, and manual grades across switches).
    public func pinArtboardHero(assetToken: String) {
        guard snapshot.frames.contains(where: { $0.assetToken == assetToken && !$0.isCulled }) else { return }
        var draft = snapshot.resolvedArtboardDraft()
        if !draft.selectedTokens.isEmpty && !draft.selectedTokens.contains(assetToken) {
            if draft.selectedTokens.count >= 4 {
                draft.selectedTokens[draft.selectedTokens.count - 1] = assetToken
            } else {
                draft.selectedTokens.insert(assetToken, at: 0)
            }
            snapshot.artboardDraft = draft
        }
        if var curated = snapshot.curatedArtboardDocument {
            curated = ArtboardAgUiEnvelopeBuilder.enforceLockedHero(
                in: curated,
                lockedHeroToken: assetToken,
                eligibleFrames: snapshot.eligibleFrames
            ).document
            snapshot.curatedArtboardDocument = curated
        }
        if var deck = snapshot.curatedArtboardDeck {
            deck = ArtboardAgUiEnvelopeBuilder.enforceLockedCoverOnDeck(
                in: deck,
                lockedHeroToken: assetToken,
                eligibleFrames: snapshot.eligibleFrames
            ).deck
            snapshot.curatedArtboardDeck = deck
        }
        setCoverAsset(assetToken: assetToken)
        statusBanner = fzL("carousel.hero.pinned_toast")
    }

    /// Releases the pinned hero lock so automatic hero selection can resume if desired,
    /// synchronizing long-form SplitSpread body slots, Moments order, and curated artboard/deck hero
    /// so the restored old cover returns cleanly and the new automatic hero is never duplicated.
    public func unpinArtboardHero() {
        guard let pinned = snapshot.userLockedCoverToken else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.unpin_hero"))
        var updated = snapshot
        updated.userLockedCoverToken = nil
        if let idx = updated.frames.firstIndex(where: { $0.assetToken == pinned }) {
            updated.frames[idx].locked = false
        }
        updated.lockedAssets.removeValue(forKey: pinned)

        let coverCandidates: [SemanticFrame] = {
            let eligible = updated.eligibleFrames
            if let lockedClosing = updated.userLockedClosingToken, eligible.count >= 2 {
                let nonClosing = eligible.filter { $0.assetToken != lockedClosing }
                if !nonClosing.isEmpty { return nonClosing }
            }
            return eligible
        }()
        let autoCover = MomentsGridPlanner.selectAutoCover(
            from: coverCandidates,
            localMetadata: updated.frameLocalMetadata
        )?.assetToken

        if let autoCover {
            // Synchronize HeroSpread + SplitSpread body slots atomically with `lockCover: false`
            // so `pinned` returns to the body and `autoCover` is never duplicated across HeroSpread & SplitSpread.
            Self.synchronizeCoverTransaction(
                to: autoCover,
                previousCoverOverride: pinned,
                lockCover: false,
                on: &updated
            )
            if !updated.activeMomentsOrder.isEmpty,
               let existingPos = updated.activeMomentsOrder.firstIndex(of: autoCover)
            {
                let targetIdx = MomentsGridLayoutSpec.heroSlotIndex(for: updated.activeMomentsOrder.count)
                if existingPos != targetIdx && targetIdx < updated.activeMomentsOrder.count {
                    updated.activeMomentsOrder.swapAt(existingPos, targetIdx)
                }
            }
            if var curated = updated.curatedArtboardDocument {
                curated = ArtboardAgUiEnvelopeBuilder.enforceLockedHero(
                    in: curated,
                    lockedHeroToken: autoCover,
                    eligibleFrames: updated.eligibleFrames
                ).document
                updated.curatedArtboardDocument = curated
            }
            if var deck = updated.curatedArtboardDeck {
                deck = ArtboardAgUiEnvelopeBuilder.enforceLockedCoverOnDeck(
                    in: deck,
                    lockedHeroToken: autoCover,
                    eligibleFrames: updated.eligibleFrames
                ).deck
                updated.curatedArtboardDeck = deck
            }
        } else if let root = updated.components[updated.rootComponentId],
                  root.componentName == "HeroSpread"
        {
            var props = root.props
            props["locked"] = .bool(false)
            updated.components[updated.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
        }

        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateTransientExportState()
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: autoCover)
        refreshAuditReport()
        persistToDisk()
        statusBanner = fzL("carousel.hero.unpinned_toast")
    }

    /// Replaces a photo slot inside the real-photo artboard in-place (preserving free-form AI layouts & optional notes).
    public func replaceArtboardPhoto(oldToken: String, with newToken: String, keepNote: Bool) {
        guard oldToken != newToken,
              snapshot.frames.contains(where: { $0.assetToken == newToken })
        else { return }
        pushUndoSnapshot(kind: .swap, label: fzL("undo.swap_short"))
        var updated = snapshot

        if let newIdx = updated.frames.firstIndex(where: { $0.assetToken == newToken }), updated.frames[newIdx].isCulled {
            updated.frames[newIdx].isCulled = false
            updated.frames[newIdx].cullReason = nil
            updated.frameLocalMetadata[newToken]?.cullReasonTag = nil
        }

        var draft = updated.resolvedArtboardDraft()
        if draft.selectedTokens.isEmpty {
            let current = RealPhotoArtboardEngine.selectPosterFrames(from: updated, draft: draft).frames.map(\.assetToken)
            draft.selectedTokens = current
        }
        if let pos = draft.selectedTokens.firstIndex(of: oldToken) {
            draft.selectedTokens[pos] = newToken
        } else if draft.selectedTokens.count < 4 {
            draft.selectedTokens.append(newToken)
        }

        if let oldNote = draft.notesByAssetToken.removeValue(forKey: oldToken), keepNote {
            draft.notesByAssetToken[newToken] = oldNote
        }
        draft.photoFramingByToken.removeValue(forKey: oldToken)

        if updated.userLockedCoverToken == oldToken {
            if let oldIdx = updated.frames.firstIndex(where: { $0.assetToken == oldToken }) {
                updated.frames[oldIdx].locked = false
            }
            updated.lockedAssets.removeValue(forKey: oldToken)
            updated.userLockedCoverToken = newToken
            Self.synchronizeCoverTransaction(to: newToken, on: &updated)
        }
        if updated.userLockedClosingToken == oldToken {
            updated.userLockedClosingToken = (newToken == updated.userLockedCoverToken) ? nil : newToken
        }

        // Swap asset handle in-place inside any active free-form AI `curatedArtboardDocument` & `curatedArtboardDeck` instead of wiping it!
        if var curated = updated.curatedArtboardDocument {
            curated.nodes = Self.swapPhotoAssetInNodes(
                curated.nodes,
                replacing: oldToken,
                with: newToken,
                frames: updated.frames
            )
            updated.curatedArtboardDocument = curated
        }
        if var deck = updated.curatedArtboardDeck {
            for idx in deck.pages.indices {
                deck.pages[idx].nodes = Self.swapPhotoAssetInNodes(
                    deck.pages[idx].nodes,
                    replacing: oldToken,
                    with: newToken,
                    frames: updated.frames
                )
            }
            updated.curatedArtboardDeck = deck
        }

        updated.artboardDraft = draft
        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
        statusBanner = fzL("stage.photo_swapped")
    }

    private static func swapPhotoAssetInNodes(
        _ nodes: [ArtboardNode],
        replacing oldToken: String,
        with newToken: String,
        frames: [SemanticFrame] = []
    ) -> [ArtboardNode] {
        let frameByToken = Dictionary(uniqueKeysWithValues: frames.map { ($0.assetToken, $0) })
        return nodes.compactMap { node in
            switch node {
            case .photo(var p):
                if p.asset == oldToken {
                    p.asset = newToken
                } else if p.asset == newToken {
                    p.asset = oldToken
                }
                if p.matte == .person, let targetFrame = frameByToken[p.asset] {
                    let canMatte = (targetFrame.supportsPersonMatte == true) || (targetFrame.containsPortrait == true)
                    if !canMatte {
                        return nil
                    }
                }
                return .photo(p)
            case .group(var g):
                g.children = swapPhotoAssetInNodes(g.children, replacing: oldToken, with: newToken, frames: frames)
                return g.children.isEmpty ? nil : .group(g)
            default:
                return node
            }
        }
    }

    private static func applyToneVariantShift(to doc: inout ArtboardDocument, variant: Int) {
        let bgKey = doc.canvas.background
        let presets: [(bg: String, card: String, ink: String, muted: String, rule: String)] = [
            ("#F4EFE5", "#FCF9F2", "#221E1A", "#6A6055", "#DCD3C4"),
            ("#ECEFEA", "#FAFAF8", "#1C2024", "#59616A", "#CFD4CC"),
            ("#15171B", "#1F2329", "#F3EFE8", "#A9A59E", "#383D46"),
        ]
        let p = presets[((variant % 3) + 3) % 3]
        if doc.designSystem.palette[bgKey] != nil || ArtboardColor.parse(bgKey) == nil {
            doc.designSystem.palette[bgKey] = p.bg
        } else {
            doc.canvas = ArtboardCanvas(
                width: doc.canvas.width,
                height: doc.canvas.height,
                publishMode: doc.canvas.publishMode,
                background: p.bg,
                safeInset: doc.canvas.safeInset
            )
        }
        if doc.designSystem.palette["paper"] != nil { doc.designSystem.palette["paper"] = p.card }
        if doc.designSystem.palette["card"] != nil { doc.designSystem.palette["card"] = p.card }
        if doc.designSystem.palette["ink"] != nil { doc.designSystem.palette["ink"] = p.ink }
        if doc.designSystem.palette["muted"] != nil { doc.designSystem.palette["muted"] = p.muted }
        if doc.designSystem.palette["rule"] != nil { doc.designSystem.palette["rule"] = p.rule }
    }

    public func setUseArtboardAsCarouselCover(_ enabled: Bool) {
        var draft = snapshot.resolvedArtboardDraft()
        guard draft.useAsCarouselCover != enabled else { return }
        draft.useAsCarouselCover = enabled
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Single atomic transaction synchronizing HeroSpread root, lock flags, and SplitSpread body items
    /// so promoting or restoring a cover never duplicates it in the body or drops the displaced old cover.
    static func synchronizeCoverTransaction(
        to assetToken: String,
        previousCoverOverride: String? = nil,
        lockCover: Bool = true,
        on updated: inout FolioSnapshot
    ) {
        guard let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken && !$0.isCulled }) else { return }
        let prevCover = previousCoverOverride ?? updated.coverAssetToken

        if let prevCover, prevCover != assetToken {
            if let prevIdx = updated.frames.firstIndex(where: { $0.assetToken == prevCover }) {
                updated.frames[prevIdx].locked = false
            }
            updated.lockedAssets.removeValue(forKey: prevCover)
        }

        if lockCover {
            updated.frames[idx].locked = true
            updated.userLockedCoverToken = assetToken
            updated.lockedAssets[assetToken] = LockedAssetRecord(
                locked: true,
                role: "cover",
                manualGrade: updated.frames[idx].manualGrade
            )
        } else {
            // Release cover pin only: preserve any independent single-frame lock (`role: "frame"`) on the restored auto cover.
            updated.userLockedCoverToken = nil
        }

        let targetRemainsLocked = lockCover
            || updated.frames[idx].locked
            || (updated.lockedAssets[assetToken]?.locked == true)

        if let root = updated.components[updated.rootComponentId], root.componentName == "HeroSpread" {
            var props = root.props
            props["assetToken"] = .string(assetToken)
            props["aspectRatio"] = .double(updated.frames[idx].aspectRatio)
            props["locked"] = .bool(targetRemainsLocked)
            updated.components[updated.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
        }

        // Synchronize SplitSpread body nodes: replace newCover with prevCover (no body duplication, no lost old cover)
        if let prevCover, prevCover != assetToken {
            let prevEligible = updated.frames.first(where: { $0.assetToken == prevCover && !$0.isCulled })
            var replacedInBody = false
            var firstSplitId: String?

            let splitIds = updated.components.values
                .filter { $0.componentName == "SplitSpread" }
                .map(\.id)
                .sorted()

            for splitId in splitIds {
                guard let node = updated.components[splitId] else { continue }
                if firstSplitId == nil { firstSplitId = splitId }
                var props = node.props
                var items = props["items"]?.arrayValue ?? []
                var mutated = false

                for i in items.indices {
                    if items[i]["assetToken"]?.stringValue == assetToken {
                        if !replacedInBody, let prevFrame = prevEligible {
                            items[i] = .object([
                                "assetToken": .string(prevCover),
                                "caption": .string(prevFrame.localCaption ?? prevFrame.sceneCategory.displayName),
                            ])
                            replacedInBody = true
                        } else {
                            items[i] = .null
                        }
                        mutated = true
                    }
                }
                if mutated {
                    let cleaned = items.filter { $0 != .null }
                    props["items"] = .array(cleaned)
                    updated.components[splitId] = A2UIComponentNode(
                        id: splitId,
                        component: ["SplitSpread": .object(props)]
                    )
                }
            }

            // If prevCover wasn't swapped into an existing body slot and isn't already in any SplitSpread, insert it at start of first SplitSpread
            if !replacedInBody, let prevFrame = prevEligible, let targetSplitId = firstSplitId,
               let node = updated.components[targetSplitId]
            {
                let alreadyPresent = splitIds.contains { sid in
                    let items = updated.components[sid]?.props["items"]?.arrayValue ?? []
                    return items.contains { $0["assetToken"]?.stringValue == prevCover }
                }
                if !alreadyPresent {
                    var props = node.props
                    var items = props["items"]?.arrayValue ?? []
                    items.insert(.object([
                        "assetToken": .string(prevCover),
                        "caption": .string(prevFrame.localCaption ?? prevFrame.sceneCategory.displayName),
                    ]), at: 0)
                    props["items"] = .array(items)
                    updated.components[targetSplitId] = A2UIComponentNode(
                        id: targetSplitId,
                        component: ["SplitSpread": .object(props)]
                    )
                }
            }
        }
    }

    /// Atomically commits a per-photo framing override (`auto` / `fitWhole` / `customFocus`), pushing a single undo step.
    public func setPhotoFraming(
        _ override: ArtboardPhotoFramingOverride,
        forAssetToken token: String,
        recordUndo: Bool = true
    ) {
        guard snapshot.frames.contains(where: { $0.assetToken == token }) else { return }
        var draft = snapshot.resolvedArtboardDraft()
        let prev = draft.framingOverride(for: token)
        guard prev != override else { return }
        if recordUndo {
            let undoLabel: String = {
                switch override.mode {
                case .auto: return fzL("undo.framing_auto")
                case .fitWhole: return fzL("undo.framing_fit")
                case .customFocus: return fzL("undo.framing_focus")
                }
            }()
            pushUndoSnapshot(kind: .framing, label: undoLabel)
        }
        if override.mode == .auto {
            draft.photoFramingByToken.removeValue(forKey: token)
        } else {
            draft.photoFramingByToken[token] = override
        }
        snapshot.artboardDraft = draft
        snapshot.projectRevision &+= 1
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
    }

    /// Pins a specific photo as the multi-page deck's closing (finale) page with single-step undo & persistence.
    public func setClosingAsset(assetToken: String) {
        guard snapshot.frames.contains(where: { $0.assetToken == assetToken && !$0.isCulled }),
              snapshot.eligibleFrames.count >= 2
        else { return }
        guard snapshot.userLockedClosingToken != assetToken else { return }
        pushUndoSnapshot(kind: .lock, label: fzL("undo.set_closing"))
        var updated = snapshot
        if updated.userLockedCoverToken == assetToken {
            if let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken }) {
                updated.frames[idx].locked = false
            }
            updated.lockedAssets.removeValue(forKey: assetToken)
            updated.userLockedCoverToken = nil
        }
        updated.userLockedClosingToken = assetToken
        updated.curatedArtboardDeck = nil
        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
        statusBanner = fzL("carousel.toast.set_closing")
    }

    /// Releases the pinned closing page lock so automatic finale selection resumes.
    public func unpinClosingAsset() {
        guard snapshot.userLockedClosingToken != nil else { return }
        pushUndoSnapshot(kind: .lock, label: fzL("undo.auto_closing"))
        var updated = snapshot
        updated.userLockedClosingToken = nil
        updated.curatedArtboardDeck = nil
        updated.projectRevision &+= 1
        snapshot = updated
        mutationGeneration += 1
        invalidateTransientExportState()
        persistToDisk()
        statusBanner = fzL("carousel.toast.auto_closing")
    }

    public func setCoverAsset(assetToken: String) {
        guard snapshot.frames.contains(where: { $0.assetToken == assetToken && !$0.isCulled }) else { return }
        pushUndoSnapshot(kind: .relayout, label: fzL("undo.cover_swap"))
        var updated = snapshot
        if updated.userLockedClosingToken == assetToken {
            updated.userLockedClosingToken = nil
        }
        Self.synchronizeCoverTransaction(to: assetToken, on: &updated)
        // Keep persisted Moments order synchronized with newly pinned cover (without truncating Carousel)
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
        invalidateTransientExportState()
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
        statusBanner = updated.plannedMomentsCells().count >= 9 ? fzL("store.banner.hero_grid_center") : fzL("store.banner.hero_set")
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
            statusBanner = fzL("store.banner.anchor_cleared")
            return []
        }

        let violations = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "narrativeAnchor", maxLength: 64)
        if !violations.isEmpty {
            _ = triggerRollback(
                errors: violations,
                title: fzL("store.banner.anchor_blocked")
            )
            return violations
        }

        snapshot.narrativeAnchor = trimmed
        if var draft = snapshot.artboardDraft, draft.hideAutoTitle {
            draft.hideAutoTitle = false
            snapshot.artboardDraft = draft
        }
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
        statusBanner = fzL("store.banner.anchor_updated", trimmed)
        return []
    }


    func invalidateGradeUndoIfTargetMutated(_ assetToken: String) {
        if let last = gradeUndoStack.last,
           last.undoSnapshot.affectedTokens.contains(assetToken)
        {
            gradeUndoStack.removeAll()
        }
    }

    func pushUndoSnapshot(kind: UndoActionKind, label: String) {
        undoStack.append(UndoEntry(snapshot: snapshot, kind: kind, label: label))
        if undoStack.count > 12 {
            undoStack.removeFirst()
        }
    }

}
