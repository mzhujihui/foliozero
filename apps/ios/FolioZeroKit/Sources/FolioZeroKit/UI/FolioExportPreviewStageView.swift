import Foundation
import SwiftUI

// MARK: - Platform-Independent Export Preview Contracts (Unit-Testable on macOS & iOS)

/// The 4 finished-export preview modes hosted inside the unified darkroom preview stage.
public enum FolioExportPreviewKind: String, Sendable, Equatable, Hashable {
    /// 5.8s 1080x1920 vertical reveal & book-flip MP4 with live loop playback & in-place audio/stamp toggles.
    case revealVideo
    /// WeChat merged wide cross-spread plates (2400x1600 / 1200x1600) with swipe + pinch-to-zoom seam inspection.
    case wechatSpreadImages
    /// 300dpi A5 + 3mm bleed print-ready PDF powered by native PDFKit page-flip & two-up inspection.
    case printPDF
    /// 4:5 (2048x2560) physical tabletop open-magazine editorial mockup PNG with pinch-to-zoom inspection.
    case desktopMockup
}

/// Authoritative post-export routing contract distinguishing preview-stage artifacts from direct endpoints.
public enum FolioExportPreviewRoute: Sendable, Equatable {
    case previewStage(FolioExportPreviewKind)
    case directSystemShare
    case directSaveToPhotos
}

/// Single source of truth for routing every export endpoint:
/// - Reveal Video, WeChat Cross-Spread (multi-page `.spreadMerged`), and A5 Print PDF -> unified Darkroom Preview Stage.
/// - Xiaohongshu split per-page save (and Poster/Grid/Zine Photos saves) -> direct save to Photos + receipt.
/// - Gallery Wall quick-share & non-carousel direct share -> direct system share sheet without extra modal.
public enum FolioExportPreviewRouter {
    public static func resolveRoute(
        for action: ExportActionKind,
        publishMode: PublishMode,
        isGalleryQuickShare: Bool = false
    ) -> FolioExportPreviewRoute {
        if isGalleryQuickShare {
            return .directSystemShare
        }
        switch action {
        case .revealVideo:
            return .previewStage(.revealVideo)
        case .printPDF:
            return .previewStage(.printPDF)
        case .desktopMockup:
            return .previewStage(.desktopMockup)
        case .directShare(let deckShareMode):
            if publishMode == .xiaohongshuCarousel && deckShareMode == .spreadMerged {
                return .previewStage(.wechatSpreadImages)
            }
            return .directSystemShare
        case .saveToPhotos, .saveRevealVideoToPhotos, .saveSpreadImagesToPhotos, .saveDesktopMockupToPhotos:
            return .directSaveToPhotos
        }
    }
}

/// Pure mute-switch-aware AVAudioSession policy for the Darkroom Preview Stage.
public enum FolioPreviewAudioSessionMode: Equatable, Sendable {
    /// `.playback` category: paper-turn ASMR plays audibly even when hardware mute switch is engaged.
    case playbackAudibleThroughMuteSwitch
    /// `.ambient` + `.mixWithOthers` + muted player: never interrupts user's background music.
    case ambientMixSilent
    /// Preview closed / backgrounded: deactivate & notify background audio sessions to resume.
    case restoreDeactivate
}

/// Exact ordered audio-session side effects executed during a mode transition (testable without UIKit).
public enum FolioAudioSessionTransitionStep: Equatable, Sendable {
    case mutePlayer
    case unmutePlayer
    case deactivateAndNotifyOthers
    case setPlaybackCategory
    case activateSession
    case setAmbientMixWithOthers
}

public enum FolioPreviewAudioSessionPolicy {
    public static func resolve(
        isPreviewActive: Bool,
        isRevealVideo: Bool,
        includePaperAudio: Bool
    ) -> FolioPreviewAudioSessionMode {
        guard isPreviewActive, isRevealVideo else {
            return .restoreDeactivate
        }
        return includePaperAudio ? .playbackAudibleThroughMuteSwitch : .ambientMixSilent
    }

    /// Computes exact AVAudioSession steps so switching `.playback` -> `.ambientMixSilent` ALWAYS releases
    /// exclusive audio focus (`.notifyOthersOnDeactivation`) BEFORE restoring `.ambient` + `.mixWithOthers`,
    /// without re-activating the session and re-stealing focus from background music.
    public static func transitionSteps(
        from previousMode: FolioPreviewAudioSessionMode?,
        didActivatePlaybackSession: Bool,
        to targetMode: FolioPreviewAudioSessionMode
    ) -> [FolioAudioSessionTransitionStep] {
        guard previousMode != targetMode else {
            switch targetMode {
            case .playbackAudibleThroughMuteSwitch:
                return [.unmutePlayer]
            case .ambientMixSilent, .restoreDeactivate:
                if didActivatePlaybackSession {
                    return [.mutePlayer, .deactivateAndNotifyOthers, .setAmbientMixWithOthers]
                }
                return [.mutePlayer]
            }
        }
        switch targetMode {
        case .playbackAudibleThroughMuteSwitch:
            return [.unmutePlayer, .setPlaybackCategory, .activateSession]
        case .ambientMixSilent:
            var steps: [FolioAudioSessionTransitionStep] = [.mutePlayer]
            if didActivatePlaybackSession {
                steps.append(.deactivateAndNotifyOthers)
            }
            steps.append(.setAmbientMixWithOthers)
            return steps
        case .restoreDeactivate:
            var steps: [FolioAudioSessionTransitionStep] = [.mutePlayer]
            if didActivatePlaybackSession {
                steps.append(.deactivateAndNotifyOthers)
            }
            steps.append(.setAmbientMixWithOthers)
            return steps
        }
    }
}

/// Pure foreground/visibility playback gate ensuring background or modal-covered re-render completions
/// NEVER activate `.playback` or resume playback until the stage returns to active foreground.
public struct FolioPreviewPlaybackDecision: Equatable, Sendable {
    public let shouldPlayNow: Bool
    public let audioMode: FolioPreviewAudioSessionMode

    public init(shouldPlayNow: Bool, audioMode: FolioPreviewAudioSessionMode) {
        self.shouldPlayNow = shouldPlayNow
        self.audioMode = audioMode
    }
}

public enum FolioPreviewPlaybackPolicy {
    public static func resolveForItemLoad(
        canPlayMediaNow: Bool,
        isPausedByUser: Bool,
        includePaperAudio: Bool
    ) -> FolioPreviewPlaybackDecision {
        guard canPlayMediaNow else {
            return FolioPreviewPlaybackDecision(
                shouldPlayNow: false,
                audioMode: .restoreDeactivate
            )
        }
        let audioMode = FolioPreviewAudioSessionPolicy.resolve(
            isPreviewActive: true,
            isRevealVideo: true,
            includePaperAudio: includePaperAudio
        )
        return FolioPreviewPlaybackDecision(
            shouldPlayNow: !isPausedByUser,
            audioMode: audioMode
        )
    }
}

/// Separates transient visibility interruptions (system share sheet / document picker / app backgrounding)
/// from permanent stage dismissal so temporary `onDisappear` can NEVER brick close or drop re-renders.
public struct FolioPreviewStageLifecycle: Equatable, Sendable {
    public private(set) var isPermanentlyClosed: Bool = false
    public private(set) var isViewVisible: Bool = false
    public private(set) var isSceneActive: Bool = true
    public private(set) var isSystemModalPresented: Bool = false

    public init() {}

    public var canPlayMediaNow: Bool {
        !isPermanentlyClosed && isViewVisible && isSceneActive && !isSystemModalPresented
    }

    public var canAcceptRerenderCompletion: Bool {
        !isPermanentlyClosed
    }

    public var canBeginDismiss: Bool {
        !isPermanentlyClosed
    }

    public mutating func handleAppear(isSceneActive: Bool) {
        guard !isPermanentlyClosed else { return }
        self.isViewVisible = true
        self.isSceneActive = isSceneActive
    }

    /// Transient disappearance (e.g. covered by full-screen UIActivityViewController / UIDocumentPicker):
    /// pauses media without permanently closing the stage.
    public mutating func handleTemporaryDisappear() {
        self.isViewVisible = false
    }

    public mutating func handleScenePhase(isActive: Bool) {
        self.isSceneActive = isActive
    }

    public mutating func handleSystemModalPresentation(isPresented: Bool) {
        guard !isPermanentlyClosed else { return }
        self.isSystemModalPresented = isPresented
    }

    public mutating func markPermanentlyClosed() {
        self.isPermanentlyClosed = true
        self.isViewVisible = false
        self.isSystemModalPresented = false
    }
}

/// Authoritative toggle options paired with a rendered reveal video artifact.
public struct FolioRevealVideoOptionFlags: Equatable, Sendable {
    public let includePaperAudio: Bool
    public let includeMicroStamp: Bool

    public init(includePaperAudio: Bool, includeMicroStamp: Bool) {
        self.includePaperAudio = includePaperAudio
        self.includeMicroStamp = includeMicroStamp
    }
}

/// Pure share-payload builder ensuring post-caption strategy is respected and print PDFs stay caption-free.
public struct FolioShareActivityPayload: Equatable, Sendable {
    public let fileURLs: [URL]
    public let captionToAttach: String?

    public init(fileURLs: [URL], captionToAttach: String?) {
        self.fileURLs = fileURLs
        self.captionToAttach = captionToAttach
    }
}

public enum FolioShareActivityPayloadPolicy {
    public static func resolve(
        kind: FolioExportPreviewKind,
        fileURLs: [URL],
        preparedCaption: String,
        copyStyle: MomentsCopyStyle
    ) -> FolioShareActivityPayload {
        guard kind != .printPDF, copyStyle != .whitespace else {
            return FolioShareActivityPayload(fileURLs: fileURLs, captionToAttach: nil)
        }
        let trimmed = preparedCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        return FolioShareActivityPayload(
            fileURLs: fileURLs,
            captionToAttach: trimmed.isEmpty ? nil : trimmed
        )
    }
}

/// Generation-scoped race guard, option-sync verifier & per-binding cache coordinator for in-place paper-audio / micro-stamp re-renders.
/// Guarantees rapid toggles cancel stale jobs, accept ONLY the latest generation, roll back options on failure,
/// and prevent exporting a stale video whose options disagree with the active UI toggles.
public struct FolioRevealVideoRerenderCoordinator: Sendable {
    public enum ToggleAction: Equatable, Sendable {
        case alreadyActive
        case useCached(URL)
        case startRender(generation: UInt64, targetBinding: ExportBindingKey)
    }

    public private(set) var generation: UInt64 = 0
    public private(set) var activeBinding: ExportBindingKey
    public private(set) var activeOptions: FolioRevealVideoOptionFlags
    public private(set) var pendingBinding: ExportBindingKey?
    public private(set) var pendingOptions: FolioRevealVideoOptionFlags?
    public private(set) var isRerendering: Bool = false
    public private(set) var cachedURLByBinding: [ExportBindingKey: URL]
    public private(set) var cachedOptionsByBinding: [ExportBindingKey: FolioRevealVideoOptionFlags]

    /// Single source of truth for playback audio: audible ONLY when the currently loaded MP4 has paper audio
    /// AND the latest requested (in-flight pending) toggle still allows paper audio.
    public var effectivePlaybackIncludePaperAudio: Bool {
        activeOptions.includePaperAudio && (pendingOptions?.includePaperAudio ?? true)
    }

    public init(
        initialBinding: ExportBindingKey,
        initialFileURL: URL,
        initialOptions: FolioRevealVideoOptionFlags = FolioRevealVideoOptionFlags(
            includePaperAudio: true,
            includeMicroStamp: true
        )
    ) {
        self.activeBinding = initialBinding
        self.activeOptions = initialOptions
        self.cachedURLByBinding = [initialBinding: initialFileURL]
        self.cachedOptionsByBinding = [initialBinding: initialOptions]
    }

    public mutating func beginToggle(
        targetBinding: ExportBindingKey,
        targetOptions: FolioRevealVideoOptionFlags? = nil,
        fileManager: FileManager = .default
    ) -> ToggleAction {
        let resolvedOptions = targetOptions ?? cachedOptionsByBinding[targetBinding] ?? activeOptions
        if targetBinding == activeBinding && !isRerendering {
            activeOptions = resolvedOptions
            return .alreadyActive
        }
        generation &+= 1
        if let cached = cachedURLByBinding[targetBinding],
           fileManager.fileExists(atPath: cached.path)
        {
            activeBinding = targetBinding
            activeOptions = resolvedOptions
            cachedOptionsByBinding[targetBinding] = resolvedOptions
            pendingBinding = nil
            pendingOptions = nil
            isRerendering = false
            return .useCached(cached)
        }
        pendingBinding = targetBinding
        pendingOptions = resolvedOptions
        isRerendering = true
        return .startRender(generation: generation, targetBinding: targetBinding)
    }

    @discardableResult
    public mutating func acceptCompletion(
        generation completedGeneration: UInt64,
        binding: ExportBindingKey,
        fileURL: URL,
        options: FolioRevealVideoOptionFlags? = nil
    ) -> Bool {
        guard completedGeneration == generation, pendingBinding == binding else {
            return false
        }
        let resolvedOptions = options ?? pendingOptions ?? activeOptions
        cachedURLByBinding[binding] = fileURL
        cachedOptionsByBinding[binding] = resolvedOptions
        activeBinding = binding
        activeOptions = resolvedOptions
        pendingBinding = nil
        pendingOptions = nil
        isRerendering = false
        return true
    }

    @discardableResult
    public mutating func recordFailureOrCancel(generation failedGeneration: UInt64) -> Bool {
        guard failedGeneration == generation else {
            return false
        }
        pendingBinding = nil
        pendingOptions = nil
        isRerendering = false
        return true
    }

    /// Strict export/save boundary guard ensuring the currently loaded MP4 matches BOTH the requested toggle flags
    /// and the expected binding fingerprint (blocks exporting a stale audio-ON file when UI shows audio OFF).
    public func canExportCurrentVideo(
        requestedOptions: FolioRevealVideoOptionFlags,
        expectedBinding: ExportBindingKey
    ) -> Bool {
        !isRerendering
            && activeOptions == requestedOptions
            && activeBinding == expectedBinding
    }
}

@MainActor
extension SurfaceStore {
    /// Reconciles an external Photos save triggered inside `UIActivityViewController` (`.saveToCameraRoll`)
    /// into the exact `ExportSessionGuard` ledger for the active preview artifact without polluting split-page receipts.
    @discardableResult
    public func recordExternalSystemCameraRollSave(
        kind: FolioExportPreviewKind,
        binding: ExportBindingKey,
        fileURLs: [URL],
        requestID: UUID = UUID()
    ) -> Bool {
        guard !fileURLs.isEmpty else { return false }
        switch kind {
        case .revealVideo:
            guard let url = fileURLs.first else { return false }
            _ = recordRevealVideoCommitSettled(
                binding: binding,
                fileURL: url,
                requestID: requestID,
                succeeded: true
            )
            return true
        case .wechatSpreadImages:
            _ = recordSpreadImagesCommitSettled(
                binding: binding,
                fileURLs: fileURLs,
                savedCount: fileURLs.count,
                requestID: requestID,
                succeeded: true
            )
            return true
        case .printPDF:
            return false
        case .desktopMockup:
            guard let url = fileURLs.first else { return false }
            _ = recordDesktopMockupCommitSettled(
                binding: binding,
                fileURL: url,
                requestID: requestID,
                succeeded: true
            )
            return true
        }
    }
}

/// Deterministic in-preview Photos Save button state machine reconciling local errors with authoritative ledger updates.
public enum FolioPreviewSaveButtonState: Equatable, Sendable {
    case idle
    case saving
    case saved
    case failed(message: String, retryRequestID: UUID, permissionDenied: Bool)

    public static func resolve(
        decision: SaveExportDecision,
        isSavingLocally: Bool,
        localFailureMessage: String?,
        retryRequestID: UUID?,
        permissionDenied: Bool
    ) -> FolioPreviewSaveButtonState {
        switch decision {
        case .alreadySavedWithFiles, .alreadySavedRegenerateShareFilesOnly:
            return .saved
        case .alreadySubmittedPendingConfirmation, .writeToPhotos:
            if isSavingLocally {
                return .saving
            }
            if let message = localFailureMessage, !message.isEmpty, let retryRequestID {
                return .failed(message: message, retryRequestID: retryRequestID, permissionDenied: permissionDenied)
            }
            if decision == .alreadySubmittedPendingConfirmation {
                return .saving
            }
            return .idle
        }
    }
}

/// Immutable launch payload presented inside the unified Darkroom Preview Stage.
public struct FolioExportPreviewPayload: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: FolioExportPreviewKind
    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    public let binding: ExportBindingKey
    public let fileURLs: [URL]

    // Reveal video specs
    public let durationSeconds: Double
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let hasAudioTrack: Bool
    public let includeMicroStamp: Bool
    public let includePaperAudio: Bool

    // Print PDF specs
    public let pdfPageCount: Int
    public let pdfCrossSpreadStartPages: [Int]

    // Desktop Mockup specs
    public let mockupDeskSurfaceName: String?
    public let mockupPresentationName: String?

    public init(
        id: UUID = UUID(),
        kind: FolioExportPreviewKind,
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        binding: ExportBindingKey,
        fileURLs: [URL],
        durationSeconds: Double = 5.8,
        pixelWidth: Int = 1080,
        pixelHeight: Int = 1920,
        hasAudioTrack: Bool = true,
        includeMicroStamp: Bool = true,
        includePaperAudio: Bool = true,
        pdfPageCount: Int = 1,
        pdfCrossSpreadStartPages: [Int] = [],
        mockupDeskSurfaceName: String? = nil,
        mockupPresentationName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.binding = binding
        self.fileURLs = fileURLs
        self.durationSeconds = durationSeconds
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.hasAudioTrack = hasAudioTrack
        self.includeMicroStamp = includeMicroStamp
        self.includePaperAudio = includePaperAudio
        self.pdfPageCount = pdfPageCount
        self.pdfCrossSpreadStartPages = pdfCrossSpreadStartPages
        self.mockupDeskSurfaceName = mockupDeskSurfaceName
        self.mockupPresentationName = mockupPresentationName
    }

    public static func revealVideo(
        result: FolioRevealVideoExporter.ExportResult,
        binding: ExportBindingKey,
        snapshot: FolioSnapshot
    ) -> FolioExportPreviewPayload {
        FolioExportPreviewPayload(
            kind: .revealVideo,
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: snapshot.publishMode,
            binding: binding,
            fileURLs: [result.fileURL],
            durationSeconds: result.durationSeconds,
            pixelWidth: result.width,
            pixelHeight: result.height,
            hasAudioTrack: result.hasAudioTrack,
            includeMicroStamp: result.includeMicroStamp,
            includePaperAudio: result.includePaperAudio
        )
    }

    public static func wechatSpreadImages(
        fileURLs: [URL],
        binding: ExportBindingKey,
        snapshot: FolioSnapshot
    ) -> FolioExportPreviewPayload {
        FolioExportPreviewPayload(
            kind: .wechatSpreadImages,
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: snapshot.publishMode,
            binding: binding,
            fileURLs: fileURLs
        )
    }

    public static func printPDF(
        result: FolioPrintPDFExporter.ExportResult,
        binding: ExportBindingKey,
        snapshot: FolioSnapshot
    ) -> FolioExportPreviewPayload {
        FolioExportPreviewPayload(
            kind: .printPDF,
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: snapshot.publishMode,
            binding: binding,
            fileURLs: [result.fileURL],
            pixelWidth: result.pagePixelWidth,
            pixelHeight: result.pagePixelHeight,
            pdfPageCount: result.pageCount,
            pdfCrossSpreadStartPages: result.crossSpreadStartPageNumbers
        )
    }

    public static func desktopMockup(
        result: FolioEditorialMockupRenderer.ExportResult,
        binding: ExportBindingKey,
        snapshot: FolioSnapshot
    ) -> FolioExportPreviewPayload {
        FolioExportPreviewPayload(
            kind: .desktopMockup,
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: snapshot.publishMode,
            binding: binding,
            fileURLs: [result.fileURL],
            pixelWidth: result.width,
            pixelHeight: result.height,
            mockupDeskSurfaceName: result.deskSurface.displayName,
            mockupPresentationName: result.presentation.displayName
        )
    }

    public func headerSpecText(currentIndex: Int = 0) -> String {
        switch kind {
        case .revealVideo:
            return fzL("preview.header.reel", durationSeconds)
        case .wechatSpreadImages:
            let total = max(1, fileURLs.count)
            let clamped = min(max(0, currentIndex), total - 1)
            return fzL("preview.header.spread", clamped + 1, total)
        case .printPDF:
            return fzL("preview.header.pdf", max(1, pdfPageCount))
        case .desktopMockup:
            return fzL("preview.header.mockup")
        }
    }
}

#if canImport(UIKit)
import AVFoundation
import ImageIO
import PDFKit
import Photos
import UIKit

// MARK: - Top-Most UIKit Modal Presenter Bridge (Eliminates SwiftUI Nested-Sheet Swallowing)

@MainActor
final class FolioPreviewModalPresenter: NSObject, UIDocumentPickerDelegate {
    weak var hostViewController: UIViewController?
    private var activeDocumentExportCompletion: ((Bool) -> Void)?
    private var isPresentingModal: Bool = false

    private func resolveTopPresenter() -> UIViewController? {
        var current: UIViewController? = hostViewController
        if current == nil {
            let scenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
            let keyWindow = scenes
                .flatMap(\.windows)
                .first(where: { $0.isKeyWindow })
                ?? scenes.first?.windows.first
            current = keyWindow?.rootViewController
        }
        while let presented = current?.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }

    @discardableResult
    func presentActivityShare(
        items: [Any],
        onComplete: @escaping (UIActivity.ActivityType?, Bool) -> Void
    ) -> Bool {
        guard !isPresentingModal, !items.isEmpty, let presenter = resolveTopPresenter() else { return false }
        isPresentingModal = true
        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activityVC.completionWithItemsHandler = { [weak self] activityType, completed, _, _ in
            Task { @MainActor in
                self?.isPresentingModal = false
                onComplete(activityType, completed)
            }
        }
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.maxY - 64,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true) { [weak self] in
            if activityVC.presentingViewController == nil {
                self?.isPresentingModal = false
                onComplete(nil, false)
            }
        }
        return true
    }

    @discardableResult
    func presentDocumentExport(
        urls: [URL],
        onComplete: @escaping (Bool) -> Void
    ) -> Bool {
        guard !isPresentingModal, !urls.isEmpty, let presenter = resolveTopPresenter() else { return false }
        isPresentingModal = true
        activeDocumentExportCompletion = onComplete
        let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
        picker.delegate = self
        if let popover = picker.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.maxY - 64,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(picker, animated: true) { [weak self] in
            if picker.presentingViewController == nil {
                let cb = self?.activeDocumentExportCompletion
                self?.activeDocumentExportCompletion = nil
                self?.isPresentingModal = false
                cb?(false)
            }
        }
        return true
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Task { @MainActor in
            let cb = self.activeDocumentExportCompletion
            self.activeDocumentExportCompletion = nil
            self.isPresentingModal = false
            cb?(!urls.isEmpty)
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor in
            let cb = self.activeDocumentExportCompletion
            self.activeDocumentExportCompletion = nil
            self.isPresentingModal = false
            cb?(false)
        }
    }
}

struct FolioPreviewPresenterAnchorView: UIViewControllerRepresentable {
    let presenter: FolioPreviewModalPresenter

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        presenter.hostViewController = vc
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        presenter.hostViewController = uiViewController
    }
}

/// Attaches the user's prepared social caption to social/messaging extensions while excluding Save-to-Photos/AirDrop/Print.
private final class FolioShareCaptionItemSource: NSObject, UIActivityItemSource {
    let caption: String

    init(caption: String) {
        self.caption = caption
        super.init()
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        caption
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        guard let activityType else { return caption }
        if activityType == .saveToCameraRoll
            || activityType == .airDrop
            || activityType == .print
            || activityType == .copyToPasteboard
        {
            return nil
        }
        let raw = activityType.rawValue.lowercased()
        if raw.contains("savetofiles") || raw.contains("documentmanager") {
            return nil
        }
        return caption
    }
}

// MARK: - Pure AVPlayer + AVPlayerLayer Live Loop Controller & Smart AVAudioSession Manager

@MainActor
private final class FolioRevealVideoPlayerController: ObservableObject {
    private final class ObserverCleanupBox: @unchecked Sendable {
        private let lock = NSLock()
        weak var player: AVPlayer?
        var timeObserverToken: Any?
        var itemEndObserver: NSObjectProtocol?
        var rerenderTask: Task<Void, Never>?

        func setRerenderTask(_ task: Task<Void, Never>?) {
            lock.lock()
            let previous = rerenderTask
            rerenderTask = task
            lock.unlock()
            previous?.cancel()
        }

        func setEndObserver(_ observer: NSObjectProtocol?) {
            lock.lock()
            let previous = itemEndObserver
            itemEndObserver = observer
            lock.unlock()
            if let previous {
                NotificationCenter.default.removeObserver(previous)
            }
        }

        func setTimeObserver(_ token: Any?, on player: AVPlayer) {
            lock.lock()
            let previous = timeObserverToken
            let prevPlayer = self.player
            self.player = player
            timeObserverToken = token
            lock.unlock()
            if let previous, let prevPlayer {
                prevPlayer.removeTimeObserver(previous)
            }
        }

        var hasTimeObserver: Bool {
            lock.lock()
            defer { lock.unlock() }
            return timeObserverToken != nil
        }

        func cleanup() {
            lock.lock()
            let timeToken = timeObserverToken
            let endObs = itemEndObserver
            let targetPlayer = player
            let taskToCancel = rerenderTask
            timeObserverToken = nil
            itemEndObserver = nil
            rerenderTask = nil
            lock.unlock()

            taskToCancel?.cancel()
            targetPlayer?.pause()
            if let timeToken, let targetPlayer {
                targetPlayer.removeTimeObserver(timeToken)
            }
            if let endObs {
                NotificationCenter.default.removeObserver(endObs)
            }
            targetPlayer?.replaceCurrentItem(with: nil)
        }
    }

    let player: AVPlayer = {
        let p = AVPlayer()
        p.actionAtItemEnd = .none
        p.automaticallyWaitsToMinimizeStalling = false
        return p
    }()

    @Published var isPausedByUser: Bool = false
    @Published var currentTimeSeconds: Double = 0
    @Published var durationSeconds: Double = 5.8
    @Published var isReadyForDisplay: Bool = false

    private let cleanupBox = ObserverCleanupBox()
    private var isStageOpen: Bool = false
    private var canPlayNow: Bool = false
    private var didActivatePlaybackSession: Bool = false
    private var appliedAudioMode: FolioPreviewAudioSessionMode?
    private(set) var loadedURL: URL?

    deinit {
        cleanupBox.cleanup()
    }

    func loadItem(
        url: URL,
        durationSeconds: Double,
        includePaperAudio: Bool,
        canPlayNow: Bool,
        preservePauseState: Bool = false
    ) {
        isStageOpen = true
        self.canPlayNow = canPlayNow
        self.loadedURL = url
        self.durationSeconds = max(0.1, durationSeconds)
        if !preservePauseState {
            isPausedByUser = false
        }
        currentTimeSeconds = 0

        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        isReadyForDisplay = true

        let endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStageOpen else { return }
                self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                    Task { @MainActor [weak self] in
                        guard let self, finished, self.isStageOpen, self.canPlayNow, !self.isPausedByUser else { return }
                        self.player.play()
                    }
                }
            }
        }
        cleanupBox.setEndObserver(endObs)

        installTimeObserverIfNeeded()
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)

        let decision = FolioPreviewPlaybackPolicy.resolveForItemLoad(
            canPlayMediaNow: canPlayNow,
            isPausedByUser: isPausedByUser,
            includePaperAudio: includePaperAudio
        )
        applyAudioMode(decision.audioMode)
        if decision.shouldPlayNow {
            player.play()
        } else {
            player.pause()
        }
    }

    func syncPlaybackReadiness(canPlayNow: Bool, includePaperAudio: Bool) {
        self.canPlayNow = canPlayNow
        guard isStageOpen else { return }
        let decision = FolioPreviewPlaybackPolicy.resolveForItemLoad(
            canPlayMediaNow: canPlayNow,
            isPausedByUser: isPausedByUser,
            includePaperAudio: includePaperAudio
        )
        applyAudioMode(decision.audioMode)
        if decision.shouldPlayNow {
            player.play()
        } else {
            player.pause()
        }
    }

    func setAudioEnabled(_ enabled: Bool) {
        guard isStageOpen else { return }
        if !enabled {
            applyAudioMode(.ambientMixSilent)
        } else if canPlayNow {
            applyAudioMode(.playbackAudibleThroughMuteSwitch)
        } else {
            applyAudioMode(.restoreDeactivate)
        }
    }

    func suspendForTemporaryInterruption() {
        canPlayNow = false
        player.pause()
        applyAudioMode(.restoreDeactivate)
    }

    func applyAudioMode(_ mode: FolioPreviewAudioSessionMode) {
        let steps = FolioPreviewAudioSessionPolicy.transitionSteps(
            from: appliedAudioMode,
            didActivatePlaybackSession: didActivatePlaybackSession,
            to: mode
        )
        let session = AVAudioSession.sharedInstance()
        for step in steps {
            switch step {
            case .mutePlayer:
                player.isMuted = true
            case .unmutePlayer:
                player.isMuted = false
            case .deactivateAndNotifyOthers:
                try? session.setActive(false, options: [.notifyOthersOnDeactivation])
                didActivatePlaybackSession = false
            case .setPlaybackCategory:
                try? session.setCategory(.playback, mode: .default, options: [])
            case .activateSession:
                try? session.setActive(true)
                didActivatePlaybackSession = true
            case .setAmbientMixWithOthers:
                try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            }
        }
        appliedAudioMode = mode
    }

    func togglePlayPause(canPlayNow: Bool, includePaperAudio: Bool) {
        guard isStageOpen else { return }
        self.canPlayNow = canPlayNow
        if isPausedByUser {
            isPausedByUser = false
            syncPlaybackReadiness(canPlayNow: canPlayNow, includePaperAudio: includePaperAudio)
        } else {
            isPausedByUser = true
            player.pause()
        }
    }

    func setRerenderTask(_ task: Task<Void, Never>?) {
        cleanupBox.setRerenderTask(task)
    }

    func stopAndRelease() {
        isStageOpen = false
        canPlayNow = false
        loadedURL = nil
        cleanupBox.cleanup()
        applyAudioMode(.restoreDeactivate)
        isReadyForDisplay = false
        currentTimeSeconds = 0
    }

    private func installTimeObserverIfNeeded() {
        guard !cleanupBox.hasTimeObserver else { return }
        let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
        let token = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.isStageOpen else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTimeSeconds = min(self.durationSeconds, sec)
                }
            }
        }
        cleanupBox.setTimeObserver(token, on: player)
    }
}

/// Pure zero-chrome `AVPlayerLayer` host view (zero `AVPlayerViewController` system controls).
private struct FolioPureVideoPlayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerLayerHostView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = UIColor(DarkroomPalette(isDark: true).previewStageBg)
            playerLayer.videoGravity = .resizeAspect
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }

    func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerLayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

// MARK: - Copper Perimeter Scan Shimmer (Shown During ~1.3s In-Place Toggle Re-Render)

private struct FolioCopperScanBorderOverlay: View {
    let cornerRadius: CGFloat
    let palette: DarkroomPalette
    let reduceMotion: Bool

    @State private var angleDegrees: Double = 0

    var body: some View {
        let copperColor = palette.studioCopperInk
        ZStack(alignment: .topTrailing) {
            if reduceMotion {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(copperColor.opacity(0.82), lineWidth: 2.0)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                copperColor.opacity(0.10),
                                copperColor.opacity(0.95),
                                Color.white.opacity(0.75),
                                copperColor.opacity(0.18),
                                copperColor.opacity(0.10),
                            ]),
                            center: .center,
                            angle: .degrees(angleDegrees)
                        ),
                        lineWidth: 2.0
                    )
                    .onAppear {
                        angleDegrees = 0
                        withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                            angleDegrees = 360
                        }
                    }
            }

            HStack(spacing: 5) {
                FolioDarkroomDevelopingIndicator(color: copperColor, style: .compact)
                Text(fzL("preview.rerendering_reel"))
                    .font(FolioType.monoSemibold)
                    .foregroundStyle(palette.studioPrimaryInk)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.previewStageBg.opacity(0.84))
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(copperColor.opacity(0.42), lineWidth: 0.75)
            )
            .padding(10)
            .accessibilityIdentifier("export_preview_rerender_badge")
        }
        .allowsHitTesting(false)
    }
}

// MARK: - WeChat Cross-Spread Pinch-to-Zoom Plate View (Zero Gesture Conflict With Pager)

private struct FolioZoomableSpreadPlateView: UIViewRepresentable {
    let imageURL: URL
    let onZoomScaleChanged: (CGFloat) -> Void

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let onZoomScaleChanged: (CGFloat) -> Void
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        weak var loadingIndicator: UIActivityIndicatorView?
        var loadedURL: URL?
        var decodeTask: Task<Void, Never>?

        init(onZoomScaleChanged: @escaping (CGFloat) -> Void) {
            self.onZoomScaleChanged = onZoomScaleChanged
        }

        deinit {
            decodeTask?.cancel()
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerImageView(in: scrollView)
            let isZoomed = scrollView.zoomScale > 1.02
            // Release pan gesture at 1x so horizontal paging & pull-down dismiss stay silky with zero gesture conflict
            scrollView.panGestureRecognizer.isEnabled = isZoomed
            onZoomScaleChanged(scrollView.zoomScale)
        }

        func centerImageView(in scrollView: UIScrollView) {
            guard let imageView else { return }
            let boundsSize = scrollView.bounds.size
            var frameToCenter = imageView.frame
            frameToCenter.origin.x = frameToCenter.width < boundsSize.width
                ? (boundsSize.width - frameToCenter.width) * 0.5
                : 0
            frameToCenter.origin.y = frameToCenter.height < boundsSize.height
                ? (boundsSize.height - frameToCenter.height) * 0.5
                : 0
            imageView.frame = frameToCenter
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView, let imageView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let targetScale: CGFloat = 2.4
                let point = recognizer.location(in: imageView)
                let size = CGSize(
                    width: scrollView.bounds.width / targetScale,
                    height: scrollView.bounds.height / targetScale
                )
                let origin = CGPoint(x: point.x - size.width * 0.5, y: point.y - size.height * 0.5)
                scrollView.zoom(to: CGRect(origin: origin, size: size), animated: true)
            }
        }
    }

    final class ZoomHostScrollView: UIScrollView {
        weak var hostedImageView: UIImageView?
        private var lastLaidOutBoundsSize: CGSize = .zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let imageView = hostedImageView, let image = imageView.image else { return }
            if bounds.size != lastLaidOutBoundsSize, bounds.width > 1, bounds.height > 1 {
                lastLaidOutBoundsSize = bounds.size
                let insetBounds = bounds.insetBy(dx: 12, dy: 12)
                let imgW = max(1, image.size.width)
                let imgH = max(1, image.size.height)
                let scale = min(insetBounds.width / imgW, insetBounds.height / imgH)
                let fitSize = CGSize(width: imgW * scale, height: imgH * scale)
                zoomScale = 1.0
                imageView.frame = CGRect(
                    x: (bounds.width - fitSize.width) * 0.5,
                    y: (bounds.height - fitSize.height) * 0.5,
                    width: fitSize.width,
                    height: fitSize.height
                )
                contentSize = fitSize
                panGestureRecognizer.isEnabled = false
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onZoomScaleChanged: onZoomScaleChanged)
    }

    func makeUIView(context: Context) -> ZoomHostScrollView {
        let scroll = ZoomHostScrollView()
        scroll.backgroundColor = .clear
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1.0
        scroll.maximumZoomScale = 3.5
        scroll.bouncesZoom = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.panGestureRecognizer.isEnabled = false

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .clear
        imageView.layer.cornerRadius = 2
        imageView.clipsToBounds = true
        scroll.addSubview(imageView)
        scroll.hostedImageView = imageView

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = UIColor(DarkroomPalette(isDark: true).studioCopperInk)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
        ])

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)

        context.coordinator.scrollView = scroll
        context.coordinator.imageView = imageView
        context.coordinator.loadingIndicator = spinner
        loadImageIfNeeded(into: imageView, scroll: scroll, coordinator: context.coordinator)
        return scroll
    }

    func updateUIView(_ uiView: ZoomHostScrollView, context: Context) {
        if let imageView = context.coordinator.imageView {
            loadImageIfNeeded(into: imageView, scroll: uiView, coordinator: context.coordinator)
        }
    }

    static func dismantleUIView(_ uiView: ZoomHostScrollView, coordinator: Coordinator) {
        coordinator.decodeTask?.cancel()
        coordinator.decodeTask = nil
    }

    private func loadImageIfNeeded(into imageView: UIImageView, scroll: ZoomHostScrollView, coordinator: Coordinator) {
        guard coordinator.loadedURL != imageURL else { return }
        coordinator.loadedURL = imageURL
        coordinator.decodeTask?.cancel()
        imageView.image = nil
        coordinator.loadingIndicator?.startAnimating()

        let targetURL = imageURL
        coordinator.decodeTask = Task.detached(priority: .userInitiated) {
            let decoded: UIImage? = autoreleasepool {
                guard let raw = UIImage(contentsOfFile: targetURL.path) else { return nil }
                return raw.preparingForDisplay() ?? raw
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard coordinator.loadedURL == targetURL else { return }
                coordinator.loadingIndicator?.stopAnimating()
                if let decoded {
                    imageView.image = decoded
                    scroll.setNeedsLayout()
                    scroll.layoutIfNeeded()
                }
            }
        }
    }
}

// MARK: - Native PDFKit Preview View (Single-Page Flip & Two-Up Book Spread Inspection)

private enum FolioPDFPreviewLayoutMode: String, CaseIterable {
    case singlePage
    case twoUpBook

    var label: String {
        switch self {
        case .singlePage: return fzL("preview.pdf.single")
        case .twoUpBook: return fzL("preview.pdf.two_up")
        }
    }
}

private struct FolioNativePDFPreviewView: UIViewRepresentable {
    let pdfURL: URL
    let layoutMode: FolioPDFPreviewLayoutMode
    let initialPageIndex: Int
    let onPageChanged: (Int, Int) -> Void

    final class Coordinator: NSObject {
        let onPageChanged: (Int, Int) -> Void
        var pageObserver: NSObjectProtocol?
        weak var pdfView: PDFView?
        weak var loadingIndicator: UIActivityIndicatorView?
        var loadedURL: URL?
        var loadTask: Task<Void, Never>?

        init(onPageChanged: @escaping (Int, Int) -> Void) {
            self.onPageChanged = onPageChanged
        }

        deinit {
            loadTask?.cancel()
            if let obs = pageObserver {
                NotificationCenter.default.removeObserver(obs)
            }
        }

        func reportCurrentPage() {
            guard let pdfView,
                  let doc = pdfView.document,
                  let page = pdfView.currentPage
            else { return }
            let idx = doc.index(for: page)
            onPageChanged(idx, doc.pageCount)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPageChanged: onPageChanged)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.backgroundColor = UIColor(DarkroomPalette(isDark: true).previewStageBg)
        pdfView.autoScales = true
        pdfView.pageShadowsEnabled = true
        pdfView.displayDirection = .horizontal
        pdfView.pageBreakMargins = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        switch layoutMode {
        case .singlePage:
            pdfView.displayMode = .singlePage
            pdfView.displaysAsBook = false
            pdfView.usePageViewController(true, withViewOptions: [
                UIPageViewController.OptionsKey.interPageSpacing: 16,
            ])
        case .twoUpBook:
            pdfView.usePageViewController(false)
            pdfView.displayMode = .twoUp
            pdfView.displaysAsBook = true
        }

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = UIColor(DarkroomPalette(isDark: true).studioCopperInk)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        pdfView.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: pdfView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: pdfView.centerYAnchor),
        ])

        context.coordinator.pdfView = pdfView
        context.coordinator.loadingIndicator = spinner
        context.coordinator.pageObserver = NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged,
            object: pdfView,
            queue: .main
        ) { _ in
            context.coordinator.reportCurrentPage()
        }
        loadDocumentIfNeeded(into: pdfView, targetPageIndex: initialPageIndex, coordinator: context.coordinator)
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if context.coordinator.loadedURL != pdfURL {
            loadDocumentIfNeeded(into: uiView, targetPageIndex: 0, coordinator: context.coordinator)
        }
    }

    private func loadDocumentIfNeeded(into pdfView: PDFView, targetPageIndex: Int, coordinator: Coordinator) {
        guard coordinator.loadedURL != pdfURL else { return }
        coordinator.loadedURL = pdfURL
        coordinator.loadTask?.cancel()
        coordinator.loadingIndicator?.startAnimating()

        let targetURL = pdfURL
        let pageChanged = onPageChanged
        coordinator.loadTask = Task.detached(priority: .userInitiated) {
            let doc = PDFDocument(url: targetURL)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard coordinator.loadedURL == targetURL else { return }
                coordinator.loadingIndicator?.stopAnimating()
                if let doc {
                    pdfView.document = doc
                    let clamped = min(max(0, targetPageIndex), max(0, doc.pageCount - 1))
                    if let targetPage = doc.page(at: clamped) {
                        pdfView.go(to: targetPage)
                    }
                    pageChanged(clamped, doc.pageCount)
                }
            }
        }
    }

    static func dismantleUIView(_ uiView: PDFView, coordinator: Coordinator) {
        coordinator.loadTask?.cancel()
        coordinator.loadTask = nil
        if let obs = coordinator.pageObserver {
            NotificationCenter.default.removeObserver(obs)
            coordinator.pageObserver = nil
        }
        uiView.document = nil
    }
}

// MARK: - Unified Darkroom Export Preview Stage View

/// Unified restrained Darkroom Preview Stage (`#121110`) hosting:
/// 1. 5.8s Reveal Video live looping preview + smart mute-switch audio + in-place 纸声/微戳 re-render + Save/Share dual-track
/// 2. WeChat Cross-Spread (2400x1600) swipe + pinch-to-zoom seam preview + isolated Save/Share dual-track
/// 3. A5 Print PDF (300dpi bleed) native PDFKit single/two-up preview + real Files/Share-Print actions
public struct FolioExportPreviewStageView: View {
    public let initialPayload: FolioExportPreviewPayload
    @ObservedObject public var store: SurfaceStore
    public let preparedCaption: String
    public let activeCopyStyle: MomentsCopyStyle
    @Binding public var revealVideoIncludePaperAudio: Bool
    @Binding public var revealVideoIncludeMicroStamp: Bool
    public let onSyncReadyRevealVideo: (URL, ExportBindingKey, FolioRevealVideoExporter.ExportResult) -> Void
    public let onOpenSystemSettings: () -> Void
    public let onClose: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    // Always darkroom tokens on #121110 so contrast stays razor-crisp in both Light and Dark app themes
    private let stagePalette = DarkroomPalette(isDark: true)

    @StateObject private var playerController = FolioRevealVideoPlayerController()
    @State private var modalPresenter = FolioPreviewModalPresenter()

    // Active video artifact state (supports live in-place hot-swap on 纸声 / 微戳 toggle)
    @State private var activeVideoURL: URL
    @State private var activeVideoBinding: ExportBindingKey
    @State private var activeVideoDuration: Double
    @State private var activeVideoWidth: Int
    @State private var activeVideoHeight: Int
    @State private var rerenderCoordinator: FolioRevealVideoRerenderCoordinator
    @State private var cachedVideoResultByBinding: [ExportBindingKey: FolioRevealVideoExporter.ExportResult] = [:]
    @State private var stageExportLease: LocalAssetStore.FolioExportLeaseHandle
    @State private var activeRerenderTask: Task<Void, Never>?
    @State private var isRerenderingVideo: Bool = false

    // WeChat cross-spread paging + pinch state
    @State private var activeSpreadIndex: Int = 0
    @State private var activeSpreadZoomScale: CGFloat = 1.0
    @State private var spreadPixelSizesByIndex: [Int: (width: Int, height: Int)] = [:]

    // A5 PDF state
    @State private var pdfLayoutMode: FolioPDFPreviewLayoutMode = .singlePage
    @State private var activePDFPageIndex: Int = 0
    @State private var activePDFTotalPages: Int

    // In-preview Photos Save state (reuses ExportSessionGuard per-request idempotency)
    @State private var isSavingPhotosLocally: Bool = false
    @State private var pendingSaveRequestID: UUID? = nil
    @State private var localSaveErrorMessage: String? = nil
    @State private var localSavePermissionDenied: Bool = false

    // Pull-down dismiss, lifecycle & in-preview receipt toast
    @State private var pullDownOffsetY: CGFloat = 0
    @State private var stageLifecycle = FolioPreviewStageLifecycle()
    @State private var hasLoadedInitialVideo: Bool = false
    @State private var previewToastMessage: String? = nil
    @State private var previewToastTask: Task<Void, Never>? = nil

    #if DEBUG
    public static let debugActionNotification = Notification.Name("FolioZeroDebugPreviewStageAction")
    #endif

    public init(
        initialPayload: FolioExportPreviewPayload,
        store: SurfaceStore,
        preparedCaption: String,
        activeCopyStyle: MomentsCopyStyle,
        revealVideoIncludePaperAudio: Binding<Bool>,
        revealVideoIncludeMicroStamp: Binding<Bool>,
        onSyncReadyRevealVideo: @escaping (URL, ExportBindingKey, FolioRevealVideoExporter.ExportResult) -> Void,
        onOpenSystemSettings: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.initialPayload = initialPayload
        self.store = store
        self.preparedCaption = preparedCaption
        self.activeCopyStyle = activeCopyStyle
        _revealVideoIncludePaperAudio = revealVideoIncludePaperAudio
        _revealVideoIncludeMicroStamp = revealVideoIncludeMicroStamp
        self.onSyncReadyRevealVideo = onSyncReadyRevealVideo
        self.onOpenSystemSettings = onOpenSystemSettings
        self.onClose = onClose

        let initialURL = initialPayload.fileURLs.first ?? FileManager.default.temporaryDirectory
        _activeVideoURL = State(initialValue: initialURL)
        _activeVideoBinding = State(initialValue: initialPayload.binding)
        _activeVideoDuration = State(initialValue: initialPayload.durationSeconds)
        _activeVideoWidth = State(initialValue: initialPayload.pixelWidth)
        _activeVideoHeight = State(initialValue: initialPayload.pixelHeight)
        _rerenderCoordinator = State(initialValue: FolioRevealVideoRerenderCoordinator(
            initialBinding: initialPayload.binding,
            initialFileURL: initialURL,
            initialOptions: FolioRevealVideoOptionFlags(
                includePaperAudio: initialPayload.includePaperAudio,
                includeMicroStamp: initialPayload.includeMicroStamp
            )
        ))
        if initialPayload.kind == .revealVideo {
            let initialResult = FolioRevealVideoExporter.ExportResult(
                fileURL: initialURL,
                width: initialPayload.pixelWidth,
                height: initialPayload.pixelHeight,
                fps: 30,
                durationSeconds: initialPayload.durationSeconds,
                frameCount: max(1, Int((initialPayload.durationSeconds * 30.0).rounded())),
                fileSizeBytes: (try? FileManager.default.attributesOfItem(atPath: initialURL.path)[.size] as? Int64) ?? 0,
                hasAudioTrack: initialPayload.hasAudioTrack,
                includeMicroStamp: initialPayload.includeMicroStamp,
                includePaperAudio: initialPayload.includePaperAudio
            )
            _cachedVideoResultByBinding = State(initialValue: [initialPayload.binding: initialResult])
        } else {
            _cachedVideoResultByBinding = State(initialValue: [:])
        }
        let leaseHandle = LocalAssetStore.FolioExportLeaseHandle()
        leaseHandle.retain(initialPayload.fileURLs)
        _stageExportLease = State(initialValue: leaseHandle)
        _activePDFTotalPages = State(initialValue: max(1, initialPayload.pdfPageCount))
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var isToggleInteractionLocked: Bool {
        isSavingPhotosLocally || stageLifecycle.isSystemModalPresented
    }

    private var currentHeaderSpecText: String {
        switch initialPayload.kind {
        case .revealVideo:
            return fzL("preview.header.reel", activeVideoDuration)
        case .wechatSpreadImages:
            let total = max(1, initialPayload.fileURLs.count)
            let idx = min(max(0, activeSpreadIndex), total - 1)
            return fzL("preview.header.spread", idx + 1, total)
        case .printPDF:
            return fzL("preview.header.pdf", max(1, activePDFTotalPages))
        case .desktopMockup:
            return fzL("preview.header.mockup")
        }
    }

    private var currentHeaderSubSpecText: String? {
        switch initialPayload.kind {
        case .revealVideo:
            return "\(activeVideoWidth)×\(activeVideoHeight) · 30fps"
        case .wechatSpreadImages:
            if let sz = spreadPixelSizesByIndex[activeSpreadIndex], sz.width > 0, sz.height > 0 {
                let kindTag = sz.width > sz.height ? fzL("preview.sub.spread_pair") : fzL("preview.sub.spread_single")
                return "\(sz.width)×\(sz.height) · \(kindTag)"
            }
            return fzL("preview.sub.spread_pinch")
        case .printPDF:
            let pageNum = min(max(1, activePDFPageIndex + 1), max(1, activePDFTotalPages))
            return fzL("preview.sub.pdf_page", pageNum, max(1, activePDFTotalPages))
        case .desktopMockup:
            let surface = initialPayload.mockupDeskSurfaceName ?? fzL("preview.sub.mockup_default")
            return "\(initialPayload.pixelWidth)×\(initialPayload.pixelHeight) · \(surface)"
        }
    }

    private var currentSaveBinding: ExportBindingKey {
        switch initialPayload.kind {
        case .revealVideo:
            return activeVideoBinding
        case .wechatSpreadImages, .printPDF, .desktopMockup:
            return initialPayload.binding
        }
    }

    private var currentSaveButtonState: FolioPreviewSaveButtonState {
        // Touch ledger version so SwiftUI re-evaluates immediately when late PhotoKit callbacks settle
        _ = store.photosCommitLedgerVersion
        let decision: SaveExportDecision
        switch initialPayload.kind {
        case .revealVideo:
            decision = store.revealVideoSaveDecision(
                for: activeVideoBinding,
                saveRequestID: pendingSaveRequestID
            )
        case .wechatSpreadImages:
            decision = store.spreadImagesSaveDecision(
                for: initialPayload.binding,
                saveRequestID: pendingSaveRequestID
            )
        case .desktopMockup:
            decision = store.desktopMockupSaveDecision(
                for: initialPayload.binding,
                saveRequestID: pendingSaveRequestID
            )
        case .printPDF:
            decision = .writeToPhotos
        }
        return FolioPreviewSaveButtonState.resolve(
            decision: decision,
            isSavingLocally: isSavingPhotosLocally,
            localFailureMessage: localSaveErrorMessage,
            retryRequestID: pendingSaveRequestID,
            permissionDenied: localSavePermissionDenied
        )
    }

    private var pullDownBackdropOpacity: Double {
        let progress = min(1.0, max(0.0, Double(pullDownOffsetY) / 260.0))
        return max(0.35, 1.0 - progress * 0.65)
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                stagePalette.previewStageBg
                    .opacity(pullDownBackdropOpacity)
                    .ignoresSafeArea()

                // Zero-size presenter anchor ensuring UIActivityViewController / UIDocumentPickerViewController
                // present directly above this fullScreenCover (never swallowed by underlying root views!)
                FolioPreviewPresenterAnchorView(presenter: modalPresenter)
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    topHeaderBar
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                        .contentShape(Rectangle())
                        .gesture(headerPullDownGesture)

                    stageContentArea(availableSize: geo.size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if let middleStrip = middleOptionStrip {
                        middleStrip
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                            .padding(.bottom, 6)
                    }

                    if case .failed(let message, _, let denied) = currentSaveButtonState {
                        inlineSaveErrorBanner(message: message, permissionDenied: denied)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    bottomActionDock
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, max(16, geo.safeAreaInsets.bottom > 0 ? 12 : 18))
                }
                .offset(y: pullDownOffsetY)

                if let previewToastMessage {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Circle()
                                .fill(stagePalette.studioCopperInk)
                                .frame(width: 4.5, height: 4.5)
                            Text(previewToastMessage)
                                .font(FolioType.monoSemibold)
                                .tracking(0.3)
                                .foregroundStyle(stagePalette.studioPrimaryInk)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(stagePalette.studioDeckSurface.opacity(0.96))
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                .stroke(stagePalette.studioCopperInk.opacity(0.36), lineWidth: hairline)
                        )
                        .shadow(color: Color.black.opacity(0.45), radius: 10, x: 0, y: 4)
                        .padding(.bottom, 96)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityIdentifier("export_preview_toast")
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .onAppear {
            stageLifecycle.handleAppear(isSceneActive: scenePhase == .active)
            if initialPayload.kind == .revealVideo {
                if !hasLoadedInitialVideo {
                    hasLoadedInitialVideo = true
                    playerController.loadItem(
                        url: activeVideoURL,
                        durationSeconds: activeVideoDuration,
                        includePaperAudio: rerenderCoordinator.activeOptions.includePaperAudio,
                        canPlayNow: stageLifecycle.canPlayMediaNow
                    )
                } else {
                    playerController.syncPlaybackReadiness(
                        canPlayNow: stageLifecycle.canPlayMediaNow,
                        includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio
                    )
                }
            } else if initialPayload.kind == .wechatSpreadImages, spreadPixelSizesByIndex.isEmpty {
                loadSpreadImageDimensions()
            }
        }
        .onDisappear {
            // Transient disappearance (e.g. full-screen UIActivityViewController / UIDocumentPicker covering stage)
            // pauses playback & releases audio focus cleanly WITHOUT marking the stage permanently closed!
            stageLifecycle.handleTemporaryDisappear()
            if initialPayload.kind == .revealVideo {
                playerController.suspendForTemporaryInterruption()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            stageLifecycle.handleScenePhase(isActive: phase == .active)
            if initialPayload.kind == .revealVideo {
                playerController.syncPlaybackReadiness(
                    canPlayNow: stageLifecycle.canPlayMediaNow,
                    includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio
                )
            }
        }
        .onChange(of: store.photosCommitLedgerVersion) { _, _ in
            // Auto-clear local failure state when a late PhotoKit confirmation settles for the active binding
            if case .saved = currentSaveButtonState {
                if localSaveErrorMessage != nil {
                    localSaveErrorMessage = nil
                    localSavePermissionDenied = false
                    isSavingPhotosLocally = false
                }
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Self.debugActionNotification)) { note in
            handleDebugActionNotification(note)
        }
        #endif
        .accessibilityAction(.escape) {
            dismissStage()
        }
    }

    // MARK: - Top Header Bar

    private var topHeaderBar: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(stagePalette.studioSecondaryInk.opacity(0.42))
                .frame(width: 30, height: 3)

            HStack(spacing: 12) {
                Button {
                    dismissStage()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(stagePalette.studioPrimaryInk)
                        .frame(width: 36, height: 36)
                        .background(stagePalette.studioOverlaySurface.opacity(0.92))
                        .clipShape(Circle())
                        .overlay(
                            Circle().stroke(Color.white.opacity(0.12), lineWidth: hairline)
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fzL("preview.close_a11y"))
                .accessibilityIdentifier("export_preview_close_button")

                Spacer(minLength: 4)

                VStack(spacing: 2) {
                    Text(currentHeaderSpecText)
                        .font(FolioType.labelMono)
                        .monospacedDigit()
                        .foregroundStyle(stagePalette.studioPrimaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .accessibilityIdentifier("export_preview_header_spec")

                    if let sub = currentHeaderSubSpecText {
                        Text(sub)
                            .font(FolioType.micro)
                            .monospacedDigit()
                            .foregroundStyle(stagePalette.studioSecondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                }

                Spacer(minLength: 4)

                // Symmetry spacer matching left 44pt close target
                Color.clear
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Stage Content Area (3 Unified Forms)

    @ViewBuilder
    private func stageContentArea(availableSize: CGSize) -> some View {
        switch initialPayload.kind {
        case .revealVideo:
            revealVideoStage(availableSize: availableSize)
        case .wechatSpreadImages, .desktopMockup:
            wechatSpreadStage(availableSize: availableSize)
        case .printPDF:
            printPDFStage
        }
    }

    // Form ①: 9:16 Live Looping Reveal Video
    private func revealVideoStage(availableSize: CGSize) -> some View {
        let aspect: CGFloat = 9.0 / 16.0
        let maxH = max(240, availableSize.height - 244)
        let maxW = max(180, availableSize.width - 44)
        let frameW = min(maxW, maxH * aspect)
        let frameH = frameW / aspect
        let progress = min(1.0, max(0.0, playerController.currentTimeSeconds / max(0.1, activeVideoDuration)))

        return VStack(spacing: 8) {
            ZStack {
                FolioPureVideoPlayerView(player: playerController.player)
                    .frame(width: frameW, height: frameH)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: hairline)
                    )
                    .overlay {
                        if isRerenderingVideo {
                            FolioCopperScanBorderOverlay(
                                cornerRadius: 6,
                                palette: stagePalette,
                                reduceMotion: reduceMotion
                            )
                        }
                    }
                    .overlay {
                        // Zero overlay while playing; subtle translucent play glyph ONLY while paused
                        if playerController.isPausedByUser && !isRerenderingVideo {
                            ZStack {
                                Circle()
                                    .fill(stagePalette.previewStageBg.opacity(0.62))
                                    .frame(width: 56, height: 56)
                                    .overlay(
                                        Circle().stroke(Color.white.opacity(0.22), lineWidth: hairline)
                                    )
                                Image(systemName: "play.fill")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(stagePalette.studioPrimaryInk)
                                    .offset(x: 2)
                            }
                            .transition(.opacity)
                            .accessibilityIdentifier("export_preview_video_paused_icon")
                        }
                    }
                    .overlay(alignment: .bottom) {
                        // 2.5pt thin Developing Copper progress micro-rail flush along bottom video edge
                        GeometryReader { railGeo in
                            ZStack(alignment: .leading) {
                                Rectangle()
                                    .fill(Color.white.opacity(0.16))
                                Rectangle()
                                    .fill(stagePalette.studioCopperInk)
                                    .frame(width: max(2, railGeo.size.width * progress))
                            }
                        }
                        .frame(height: 2.5)
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 0,
                                bottomLeadingRadius: 6,
                                bottomTrailingRadius: 6,
                                topTrailingRadius: 0,
                                style: .continuous
                            )
                        )
                        .allowsHitTesting(false)
                    }
                    .shadow(color: Color.black.opacity(0.55), radius: 22, x: 0, y: 12)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isRerenderingVideo else { return }
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.14)) {
                            playerController.togglePlayPause(
                                canPlayNow: stageLifecycle.canPlayMediaNow,
                                includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio
                            )
                        }
                    }
                    .accessibilityLabel(playerController.isPausedByUser ? fzL("preview.play_a11y") : fzL("preview.pause_a11y"))
                    .accessibilityIdentifier("export_preview_video_canvas")
            }

            // Restrained monospaced playback time readout directly beneath video edge
            HStack(spacing: 8) {
                Text(String(format: "%04.1fs / %04.1fs", playerController.currentTimeSeconds, activeVideoDuration))
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(stagePalette.studioSecondaryInk)
                    .accessibilityIdentifier("export_preview_video_time_readout")

                if revealVideoIncludePaperAudio {
                    HStack(spacing: 3) {
                        Image(systemName: "speaker.wave.1.fill")
                            .font(.system(size: 9, weight: .semibold))
                        Text(fzL("export.reel.audio_live"))
                            .font(FolioType.mono)
                    }
                    .foregroundStyle(stagePalette.studioCopperInk.opacity(0.88))
                } else {
                    HStack(spacing: 3) {
                        Image(systemName: "speaker.slash")
                            .font(.system(size: 9, weight: .semibold))
                        Text(fzL("export.reel.muted"))
                            .font(FolioType.mono)
                    }
                    .foregroundStyle(stagePalette.studioSecondaryInk.opacity(0.75))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(stagePullDownGesture(enabled: true))
    }

    // Form ②: WeChat Cross-Spread Swipe + Pinch-to-Zoom Inspection
    private func wechatSpreadStage(availableSize: CGSize) -> some View {
        let urls = initialPayload.fileURLs
        return ZStack(alignment: .bottom) {
            TabView(selection: $activeSpreadIndex) {
                ForEach(Array(urls.enumerated()), id: \.offset) { idx, url in
                    FolioZoomableSpreadPlateView(imageURL: url) { scale in
                        if idx == activeSpreadIndex {
                            activeSpreadZoomScale = scale
                        }
                    }
                    .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onChange(of: activeSpreadIndex) { _, _ in
                activeSpreadZoomScale = 1.0
            }
            .accessibilityIdentifier("export_preview_spread_pager")

            if activeSpreadZoomScale > 1.05 {
                Text(String(format: "%.1f×", activeSpreadZoomScale))
                    .font(FolioType.monoSemibold)
                    .monospacedDigit()
                    .foregroundStyle(stagePalette.studioPrimaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(stagePalette.studioDeckSurface.opacity(0.88))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(stagePalette.studioCopperInk.opacity(0.45), lineWidth: hairline))
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .simultaneousGesture(stagePullDownGesture(enabled: activeSpreadZoomScale <= 1.02))
    }

    // Form ③: A5 Print PDF Native PDFKit Preview
    private var printPDFStage: some View {
        Group {
            if let pdfURL = initialPayload.fileURLs.first {
                FolioNativePDFPreviewView(
                    pdfURL: pdfURL,
                    layoutMode: pdfLayoutMode,
                    initialPageIndex: activePDFPageIndex,
                    onPageChanged: { pageIdx, totalCount in
                        activePDFPageIndex = pageIdx
                        activePDFTotalPages = max(1, totalCount)
                    }
                )
                .id(pdfLayoutMode)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(.horizontal, 8)
                .accessibilityIdentifier("export_preview_pdf_view")
            } else {
                Text(fzL("preview.pdf.unavailable"))
                    .font(FolioType.label)
                    .foregroundStyle(stagePalette.studioSecondaryInk)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Middle Contextual Option Strip

    private var middleOptionStrip: AnyView? {
        switch initialPayload.kind {
        case .revealVideo:
            return AnyView(
                HStack(spacing: 10) {
                    darkroomToggleChip(
                        title: revealVideoIncludePaperAudio ? fzL("export.reel.audio_on") : fzL("export.reel.audio_off"),
                        iconName: revealVideoIncludePaperAudio ? "speaker.wave.2.fill" : "speaker.slash",
                        isOn: revealVideoIncludePaperAudio,
                        identifier: "export_preview_toggle_paper_audio"
                    ) {
                        toggleRevealVideoOption(toggleAudio: true)
                    }

                    darkroomToggleChip(
                        title: revealVideoIncludeMicroStamp ? fzL("export.reel.stamp_on") : fzL("export.reel.stamp_off"),
                        iconName: revealVideoIncludeMicroStamp ? "seal.fill" : "seal",
                        isOn: revealVideoIncludeMicroStamp,
                        identifier: "export_preview_toggle_micro_stamp"
                    ) {
                        toggleRevealVideoOption(toggleAudio: false)
                    }
                }
                .frame(maxWidth: .infinity)
            )

        case .wechatSpreadImages, .desktopMockup:
            let total = initialPayload.fileURLs.count
            guard total > 1 else { return nil }
            return AnyView(
                HStack(spacing: 7) {
                    ForEach(0..<total, id: \.self) { idx in
                        let selected = (idx == activeSpreadIndex)
                        Button {
                            withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                                activeSpreadIndex = idx
                            }
                        } label: {
                            Capsule()
                                .fill(selected ? stagePalette.studioCopperInk : stagePalette.studioSecondaryInk.opacity(0.36))
                                .frame(width: selected ? 20 : 6, height: 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(fzL("preview.spread_item_a11y", idx + 1))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 28)
            )

        case .printPDF:
            return AnyView(
                HStack(spacing: 8) {
                    ForEach(FolioPDFPreviewLayoutMode.allCases, id: \.rawValue) { mode in
                        let selected = (pdfLayoutMode == mode)
                        Button {
                            selectPDFLayoutMode(mode)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: mode == .singlePage ? "doc.plaintext" : "book")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(mode.label)
                                    .font(FolioType.micro)
                            }
                            .foregroundStyle(selected ? stagePalette.studioCopperInk : stagePalette.studioSecondaryInk)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(selected ? stagePalette.copperFill : stagePalette.studioOverlaySurface)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(
                                    selected ? stagePalette.studioCopperInk.opacity(0.50) : Color.white.opacity(0.10),
                                    lineWidth: hairline
                                )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("export_preview_pdf_mode_\(mode.rawValue)")
                    }
                }
                .frame(maxWidth: .infinity)
            )
        }
    }

    private func darkroomToggleChip(
        title: String,
        iconName: String,
        isOn: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(FolioType.labelSemibold)
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? stagePalette.studioPrimaryInk : stagePalette.studioSecondaryInk)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(isOn ? stagePalette.copperFill : stagePalette.studioOverlaySurface)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(
                    isOn ? stagePalette.studioCopperInk.opacity(0.55) : Color.white.opacity(0.12),
                    lineWidth: hairline
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(isToggleInteractionLocked)
        .opacity(isToggleInteractionLocked ? 0.48 : 1.0)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(isOn ? fzL("common.on") : fzL("common.off"))
    }

    // MARK: - Inline Error Banner (In-Place Timeout / Permission Fallback Without Closing Stage)

    private func inlineSaveErrorBanner(message: String, permissionDenied: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(stagePalette.studioCopperInk)
            Text(message)
                .font(FolioType.micro)
                .foregroundStyle(stagePalette.studioPrimaryInk)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if permissionDenied {
                Button(fzL("common.open_settings")) {
                    onOpenSystemSettings()
                }
                .font(FolioType.micro)
                .foregroundStyle(stagePalette.studioCopperInk)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .background(stagePalette.copperFill)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(stagePalette.studioOverlaySurface)
        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                .stroke(stagePalette.studioCopperInk.opacity(0.38), lineWidth: hairline)
        )
        .accessibilityIdentifier("export_preview_save_error_banner")
    }

    // MARK: - Bottom Dual-Track Action Dock

    private var bottomActionDock: some View {
        HStack(spacing: 10) {
            switch initialPayload.kind {
            case .revealVideo, .wechatSpreadImages, .desktopMockup:
                photosSaveDockButton
                primaryCopperShareButton(title: fzL("preview.btn.share_social"), iconName: "square.and.arrow.up") {
                    presentNativeShareSheet()
                }

            case .printPDF:
                Button {
                    presentPDFDocumentExport()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.system(size: 13, weight: .semibold))
                        Text(fzL("preview.btn.save_files"))
                            .font(FolioType.labelSemibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)
                    }
                    .foregroundStyle(stagePalette.studioPrimaryInk)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 122, minHeight: 50)
                    .background(stagePalette.studioOverlaySurface)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: hairline)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("export_preview_save_files_button")

                primaryCopperShareButton(title: fzL("preview.btn.share_print"), iconName: "square.and.arrow.up") {
                    presentNativeShareSheet()
                }
            }
        }
    }

    private var photosSaveDockButton: some View {
        let state = currentSaveButtonState
        let isDisabled = isRerenderingVideo || state == .saving || state == .saved

        return Button {
            handleInPreviewSaveToPhotosTap()
        } label: {
            HStack(spacing: 6) {
                switch state {
                case .idle:
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 13, weight: .semibold))
                    Text(fzL("export.save_photos"))
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                case .saving:
                    FolioDarkroomDevelopingIndicator(color: stagePalette.studioCopperInk, style: .compact)
                    Text(fzL("export.saving_photos"))
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                case .saved:
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                    Text(fzL("export.saved_photos"))
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                case .failed:
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                    Text(fzL("export.retry_save"))
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(
                state == .saved
                    ? stagePalette.emeraldText
                    : (state == .saving ? stagePalette.studioSecondaryInk : stagePalette.studioPrimaryInk)
            )
            .padding(.horizontal, 14)
            .frame(minWidth: 112, minHeight: 50)
            .background(
                state == .saved
                    ? stagePalette.emeraldFill
                    : stagePalette.studioOverlaySurface
            )
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous)
                    .stroke(
                        state == .saved
                            ? stagePalette.emeraldStroke
                            : Color.white.opacity(0.14),
                        lineWidth: state == .saved ? 1.0 : hairline
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isRerenderingVideo ? 0.45 : 1.0)
        .accessibilityIdentifier("export_preview_save_photos_button")
        .accessibilityValue(state == .saved ? fzL("export.saved_photos") : (state == .saving ? fzL("export.saving_photos") : fzL("export.not_saved")))
    }

    private func primaryCopperShareButton(
        title: String,
        iconName: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: iconName)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(FolioType.bodySemibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .foregroundStyle(stagePalette.previewStageBg)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(stagePalette.studioCopperInk)
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isRerenderingVideo)
        .opacity(isRerenderingVideo ? 0.50 : 1.0)
        .accessibilityIdentifier("export_preview_share_button")
    }

    // MARK: - Actions: In-Place Reveal Video Toggle (Cancel Stale + Monotonic Generation + Hot-Swap + Rollback)

    private var currentToggleOptions: FolioRevealVideoOptionFlags {
        FolioRevealVideoOptionFlags(
            includePaperAudio: revealVideoIncludePaperAudio,
            includeMicroStamp: revealVideoIncludeMicroStamp
        )
    }

    private func rollbackTogglesToLoadedVideo() {
        let loaded = rerenderCoordinator.activeOptions
        revealVideoIncludePaperAudio = loaded.includePaperAudio
        revealVideoIncludeMicroStamp = loaded.includeMicroStamp
        playerController.syncPlaybackReadiness(
            canPlayNow: stageLifecycle.canPlayMediaNow,
            includePaperAudio: loaded.includePaperAudio
        )
    }

    private func verifyLoadedRevealVideoMatchesToggles() -> Bool {
        let requested = currentToggleOptions
        let expectedBinding = store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                includeMicroStamp: requested.includeMicroStamp,
                includePaperAudio: requested.includePaperAudio
            )
        )
        guard rerenderCoordinator.canExportCurrentVideo(
            requestedOptions: requested,
            expectedBinding: expectedBinding
        ), activeVideoBinding == expectedBinding else {
            rollbackTogglesToLoadedVideo()
            showPreviewToast(fzL("preview.toast.toggle_mismatch"))
            return false
        }
        return true
    }

    private func toggleRevealVideoOption(toggleAudio: Bool) {
        guard !isSavingPhotosLocally, !stageLifecycle.isSystemModalPresented else { return }
        if toggleAudio {
            revealVideoIncludePaperAudio.toggle()
            // Immediately mute & release exclusive `.playback` focus when turned off so background music resumes right away
            if !revealVideoIncludePaperAudio {
                playerController.setAudioEnabled(false)
            }
        } else {
            revealVideoIncludeMicroStamp.toggle()
        }

        let targetOptions = currentToggleOptions
        let newConfig = FolioRevealVideoExporter.ExportConfiguration(
            includeMicroStamp: targetOptions.includeMicroStamp,
            includePaperAudio: targetOptions.includePaperAudio
        )
        let targetBinding = store.revealVideoExportBindingKey(configuration: newConfig)

        // Clear any local error/request ID from the previous binding
        pendingSaveRequestID = nil
        localSaveErrorMessage = nil
        localSavePermissionDenied = false

        activeRerenderTask?.cancel()
        activeRerenderTask = nil
        playerController.setRerenderTask(nil)

        let action = rerenderCoordinator.beginToggle(
            targetBinding: targetBinding,
            targetOptions: targetOptions
        )
        switch action {
        case .alreadyActive:
            isRerenderingVideo = false
            playerController.syncPlaybackReadiness(
                canPlayNow: stageLifecycle.canPlayMediaNow,
                includePaperAudio: targetOptions.includePaperAudio
            )
            return

        case .useCached(let cachedURL):
            isRerenderingVideo = false
            activeVideoURL = cachedURL
            activeVideoBinding = targetBinding
            if let cachedResult = cachedVideoResultByBinding[targetBinding] {
                activeVideoDuration = cachedResult.durationSeconds
                activeVideoWidth = cachedResult.width
                activeVideoHeight = cachedResult.height
                onSyncReadyRevealVideo(cachedURL, targetBinding, cachedResult)
            } else {
                let fallbackResult = FolioRevealVideoExporter.ExportResult(
                    fileURL: cachedURL,
                    width: activeVideoWidth,
                    height: activeVideoHeight,
                    fps: 30,
                    durationSeconds: activeVideoDuration,
                    frameCount: max(1, Int((activeVideoDuration * 30.0).rounded())),
                    fileSizeBytes: (try? FileManager.default.attributesOfItem(atPath: cachedURL.path)[.size] as? Int64) ?? 0,
                    hasAudioTrack: targetOptions.includePaperAudio,
                    includeMicroStamp: targetOptions.includeMicroStamp,
                    includePaperAudio: targetOptions.includePaperAudio
                )
                onSyncReadyRevealVideo(cachedURL, targetBinding, fallbackResult)
            }
            if playerController.loadedURL == cachedURL {
                playerController.syncPlaybackReadiness(
                    canPlayNow: stageLifecycle.canPlayMediaNow,
                    includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio
                )
            } else {
                playerController.loadItem(
                    url: cachedURL,
                    durationSeconds: activeVideoDuration,
                    includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio,
                    canPlayNow: stageLifecycle.canPlayMediaNow,
                    preservePauseState: false
                )
            }
            FolioHaptics.trigger(.detent)
            return

        case .startRender(let gen, let renderBinding):
            isRerenderingVideo = true
            let snap = store.snapshot
            let task = Task.detached(priority: .userInitiated) {
                await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
                defer {
                    Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
                }
                do {
                    try Task.checkCancellation()
                    let result = try await FolioRevealVideoExporter.exportRevealVideo(
                        from: snap,
                        configuration: newConfig
                    )
                    try Task.checkCancellation()
                    await MainActor.run {
                        guard self.stageLifecycle.canAcceptRerenderCompletion,
                              self.rerenderCoordinator.acceptCompletion(
                                generation: gen,
                                binding: renderBinding,
                                fileURL: result.fileURL,
                                options: targetOptions
                              )
                        else { return }
                        self.isRerenderingVideo = false
                        self.activeVideoURL = result.fileURL
                        self.activeVideoBinding = renderBinding
                        self.activeVideoDuration = result.durationSeconds
                        self.activeVideoWidth = result.width
                        self.activeVideoHeight = result.height
                        self.cachedVideoResultByBinding[renderBinding] = result
                        self.stageExportLease.retain([result.fileURL])
                        self.onSyncReadyRevealVideo(result.fileURL, renderBinding, result)
                        self.playerController.loadItem(
                            url: result.fileURL,
                            durationSeconds: result.durationSeconds,
                            includePaperAudio: result.includePaperAudio,
                            canPlayNow: self.stageLifecycle.canPlayMediaNow,
                            preservePauseState: false
                        )
                        if self.stageLifecycle.canPlayMediaNow {
                            FolioHaptics.trigger(.detent)
                        }
                    }
                } catch is CancellationError {
                    await MainActor.run {
                        guard self.stageLifecycle.canAcceptRerenderCompletion,
                              self.rerenderCoordinator.recordFailureOrCancel(generation: gen)
                        else { return }
                        self.isRerenderingVideo = false
                        self.rollbackTogglesToLoadedVideo()
                    }
                } catch {
                    await MainActor.run {
                        guard self.stageLifecycle.canAcceptRerenderCompletion,
                              self.rerenderCoordinator.recordFailureOrCancel(generation: gen)
                        else { return }
                        self.isRerenderingVideo = false
                        self.rollbackTogglesToLoadedVideo()
                        self.showPreviewToast(fzL("preview.toast.rerender_failed"))
                        FolioHaptics.notifyError()
                    }
                }
            }
            activeRerenderTask = task
            playerController.setRerenderTask(task)
        }
    }

    // MARK: - Actions: In-Preview Photos Save (Per-Request Idempotency, Stays Open on Success)

    private func handleInPreviewSaveToPhotosTap() {
        guard !isRerenderingVideo, !isSavingPhotosLocally else { return }
        switch initialPayload.kind {
        case .revealVideo:
            saveActiveRevealVideoToPhotos()
        case .wechatSpreadImages:
            saveSpreadImagesToPhotos()
        case .desktopMockup:
            saveDesktopMockupToPhotos()
        case .printPDF:
            break
        }
    }

    private func saveDesktopMockupToPhotos() {
        let binding = initialPayload.binding
        guard let mockupURL = initialPayload.fileURLs.first,
              FileManager.default.fileExists(atPath: mockupURL.path)
        else {
            showPreviewToast(fzL("preview.toast.mockup_missing"))
            return
        }
        let requestID = pendingSaveRequestID ?? UUID()
        pendingSaveRequestID = requestID
        let decision = store.desktopMockupSaveDecision(for: binding, saveRequestID: requestID)
        switch decision {
        case .alreadySavedWithFiles, .alreadySavedRegenerateShareFilesOnly:
            localSaveErrorMessage = nil
            localSavePermissionDenied = false
            return
        case .alreadySubmittedPendingConfirmation:
            localSaveErrorMessage = nil
            showPreviewToast(fzL("preview.toast.mockup_saving"))
            return
        case .writeToPhotos:
            break
        }

        isSavingPhotosLocally = true
        localSaveErrorMessage = nil
        localSavePermissionDenied = false

        BatchPhotoKitSaver.save(
            fileURLs: [mockupURL],
            onDenied: {
                isSavingPhotosLocally = false
                localSavePermissionDenied = true
                localSaveErrorMessage = fzL("export.perm.denied_short")
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                isSavingPhotosLocally = false
                localSavePermissionDenied = false
                localSaveErrorMessage = msg
                FolioHaptics.notifyError()
            },
            onCommitSubmitted: {
                store.recordDesktopMockupCommitStarted(
                    binding: binding,
                    fileURL: mockupURL,
                    requestID: requestID
                )
            },
            onRealPhotoKitOutcome: { outcome in
                switch outcome {
                case .success:
                    store.recordDesktopMockupCommitSettled(
                        binding: binding,
                        fileURL: mockupURL,
                        requestID: requestID,
                        succeeded: true
                    )
                case .failure:
                    store.recordDesktopMockupCommitSettled(
                        binding: binding,
                        fileURL: mockupURL,
                        requestID: requestID,
                        succeeded: false
                    )
                }
            },
            onComplete: { res in
                isSavingPhotosLocally = false
                switch res {
                case .success:
                    localSaveErrorMessage = nil
                    localSavePermissionDenied = false
                    FolioHapticsEngine.shared.triggerExportSuccess()
                    showPreviewToast(fzL("preview.toast.mockup_saved"))
                case .failure(let err):
                    localSaveErrorMessage = err.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    private func saveActiveRevealVideoToPhotos() {
        guard verifyLoadedRevealVideoMatchesToggles() else { return }
        let binding = activeVideoBinding
        let videoURL = activeVideoURL
        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            showPreviewToast(fzL("preview.toast.reel_missing"))
            return
        }
        // Reuse pendingSaveRequestID on retry so a timed-out PhotoKit commit NEVER writes a duplicate video!
        let requestID = pendingSaveRequestID ?? UUID()
        pendingSaveRequestID = requestID
        let decision = store.revealVideoSaveDecision(for: binding, saveRequestID: requestID)
        switch decision {
        case .alreadySavedWithFiles, .alreadySavedRegenerateShareFilesOnly:
            localSaveErrorMessage = nil
            localSavePermissionDenied = false
            return
        case .alreadySubmittedPendingConfirmation:
            localSaveErrorMessage = nil
            showPreviewToast(fzL("preview.toast.saving_wait"))
            return
        case .writeToPhotos:
            break
        }

        isSavingPhotosLocally = true
        localSaveErrorMessage = nil
        localSavePermissionDenied = false

        BatchPhotoKitSaver.saveVideo(
            fileURL: videoURL,
            onDenied: {
                isSavingPhotosLocally = false
                guard binding == activeVideoBinding else { return }
                localSavePermissionDenied = true
                localSaveErrorMessage = fzL("export.perm.denied_short")
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                isSavingPhotosLocally = false
                guard binding == activeVideoBinding else { return }
                localSavePermissionDenied = false
                localSaveErrorMessage = msg
                FolioHaptics.notifyError()
            },
            onCommitSubmitted: {
                store.recordRevealVideoCommitStarted(
                    binding: binding,
                    fileURL: videoURL,
                    requestID: requestID
                )
            },
            onRealPhotoKitOutcome: { outcome in
                switch outcome {
                case .success:
                    store.recordRevealVideoCommitSettled(
                        binding: binding,
                        fileURL: videoURL,
                        requestID: requestID,
                        succeeded: true
                    )
                case .failure:
                    store.recordRevealVideoCommitSettled(
                        binding: binding,
                        fileURL: videoURL,
                        requestID: requestID,
                        succeeded: false
                    )
                }
            },
            onComplete: { res in
                isSavingPhotosLocally = false
                guard binding == activeVideoBinding else { return }
                switch res {
                case .success:
                    localSaveErrorMessage = nil
                    localSavePermissionDenied = false
                    FolioHaptics.trigger(.shutter)
                    showPreviewToast(fzL("stage.share.saved_photos"))
                case .failure(let err):
                    localSaveErrorMessage = err.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    private func saveSpreadImagesToPhotos() {
        let binding = initialPayload.binding
        let urls = initialPayload.fileURLs
        guard !urls.isEmpty, urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
            showPreviewToast(fzL("preview.toast.spread_missing"))
            return
        }
        // Reuse pendingSaveRequestID on retry so a timed-out PhotoKit commit NEVER writes duplicate spread images!
        let requestID = pendingSaveRequestID ?? UUID()
        pendingSaveRequestID = requestID
        let decision = store.spreadImagesSaveDecision(for: binding, saveRequestID: requestID)
        switch decision {
        case .alreadySavedWithFiles, .alreadySavedRegenerateShareFilesOnly:
            localSaveErrorMessage = nil
            localSavePermissionDenied = false
            return
        case .alreadySubmittedPendingConfirmation:
            localSaveErrorMessage = nil
            showPreviewToast(fzL("preview.toast.spread_saving"))
            return
        case .writeToPhotos:
            break
        }

        isSavingPhotosLocally = true
        localSaveErrorMessage = nil
        localSavePermissionDenied = false

        BatchPhotoKitSaver.save(
            fileURLs: urls,
            onDenied: {
                isSavingPhotosLocally = false
                localSavePermissionDenied = true
                localSaveErrorMessage = fzL("export.perm.denied_short")
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                isSavingPhotosLocally = false
                localSavePermissionDenied = false
                localSaveErrorMessage = msg
                FolioHaptics.notifyError()
            },
            onCommitSubmitted: {
                store.recordSpreadImagesCommitStarted(
                    binding: binding,
                    fileURLs: urls,
                    expectedCount: urls.count,
                    requestID: requestID
                )
            },
            onRealPhotoKitOutcome: { outcome in
                switch outcome {
                case .success(let savedCount):
                    store.recordSpreadImagesCommitSettled(
                        binding: binding,
                        fileURLs: urls,
                        savedCount: savedCount,
                        requestID: requestID,
                        succeeded: true
                    )
                case .failure:
                    store.recordSpreadImagesCommitSettled(
                        binding: binding,
                        fileURLs: urls,
                        savedCount: nil,
                        requestID: requestID,
                        succeeded: false
                    )
                }
            },
            onComplete: { res in
                isSavingPhotosLocally = false
                switch res {
                case .success(let count):
                    localSaveErrorMessage = nil
                    localSavePermissionDenied = false
                    FolioHaptics.trigger(.shutter)
                    showPreviewToast(fzL("preview.toast.spread_saved", count))
                case .failure(let err):
                    localSaveErrorMessage = err.localizedDescription
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    // MARK: - Actions: Native System Share & Files Export (Presented Directly Over Preview Stage)

    private func presentNativeShareSheet() {
        let urls: [URL]
        let shareBinding: ExportBindingKey
        switch initialPayload.kind {
        case .revealVideo:
            guard verifyLoadedRevealVideoMatchesToggles() else { return }
            urls = [activeVideoURL]
            shareBinding = activeVideoBinding
        case .wechatSpreadImages, .printPDF, .desktopMockup:
            urls = initialPayload.fileURLs
            shareBinding = initialPayload.binding
        }
        guard !urls.isEmpty, urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
            showPreviewToast(fzL("preview.toast.file_missing"))
            return
        }
        let payload = FolioShareActivityPayloadPolicy.resolve(
            kind: initialPayload.kind,
            fileURLs: urls,
            preparedCaption: preparedCaption,
            copyStyle: activeCopyStyle
        )
        var activityItems: [Any] = payload.fileURLs
        if let caption = payload.captionToAttach {
            activityItems.append(FolioShareCaptionItemSource(caption: caption))
        }
        let capturedKind = initialPayload.kind
        let capturedRequestID = pendingSaveRequestID ?? UUID()
        let didPresent = modalPresenter.presentActivityShare(items: activityItems) { activityType, completed in
            stageLifecycle.handleSystemModalPresentation(isPresented: false)
            if initialPayload.kind == .revealVideo {
                playerController.syncPlaybackReadiness(
                    canPlayNow: stageLifecycle.canPlayMediaNow,
                    includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio
                )
            }
            guard completed else { return }
            if activityType == .saveToCameraRoll {
                if store.recordExternalSystemCameraRollSave(
                    kind: capturedKind,
                    binding: shareBinding,
                    fileURLs: urls,
                    requestID: capturedRequestID
                ) {
                    localSaveErrorMessage = nil
                    localSavePermissionDenied = false
                    isSavingPhotosLocally = false
                }
            }
            showPreviewToast(FolioZeroRootView.honestShareCompletionToast(for: activityType))
        }
        if didPresent {
            stageLifecycle.handleSystemModalPresentation(isPresented: true)
            if initialPayload.kind == .revealVideo {
                playerController.suspendForTemporaryInterruption()
            }
        }
    }

    private func presentPDFDocumentExport() {
        guard let pdfURL = initialPayload.fileURLs.first,
              FileManager.default.fileExists(atPath: pdfURL.path)
        else {
            showPreviewToast(fzL("preview.toast.pdf_missing"))
            return
        }
        let didPresent = modalPresenter.presentDocumentExport(urls: [pdfURL]) { exported in
            stageLifecycle.handleSystemModalPresentation(isPresented: false)
            if exported {
                FolioHaptics.trigger(.shutter)
                showPreviewToast(fzL("stage.share.saved_files"))
            }
        }
        if didPresent {
            stageLifecycle.handleSystemModalPresentation(isPresented: true)
        }
    }

    // MARK: - Gestures, Metadata & Lifecycle Cleanup

    private var headerPullDownGesture: some Gesture {
        stagePullDownGesture(enabled: true)
    }

    private func stagePullDownGesture(enabled: Bool) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard enabled,
                      value.translation.height > 0,
                      value.translation.height > abs(value.translation.width) * 1.15
                else { return }
                pullDownOffsetY = value.translation.height
            }
            .onEnded { value in
                guard enabled, pullDownOffsetY > 0 else { return }
                let predicted = value.predictedEndTranslation.height
                if pullDownOffsetY > 96 || predicted > 240 {
                    dismissStage()
                } else {
                    withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                        pullDownOffsetY = 0
                    }
                }
            }
    }

    private func selectPDFLayoutMode(_ mode: FolioPDFPreviewLayoutMode) {
        guard pdfLayoutMode != mode else { return }
        if mode == .twoUpBook && activePDFPageIndex == 0 && activePDFTotalPages >= 2 {
            if let firstSpreadOneBased = initialPayload.pdfCrossSpreadStartPages.first,
               firstSpreadOneBased >= 2, firstSpreadOneBased <= activePDFTotalPages
            {
                activePDFPageIndex = firstSpreadOneBased - 1
            } else {
                activePDFPageIndex = 1
            }
        }
        withAnimation(reduceMotion ? .none : FolioMotion.snap) {
            pdfLayoutMode = mode
        }
    }

    private func loadSpreadImageDimensions() {
        let urls = initialPayload.fileURLs
        Task.detached(priority: .utility) {
            var resolved: [Int: (width: Int, height: Int)] = [:]
            for (idx, url) in urls.enumerated() {
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                   let w = props[kCGImagePropertyPixelWidth] as? Int,
                   let h = props[kCGImagePropertyPixelHeight] as? Int
                {
                    resolved[idx] = (w, h)
                }
            }
            await MainActor.run {
                self.spreadPixelSizesByIndex = resolved
            }
        }
    }

    private func showPreviewToast(_ message: String) {
        previewToastTask?.cancel()
        withAnimation(reduceMotion ? .none : FolioMotion.snap) {
            previewToastMessage = message
        }
        previewToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                previewToastMessage = nil
            }
        }
    }

    private func teardownPermanently() {
        stageLifecycle.markPermanentlyClosed()
        activeRerenderTask?.cancel()
        activeRerenderTask = nil
        playerController.setRerenderTask(nil)
        previewToastTask?.cancel()
        previewToastTask = nil
        if initialPayload.kind == .revealVideo {
            playerController.stopAndRelease()
        }
        stageExportLease.releaseAll()
    }

    private func dismissStage() {
        guard stageLifecycle.canBeginDismiss else { return }
        teardownPermanently()
        onClose()
    }

    #if DEBUG
    private func handleDebugActionNotification(_ note: Notification) {
        guard let action = note.userInfo?["action"] as? String else { return }
        switch action {
        case "toggle_paper_audio":
            if initialPayload.kind == .revealVideo {
                toggleRevealVideoOption(toggleAudio: true)
            }
        case "toggle_micro_stamp":
            if initialPayload.kind == .revealVideo {
                toggleRevealVideoOption(toggleAudio: false)
            }
        case "toggle_pause":
            if initialPayload.kind == .revealVideo {
                playerController.togglePlayPause(
                    canPlayNow: stageLifecycle.canPlayMediaNow,
                    includePaperAudio: rerenderCoordinator.effectivePlaybackIncludePaperAudio
                )
            }
        case "share":
            presentNativeShareSheet()
        case "save_photos":
            handleInPreviewSaveToPhotosTap()
        case "save_files":
            if initialPayload.kind == .printPDF {
                presentPDFDocumentExport()
            }
        case "pdf_two_up":
            if initialPayload.kind == .printPDF {
                selectPDFLayoutMode(.twoUpBook)
            }
        case "pdf_single":
            if initialPayload.kind == .printPDF {
                selectPDFLayoutMode(.singlePage)
            }
        case "wide_spread":
            if initialPayload.kind == .wechatSpreadImages {
                if let wideIdx = spreadPixelSizesByIndex.first(where: { $0.value.width > $0.value.height })?.key {
                    activeSpreadIndex = wideIdx
                } else if activeSpreadIndex + 1 < initialPayload.fileURLs.count {
                    activeSpreadIndex += 1
                }
            }
        case "next_spread":
            if initialPayload.kind == .wechatSpreadImages, activeSpreadIndex + 1 < initialPayload.fileURLs.count {
                activeSpreadIndex += 1
            }
        case "close":
            dismissStage()
        default:
            break
        }
    }
    #endif
}
#endif
