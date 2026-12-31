import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Single-Source Navigation Exit Decision & Gesture Ownership Chain

/// Unified exit decision consumed by top-bar actions, pull-down gestures, grabber swipes, and accessibility escape.
/// Ownership order:
/// System modal & busy task -> Topmost fullscreen -> Text input / Framing / Swap / Dial panel -> Contact Sheet -> Stage -> Gallery
public enum FolioExitAction: Equatable, Sendable {
    case blockedByBusyTask
    case commitOrDismissInlineText
    case exitFramingToPhotoTools
    case closePhotoSwapStrip
    case clearPhotoSelection
    case collapseDialPanel
    case exitContactSheetToStage
    case returnToGalleryWall
    case noneOnRoot
}

public struct FolioNavigationStateSnapshot: Equatable, Sendable {
    public let isViewingGalleryWall: Bool
    public let isBusyOrExportingOrImporting: Bool
    public let hasInlineTextEditor: Bool
    public let isFramingPhoto: Bool
    public let isShowingPhotoSwapStrip: Bool
    public let hasSelectedPhoto: Bool
    public let hasExpandedDialTab: Bool
    public let isShowingContactSheet: Bool

    public init(
        isViewingGalleryWall: Bool,
        isBusyOrExportingOrImporting: Bool = false,
        hasInlineTextEditor: Bool = false,
        isFramingPhoto: Bool = false,
        isShowingPhotoSwapStrip: Bool = false,
        hasSelectedPhoto: Bool = false,
        hasExpandedDialTab: Bool = false,
        isShowingContactSheet: Bool = false
    ) {
        self.isViewingGalleryWall = isViewingGalleryWall
        self.isBusyOrExportingOrImporting = isBusyOrExportingOrImporting
        self.hasInlineTextEditor = hasInlineTextEditor
        self.isFramingPhoto = isFramingPhoto
        self.isShowingPhotoSwapStrip = isShowingPhotoSwapStrip
        self.hasSelectedPhoto = hasSelectedPhoto
        self.hasExpandedDialTab = hasExpandedDialTab
        self.isShowingContactSheet = isShowingContactSheet
    }
}

public enum FolioGesturePolicy {
    public static let maxLeftEdgeStripWidth: CGFloat = 28.0
    public static let edgeAxisLockDistance: CGFloat = 10.0
    public static let edgeAxisRatio: CGFloat = 1.5
    public static let edgeCommitWidthFraction: CGFloat = 0.32
    public static let edgeCommitMinDistance: CGFloat = 44.0
    public static let edgeCommitMinVelocity: CGFloat = 850.0
    public static let edgeSpringBackDuration: Double = 0.22

    public static let pullDownAxisRatio: CGFloat = 1.4
    public static let pullDownMaxCommitDistance: CGFloat = 110.0
    public static let pullDownHeightFraction: CGFloat = 0.18
    public static let pullDownMinVelocityDistance: CGFloat = 44.0
    public static let pullDownMinVelocity: CGFloat = 900.0

    /// Resolves the single authoritative one-step exit action for the current workspace hierarchy.
    public static func resolveExitAction(for state: FolioNavigationStateSnapshot) -> FolioExitAction {
        if state.isBusyOrExportingOrImporting {
            return .blockedByBusyTask
        }
        if state.hasInlineTextEditor {
            return .commitOrDismissInlineText
        }
        if state.isFramingPhoto {
            return .exitFramingToPhotoTools
        }
        if state.isShowingPhotoSwapStrip {
            return .closePhotoSwapStrip
        }
        if state.hasSelectedPhoto {
            return .clearPhotoSelection
        }
        if state.hasExpandedDialTab {
            return .collapseDialPanel
        }
        if state.isShowingContactSheet {
            return .exitContactSheetToStage
        }
        if !state.isViewingGalleryWall {
            return .returnToGalleryWall
        }
        return .noneOnRoot
    }

    /// Left-edge swipe-to-gallery is ONLY enabled on plain Stage (disabled during dial, selection, swap, framing, text input, contact sheet, or busy tasks).
    public static func canEnableStageLeftEdgeBack(for state: FolioNavigationStateSnapshot) -> Bool {
        !state.isViewingGalleryWall
            && !state.isBusyOrExportingOrImporting
            && !state.hasInlineTextEditor
            && !state.isFramingPhoto
            && !state.isShowingPhotoSwapStrip
            && !state.hasSelectedPhoto
            && !state.hasExpandedDialTab
            && !state.isShowingContactSheet
    }

    /// Computes physical candidate width of the left-edge pan strip (capped at 28pt, shrunk to real whitespace outside paper/content).
    public static func resolvedLeftEdgeStripWidth(realLeftMargin: CGFloat) -> CGFloat {
        max(0, min(maxLeftEdgeStripWidth, floor(realLeftMargin)))
    }

    /// 10pt axis lock: horizontal rightward travel must exceed 1.5× vertical magnitude.
    public static func shouldLockLeftEdgeBackPan(dx: CGFloat, dy: CGFloat) -> Bool {
        let distance = hypot(dx, dy)
        guard distance >= edgeAxisLockDistance else { return false }
        return dx > 0 && dx > abs(dy) * edgeAxisRatio
    }

    /// Commits left-edge back when displacement > 32% width OR (>= 44pt AND velocityX > 850 pt/s).
    public static func shouldCommitLeftEdgeBack(
        translationX: CGFloat,
        velocityX: CGFloat,
        containerWidth: CGFloat
    ) -> Bool {
        let safeW = max(200, containerWidth)
        if translationX > safeW * edgeCommitWidthFraction {
            return true
        }
        if translationX >= edgeCommitMinDistance && velocityX > edgeCommitMinVelocity {
            return true
        }
        return false
    }

    /// Pull-down dismiss axis check: strictly downward and dy > 1.4 * |dx|.
    public static func shouldBeginPullDown(dx: CGFloat, dy: CGFloat) -> Bool {
        dy > 0 && dy > abs(dx) * pullDownAxisRatio
    }

    /// Commits pull-down dismiss when dy > min(110pt, 18%H) OR (dy >= 44pt AND velocityY > 900 pt/s).
    public static func shouldCommitPullDown(
        translationY: CGFloat,
        velocityY: CGFloat,
        availableHeight: CGFloat
    ) -> Bool {
        let safeH = max(200, availableHeight)
        let threshold = min(pullDownMaxCommitDistance, safeH * pullDownHeightFraction)
        if translationY > threshold {
            return true
        }
        if translationY >= pullDownMinVelocityDistance && velocityY > pullDownMinVelocity {
            return true
        }
        return false
    }
}

// MARK: - P0-1 Glassine Unseal Tear-Strip Policy (Pure Math, Unit-Testable)

/// Single source of truth for the Home Glassine Private-Issue tear-strip physics, thresholds, and vellum reveal curve.
public enum FolioUnsealTearStripPolicy {
    public static let stripHeight: CGFloat = 52.0
    public static let handleWidth: CGFloat = 44.0
    public static let handleHeight: CGFloat = 36.0
    public static let axisRatio: CGFloat = 1.4
    public static let commitProgressThreshold: CGFloat = 0.58
    public static let commitVelocityThreshold: CGFloat = 680.0
    public static let ratchetStepInterval: CGFloat = 0.18
    public static let tapRevealDuration: Double = 0.22

    /// Strictly claims horizontal rightward tear gestures so vertical gallery scrolling is 100% never intercepted.
    public static func shouldBeginTearPan(velocityX: CGFloat, velocityY: CGFloat) -> Bool {
        velocityX > 0 && abs(velocityX) > abs(velocityY) * axisRatio
    }

    /// Normalizes horizontal drag displacement into `[0, 1]` along the usable tear track width.
    public static func normalizedProgress(translationX: CGFloat, usableTrackWidth: CGFloat) -> CGFloat {
        let safeTrack = max(1.0, usableTrackWidth)
        return min(1.0, max(0.0, translationX / safeTrack))
    }

    /// Commits unseal when tear progress crosses 58% OR rightward flick velocity reaches 680 pt/s.
    public static func shouldCommitTear(progress: CGFloat, velocityX: CGFloat) -> Bool {
        progress >= commitProgressThreshold || (progress >= 0.18 && velocityX >= commitVelocityThreshold)
    }

    /// Translucent vellum opacity linearly peels back from 0.90 to 0.12 as tear progresses 0 -> 1.
    public static func vellumOpacity(for progress: CGFloat) -> Double {
        let p = Double(min(1.0, max(0.0, progress)))
        return 0.90 - (0.90 - 0.12) * p
    }

    /// Initial soft glassine blur (2.0pt) clears linearly to crisp 0pt; disabled under Reduce Motion.
    public static func peekImageBlurRadius(for progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0.0 }
        let p = min(1.0, max(0.0, progress))
        return max(0.0, 2.0 * (1.0 - p))
    }

    /// Subtle latent photo settle from 1.03 -> 1.00 as vellum slides open; static 1.0 under Reduce Motion.
    public static func peekImageScale(for progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 1.0 }
        let p = min(1.0, max(0.0, progress))
        return 1.03 - 0.03 * p
    }

    /// Restrained card micro-lift once threshold is crossed (1.008), signalling release-to-open.
    public static func cardScale(for progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 1.0 }
        return progress >= commitProgressThreshold ? 1.008 : 1.0
    }

    /// Micro-label ("滑动拆封") fades out cleanly ahead of the approaching pull tab.
    public static func trackLabelOpacity(for progress: CGFloat) -> Double {
        let p = Double(min(1.0, max(0.0, progress)))
        return max(0.0, 1.0 - p * 2.2)
    }

    /// Discrete paper-perforation haptic bucket index (one light tick every 18% travel).
    public static func ratchetBucket(for progress: CGFloat) -> Int {
        let p = min(1.0, max(0.0, progress))
        return Int(floor(p / ratchetStepInterval))
    }
}

/// Authoritative unseal card lock & progress state machine shared by `FolioGalleryWallView` and unit tests.
/// Tracks both Phase 3A/3B recommendation probe (`activeRecommendationCardId`) AND Phase 3C streaming import
/// (`hasStreamingImportPreview`), guaranteeing cancellation or early exit immediately unlocks unsealing.
public struct FolioUnsealCardLockState: Equatable, Sendable {
    public var committedCardId: String? = nil
    public var observedImportActivity: Bool = false
    public var tearProgressByCard: [String: CGFloat] = [:]
    public var lastTearBucketByCard: [String: Int] = [:]
    public var crossedThresholdCardIds: Set<String> = []

    public init() {}

    public var isLocked: Bool {
        committedCardId != nil
    }

    public mutating func beginCommit(cardId: String) {
        committedCardId = cardId
        observedImportActivity = false
        tearProgressByCard[cardId] = 1.0
        crossedThresholdCardIds.remove(cardId)
        lastTearBucketByCard.removeValue(forKey: cardId)
    }

    /// Synchronizes lock state with live recommendation-probe and streaming-import activity.
    /// Returns `true` when the card was unlocked and its vellum should fold back.
    @discardableResult
    public mutating func syncImportLifecycle(
        activeRecommendationCardId: String?,
        hasStreamingImportPreview: Bool,
        isViewingGalleryOrEmptyLanding: Bool
    ) -> Bool {
        let hasActiveImport = (activeRecommendationCardId != nil) || hasStreamingImportPreview
        if hasActiveImport {
            observedImportActivity = true
            return false
        }
        if committedCardId != nil && observedImportActivity && isViewingGalleryOrEmptyLanding {
            reset()
            return true
        }
        return false
    }

    /// Resets lock & tear progress immediately (used on explicit cancel, early-return failure, or returning to gallery wall).
    public mutating func reset() {
        committedCardId = nil
        observedImportActivity = false
        tearProgressByCard.removeAll()
        lastTearBucketByCard.removeAll()
        crossedThresholdCardIds.removeAll()
    }
}

/// Pure coordinator rules preventing VernierRuler drags from repeatedly cancelling and restarting
/// the 0%/100% GPU film-blend pair or triggering redundant full-deck re-renders mid-drag.
public enum FilmBlendRenderCoordinatorPolicy {
    /// Returns `true` only when a new background blend-pair render should actually be launched.
    /// Coalesces repeated `onStepChange` ticks while the same `anchorKey` is already rendering in flight.
    public static func shouldStartNewBlendTask(
        anchorKey: String,
        readyKey: String?,
        hasReadyImages: Bool,
        inFlightKey: String?
    ) -> Bool {
        if readyKey == anchorKey && hasReadyImages {
            return false
        }
        if inFlightKey == anchorKey {
            return false
        }
        return true
    }

    /// Defers underlying multi-page deck re-renders while the user is actively scrubbing the film ruler
    /// so scrubbing stays pure 60fps GPU alpha-blend and commits ONE exact render on release.
    public static func shouldDeferUnderlyingDeckRender(
        liveFilmBlendIntensity: Double?
    ) -> Bool {
        liveFilmBlendIntensity != nil
    }
}

/// Evaluates whether a darkroom editing session has real unsaved semantic changes (normalized values + group-apply intent).
public enum DarkroomDirtyStateEvaluator {
    public static func normalizeGrade(_ grade: ManualGrade?) -> ManualGrade? {
        guard let grade else { return nil }
        let clamped = GradingEngine.clampGrade(grade)
        return clamped.isNeutral ? nil : clamped
    }

    public static func hasUnsavedChanges(
        baselineGrade: ManualGrade?,
        baselineMonochrome: Bool,
        baselineApplyToGroup: Bool,
        draftGrade: ManualGrade,
        draftMonochrome: Bool,
        draftApplyToGroup: Bool,
        groupHasOtherEligibleTargets: Bool
    ) -> Bool {
        let baseNorm = normalizeGrade(baselineGrade)
        let draftNorm = normalizeGrade(draftGrade)
        if baseNorm != draftNorm || baselineMonochrome != draftMonochrome {
            return true
        }
        // If user toggled group sync ON for an already-graded photo that has other syncable targets, that is a real group-apply intent
        if draftApplyToGroup && !baselineApplyToGroup && (draftNorm != nil || draftMonochrome) && groupHasOtherEligibleTargets {
            return true
        }
        return false
    }
}

/// Pure layout contract for single-line keyboard-docked `UITextField` wrappers and input-hosting sheets.
/// Enforces bounded single-line height regardless of greedy vertical proposals from parent `VStack` containers.
public enum FolioInlineInputLayoutSpec {
    public static let minimumSingleLineHeight: CGFloat = 44
    public static let maximumSingleLineHeight: CGFloat = 56
    public static let verticalInsetPadding: CGFloat = 18
    public static let idealFallbackWidth: CGFloat = 160
    public static let flexibleMaxWidth: CGFloat = 10_000

    /// Always clamps a single-line text field to `[44, 56]` pt regardless of tall container proposals.
    public static func resolvedSingleLineHeight(measuredTextHeight: CGFloat) -> CGFloat {
        guard measuredTextHeight.isFinite, measuredTextHeight > 0 else {
            return minimumSingleLineHeight
        }
        let target = ceil(measuredTextHeight) + verticalInsetPadding
        return min(maximumSingleLineHeight, max(minimumSingleLineHeight, target))
    }

    /// Resolves `UIViewRepresentable.sizeThatFits` so the input fills remaining horizontal space cleanly
    /// without pushing sibling Cancel/Done buttons or stretching vertically when keyboard/parent height changes.
    public static func resolvedSize(
        proposedWidth: CGFloat?,
        proposedHeight: CGFloat?,
        measuredTextHeight: CGFloat
    ) -> CGSize {
        _ = proposedHeight // Intentionally ignore greedy vertical proposals for single-line fields.
        let height = resolvedSingleLineHeight(measuredTextHeight: measuredTextHeight)
        let width: CGFloat
        if let proposedWidth {
            if proposedWidth.isInfinite {
                width = flexibleMaxWidth
            } else if proposedWidth.isFinite {
                width = max(0, proposedWidth)
            } else {
                width = idealFallbackWidth
            }
        } else {
            width = idealFallbackWidth
        }
        return CGSize(width: width, height: height)
    }

    /// Every sheet containing a text input must permit `.large` expansion so software keyboards + CJK candidate bars never crush content.
    public static let customComposeSheetAllowsLargeDetent: Bool = true
    public static let layoutStyleSheetAllowsLargeDetent: Bool = true
}

// MARK: - Platform-Independent IME Inline Text Commit State Machine

/// Governs Chinese/Japanese IME composition confirmation, single-shot commit deduplication,
/// external binding sync protection, and cancel/teardown write-back suppression.
public struct FolioIMECommitMachine: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// Triggered Done/Commit while `markedTextRange != nil`:
        /// unmark in-place, sync settled text asynchronously, keep focus, and DO NOT commit or dismiss.
        case unmarkAndKeepEditing(settledText: String)
        /// Safe single-shot commit: sync text and invoke `onCommit` once, then lock against duplicate callbacks.
        case commitOnce(finalText: String)
        /// Ignored because the editor is already committed, cancelled, dismantled, or received a stale nonce.
        case ignore
    }

    public private(set) var lastHandledCommitNonce: UInt64
    public private(set) var isClosedOrCancelled: Bool = false
    public private(set) var pendingConfirmedText: String? = nil

    public init(initialCommitNonce: UInt64 = 0) {
        self.lastHandledCommitNonce = initialCommitNonce
    }

    /// Handles an explicit commit request triggered via `commitNonce` (toolbar Done / canvas tap / back button).
    public mutating func handleCommitNonce(
        _ nonce: UInt64,
        hasMarkedText: Bool,
        textAfterUnmark: String
    ) -> Action {
        guard nonce != lastHandledCommitNonce else { return .ignore }
        lastHandledCommitNonce = nonce
        return resolveCommit(hasMarkedText: hasMarkedText, textAfterUnmark: textAfterUnmark)
    }

    /// Handles hardware/software keyboard Return/Done (`textFieldShouldReturn`).
    public mutating func handleKeyboardReturn(
        hasMarkedText: Bool,
        textAfterUnmark: String
    ) -> Action {
        resolveCommit(hasMarkedText: hasMarkedText, textAfterUnmark: textAfterUnmark)
    }

    private mutating func resolveCommit(
        hasMarkedText: Bool,
        textAfterUnmark: String
    ) -> Action {
        guard !isClosedOrCancelled else { return .ignore }
        if hasMarkedText {
            pendingConfirmedText = textAfterUnmark
            return .unmarkAndKeepEditing(settledText: textAfterUnmark)
        }
        isClosedOrCancelled = true
        pendingConfirmedText = nil
        return .commitOnce(finalText: textAfterUnmark)
    }

    /// Guards `updateUIView` against clobbering freshly unmarked IME text before the async binding update lands.
    public mutating func shouldApplyExternalText(
        _ bindingText: String,
        currentFieldText: String,
        hasMarkedText: Bool
    ) -> Bool {
        guard !isClosedOrCancelled, !hasMarkedText else { return false }
        if let pending = pendingConfirmedText {
            if bindingText == pending {
                pendingConfirmedText = nil
            } else {
                return false
            }
        }
        return currentFieldText != bindingText
    }

    /// Marks the editor cancelled or dismantled so late async ticks or `textFieldDidEndEditing` can never mutate draft.
    public mutating func markCancelledOrDismantled() {
        isClosedOrCancelled = true
        pendingConfirmedText = nil
    }

    /// Teardown/cancel `textFieldDidEndEditing` must NEVER write discarded `UITextField.text` back into `inlineTextDraft`.
    public var shouldWriteBackOnEndEditing: Bool {
        false
    }
}

#if canImport(UIKit)

// MARK: - Local UIKit Single-Finger Left-Edge Back Pan Strip (Zero Full-Screen Transparent Overlay)

/// Places a localized UIKit single-finger UIPanGestureRecognizer strictly inside the real left whitespace margin
/// (width <= 28pt, never expanding over photos or paper, never replacing system recognizer delegates).
public struct FolioLeftEdgeBackPanStrip: UIViewRepresentable {
    public let isEnabled: Bool
    public let containerWidth: CGFloat
    public let identityToken: String
    public let onProgressChanged: (CGFloat) -> Void
    public let onCancelled: () -> Void
    public let onCommit: () -> Void

    public init(
        isEnabled: Bool,
        containerWidth: CGFloat,
        identityToken: String,
        onProgressChanged: @escaping (CGFloat) -> Void,
        onCancelled: @escaping () -> Void,
        onCommit: @escaping () -> Void
    ) {
        self.isEnabled = isEnabled
        self.containerWidth = containerWidth
        self.identityToken = identityToken
        self.onProgressChanged = onProgressChanged
        self.onCancelled = onCancelled
        self.onCommit = onCommit
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = isEnabled
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        context.coordinator.panRecognizer = pan
        return view
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        let previousIdentity = context.coordinator.parent.identityToken
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = isEnabled
        context.coordinator.panRecognizer?.isEnabled = isEnabled

        // Identity change or disable mid-drag -> immediately cancel & roll back presentation without triggering exit
        if (!isEnabled || previousIdentity != identityToken) && context.coordinator.isTracking {
            context.coordinator.cancelAndReset()
        }
    }

    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: FolioLeftEdgeBackPanStrip
        weak var panRecognizer: UIPanGestureRecognizer?
        var isTracking: Bool = false
        private var axisLocked: Bool = false
        private var startIdentity: String = ""

        init(parent: FolioLeftEdgeBackPanStrip) {
            self.parent = parent
        }

        func cancelAndReset() {
            isTracking = false
            axisLocked = false
            if let pan = panRecognizer, pan.state == .began || pan.state == .changed {
                pan.isEnabled = false
                pan.isEnabled = parent.isEnabled
            }
            parent.onCancelled()
        }

        public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                return false
            }
            guard pan.numberOfTouches <= 1 else { return false }
            let vel = pan.velocity(in: pan.view?.window ?? pan.view)
            // Reject clear leftward or vertical starts before claiming the touch sequence
            if vel.x < 0 { return false }
            if abs(vel.y) > 0 && abs(vel.x) < abs(vel.y) * 1.1 { return false }
            return true
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let refView = pan.view?.window ?? pan.view
            let t = pan.translation(in: refView)
            let v = pan.velocity(in: refView)

            // Second finger arrival cancels cleanly
            if pan.numberOfTouches > 1 {
                cancelAndReset()
                return
            }

            switch pan.state {
            case .began:
                isTracking = true
                axisLocked = false
                startIdentity = parent.identityToken

            case .changed:
                guard isTracking, parent.isEnabled, startIdentity == parent.identityToken else {
                    cancelAndReset()
                    return
                }
                if !axisLocked {
                    let dist = hypot(t.x, t.y)
                    if dist < FolioGesturePolicy.edgeAxisLockDistance {
                        return
                    }
                    if FolioGesturePolicy.shouldLockLeftEdgeBackPan(dx: t.x, dy: t.y) {
                        axisLocked = true
                    } else {
                        cancelAndReset()
                        return
                    }
                }
                let clampedX = max(0, t.x)
                let progress = min(1.0, clampedX / max(200, parent.containerWidth))
                parent.onProgressChanged(progress)

            case .ended:
                defer {
                    isTracking = false
                    axisLocked = false
                }
                guard isTracking, axisLocked, parent.isEnabled, startIdentity == parent.identityToken else {
                    parent.onCancelled()
                    return
                }
                if FolioGesturePolicy.shouldCommitLeftEdgeBack(
                    translationX: t.x,
                    velocityX: v.x,
                    containerWidth: parent.containerWidth
                ) {
                    parent.onCommit()
                } else {
                    parent.onCancelled()
                }

            case .cancelled, .failed:
                isTracking = false
                axisLocked = false
                parent.onCancelled()

            default:
                break
            }
        }
    }
}

// MARK: - Localized UIKit Pull-Down Dismiss Gesture Area (Darkroom, Showcase, Sample Detail, Contact Sheet Header)

/// Installs a single-finger downward-only UIPanGestureRecognizer on a specific view region without blocking taps or horizontal scrolls.
public struct FolioPullDownPanSurface: UIViewRepresentable {
    public let isEnabled: Bool
    public let availableHeight: CGFloat
    public let onOffsetChanged: (CGFloat) -> Void
    public let onCancelled: () -> Void
    public let onCommit: () -> Void

    public init(
        isEnabled: Bool,
        availableHeight: CGFloat,
        onOffsetChanged: @escaping (CGFloat) -> Void,
        onCancelled: @escaping () -> Void,
        onCommit: @escaping () -> Void
    ) {
        self.isEnabled = isEnabled
        self.availableHeight = availableHeight
        self.onOffsetChanged = onOffsetChanged
        self.onCancelled = onCancelled
        self.onCommit = onCommit
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> PassthroughPanHostView {
        let view = PassthroughPanHostView(frame: .zero)
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        context.coordinator.panRecognizer = pan
        return view
    }

    public func updateUIView(_ uiView: PassthroughPanHostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.panRecognizer?.isEnabled = isEnabled
        if !isEnabled && context.coordinator.isTracking {
            context.coordinator.cancelAndReset()
        }
    }

    public final class PassthroughPanHostView: UIView {
        public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            self.bounds.contains(point) ? self : nil
        }
    }

    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: FolioPullDownPanSurface
        weak var panRecognizer: UIPanGestureRecognizer?
        var isTracking: Bool = false

        init(parent: FolioPullDownPanSurface) {
            self.parent = parent
        }

        func cancelAndReset() {
            isTracking = false
            parent.onCancelled()
        }

        public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                return false
            }
            guard pan.numberOfTouches <= 1 else { return false }
            let v = pan.velocity(in: pan.view?.window ?? pan.view)
            return FolioGesturePolicy.shouldBeginPullDown(dx: v.x, dy: v.y)
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let refView = pan.view?.window ?? pan.view
            let t = pan.translation(in: refView)
            let v = pan.velocity(in: refView)

            if pan.numberOfTouches > 1 {
                cancelAndReset()
                return
            }

            switch pan.state {
            case .began:
                isTracking = true
            case .changed:
                guard isTracking, parent.isEnabled else {
                    cancelAndReset()
                    return
                }
                parent.onOffsetChanged(max(0, t.y))
            case .ended:
                defer { isTracking = false }
                guard isTracking, parent.isEnabled else {
                    parent.onCancelled()
                    return
                }
                if FolioGesturePolicy.shouldCommitPullDown(
                    translationY: t.y,
                    velocityY: v.y,
                    availableHeight: parent.availableHeight
                ) {
                    parent.onCommit()
                } else {
                    parent.onCancelled()
                }
            case .cancelled, .failed:
                isTracking = false
                parent.onCancelled()
            default:
                break
            }
        }
    }
}

// MARK: - IME-Safe Inline UITextField Wrapper (Respects markedTextRange Composition)

/// UITextField wrapper that never submits or drops unfinished Chinese/Japanese IME composition (`markedTextRange != nil`),
/// and strictly bounds single-line height via `sizeThatFits` so parent `VStack` proposals can never stretch it vertically.
public struct FolioIMESafeTextField: UIViewRepresentable {
    @Binding public var text: String
    public let placeholder: String
    public let isFocused: Bool
    public let commitNonce: UInt64
    public let textColor: UIColor
    public let placeholderColor: UIColor
    public let tintColor: UIColor?
    public let accessibilityId: String?
    public let onCommit: (String) -> Void
    public let onMarkingChanged: ((Bool) -> Void)?

    public init(
        text: Binding<String>,
        placeholder: String,
        isFocused: Bool,
        commitNonce: UInt64 = 0,
        textColor: UIColor,
        placeholderColor: UIColor,
        tintColor: UIColor? = nil,
        accessibilityId: String? = nil,
        onCommit: @escaping (String) -> Void,
        onMarkingChanged: ((Bool) -> Void)? = nil
    ) {
        _text = text
        self.placeholder = placeholder
        self.isFocused = isFocused
        self.commitNonce = commitNonce
        self.textColor = textColor
        self.placeholderColor = placeholderColor
        self.tintColor = tintColor
        self.accessibilityId = accessibilityId
        self.onCommit = onCommit
        self.onMarkingChanged = onMarkingChanged
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self, initialCommitNonce: commitNonce)
    }

    public func makeUIView(context: Context) -> UITextField {
        let tf = UITextField(frame: .zero)
        tf.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont.systemFont(ofSize: FolioType.bodySize, weight: .regular)
        )
        tf.adjustsFontForContentSizeCategory = true
        tf.textColor = textColor
        if let tintColor {
            tf.tintColor = tintColor
        }
        tf.backgroundColor = .clear
        tf.borderStyle = .none
        tf.clipsToBounds = true
        tf.contentVerticalAlignment = .center
        tf.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: placeholderColor]
        )
        tf.returnKeyType = .done
        tf.clearButtonMode = .never
        tf.autocorrectionType = .default
        tf.accessibilityIdentifier = accessibilityId
        tf.setContentHuggingPriority(.required, for: .vertical)
        tf.setContentCompressionResistancePriority(.required, for: .vertical)
        tf.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.delegate = context.coordinator
        tf.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        tf.text = text
        return tf
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        let fontLineHeight = uiView.font?.lineHeight ?? FolioType.bodySize
        let intrinsicTextHeight = max(
            fontLineHeight,
            uiView.sizeThatFits(CGSize(width: FolioInlineInputLayoutSpec.flexibleMaxWidth, height: FolioInlineInputLayoutSpec.maximumSingleLineHeight)).height
        )
        return FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: proposal.width,
            proposedHeight: proposal.height,
            measuredTextHeight: intrinsicTextHeight
        )
    }

    public func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        uiView.textColor = textColor
        if let tintColor {
            uiView.tintColor = tintColor
        }
        uiView.accessibilityIdentifier = accessibilityId
        uiView.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: placeholderColor]
        )
        // CRITICAL: Never overwrite UITextField.text while IME composition (`markedTextRange`) is active,
        // and NEVER synchronously mutate SwiftUI @State/@Binding or call resignFirstResponder() inside updateUIView!
        if commitNonce != context.coordinator.commitMachine.lastHandledCommitNonce {
            let hadMarkedText = (uiView.markedTextRange != nil)
            if hadMarkedText {
                uiView.unmarkText()
            }
            let liveText = uiView.text ?? text
            let action = context.coordinator.commitMachine.handleCommitNonce(
                commitNonce,
                hasMarkedText: hadMarkedText,
                textAfterUnmark: liveText
            )
            let coordinator = context.coordinator
            switch action {
            case .unmarkAndKeepEditing(let settledText):
                DispatchQueue.main.async {
                    guard !coordinator.commitMachine.isClosedOrCancelled else { return }
                    coordinator.parent.onMarkingChanged?(false)
                    if coordinator.parent.text != settledText {
                        coordinator.parent.text = settledText
                    }
                }
            case .commitOnce(let finalText):
                DispatchQueue.main.async {
                    guard !coordinator.isDismantled else { return }
                    coordinator.parent.onMarkingChanged?(false)
                    if coordinator.parent.text != finalText {
                        coordinator.parent.text = finalText
                    }
                    if uiView.isFirstResponder {
                        uiView.resignFirstResponder()
                    }
                    coordinator.parent.onCommit(finalText)
                }
            case .ignore:
                break
            }
            return
        }
        if context.coordinator.commitMachine.shouldApplyExternalText(
            text,
            currentFieldText: uiView.text ?? "",
            hasMarkedText: uiView.markedTextRange != nil
        ) {
            uiView.text = text
        }
        if isFocused && !uiView.isFirstResponder && !context.coordinator.commitMachine.isClosedOrCancelled {
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                guard !coordinator.commitMachine.isClosedOrCancelled, uiView.window != nil, !uiView.isFirstResponder else { return }
                uiView.becomeFirstResponder()
            }
        } else if !isFocused && uiView.isFirstResponder {
            DispatchQueue.main.async {
                guard uiView.isFirstResponder else { return }
                uiView.resignFirstResponder()
            }
        }
    }

    public static func dismantleUIView(_ uiView: UITextField, coordinator: Coordinator) {
        coordinator.isDismantled = true
        coordinator.commitMachine.markCancelledOrDismantled()
    }

    public final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: FolioIMESafeTextField
        var commitMachine: FolioIMECommitMachine
        var isDismantled: Bool = false

        init(parent: FolioIMESafeTextField, initialCommitNonce: UInt64) {
            self.parent = parent
            self.commitMachine = FolioIMECommitMachine(initialCommitNonce: initialCommitNonce)
        }

        @objc func textDidChange(_ textField: UITextField) {
            guard !commitMachine.isClosedOrCancelled else { return }
            let isMarking = textField.markedTextRange != nil
            parent.onMarkingChanged?(isMarking)
            guard !isMarking else { return }
            let next = textField.text ?? ""
            if parent.text != next {
                parent.text = next
            }
        }

        public func textFieldDidEndEditing(_ textField: UITextField) {
            // Never write discarded UITextField.text back into SwiftUI binding during cancel/clear/teardown.
            guard !commitMachine.isClosedOrCancelled else { return }
            let shouldSyncBack = commitMachine.shouldWriteBackOnEndEditing
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.commitMachine.isClosedOrCancelled else { return }
                self.parent.onMarkingChanged?(false)
                if shouldSyncBack {
                    let final = textField.text ?? ""
                    if self.parent.text != final {
                        self.parent.text = final
                    }
                }
            }
        }

        public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            let hadMarkedText = (textField.markedTextRange != nil)
            if hadMarkedText {
                textField.unmarkText()
            }
            let liveText = textField.text ?? ""
            let action = commitMachine.handleKeyboardReturn(
                hasMarkedText: hadMarkedText,
                textAfterUnmark: liveText
            )
            switch action {
            case .unmarkAndKeepEditing(let settledText):
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.commitMachine.isClosedOrCancelled else { return }
                    self.parent.onMarkingChanged?(false)
                    if self.parent.text != settledText {
                        self.parent.text = settledText
                    }
                }
                return false
            case .commitOnce(let finalText):
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.isDismantled else { return }
                    self.parent.onMarkingChanged?(false)
                    if self.parent.text != finalText {
                        self.parent.text = finalText
                    }
                    self.parent.onCommit(finalText)
                }
                return true
            case .ignore:
                return false
            }
        }
    }
}

// MARK: - P0-1 Localized UIKit Horizontal Tear-Strip Pan View (Zero Vertical Shelf Conflict)

/// Covers strictly the 52pt bottom tear-strip of the glassine unseal card.
/// Claims ONLY horizontal rightward pans (`vel.x > 0 && |vel.x| > |vel.y| * 1.4`) so vertical shelf scrolling
/// and horizontal multi-roll card paging stay 100% conflict-free. Also handles single taps on the strip.
public struct FolioHorizontalTearStripPanView: UIViewRepresentable {
    public let isEnabled: Bool
    public let usableTrackWidth: CGFloat
    public let onProgressChanged: (CGFloat) -> Void
    public let onCancelled: () -> Void
    public let onCommit: () -> Void
    public let onTap: () -> Void

    public init(
        isEnabled: Bool,
        usableTrackWidth: CGFloat,
        onProgressChanged: @escaping (CGFloat) -> Void,
        onCancelled: @escaping () -> Void,
        onCommit: @escaping () -> Void,
        onTap: @escaping () -> Void
    ) {
        self.isEnabled = isEnabled
        self.usableTrackWidth = usableTrackWidth
        self.onProgressChanged = onProgressChanged
        self.onCancelled = onCancelled
        self.onCommit = onCommit
        self.onTap = onTap
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = isEnabled

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.require(toFail: pan)
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)

        context.coordinator.panRecognizer = pan
        context.coordinator.tapRecognizer = tap
        return view
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = isEnabled
        context.coordinator.panRecognizer?.isEnabled = isEnabled
        context.coordinator.tapRecognizer?.isEnabled = isEnabled
        if !isEnabled && context.coordinator.isTracking {
            context.coordinator.cancelAndReset()
        }
    }

    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: FolioHorizontalTearStripPanView
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?
        var isTracking: Bool = false

        init(parent: FolioHorizontalTearStripPanView) {
            self.parent = parent
        }

        func cancelAndReset() {
            isTracking = false
            parent.onCancelled()
        }

        public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled else { return false }
            if let pan = gestureRecognizer as? UIPanGestureRecognizer {
                guard pan.numberOfTouches <= 1 else { return false }
                let vel = pan.velocity(in: pan.view)
                return FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: vel.x, velocityY: vel.y)
            }
            return true
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard parent.isEnabled else {
                if isTracking { cancelAndReset() }
                return
            }
            if pan.numberOfTouches > 1 {
                cancelAndReset()
                return
            }
            let t = pan.translation(in: pan.view)
            let v = pan.velocity(in: pan.view)
            let progress = FolioUnsealTearStripPolicy.normalizedProgress(
                translationX: t.x,
                usableTrackWidth: parent.usableTrackWidth
            )

            switch pan.state {
            case .began:
                isTracking = true
                parent.onProgressChanged(progress)
            case .changed:
                guard isTracking else { return }
                parent.onProgressChanged(progress)
            case .ended:
                defer { isTracking = false }
                guard isTracking else { return }
                if FolioUnsealTearStripPolicy.shouldCommitTear(progress: progress, velocityX: v.x) {
                    parent.onCommit()
                } else {
                    parent.onCancelled()
                }
            case .cancelled, .failed:
                isTracking = false
                parent.onCancelled()
            default:
                break
            }
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard parent.isEnabled, tap.state == .ended, !isTracking else { return }
            parent.onTap()
        }
    }
}

// MARK: - P0-3 Localized UIKit Full-Canvas Horizontal Split-Compare Pan View (Leaves Pull-Down Untouched)

/// Enables dragging the before/after split curtain anywhere across the Darkroom canvas horizontally
/// while strictly yielding vertical downward gestures (`dy > 1.4*|dx|`) to pull-down dismissal.
public struct FolioHorizontalSplitPanView: UIViewRepresentable {
    public let isEnabled: Bool
    public let canvasWidth: CGFloat
    public let onBeginDrag: () -> Void
    public let onDeltaXChanged: (CGFloat) -> Void
    public let onEndDrag: () -> Void

    public init(
        isEnabled: Bool,
        canvasWidth: CGFloat,
        onBeginDrag: @escaping () -> Void,
        onDeltaXChanged: @escaping (CGFloat) -> Void,
        onEndDrag: @escaping () -> Void
    ) {
        self.isEnabled = isEnabled
        self.canvasWidth = canvasWidth
        self.onBeginDrag = onBeginDrag
        self.onDeltaXChanged = onDeltaXChanged
        self.onEndDrag = onEndDrag
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = isEnabled

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        context.coordinator.panRecognizer = pan
        return view
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = isEnabled
        context.coordinator.panRecognizer?.isEnabled = isEnabled
    }

    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: FolioHorizontalSplitPanView
        weak var panRecognizer: UIPanGestureRecognizer?

        init(parent: FolioHorizontalSplitPanView) {
            self.parent = parent
        }

        public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                return false
            }
            guard pan.numberOfTouches <= 1 else { return false }
            let vel = pan.velocity(in: pan.view)
            // Strictly horizontal: yield vertical downward drags to Darkroom pull-down dismiss!
            return abs(vel.x) > abs(vel.y) * 1.15
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard parent.isEnabled, parent.canvasWidth > 1 else { return }
            let t = pan.translation(in: pan.view)
            switch pan.state {
            case .began:
                parent.onBeginDrag()
                parent.onDeltaXChanged(t.x)
            case .changed:
                parent.onDeltaXChanged(t.x)
            case .ended, .cancelled, .failed:
                parent.onEndDrag()
            default:
                break
            }
        }
    }
}

// MARK: - Strict iOS 17.0 / iOS 18+ Availability-Gated Transition & Scroll Observation Helpers

public extension View {
    /// Marks a stable first-launch flagship sample card as a native zoom transition source on iOS 18+.
    @ViewBuilder
    func sampleSource(_ id: String, in ns: Namespace.ID, enabled: Bool) -> some View {
        if #available(iOS 18.0, *), enabled {
            self.matchedTransitionSource(id: id, in: ns)
        } else {
            self
        }
    }

    /// Applies native interactive `.navigationTransition(.zoom(...))` on iOS 18+ when enabled.
    @ViewBuilder
    func sampleDestination(_ id: String, in ns: Namespace.ID, enabled: Bool) -> some View {
        if #available(iOS 18.0, *), enabled {
            self.navigationTransition(.zoom(sourceID: id, in: ns))
        } else {
            self
        }
    }

    /// Discrete top-of-scroll observation on iOS 18+ (never publishes per-frame offsets to root).
    @ViewBuilder
    func observeListTopIfAvailable(_ report: @escaping (Bool) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y <= -geometry.contentInsets.top + 0.5
            } action: { _, atTop in
                report(atTop)
            }
        } else {
            self
        }
    }

    /// Invokes `onIdle` whenever a ScrollView transitions back to `.idle` on iOS 18+ (no-op on iOS 17).
    @ViewBuilder
    func observeScrollIdleIfAvailable(_ onIdle: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollPhaseChange { oldPhase, newPhase in
                if oldPhase != .idle && newPhase == .idle {
                    onIdle()
                }
            }
        } else {
            self
        }
    }
}
#endif
