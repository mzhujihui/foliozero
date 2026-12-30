import CoreGraphics
import Foundation

// MARK: - Anti-Cross-Contamination Export Session & Outbound Consent Guard

/// Strict export binding verifier preventing stale cross-project or cross-revision share contamination.
public enum ExportSessionGuard {
    public static func isBundleValidForCurrentState(
        _ bundle: RenderedExportBundle?,
        currentBinding: ExportBindingKey,
        fileManager: FileManager = .default
    ) -> Bool {
        guard let bundle,
              bundle.binding == currentBinding,
              !bundle.fileURLs.isEmpty
        else {
            return false
        }
        return bundle.fileURLs.allSatisfy { fileManager.fileExists(atPath: $0.path) }
    }
}

/// Cryptographic-style identity binding an export task / pending share bundle strictly to
/// `(projectId, projectRevision, publishMode, adaptiveArchetype, paperThemeHash)` so a failed render
/// on project B can NEVER expose or share stale files from project A.
public struct ExportBindingKey: Sendable, Equatable, Hashable {
    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    public let adaptiveArchetype: AdaptivePresentationArchetype
    public let paperThemeHash: String
    public let outputIdentity: String

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        adaptiveArchetype: AdaptivePresentationArchetype,
        paperThemeHash: String,
        outputIdentity: String = ""
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.adaptiveArchetype = adaptiveArchetype
        self.paperThemeHash = paperThemeHash
        self.outputIdentity = outputIdentity
    }
}

/// Real rendered export bundle bound to a specific export task and project state.
public struct RenderedExportBundle: Identifiable, Equatable, Sendable {
    public let id: UUID // exportTaskID
    public let binding: ExportBindingKey
    public let fileURLs: [URL]
    public let previewThumbURLs: [URL]
    public let itemCount: Int
    public let unitLabel: String

    public var mode: PublishMode { binding.publishMode }
    public var projectRevision: UInt64 { binding.projectRevision }

    public init(
        id: UUID,
        binding: ExportBindingKey,
        fileURLs: [URL],
        previewThumbURLs: [URL],
        itemCount: Int,
        unitLabel: String
    ) {
        self.id = id
        self.binding = binding
        self.fileURLs = fileURLs
        self.previewThumbURLs = previewThumbURLs
        self.itemCount = itemCount
        self.unitLabel = unitLabel
    }
}

/// Tracks the last genuinely confirmed Photos library save keyed by `(projectId, projectRevision, publishMode, archetype, paperThemeHash)`.
/// Strictly separated from transient `pendingShareBundle` so failed renders on another project never cross-contaminate.
public struct SavedExportRecord: Sendable, Equatable {
    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    public let adaptiveArchetype: AdaptivePresentationArchetype
    public let paperThemeHash: String
    public let outputIdentity: String
    public let fileURLs: [URL]
    public let savedCount: Int
    public let savedAt: Date

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        adaptiveArchetype: AdaptivePresentationArchetype = .editorialZineDeck,
        paperThemeHash: String = AmbientPaperTheme.warmRicePaper.themeHash,
        outputIdentity: String = "",
        fileURLs: [URL],
        savedCount: Int,
        savedAt: Date = Date()
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.adaptiveArchetype = adaptiveArchetype
        self.paperThemeHash = paperThemeHash
        self.outputIdentity = outputIdentity
        self.fileURLs = fileURLs
        self.savedCount = savedCount
        self.savedAt = savedAt
    }
}

/// Exact export / publish endpoint action so in-place retry re-runs the failed action verbatim.
public enum ExportActionKind: Sendable, Equatable {
    /// Direct share (WeChat merged wide spread `.spreadMerged` or split `.carouselSplit`).
    case directShare(deckShareMode: DeckShareLayoutMode)
    /// Save current publish mode artifact to Photos (Xiaohongshu split pages / poster / grid / long-form).
    case saveToPhotos(forceRepeatWrite: Bool)
    /// 4-second darkroom reveal & book-flip MP4 export.
    case revealVideo
    /// Save already-rendered 4-second reveal MP4 to Photos library.
    case saveRevealVideoToPhotos
    /// 300dpi A5 + 3mm bleed print-ready PDF export.
    case printPDF
}

/// Separates "already saved to Photos library" from "temporary share files still exist on disk".
public enum SaveExportDecision: Sendable, Equatable {
    /// Already saved and temporary files are still intact on disk -> show completion / share directly without writing Photos again.
    case alreadySavedWithFiles
    /// Already saved to Photos, but temp share files were cleaned up -> regenerate temp share files ONLY (zero extra Photos write).
    case alreadySavedRegenerateShareFilesOnly
    /// Not yet saved for current output identity, or user explicitly tapped "再存一份" -> render and write to Photos.
    case writeToPhotos
}

/// Independent request token guarding Gallery Wall quick-share without switching active project.
public struct GalleryQuickShareRequest: Sendable, Equatable {
    public let requestID: UUID
    public let projectId: String
    public let expectedOutputIdentity: String

    public init(requestID: UUID = UUID(), projectId: String, expectedOutputIdentity: String) {
        self.requestID = requestID
        self.projectId = projectId
        self.expectedOutputIdentity = expectedOutputIdentity
    }
}

/// Session-scoped immutable audit trail proving whether any sanitized text summary left this device
/// during the current app session (survives local grading/editing consent resets so Privacy UI stays 100% honest).
public struct SessionRemoteTransmissionRecord: Sendable, Equatable {
    public let host: String
    public let sentBytes: Int?
    public let frameCount: Int?
    public let confirmedDelivery: Bool
    public let recordedAt: Date

    public init(
        host: String,
        sentBytes: Int?,
        frameCount: Int?,
        confirmedDelivery: Bool,
        recordedAt: Date = Date()
    ) {
        self.host = host
        self.sentBytes = sentBytes
        self.frameCount = frameCount
        self.confirmedDelivery = confirmedDelivery
        self.recordedAt = recordedAt
    }
}

public enum OutboundTransmissionState: Sendable, Equatable {
    case localPreflight
    case blocked(reasons: [String])
    case healthCheckUnreachable(host: String, reason: String)
    case sending(host: String)
    case unconfirmedTimeout(host: String, reason: String)
    case serverConfirmed(host: String, sentBytes: Int, frameCount: Int, at: Date)

    public var statusTitle: String {
        switch self {
        case .localPreflight: return "本机运行 · 尚未联网"
        case .blocked: return "已拦下发送"
        case .healthCheckUnreachable: return "未连通服务（尚未发送摘要）"
        case .sending: return "正在发送文字信息…"
        case .unconfirmedTimeout: return "未收到响应"
        case .serverConfirmed: return "服务已响应"
        }
    }
}


@MainActor
extension SurfaceStore {
    // MARK: - Anti-Cross-Contamination Export Session & Anti-Duplicate Save Tracking

    public var currentExportBindingKey: ExportBindingKey {
        exportBindingKey(for: snapshot.publishMode)
    }

    /// Single source of truth for constructing an export / save identity binding for any publish mode.
    /// Shared identically by `beginExportTask`, `validatedShareableFileURLs`, `markExportSavedToPhotos`,
    /// and `hasAlreadySavedCurrentExport` so cover/closing pins, framing overrides, and style changes stay 100% consistent.
    public func exportBindingKey(for mode: PublishMode) -> ExportBindingKey {
        let dna = snapshot.computedStyleDNA()
        let draft = snapshot.resolvedArtboardDraft()
        let curatedSuffix = snapshot.curatedArtboardDocument.map { "|curated:\($0.id)" } ?? ""
        let curatedDeckSuffix = snapshot.curatedArtboardDeck.map { "|deck:\($0.id):\($0.pages.count)" } ?? ""
        let pinSuffix = "|pin:\(snapshot.userLockedCoverToken ?? ""):\(snapshot.userLockedClosingToken ?? "")"
        let effectiveHash: String = {
            if mode == .artboardPoster {
                return "\(dna.paperTheme.themeHash)|artboard:\(draft.draftSignature)\(pinSuffix)\(curatedSuffix)"
            }
            if mode == .xiaohongshuCarousel {
                if !curatedDeckSuffix.isEmpty {
                    return "\(dna.paperTheme.themeHash)|artboard:\(draft.draftSignature)\(pinSuffix)\(curatedDeckSuffix)"
                }
                return "\(dna.paperTheme.themeHash)|deck_artboard:\(draft.draftSignature)\(pinSuffix)\(curatedSuffix)"
            }
            return dna.paperTheme.themeHash
        }()
        let identity = FolioOutputIdentity.compute(
            from: snapshot,
            modeOverride: mode,
            assetStore: assetStore
        ).layoutIdentity
        return ExportBindingKey(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: mode,
            adaptiveArchetype: dna.archetype,
            paperThemeHash: effectiveHash,
            outputIdentity: identity
        )
    }

    /// Single source of truth for reveal-video export cache binding, mixing `currentExportBindingKey`
    /// with `FolioRevealVideoExporter.ExportConfiguration` (`includeMicroStamp` & `includePaperAudio`).
    public func revealVideoExportBindingKey(
        configuration: FolioRevealVideoExporter.ExportConfiguration = .standardVertical
    ) -> ExportBindingKey {
        let base = currentExportBindingKey
        let videoIdentity = FolioOutputIdentity.compute(
            from: snapshot,
            modeOverride: snapshot.publishMode,
            assetStore: assetStore
        ).revealVideoIdentity(configuration: configuration)
        return ExportBindingKey(
            projectId: base.projectId,
            projectRevision: base.projectRevision,
            publishMode: base.publishMode,
            adaptiveArchetype: base.adaptiveArchetype,
            paperThemeHash: "\(base.paperThemeHash)|reveal:\(configuration.optionsSignature)",
            outputIdentity: videoIdentity
        )
    }

    /// Starts a new export task and IMMEDIATELY clears any previous pending share bundle and error state
    /// so a failed render on Project B can NEVER expose or share stale files from Project A.
    public func beginExportTask(
        action: ExportActionKind = .saveToPhotos(forceRepeatWrite: false)
    ) -> (taskID: UUID, binding: ExportBindingKey) {
        let taskID = UUID()
        let binding = currentExportBindingKey
        activeExportTaskID = taskID
        activeExportAction = action
        lastFailedExportAction = nil
        pendingShareBundle = nil
        exportFailureMessage = nil
        exportPermissionDenied = false
        exportPermissionRestrictedMessage = nil
        return (taskID, binding)
    }

    /// Clears transient pending share bundle and error alerts on project/mode/revision switch.
    public func invalidateTransientExportState() {
        activeExportTaskID = nil
        activeExportAction = nil
        lastFailedExportAction = nil
        pendingShareBundle = nil
        exportFailureMessage = nil
        exportPermissionDenied = false
        exportPermissionRestrictedMessage = nil
    }

    /// Accepts a rendered export bundle ONLY when its taskID, full ExportBindingKey, and on-disk files all match.
    @discardableResult
    public func acceptRenderedExportBundle(_ bundle: RenderedExportBundle, forTaskID taskID: UUID) -> Bool {
        guard activeExportTaskID == taskID,
              bundle.id == taskID,
              bundle.binding == currentExportBindingKey,
              !bundle.fileURLs.isEmpty,
              bundle.fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        else {
            return false
        }
        pendingShareBundle = bundle
        exportFailureMessage = nil
        lastFailedExportAction = nil
        return true
    }

    /// Records render/write failure for the active task and guarantees `pendingShareBundle` is wiped if render failed.
    /// Captures `lastFailedExportAction` so in-place retry re-runs the exact failed export endpoint.
    public func recordExportFailure(forTaskID taskID: UUID, message: String, clearPendingBundle: Bool = true) {
        guard activeExportTaskID == taskID else { return }
        if clearPendingBundle {
            pendingShareBundle = nil
        }
        lastFailedExportAction = activeExportAction
        exportFailureMessage = message
    }

    /// Records Photos permission denied/restricted for the active task (only preserves bundle if it belongs to this exact task).
    public func recordExportPermissionOutcome(forTaskID taskID: UUID, denied: Bool, restrictedMessage: String?) {
        guard activeExportTaskID == taskID else { return }
        lastFailedExportAction = activeExportAction
        exportPermissionDenied = denied
        exportPermissionRestrictedMessage = restrictedMessage
    }

    /// Double-checks binding ownership and on-disk file existence before returning files to UIActivityViewController.
    public func validatedShareableFileURLs() -> [URL]? {
        let current = currentExportBindingKey
        if let pending = pendingShareBundle,
           pending.binding == current,
           !pending.fileURLs.isEmpty,
           pending.fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        {
            return pending.fileURLs
        }
        if let saved = lastSavedExport,
           saved.projectId == current.projectId,
           saved.projectRevision == current.projectRevision,
           saved.publishMode == current.publishMode,
           saved.adaptiveArchetype == current.adaptiveArchetype,
           saved.paperThemeHash == current.paperThemeHash,
           (saved.outputIdentity.isEmpty || saved.outputIdentity == current.outputIdentity),
           !saved.fileURLs.isEmpty,
           saved.fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        {
            return saved.fileURLs
        }
        return nil
    }

    public func hasAlreadySavedCurrentExport(for mode: PublishMode? = nil) -> Bool {
        let targetMode = mode ?? snapshot.publishMode
        guard let record = lastSavedExport else { return false }
        let targetBinding = exportBindingKey(for: targetMode)
        return record.projectId == targetBinding.projectId
            && record.projectRevision == targetBinding.projectRevision
            && record.publishMode == targetBinding.publishMode
            && record.adaptiveArchetype == targetBinding.adaptiveArchetype
            && record.paperThemeHash == targetBinding.paperThemeHash
            && (record.outputIdentity.isEmpty || record.outputIdentity == targetBinding.outputIdentity)
    }

    /// Evaluates whether tapping Save should reuse existing files, regenerate temp share files ONLY
    /// (never double-writing Photos), or execute a genuine Photos write.
    public func saveExportDecision(forceRepeatWrite: Bool, for mode: PublishMode? = nil) -> SaveExportDecision {
        if forceRepeatWrite {
            return .writeToPhotos
        }
        guard hasAlreadySavedCurrentExport(for: mode) else {
            return .writeToPhotos
        }
        let targetMode = mode ?? snapshot.publishMode
        if targetMode == snapshot.publishMode, let urls = validatedShareableFileURLs(), !urls.isEmpty {
            return .alreadySavedWithFiles
        }
        return .alreadySavedRegenerateShareFilesOnly
    }

    /// Refreshes temporary share file URLs on the matching `SavedExportRecord` without incrementing Photos writes.
    public func refreshSavedExportTemporaryFiles(_ fileURLs: [URL], expectedBinding: ExportBindingKey) {
        guard let existing = lastSavedExport,
              existing.projectId == expectedBinding.projectId,
              existing.projectRevision == expectedBinding.projectRevision,
              existing.publishMode == expectedBinding.publishMode,
              existing.adaptiveArchetype == expectedBinding.adaptiveArchetype,
              existing.paperThemeHash == expectedBinding.paperThemeHash,
              (existing.outputIdentity.isEmpty || existing.outputIdentity == expectedBinding.outputIdentity),
              !fileURLs.isEmpty,
              fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        else {
            return
        }
        lastFailedExportAction = nil
        lastSavedExport = SavedExportRecord(
            projectId: existing.projectId,
            projectRevision: existing.projectRevision,
            publishMode: existing.publishMode,
            adaptiveArchetype: existing.adaptiveArchetype,
            paperThemeHash: existing.paperThemeHash,
            outputIdentity: expectedBinding.outputIdentity,
            fileURLs: fileURLs,
            savedCount: existing.savedCount,
            savedAt: existing.savedAt
        )
    }

    // MARK: - Gallery Wall Quick-Share Guard (Independent Request ID, Zero Active-Project Switch)

    public func beginGalleryQuickShare(for projectId: String) -> (request: GalleryQuickShareRequest, snapshot: FolioSnapshot)? {
        guard isViewingGalleryWall,
              projectSummaries.contains(where: { $0.projectId == projectId }),
              let snap = loadPersistedSnapshot(projectId: projectId),
              !snap.eligibleFrames.isEmpty
        else {
            return nil
        }
        let identity = FolioOutputIdentity.compute(from: snap, assetStore: assetStore).layoutIdentity
        let request = GalleryQuickShareRequest(
            requestID: UUID(),
            projectId: projectId,
            expectedOutputIdentity: identity
        )
        activeGalleryQuickShareRequest = request
        return (request, snap)
    }

    public func cancelGalleryQuickShare() {
        activeGalleryQuickShareRequest = nil
    }

    /// Verifies that the quick-share completion still matches the active request ID, user is still on Gallery Wall,
    /// target project still exists with identical output identity, and all rendered files exist on disk.
    /// NEVER switches `store.snapshot` to the target project.
    public func validateGalleryQuickShareCompletion(
        request: GalleryQuickShareRequest,
        fileURLs: [URL],
        fileManager: FileManager = .default
    ) -> Bool {
        guard activeGalleryQuickShareRequest == request,
              isViewingGalleryWall,
              projectSummaries.contains(where: { $0.projectId == request.projectId }),
              !fileURLs.isEmpty,
              fileURLs.allSatisfy({ fileManager.fileExists(atPath: $0.path) }),
              let latestSnap = loadPersistedSnapshot(projectId: request.projectId)
        else {
            return false
        }
        let currentIdentity = FolioOutputIdentity.compute(from: latestSnap, assetStore: assetStore).layoutIdentity
        guard currentIdentity == request.expectedOutputIdentity else {
            return false
        }
        activeGalleryQuickShareRequest = nil
        return true
    }

    public func markExportSavedToPhotos(
        mode: PublishMode,
        fileURLs: [URL],
        count: Int,
        expectedBinding: ExportBindingKey? = nil
    ) {
        let targetBinding = exportBindingKey(for: mode)
        if let expectedBinding, expectedBinding != targetBinding {
            return
        }
        guard !fileURLs.isEmpty,
              fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        else {
            return
        }
        lastFailedExportAction = nil
        lastSavedExport = SavedExportRecord(
            projectId: targetBinding.projectId,
            projectRevision: targetBinding.projectRevision,
            publishMode: targetBinding.publishMode,
            adaptiveArchetype: targetBinding.adaptiveArchetype,
            paperThemeHash: targetBinding.paperThemeHash,
            outputIdentity: targetBinding.outputIdentity,
            fileURLs: fileURLs,
            savedCount: count
        )
    }

    public func clearSavedExportRecord() {
        lastSavedExport = nil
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

    /// Issues a single-use cryptographic ConsentGrant bound to the exact JSON bytes of the current outbound payload or upstream action.
    @discardableResult
    public func grantSessionConsent(editorialGoal: String?, actionId: String = "curate_stream") -> ConsentGrant? {
        snapshot.userConfirmedAudit = true
        if actionId == "relayout_narrative" || actionId == "relayout_artboard" || actionId == "relayout_artboard_deck" {
            let prompt = (editorialGoal?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? editorialGoal!.trimmingCharacters(in: .whitespacesAndNewlines)
                : "按画面语义自由现画零印画报，不套固定模板，严格保留已钉住的主角照片与调色参数"
            let (wireData, violations) = PrivacyFirewall.encodeAndValidateRelayoutAction(
                threadId: snapshot.threadId,
                surfaceId: snapshot.surfaceId,
                prompt: prompt,
                actionId: actionId,
                userConfirmed: true
            )
            guard violations.isEmpty, let wireData else {
                activeConsentGrant = nil
                refreshAuditReport()
                return nil
            }
            let grant = PrivacyFirewall.issueConsentGrant(
                host: normalizedServerHost,
                actionId: actionId,
                wireData: wireData,
                frameCount: snapshot.eligibleFrames.count
            )
            activeConsentGrant = grant
            refreshAuditReport()
            return grant
        }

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
        if actionId == "relayout_narrative" || actionId == "relayout_artboard" || actionId == "relayout_artboard_deck" {
            let prompt = (editorialGoal?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? editorialGoal!.trimmingCharacters(in: .whitespacesAndNewlines)
                : "按画面语义自由现画零印画报，不套固定模板，严格保留已钉住的主角照片与调色参数"
            let (wireData, violations) = PrivacyFirewall.encodeAndValidateRelayoutAction(
                threadId: snapshot.threadId,
                surfaceId: snapshot.surfaceId,
                prompt: prompt,
                actionId: actionId,
                userConfirmed: true
            )
            guard violations.isEmpty, let wireData else { return false }
            return PrivacyFirewall.verifyConsentGrant(
                grant,
                host: normalizedServerHost,
                actionId: actionId,
                wireData: wireData
            ).isEmpty
        }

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

    func invalidateSessionConsent() {
        activeConsentGrant = nil
        if case .serverConfirmed = outboundState {
            outboundState = .localPreflight
        }
    }


    func refreshAuditReport() {
        lastAuditReport = Self.buildAuditReport(for: snapshot)
    }

    static func buildAuditReport(for snap: FolioSnapshot) -> PrivacyAuditReport {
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

}
