import CoreGraphics
import Foundation

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Q2 Scheme A: Publish Mode Bar & Honest Photo-Count Boundary Policy

/// Single source of truth for Q2 Scheme A top-bar segmented mode switcher and honest photo-count boundaries.
/// - Primary direct-tap bar exposes 3 high-frequency formats: 「画报｜多页刊｜九宫格」.
/// - Low-frequency 「长图」 lives inside the top-right `⋯` menu; when actively viewing 「长图」,
///   it surfaces cleanly inside the top bar so the active state is unambiguous and returning to any primary format takes 1 tap.
/// - Photo-count boundaries never silently degrade into legacy layouts without telling the user.
public enum FolioPublishModeSwitchPolicy {
    public static let primaryBarModes: [PublishMode] = [
        .artboardPoster,
        .xiaohongshuCarousel,
        .momentsGrid,
    ]

    public static let minMultiPagePhotoCount: Int = RealPhotoArtboardEngine.offlineDeckMinPhotoCount
    public static let minMomentsGridPhotoCount: Int = 2
    public static let minLongFormPhotoCount: Int = 2

    public enum SwitchDecision: Equatable, Sendable {
        case allow
        case blockedWithHint(String)
    }

    /// Modes shown in the center darkroom segmented bar for the active publish mode.
    public static func visibleTopBarModes(for currentMode: PublishMode) -> [PublishMode] {
        if currentMode == .longFormZine {
            return [.artboardPoster, .xiaohongshuCarousel, .momentsGrid, .longFormZine]
        }
        return primaryBarModes
    }

    /// Evaluates whether the user may switch from `currentMode` to `target` given the current eligible photo count.
    /// Returns an honest receipt-style hint when photo count does not meet the format threshold instead of silently degrading.
    public static func evaluateSwitch(
        to target: PublishMode,
        currentMode: PublishMode,
        eligiblePhotoCount: Int,
        hasCuratedDeck: Bool = false
    ) -> SwitchDecision {
        guard target != currentMode else { return .allow }
        guard eligiblePhotoCount > 0 else {
            return .blockedWithHint("当前暂无可用照片，点右上「⋯」可加图")
        }

        switch target {
        case .artboardPoster:
            return .allow

        case .xiaohongshuCarousel:
            if hasCuratedDeck || eligiblePhotoCount >= minMultiPagePhotoCount {
                return .allow
            }
            return .blockedWithHint(
                "多页刊需至少 \(minMultiPagePhotoCount) 张照片（当前 \(eligiblePhotoCount) 张），点右上「⋯」可加图"
            )

        case .momentsGrid:
            if eligiblePhotoCount >= minMomentsGridPhotoCount {
                return .allow
            }
            return .blockedWithHint(
                "九宫格需至少 \(minMomentsGridPhotoCount) 张照片（当前 \(eligiblePhotoCount) 张），点右上「⋯」可加图"
            )

        case .longFormZine:
            if eligiblePhotoCount >= minLongFormPhotoCount {
                return .allow
            }
            return .blockedWithHint(
                "长图需至少 \(minLongFormPhotoCount) 张照片（当前 \(eligiblePhotoCount) 张），点右上「⋯」可加图"
            )
        }
    }

    /// True when a mode segment should be softly dimmed because the current roll is below its threshold
    /// (still tappable so tapping explains the exact required photo count via receipt toast).
    public static func isModeBelowThreshold(
        _ mode: PublishMode,
        currentMode: PublishMode,
        eligiblePhotoCount: Int,
        hasCuratedDeck: Bool = false
    ) -> Bool {
        guard mode != currentMode else { return false }
        if case .blockedWithHint = evaluateSwitch(
            to: mode,
            currentMode: currentMode,
            eligiblePhotoCount: eligiblePhotoCount,
            hasCuratedDeck: hasCuratedDeck
        ) {
            return true
        }
        return false
    }
}

// MARK: - Q2 + Q4: Parent-Lifted Double-Buffered Multi-Page Deck Cache

/// Pure double-buffered multi-page deck state machine (platform-independent for direct unit testing).
///
/// Guarantees:
/// 1. **Cache persistence across mode switches**: held by the parent workspace so switching
///    `多页刊 <-> 画报 / 九宫格 / 长图` hits the committed buffer on frame 0 with zero reload or `0/7` flash.
/// 2. **Zero-clear double buffering**: starting a background re-render (style pack change, hero/closing pin,
///    density/film edit, font reload) NEVER clears `committedOutputs` or `committedImages`. The previous stable
///    front buffer remains visible until the complete back buffer commits in one atomic swap.
/// 3. **Stale generation isolation**: older background generations cannot overwrite newer generations or pollute
///    committed images. Rapid `A -> B (partial) -> A` cancels `B` and restores committed `A` immediately.
public struct DeckStageDoubleBuffer<PageImage> {
    public private(set) var projectId: String = ""
    public private(set) var committedSignature: String? = nil
    public private(set) var committedLayoutIdentity: String? = nil
    public private(set) var committedFontGeneration: Int = 0
    public private(set) var committedGeneration: UInt64 = 0
    public private(set) var committedPack: FolioStylePack = .warmCotton
    public private(set) var committedOutputs: [RealPhotoArtboardOutput] = []
    public private(set) var committedImages: [Int: PageImage] = [:]
    public private(set) var committedReports: [Int: ArtboardSolverResult] = [:]
    public private(set) var committedAudits: [Int: DeckPageRenderAudit] = [:]
    public private(set) var committedFailedIndices: Set<Int> = []

    public private(set) var activeGeneration: UInt64 = 0
    public private(set) var inFlightSignature: String? = nil
    public private(set) var inFlightCompletedPages: Int = 0
    public private(set) var inFlightTotalPages: Int? = nil
    public private(set) var lastRenderFailed: Bool = false

    /// Preserves the user's current page index across mode switches within the same project.
    public var lastActiveSlideIndex: Int = 0

    public init() {}

    public var hasCommittedDeck: Bool {
        !committedOutputs.isEmpty
    }

    public var committedPageCount: Int {
        committedOutputs.count
    }

    public var isRefreshingInBackground: Bool {
        inFlightSignature != nil
    }

    /// True when every page index in `committedOutputs` has either a rendered image or a recorded terminal failure.
    public var hasCompleteCommittedImages: Bool {
        let total = committedOutputs.count
        guard total > 0 else { return false }
        return (0..<total).allSatisfy { committedImages[$0] != nil || committedFailedIndices.contains($0) }
    }

    /// True ONLY when the committed front buffer matches project, signature, layoutIdentity, AND fontGeneration.
    public func shouldReuseCommitted(
        projectId: String,
        signature: String,
        layoutIdentity: String,
        fontGeneration: Int
    ) -> Bool {
        !signature.isEmpty
            && !layoutIdentity.isEmpty
            && self.projectId == projectId
            && committedSignature == signature
            && committedLayoutIdentity == layoutIdentity
            && committedFontGeneration == fontGeneration
            && hasCompleteCommittedImages
            && !lastRenderFailed
    }

    /// Authoritative committed page count ONLY when the front buffer matches the live output identity & font generation
    /// and no background refresh is in flight (prevents exporting/reporting stale counts during photo additions or edits).
    public func verifiedCommittedPageCount(
        forProjectId projectId: String,
        expectedLayoutIdentity: String,
        expectedFontGeneration: Int
    ) -> Int? {
        guard !isRefreshingInBackground,
              !expectedLayoutIdentity.isEmpty,
              hasCommittedDeck,
              self.projectId == projectId,
              committedLayoutIdentity == expectedLayoutIdentity,
              committedFontGeneration == expectedFontGeneration,
              !lastRenderFailed
        else {
            return nil
        }
        return committedPageCount
    }

    /// True when an identical background render for `(projectId, signature)` is already running.
    public func shouldCoalesceInFlight(projectId: String, signature: String) -> Bool {
        !signature.isEmpty
            && self.projectId == projectId
            && inFlightSignature == signature
    }

    /// Clears all buffered state when switching to a different project (zero cross-project photo leakage).
    public mutating func resetForProjectSwitch(projectId newProjectId: String) {
        activeGeneration &+= 1
        projectId = newProjectId
        committedSignature = nil
        committedLayoutIdentity = nil
        committedFontGeneration = 0
        committedGeneration = 0
        committedOutputs = []
        committedImages = [:]
        committedReports = [:]
        committedAudits = [:]
        committedFailedIndices = []
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
        lastRenderFailed = false
        lastActiveSlideIndex = 0
    }

    /// Clears all buffered state unconditionally (e.g. when leaving native deck mode completely on an empty project).
    public mutating func clearAll() {
        resetForProjectSwitch(projectId: "")
    }

    /// Cancels any active background render while keeping the committed front buffer completely intact.
    public mutating func cancelInFlightKeepingCommitted() {
        guard inFlightSignature != nil else { return }
        activeGeneration &+= 1
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
    }

    /// Cancels in-flight background render ONLY if it still belongs to `(projectId, generation)`.
    /// Used in task `defer` blocks so cancelled/aborted background renders can never strand `isRefreshingInBackground == true`.
    @discardableResult
    public mutating func cancelInFlightIfMatchingGeneration(projectId: String, generation: UInt64) -> Bool {
        guard self.projectId == projectId,
              activeGeneration == generation,
              inFlightSignature != nil
        else {
            return false
        }
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
        return true
    }

    /// Invalidates committed signature & identity (e.g. font download completed) while keeping the front buffer intact
    /// until the refreshed back buffer commits atomically.
    public mutating func invalidateSignatureKeepingFrontBuffer() {
        activeGeneration &+= 1
        committedSignature = nil
        committedLayoutIdentity = nil
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
        lastRenderFailed = false
    }

    /// Fast-path for rapid `A -> B (in-flight) -> A`: if the front buffer STILL holds committed `A`
    /// matching live `layoutIdentity` and `fontGeneration`, cancels `B` and restores `A` cleanly with zero flicker.
    @discardableResult
    public mutating func cancelInFlightIfMatchingCommitted(
        projectId: String,
        signature: String,
        layoutIdentity: String,
        fontGeneration: Int
    ) -> Bool {
        guard shouldReuseCommitted(
            projectId: projectId,
            signature: signature,
            layoutIdentity: layoutIdentity,
            fontGeneration: fontGeneration
        ) else {
            return false
        }
        if inFlightSignature != nil {
            activeGeneration &+= 1
            inFlightSignature = nil
            inFlightCompletedPages = 0
            inFlightTotalPages = nil
            lastRenderFailed = false
        }
        return true
    }

    /// Begins a new background render generation WITHOUT clearing the currently displayed front buffer.
    @discardableResult
    public mutating func beginBackgroundRender(projectId: String, signature: String) -> UInt64 {
        if self.projectId != projectId {
            resetForProjectSwitch(projectId: projectId)
        }
        activeGeneration &+= 1
        inFlightSignature = signature
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
        lastRenderFailed = false
        return activeGeneration
    }

    public func canCommit(projectId: String, signature: String, generation: UInt64) -> Bool {
        self.projectId == projectId
            && generation == activeGeneration
            && inFlightSignature == signature
    }

    @discardableResult
    public mutating func updateInFlightProgress(
        projectId: String,
        signature: String,
        generation: UInt64,
        completedPages: Int,
        totalPages: Int
    ) -> Bool {
        guard canCommit(projectId: projectId, signature: signature, generation: generation) else {
            return false
        }
        inFlightCompletedPages = max(0, completedPages)
        inFlightTotalPages = max(1, totalPages)
        return true
    }

    /// Atomically swaps the entire back buffer into the front buffer in a single state transition.
    @discardableResult
    public mutating func commitAtomically(
        projectId: String,
        signature: String,
        layoutIdentity: String,
        fontGeneration: Int,
        generation: UInt64,
        pack: FolioStylePack,
        outputs: [RealPhotoArtboardOutput],
        images: [Int: PageImage],
        reports: [Int: ArtboardSolverResult],
        audits: [Int: DeckPageRenderAudit],
        failedIndices: Set<Int>
    ) -> Bool {
        guard canCommit(projectId: projectId, signature: signature, generation: generation),
              !layoutIdentity.isEmpty,
              !outputs.isEmpty
        else {
            return false
        }
        committedSignature = signature
        committedLayoutIdentity = layoutIdentity
        committedFontGeneration = fontGeneration
        committedGeneration = generation
        committedPack = pack
        committedOutputs = outputs
        committedImages = images
        committedReports = reports
        committedAudits = audits
        committedFailedIndices = failedIndices
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
        lastRenderFailed = false
        if lastActiveSlideIndex >= outputs.count {
            lastActiveSlideIndex = max(0, outputs.count - 1)
        }
        return true
    }

    @discardableResult
    public mutating func markBackgroundRenderFailed(
        projectId: String,
        signature: String,
        generation: UInt64
    ) -> Bool {
        guard canCommit(projectId: projectId, signature: signature, generation: generation) else {
            return false
        }
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
        lastRenderFailed = true
        return true
    }

    public var committedAttentionPageIndices: [Int] {
        let total = committedOutputs.count
        guard total > 0 else { return [] }
        var indices: [Int] = []
        for idx in 0..<total {
            if committedFailedIndices.contains(idx) {
                indices.append(idx)
            } else if let audit = committedAudits[idx], audit.needsAttention {
                indices.append(idx)
            } else if committedAudits[idx] == nil {
                indices.append(idx)
            }
        }
        return indices
    }

    public var isCommittedAllStrictVerified: Bool {
        let total = committedOutputs.count
        guard total > 0 else { return false }
        return (0..<total).allSatisfy { idx in
            committedAudits[idx]?.isStrictVerified == true
                && committedImages[idx] != nil
                && !committedFailedIndices.contains(idx)
        }
    }

    /// Strict readiness check for opening Full-Screen Read-Only Flip Preview.
    /// Blocks opening stale snapshots while a background refresh is in flight or when signature/identity/fontGeneration differs.
    public func canOpenSeamlessFlip(
        isFramingPhoto: Bool,
        expectedProjectId: String,
        expectedSignature: String,
        expectedLayoutIdentity: String,
        expectedFontGeneration: Int
    ) -> Bool {
        guard !isFramingPhoto,
              !isRefreshingInBackground,
              !expectedLayoutIdentity.isEmpty,
              projectId == expectedProjectId,
              committedSignature == expectedSignature,
              committedLayoutIdentity == expectedLayoutIdentity,
              committedFontGeneration == expectedFontGeneration,
              committedOutputs.count > 1,
              isCommittedAllStrictVerified
        else {
            return false
        }
        return true
    }

    /// Evicts non-active (or all) cached page images on OS memory warning while keeping layout metadata intact.
    public mutating func evictImagesForMemoryWarning(keepingActiveIndex activeIndex: Int? = nil) {
        if let keep = activeIndex, let activeImg = committedImages[keep] {
            committedImages = [keep: activeImg]
        } else {
            committedImages.removeAll()
        }
        inFlightSignature = nil
        inFlightCompletedPages = 0
        inFlightTotalPages = nil
    }
}

/// Platform-independent strict poster fallback cache paired with `DeckStageDoubleBuffer`.
/// Guarantees that switching `多页刊 <-> 画报` ONLY reuses a cached poster or multi-page cover
/// when project, signature/layoutIdentity, stylePack, AND fontGeneration ALL match strictly
/// (never resurfacing culled photos or wrong-pack covers).
public struct DeckStagePosterCache<PageImage> {
    public private(set) var projectId: String = ""
    public private(set) var signature: String? = nil
    public private(set) var fontGeneration: Int = 0
    public private(set) var imagesByPack: [FolioStylePack: PageImage] = [:]

    public init() {}

    public mutating func resetForProjectSwitch(projectId newProjectId: String) {
        guard projectId != newProjectId else { return }
        projectId = newProjectId
        signature = nil
        fontGeneration = 0
        imagesByPack = [:]
    }

    public mutating func invalidateForFontUpdate() {
        signature = nil
        imagesByPack = [:]
    }

    public mutating func evictForMemoryWarning() {
        imagesByPack.removeAll()
    }

    public mutating func store(
        _ image: PageImage,
        forPack pack: FolioStylePack,
        projectId: String,
        signature: String,
        fontGeneration: Int
    ) {
        if self.projectId != projectId || self.signature != signature || self.fontGeneration != fontGeneration {
            self.projectId = projectId
            self.signature = signature
            self.fontGeneration = fontGeneration
            self.imagesByPack = [:]
        }
        imagesByPack[pack] = image
    }

    /// Returns a verified fallback poster image ONLY when signature, style pack, and font generation strictly match.
    public func fallbackImage(
        forPack pack: FolioStylePack,
        projectId: String,
        expectedPosterSignature: String,
        expectedDeckLayoutIdentity: String,
        fontGeneration: Int,
        deckBuffer: DeckStageDoubleBuffer<PageImage>
    ) -> PageImage? {
        if !expectedPosterSignature.isEmpty,
           self.projectId == projectId,
           self.signature == expectedPosterSignature,
           self.fontGeneration == fontGeneration,
           let hit = imagesByPack[pack]
        {
            return hit
        }
        if !expectedDeckLayoutIdentity.isEmpty,
           !deckBuffer.isRefreshingInBackground,
           deckBuffer.projectId == projectId,
           deckBuffer.committedPack == pack,
           deckBuffer.committedLayoutIdentity == expectedDeckLayoutIdentity,
           deckBuffer.committedFontGeneration == fontGeneration,
           let cover = deckBuffer.committedImages[0]
        {
            return cover
        }
        return nil
    }
}

// MARK: - Q4: Full-Screen Flip Deceleration Anchor Anti-Flicker Policy

public enum DeckFlipDecelerationPolicy {
    /// Returns true ONLY when the scroll view is already at (or within `tolerance` pt of) the target offset
    /// on drag release, so `scrollViewWillEndDragging` does not prematurely jump the HUD anchor ahead of
    /// deceleration (which would otherwise immediately revert back on the next `scrollViewDidScroll` frame!).
    public static func shouldPublishAnchorOnRelease(
        currentOffsetX: CGFloat,
        targetOffsetX: CGFloat,
        tolerance: CGFloat = 1.0
    ) -> Bool {
        abs(currentOffsetX - targetOffsetX) <= tolerance
    }
}

#if canImport(UIKit)
/// Parent-owned observable wrapper holding `DeckStageDoubleBuffer<UIImage>` across `PublishMode` switches.
@MainActor
public final class DeckStageRenderCache: ObservableObject {
    @Published public var buffer = DeckStageDoubleBuffer<UIImage>()
    public var posterCache = DeckStagePosterCache<UIImage>()
    public var activeRenderTask: Task<Void, Never>?
    private var memoryWarningObservers: [NSObjectProtocol] = []

    public init() {
        memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleMemoryWarning()
                }
            }
        )
        memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: .folioZeroMemoryWarning,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleMemoryWarning()
                }
            }
        )
    }

    deinit {
        for obs in memoryWarningObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    public func handleMemoryWarning(keepingActiveIndex activeIndex: Int? = nil) {
        cancelActiveTask()
        buffer.evictImagesForMemoryWarning(keepingActiveIndex: activeIndex)
        posterCache.evictForMemoryWarning()
    }

    public var nonActiveEstimatedMemoryBytes: Int {
        let activeIdx = buffer.lastActiveSlideIndex
        var total = 0
        for (idx, img) in buffer.committedImages where idx != activeIdx {
            if let cg = img.cgImage {
                total += cg.bytesPerRow * cg.height
            }
        }
        for img in posterCache.imagesByPack.values {
            if let cg = img.cgImage {
                total += cg.bytesPerRow * cg.height
            }
        }
        return total
    }

    public func cancelActiveTask() {
        activeRenderTask?.cancel()
        activeRenderTask = nil
    }

    public func resetForProjectSwitch(projectId: String) {
        posterCache.resetForProjectSwitch(projectId: projectId)
        guard buffer.projectId != projectId else { return }
        cancelActiveTask()
        buffer.resetForProjectSwitch(projectId: projectId)
    }

    public func invalidateForFontUpdate() {
        cancelActiveTask()
        buffer.invalidateSignatureKeepingFrontBuffer()
        posterCache.invalidateForFontUpdate()
    }

    public func storePosterImage(
        _ image: UIImage,
        forPack pack: FolioStylePack,
        projectId: String,
        signature: String,
        fontGeneration: Int
    ) {
        posterCache.store(
            image,
            forPack: pack,
            projectId: projectId,
            signature: signature,
            fontGeneration: fontGeneration
        )
    }

    public func fallbackPosterImage(
        forPack pack: FolioStylePack,
        projectId: String,
        expectedPosterSignature: String,
        expectedDeckLayoutIdentity: String,
        fontGeneration: Int
    ) -> UIImage? {
        posterCache.fallbackImage(
            forPack: pack,
            projectId: projectId,
            expectedPosterSignature: expectedPosterSignature,
            expectedDeckLayoutIdentity: expectedDeckLayoutIdentity,
            fontGeneration: fontGeneration,
            deckBuffer: buffer
        )
    }
}
#endif
