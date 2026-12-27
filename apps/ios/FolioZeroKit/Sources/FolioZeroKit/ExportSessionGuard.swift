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

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        adaptiveArchetype: AdaptivePresentationArchetype,
        paperThemeHash: String
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.adaptiveArchetype = adaptiveArchetype
        self.paperThemeHash = paperThemeHash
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
    public let fileURLs: [URL]
    public let savedCount: Int
    public let savedAt: Date

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        adaptiveArchetype: AdaptivePresentationArchetype = .editorialZineDeck,
        paperThemeHash: String = AmbientPaperTheme.warmRicePaper.themeHash,
        fileURLs: [URL],
        savedCount: Int,
        savedAt: Date = Date()
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.adaptiveArchetype = adaptiveArchetype
        self.paperThemeHash = paperThemeHash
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


@MainActor
extension SurfaceStore {
    // MARK: - Anti-Cross-Contamination Export Session & Anti-Duplicate Save Tracking

    public var currentExportBindingKey: ExportBindingKey {
        let dna = snapshot.computedStyleDNA()
        let draft = snapshot.resolvedArtboardDraft()
        let curatedSuffix = snapshot.curatedArtboardDocument.map { "|curated:\($0.id)" } ?? ""
        let curatedDeckSuffix = snapshot.curatedArtboardDeck.map { "|deck:\($0.id):\($0.pages.count)" } ?? ""
        let pinSuffix = "|pin:\(snapshot.userLockedCoverToken ?? ""):\(snapshot.userLockedClosingToken ?? "")"
        let effectiveHash: String = {
            if snapshot.publishMode == .artboardPoster {
                return "\(dna.paperTheme.themeHash)|artboard:\(draft.draftSignature)\(pinSuffix)\(curatedSuffix)"
            }
            if snapshot.publishMode == .xiaohongshuCarousel {
                if !curatedDeckSuffix.isEmpty {
                    return "\(dna.paperTheme.themeHash)|artboard:\(draft.draftSignature)\(pinSuffix)\(curatedDeckSuffix)"
                }
                return "\(dna.paperTheme.themeHash)|deck_artboard:\(draft.draftSignature)\(pinSuffix)\(curatedSuffix)"
            }
            return dna.paperTheme.themeHash
        }()
        return ExportBindingKey(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: snapshot.publishMode,
            adaptiveArchetype: dna.archetype,
            paperThemeHash: effectiveHash
        )
    }

    /// Starts a new export task and IMMEDIATELY clears any previous pending share bundle and error state
    /// so a failed render on Project B can NEVER expose or share stale files from Project A.
    public func beginExportTask() -> (taskID: UUID, binding: ExportBindingKey) {
        let taskID = UUID()
        let binding = currentExportBindingKey
        activeExportTaskID = taskID
        pendingShareBundle = nil
        exportFailureMessage = nil
        exportPermissionDenied = false
        exportPermissionRestrictedMessage = nil
        return (taskID, binding)
    }

    /// Clears transient pending share bundle and error alerts on project/mode/revision switch.
    public func invalidateTransientExportState() {
        activeExportTaskID = nil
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
        return true
    }

    /// Records render/write failure for the active task and guarantees `pendingShareBundle` is wiped if render failed.
    public func recordExportFailure(forTaskID taskID: UUID, message: String, clearPendingBundle: Bool = true) {
        guard activeExportTaskID == taskID else { return }
        if clearPendingBundle {
            pendingShareBundle = nil
        }
        exportFailureMessage = message
    }

    /// Records Photos permission denied/restricted for the active task (only preserves bundle if it belongs to this exact task).
    public func recordExportPermissionOutcome(forTaskID taskID: UUID, denied: Bool, restrictedMessage: String?) {
        guard activeExportTaskID == taskID else { return }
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
        let dna = snapshot.computedStyleDNA()
        let draft = snapshot.resolvedArtboardDraft()
        let curatedSuffix = snapshot.curatedArtboardDocument.map { "|curated:\($0.id)" } ?? ""
        let curatedDeckSuffix = snapshot.curatedArtboardDeck.map { "|deck:\($0.id):\($0.pages.count)" } ?? ""
        let effectiveHash: String = {
            if targetMode == .artboardPoster {
                return "\(dna.paperTheme.themeHash)|artboard:\(draft.draftSignature)\(curatedSuffix)"
            }
            if targetMode == .xiaohongshuCarousel {
                if !curatedDeckSuffix.isEmpty {
                    return "\(dna.paperTheme.themeHash)\(curatedDeckSuffix)"
                }
                if draft.useAsCarouselCover {
                    return "\(dna.paperTheme.themeHash)|cover_artboard:\(draft.draftSignature)\(curatedSuffix)"
                }
            }
            return dna.paperTheme.themeHash
        }()
        return record.projectId == snapshot.tripId
            && record.projectRevision == snapshot.projectRevision
            && record.publishMode == targetMode
            && record.adaptiveArchetype == dna.archetype
            && record.paperThemeHash == effectiveHash
    }

    public func markExportSavedToPhotos(
        mode: PublishMode,
        fileURLs: [URL],
        count: Int,
        expectedBinding: ExportBindingKey? = nil
    ) {
        let current = currentExportBindingKey
        if let expectedBinding, expectedBinding != current {
            return
        }
        guard !fileURLs.isEmpty,
              fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        else {
            return
        }
        lastSavedExport = SavedExportRecord(
            projectId: current.projectId,
            projectRevision: current.projectRevision,
            publishMode: mode,
            adaptiveArchetype: current.adaptiveArchetype,
            paperThemeHash: current.paperThemeHash,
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
