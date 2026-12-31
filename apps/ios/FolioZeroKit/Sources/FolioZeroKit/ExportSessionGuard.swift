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

    /// Resolves an in-place retry dispatch strictly from a non-nil `failedAction`.
    /// When `failedAction` is missing (e.g. already cleared by a late PhotoKit settlement),
    /// returns `nil` so retry NEVER falls back to saving image plates by mistake.
    public static func resolveRetryDispatch(
        failedAction: ExportActionKind?,
        failedRequestID: UUID?
    ) -> (action: ExportActionKind, requestID: UUID?)? {
        guard let failedAction else { return nil }
        return (failedAction, failedRequestID)
    }
}

/// Exact artifact variant exported for a publish mode, strictly isolating per-page carousel saves
/// from merged wide cross-spread chat shares so receipts and shareable files can never cross-contaminate.
public enum ExportArtifactKind: String, Sendable, Equatable, Hashable {
    case carouselSplitPages
    case spreadMergedPlates
    case singlePlate
    case momentsGridTiles
    case longFormPoster
    case desktopMockupImage

    public static func defaultKind(for mode: PublishMode) -> ExportArtifactKind {
        resolve(publishMode: mode, deckShareMode: .carouselSplit)
    }

    public static func resolve(
        publishMode: PublishMode,
        deckShareMode: DeckShareLayoutMode
    ) -> ExportArtifactKind {
        switch publishMode {
        case .xiaohongshuCarousel:
            return deckShareMode == .spreadMerged ? .spreadMergedPlates : .carouselSplitPages
        case .artboardPoster:
            return .singlePlate
        case .momentsGrid:
            return .momentsGridTiles
        case .longFormZine:
            return .longFormPoster
        }
    }

    public var deckShareLayoutMode: DeckShareLayoutMode {
        self == .spreadMergedPlates ? .spreadMerged : .carouselSplit
    }

    public var unitLabel: String {
        switch self {
        case .carouselSplitPages: return fzL("export.unit.zine_page")
        case .spreadMergedPlates: return fzL("export.unit.spread")
        case .singlePlate: return fzL("export.unit.poster_hd")
        case .momentsGridTiles: return fzL("export.unit.grid")
        case .longFormPoster: return fzL("export.unit.strip_hd")
        case .desktopMockupImage: return fzL("export.unit.mockup")
        }
    }
}

/// Cryptographic-style identity binding an export task / pending share bundle strictly to
/// `(projectId, projectRevision, publishMode, adaptiveArchetype, paperThemeHash, artifactKind)` so a failed render
/// on project B or a merged-spread share can NEVER cross-contaminate per-page save receipts or files.
public struct ExportBindingKey: Sendable, Equatable, Hashable {
    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    public let adaptiveArchetype: AdaptivePresentationArchetype
    public let paperThemeHash: String
    public let outputIdentity: String
    public let artifactKind: ExportArtifactKind

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        adaptiveArchetype: AdaptivePresentationArchetype,
        paperThemeHash: String,
        outputIdentity: String = "",
        artifactKind: ExportArtifactKind? = nil
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.adaptiveArchetype = adaptiveArchetype
        self.paperThemeHash = paperThemeHash
        self.outputIdentity = outputIdentity
        self.artifactKind = artifactKind ?? ExportArtifactKind.defaultKind(for: publishMode)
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

/// Tracks the last genuinely confirmed Photos library save keyed by `(projectId, projectRevision, publishMode, archetype, paperThemeHash, artifactKind)`.
/// Strictly separated from transient `pendingShareBundle` so failed renders or merged-spread shares never cross-contaminate.
public struct SavedExportRecord: Sendable, Equatable {
    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    public let adaptiveArchetype: AdaptivePresentationArchetype
    public let paperThemeHash: String
    public let outputIdentity: String
    public let artifactKind: ExportArtifactKind
    public let unitLabel: String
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
        artifactKind: ExportArtifactKind? = nil,
        unitLabel: String? = nil,
        fileURLs: [URL],
        savedCount: Int,
        savedAt: Date = Date()
    ) {
        let resolvedKind = artifactKind ?? ExportArtifactKind.defaultKind(for: publishMode)
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.adaptiveArchetype = adaptiveArchetype
        self.paperThemeHash = paperThemeHash
        self.outputIdentity = outputIdentity
        self.artifactKind = resolvedKind
        self.unitLabel = unitLabel ?? resolvedKind.unitLabel
        self.fileURLs = fileURLs
        self.savedCount = savedCount
        self.savedAt = savedAt
    }

    public func matches(binding: ExportBindingKey) -> Bool {
        projectId == binding.projectId
            && projectRevision == binding.projectRevision
            && publishMode == binding.publishMode
            && adaptiveArchetype == binding.adaptiveArchetype
            && paperThemeHash == binding.paperThemeHash
            && artifactKind == binding.artifactKind
            && (outputIdentity.isEmpty || binding.outputIdentity.isEmpty || outputIdentity == binding.outputIdentity)
    }
}

/// Idempotency ledger state for PhotoKit library writes keyed by `ExportBindingKey`.
public enum PhotosLibraryCommitState: Sendable, Equatable {
    /// Already submitted to `PHPhotoLibrary.performChanges`; not yet failed (covers local cancel or 25s timeout window).
    case submittedInFlight(fileURLs: [URL], expectedCount: Int, submittedAt: Date)
    /// Confirmed written to Photos library (including late confirmations arriving after local cancel/timeout).
    case confirmedSaved(SavedExportRecord)
}

/// Per-save-request idempotency state keyed by a single logical user save request UUID.
/// Even explicit "再存一份" (`forceRepeatWrite: true`) and reveal-video saves receive their own `requestID`:
/// - An in-place retry reuses the SAME `requestID` -> blocked if that request is already in-flight or confirmed saved.
/// - A brand-new explicit tap on "再存一份" mints a NEW `requestID` -> allowed to write an intentional extra copy.
public enum PhotosSaveRequestCommitState: Sendable, Equatable {
    case submittedInFlight(binding: ExportBindingKey, submittedAt: Date)
    case confirmedSaved(binding: ExportBindingKey, savedAt: Date)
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
    /// Save rendered WeChat merged wide cross-spread plates to Photos library (strictly isolated from split pages & reveal video).
    case saveSpreadImagesToPhotos
    /// 300dpi A5 + 3mm bleed print-ready PDF export.
    case printPDF
    /// 4:5 (2048x2560) physical tabletop magazine mockup PNG export for Xiaohongshu / social sharing.
    case desktopMockup
    /// Save rendered 4:5 tabletop mockup PNG to Photos library (isolated from split pages & spreads).
    case saveDesktopMockupToPhotos
}

/// Separates "already saved to Photos library" from "temporary share files still exist on disk"
/// and guards in-flight PhotoKit submissions against accidental duplicate writes after cancel/timeout.
public enum SaveExportDecision: Sendable, Equatable {
    /// Already saved and temporary files are still intact on disk -> show completion / share directly without writing Photos again.
    case alreadySavedWithFiles
    /// Already saved to Photos, but temp share files were cleaned up -> regenerate temp share files ONLY (zero extra Photos write).
    case alreadySavedRegenerateShareFilesOnly
    /// PhotoKit write was already submitted for this exact binding (e.g. cancelled locally or timed out waiting) -> block silent duplicate write.
    case alreadySubmittedPendingConfirmation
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
        case .localPreflight: return fzL("outbound.local_preflight")
        case .blocked: return fzL("outbound.blocked")
        case .healthCheckUnreachable: return fzL("outbound.unreachable")
        case .sending: return fzL("outbound.sending")
        case .unconfirmedTimeout: return fzL("outbound.timeout")
        case .serverConfirmed: return fzL("outbound.confirmed")
        }
    }
}


@MainActor
extension SurfaceStore {
    // MARK: - Anti-Cross-Contamination Export Session & Anti-Duplicate Save Tracking

    public var currentExportBindingKey: ExportBindingKey {
        exportBindingKey(for: snapshot.publishMode, deckShareMode: .carouselSplit)
    }

    /// Single source of truth for constructing an export / save identity binding for any publish mode & artifact kind.
    /// Shared identically by `beginExportTask`, `validatedShareableFileURLs`, `markExportSavedToPhotos`,
    /// and `hasAlreadySavedCurrentExport` so cover/closing pins, framing overrides, style changes,
    /// and split-vs-spread variants stay 100% isolated and consistent.
    public func exportBindingKey(
        for mode: PublishMode,
        deckShareMode: DeckShareLayoutMode = .carouselSplit
    ) -> ExportBindingKey {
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
            outputIdentity: identity,
            artifactKind: ExportArtifactKind.resolve(publishMode: mode, deckShareMode: deckShareMode)
        )
    }

    public func exportBindingKey(for action: ExportActionKind) -> ExportBindingKey {
        switch action {
        case .directShare(let deckShareMode):
            return exportBindingKey(for: snapshot.publishMode, deckShareMode: deckShareMode)
        case .saveSpreadImagesToPhotos:
            return spreadImagesExportBindingKey()
        case .printPDF:
            return printPDFExportBindingKey()
        case .desktopMockup, .saveDesktopMockupToPhotos:
            return desktopMockupExportBindingKey()
        case .saveToPhotos, .revealVideo, .saveRevealVideoToPhotos:
            return exportBindingKey(for: snapshot.publishMode, deckShareMode: .carouselSplit)
        }
    }

    /// Single source of truth for WeChat cross-spread merged plates Photos save & preview cache binding.
    /// Always carries `.spreadMergedPlates` in multi-page carousel mode so it NEVER collides with `.carouselSplitPages` or reveal video.
    public func spreadImagesExportBindingKey() -> ExportBindingKey {
        exportBindingKey(for: snapshot.publishMode, deckShareMode: .spreadMerged)
    }

    /// Single source of truth for 4:5 tabletop editorial mockup preview cache & Photos save binding,
    /// strictly isolated from split-page saves, WeChat spreads, PDF, and reveal video.
    public func desktopMockupExportBindingKey() -> ExportBindingKey {
        let base = currentExportBindingKey
        return ExportBindingKey(
            projectId: base.projectId,
            projectRevision: base.projectRevision,
            publishMode: base.publishMode,
            adaptiveArchetype: base.adaptiveArchetype,
            paperThemeHash: "\(base.paperThemeHash)|desktop_mockup",
            outputIdentity: "\(base.outputIdentity)|desktop_mockup",
            artifactKind: .desktopMockupImage
        )
    }

    /// Single source of truth for A5 Print PDF preview cache binding, isolated from image/video bindings.
    public func printPDFExportBindingKey() -> ExportBindingKey {
        let base = currentExportBindingKey
        return ExportBindingKey(
            projectId: base.projectId,
            projectRevision: base.projectRevision,
            publishMode: base.publishMode,
            adaptiveArchetype: base.adaptiveArchetype,
            paperThemeHash: "\(base.paperThemeHash)|print_pdf",
            outputIdentity: "\(base.outputIdentity)|print_pdf",
            artifactKind: base.artifactKind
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
            outputIdentity: videoIdentity,
            artifactKind: base.artifactKind
        )
    }

    /// Starts a new export task and IMMEDIATELY clears any previous pending share bundle and error state
    /// so a failed render on Project B can NEVER expose or share stale files from Project A.
    public func beginExportTask(
        action: ExportActionKind = .saveToPhotos(forceRepeatWrite: false),
        saveRequestID: UUID? = nil
    ) -> (taskID: UUID, binding: ExportBindingKey) {
        let taskID = UUID()
        let binding = exportBindingKey(for: action)
        activeExportTaskID = taskID
        activeSaveRequestID = saveRequestID
        activeExportAction = action
        isExportBusy = true
        lastFailedExportAction = nil
        lastFailedSaveRequestID = nil
        pendingShareBundle = nil
        exportFailureMessage = nil
        exportPermissionDenied = false
        exportPermissionRestrictedMessage = nil
        return (taskID, binding)
    }

    /// Marks the active export task as no longer busy while preserving `activeExportTaskID`
    /// so immediate completion acceptance or error recording for that exact task stays atomic.
    public func markExportBusyFinished(forTaskID taskID: UUID) {
        if activeExportTaskID == taskID || (activeExportTaskID == nil && activeGalleryQuickShareRequest == nil) {
            isExportBusy = false
        }
    }

    /// Clears transient pending share bundle, busy state, and error alerts on project/mode/revision/gallery switch.
    public func invalidateTransientExportState() {
        activeExportTaskID = nil
        activeSaveRequestID = nil
        activeExportAction = nil
        isExportBusy = activeGalleryQuickShareRequest != nil
        lastFailedExportAction = nil
        lastFailedSaveRequestID = nil
        pendingShareBundle = nil
        exportFailureMessage = nil
        exportPermissionDenied = false
        exportPermissionRestrictedMessage = nil
    }

    /// Accepts a rendered export bundle ONLY when its taskID, full ExportBindingKey (including artifactKind), and on-disk files all match.
    @discardableResult
    public func acceptRenderedExportBundle(_ bundle: RenderedExportBundle, forTaskID taskID: UUID) -> Bool {
        let expected = exportBindingKey(
            for: bundle.binding.publishMode,
            deckShareMode: bundle.binding.artifactKind.deckShareLayoutMode
        )
        guard activeExportTaskID == taskID,
              bundle.id == taskID,
              bundle.binding.publishMode == snapshot.publishMode,
              bundle.binding == expected,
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
    /// Captures `lastFailedExportAction` and `lastFailedSaveRequestID` so in-place retry re-runs with the exact request ID.
    public func recordExportFailure(forTaskID taskID: UUID, message: String, clearPendingBundle: Bool = true) {
        guard activeExportTaskID == taskID else { return }
        if clearPendingBundle {
            pendingShareBundle = nil
        }
        lastFailedExportAction = activeExportAction
        lastFailedSaveRequestID = activeSaveRequestID
        exportFailureMessage = message
    }

    /// Records Photos permission denied/restricted for the active task (only preserves bundle if it belongs to this exact task).
    public func recordExportPermissionOutcome(forTaskID taskID: UUID, denied: Bool, restrictedMessage: String?) {
        guard activeExportTaskID == taskID else { return }
        lastFailedExportAction = activeExportAction
        lastFailedSaveRequestID = activeSaveRequestID
        exportPermissionDenied = denied
        exportPermissionRestrictedMessage = restrictedMessage
    }

    /// Double-checks binding ownership (including `artifactKind`) and on-disk file existence before returning files to UIActivityViewController.
    /// Strictly isolates per-page carousel files (`.carouselSplit`) from merged wide cross-spread plates (`.spreadMerged`).
    public func validatedShareableFileURLs(
        deckShareMode: DeckShareLayoutMode = .carouselSplit,
        fileManager: FileManager = .default
    ) -> [URL]? {
        let expected = exportBindingKey(for: snapshot.publishMode, deckShareMode: deckShareMode)
        if let pending = pendingShareBundle,
           pending.binding == expected,
           !pending.fileURLs.isEmpty,
           pending.fileURLs.allSatisfy({ fileManager.fileExists(atPath: $0.path) })
        {
            return pending.fileURLs
        }
        if let saved = resolvedSavedExportRecord(for: expected),
           !saved.fileURLs.isEmpty,
           saved.fileURLs.allSatisfy({ fileManager.fileExists(atPath: $0.path) })
        {
            return saved.fileURLs
        }
        return nil
    }

    /// Strictly returns the verified on-disk files from the confirmed Photos save for the current publish mode,
    /// NEVER mixing in a separate `.spreadMerged` direct-share bundle.
    public func validatedSavedPhotosShareFileURLs(fileManager: FileManager = .default) -> [URL]? {
        let expected = exportBindingKey(for: snapshot.publishMode, deckShareMode: .carouselSplit)
        guard let saved = resolvedSavedExportRecord(for: expected),
              !saved.fileURLs.isEmpty,
              saved.fileURLs.allSatisfy({ fileManager.fileExists(atPath: $0.path) })
        else {
            return nil
        }
        return saved.fileURLs
    }

    /// Returns the authoritative `SavedExportRecord` for a binding (checking both `lastSavedExport` and the commit ledger).
    public func resolvedSavedExportRecord(for binding: ExportBindingKey) -> SavedExportRecord? {
        if let record = lastSavedExport, record.matches(binding: binding) {
            return record
        }
        if case .confirmedSaved(let record) = photosCommitStateByBinding[binding],
           record.matches(binding: binding)
        {
            return record
        }
        return nil
    }

    /// Records that a PhotoKit `performChanges` write was submitted for `binding` (and optional per-save `requestID`).
    /// Persists across local cancellation and timeout so retries — including retries of explicit "再存一份" — never duplicate-write Photos.
    public func recordPhotoLibraryCommitStarted(
        binding: ExportBindingKey,
        fileURLs: [URL],
        expectedCount: Int,
        requestID: UUID? = nil,
        submittedAt: Date = Date()
    ) {
        if let requestID {
            if case .confirmedSaved = photosCommitStateByRequestID[requestID] {
                // Keep already-confirmed status for this request ID
            } else {
                photosCommitStateByRequestID[requestID] = .submittedInFlight(
                    binding: binding,
                    submittedAt: submittedAt
                )
            }
        }
        if case .confirmedSaved = photosCommitStateByBinding[binding] {
            return
        }
        photosCommitStateByBinding[binding] = .submittedInFlight(
            fileURLs: fileURLs,
            expectedCount: max(1, expectedCount),
            submittedAt: submittedAt
        )
        photosCommitLedgerVersion &+= 1
    }

    /// Records the genuine PhotoKit completion outcome (even if the user cancelled locally or a 25s timeout fired earlier).
    /// - `succeeded == true`: promotes both per-request and per-binding idempotency ledgers to `.confirmedSaved`,
    ///   syncs `lastSavedExport`, and clears any matching stale timeout/failure banner so UI returns to the saved receipt.
    /// - `succeeded == false`: clears only `.submittedInFlight` so genuinely failed writes remain retryable.
    /// Returns `true` if a matching stale failure banner was cleared on late success.
    @discardableResult
    public func recordPhotoLibraryCommitSettled(
        binding: ExportBindingKey,
        fileURLs: [URL],
        savedCount: Int?,
        succeeded: Bool,
        requestID: UUID? = nil,
        fileManager: FileManager = .default
    ) -> Bool {
        if succeeded {
            if let requestID {
                photosCommitStateByRequestID[requestID] = .confirmedSaved(binding: binding, savedAt: Date())
            }
            let count = max(1, savedCount ?? fileURLs.count)
            let record = SavedExportRecord(
                projectId: binding.projectId,
                projectRevision: binding.projectRevision,
                publishMode: binding.publishMode,
                adaptiveArchetype: binding.adaptiveArchetype,
                paperThemeHash: binding.paperThemeHash,
                outputIdentity: binding.outputIdentity,
                artifactKind: binding.artifactKind,
                unitLabel: binding.artifactKind.unitLabel,
                fileURLs: fileURLs,
                savedCount: count
            )
            photosCommitStateByBinding[binding] = .confirmedSaved(record)
            let liveBinding = exportBindingKey(
                for: snapshot.publishMode,
                deckShareMode: binding.artifactKind.deckShareLayoutMode
            )
            var clearedStaleFailure = false
            if binding == liveBinding {
                let isMatchingPhotoFailure: Bool = {
                    guard case .saveToPhotos = lastFailedExportAction else { return false }
                    if let requestID, let failedReq = lastFailedSaveRequestID {
                        return failedReq == requestID
                    }
                    return true
                }()
                if isMatchingPhotoFailure {
                    clearedStaleFailure = (exportFailureMessage != nil
                        || exportPermissionDenied
                        || exportPermissionRestrictedMessage != nil)
                    lastFailedExportAction = nil
                    lastFailedSaveRequestID = nil
                    exportFailureMessage = nil
                    exportPermissionDenied = false
                    exportPermissionRestrictedMessage = nil
                }
                if !fileURLs.isEmpty, fileURLs.allSatisfy({ fileManager.fileExists(atPath: $0.path) }) {
                    lastSavedExport = record
                } else if lastSavedExport == nil || !(lastSavedExport?.matches(binding: binding) ?? false) {
                    lastSavedExport = record
                }
            }
            photosCommitLedgerVersion &+= 1
            return clearedStaleFailure
        } else {
            if let requestID, case .submittedInFlight = photosCommitStateByRequestID[requestID] {
                photosCommitStateByRequestID.removeValue(forKey: requestID)
            }
            if case .submittedInFlight = photosCommitStateByBinding[binding] {
                photosCommitStateByBinding.removeValue(forKey: binding)
            }
            photosCommitLedgerVersion &+= 1
            return false
        }
    }

    /// Evaluates per-request + per-binding idempotency for saving a 5.8s reveal MP4 to Photos.
    public func revealVideoSaveDecision(
        for binding: ExportBindingKey,
        saveRequestID: UUID? = nil
    ) -> SaveExportDecision {
        if let saveRequestID, let reqState = photosCommitStateByRequestID[saveRequestID] {
            switch reqState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                return .alreadySavedWithFiles
            }
        }
        if let bindingState = photosCommitStateByBinding[binding] {
            switch bindingState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                return .alreadySavedWithFiles
            }
        }
        return .writeToPhotos
    }

    /// Records that a reveal-video PhotoKit commit was submitted for `binding` and `requestID`.
    public func recordRevealVideoCommitStarted(
        binding: ExportBindingKey,
        fileURL: URL,
        requestID: UUID,
        submittedAt: Date = Date()
    ) {
        if case .confirmedSaved = photosCommitStateByRequestID[requestID] {
            // Preserve confirmed status
        } else {
            photosCommitStateByRequestID[requestID] = .submittedInFlight(
                binding: binding,
                submittedAt: submittedAt
            )
        }
        if case .confirmedSaved = photosCommitStateByBinding[binding] {
            return
        }
        photosCommitStateByBinding[binding] = .submittedInFlight(
            fileURLs: [fileURL],
            expectedCount: 1,
            submittedAt: submittedAt
        )
        photosCommitLedgerVersion &+= 1
    }

    /// Records the genuine PhotoKit outcome for a reveal-video save without overwriting the image-edition `lastSavedExport` receipt.
    /// When a late success matches the currently displayed timeout/failure request, clears the stale failure banner too.
    /// Returns `true` if a matching stale failure banner was cleared on late success.
    @discardableResult
    public func recordRevealVideoCommitSettled(
        binding: ExportBindingKey,
        fileURL: URL,
        requestID: UUID,
        succeeded: Bool
    ) -> Bool {
        if succeeded {
            let now = Date()
            photosCommitStateByRequestID[requestID] = .confirmedSaved(binding: binding, savedAt: now)
            let record = SavedExportRecord(
                projectId: binding.projectId,
                projectRevision: binding.projectRevision,
                publishMode: binding.publishMode,
                adaptiveArchetype: binding.adaptiveArchetype,
                paperThemeHash: binding.paperThemeHash,
                outputIdentity: binding.outputIdentity,
                artifactKind: binding.artifactKind,
                unitLabel: fzL("export.unit.reel"),
                fileURLs: [fileURL],
                savedCount: 1,
                savedAt: now
            )
            photosCommitStateByBinding[binding] = .confirmedSaved(record)
            let matchesFailedVideoRequest = (lastFailedExportAction == .saveRevealVideoToPhotos)
                && (lastFailedSaveRequestID == nil || lastFailedSaveRequestID == requestID)
            if matchesFailedVideoRequest {
                let hadBanner = (exportFailureMessage != nil
                    || exportPermissionDenied
                    || exportPermissionRestrictedMessage != nil)
                lastFailedExportAction = nil
                lastFailedSaveRequestID = nil
                exportFailureMessage = nil
                exportPermissionDenied = false
                exportPermissionRestrictedMessage = nil
                photosCommitLedgerVersion &+= 1
                return hadBanner
            }
            photosCommitLedgerVersion &+= 1
            return false
        } else {
            if case .submittedInFlight = photosCommitStateByRequestID[requestID] {
                photosCommitStateByRequestID.removeValue(forKey: requestID)
            }
            if case .submittedInFlight = photosCommitStateByBinding[binding] {
                photosCommitStateByBinding.removeValue(forKey: binding)
            }
            photosCommitLedgerVersion &+= 1
            return false
        }
    }

    /// Evaluates per-request + per-binding idempotency for saving WeChat merged wide cross-spread plates to Photos.
    /// Strictly isolated from Xiaohongshu split-page saves (`.carouselSplitPages`) and reveal-video saves.
    public func spreadImagesSaveDecision(
        for binding: ExportBindingKey,
        saveRequestID: UUID? = nil
    ) -> SaveExportDecision {
        if let saveRequestID, let reqState = photosCommitStateByRequestID[saveRequestID] {
            switch reqState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                return .alreadySavedWithFiles
            }
        }
        if let bindingState = photosCommitStateByBinding[binding] {
            switch bindingState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                return .alreadySavedWithFiles
            }
        }
        return .writeToPhotos
    }

    /// Records that a WeChat cross-spread Photos write was submitted for `binding` and `requestID`.
    public func recordSpreadImagesCommitStarted(
        binding: ExportBindingKey,
        fileURLs: [URL],
        expectedCount: Int,
        requestID: UUID,
        submittedAt: Date = Date()
    ) {
        if case .confirmedSaved = photosCommitStateByRequestID[requestID] {
            // Preserve confirmed status
        } else {
            photosCommitStateByRequestID[requestID] = .submittedInFlight(
                binding: binding,
                submittedAt: submittedAt
            )
        }
        if case .confirmedSaved = photosCommitStateByBinding[binding] {
            photosCommitLedgerVersion &+= 1
            return
        }
        photosCommitStateByBinding[binding] = .submittedInFlight(
            fileURLs: fileURLs,
            expectedCount: max(1, expectedCount),
            submittedAt: submittedAt
        )
        photosCommitLedgerVersion &+= 1
    }

    /// Records the genuine PhotoKit outcome for a WeChat cross-spread save without overwriting the split-page `lastSavedExport` receipt.
    /// Clears any matching stale timeout/failure banner when a late success arrives.
    @discardableResult
    public func recordSpreadImagesCommitSettled(
        binding: ExportBindingKey,
        fileURLs: [URL],
        savedCount: Int?,
        requestID: UUID,
        succeeded: Bool
    ) -> Bool {
        if succeeded {
            let now = Date()
            photosCommitStateByRequestID[requestID] = .confirmedSaved(binding: binding, savedAt: now)
            let record = SavedExportRecord(
                projectId: binding.projectId,
                projectRevision: binding.projectRevision,
                publishMode: binding.publishMode,
                adaptiveArchetype: binding.adaptiveArchetype,
                paperThemeHash: binding.paperThemeHash,
                outputIdentity: binding.outputIdentity,
                artifactKind: binding.artifactKind,
                unitLabel: binding.artifactKind.unitLabel,
                fileURLs: fileURLs,
                savedCount: max(1, savedCount ?? fileURLs.count),
                savedAt: now
            )
            photosCommitStateByBinding[binding] = .confirmedSaved(record)
            let matchesFailedSpreadRequest = (lastFailedExportAction == .saveSpreadImagesToPhotos)
                && (lastFailedSaveRequestID == nil || lastFailedSaveRequestID == requestID)
            if matchesFailedSpreadRequest {
                let hadBanner = (exportFailureMessage != nil
                    || exportPermissionDenied
                    || exportPermissionRestrictedMessage != nil)
                lastFailedExportAction = nil
                lastFailedSaveRequestID = nil
                exportFailureMessage = nil
                exportPermissionDenied = false
                exportPermissionRestrictedMessage = nil
                photosCommitLedgerVersion &+= 1
                return hadBanner
            }
            photosCommitLedgerVersion &+= 1
            return false
        } else {
            if case .submittedInFlight = photosCommitStateByRequestID[requestID] {
                photosCommitStateByRequestID.removeValue(forKey: requestID)
            }
            if case .submittedInFlight = photosCommitStateByBinding[binding] {
                photosCommitStateByBinding.removeValue(forKey: binding)
            }
            photosCommitLedgerVersion &+= 1
            return false
        }
    }

    /// Evaluates per-request + per-binding idempotency for saving a 4:5 tabletop mockup PNG to Photos.
    public func desktopMockupSaveDecision(
        for binding: ExportBindingKey,
        saveRequestID: UUID? = nil
    ) -> SaveExportDecision {
        if let saveRequestID, let reqState = photosCommitStateByRequestID[saveRequestID] {
            switch reqState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                return .alreadySavedWithFiles
            }
        }
        if let bindingState = photosCommitStateByBinding[binding] {
            switch bindingState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                return .alreadySavedWithFiles
            }
        }
        return .writeToPhotos
    }

    /// Records that a tabletop mockup PhotoKit commit was submitted for `binding` and `requestID`.
    public func recordDesktopMockupCommitStarted(
        binding: ExportBindingKey,
        fileURL: URL,
        requestID: UUID,
        submittedAt: Date = Date()
    ) {
        if case .confirmedSaved = photosCommitStateByRequestID[requestID] {
            // Preserve confirmed status
        } else {
            photosCommitStateByRequestID[requestID] = .submittedInFlight(
                binding: binding,
                submittedAt: submittedAt
            )
        }
        if case .confirmedSaved = photosCommitStateByBinding[binding] {
            photosCommitLedgerVersion &+= 1
            return
        }
        photosCommitStateByBinding[binding] = .submittedInFlight(
            fileURLs: [fileURL],
            expectedCount: 1,
            submittedAt: submittedAt
        )
        photosCommitLedgerVersion &+= 1
    }

    /// Records the genuine PhotoKit outcome for a tabletop mockup save without overwriting split-page receipts.
    @discardableResult
    public func recordDesktopMockupCommitSettled(
        binding: ExportBindingKey,
        fileURL: URL,
        requestID: UUID,
        succeeded: Bool
    ) -> Bool {
        if succeeded {
            let now = Date()
            photosCommitStateByRequestID[requestID] = .confirmedSaved(binding: binding, savedAt: now)
            let record = SavedExportRecord(
                projectId: binding.projectId,
                projectRevision: binding.projectRevision,
                publishMode: binding.publishMode,
                adaptiveArchetype: binding.adaptiveArchetype,
                paperThemeHash: binding.paperThemeHash,
                outputIdentity: binding.outputIdentity,
                artifactKind: .desktopMockupImage,
                unitLabel: fzL("export.unit.mockup"),
                fileURLs: [fileURL],
                savedCount: 1,
                savedAt: now
            )
            photosCommitStateByBinding[binding] = .confirmedSaved(record)
            let matchesFailedMockupRequest = (lastFailedExportAction == .saveDesktopMockupToPhotos)
                && (lastFailedSaveRequestID == nil || lastFailedSaveRequestID == requestID)
            if matchesFailedMockupRequest {
                let hadBanner = (exportFailureMessage != nil
                    || exportPermissionDenied
                    || exportPermissionRestrictedMessage != nil)
                lastFailedExportAction = nil
                lastFailedSaveRequestID = nil
                exportFailureMessage = nil
                exportPermissionDenied = false
                exportPermissionRestrictedMessage = nil
                photosCommitLedgerVersion &+= 1
                return hadBanner
            }
            photosCommitLedgerVersion &+= 1
            return false
        } else {
            if case .submittedInFlight = photosCommitStateByRequestID[requestID] {
                photosCommitStateByRequestID.removeValue(forKey: requestID)
            }
            if case .submittedInFlight = photosCommitStateByBinding[binding] {
                photosCommitStateByBinding.removeValue(forKey: binding)
            }
            photosCommitLedgerVersion &+= 1
            return false
        }
    }

    public func hasInFlightPhotoLibraryCommit(for mode: PublishMode? = nil) -> Bool {
        let targetMode = mode ?? snapshot.publishMode
        let targetBinding = exportBindingKey(for: targetMode, deckShareMode: .carouselSplit)
        if case .submittedInFlight = photosCommitStateByBinding[targetBinding] {
            return true
        }
        return false
    }

    public func hasAlreadySavedCurrentExport(for mode: PublishMode? = nil) -> Bool {
        let targetMode = mode ?? snapshot.publishMode
        let targetBinding = exportBindingKey(for: targetMode, deckShareMode: .carouselSplit)
        return resolvedSavedExportRecord(for: targetBinding) != nil
    }

    /// Evaluates whether tapping Save should reuse existing files, regenerate temp share files ONLY
    /// (never double-writing Photos), block an already-submitted in-flight PhotoKit write (including retries of "再存一份"),
    /// or execute a genuine Photos write.
    public func saveExportDecision(
        forceRepeatWrite: Bool,
        for mode: PublishMode? = nil,
        saveRequestID: UUID? = nil
    ) -> SaveExportDecision {
        let targetMode = mode ?? snapshot.publishMode
        // Per-save-request idempotency takes top precedence even when `forceRepeatWrite == true`
        // so retrying a timed-out "再存一份" request NEVER writes a duplicate copy.
        if let saveRequestID, let requestState = photosCommitStateByRequestID[saveRequestID] {
            switch requestState {
            case .submittedInFlight:
                return .alreadySubmittedPendingConfirmation
            case .confirmedSaved:
                if targetMode == snapshot.publishMode,
                   let urls = validatedSavedPhotosShareFileURLs(),
                   !urls.isEmpty
                {
                    return .alreadySavedWithFiles
                }
                return .alreadySavedRegenerateShareFilesOnly
            }
        }
        if forceRepeatWrite {
            return .writeToPhotos
        }
        if hasAlreadySavedCurrentExport(for: targetMode) {
            if targetMode == snapshot.publishMode,
               let urls = validatedSavedPhotosShareFileURLs(),
               !urls.isEmpty
            {
                return .alreadySavedWithFiles
            }
            return .alreadySavedRegenerateShareFilesOnly
        }
        if hasInFlightPhotoLibraryCommit(for: targetMode) {
            return .alreadySubmittedPendingConfirmation
        }
        return .writeToPhotos
    }

    /// Refreshes temporary share file URLs on the matching `SavedExportRecord` without incrementing Photos writes.
    public func refreshSavedExportTemporaryFiles(_ fileURLs: [URL], expectedBinding: ExportBindingKey) {
        guard let existing = resolvedSavedExportRecord(for: expectedBinding),
              !fileURLs.isEmpty,
              fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        else {
            return
        }
        lastFailedExportAction = nil
        let refreshed = SavedExportRecord(
            projectId: existing.projectId,
            projectRevision: existing.projectRevision,
            publishMode: existing.publishMode,
            adaptiveArchetype: existing.adaptiveArchetype,
            paperThemeHash: existing.paperThemeHash,
            outputIdentity: expectedBinding.outputIdentity,
            artifactKind: existing.artifactKind,
            unitLabel: existing.unitLabel,
            fileURLs: fileURLs,
            savedCount: existing.savedCount,
            savedAt: existing.savedAt
        )
        lastSavedExport = refreshed
        photosCommitStateByBinding[expectedBinding] = .confirmedSaved(refreshed)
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
        isExportBusy = true
        return (request, snap)
    }

    public func cancelGalleryQuickShare() {
        activeGalleryQuickShareRequest = nil
        isExportBusy = activeExportTaskID != nil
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
        isExportBusy = activeExportTaskID != nil
        return true
    }

    public func markExportSavedToPhotos(
        mode: PublishMode,
        fileURLs: [URL],
        count: Int,
        expectedBinding: ExportBindingKey? = nil
    ) {
        let targetBinding = exportBindingKey(for: mode, deckShareMode: .carouselSplit)
        if let expectedBinding, expectedBinding != targetBinding {
            return
        }
        guard !fileURLs.isEmpty,
              fileURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
        else {
            return
        }
        lastFailedExportAction = nil
        let record = SavedExportRecord(
            projectId: targetBinding.projectId,
            projectRevision: targetBinding.projectRevision,
            publishMode: targetBinding.publishMode,
            adaptiveArchetype: targetBinding.adaptiveArchetype,
            paperThemeHash: targetBinding.paperThemeHash,
            outputIdentity: targetBinding.outputIdentity,
            artifactKind: targetBinding.artifactKind,
            unitLabel: targetBinding.artifactKind.unitLabel,
            fileURLs: fileURLs,
            savedCount: count
        )
        lastSavedExport = record
        photosCommitStateByBinding[targetBinding] = .confirmedSaved(record)
    }

    public func clearSavedExportRecord() {
        lastSavedExport = nil
        photosCommitStateByBinding.removeAll()
        photosCommitStateByRequestID.removeAll()
        photosCommitLedgerVersion &+= 1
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

    /// Safely selects up to `PrivacyFirewall.maxFramesCount` (60) frames for outbound structured payloads,
    /// using strict 4-tier priority:
    /// - Tier 4 (absolute top / Tier 0 exclusive): user-locked cover (`userLockedCoverToken`), guaranteed even if all 65+ frames are locked
    /// - Tier 3: user-locked closing and other pinned/locked frames
    /// - Tier 2: resolved auto cover and active carousel/moments layout frames
    /// - Tier 1: remaining frames ordered by aesthetics score then original index
    /// so valid 61–100 photo local rolls never trigger false red-light `INVALID_FRAMES_COUNT` errors
    /// AND a low-score locked cover / pinned hero frame can NEVER be truncated out.
    public static func selectOutboundFrames(
        from frames: [SemanticFrame],
        snapshot: FolioSnapshot,
        limit: Int = PrivacyFirewall.maxFramesCount
    ) -> [SemanticFrame] {
        guard limit > 0, frames.count > limit else { return frames }

        let lockedCoverToken = snapshot.userLockedCoverToken
        var otherPinnedTokens: Set<String> = []
        if let closing = snapshot.userLockedClosingToken { otherPinnedTokens.insert(closing) }
        for (token, rec) in snapshot.lockedAssets where rec.locked {
            otherPinnedTokens.insert(token)
        }

        var activeLayoutTokens: Set<String> = []
        if let resolvedCover = snapshot.coverAssetToken { activeLayoutTokens.insert(resolvedCover) }
        for token in snapshot.activeCarouselOrder { activeLayoutTokens.insert(token) }
        for token in snapshot.activeMomentsOrder { activeLayoutTokens.insert(token) }

        func priorityTier(for frame: SemanticFrame) -> Int {
            if let lockedCoverToken, frame.assetToken == lockedCoverToken {
                return 4
            }
            if otherPinnedTokens.contains(frame.assetToken) || frame.locked {
                return 3
            }
            if activeLayoutTokens.contains(frame.assetToken) {
                return 2
            }
            return 1
        }

        let rankedIndices = frames.indices.sorted { lhs, rhs in
            let lFrame = frames[lhs]
            let rFrame = frames[rhs]
            let lTier = priorityTier(for: lFrame)
            let rTier = priorityTier(for: rFrame)
            if lTier != rTier { return lTier > rTier }
            if abs(lFrame.aestheticsScore - rFrame.aestheticsScore) > 0.0001 {
                return lFrame.aestheticsScore > rFrame.aestheticsScore
            }
            return lhs < rhs
        }
        let chosenIndices = Set(rankedIndices.prefix(limit))
        return frames.indices.compactMap { chosenIndices.contains($0) ? frames[$0] : nil }
    }

    /// Builds the outbound zero-raw-image payload.
    /// Defaults: ONLY active non-culled frames (safely capped to `PrivacyFirewall.maxFramesCount` = 60) and NO OCR ambientKeywords unless explicitly opted in.
    public func buildOutboundPrivacyPayload(
        editorialGoal: String? = nil,
        confirmedOverride: Bool? = nil,
        eligibleOnly: Bool = true,
        includeAmbientKeywords: Bool? = nil
    ) -> OutboundPrivacyPayload {
        let includeOCR = includeAmbientKeywords ?? includeAmbientKeywordsInRemote
        let baseFrames = eligibleOnly ? snapshot.eligibleFrames : snapshot.frames
        let boundedFrames = Self.selectOutboundFrames(from: baseFrames, snapshot: snapshot)
        let sanitizedFrames: [SemanticFrame] = boundedFrames.map { frame in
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
        let eligible = Self.selectOutboundFrames(from: snap.eligibleFrames, snapshot: snap)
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
