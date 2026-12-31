import CoreGraphics
import CryptoKit
import Foundation

// MARK: - Offline Native Multi-Page Artboard Deck (5–18 Photos, 0-Key, 3–9 Pages, Cross-Spread Seamless Bleed)

/// Logical Contact Sheet item: pairs contiguous cross-spread left/right halves into one wide 2-column spread card.
public enum ContactSheetGridItem: Equatable, Sendable, Identifiable {
    case singlePage(pageIndex: Int, primaryToken: String?, isCover: Bool, isClosing: Bool)
    case crossSpreadPair(leftPageIndex: Int, rightPageIndex: Int, assetToken: String)

    public var id: String {
        switch self {
        case .singlePage(let idx, _, _, _): return "single_\(idx)"
        case .crossSpreadPair(let l, let r, _): return "spread_\(l)_\(r)"
        }
    }
}

public struct CrossSpreadPlacement: Sendable, Equatable {
    public let leftPageIndex: Int
    public let rightPageIndex: Int
    public let assetToken: String
    public let seamNormalizedX: Double
    public let spreadRectLeft: CGRect
    public let spreadRectRight: CGRect

    public init(
        leftPageIndex: Int,
        rightPageIndex: Int,
        assetToken: String,
        seamNormalizedX: Double = 0.5,
        spreadRectLeft: CGRect,
        spreadRectRight: CGRect
    ) {
        self.leftPageIndex = leftPageIndex
        self.rightPageIndex = rightPageIndex
        self.assetToken = assetToken
        self.seamNormalizedX = seamNormalizedX
        self.spreadRectLeft = spreadRectLeft
        self.spreadRectRight = spreadRectRight
    }
}

/// Honest coarse scene domain for narrative chapter clustering (prevents mashing street scenes with food plates).
public enum NarrativeSceneDomain: String, Sendable, Equatable, Hashable {
    case outdoorStreet
    case outdoorNature
    case dining
    case indoor
    case portrait
    case pet
    case nightUrban
    case general

    /// Concise 2-char verifiable topic word for chapter corner badges (nil when weak signal).
    public var shortTopicWord: String? {
        switch self {
        case .outdoorStreet: return fzL("deck.domain.street.short")
        case .outdoorNature: return fzL("deck.domain.nature.short")
        case .dining: return fzL("deck.domain.dining.short")
        case .indoor: return fzL("deck.domain.indoor.short")
        case .portrait: return fzL("deck.domain.portrait.short")
        case .pet: return fzL("deck.domain.pet.short")
        case .nightUrban: return fzL("deck.domain.night.short")
        case .general: return nil
        }
    }

    /// Clean bookshelf/deck summary label (never appends redundant photo counts).
    public var conciseDeckTitle: String? {
        switch self {
        case .outdoorStreet: return fzL("deck.domain.street.title")
        case .outdoorNature: return fzL("deck.domain.nature.title")
        case .dining: return fzL("deck.domain.dining.title")
        case .indoor: return fzL("deck.domain.indoor.title")
        case .portrait: return fzL("deck.domain.portrait.title")
        case .pet: return fzL("deck.domain.pet.title")
        case .nightUrban: return fzL("deck.domain.night.title")
        case .general: return nil
        }
    }

    /// Natural narrative arc order when EXIF timestamps are unavailable.
    public var narrativeOrderRank: Int {
        switch self {
        case .outdoorStreet: return 0
        case .outdoorNature: return 1
        case .portrait: return 2
        case .pet: return 3
        case .indoor: return 4
        case .dining: return 5
        case .general: return 6
        case .nightUrban: return 7
        }
    }

    /// True when mixing two domains on the same multi-photo interior page would feel jarring.
    public func isHardIncompatible(with other: NarrativeSceneDomain) -> Bool {
        if self == other { return false }
        let pair: Set<NarrativeSceneDomain> = [self, other]
        if pair.contains(.dining) && (pair.contains(.outdoorStreet) || pair.contains(.outdoorNature) || pair.contains(.pet)) {
            return true
        }
        if pair.contains(.nightUrban) && (pair.contains(.outdoorStreet) || pair.contains(.outdoorNature)) {
            return true
        }
        if pair.contains(.indoor) && (pair.contains(.outdoorStreet) || pair.contains(.outdoorNature)) {
            return true
        }
        return false
    }
}

/// A real narrative chapter clustered by authentic EXIF capture time gaps and visual scene domain.
public struct DeckNarrativeChapter: Sendable, Equatable {
    public let index: Int
    public let timePart: String?
    public let sceneDomain: NarrativeSceneDomain
    public let badgeTitle: String
    public let frames: [SemanticFrame]
    public let hasReliableTime: Bool

    public init(
        index: Int,
        timePart: String?,
        sceneDomain: NarrativeSceneDomain,
        badgeTitle: String,
        frames: [SemanticFrame],
        hasReliableTime: Bool
    ) {
        self.index = index
        self.timePart = timePart
        self.sceneDomain = sceneDomain
        self.badgeTitle = badgeTitle
        self.frames = frames
        self.hasReliableTime = hasReliableTime
    }
}

public struct OfflineArtboardDeckResult: Sendable {
    public let deck: ArtboardDeck
    public let pageOutputs: [RealPhotoArtboardOutput]
    public let pageLayouts: [RealPhotoArtboardLayoutKind]
    public let crossSpreadPlacements: [CrossSpreadPlacement]
    public let narrativeChapters: [DeckNarrativeChapter]
    public let unifiedFilmLUT: ArtboardFilmLUT
    public let usedToneName: String
    public let eligiblePhotoCount: Int
    public let renderedPhotoCount: Int
    public let culledPhotoCount: Int

    public var adjacentRepeatCount: Int {
        guard pageLayouts.count >= 2 else { return 0 }
        var repeats = 0
        for idx in 1..<pageLayouts.count where pageLayouts[idx] == pageLayouts[idx - 1] {
            repeats += 1
        }
        return repeats
    }

    public var droppedPhotoCount: Int {
        let cappedTarget = min(RealPhotoArtboardEngine.offlineDeckMaxPhotoCount, eligiblePhotoCount)
        return max(0, cappedTarget - renderedPhotoCount)
    }
}

/// Lightweight per-page strict render audit recorded alongside the active deck signature & generation.
/// Ensures missing images, relaxed fallbacks, or unresolved R1–R4 violations are never silently discarded.
public struct DeckPageRenderAudit: Sendable, Equatable {
    public let pageIndex: Int
    public let strictPassed: Bool
    public let fallbackUsed: Bool
    public let missingImage: Bool
    public let unresolvedCount: Int
    public let hasRenderedImage: Bool

    public init(
        pageIndex: Int,
        strictPassed: Bool,
        fallbackUsed: Bool,
        missingImage: Bool,
        unresolvedCount: Int,
        hasRenderedImage: Bool
    ) {
        self.pageIndex = pageIndex
        self.strictPassed = strictPassed
        self.fallbackUsed = fallbackUsed
        self.missingImage = missingImage
        self.unresolvedCount = unresolvedCount
        self.hasRenderedImage = hasRenderedImage
    }

    public var isStrictVerified: Bool {
        strictPassed && !fallbackUsed && !missingImage && unresolvedCount == 0 && hasRenderedImage
    }

    public var needsAttention: Bool {
        !isStrictVerified
    }

    public var badgeTitle: String? {
        if missingImage { return fzL("carousel.role.missing") }
        if needsAttention { return fzL("carousel.role.attention") }
        return nil
    }

    public static func evaluate(
        pageIndex: Int,
        strictImage: CGImage?,
        strictReport: ArtboardSolverResult,
        fallbackImage: CGImage?
    ) -> DeckPageRenderAudit {
        let unresolved = strictReport.unresolvedViolations.count
        let hasR1Violation = strictReport.unresolvedViolations.contains { $0.rule == .R1 }
        if strictImage != nil {
            let passed = (unresolved == 0)
            return DeckPageRenderAudit(
                pageIndex: pageIndex,
                strictPassed: passed,
                fallbackUsed: false,
                missingImage: hasR1Violation,
                unresolvedCount: unresolved,
                hasRenderedImage: true
            )
        }
        // Strict render failed: if strictReport had no other violations or had R1, strict decode preflight rejected a missing/undecodable photo.
        let isMissing = (fallbackImage == nil) || hasR1Violation || (unresolved == 0)
        return DeckPageRenderAudit(
            pageIndex: pageIndex,
            strictPassed: false,
            fallbackUsed: fallbackImage != nil,
            missingImage: isMissing,
            unresolvedCount: unresolved,
            hasRenderedImage: fallbackImage != nil
        )
    }
}

/// Ordered segment inside the read-only horizontal seamless flip preview.
public enum DeckSeamlessFlipSegment: Equatable, Sendable, Identifiable {
    case single(pageIndex: Int)
    case crossSpread(leftPageIndex: Int, rightPageIndex: Int, assetToken: String)

    public var id: String {
        switch self {
        case .single(let idx): return "flip_single_\(idx)"
        case .crossSpread(let l, let r, _): return "flip_spread_\(l)_\(r)"
        }
    }
}

/// Semantic anchor position within a single page or a 3-anchor cross-spread.
public enum DeckSeamlessFlipAnchorPosition: String, Equatable, Hashable, Sendable {
    case single
    case spreadLeft
    case spreadSeam
    case spreadRight

    public var isSpread: Bool {
        self != .single
    }

    public var shortSuffix: String? {
        switch self {
        case .single: return nil
        case .spreadLeft: return fzL("flip.anchor.left")
        case .spreadSeam: return fzL("flip.anchor.seam")
        case .spreadRight: return fzL("flip.anchor.right")
        }
    }
}

/// Unified physical coordinate anchor for the single-engine horizontal flip scroll view.
/// Ordinary pages yield 1 anchor (page center); cross-spreads yield 3 anchors (left center, seam center, right center).
public struct DeckSeamlessFlipAnchor: Equatable, Hashable, Sendable, Identifiable {
    public let index: Int
    public let pageIndex: Int
    public let pairedRightPageIndex: Int?
    public let position: DeckSeamlessFlipAnchorPosition
    /// Center coordinate inside `layout.contentWidth` (before leading viewport margin `L`).
    public let contentX: CGFloat

    public var id: String {
        "\(index)_\(pageIndex)_\(position.rawValue)"
    }

    public var isSpread: Bool {
        position.isSpread
    }

    public init(
        index: Int,
        pageIndex: Int,
        pairedRightPageIndex: Int?,
        position: DeckSeamlessFlipAnchorPosition,
        contentX: CGFloat
    ) {
        self.index = index
        self.pageIndex = pageIndex
        self.pairedRightPageIndex = pairedRightPageIndex
        self.position = position
        self.contentX = contentX
    }

    /// Dynamic HUD readout string with accurate page index and spread sub-position (01 / 06, 03–04 / 06 · 左/中/右).
    public func hudReadout(totalPages: Int) -> String {
        guard totalPages > 0 else { return "00 / 00" }
        if let rightIdx = pairedRightPageIndex, let suffix = position.shortSuffix {
            return String(format: "%02d–%02d / %02d · %@", pageIndex + 1, rightIdx + 1, totalPages, suffix)
        }
        return String(format: "%02d / %02d", pageIndex + 1, totalPages)
    }
}

/// One-shot share-whole-book request emitted from read-only Flip Preview, carrying exact artifact identity & generation.
/// Root view MUST wait for `fullScreenCover(onDismiss:)` before validating identity and opening the system share sheet.
public struct DeckFlipShareRequest: Equatable, Sendable {
    public let id: UUID
    public let projectId: String
    public let outputIdentity: String
    public let generation: UInt64

    public init(
        id: UUID = UUID(),
        projectId: String,
        outputIdentity: String,
        generation: UInt64
    ) {
        self.id = id
        self.projectId = projectId
        self.outputIdentity = outputIdentity
        self.generation = generation
    }
}

/// Pure validation helper confirming whether a `DeckFlipShareRequest` still matches the live project & output identity.
public enum DeckFlipShareValidator {
    public enum ValidationResult: Equatable, Sendable {
        case valid
        case stale(message: String)
        case forbiddenDemo
    }

    public static func validate(
        request: DeckFlipShareRequest,
        currentProjectId: String,
        currentPublishMode: PublishMode,
        currentOutputIdentity: String,
        isReadOnlyDemo: Bool
    ) -> ValidationResult {
        guard !isReadOnlyDemo else {
            return .forbiddenDemo
        }
        guard request.projectId == currentProjectId,
              currentPublishMode == .xiaohongshuCarousel,
              !request.outputIdentity.isEmpty,
              request.outputIdentity == currentOutputIdentity
        else {
            return .stale(message: fzL("flip.stale"))
        }
        return .valid
    }
}

/// Pure pixel-aligned horizontal geometry for the read-only seamless flip preview.
/// Cross-spread halves always share exact 0pt seam spacing on integer physical pixel boundaries;
/// non-spread pages are separated by a restrained 8pt darkroom breathing gap.
public struct DeckSeamlessFlipLayout: Equatable, Sendable {
    public static let normalPageSpacing: CGFloat = 8.0
    public static let crossSpreadSeamSpacing: CGFloat = 0.0
    public static let minHorizontalMargin: CGFloat = 12.0
    public static let defaultHysteresis: CGFloat = 2.0

    public let pageWidth: CGFloat
    public let pageHeight: CGFloat
    public let displayScale: CGFloat
    public let segments: [DeckSeamlessFlipSegment]
    public let totalPages: Int

    public init(
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        displayScale: CGFloat,
        segments: [DeckSeamlessFlipSegment],
        totalPages: Int
    ) {
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.displayScale = displayScale
        self.segments = segments
        self.totalPages = totalPages
    }

    public static func build(
        outputs: [RealPhotoArtboardOutput],
        viewportSize: CGSize,
        displayScale: CGFloat
    ) -> DeckSeamlessFlipLayout {
        let items = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)
        let segments: [DeckSeamlessFlipSegment] = items.map { item in
            switch item {
            case .singlePage(let idx, _, _, _):
                return .single(pageIndex: idx)
            case .crossSpreadPair(let l, let r, let tok):
                return .crossSpread(leftPageIndex: l, rightPageIndex: r, assetToken: tok)
            }
        }
        let safeScale = max(1.0, displayScale)
        let availW = max(160.0, viewportSize.width)
        let availH = max(160.0, viewportSize.height)
        // Single page width: min(availW - 2*12pt, availH * 0.75), snapped to a multiple of 3 physical pixels
        // so both width and 3:4 height land on exact integer physical pixels across 1x/2x/3x scales.
        let rawW = min(max(120.0, availW - minHorizontalMargin * 2.0), availH * 0.75)
        let pxWMultipleOf3 = max(120.0 * safeScale, floor((rawW * safeScale) / 3.0) * 3.0)
        let alignedW = pxWMultipleOf3 / safeScale
        let pxH = (pxWMultipleOf3 / 3.0) * 4.0
        let alignedH = pxH / safeScale

        return DeckSeamlessFlipLayout(
            pageWidth: alignedW,
            pageHeight: alignedH,
            displayScale: safeScale,
            segments: segments,
            totalPages: outputs.count
        )
    }

    /// Builds a read-only flip layout directly from precomputed segments (used by legacy multi-page decks without cross-spread semantics).
    public static func build(
        segments: [DeckSeamlessFlipSegment],
        totalPages: Int,
        viewportSize: CGSize,
        displayScale: CGFloat
    ) -> DeckSeamlessFlipLayout {
        let safeScale = max(1.0, displayScale)
        let availW = max(160.0, viewportSize.width)
        let availH = max(160.0, viewportSize.height)
        let rawW = min(max(120.0, availW - minHorizontalMargin * 2.0), availH * 0.75)
        let pxWMultipleOf3 = max(120.0 * safeScale, floor((rawW * safeScale) / 3.0) * 3.0)
        let alignedW = pxWMultipleOf3 / safeScale
        let pxH = (pxWMultipleOf3 / 3.0) * 4.0
        let alignedH = pxH / safeScale
        return DeckSeamlessFlipLayout(
            pageWidth: alignedW,
            pageHeight: alignedH,
            displayScale: safeScale,
            segments: segments,
            totalPages: totalPages
        )
    }

    /// Physical scrubber segment representation:
    /// Ordinary page has physical weight 1.0 (1 anchor); cross-spread has physical weight 2.0 divided into 3 sub-zones (left/seam/right).
    public struct ScrubberSegmentSpec: Equatable, Sendable, Identifiable {
        public let id: String
        public let isSpread: Bool
        public let weight: CGFloat
        public let anchorIndices: [Int]
        public let normalizedRange: ClosedRange<CGFloat>
    }

    /// Maps segments to normalized physical track ranges `[0...1]` (cross-spread wide bar = 2× ordinary bar, split into 3 anchor zones).
    public var scrubberSegments: [ScrubberSegmentSpec] {
        guard !segments.isEmpty else { return [] }
        let totalWeight: CGFloat = segments.reduce(0) { acc, seg in
            switch seg {
            case .single: return acc + 1.0
            case .crossSpread: return acc + 2.0
            }
        }
        guard totalWeight > 0 else { return [] }
        var specs: [ScrubberSegmentSpec] = []
        var cursorWeight: CGFloat = 0
        var anchorCursor = 0
        for seg in segments {
            switch seg {
            case .single(let pIdx):
                let start = cursorWeight / totalWeight
                let end = (cursorWeight + 1.0) / totalWeight
                specs.append(ScrubberSegmentSpec(
                    id: "scrub_single_\(pIdx)",
                    isSpread: false,
                    weight: 1.0,
                    anchorIndices: [anchorCursor],
                    normalizedRange: start...end
                ))
                cursorWeight += 1.0
                anchorCursor += 1
            case .crossSpread(let l, let r, _):
                let start = cursorWeight / totalWeight
                let end = (cursorWeight + 2.0) / totalWeight
                specs.append(ScrubberSegmentSpec(
                    id: "scrub_spread_\(l)_\(r)",
                    isSpread: true,
                    weight: 2.0,
                    anchorIndices: [anchorCursor, anchorCursor + 1, anchorCursor + 2],
                    normalizedRange: start...end
                ))
                cursorWeight += 2.0
                anchorCursor += 3
            }
        }
        return specs
    }

    /// Maps an anchor index to its physical normalized position `0...1` along the scrubber track.
    public func scrubberProgress(forAnchorIndex anchorIndex: Int) -> CGFloat {
        for spec in scrubberSegments {
            if let localPos = spec.anchorIndices.firstIndex(of: anchorIndex) {
                let lo = spec.normalizedRange.lowerBound
                let span = spec.normalizedRange.upperBound - lo
                if spec.anchorIndices.count == 1 {
                    return lo + span * 0.5
                }
                // Cross-spread 3 zones: left = 1/6, seam = 3/6, right = 5/6
                let frac = (CGFloat(localPos) + 0.5) / CGFloat(spec.anchorIndices.count)
                return lo + span * frac
            }
        }
        return 0
    }

    /// Maps a normalized finger x-fraction `0...1` on the scrubber rail back to the exact physical anchor index.
    public func anchorIndex(forScrubberProgress progress: CGFloat) -> Int {
        let specs = scrubberSegments
        guard !specs.isEmpty else { return 0 }
        let clamped = min(1.0, max(0.0, progress))
        for (idx, spec) in specs.enumerated() {
            let isLast = (idx == specs.count - 1)
            if clamped < spec.normalizedRange.upperBound || isLast {
                if spec.anchorIndices.count == 1 {
                    return spec.anchorIndices[0]
                }
                let span = max(0.0001, spec.normalizedRange.upperBound - spec.normalizedRange.lowerBound)
                let local = min(0.9999, max(0.0, (clamped - spec.normalizedRange.lowerBound) / span))
                let bucket = min(spec.anchorIndices.count - 1, Int(floor(local * CGFloat(spec.anchorIndices.count))))
                return spec.anchorIndices[bucket]
            }
        }
        return max(0, anchors.count - 1)
    }

    /// Normalized `[0...1]` visible window over a 2-page cross-spread for the HUD whole-spread minimap indicator.
    public func spreadVisibleWindow(
        contentOffsetX: CGFloat,
        viewportWidth: CGFloat,
        leftPageIndex: Int,
        rightPageIndex: Int
    ) -> ClosedRange<CGFloat>? {
        guard let leftRange = xRange(forPageIndex: leftPageIndex),
              let rightRange = xRange(forPageIndex: rightPageIndex)
        else { return nil }
        let spreadStart = leftRange.lowerBound
        let spreadEnd = rightRange.upperBound
        let spreadW = max(1.0, spreadEnd - spreadStart)
        let l = leadingMargin(forViewportWidth: viewportWidth)
        let visLeft = contentOffsetX - l
        let visRight = visLeft + viewportWidth
        let normStart = min(1.0, max(0.0, (visLeft - spreadStart) / spreadW))
        let normEnd = min(1.0, max(normStart + 0.05, (visRight - spreadStart) / spreadW))
        return normStart...min(1.0, normEnd)
    }

    /// Whether a viewport is wide enough to default cross-spreads into whole-spread panoramic fit.
    public static func prefersPanoramicSpreadFit(for viewportSize: CGSize) -> Bool {
        viewportSize.width > viewportSize.height * 1.15
    }

    /// Leading & trailing margin L = (V - W) / 2 counted into total scroll content width (contentInset = 0).
    public func leadingMargin(forViewportWidth viewportWidth: CGFloat) -> CGFloat {
        let raw = max(0, (viewportWidth - pageWidth) * 0.5)
        return floor(raw * displayScale) / displayScale
    }

    /// Total scrollable content width = L + contentWidth + L (with contentInset = 0).
    public func actualContentWidth(forViewportWidth viewportWidth: CGFloat) -> CGFloat {
        let l = leadingMargin(forViewportWidth: viewportWidth)
        return l + contentWidth + l
    }

    /// Unified coordinate anchor table: 1 anchor per single page, 3 anchors (left / seam / right) per cross-spread.
    public var anchors: [DeckSeamlessFlipAnchor] {
        var result: [DeckSeamlessFlipAnchor] = []
        var cursor: CGFloat = 0
        for (idx, seg) in segments.enumerated() {
            if idx > 0 { cursor += Self.normalPageSpacing }
            switch seg {
            case .single(let pageIdx):
                let center = cursor + pageWidth * 0.5
                result.append(DeckSeamlessFlipAnchor(
                    index: result.count,
                    pageIndex: pageIdx,
                    pairedRightPageIndex: nil,
                    position: .single,
                    contentX: center
                ))
                cursor += pageWidth
            case .crossSpread(let leftIdx, let rightIdx, _):
                let leftCenter = cursor + pageWidth * 0.5
                let seamX = cursor + pageWidth
                let rightCenter = seamX + Self.crossSpreadSeamSpacing + pageWidth * 0.5
                result.append(DeckSeamlessFlipAnchor(
                    index: result.count,
                    pageIndex: leftIdx,
                    pairedRightPageIndex: rightIdx,
                    position: .spreadLeft,
                    contentX: leftCenter
                ))
                result.append(DeckSeamlessFlipAnchor(
                    index: result.count,
                    pageIndex: leftIdx,
                    pairedRightPageIndex: rightIdx,
                    position: .spreadSeam,
                    contentX: seamX
                ))
                result.append(DeckSeamlessFlipAnchor(
                    index: result.count,
                    pageIndex: leftIdx,
                    pairedRightPageIndex: rightIdx,
                    position: .spreadRight,
                    contentX: rightCenter
                ))
                cursor += pageWidth * 2.0 + Self.crossSpreadSeamSpacing
            }
        }
        return result
    }

    /// Target contentOffset.x for a given anchor index, pixel-aligned and clamped to `[0, actualContentWidth - V]`.
    public func targetOffsetX(forAnchorIndex anchorIndex: Int, viewportWidth: CGFloat) -> CGFloat {
        let list = anchors
        guard !list.isEmpty else { return 0 }
        let clampedIdx = min(max(0, anchorIndex), list.count - 1)
        let l = leadingMargin(forViewportWidth: viewportWidth)
        let totalW = l + contentWidth + l
        let maxOffset = max(0, totalW - viewportWidth)
        let raw = l + list[clampedIdx].contentX - viewportWidth * 0.5
        let aligned = (raw * displayScale).rounded() / displayScale
        return min(max(0, aligned), maxOffset)
    }

    /// Initial anchor index for entering flip preview:
    /// - Ordinary entry from spread left page lands on `.spreadLeft`; from spread right page lands on `.spreadRight`.
    /// - Only explicit `focusCrossSpread == true` lands directly on `.spreadSeam`.
    public func initialAnchorIndex(forPageIndex pageIndex: Int, focusCrossSpread: Bool) -> Int {
        let list = anchors
        guard !list.isEmpty else { return 0 }
        if focusCrossSpread, let seamAnchor = list.first(where: { $0.position == .spreadSeam }) {
            return seamAnchor.index
        }
        // Check if pageIndex is a single page
        if let single = list.first(where: { $0.position == .single && $0.pageIndex == pageIndex }) {
            return single.index
        }
        // Check if pageIndex is the left half of a cross-spread
        if let spreadLeft = list.first(where: { $0.position == .spreadLeft && $0.pageIndex == pageIndex }) {
            return spreadLeft.index
        }
        // Check if pageIndex is the right half of a cross-spread
        if let spreadRight = list.first(where: { $0.position == .spreadRight && $0.pairedRightPageIndex == pageIndex }) {
            return spreadRight.index
        }
        return 0
    }

    /// Re-anchors to the same semantic `(pageIndex, position)` after rotation or viewport size change.
    public func anchorIndex(matchingPageIndex pageIndex: Int, position: DeckSeamlessFlipAnchorPosition) -> Int {
        let list = anchors
        if let exact = list.first(where: { $0.pageIndex == pageIndex && $0.position == position }) {
            return exact.index
        }
        return initialAnchorIndex(forPageIndex: pageIndex, focusCrossSpread: false)
    }

    /// Computes nearest anchor index for current scroll offset, applying `hysteresis` (default 2pt) around boundaries.
    public func nearestAnchorIndex(
        forContentOffsetX offsetX: CGFloat,
        viewportWidth: CGFloat,
        currentAnchorIndex: Int? = nil,
        hysteresis: CGFloat = defaultHysteresis
    ) -> Int {
        let list = anchors
        guard !list.isEmpty else { return 0 }
        let l = leadingMargin(forViewportWidth: viewportWidth)
        let visibleMidX = offsetX + viewportWidth * 0.5 - l

        var bestIdx = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for anchor in list {
            let d = abs(visibleMidX - anchor.contentX)
            if d < bestDist {
                bestDist = d
                bestIdx = anchor.index
            }
        }

        if let cur = currentAnchorIndex, cur >= 0, cur < list.count, cur != bestIdx {
            let curDist = abs(visibleMidX - list[cur].contentX)
            if curDist <= bestDist + hysteresis {
                return cur
            }
        }
        return bestIdx
    }

    /// Predicts landing anchor on drag release: takes nearest anchor at release `k`,
    /// projects nearest anchor at UIKit's proposed inertial target, and clamps within `[k - 1, k + 1]`
    /// so single-flick inertia advances at most one extra anchor without erasing multi-page manual drags.
    public func predictedTargetAnchorIndex(
        currentOffsetX: CGFloat,
        proposedOffsetX: CGFloat,
        velocityX: CGFloat,
        viewportWidth: CGFloat
    ) -> Int {
        let list = anchors
        guard !list.isEmpty else { return 0 }
        let k = nearestAnchorIndex(
            forContentOffsetX: currentOffsetX,
            viewportWidth: viewportWidth,
            currentAnchorIndex: nil,
            hysteresis: 0
        )
        var predicted = nearestAnchorIndex(
            forContentOffsetX: proposedOffsetX,
            viewportWidth: viewportWidth,
            currentAnchorIndex: nil,
            hysteresis: 0
        )
        // Assist decisive short flicks even when UIKit's fast deceleration projection barely falls short of midpoint
        if predicted == k {
            if velocityX > 0.35 {
                predicted = min(list.count - 1, k + 1)
            } else if velocityX < -0.35 {
                predicted = max(0, k - 1)
            }
        }
        let lowerBound = max(0, k - 1)
        let upperBound = min(list.count - 1, k + 1)
        return min(max(predicted, lowerBound), upperBound)
    }

    public var firstCrossSpread: (leftPageIndex: Int, rightPageIndex: Int)? {
        for seg in segments {
            if case .crossSpread(let l, let r, _) = seg {
                return (l, r)
            }
        }
        return nil
    }

    public var contentWidth: CGFloat {
        guard !segments.isEmpty else { return 0 }
        var total: CGFloat = 0
        for (idx, seg) in segments.enumerated() {
            if idx > 0 { total += Self.normalPageSpacing }
            switch seg {
            case .single:
                total += pageWidth
            case .crossSpread:
                total += pageWidth * 2.0 + Self.crossSpreadSeamSpacing
            }
        }
        return total
    }

    /// Exact `[minX...maxX]` range of a page inside the horizontal strip (before leading viewport inset).
    public func xRange(forPageIndex targetIndex: Int) -> ClosedRange<CGFloat>? {
        var cursor: CGFloat = 0
        for (idx, seg) in segments.enumerated() {
            if idx > 0 { cursor += Self.normalPageSpacing }
            switch seg {
            case .single(let pageIdx):
                let end = cursor + pageWidth
                if pageIdx == targetIndex { return cursor...end }
                cursor = end
            case .crossSpread(let l, let r, _):
                let leftEnd = cursor + pageWidth
                if l == targetIndex { return cursor...leftEnd }
                let rightStart = leftEnd + Self.crossSpreadSeamSpacing
                let rightEnd = rightStart + pageWidth
                if r == targetIndex { return rightStart...rightEnd }
                cursor = rightEnd
            }
        }
        return nil
    }

    /// Exact horizontal seam coordinate between cross-spread left and right halves (equals `leftRange.upperBound == rightRange.lowerBound`).
    public func seamCenterX(leftPageIndex: Int, rightPageIndex: Int) -> CGFloat? {
        guard let leftRange = xRange(forPageIndex: leftPageIndex),
              let rightRange = xRange(forPageIndex: rightPageIndex)
        else { return nil }
        return (leftRange.upperBound + rightRange.lowerBound) * 0.5
    }

    /// Minimal monospaced page counter readout for a given horizontal content coordinate at the viewport center.
    public func readoutText(forContentX contentX: CGFloat) -> String {
        guard totalPages > 0, !segments.isEmpty else { return "00 / 00" }
        var cursor: CGFloat = 0
        var bestSegment = segments[0]
        var bestDistance = CGFloat.greatestFiniteMagnitude

        for (idx, seg) in segments.enumerated() {
            if idx > 0 { cursor += Self.normalPageSpacing }
            let segWidth: CGFloat = {
                switch seg {
                case .single: return pageWidth
                case .crossSpread: return pageWidth * 2.0 + Self.crossSpreadSeamSpacing
                }
            }()
            let segEnd = cursor + segWidth
            if contentX >= cursor && contentX <= segEnd {
                bestSegment = seg
                break
            }
            let dist = min(abs(contentX - cursor), abs(contentX - segEnd))
            if dist < bestDistance {
                bestDistance = dist
                bestSegment = seg
            }
            cursor = segEnd
        }

        switch bestSegment {
        case .single(let idx):
            return String(format: "%02d / %02d", idx + 1, totalPages)
        case .crossSpread(let l, let r, _):
            return fzL("flip.readout_spread", l + 1, r + 1, totalPages)
        }
    }

    public func readoutText(forPageIndex pageIndex: Int) -> String {
        guard totalPages > 0 else { return "00 / 00" }
        for seg in segments {
            switch seg {
            case .single(let idx) where idx == pageIndex:
                return String(format: "%02d / %02d", idx + 1, totalPages)
            case .crossSpread(let l, let r, _) where l == pageIndex || r == pageIndex:
                return fzL("flip.readout_spread", l + 1, r + 1, totalPages)
            default:
                break
            }
        }
        let clamped = min(max(1, pageIndex + 1), totalPages)
        return String(format: "%02d / %02d", clamped, totalPages)
    }
}

/// Strict signature & generation guard preventing stale multi-page deck async callbacks from overwriting
/// newer style packs' page count, page images, per-page strict audits, or cover thumbnails.
/// Also prevents A -> B (partial) -> A same-signature re-entry from reusing stale B pixels.
public struct DeckRenderRevisionGuard: Sendable, Equatable {
    public private(set) var activeSignature: String = ""
    public private(set) var completedSignature: String? = nil
    public private(set) var inFlightSignature: String? = nil
    public private(set) var isFailed: Bool = false
    public private(set) var activeGeneration: UInt64 = 0
    public private(set) var activePack: FolioStylePack = .warmCotton
    public private(set) var committedPageCount: Int?
    public private(set) var committedPageVersions: [Int: UInt64] = [:]
    public private(set) var pageAudits: [Int: DeckPageRenderAudit] = [:]

    public init() {}

    /// True when the exact signature is already actively rendering in-flight and can be coalesced.
    public func shouldCoalesceInFlight(signature: String) -> Bool {
        !signature.isEmpty && inFlightSignature == signature && activeSignature == signature
    }

    /// True ONLY when the exact signature finished rendering in the active generation AND every page image is present.
    public func shouldReuseCompleted(signature: String, availableImageIndices: Set<Int>) -> Bool {
        guard !signature.isEmpty,
              completedSignature == signature,
              activeSignature == signature,
              !isFailed,
              isRenderComplete,
              let total = committedPageCount,
              total > 0
        else {
            return false
        }
        return (0..<total).allSatisfy { availableImageIndices.contains($0) }
    }

    @discardableResult
    public mutating func beginRender(signature: String, pack: FolioStylePack) -> UInt64 {
        activeGeneration &+= 1
        activeSignature = signature
        // CRITICAL: Immediately clear completedSignature so rapid A -> B(partial) -> A NEVER falsely reuses B's state!
        completedSignature = nil
        inFlightSignature = signature
        isFailed = false
        activePack = pack
        committedPageCount = nil
        committedPageVersions = [:]
        pageAudits = [:]
        return activeGeneration
    }

    @discardableResult
    public mutating func markRenderComplete(signature: String, generation: UInt64) -> Bool {
        guard canCommit(signature: signature, generation: generation), isRenderComplete else {
            return false
        }
        completedSignature = signature
        inFlightSignature = nil
        isFailed = false
        return true
    }

    @discardableResult
    public mutating func markRenderFailed(signature: String, generation: UInt64) -> Bool {
        guard canCommit(signature: signature, generation: generation) else {
            return false
        }
        completedSignature = nil
        inFlightSignature = nil
        isFailed = true
        return true
    }

    public mutating func reset() {
        activeGeneration &+= 1
        activeSignature = ""
        completedSignature = nil
        inFlightSignature = nil
        isFailed = false
        committedPageCount = nil
        committedPageVersions = [:]
        pageAudits = [:]
    }

    public func canCommit(signature: String, generation: UInt64) -> Bool {
        signature == activeSignature && generation == activeGeneration
    }

    @discardableResult
    public mutating func commitPageCount(_ count: Int, signature: String, generation: UInt64) -> Bool {
        guard canCommit(signature: signature, generation: generation) else { return false }
        committedPageCount = max(1, count)
        return true
    }

    @discardableResult
    public mutating func commitPage(index: Int, signature: String, generation: UInt64) -> Bool {
        guard canCommit(signature: signature, generation: generation) else { return false }
        committedPageVersions[index] = generation
        return true
    }

    @discardableResult
    public mutating func commitPage(
        index: Int,
        audit: DeckPageRenderAudit,
        signature: String,
        generation: UInt64
    ) -> Bool {
        guard canCommit(signature: signature, generation: generation) else { return false }
        committedPageVersions[index] = generation
        pageAudits[index] = audit
        return true
    }

    public var completedPageCount: Int {
        guard let total = committedPageCount, total > 0 else { return 0 }
        return (0..<total).filter { committedPageVersions[$0] == activeGeneration }.count
    }

    public var isRenderComplete: Bool {
        guard let total = committedPageCount, total > 0 else { return false }
        return (0..<total).allSatisfy { committedPageVersions[$0] == activeGeneration }
    }

    public var attentionPageIndices: [Int] {
        guard let total = committedPageCount, total > 0 else { return [] }
        var indices: [Int] = []
        for idx in 0..<total {
            if let audit = pageAudits[idx] {
                if audit.needsAttention {
                    indices.append(idx)
                }
            } else if committedPageVersions[idx] == activeGeneration {
                indices.append(idx)
            }
        }
        return indices
    }

    public var isAllPagesStrictVerified: Bool {
        guard isRenderComplete, let total = committedPageCount, total > 0 else { return false }
        return (0..<total).allSatisfy { pageAudits[$0]?.isStrictVerified == true }
    }

    /// True only when all pages in the active generation completed strict render with zero missing/fallback/unresolved issues.
    public var isWholeDeckDeliverable: Bool {
        isRenderComplete && isAllPagesStrictVerified
    }

    /// Read-only seamless flip requires:
    /// 1. Framing mode is closed (`!isFramingPhoto`)
    /// 2. Multi-page deck (`total > 1`) finished rendering all pages in the active generation
    /// 3. Every single page passed strict render audit (no missing/fallback/unresolved pages masquerading as ready)
    /// 4. Every page index `0..<total` has a real rendered image in memory
    public func canOpenSeamlessFlip(
        isFramingPhoto: Bool,
        availableImageIndices: Set<Int>
    ) -> Bool {
        guard !isFramingPhoto,
              let total = committedPageCount,
              total > 1,
              isAllPagesStrictVerified
        else { return false }
        return (0..<total).allSatisfy { availableImageIndices.contains($0) }
    }
}

extension RealPhotoArtboardEngine {
    /// Minimum eligible non-junk photo count for automatic offline multi-page zine deck mode (unlocked down to 3–4 photos!).
    public static let offlineDeckMinPhotoCount: Int = 3
    /// Xiaohongshu carousel upper bound supported natively offline with zero silent drops.
    public static let offlineDeckMaxPhotoCount: Int = 18

    /// Groups rendered deck pages into Contact Sheet items, merging contiguous cross-spread left/right halves
    /// into a single full-width paired spread card so wide cross-spreads are never split awkwardly across grid cells.
    public static func buildContactSheetItems(from outputs: [RealPhotoArtboardOutput]) -> [ContactSheetGridItem] {
        guard !outputs.isEmpty else { return [] }
        var items: [ContactSheetGridItem] = []
        let total = outputs.count
        let lastPhotoPageIdx = outputs.lastIndex(where: { !$0.heroToken.isEmpty }) ?? (total - 1)
        var idx = 0
        while idx < total {
            let cur = outputs[idx]
            if idx + 1 < total {
                let next = outputs[idx + 1]
                let pairedByRole: String? = {
                    if case .left(let lTok) = cur.crossSpreadRole,
                       case .right(let rTok) = next.crossSpreadRole,
                       lTok == rTok
                    {
                        return lTok
                    }
                    // Fallback heuristic for hydrated/legacy decks with explicit left/right cross-spread titles & same single photo
                    if cur.document.direction.title.contains("跨页") && cur.document.direction.title.contains("左"),
                       next.document.direction.title.contains("跨页") && next.document.direction.title.contains("右"),
                       cur.heroToken == next.heroToken
                    {
                        return cur.heroToken
                    }
                    return nil
                }()
                if let spreadToken = pairedByRole {
                    items.append(.crossSpreadPair(
                        leftPageIndex: idx,
                        rightPageIndex: idx + 1,
                        assetToken: spreadToken
                    ))
                    idx += 2
                    continue
                }
            }
            items.append(.singlePage(
                pageIndex: idx,
                primaryToken: cur.heroToken.isEmpty ? nil : cur.heroToken,
                isCover: idx == 0,
                isClosing: idx == lastPhotoPageIdx && total >= 3
            ))
            idx += 1
        }
        return items
    }

    /// True when the snapshot has no cloud/curated deck and meets the 5-photo threshold for offline native multi-page zine mode.
    public static func shouldUseOfflineNativeDeck(for snapshot: FolioSnapshot) -> Bool {
        snapshot.curatedArtboardDeck == nil && snapshot.eligibleFrames.count >= offlineDeckMinPhotoCount
    }

    /// Single source of truth for multi-page deck count across Top Bar, Export Caption, and Gallery Wall.
    /// NEVER invents a fake page count via `ceil(count / 2)` before real deck outputs are computed.
    public static func resolvedDeckPageCount(
        for snapshot: FolioSnapshot,
        renderedPageCount: Int?
    ) -> Int? {
        if let deck = snapshot.curatedArtboardDeck, !deck.pages.isEmpty {
            return deck.pages.count
        }
        if shouldUseOfflineNativeDeck(for: snapshot) {
            if let rendered = renderedPageCount, rendered > 0 {
                return rendered
            }
            return nil
        }
        let slides = snapshot.plannedCarouselSlides().count
        return slides > 0 ? slides : nil
    }

    /// Single source of truth for the ordered offline multi-page deck photo roster.
    /// Rules:
    /// 1. Filter out culled frames.
    /// 2. Deduplicate in user's explicit carousel order (manual swap / reorder / initial segmented pick),
    ///    then append remaining eligible candidates in order.
    /// 3. Cap at `maxCount` (18) while guaranteeing locked cover (`userLockedCoverToken`) and locked closing
    ///    (`userLockedClosingToken`) always occupy slots inside the active roster (conflict resolves to cover).
    public static func resolvedActiveDeckFrames(
        for snapshot: FolioSnapshot,
        maxCount: Int = offlineDeckMaxPhotoCount
    ) -> [SemanticFrame] {
        let allEligible = snapshot.eligibleFrames
        guard !allEligible.isEmpty, maxCount > 0 else { return [] }

        let byToken = Dictionary(uniqueKeysWithValues: allEligible.map { ($0.assetToken, $0) })
        var ordered: [SemanticFrame] = []
        ordered.reserveCapacity(allEligible.count)
        var seen = Set<String>()

        for tok in snapshot.activeCarouselOrder {
            if let frame = byToken[tok], seen.insert(tok).inserted {
                ordered.append(frame)
            }
        }
        for frame in allEligible where seen.insert(frame.assetToken).inserted {
            ordered.append(frame)
        }

        let limit = min(maxCount, ordered.count)
        var selected = Array(ordered.prefix(limit))

        let lockedCover: SemanticFrame? = snapshot.userLockedCoverToken.flatMap { byToken[$0] }
        let lockedClosing: SemanticFrame? = {
            guard let tok = snapshot.userLockedClosingToken,
                  tok != lockedCover?.assetToken
            else { return nil }
            return byToken[tok]
        }()

        if let cover = lockedCover,
           !selected.contains(where: { $0.assetToken == cover.assetToken })
        {
            if selected.count >= limit {
                if let dropIdx = selected.lastIndex(where: { $0.assetToken != lockedClosing?.assetToken }) {
                    selected.remove(at: dropIdx)
                } else if !selected.isEmpty {
                    selected.removeLast()
                }
            }
            selected.insert(cover, at: 0)
        }

        if let closing = lockedClosing,
           !selected.contains(where: { $0.assetToken == closing.assetToken })
        {
            if selected.count >= limit {
                if let dropIdx = selected.lastIndex(where: { $0.assetToken != lockedCover?.assetToken }) {
                    selected.remove(at: dropIdx)
                } else if !selected.isEmpty {
                    selected.removeLast()
                }
            }
            selected.append(closing)
        }

        return selected
    }

    /// Unified ordered carousel photo roster across curated decks (actual page nodes),
    /// offline native decks (`resolvedActiveDeckFrames`), and <5-photo carousel slides.
    public static func resolvedCarouselFrames(for snapshot: FolioSnapshot) -> [SemanticFrame] {
        if let deck = snapshot.curatedArtboardDeck, !deck.pages.isEmpty {
            let byToken = Dictionary(uniqueKeysWithValues: snapshot.frames.map { ($0.assetToken, $0) })
            var out: [SemanticFrame] = []
            var seen = Set<String>()
            func collect(_ nodes: [ArtboardNode]) {
                for n in nodes {
                    switch n {
                    case .photo(let p):
                        if let frame = byToken[p.asset], seen.insert(p.asset).inserted {
                            out.append(frame)
                        }
                    case .group(let g):
                        collect(g.children)
                    default:
                        break
                    }
                }
            }
            for page in deck.pages { collect(page.nodes) }
            return out
        }
        if shouldUseOfflineNativeDeck(for: snapshot) {
            return resolvedActiveDeckFrames(for: snapshot)
        }
        var out: [SemanticFrame] = []
        var seen = Set<String>()
        for slide in snapshot.plannedCarouselSlides() {
            for frame in slide.frames where seen.insert(frame.assetToken).inserted {
                out.append(frame)
            }
        }
        return out
    }

    /// Deterministic zero-weight segmented selector for newly created large rolls (> 18 eligible photos).
    /// - When every eligible frame has a reliable EXIF capture timestamp, sorts stably by timestamp;
    ///   otherwise strictly preserves the user's picker order without fabricating dates.
    /// - Splits into `targetCount` (18) non-empty contiguous segments and picks 1 winner per segment
    ///   via `candidateVisualScore` (earlier item wins ties), placing the 18 picks first and keeping
    ///   the remaining eligible photos intact behind them as replaceable pool candidates (never culled).
    public static func selectInitialSegmentedCarouselOrder(
        eligibleFrames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata],
        targetCount: Int = offlineDeckMaxPhotoCount
    ) -> [String] {
        let count = eligibleFrames.count
        guard count > targetCount, targetCount > 0 else {
            return eligibleFrames.map(\.assetToken)
        }

        let hasCompleteTimestamps = eligibleFrames.allSatisfy { frame in
            guard let meta = localMetadata[frame.assetToken] else { return false }
            return meta.hasReliableCaptureTime && meta.capturedTimestamp != nil
        }

        let baseOrdered: [SemanticFrame]
        if hasCompleteTimestamps {
            baseOrdered = eligibleFrames.enumerated().sorted { lhs, rhs in
                let t0 = localMetadata[lhs.element.assetToken]?.capturedTimestamp ?? 0
                let t1 = localMetadata[rhs.element.assetToken]?.capturedTimestamp ?? 0
                if t0 != t1 { return t0 < t1 }
                return lhs.offset < rhs.offset
            }.map(\.element)
        } else {
            baseOrdered = eligibleFrames
        }

        var selectedTokens: [String] = []
        selectedTokens.reserveCapacity(targetCount)
        var selectedSet = Set<String>()

        for seg in 0..<targetCount {
            let start = (seg * count) / targetCount
            let end = ((seg + 1) * count) / targetCount
            guard start < end else { continue }
            var bestFrame = baseOrdered[start]
            var bestScore = candidateVisualScore(bestFrame, meta: localMetadata[bestFrame.assetToken])
            if start + 1 < end {
                for idx in (start + 1)..<end {
                    let candidate = baseOrdered[idx]
                    let score = candidateVisualScore(candidate, meta: localMetadata[candidate.assetToken])
                    if score > bestScore {
                        bestFrame = candidate
                        bestScore = score
                    }
                }
            }
            if selectedSet.insert(bestFrame.assetToken).inserted {
                selectedTokens.append(bestFrame.assetToken)
            }
        }

        let remainingTokens = baseOrdered
            .map(\.assetToken)
            .filter { !selectedSet.contains($0) }
        return selectedTokens + remainingTokens
    }

    /// Fast O(N) set of active photo tokens included in the current Carousel / Multi-Page Deck tab.
    public static func activeCarouselTokens(for snapshot: FolioSnapshot) -> Set<String> {
        if let deck = snapshot.curatedArtboardDeck, !deck.pages.isEmpty {
            var out = Set<String>()
            func collect(_ nodes: [ArtboardNode]) {
                for n in nodes {
                    switch n {
                    case .photo(let p): out.insert(p.asset)
                    case .group(let g): collect(g.children)
                    default: break
                    }
                }
            }
            for page in deck.pages { collect(page.nodes) }
            return out
        }
        if shouldUseOfflineNativeDeck(for: snapshot) {
            return Set(resolvedActiveDeckFrames(for: snapshot).map(\.assetToken))
        }
        return Set(snapshot.plannedCarouselSlides().flatMap { $0.frames.map(\.assetToken) })
    }

    /// Horizontal focus drift tolerance (`|focusX - 0.5| <= 0.02`) allowed while keeping a wide photo in cross-spread mode.
    public static let crossSpreadHorizontalFocusTolerance: Double = 0.02

    /// Maximum subtle zoom margin used when a user shifts vertical framing on a 50/50 cross-spread plate
    /// so vertical pan produces real displacement while keeping the left/right gutter seam 0px aligned.
    public static let crossSpreadVerticalPanZoom: Double = 1.18

    /// Unified crop specification shared 1:1 between offline cross-spread rendering and live in-frame drag preview.
    public struct CrossSpreadCropSpec: Equatable, Sendable {
        public let focusX: Double
        public let focusY: Double
        public let zoom: Double
        public let cropRect: CGRect
    }

    /// Computes exact left-half or right-half crop parameters for a seamless 50/50 cross-spread plate.
    /// - `.left` anchors the crop's right edge strictly at `sourceWidth * 0.5`
    /// - `.right` anchors the crop's left edge strictly at `sourceWidth * 0.5`
    /// - `userFocusY` in `[0, 1]` maps smoothly and monotonically across vertical framing travel with zero jump at `0.5`.
    public static func crossSpreadCropSpec(
        role: CrossSpreadPageRole,
        userFocusY: Double,
        sourcePixelSize: CGSize,
        slotAspect: Double,
        horizontalSplitDrift: Double = 0.0
    ) -> CrossSpreadCropSpec {
        let W = max(1.0, Double(sourcePixelSize.width))
        let H = max(1.0, Double(sourcePixelSize.height))
        let aspect = max(0.05, slotAspect)
        let clampedY = min(1.0, max(0.0, userFocusY))

        // Continuous ramp from 1.0 at center (0.5) to `crossSpreadVerticalPanZoom` within 4% travel (zero jump on touch-down).
        let ramp = min(1.0, abs(clampedY - 0.5) / 0.04)
        let zoom = 1.0 + (crossSpreadVerticalPanZoom - 1.0) * ramp

        var cw: Double
        var ch: Double
        if W / H > aspect {
            ch = H
            cw = H * aspect
        } else {
            cw = W
            ch = W / aspect
        }
        cw /= zoom
        ch /= zoom

        let baseCX: Double = {
            switch role {
            case .left:
                return max(0.0, W * 0.5 - cw)
            case .right:
                return min(max(0.0, W - cw), W * 0.5)
            }
        }()
        let baseFocusX = (baseCX + cw * 0.5) / W
        let effectiveFocusX = min(1.0, max(0.0, baseFocusX + horizontalSplitDrift))
        let cx = min(max(effectiveFocusX * W - cw * 0.5, 0.0), max(0.0, W - cw))

        let availY = max(0.0, H - ch)
        let cy = min(max(clampedY * H - ch * 0.5, 0.0), availY)

        return CrossSpreadCropSpec(
            focusX: effectiveFocusX,
            focusY: clampedY,
            zoom: zoom,
            cropRect: CGRect(x: cx, y: cy, width: cw, height: ch)
        )
    }

    /// Returns false when a photo carries an explicit `.fitWhole` framing override or explicit horizontal focus shift
    /// (`|focusX - 0.5| > 0.02`), causing it to exit cross-spread candidacy so its user framing is respected on a single page.
    public static func isFramingCompatibleWithCrossSpread(
        _ framingOverride: ArtboardPhotoFramingOverride
    ) -> Bool {
        switch framingOverride.mode {
        case .auto:
            return true
        case .fitWhole:
            return false
        case .customFocus:
            return abs(framingOverride.focusX - 0.5) <= crossSpreadHorizontalFocusTolerance
        }
    }

    /// Evaluates whether a wide landscape frame is safe for a seamless 50/50 cross-spread bleed
    /// across Page k (right edge) and Page k+1 (left edge) without slicing any human or pet face
    /// or conflicting with an explicit user `.fitWhole` / horizontal focus override.
    public static func isCrossSpreadSafe(
        frame: SemanticFrame,
        asset: ArtboardAssetMeta?,
        framingOverride: ArtboardPhotoFramingOverride = .auto,
        seamNormalizedX: Double = 0.50,
        faceMargin: Double = 0.06
    ) -> Bool {
        guard isFramingCompatibleWithCrossSpread(framingOverride) else { return false }
        guard frame.aspectRatio >= 1.45 else { return false }
        guard frame.aestheticsScore >= 0.36, frame.sharpnessScore >= 0.28 else { return false }
        let origW = Double(asset?.cgOriginalPixelSize.width ?? 1600)
        let origH = Double(asset?.cgOriginalPixelSize.height ?? 1000)
        guard origW >= 1000.0, origH >= 560.0 else { return false }

        let faces = asset?.faces ?? []
        for face in faces {
            let r = face.normalizedRect
            if Double(r.minX) - faceMargin < seamNormalizedX && Double(r.maxX) + faceMargin > seamNormalizedX {
                return false
            }
        }
        return true
    }

    /// Unified deck builder: returns hydrated cloud/curated deck when present,
    /// otherwise automatically synthesizes the offline native 3–9 page zine deck when eligible photos >= 5.
    public static func buildDeckOutputs(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> [RealPhotoArtboardOutput]? {
        if let curated = buildCuratedDeckOutputs(from: snapshot, assetStore: assetStore, imageProvider: imageProvider),
           !curated.isEmpty
        {
            return curated
        }
        return buildOfflineNativeDeck(
            from: snapshot,
            minimumPhotoCount: offlineDeckMinPhotoCount,
            assetStore: assetStore,
            imageProvider: imageProvider
        )?.pageOutputs
    }

    /// Resolves active editorial page outputs strictly honoring `snapshot.publishMode` and current photo selection:
    /// - `.artboardPoster`: strictly the single active poster (`buildArtboard`) — never pulls unselected pool photos via multi-page deck.
    /// - `.xiaohongshuCarousel`: the active multi-page deck (`buildDeckOutputs`) when available, else single artboard scoped to active carousel frames.
    /// - `.momentsGrid`: strictly scoped to `snapshot.plannedMomentsCells()` so unselected candidate pool photos never leak into PDF/video.
    /// - `.longFormZine`: uses the active eligible zine frames (`buildDeckOutputs` when >= 5, else `buildArtboard`).
    /// Also returns `scopedSnapshot` with out-of-scope frames and stale pre-layouts stripped so downstream secondary plates
    /// (such as Reveal Video alternate frames) can never backfill unselected photos when eligible count <= 4.
    public static func resolvePublishScopedOutputs(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (outputs: [RealPhotoArtboardOutput], isMultiPageDeck: Bool, scopedSnapshot: FolioSnapshot) {
        func collectPhotoTokens(_ nodes: [ArtboardNode]) -> Set<String> {
            var tokens = Set<String>()
            for node in nodes {
                switch node {
                case .photo(let photo): tokens.insert(photo.asset)
                case .group(let group): tokens.formUnion(collectPhotoTokens(group.children))
                default: break
                }
            }
            return tokens
        }

        switch snapshot.publishMode {
        case .artboardPoster:
            guard let single = buildArtboard(
                from: snapshot,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else {
                return ([], false, snapshot)
            }
            var scoped = snapshot
            scoped.curatedArtboardDeck = nil
            let allowedTokens = Set(single.includedTokens)
            if !allowedTokens.isEmpty {
                if let curated = scoped.curatedArtboardDocument,
                   !collectPhotoTokens(curated.nodes).isSubset(of: allowedTokens)
                {
                    scoped.curatedArtboardDocument = nil
                }
                if scoped.curatedArtboardDocument == nil {
                    let filteredFrames = scoped.frames.filter { allowedTokens.contains($0.assetToken) }
                    if !filteredFrames.isEmpty {
                        scoped.frames = filteredFrames
                    }
                    var draft = scoped.resolvedArtboardDraft()
                    draft.selectedTokens = single.includedTokens
                    scoped.artboardDraft = draft
                    if let lockedCover = scoped.userLockedCoverToken, !allowedTokens.contains(lockedCover) {
                        scoped.userLockedCoverToken = nil
                    }
                    if let lockedClosing = scoped.userLockedClosingToken, !allowedTokens.contains(lockedClosing) {
                        scoped.userLockedClosingToken = nil
                    }
                }
            }
            return ([single], false, scoped)

        case .xiaohongshuCarousel:
            if let deck = buildDeckOutputs(
                from: snapshot,
                assetStore: assetStore,
                imageProvider: imageProvider
            ), !deck.isEmpty {
                return (deck, true, snapshot)
            }
            let activeFrames = resolvedCarouselFrames(for: snapshot)
            let allowedTokens = Set(activeFrames.map(\.assetToken))
            var scoped = snapshot
            scoped.curatedArtboardDeck = nil
            if !activeFrames.isEmpty {
                scoped.frames = activeFrames
                scoped.activeCarouselOrder = activeFrames.map(\.assetToken)
                if let curated = scoped.curatedArtboardDocument,
                   !collectPhotoTokens(curated.nodes).isSubset(of: allowedTokens)
                {
                    scoped.curatedArtboardDocument = nil
                }
                if var draft = scoped.artboardDraft, !draft.selectedTokens.isEmpty {
                    draft.selectedTokens = draft.selectedTokens.filter { allowedTokens.contains($0) }
                    scoped.artboardDraft = draft
                }
                if let lockedCover = scoped.userLockedCoverToken, !allowedTokens.contains(lockedCover) {
                    scoped.userLockedCoverToken = nil
                }
                if let lockedClosing = scoped.userLockedClosingToken, !allowedTokens.contains(lockedClosing) {
                    scoped.userLockedClosingToken = nil
                }
            }
            if let single = buildArtboard(
                from: scoped,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) {
                return ([single], false, scoped)
            }
            return ([], false, scoped)

        case .momentsGrid:
            let plannedFrames = snapshot.plannedMomentsCells().map(\.frame)
            guard !plannedFrames.isEmpty else { return ([], false, snapshot) }
            let allowedTokens = Set(plannedFrames.map(\.assetToken))
            var scoped = snapshot
            scoped.frames = plannedFrames
            scoped.activeCarouselOrder = plannedFrames.map(\.assetToken)
            scoped.curatedArtboardDeck = nil
            scoped.curatedArtboardDocument = nil
            if var draft = scoped.artboardDraft, !draft.selectedTokens.isEmpty {
                draft.selectedTokens = draft.selectedTokens.filter { allowedTokens.contains($0) }
                scoped.artboardDraft = draft
            }
            if let lockedCover = scoped.userLockedCoverToken, !allowedTokens.contains(lockedCover) {
                scoped.userLockedCoverToken = nil
            }
            if let lockedClosing = scoped.userLockedClosingToken, !allowedTokens.contains(lockedClosing) {
                scoped.userLockedClosingToken = nil
            }
            if plannedFrames.count >= offlineDeckMinPhotoCount,
               let deck = buildOfflineNativeDeck(
                   from: scoped,
                   minimumPhotoCount: offlineDeckMinPhotoCount,
                   assetStore: assetStore,
                   imageProvider: imageProvider
               )?.pageOutputs,
               !deck.isEmpty
            {
                return (deck, true, scoped)
            }
            if let single = buildArtboard(
                from: scoped,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) {
                return ([single], false, scoped)
            }
            return ([], false, scoped)

        case .longFormZine:
            var scoped = snapshot
            scoped.curatedArtboardDeck = nil
            scoped.curatedArtboardDocument = nil
            if scoped.eligibleFrames.count >= offlineDeckMinPhotoCount,
               let deck = buildOfflineNativeDeck(
                   from: scoped,
                   minimumPhotoCount: offlineDeckMinPhotoCount,
                   assetStore: assetStore,
                   imageProvider: imageProvider
               )?.pageOutputs,
               !deck.isEmpty
            {
                return (deck, true, scoped)
            }
            if let single = buildArtboard(
                from: scoped,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) {
                return ([single], false, scoped)
            }
            return ([], false, scoped)
        }
    }

    /// Strict Display P3 multi-page JPEG exporter supporting both curated and offline native decks.
    /// - `.carouselSplit`: Xiaohongshu / carousel mode — exports every page as an individual 1200×1600 0px split plate.
    /// - `.spreadMerged`: WeChat / chat sharing mode — reuses `buildContactSheetItems` cross-spread pairing to merge
    ///   contiguous left+right spread halves into a single seamless 2400×1600 wide spread image so chats never receive half-cut plates.
    public static func exportStrictDeck1200x1600JPEGs(
        from snapshot: FolioSnapshot,
        shareMode: DeckShareLayoutMode = .carouselSplit,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (fileURLs: [URL], reports: [ArtboardSolverResult])? {
        guard let outputs = buildDeckOutputs(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        ), !outputs.isEmpty else {
            return nil
        }

        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
            .appendingPathComponent("ArtboardDeck-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        var urls: [URL] = []
        var reports: [ArtboardSolverResult] = []

        if shareMode == .spreadMerged {
            let items = buildContactSheetItems(from: outputs)
            urls.reserveCapacity(items.count)
            reports.reserveCapacity(outputs.count)

            for (itemIdx, item) in items.enumerated() {
                if Task.isCancelled || !FolioGPUBackgroundGate.shared.canSubmitMetalWork {
                    try? FileManager.default.removeItem(at: exportDir)
                    return nil
                }
                switch item {
                case .singlePage(let pageIdx, _, _, _):
                    let pageOut = outputs[pageIdx]
                    let pageResult: (url: URL, report: ArtboardSolverResult)? = autoreleasepool {
                        let (cgOpt, report) = render(
                            output: pageOut,
                            scale: 1.0,
                            strict: true,
                            assetStore: assetStore,
                            imageProvider: imageProvider
                        )
                        guard let cg = cgOpt,
                              report.unresolvedViolations.isEmpty,
                              let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.93)
                        else {
                            return nil
                        }
                        let fileURL = exportDir.appendingPathComponent(String(format: "foliozero-zine-%02d.jpg", itemIdx + 1))
                        do {
                            try jpegData.write(to: fileURL, options: [.atomic])
                        } catch {
                            return nil
                        }
                        return (fileURL, report)
                    }
                    guard let pageResult else {
                        try? FileManager.default.removeItem(at: exportDir)
                        return nil
                    }
                    urls.append(pageResult.url)
                    reports.append(pageResult.report)

                case .crossSpreadPair(let leftIdx, let rightIdx, _):
                    let leftOut = outputs[leftIdx]
                    let rightOut = outputs[rightIdx]
                    let spreadResult: (url: URL, leftReport: ArtboardSolverResult, rightReport: ArtboardSolverResult)? = autoreleasepool {
                        let (leftCGOpt, leftReport) = render(
                            output: leftOut,
                            scale: 1.0,
                            strict: true,
                            assetStore: assetStore,
                            imageProvider: imageProvider
                        )
                        let (rightCGOpt, rightReport) = render(
                            output: rightOut,
                            scale: 1.0,
                            strict: true,
                            assetStore: assetStore,
                            imageProvider: imageProvider
                        )
                        guard let leftCG = leftCGOpt,
                              let rightCG = rightCGOpt,
                              leftReport.unresolvedViolations.isEmpty,
                              rightReport.unresolvedViolations.isEmpty,
                              let mergedCG = ArtboardNativeRenderer.shared.composeCrossSpreadImage(
                                  left: leftCG,
                                  right: rightCG,
                                  addSpineShadow: false
                              ),
                              let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: mergedCG, quality: 0.93)
                        else {
                            return nil
                        }
                        let fileURL = exportDir.appendingPathComponent(String(format: "foliozero-zine-%02d-spread.jpg", itemIdx + 1))
                        do {
                            try jpegData.write(to: fileURL, options: [.atomic])
                        } catch {
                            return nil
                        }
                        return (fileURL, leftReport, rightReport)
                    }
                    guard let spreadResult else {
                        try? FileManager.default.removeItem(at: exportDir)
                        return nil
                    }
                    urls.append(spreadResult.url)
                    reports.append(spreadResult.leftReport)
                    reports.append(spreadResult.rightReport)
                }
            }
            return (urls, reports)
        }

        urls.reserveCapacity(outputs.count)
        reports.reserveCapacity(outputs.count)

        for (idx, pageOut) in outputs.enumerated() {
            if Task.isCancelled || !FolioGPUBackgroundGate.shared.canSubmitMetalWork {
                try? FileManager.default.removeItem(at: exportDir)
                return nil
            }
            let pageResult: (url: URL, report: ArtboardSolverResult)? = autoreleasepool {
                let (cgOpt, report) = render(
                    output: pageOut,
                    scale: 1.0,
                    strict: true,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
                guard let cg = cgOpt,
                      report.unresolvedViolations.isEmpty,
                      let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.93)
                else {
                    return nil
                }
                let fileURL = exportDir.appendingPathComponent(String(format: "foliozero-deck-p%02d.jpg", idx + 1))
                do {
                    try jpegData.write(to: fileURL, options: [.atomic])
                } catch {
                    return nil
                }
                return (fileURL, report)
            }
            guard let pageResult else {
                try? FileManager.default.removeItem(at: exportDir)
                return nil
            }
            urls.append(pageResult.url)
            reports.append(pageResult.report)
        }
        return (urls, reports)
    }

    // MARK: - Core Offline Native Multi-Page Deck Synthesizer

    /// Pure on-device 0-Key multi-page editorial zine engine (`5...18` photos -> multi-page editorial deck + final Colophon, 1200×1600 Display P3).
    public static func buildOfflineNativeDeck(
        from snapshot: FolioSnapshot,
        minimumPhotoCount: Int = offlineDeckMinPhotoCount,
        toneVariantOverride: Int? = nil,
        coverLayoutOverride: RealPhotoArtboardLayoutKind? = nil,
        stylePackOverride: FolioStylePack? = nil,
        densityOverride: ArtboardDensity? = nil,
        preferVerticalTitleOverride: Bool? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> OfflineArtboardDeckResult? {
        let allEligible = snapshot.eligibleFrames
        guard allEligible.count >= max(1, minimumPhotoCount) else { return nil }

        // Single source of truth for ordered active deck roster (respecting swaps, order, and locked cover/closing)
        let deckFrames = resolvedActiveDeckFrames(for: snapshot, maxCount: offlineDeckMaxPhotoCount)
        guard deckFrames.count >= max(1, minimumPhotoCount) else { return nil }
        let culledCount = snapshot.culledFrames.count
        let draft = snapshot.resolvedArtboardDraft()
        let detectedScene = detectScene(frames: deckFrames, localMetadata: snapshot.frameLocalMetadata)

        // 1. Build asset metadata once for the entire deck (fast, single pass)
        var allAssets: [String: ArtboardAssetMeta] = [:]
        var pixelWidthByToken: [String: CGFloat] = [:]
        var hashPartByToken: [String: String] = [:]

        for frame in deckFrames {
            let token = frame.assetToken
            let meta = snapshot.frameLocalMetadata[token]
            let pxSize: CGSize = {
                if let customImg = imageProvider?(token) {
                    return CGSize(width: customImg.width, height: customImg.height)
                }
                if let dims = assetStore.pixelDimensions(for: token) {
                    return dims
                }
                let ratio = max(0.35, min(3.0, frame.aspectRatio))
                return ratio >= 1
                    ? CGSize(width: 1600, height: (1600.0 / ratio).rounded())
                    : CGSize(width: (1600.0 * ratio).rounded(), height: 1600)
            }()
            pixelWidthByToken[token] = pxSize.width

            var faceBoxes: [ArtboardFaceBox] = meta?.detectedFaceBoxes ?? []
            if faceBoxes.isEmpty && (meta?.detectedFaceCount ?? 0) > 0 {
                if let cg = imageProvider?(token) ?? assetStore.loadDownsampledCGImage(for: token, tier: .analysis) {
                    faceBoxes = ArtboardConstraintSolver.detectFacesWithVision(cgImage: cg)
                }
            }
            let salient = [
                ArtboardSalientBox(
                    label: "subject",
                    box: [frame.saliencyBox.x, frame.saliencyBox.y, frame.saliencyBox.width, frame.saliencyBox.height]
                ),
            ]
            allAssets[token] = ArtboardAssetMeta(
                file: token,
                pixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                originalPixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                faces: faceBoxes,
                salient: salient,
                observed: Array(frame.semanticTags.prefix(6))
            )
            let cHash = assetStore.contentHash(for: token) ?? token
            let gradeStr = gradeSignature(for: frame, isMono: snapshot.monochromeAssets.contains(token))
            hashPartByToken[token] = "\(token):\(cHash):\(Int(pxSize.width))x\(Int(pxSize.height)):\(gradeStr)"
        }

        // 2. Choose strongest Cover Hero (honoring userLockedCoverToken; automatic cover strictly excludes userLockedClosingToken)
        let heroFrame: SemanticFrame = {
            if let pinned = snapshot.userLockedCoverToken,
               let pinnedFrame = deckFrames.first(where: { $0.assetToken == pinned })
            {
                return pinnedFrame
            }
            let coverCandidates: [SemanticFrame] = {
                if let lockedClosing = snapshot.userLockedClosingToken, deckFrames.count >= 2 {
                    let nonClosing = deckFrames.filter { $0.assetToken != lockedClosing }
                    if !nonClosing.isEmpty { return nonClosing }
                }
                return deckFrames
            }()
            let base = MomentsGridPlanner.selectAutoCover(
                from: coverCandidates,
                localMetadata: snapshot.frameLocalMetadata
            ) ?? coverCandidates[0]
            let heroW = pixelWidthByToken[base.assetToken] ?? 1600
            if heroW < 760, coverCandidates.count >= 2,
               let crisp = coverCandidates
                   .filter({ (pixelWidthByToken[$0.assetToken] ?? 0) >= 1100 })
                   .max(by: {
                       candidateVisualScore($0, meta: snapshot.frameLocalMetadata[$0.assetToken])
                           < candidateVisualScore($1, meta: snapshot.frameLocalMetadata[$1.assetToken])
                   })
            {
                return crisp
            }
            return base
        }()

        // 3. Resolve active Style Pack & P1 Cover paradigm (wires "换个感觉 ↻" & 5 flagship Packs into whole-book restyling!)
        let activeStylePack: FolioStylePack? = stylePackOverride ?? draft.stylePack
        let fingerprint = computeVisualStyleFingerprint(frames: deckFrames, hero: heroFrame)
        let heroChroma = dominantChromaScore(from: heroFrame.dominantPalette)
        let coverLayout: RealPhotoArtboardLayoutKind = {
            if let explicit = coverLayoutOverride {
                return explicit
            }
            if let pack = activeStylePack {
                return pack.primaryLayout
            }
            if draft.layoutKind == .colorField && heroChroma >= 0.16 {
                return .colorField
            }
            if heroChroma >= 0.26 && heroFrame.sceneCategory != .nightScene && (fingerprint % 3 == 0) {
                return .colorField
            }
            return .coverBleed
        }()

        // 4. Lock ONE unified film stock LUT & harmonized color grades across ALL pages in the deck!
        let unifiedFilmStock = recommendedGroupFilmStock(
            frames: deckFrames,
            heroFrame: heroFrame,
            layoutKind: detectedScene.recommendedLayout == .cinemaSequence ? .cinemaSequence : coverLayout,
            stylePack: activeStylePack,
            lutOverride: draft.filmLUTOverride
        )
        let (allGrades, allEdgeClutters) = computeGroupPhotoGrades(
            frames: deckFrames,
            heroFrame: heroFrame,
            layoutKind: coverLayout,
            assets: allAssets,
            snapshot: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider,
            forcedFilmStock: unifiedFilmStock,
            stylePack: activeStylePack,
            lutOverride: draft.filmLUTOverride,
            filmIntensityScale: draft.filmIntensityScale
        )

        // 5. Authentic EXIF date & factual 3-candidate editorial titles (user title always wins)
        let deckAuthenticDate = resolveAuthenticPosterDate(
            frames: deckFrames,
            heroToken: heroFrame.assetToken,
            localMetadata: snapshot.frameLocalMetadata,
            assetStore: assetStore
        )
        let deckSuggestedTitles = generateFactualTitleCandidates(
            frames: deckFrames,
            heroFrame: heroFrame,
            localMetadata: snapshot.frameLocalMetadata,
            authenticDate: deckAuthenticDate,
            detectedScene: detectedScene
        )
        let effectiveDensity = densityOverride ?? draft.resolvedLayoutDensity
        let effectiveVerticalTitle = preferVerticalTitleOverride ?? draft.isVerticalTitlePreferred
        let issueLabel = snapshot.formattedIssueNumber

        let coverTitle: String? = {
            if let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            if draft.hideAutoTitle { return nil }
            if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
                return anchor
            }
            if let signage = defaultAutoHeadline(frames: deckFrames, heroFrame: heroFrame) {
                return signage
            }
            // When user explicitly requests vertical typography ("极简竖排标题"), supply a quiet editorial mark if untitled
            if effectiveVerticalTitle {
                return deckSuggestedTitles.first
            }
            return nil
        }()
        let chapterTitle: String? = {
            guard effectiveVerticalTitle || coverTitle != nil else { return nil }
            return deckSuggestedTitles.first(where: { $0 != coverTitle })
        }()
        let userFootNote: String? = {
            let trimmed = draft.customFootNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }()
        let notesByToken: [String: String] = draft.notesByAssetToken.reduce(into: [:]) { acc, pair in
            let cleaned = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { acc[pair.key] = cleaned }
        }

        // Single-page fast fallback when minimumPhotoCount < 5 and deckFrames.count <= 2
        if deckFrames.count <= 2 {
            var singleSnap = snapshot
            var singleDraft = draft
            singleDraft.selectedTokens = deckFrames.map(\.assetToken)
            singleDraft.layoutKind = coverLayout
            singleDraft.layoutDensity = effectiveDensity
            singleDraft.preferVerticalTitle = effectiveVerticalTitle
            if let toneVariantOverride { singleDraft.toneVariantIndex = toneVariantOverride }
            singleSnap.artboardDraft = singleDraft
            singleSnap.userLockedCoverToken = heroFrame.assetToken
            guard let built = buildArtboard(
                from: singleSnap,
                layoutOverride: coverLayout,
                densityOverride: effectiveDensity,
                preferVerticalTitleOverride: effectiveVerticalTitle,
                ignoreCuratedDocument: true,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else { return nil }
            let deckTitle = coverTitle ?? issueLabel
            let deck = ArtboardDeck(
                id: "\(snapshot.tripId)_native_deck",
                title: deckTitle,
                concept: "离线原生画刊",
                pages: [built.document],
                post: buildOfflineDeckPost(title: deckTitle, pageCount: 1, date: deckAuthenticDate)
            )
            let singleChapters = buildNarrativeChapters(
                frames: deckFrames,
                localMetadata: snapshot.frameLocalMetadata,
                heroToken: heroFrame.assetToken
            )
            return OfflineArtboardDeckResult(
                deck: deck,
                pageOutputs: [built],
                pageLayouts: [coverLayout],
                crossSpreadPlacements: [],
                narrativeChapters: singleChapters,
                unifiedFilmLUT: unifiedFilmStock.lut,
                usedToneName: built.usedToneName,
                eligiblePhotoCount: allEligible.count,
                renderedPhotoCount: built.includedTokens.count,
                culledPhotoCount: culledCount
            )
        }

        // 6. Cluster frames into authentic Time + Scene Narrative Chapters BEFORE selecting Finale & slicing interior pages!
        let narrativeChapters = buildNarrativeChapters(
            frames: deckFrames,
            localMetadata: snapshot.frameLocalMetadata,
            heroToken: heroFrame.assetToken
        )

        // Pick Finale frame (pinned closing always wins; otherwise follow natural chronological & chapter emotional closing!)
        let nonHeroFrames = deckFrames.filter { $0.assetToken != heroFrame.assetToken }

        let pinnedClosingFrame: SemanticFrame? = {
            guard let pinnedClosing = snapshot.userLockedClosingToken,
                  pinnedClosing != heroFrame.assetToken
            else { return nil }
            return nonHeroFrames.first(where: { $0.assetToken == pinnedClosing })
        }()

        let crossSpreadCandidate: SemanticFrame? = {
            guard deckFrames.count >= 5 else { return nil }
            let safeWides = nonHeroFrames.filter {
                $0.assetToken != pinnedClosingFrame?.assetToken
                    && isCrossSpreadSafe(
                        frame: $0,
                        asset: allAssets[$0.assetToken],
                        framingOverride: draft.framingOverride(for: $0.assetToken)
                    )
            }
            return safeWides.max(by: {
                let s0 = $0.aestheticsScore * 0.6 + $0.sharpnessScore * 0.25 + min(0.35, ($0.aspectRatio - 1.40) * 0.4)
                let s1 = $1.aestheticsScore * 0.6 + $1.sharpnessScore * 0.25 + min(0.35, ($1.aspectRatio - 1.40) * 0.4)
                return s0 < s1
            })
        }()

        let finaleFrame: SemanticFrame = {
            if let pinnedClosingFrame {
                return pinnedClosingFrame
            }
            // Prefer closing cleanly within the FINAL narrative chapter's natural time & mood arc!
            if let closingChapter = narrativeChapters.last(where: { ch in
                ch.frames.contains { $0.assetToken != heroFrame.assetToken && $0.assetToken != crossSpreadCandidate?.assetToken }
            }) {
                let chapterCandidates = closingChapter.frames.filter {
                    $0.assetToken != heroFrame.assetToken && $0.assetToken != crossSpreadCandidate?.assetToken
                }
                if chapterCandidates.count == 1 {
                    return chapterCandidates[0]
                }
                // Favor later frames in the final chapter with steady sharpness/aesthetics so closing stays faithful to the arc
                let tailCount = max(1, (chapterCandidates.count + 1) / 2)
                let tail = Array(chapterCandidates.suffix(tailCount))
                return tail.enumerated().max(by: { lhs, rhs in
                    let recency0 = Double(lhs.offset + 1) / Double(max(1, tail.count))
                    let recency1 = Double(rhs.offset + 1) / Double(max(1, tail.count))
                    let s0 = lhs.element.aestheticsScore * 0.46 + lhs.element.sharpnessScore * 0.34 + recency0 * 0.20
                    let s1 = rhs.element.aestheticsScore * 0.46 + rhs.element.sharpnessScore * 0.34 + recency1 * 0.20
                    return s0 < s1
                })?.element ?? chapterCandidates.last!
            }
            let fallback = nonHeroFrames.filter { $0.assetToken != crossSpreadCandidate?.assetToken }
            return fallback.last ?? nonHeroFrames.last!
        }()

        // 7. Derive unified base palette FIRST so interior paradigm selection respects light-paper book harmony!
        let toneVariant: Int = {
            if let explicit = toneVariantOverride { return explicit }
            if let pack = activeStylePack, pack.isDarkBackdrop { return 2 }
            return draft.toneVariantIndex
        }()
        let baseLayoutForPalette: RealPhotoArtboardLayoutKind = {
            if let pack = activeStylePack { return pack.primaryLayout }
            return .magazinePage
        }()
        let unifiedBasePalette = derivePalette(
            from: deckFrames,
            heroFrame: heroFrame,
            toneVariantIndex: toneVariant,
            layoutKind: baseLayoutForPalette
        )

        // Plan chapter-respecting 起承转合 pages (3...9 pages, zero dropped photos, intra-chapter harmony pairing, light-paper unity!)
        let plannedPages = planDeckPages(
            heroFrame: heroFrame,
            coverLayout: coverLayout,
            chapters: narrativeChapters,
            crossSpreadFrame: crossSpreadCandidate,
            finaleFrame: finaleFrame,
            fingerprint: fingerprint,
            basePaperIsLight: !unifiedBasePalette.isDark
        )

        // 8. Pre-flight Vision 2.5D matte once for P1 cover hero across flagship cover layouts (disabled if user overrode hero framing)
        let coverFraming = draft.framingOverride(for: heroFrame.assetToken)
        let supportsDepthCover = (coverLayout == .magazinePage
            || coverLayout == .daylightEditorial
            || coverLayout == .atmosphericPlate
            || coverLayout == .coverBleed)
        let coverMatte: VerifiedHeroMatte = (supportsDepthCover && coverFraming.mode == .auto)
            ? resolveVerifiedHeroMatte(heroFrame: heroFrame, assetStore: assetStore, imageProvider: imageProvider)
            : VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil)
        let emptyMatte = VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil)

        // Decide which single middle page carries the secondary chapter title (max 2 big titles across entire deck!)
        let chapterTitlePageIndex: Int? = {
            guard chapterTitle != nil else { return nil }
            if let idx = plannedPages.indices.first(where: { idx in
                idx > 0 && idx < plannedPages.count - 1
                    && (plannedPages[idx].kind == .crossSpreadRight || plannedPages[idx].layout == .colorField)
            }) {
                return idx
            }
            if let idx = plannedPages.indices.first(where: { idx in
                idx > 0 && idx < plannedPages.count - 1 && plannedPages[idx].layout == .cinemaSequence
            }) {
                return idx
            }
            return nil
        }()

        // 9. Build each page as a standard 1200×1600 ArtboardDocument + RealPhotoArtboardOutput
        let editionDisplayName = (activeStylePack ?? FolioStylePack.inferred(from: coverLayout)).displayName
        let filmDisplayName = unifiedFilmStock.lut.displayName
        let allAuthenticDates: [Date] = deckFrames.compactMap { f in
            if let m = snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp {
                return Date(timeIntervalSince1970: ts)
            }
            return assetStore.authenticCaptureDate(for: f.assetToken)
        }.sorted()

        var pageOutputs: [RealPhotoArtboardOutput] = []
        var pageDocuments: [ArtboardDocument] = []
        var pageLayouts: [RealPhotoArtboardLayoutKind] = []
        var crossPlacements: [CrossSpreadPlacement] = []
        var pendingCrossLeftRect: CGRect? = nil

        for (pageIdx, plan) in plannedPages.enumerated() {
            if plan.kind == .colophon {
                let colophonPalette = unifiedBasePalette
                let resolvedPack = activeStylePack ?? FolioStylePack.inferred(from: coverLayout)
                let colophonDedicationTrimmed: String? = {
                    let t = draft.colophonDedication?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return t.isEmpty ? nil : String(t.prefix(60))
                }()
                let colophonAuthorTrimmed: String? = {
                    let t = draft.colophonAuthor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return t.isEmpty ? nil : String(t.prefix(24))
                }()
                let builtColophon = buildDeckColophonNodes(
                    issueLabel: issueLabel,
                    title: coverTitle,
                    dates: allAuthenticDates,
                    photoCount: deckFrames.count,
                    totalPages: plannedPages.count,
                    editionName: editionDisplayName,
                    filmName: filmDisplayName,
                    footNote: userFootNote,
                    dedication: colophonDedicationTrimmed,
                    author: colophonAuthorTrimmed,
                    stylePack: resolvedPack,
                    paletteSpec: colophonPalette
                )
                let designSystem = buildDesignSystem(for: colophonPalette, layoutKind: .magazinePage)
                let packTag = activeStylePack?.rawValue ?? "auto"
                let docId = "deck_\(snapshot.tripId)_\(packTag)_p\(pageIdx + 1)_colophon_r\(snapshot.projectRevision)_t\(toneVariant)"
                let direction = ArtboardDirection(
                    title: "版权页 · 藏书信物",
                    concept: "独立摄影书活版印刷尾页：刊号、私人献词、摄影署名、真实日期与暗房藏书票铜印",
                    voice: "出版信物",
                    why: "为每本多页刊盖上实体摄影书的最终信物印章",
                    axes: ArtboardDirectionAxes(
                        layout: "colophon",
                        palette: colophonPalette.name,
                        type: "InstrumentSerif 刊号 + 宋刻献词 + 暗房藏书票铜印",
                        material: colophonPalette.materialLabel,
                        density: .airy,
                        voice: "版权页"
                    )
                )
                let doc = ArtboardDocument(
                    id: docId,
                    direction: direction,
                    canvas: ArtboardCanvas(
                        width: canvasWidth,
                        height: canvasHeight,
                        publishMode: .carousel34,
                        background: "paper",
                        safeInset: 44
                    ),
                    designSystem: designSystem,
                    nodes: builtColophon.nodes
                )
                let rawSig = [
                    docId,
                    issueLabel,
                    coverTitle ?? "",
                    editionDisplayName,
                    filmDisplayName,
                    userFootNote ?? "",
                    colophonDedicationTrimmed ?? "",
                    colophonAuthorTrimmed ?? "",
                    resolvedPack.rawValue,
                    "\(deckFrames.count)",
                    "\(plannedPages.count)",
                    allAuthenticDates.first.map(formatAuthenticDate) ?? "",
                    allAuthenticDates.last.map(formatAuthenticDate) ?? "",
                    colophonPalette.name,
                ].joined(separator: "||")
                let sigDigest = SHA256.hash(data: Data(rawSig.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
                let cacheKey = ArtboardRenderCacheKey(
                    projectId: snapshot.tripId,
                    projectRevision: snapshot.projectRevision,
                    documentId: docId,
                    scale: 1.0,
                    contentSignature: sigDigest
                )
                let out = RealPhotoArtboardOutput(
                    document: doc,
                    assets: [:],
                    layoutKind: .thisMoment,
                    includedTokens: [],
                    heroToken: "",
                    photoNodeTokenMap: [:],
                    textNodeBindingMap: builtColophon.textMap,
                    cacheKey: cacheKey,
                    usesAuthenticDate: !allAuthenticDates.isEmpty,
                    usedToneName: colophonPalette.name,
                    detectedScene: detectedScene,
                    bindContext: .empty,
                    isDirectorCurated: false,
                    suggestedTitles: [],
                    crossSpreadRole: nil
                )
                pageOutputs.append(out)
                pageDocuments.append(doc)
                pageLayouts.append(.thisMoment)
                continue
            }

            let pageFrames = plan.frames
            let pageHero = pageFrames[0]
            let pageAssets = Dictionary(uniqueKeysWithValues: pageFrames.compactMap { f in
                allAssets[f.assetToken].map { (f.assetToken, $0) }
            })
            let pageDate = resolveAuthenticPosterDate(
                frames: pageFrames,
                heroToken: pageHero.assetToken,
                localMetadata: snapshot.frameLocalMetadata,
                assetStore: assetStore
            ) ?? (plan.kind == .cover || plan.kind == .finale ? deckAuthenticDate : nil)

            let pageTitle: String? = {
                switch plan.kind {
                case .cover: return coverTitle
                case .finale, .colophon: return nil
                default:
                    guard pageIdx == chapterTitlePageIndex else { return nil }
                    // Strictly derive interior chapter headline from THIS page's actual frames & sceneDomain!
                    // Eliminates cross-chapter mismatches like stamping "慢饮。" onto a Kyoto alley street page.
                    return resolveInteriorPageChapterTitle(
                        pageFrames: pageFrames,
                        chapterDomain: plan.chapterDomain,
                        coverTitle: coverTitle
                    )
                }
            }()

            // S1-04: If an interior colorField page has NO headline, cleanly degrade to magazinePage so we NEVER render a 33% blank dead red block!
            // S1-05: In light-paper books (warmCotton / daylightPress), forbid daytime frames from abruptly flipping to pitch-black cinemaSequence.
            let isPagePureNight = !pageFrames.isEmpty && pageFrames.allSatisfy { isGenuinelyNightLightFrame($0) }
            let effectivePlanLayout: RealPhotoArtboardLayoutKind = {
                if plan.kind == .interior && plan.layout == .colorField && pageTitle == nil {
                    return .magazinePage
                }
                if plan.kind == .interior && plan.layout == .cinemaSequence && !unifiedBasePalette.isDark && !isPagePureNight {
                    return pageFrames.count >= 2 ? .typologyGrid : .magazinePage
                }
                return plan.layout
            }()

            // Cohesive deck palette: preserve unified paper/ink/colorField pigment across pages;
            // light-paper editions keep unified paper stock for daytime pages instead of jolting to pure black.
            let pagePalette = deriveCohesiveDeckPagePalette(
                basePalette: unifiedBasePalette,
                deckFrames: deckFrames,
                deckHero: heroFrame,
                toneVariant: toneVariant,
                pageLayout: effectivePlanLayout,
                isPagePureNight: isPagePureNight
            )

            // S1-05: Unique progressive page/chapter header (`02/07 · 街景`, `04/07 · 街景`) prevents duplicate `02 · 街景` numbers!
            let pageIssueLabel: String = {
                switch plan.kind {
                case .cover:
                    return issueLabel
                default:
                    let pageCounter = String(format: "%02d/%02d", pageIdx + 1, plannedPages.count)
                    if let topic = plan.chapterDomain.shortTopicWord, !topic.isEmpty {
                        return "\(pageCounter) · \(topic)"
                    }
                    return pageCounter
                }
            }()

            let pageFoot: String? = (plan.kind == .cover || plan.kind == .finale) ? userFootNote : nil

            let ctx = LayoutBuildContext(
                frames: pageFrames,
                heroFrame: pageHero,
                assets: pageAssets,
                snapshot: snapshot,
                paletteSpec: pagePalette,
                gradesByToken: allGrades,
                edgeClutterByToken: allEdgeClutters,
                activeTitle: pageTitle,
                userFootNote: pageFoot,
                authenticDate: pageDate,
                notesByToken: notesByToken,
                heroMatte: plan.kind == .cover ? coverMatte : emptyMatte,
                layoutDensity: effectiveDensity,
                preferVerticalTitle: effectiveVerticalTitle,
                issueLabel: pageIssueLabel,
                deckTotalPhotoCount: plan.kind == .cover ? deckFrames.count : nil,
                deckTotalPageCount: plan.kind == .cover ? plannedPages.count : nil,
                hideAutoTitle: draft.hideAutoTitle,
                isCoverPage: plan.kind == .cover
            )

            let built: BuiltLayout
            let direction: ArtboardDirection

            switch plan.kind {
            case .colophon:
                continue
            case .cover:
                switch plan.layout {
                case .colorField:
                    built = buildColorFieldNodes(ctx)
                    direction = ArtboardDirection(
                        title: "封面 · 期色对撞",
                        concept: "多页画刊首封：提取当期主色场与破格主视觉",
                        voice: "独立出版",
                        why: "以当期主色场定下整本画刊视觉基调",
                        axes: ArtboardDirectionAxes(
                            layout: plan.layout.rawValue,
                            palette: pagePalette.name,
                            type: "细宋标题 + 显影铜编目",
                            material: pagePalette.materialLabel,
                            density: effectiveDensity,
                            voice: "画刊首封"
                        )
                    )
                case .atmosphericPlate:
                    built = buildAtmosphericPlateNodes(ctx)
                    direction = ArtboardDirection(
                        title: "封面 · 暗房黑刊",
                        concept: "多页画刊首封：低饱和深炭雾面相纸与无框显影铜编目",
                        voice: "暗房黑刊",
                        why: "以深炭雾面相纸与真实 EXIF 铭牌立住暗房质感",
                        axes: ArtboardDirectionAxes(
                            layout: plan.layout.rawValue,
                            palette: pagePalette.name,
                            type: "细宋标题 + 显影铜编目",
                            material: "深炭雾面相纸",
                            density: effectiveDensity,
                            voice: "画刊首封"
                        )
                    )
                case .cinemaSequence:
                    built = buildCinemaSequenceNodes(ctx)
                    direction = ArtboardDirection(
                        title: "封面 · 银盐宽幅",
                        concept: "多页画刊首封：2.35:1 齐边宽银幕与电影字幕条",
                        voice: "银盐宽幅",
                        why: "以 2.35:1 齐边宽银幕构图定下浓郁电影基调",
                        axes: ArtboardDirectionAxes(
                            layout: plan.layout.rawValue,
                            palette: pagePalette.name,
                            type: "银盐宽幅 + 电影中英字幕",
                            material: pagePalette.materialLabel,
                            density: effectiveDensity,
                            voice: "画刊首封"
                        )
                    )
                case .magazinePage:
                    built = buildMagazinePageNodes(ctx)
                    direction = ArtboardDirection(
                        title: "封面 · 素棉日刊",
                        concept: "多页画刊首封：暖棉纸压纹肌理与克制呼吸留白",
                        voice: "素棉日刊",
                        why: "以暖棉压纹纸与清透显影开启轻盈翻页节奏",
                        axes: ArtboardDirectionAxes(
                            layout: plan.layout.rawValue,
                            palette: pagePalette.name,
                            type: "细宋标题 + 显影铜编目",
                            material: pagePalette.materialLabel,
                            density: effectiveDensity,
                            voice: "画刊首封"
                        )
                    )
                case .daylightEditorial:
                    built = buildDaylightEditorialNodes(ctx)
                    direction = ArtboardDirection(
                        title: "封面 · 日光画报",
                        concept: "多页画刊首封：白瓷画报纸留白与清透日光显影",
                        voice: "日光画报",
                        why: "以白瓷画报纸、顶部双栏刊眉与极细分割线开启清透明亮翻页节奏",
                        axes: ArtboardDirectionAxes(
                            layout: plan.layout.rawValue,
                            palette: pagePalette.name,
                            type: "现代衬线标题 + 极细编目线",
                            material: pagePalette.materialLabel,
                            density: effectiveDensity,
                            voice: "画刊首封"
                        )
                    )
                default:
                    built = buildCoverBleedNodes(ctx)
                    direction = ArtboardDirection(
                        title: "封面 · 零印画刊",
                        concept: "多页画刊首封：大画幅主视觉与无框编目边注",
                        voice: "零印出版",
                        why: "以大画幅主图建立首封视觉重心，开启整本翻页节奏",
                        axes: ArtboardDirectionAxes(
                            layout: plan.layout.rawValue,
                            palette: pagePalette.name,
                            type: "细宋标题 + 显影铜编目",
                            material: pagePalette.materialLabel,
                            density: effectiveDensity,
                            voice: "画刊首封"
                        )
                    )
                }

            case .crossSpreadLeft:
                let spreadFraming = draft.framingOverride(for: pageHero.assetToken)
                let spreadHasVerticalPan = spreadFraming.mode == .customFocus && abs(spreadFraming.focusY - 0.5) > 0.005
                let spreadGeom = computeCrossSpreadGeometry(
                    frame: pageHero,
                    asset: pageAssets[pageHero.assetToken],
                    hasVerticalPan: spreadHasVerticalPan
                )
                pendingCrossLeftRect = spreadGeom.leftRect
                built = buildCrossSpreadLeftNodes(ctx: ctx, spreadRect: spreadGeom.leftRect, pageNumber: pageIdx + 1, totalPages: plannedPages.count)
                direction = ArtboardDirection(
                    title: "跨页拉页 · 左",
                    concept: "宽幅横图无缝跨页右缘出血，与下一页构成连续长卷",
                    voice: "画册拉页",
                    why: "高分宽幅图安全避让人脸中缝，直通右缘与下一页无缝衔接",
                    axes: ArtboardDirectionAxes(
                        layout: plan.layout.rawValue,
                        palette: pagePalette.name,
                        type: "留白呼吸 + 极细页码微注",
                        material: pagePalette.materialLabel,
                        density: .airy,
                        voice: "跨页长卷"
                    )
                )

            case .crossSpreadRight:
                let spreadFraming = draft.framingOverride(for: pageHero.assetToken)
                let spreadHasVerticalPan = spreadFraming.mode == .customFocus && abs(spreadFraming.focusY - 0.5) > 0.005
                let spreadGeom = computeCrossSpreadGeometry(
                    frame: pageHero,
                    asset: pageAssets[pageHero.assetToken],
                    hasVerticalPan: spreadHasVerticalPan
                )
                let leftRect = pendingCrossLeftRect ?? spreadGeom.leftRect
                built = buildCrossSpreadRightNodes(
                    ctx: ctx,
                    spreadRect: spreadGeom.rightRect,
                    useColorFieldWing: plan.layout == .colorField,
                    pageNumber: pageIdx + 1,
                    totalPages: plannedPages.count
                )
                crossPlacements.append(CrossSpreadPlacement(
                    leftPageIndex: max(0, pageIdx - 1),
                    rightPageIndex: pageIdx,
                    assetToken: pageHero.assetToken,
                    seamNormalizedX: 0.50,
                    spreadRectLeft: leftRect,
                    spreadRectRight: spreadGeom.rightRect
                ))
                pendingCrossLeftRect = nil
                direction = ArtboardDirection(
                    title: "跨页拉页 · 右",
                    concept: "宽幅横图无缝承接左缘，右侧色场/留白收束章节",
                    voice: "画册拉页",
                    why: "与前页同高同胶片无缝对接，形成小红书丝滑跨页滑图体验",
                    axes: ArtboardDirectionAxes(
                        layout: plan.layout.rawValue,
                        palette: pagePalette.name,
                        type: "竖排章节字 + 等宽微注",
                        material: pagePalette.materialLabel,
                        density: .balanced,
                        voice: "跨页长卷"
                    )
                )

            case .finale:
                var finaleBuilt = buildDeckFinaleNodes(ctx: ctx, deckDate: deckAuthenticDate)
                let finaleHasFolio = finaleBuilt.nodes.contains { node in
                    if case .text(let t) = node, let id = t.id {
                        return id.contains("::folio")
                    }
                    return false
                }
                if !finaleHasFolio {
                    var augmented = finaleBuilt.nodes
                    augmented.append(.text(ArtboardTextNode(
                        id: "finale::folio",
                        role: .label,
                        x: canvasWidth - 136,
                        y: 1536,
                        w: 72,
                        h: 22,
                        text: String(format: "%02d", pageIdx + 1),
                        style: "micro11",
                        fill: "muted",
                        align: .end,
                        vAlign: .middle,
                        maxLines: 1
                    )))
                    finaleBuilt = BuiltLayout(
                        nodes: augmented,
                        photoMap: finaleBuilt.photoMap,
                        textMap: finaleBuilt.textMap
                    )
                }
                built = finaleBuilt
                direction = ArtboardDirection(
                    title: "封底 · 极简收束",
                    concept: "美术馆白墙居中留白小图与真实拍摄时段收尾",
                    voice: "静谧收束",
                    why: "以克制白墙小图和真实日期/时段为整本画刊画上句点",
                    axes: ArtboardDirectionAxes(
                        layout: plan.layout.rawValue,
                        palette: pagePalette.name,
                        type: "极细 12pt 时间微注",
                        material: pagePalette.materialLabel,
                        density: .airy,
                        voice: "画刊尾页"
                    )
                )

            case .interior:
                var interiorBuilt: BuiltLayout
                switch effectivePlanLayout {
                case .magazinePage:
                    interiorBuilt = buildMagazinePageNodes(ctx)
                case .atmosphericPlate:
                    interiorBuilt = buildAtmosphericPlateNodes(ctx)
                case .typologyGrid:
                    interiorBuilt = buildTypologyGridNodes(ctx)
                case .cinemaSequence:
                    interiorBuilt = buildCinemaSequenceNodes(ctx)
                case .colorField:
                    interiorBuilt = buildColorFieldNodes(ctx)
                default:
                    interiorBuilt = buildMagazinePageNodes(ctx)
                }
                // S2-03: Ensure untitled interior pages (e.g. typologyGrid / pure-photo spreads) still carry a quiet bottom-right folio number
                // so the entire book maintains continuous editorial cadence without orphan blank headers.
                let hasPageNumberNode = interiorBuilt.nodes.contains { node in
                    if case .text(let t) = node, let id = t.id {
                        return id.contains("::folio") || id.contains("::issue") || id.contains("_lockup::issue") || id.contains("::header_left")
                    }
                    return false
                }
                if !hasPageNumberNode {
                    var augmentedNodes = interiorBuilt.nodes
                    augmentedNodes.append(.text(ArtboardTextNode(
                        id: "interior::folio",
                        role: .label,
                        x: canvasWidth - 136,
                        y: 1536,
                        w: 72,
                        h: 22,
                        text: String(format: "%02d", pageIdx + 1),
                        style: "micro11",
                        fill: "muted",
                        align: .end,
                        vAlign: .middle,
                        maxLines: 1
                    )))
                    interiorBuilt = BuiltLayout(
                        nodes: augmentedNodes,
                        photoMap: interiorBuilt.photoMap,
                        textMap: interiorBuilt.textMap
                    )
                }
                built = interiorBuilt
                let pageDensity: ArtboardDensity = {
                    switch effectivePlanLayout {
                    case .magazinePage: return .airy
                    case .typologyGrid: return .dense
                    default: return .balanced
                    }
                }()
                direction = ArtboardDirection(
                    title: "第 \(pageIdx + 1) 页 · \(effectivePlanLayout.displayTitle)",
                    concept: "起承转合内页 · \(plan.layout.displayTitle)",
                    voice: "独立画刊",
                    why: "与相邻页保持不同范式与密度，整本锁定同一卷胶片影调",
                    axes: ArtboardDirectionAxes(
                        layout: plan.layout.rawValue,
                        palette: pagePalette.name,
                        type: "粗宋标题 + 11pt 微注",
                        material: pagePalette.materialLabel,
                        density: pageDensity,
                        voice: "画刊内页"
                    )
                )
            }

            let designSystem = buildDesignSystem(for: pagePalette, layoutKind: plan.layout)
            let packTag = activeStylePack?.rawValue ?? "auto"
            let docId = "deck_\(snapshot.tripId)_\(packTag)_p\(pageIdx + 1)_\(plan.layout.rawValue)_r\(snapshot.projectRevision)_t\(toneVariant)"
            let doc = ArtboardDocument(
                id: docId,
                direction: direction,
                canvas: ArtboardCanvas(
                    width: canvasWidth,
                    height: canvasHeight,
                    publishMode: .carousel34,
                    background: "paper",
                    safeInset: 44
                ),
                designSystem: designSystem,
                nodes: built.nodes
            )

            let pageHashParts = pageFrames.compactMap { hashPartByToken[$0.assetToken] }
            let rawSig = (pageHashParts + [
                docId,
                draft.draftSignature,
                "cover=\(snapshot.userLockedCoverToken ?? "")",
                "closing=\(snapshot.userLockedClosingToken ?? "")",
                "lut=\(unifiedFilmStock.lut.rawValue)",
                pageTitle ?? "",
                pagePalette.name,
            ]).joined(separator: "||")
            let sigDigest = SHA256.hash(data: Data(rawSig.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
            let cacheKey = ArtboardRenderCacheKey(
                projectId: snapshot.tripId,
                projectRevision: snapshot.projectRevision,
                documentId: docId,
                scale: 1.0,
                contentSignature: sigDigest
            )

            let spreadRole: CrossSpreadPageRole? = {
                switch plan.kind {
                case .crossSpreadLeft: return .left(assetToken: pageHero.assetToken)
                case .crossSpreadRight: return .right(assetToken: pageHero.assetToken)
                default: return nil
                }
            }()

            let out = RealPhotoArtboardOutput(
                document: doc,
                assets: pageAssets,
                layoutKind: plan.layout,
                includedTokens: pageFrames.map(\.assetToken),
                heroToken: pageHero.assetToken,
                photoNodeTokenMap: built.photoMap,
                textNodeBindingMap: built.textMap,
                cacheKey: cacheKey,
                usesAuthenticDate: pageDate != nil,
                usedToneName: pagePalette.name,
                detectedScene: detectedScene,
                bindContext: .empty,
                isDirectorCurated: false,
                suggestedTitles: pageIdx == 0 ? deckSuggestedTitles : [],
                crossSpreadRole: spreadRole
            )
            pageOutputs.append(out)
            pageDocuments.append(doc)
            pageLayouts.append(plan.layout)
        }

        let deckTitle = coverTitle ?? deckSuggestedTitles.first ?? fzL("deck.default_title")
        let deck = ArtboardDeck(
            id: "\(snapshot.tripId)_offline_native_deck_r\(snapshot.projectRevision)",
            title: deckTitle,
            concept: "离线原生 \(pageDocuments.count) 页画刊 · \(unifiedFilmStock.lut.rawValue)",
            pages: pageDocuments,
            post: buildOfflineDeckPost(title: deckTitle, pageCount: pageDocuments.count, date: deckAuthenticDate)
        )

        let uniqueRendered = Set(pageOutputs.flatMap(\.includedTokens))
        return OfflineArtboardDeckResult(
            deck: deck,
            pageOutputs: pageOutputs,
            pageLayouts: pageLayouts,
            crossSpreadPlacements: crossPlacements,
            narrativeChapters: narrativeChapters,
            unifiedFilmLUT: unifiedFilmStock.lut,
            usedToneName: unifiedBasePalette.name,
            eligiblePhotoCount: allEligible.count,
            renderedPhotoCount: uniqueRendered.count,
            culledPhotoCount: culledCount
        )
    }

    // MARK: - Authentic Time + Scene Narrative Chapter Clustering

    private static let narrativeDiningTokens: Set<String> = [
        "food", "dish", "meal", "cuisine", "plate", "bowl", "meat", "steak", "beef", "pork",
        "chicken", "seafood", "fish", "sushi", "ramen", "noodle", "soup", "hotpot", "hot_pot",
        "barbecue", "grill", "skewer", "roast", "fries", "french_fries", "potato", "mashed_potato",
        "vegetable", "broccoli", "spinach", "salad", "pizza", "burger", "sandwich", "pasta", "rice",
        "bread", "pastry", "bakery", "dessert", "cake", "ice_cream", "coffee", "latte", "espresso",
        "cappuccino", "tea", "matcha", "drink", "beverage", "wine", "beer", "cocktail", "cup", "mug",
        "tableware", "utensil", "fork", "knife", "spoon", "chopsticks", "condiment", "sauce", "dip",
        "prepared_food", "fast_food", "snack", "baked_goods", "breakfast", "lunch", "dinner",
    ]

    private static let narrativeOutdoorContextTokens: Set<String> = [
        "outdoor", "exterior", "sky", "blue_sky", "cloud", "clouds", "tree", "trees", "foliage",
        "street", "road", "sidewalk", "alley", "plaza", "park", "garden", "beach", "ocean", "sea",
        "sunlight", "daytime", "pavement", "asphalt",
    ]

    private static let narrativeOutdoorStreetTokens: Set<String> = [
        "street", "road", "sidewalk", "alley", "avenue", "crosswalk", "traffic", "traffic_light",
        "car", "automobile", "vehicle", "truck", "bus", "tram", "train", "bicycle", "motorcycle",
        "motorsport", "race_car", "rally", "building", "architecture", "facade", "skyscraper",
        "tower", "bridge", "plaza", "square", "city", "urban", "town", "downtown", "signage",
        "sign", "billboard", "storefront", "awning", "fence", "pavement", "asphalt", "parking",
        "tent", "canopy", "pedestrian", "exterior",
    ]

    private static let narrativeOutdoorNatureTokens: Set<String> = [
        "ocean", "sea", "beach", "seashore", "coast", "shore", "wave", "lake", "river", "pond",
        "waterfall", "mountain", "hill", "valley", "cliff", "forest", "woods", "meadow", "grass",
        "lawn", "park", "garden", "flower", "blossom", "sunset", "sunrise", "horizon", "island",
        "harbor", "boat", "canoe", "surf", "sand",
    ]

    private static let narrativeIndoorTokens: Set<String> = [
        "indoor", "interior", "room", "dining_room", "living_room", "bedroom", "kitchen",
        "hallway", "lobby", "museum", "gallery", "exhibition", "auditorium", "theater",
        "library", "bookstore", "office", "classroom", "shop", "store", "ceiling", "staircase",
    ]

    /// Classifies a single frame into an honest coarse narrative domain using Vision taxonomy + lighting + real EXIF time.
    public static func classifyNarrativeSceneDomain(
        for frame: SemanticFrame,
        metadata: FrameLocalMetadata?
    ) -> NarrativeSceneDomain {
        let captureDate: Date? = (metadata?.hasReliableCaptureTime == true) ? metadata?.capturedDate : nil
        let exifHour: Int? = captureDate.map { Calendar(identifier: .gregorian).component(.hour, from: $0) }
        let isReliableDaytime = exifHour.map { $0 >= 7 && $0 < 18 } ?? false
        let isReliableNight = exifHour.map { $0 >= 20 || $0 < 5 } ?? false

        // Weighted tag table (prefers real confidence scores from VNClassifyImageRequest when present)
        var tagWeights: [String: Double] = [:]
        if let classified = metadata?.classifiedTags, !classified.isEmpty {
            for t in classified where t.confidence >= 0.15 {
                let id = t.identifier.lowercased().replacingOccurrences(of: " ", with: "_")
                tagWeights[id] = max(tagWeights[id] ?? 0, t.confidence)
            }
        }
        for rawTag in frame.semanticTags {
            let id = rawTag.lowercased().replacingOccurrences(of: " ", with: "_")
            tagWeights[id] = max(tagWeights[id] ?? 0, 0.55)
        }

        func score(for vocab: Set<String>) -> Double {
            var sum = 0.0
            for (tag, conf) in tagWeights {
                let parts = tag.split(separator: "_").map(String.init)
                if vocab.contains(tag) || parts.contains(where: { vocab.contains($0) }) {
                    sum += conf
                }
            }
            return sum
        }

        let diningScore = score(for: narrativeDiningTokens)
        let outdoorContextScore = score(for: narrativeOutdoorContextTokens)
        let streetScore = score(for: narrativeOutdoorStreetTokens)
        let natureScore = score(for: narrativeOutdoorNatureTokens)
        let indoorScore = score(for: narrativeIndoorTokens)

        let hasPetBox = (metadata?.detectedFaceBoxes ?? []).contains { $0.kind == .pet }
        let isCrowd = (metadata?.peopleCountBucket == .crowd) || ((metadata?.detectedFaceCount ?? 0) >= 5)
        if (hasPetBox || frame.containsPet == true) && !isCrowd && diningScore < 0.70 {
            return .pet
        }

        // True night scenes: never misclassify daytime EXIF or bright sunlit scenes as night.
        let isGenuineNight = !isReliableDaytime
            && (isGenuinelyNightLightFrame(frame) || (isReliableNight && frame.sceneCategory == .nightScene))
        if isGenuineNight {
            // Night dinner close-ups still stay cleanly separated as `.dining` (with "夜晚" timePart!)
            if diningScore >= 0.65 && diningScore > streetScore * 1.4 {
                return .dining
            }
            return .nightUrban
        }

        // Dining / food close-ups vs outdoor streets/plazas (outdoor cafe tables with sky/trees/pavement stay outdoor!)
        let isClearlyOutdoorScene = (outdoorContextScore >= 0.55 && diningScore < outdoorContextScore * 1.35)
        if !isClearlyOutdoorScene && diningScore >= 0.45 && diningScore >= streetScore * 1.10 {
            return .dining
        }

        // Primary portrait
        if (frame.containsPortrait == true || frame.sceneCategory == .portrait) && diningScore < 0.80 {
            return .portrait
        }

        // Outdoor nature vs outdoor street
        if natureScore >= 0.55 && natureScore > streetScore * 1.15 {
            return .outdoorNature
        }
        if streetScore >= 0.40 && streetScore >= indoorScore {
            return .outdoorStreet
        }

        // Non-dining indoor spaces (blocked when clear outdoor sky/trees/street context dominates)
        if outdoorContextScore < 0.40 && (frame.sceneCategory == .indoor || indoorScore >= 0.45) {
            return .indoor
        }

        if natureScore >= 0.35 || frame.sceneCategory == .goldenHour {
            return .outdoorNature
        }
        if streetScore >= 0.25 || outdoorContextScore >= 0.45 {
            return .outdoorStreet
        }
        return .general
    }

    private static func honestTimePart(for date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<9: return fzL("time.dawn")
        case 9..<12: return fzL("time.morning")
        case 12..<14: return fzL("time.noon")
        case 14..<17: return fzL("time.afternoon")
        case 17..<20: return fzL("time.dusk")
        default: return fzL("time.night")
        }
    }

    /// Clusters deck frames into authentic narrative chapters using real EXIF capture time gaps (>2h / cross-day / day-to-night)
    /// AND visual scene domains, so incompatible scenes (e.g. daytime street vs close-up food) never mash onto one page.
    public static func buildNarrativeChapters(
        frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata],
        heroToken: String? = nil,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> [DeckNarrativeChapter] {
        guard !frames.isEmpty else { return [] }

        struct TaggedItem {
            let frame: SemanticFrame
            let originalIndex: Int
            let date: Date?
            let domain: NarrativeSceneDomain
        }

        let tagged: [TaggedItem] = frames.enumerated().map { idx, frame in
            let meta = localMetadata[frame.assetToken]
            let date: Date? = (meta?.hasReliableCaptureTime == true) ? meta?.capturedDate : nil
            let domain = classifyNarrativeSceneDomain(for: frame, metadata: meta)
            return TaggedItem(frame: frame, originalIndex: idx, date: date, domain: domain)
        }

        // Step A: Real EXIF time segmentation (NEVER fabricates timestamps!)
        let timedItems = tagged.filter { $0.date != nil }.sorted { lhs, rhs in
            if lhs.date! != rhs.date! { return lhs.date! < rhs.date! }
            return lhs.originalIndex < rhs.originalIndex
        }
        let untimedItems = tagged.filter { $0.date == nil }

        struct TimeSegment {
            let items: [TaggedItem]
            let hasReliableTime: Bool
        }

        var timeSegments: [TimeSegment] = []
        if !timedItems.isEmpty {
            var current: [TaggedItem] = [timedItems[0]]
            for item in timedItems.dropFirst() {
                let prev = current.last!
                let prevDate = prev.date!
                let currDate = item.date!
                let gap = currDate.timeIntervalSince(prevDate)
                let sameDay = calendar.isDate(prevDate, inSameDayAs: currDate)
                let prevHour = calendar.component(.hour, from: prevDate)
                let currHour = calendar.component(.hour, from: currDate)
                let crossedDayToNight = (prevHour < 17 && currHour >= 19 && gap >= 45 * 60)
                let crossedMorningToAfternoon = (prevHour < 12 && currHour >= 14 && gap >= 90 * 60)
                if !sameDay || gap > 2 * 3600 || crossedDayToNight || crossedMorningToAfternoon {
                    timeSegments.append(TimeSegment(items: current, hasReliableTime: true))
                    current = [item]
                } else {
                    current.append(item)
                }
            }
            timeSegments.append(TimeSegment(items: current, hasReliableTime: true))
        }
        if !untimedItems.isEmpty {
            timeSegments.append(TimeSegment(items: untimedItems, hasReliableTime: false))
        }

        // Step B: Scene domain clustering inside each time segment
        struct RawChapter {
            let items: [TaggedItem]
            let domain: NarrativeSceneDomain
            let hasReliableTime: Bool
        }

        var rawChapters: [RawChapter] = []
        for seg in timeSegments {
            let distinctConcreteDomains = Set(seg.items.map(\.domain).filter { $0 != .general })
            if distinctConcreteDomains.count <= 1 {
                let dom = distinctConcreteDomains.first ?? .general
                rawChapters.append(RawChapter(items: seg.items, domain: dom, hasReliableTime: seg.hasReliableTime))
                continue
            }

            // Group concrete domains; attach any `.general` items to their closest neighbor's concrete domain
            var byDomain: [NarrativeSceneDomain: [TaggedItem]] = [:]
            for item in seg.items where item.domain != .general {
                byDomain[item.domain, default: []].append(item)
            }
            for item in seg.items where item.domain == .general {
                let nearest = seg.items
                    .filter { $0.domain != .general }
                    .min(by: { abs($0.originalIndex - item.originalIndex) < abs($1.originalIndex - item.originalIndex) })
                let targetDom = nearest?.domain ?? distinctConcreteDomains.first!
                byDomain[targetDom, default: []].append(item)
            }

            // Order scene clusters naturally:
            // - Timed segments: earliest capture timestamp first (pure chronological 起承转合!)
            // - Untimed segments: pinned/selected Hero's domain opens Chapter 1, remaining follow natural narrative arc
            var orderedDomains = Array(byDomain.keys)
            if seg.hasReliableTime {
                orderedDomains.sort { d0, d1 in
                    let t0 = byDomain[d0]?.compactMap(\.date).min() ?? .distantFuture
                    let t1 = byDomain[d1]?.compactMap(\.date).min() ?? .distantFuture
                    if t0 != t1 { return t0 < t1 }
                    return d0.narrativeOrderRank < d1.narrativeOrderRank
                }
            } else {
                let heroDomain: NarrativeSceneDomain? = heroToken.flatMap { tok in
                    seg.items.first(where: { $0.frame.assetToken == tok })?.domain
                }
                orderedDomains.sort { d0, d1 in
                    if let hd = heroDomain, hd != .general {
                        if d0 == hd && d1 != hd { return true }
                        if d1 == hd && d0 != hd { return false }
                    }
                    return d0.narrativeOrderRank < d1.narrativeOrderRank
                }
            }

            for dom in orderedDomains {
                guard let group = byDomain[dom], !group.isEmpty else { continue }
                let sortedGroup: [TaggedItem]
                if seg.hasReliableTime {
                    sortedGroup = group.sorted { lhs, rhs in
                        if let d0 = lhs.date, let d1 = rhs.date, d0 != d1 { return d0 < d1 }
                        return lhs.originalIndex < rhs.originalIndex
                    }
                } else {
                    sortedGroup = group.sorted { $0.originalIndex < $1.originalIndex }
                }
                rawChapters.append(RawChapter(items: sortedGroup, domain: dom, hasReliableTime: seg.hasReliableTime))
            }
        }

        // Step C: Build honest, restrained chapter badge titles (zero night mislabeling, zero filler)
        let total = rawChapters.count
        return rawChapters.enumerated().map { idx, raw in
            let ord = String(format: "%02d", idx + 1)
            let dates = raw.items.compactMap(\.date).sorted()
            let timePart: String? = {
                guard raw.hasReliableTime, !dates.isEmpty else { return nil }
                let medianDate = dates[dates.count / 2]
                return honestTimePart(for: medianDate, calendar: calendar)
            }()
            let isDaytimePart = (timePart == fzL("time.dawn") || timePart == fzL("time.morning") || timePart == fzL("time.noon") || timePart == fzL("time.afternoon"))

            var effectiveDomain = raw.domain
            if effectiveDomain == .nightUrban {
                let genuineNightCount = raw.items.filter { isGenuinelyNightLightFrame($0.frame) }.count
                if isDaytimePart || genuineNightCount * 2 < raw.items.count {
                    effectiveDomain = .general
                }
            }

            let topicWord = effectiveDomain.shortTopicWord
            let badge: String = {
                if let tp = timePart, let tw = topicWord {
                    if tp == fzL("time.night") && tw == fzL("deck.domain.night.short") {
                        return "\(ord) · \(tp)"
                    }
                    return FolioL10n.isEnglish ? "\(ord) · \(tp) \(tw)" : "\(ord) · \(tp)\(tw)"
                }
                if let tp = timePart {
                    return "\(ord) · \(tp)"
                }
                if let tw = topicWord {
                    return "\(ord) · \(tw)"
                }
                return total >= 2 ? String(format: "%02d / %02d", idx + 1, total) : ord
            }()

            return DeckNarrativeChapter(
                index: idx + 1,
                timePart: timePart,
                sceneDomain: effectiveDomain,
                badgeTitle: badge,
                frames: raw.items.map(\.frame),
                hasReliableTime: raw.hasReliableTime
            )
        }
    }

    // MARK: - 起承转合 Chapter-Aware Page Planning State Machine (3–9 Pages, 0 Drops, 0 Scene Mashing, 0 Adjacent Repeats)

    private enum PlannedDeckPageKind {
        case cover
        case interior
        case crossSpreadLeft
        case crossSpreadRight
        case finale
        case colophon
    }

    private struct PlannedDeckPage {
        let kind: PlannedDeckPageKind
        let layout: RealPhotoArtboardLayoutKind
        let frames: [SemanticFrame]
        let chapterBadge: String?
        let chapterDomain: NarrativeSceneDomain
    }

    private static func planDeckPages(
        heroFrame: SemanticFrame,
        coverLayout: RealPhotoArtboardLayoutKind,
        chapters: [DeckNarrativeChapter],
        crossSpreadFrame: SemanticFrame?,
        finaleFrame: SemanticFrame,
        fingerprint: Int,
        basePaperIsLight: Bool = true
    ) -> [PlannedDeckPage] {
        let hasCross = (crossSpreadFrame != nil)
        let heroToken = heroFrame.assetToken
        let finaleToken = finaleFrame.assetToken
        let crossToken = crossSpreadFrame?.assetToken

        // Collect middle regular frames strictly grouped by their own narrative chapter!
        struct ChapterBucket {
            var badge: String
            var domain: NarrativeSceneDomain
            var regularFrames: [SemanticFrame]
            /// Preserves original chapter boundaries so even if thin buckets merge under overflow,
            /// intra-chapter harmony pairing NEVER pairs frames across original chapter seams.
            var originalChapterGroups: [[SemanticFrame]]
            var containsCrossSpread: Bool
        }

        var buckets: [ChapterBucket] = chapters.map { ch in
            let reg = ch.frames.filter {
                $0.assetToken != heroToken && $0.assetToken != finaleToken && $0.assetToken != crossToken
            }
            let hasCrossHere = crossToken.map { tok in ch.frames.contains(where: { $0.assetToken == tok }) } ?? false
            return ChapterBucket(
                badge: ch.badgeTitle,
                domain: ch.sceneDomain,
                regularFrames: reg,
                originalChapterGroups: reg.isEmpty ? [] : [reg],
                containsCrossSpread: hasCrossHere
            )
        }.filter { !$0.regularFrames.isEmpty || $0.containsCrossSpread }

        let coverChapter = chapters.first(where: { $0.frames.contains(where: { $0.assetToken == heroToken }) })
        let finaleChapter = chapters.first(where: { $0.frames.contains(where: { $0.assetToken == finaleToken }) })

        // Max regular interior pages preserving strict total <= 9 (cover + cross(0|2) + finale + colophon = 3 or 5)
        let maxRegularPages = hasCross ? 4 : 6

        // Extremely rare overflow guard (>4–6 distinct chapters in one roll): merge the two most compatible adjacent buckets first.
        while buckets.filter({ !$0.regularFrames.isEmpty }).reduce(0, { $0 + Int(ceil(Double($1.regularFrames.count) / 4.0)) }) > maxRegularPages,
              buckets.count > 1
        {
            var bestPairIdx = 0
            var bestPenalty = Int.max
            for i in 0..<(buckets.count - 1) {
                let a = buckets[i]
                let b = buckets[i + 1]
                let hardPenalty = a.domain.isHardIncompatible(with: b.domain) ? 1000 : 0
                let sizePenalty = a.regularFrames.count + b.regularFrames.count
                let penalty = hardPenalty + sizePenalty
                if penalty < bestPenalty {
                    bestPenalty = penalty
                    bestPairIdx = i
                }
            }
            let right = buckets.remove(at: bestPairIdx + 1)
            buckets[bestPairIdx].regularFrames.append(contentsOf: right.regularFrames)
            buckets[bestPairIdx].originalChapterGroups.append(contentsOf: right.originalChapterGroups)
            buckets[bestPairIdx].containsCrossSpread = buckets[bestPairIdx].containsCrossSpread || right.containsCrossSpread
        }

        // Allocate interior page counts per chapter bucket (every chapter with regular frames gets >= ceil(count/4) pages;
        // zero cross-chapter merging inside any page!)
        let nonEmptyIndices = buckets.indices.filter { !buckets[$0].regularFrames.isEmpty }
        var pageAlloc: [Int: Int] = [:]
        var usedRegularPages = 0
        for idx in nonEmptyIndices {
            let need = max(1, Int(ceil(Double(buckets[idx].regularFrames.count) / 4.0)))
            pageAlloc[idx] = need
            usedRegularPages += need
        }

        // Expand page allocation within maxRegularPages for natural magazine breathing cadence
        // (e.g. giving 1-photo breather pages to larger chapters without exceeding 9 total pages)
        let totalRegularCount = nonEmptyIndices.reduce(0) { $0 + buckets[$1].regularFrames.count }
        let idealTotalRegularPages: Int = {
            if nonEmptyIndices.count == 1 {
                let minP = hasCross ? 1 : max(1, min(totalRegularCount, 2))
                return partitionRegularMiddle(count: totalRegularCount, minPages: minP, maxPages: maxRegularPages).count
            }
            let target = min(maxRegularPages, max(usedRegularPages, Int(ceil(Double(totalRegularCount) / 2.2))))
            return max(usedRegularPages, target)
        }()

        var extraBudget = max(0, min(maxRegularPages, idealTotalRegularPages) - usedRegularPages)
        while extraBudget > 0 {
            // Give an extra page to the chapter with the highest frames-per-page density (that still has > 1 frame/page)
            guard let pick = nonEmptyIndices
                .filter({ (pageAlloc[$0] ?? 1) < buckets[$0].regularFrames.count })
                .max(by: { a, b in
                    let dA = Double(buckets[a].regularFrames.count) / Double(max(1, pageAlloc[a] ?? 1))
                    let dB = Double(buckets[b].regularFrames.count) / Double(max(1, pageAlloc[b] ?? 1))
                    if abs(dA - dB) > 0.001 { return dA < dB }
                    return a > b
                })
            else { break }
            pageAlloc[pick, default: 1] += 1
            extraBudget -= 1
        }

        // Build ordered skeleton strictly preserving chapter sequence and keeping cross-spread inside its own chapter!
        enum SlotKind {
            case cover
            case regular(frames: [SemanticFrame], badge: String, domain: NarrativeSceneDomain)
            case crossLeft(frame: SemanticFrame, badge: String, domain: NarrativeSceneDomain)
            case crossRight(frame: SemanticFrame, badge: String, domain: NarrativeSceneDomain)
            case finale
        }

        var slots: [SlotKind] = [.cover]
        var emittedCrossSpread = false

        for (bIdx, bucket) in buckets.enumerated() {
            let pagesForBucket = pageAlloc[bIdx] ?? 0
            // W2-3: Intra-chapter harmony pairing (window <= 5) strictly locked to each original chapter boundary,
            // so merging thin chapters under overflow NEVER cross-pairs frames across original chapter seams.
            let harmonizedRegular = bucket.originalChapterGroups.flatMap { reorderIntraChapterForHarmony($0) }
            let sizes = pagesForBucket > 0
                ? partitionRegularMiddle(count: harmonizedRegular.count, minPages: pagesForBucket, maxPages: pagesForBucket)
                : []

            var slices: [[SemanticFrame]] = []
            var cursor = 0
            for sz in sizes {
                let end = min(harmonizedRegular.count, cursor + sz)
                if cursor < end {
                    slices.append(Array(harmonizedRegular[cursor..<end]))
                }
                cursor = end
            }
            if cursor < harmonizedRegular.count {
                let leftovers = Array(harmonizedRegular[cursor...])
                if var last = slices.popLast(), last.count + leftovers.count <= 4 {
                    last.append(contentsOf: leftovers)
                    slices.append(last)
                } else {
                    slices.append(leftovers)
                }
            }

            if bucket.containsCrossSpread, let cf = crossSpreadFrame, !emittedCrossSpread {
                emittedCrossSpread = true
                // Codex imposition rule: 1-based page number is `slots.count + 1`.
                // Cross-spread left page should land on an EVEN 1-based page (`slots.count % 2 == 1`, i.e. 2, 4, 6...)
                // so double-sided printing opens left+right as facing verso/recto pages.
                if slices.isEmpty {
                    slots.append(.crossLeft(frame: cf, badge: bucket.badge, domain: bucket.domain))
                    slots.append(.crossRight(frame: cf, badge: bucket.badge, domain: bucket.domain))
                } else if slices.count == 1 {
                    let crossStartsOnEvenPageIfImmediate = (slots.count % 2 == 1)
                    if crossStartsOnEvenPageIfImmediate {
                        slots.append(.crossLeft(frame: cf, badge: bucket.badge, domain: bucket.domain))
                        slots.append(.crossRight(frame: cf, badge: bucket.badge, domain: bucket.domain))
                        slots.append(.regular(frames: slices[0], badge: bucket.badge, domain: bucket.domain))
                    } else {
                        slots.append(.regular(frames: slices[0], badge: bucket.badge, domain: bucket.domain))
                        slots.append(.crossLeft(frame: cf, badge: bucket.badge, domain: bucket.domain))
                        slots.append(.crossRight(frame: cf, badge: bucket.badge, domain: bucket.domain))
                    }
                } else {
                    var ins = min(slices.count - 1, slices.count >= 4 ? 2 : 1)
                    if (slots.count + ins) % 2 == 0 {
                        if ins + 1 <= slices.count {
                            ins += 1
                        } else if ins > 0 {
                            ins -= 1
                        }
                    }
                    var inserted = false
                    for (sIdx, slice) in slices.enumerated() {
                        if sIdx == ins {
                            slots.append(.crossLeft(frame: cf, badge: bucket.badge, domain: bucket.domain))
                            slots.append(.crossRight(frame: cf, badge: bucket.badge, domain: bucket.domain))
                            inserted = true
                        }
                        slots.append(.regular(frames: slice, badge: bucket.badge, domain: bucket.domain))
                    }
                    if !inserted {
                        slots.append(.crossLeft(frame: cf, badge: bucket.badge, domain: bucket.domain))
                        slots.append(.crossRight(frame: cf, badge: bucket.badge, domain: bucket.domain))
                    }
                }
            } else {
                for slice in slices {
                    slots.append(.regular(frames: slice, badge: bucket.badge, domain: bucket.domain))
                }
            }
        }

        // Safety fallback if crossSpreadFrame belonged to no bucket
        if let cf = crossSpreadFrame, !emittedCrossSpread {
            let cfChapter = chapters.first(where: { $0.frames.contains(where: { $0.assetToken == cf.assetToken }) })
            slots.append(.crossLeft(frame: cf, badge: cfChapter?.badgeTitle ?? "01", domain: cfChapter?.sceneDomain ?? .general))
            slots.append(.crossRight(frame: cf, badge: cfChapter?.badgeTitle ?? "01", domain: cfChapter?.sceneDomain ?? .general))
        }
        slots.append(.finale)

        // Assign distinct paradigms obeying:
        // 1. P1 = coverLayout
        // 2. Finale = .magazinePage (minimalist Gallery Silence white wall)
        // 3. Adjacent pages NEVER share the same layoutKind!
        // 4. Cross-spread pair uses .editorialDiptych -> .colorField (or .cinemaSequence when adjacent conflict)
        var pages: [PlannedDeckPage] = []
        let finaleLayout: RealPhotoArtboardLayoutKind = .magazinePage

        for (idx, slot) in slots.enumerated() {
            let prevLayout: RealPhotoArtboardLayoutKind? = pages.last?.layout
            let isBeforeFinale = (idx == slots.count - 2)
            let isBeforeCrossLeft: Bool = {
                guard idx + 1 < slots.count else { return false }
                if case .crossLeft = slots[idx + 1] { return true }
                return false
            }()

            switch slot {
            case .cover:
                pages.append(PlannedDeckPage(
                    kind: .cover,
                    layout: coverLayout,
                    frames: [heroFrame],
                    chapterBadge: coverChapter?.badgeTitle,
                    chapterDomain: coverChapter?.sceneDomain ?? .general
                ))

            case .finale:
                pages.append(PlannedDeckPage(
                    kind: .finale,
                    layout: finaleLayout,
                    frames: [finaleFrame],
                    chapterBadge: finaleChapter?.badgeTitle,
                    chapterDomain: finaleChapter?.sceneDomain ?? .general
                ))

            case .crossLeft(let cf, let badge, let domain):
                let leftLayout: RealPhotoArtboardLayoutKind = (prevLayout == .editorialDiptych) ? .magazinePage : .editorialDiptych
                pages.append(PlannedDeckPage(
                    kind: .crossSpreadLeft,
                    layout: leftLayout,
                    frames: [cf],
                    chapterBadge: badge,
                    chapterDomain: domain
                ))

            case .crossRight(let cf, let badge, let domain):
                let forbidNext: RealPhotoArtboardLayoutKind? = isBeforeFinale ? finaleLayout : nil
                var rightLayout: RealPhotoArtboardLayoutKind = .colorField
                if rightLayout == prevLayout || rightLayout == forbidNext {
                    rightLayout = .cinemaSequence
                }
                pages.append(PlannedDeckPage(
                    kind: .crossSpreadRight,
                    layout: rightLayout,
                    frames: [cf],
                    chapterBadge: badge,
                    chapterDomain: domain
                ))

            case .regular(let slice, let badge, let domain):
                var forbidden = Set<RealPhotoArtboardLayoutKind>()
                if let prevLayout { forbidden.insert(prevLayout) }
                if isBeforeFinale { forbidden.insert(finaleLayout) }
                if isBeforeCrossLeft { forbidden.insert(.editorialDiptych) }

                let chosen = chooseInteriorParadigm(
                    for: slice,
                    chapterDomain: domain,
                    pageIndex: idx,
                    forbidden: forbidden,
                    fingerprint: fingerprint,
                    basePaperIsLight: basePaperIsLight
                )
                pages.append(PlannedDeckPage(
                    kind: .interior,
                    layout: chosen,
                    frames: slice,
                    chapterBadge: badge,
                    chapterDomain: domain
                ))
            }
        }

        // Always close every multi-page zine with a minimalist archival Colophon page
        pages.append(PlannedDeckPage(
            kind: .colophon,
            layout: .thisMoment,
            frames: [],
            chapterBadge: nil,
            chapterDomain: .general
        ))
        return pages
    }

    /// Partitions `count` middle photos into `minPages...maxPages` slices where every slice has `1...4` photos
    /// and favors dynamic 起承转合 density contrasts (e.g. airy 1-photo breathers + dense 3–4 photo typologies).
    private static func partitionRegularMiddle(count: Int, minPages: Int, maxPages: Int) -> [Int] {
        guard count > 0, maxPages > 0 else { return [] }
        let lo = max(minPages, Int(ceil(Double(count) / 4.0)))
        let hi = min(maxPages, count)
        guard lo <= hi else {
            // Fallback evenly split
            let p = max(1, maxPages)
            var arr = Array(repeating: count / p, count: p)
            for i in 0..<(count % p) { arr[i] += 1 }
            return arr.filter { $0 > 0 }
        }

        // Choose ideal interior page count for pleasant magazine pacing
        let targetPages: Int = {
            switch count {
            case 1: return min(hi, max(lo, 1))
            case 2: return min(hi, max(lo, 1))
            case 3: return min(hi, max(lo, 2)) // [2, 1] or [1, 2]
            case 4: return min(hi, max(lo, 2)) // [1, 3] or [2, 2]
            case 5: return min(hi, max(lo, 3)) // [1, 2, 2] or [1, 3, 1]
            case 6: return min(hi, max(lo, 3)) // [1, 3, 2]
            case 7: return min(hi, max(lo, 4)) // [1, 3, 2, 1]
            case 8: return min(hi, max(lo, 4)) // [1, 3, 2, 2]
            case 9...10: return min(hi, max(lo, 5))
            case 11...13: return min(hi, max(lo, 6))
            default: return hi
            }
        }()

        // Start with 1 photo per page so P2 is an airy breather, then distribute remaining photos
        // into dense focal spreads (creating 1 -> 3/4 -> 2 -> 3/2 -> 1 breathing cadence!)
        var sizes = Array(repeating: 1, count: targetPages)
        var remaining = count - targetPages
        guard remaining > 0 else { return sizes }

        // Prioritize index 1 (P3 main typology/spread), then alternating middle pages, keeping index 0 airy when possible
        var priorityOrder: [Int] = []
        if targetPages >= 2 {
            for i in stride(from: 1, to: targetPages, by: 2) { priorityOrder.append(i) }
            for i in stride(from: 2, to: targetPages, by: 2) { priorityOrder.append(i) }
            priorityOrder.append(0)
        } else {
            priorityOrder = [0]
        }

        // First pass: elevate dense peaks up to 3–4
        var round = 0
        while remaining > 0 && round < 12 {
            var progressed = false
            for idx in priorityOrder where remaining > 0 {
                let cap: Int
                if idx == 0 && targetPages >= 3 && round < 2 {
                    cap = 1 // Keep P2 airy until all other pages are filled!
                } else if idx == 1 || (idx % 2 == 1) {
                    cap = 4
                } else {
                    cap = min(4, round == 0 ? 2 : 3)
                }
                if sizes[idx] < cap {
                    sizes[idx] += 1
                    remaining -= 1
                    progressed = true
                }
            }
            if !progressed {
                for idx in priorityOrder where remaining > 0 && sizes[idx] < 4 {
                    sizes[idx] += 1
                    remaining -= 1
                }
                break
            }
            round += 1
        }
        return sizes
    }

    /// Lightweight intra-chapter harmony pairing (local window <= 5):
    /// Keeps narrative chapter boundaries & rough timeline intact while pairing same-page frames that share
    /// compatible luminance (`Δluminance <= 0.32`) and portrait/landscape orientation so dark night plates
    /// never clash inside a bright 2x2 daylight typology grid.
    static func reorderIntraChapterForHarmony(_ frames: [SemanticFrame]) -> [SemanticFrame] {
        guard frames.count >= 3 else { return frames }
        var remaining = frames
        var ordered: [SemanticFrame] = []
        ordered.reserveCapacity(frames.count)

        func estimatedLuminance(_ f: SemanticFrame) -> Double {
            if let tp = f.toneProfile {
                return max(0.0, min(1.0, tp.highlightRatio * 0.85 + tp.midtoneRatio * 0.50 + tp.shadowRatio * 0.14))
            }
            return f.sceneCategory == .nightScene ? 0.18 : 0.55
        }

        while !remaining.isEmpty {
            let anchor = remaining.removeFirst()
            ordered.append(anchor)
            guard !remaining.isEmpty else { break }

            let windowEnd = min(remaining.count, 5)
            let anchorLum = estimatedLuminance(anchor)
            let anchorPortrait = anchor.aspectRatio < 1.0

            var bestIdx: Int?
            var bestCost = Double.greatestFiniteMagnitude
            for idx in 0..<windowEnd {
                let cand = remaining[idx]
                let lumDiff = abs(estimatedLuminance(cand) - anchorLum)
                let sameOrientation = (cand.aspectRatio < 1.0) == anchorPortrait
                let aspectRatioDiff = abs(log(max(0.35, cand.aspectRatio) / max(0.35, anchor.aspectRatio)))
                // Reject extreme luminance clash (Δ > 0.32) as a preferred partner so high-contrast outlier stays solo
                if lumDiff > 0.32 { continue }
                let cost = lumDiff * 2.2 + (sameOrientation ? 0.0 : 0.45) + aspectRatioDiff * 0.55 + Double(idx) * 0.06
                if cost < bestCost {
                    bestCost = cost
                    bestIdx = idx
                }
            }
            if let pick = bestIdx, pick > 0 {
                let partner = remaining.remove(at: pick)
                remaining.insert(partner, at: 0)
            }
        }
        return ordered
    }

    /// Generates an honest interior chapter headline strictly grounded in THAT page's actual frames and `chapterDomain`.
    /// Prevents cross-chapter leakage (such as stamping dining copy "慢饮。" onto a Kyoto alley street page).
    static func resolveInteriorPageChapterTitle(
        pageFrames: [SemanticFrame],
        chapterDomain: NarrativeSceneDomain,
        coverTitle: String?
    ) -> String? {
        guard let pageHero = pageFrames.first else { return nil }
        if let ocr = extractCleanOCRSignage(from: pageFrames, heroFrame: pageHero), ocr != coverTitle {
            return ocr
        }
        let allTags = Set(pageFrames.flatMap { $0.semanticTags.map { $0.lowercased() } })
        let candidates: [String]
        switch chapterDomain {
        case .dining:
            let hasDrink = allTags.contains(where: { $0.contains("coffee") || $0.contains("tea") || $0.contains("matcha") || $0.contains("cup") || $0.contains("cafe") })
            candidates = hasDrink ? [fzL("artboard.mark.cup"), fzL("deck.mark.table")] : [fzL("deck.mark.table"), fzL("deck.mark.flavor")]
        case .outdoorStreet:
            candidates = [fzL("deck.mark.street"), fzL("deck.mark.journey")]
        case .outdoorNature:
            candidates = [fzL("deck.mark.nature"), fzL("artboard.mark.daylight")]
        case .portrait:
            candidates = [fzL("deck.mark.now"), fzL("deck.mark.portrait")]
        case .pet:
            candidates = [fzL("deck.mark.companion"), fzL("deck.mark.daily")]
        case .indoor:
            candidates = [fzL("deck.mark.room"), fzL("deck.mark.shadow")]
        case .nightUrban:
            candidates = [fzL("artboard.mark.night"), fzL("deck.mark.glow")]
        case .general:
            candidates = []
        }
        return candidates.first(where: { $0 != coverTitle })
    }

    private static func chooseInteriorParadigm(
        for slice: [SemanticFrame],
        chapterDomain: NarrativeSceneDomain = .general,
        pageIndex: Int,
        forbidden: Set<RealPhotoArtboardLayoutKind>,
        fingerprint: Int,
        basePaperIsLight: Bool = true
    ) -> RealPhotoArtboardLayoutKind {
        let count = slice.count
        let wideCount = slice.filter { $0.aspectRatio >= 1.20 }.count
        let nightOrDusk = slice.filter { isGenuinelyNightLightFrame($0) || $0.sceneCategory == .goldenHour }.count
        let isPureNightSlice = !slice.isEmpty && slice.allSatisfy { isGenuinelyNightLightFrame($0) }
        let chroma = dominantChromaScore(from: slice[0].dominantPalette)
        let isFoodOrIndoorTabletop = (chapterDomain == .dining || chapterDomain == .indoor)

        // Build preference order matching photo count & chapter mood
        var preferred: [RealPhotoArtboardLayoutKind]
        switch count {
        case 1:
            if isFoodOrIndoorTabletop {
                preferred = [.magazinePage, .colorField, .typologyGrid, .cinemaSequence]
            } else if pageIndex == 1 {
                preferred = [.magazinePage, .colorField, .cinemaSequence, .typologyGrid]
            } else if nightOrDusk >= 1 || slice[0].aspectRatio >= 1.30 {
                preferred = [.cinemaSequence, .magazinePage, .colorField, .typologyGrid]
            } else if chroma >= 0.22 {
                preferred = [.colorField, .magazinePage, .cinemaSequence, .typologyGrid]
            } else {
                preferred = [.magazinePage, .colorField, .cinemaSequence, .typologyGrid]
            }

        case 2:
            if isFoodOrIndoorTabletop {
                preferred = [.typologyGrid, .colorField, .magazinePage, .cinemaSequence]
            } else if nightOrDusk >= 1 || wideCount == 2 {
                preferred = [.cinemaSequence, .typologyGrid, .colorField, .magazinePage]
            } else if chroma >= 0.22 {
                preferred = [.colorField, .typologyGrid, .cinemaSequence, .magazinePage]
            } else {
                preferred = [.typologyGrid, .cinemaSequence, .colorField, .magazinePage]
            }

        case 3:
            if isFoodOrIndoorTabletop {
                preferred = [.typologyGrid, .colorField, .magazinePage, .cinemaSequence]
            } else if nightOrDusk >= 2 || wideCount >= 2 {
                preferred = [.cinemaSequence, .typologyGrid, .colorField, .magazinePage]
            } else {
                preferred = [.typologyGrid, .colorField, .cinemaSequence, .magazinePage]
            }

        default: // 4 photos
            preferred = [.typologyGrid, .colorField, .magazinePage, .cinemaSequence]
        }

        // S1-05: In light-paper editions (warmCotton / daylightPress), forbid daytime frames from flipping into pure-black cinemaSequence
        if basePaperIsLight && !isPureNightSlice {
            preferred.removeAll(where: { $0 == .cinemaSequence })
        }

        // Gentle deterministic tie-break variation across different interior pages
        if preferred.count >= 3 && (pageIndex + fingerprint) % 4 == 3 && count == 2 {
            preferred.swapAt(0, 1)
        }

        if let pick = preferred.first(where: { !forbidden.contains($0) }) {
            return pick
        }
        let allFallbacks: [RealPhotoArtboardLayoutKind] = [.typologyGrid, .colorField, .cinemaSequence, .magazinePage]
        return allFallbacks.first(where: { !forbidden.contains($0) }) ?? .typologyGrid
    }

    // MARK: - Cohesive Deck Palette & Cross-Spread Seamless Bleed Builders

    private static func deriveCohesiveDeckPagePalette(
        basePalette: DerivedPaletteSpec,
        deckFrames: [SemanticFrame],
        deckHero: SemanticFrame,
        toneVariant: Int,
        pageLayout: RealPhotoArtboardLayoutKind,
        isPagePureNight: Bool = false
    ) -> DerivedPaletteSpec {
        // Cinema Sequence uses matte cinema charcoal ONLY for dark editions or genuine pure-night frames;
        // All light-paper daytime pages share the exact same deck base paper tone so flipping pages feels like one cohesive book!
        if pageLayout == .cinemaSequence {
            if !basePalette.isDark && !isPagePureNight {
                return basePalette
            }
            return derivePalette(from: deckFrames, heroFrame: deckHero, toneVariantIndex: 2, layoutKind: .cinemaSequence)
        }
        if pageLayout == .atmosphericPlate {
            return derivePalette(from: deckFrames, heroFrame: deckHero, toneVariantIndex: toneVariant, layoutKind: .atmosphericPlate)
        }
        if pageLayout == .daylightEditorial {
            return derivePalette(from: deckFrames, heroFrame: deckHero, toneVariantIndex: toneVariant, layoutKind: .daylightEditorial)
        }
        if pageLayout == .colorField {
            if basePalette.name == "白瓷画报纸" || basePalette.name == "冰瓷冷白纸" {
                return basePalette
            }
            return derivePalette(from: deckFrames, heroFrame: deckHero, toneVariantIndex: toneVariant, layoutKind: .colorField)
        }
        return basePalette
    }

    /// Computes exact symmetric geometry for a 50/50 seamless cross-spread bleed across Page k (right edge) & Page k+1 (left edge):
    /// `2 * halfW / spreadH == sourceAspectRatio`, guaranteeing `computeCropRect` slices exact left/right halves meeting at `W/2`.
    private static func computeCrossSpreadGeometry(
        frame: SemanticFrame,
        asset: ArtboardAssetMeta?,
        hasVerticalPan: Bool = false
    ) -> (leftRect: CGRect, rightRect: CGRect) {
        let srcW = Double(asset?.cgOriginalPixelSize.width ?? 1600)
        let srcH = Double(asset?.cgOriginalPixelSize.height ?? 1000)
        let ar = max(1.45, srcW / max(1.0, srcH))

        // Clamp half-width within 1.24x of half source width (accounting for vertical pan zoom) so R1 upscale guard never shrinks the seam!
        let zoomDivisor = hasVerticalPan ? crossSpreadVerticalPanZoom : 1.0
        let maxSafeHalfW = floor((srcW * 0.5 / zoomDivisor) * 1.24)
        var halfW = min(880.0, max(480.0, min(860.0, maxSafeHalfW)))
        var spreadH = ((2.0 * halfW) / ar).rounded()

        if spreadH > 1160.0 {
            spreadH = 1160.0
            halfW = ((spreadH * ar) * 0.5).rounded()
        } else if spreadH < 640.0 {
            halfW = min(maxSafeHalfW, 920.0).rounded()
            spreadH = max(560.0, ((2.0 * halfW) / ar).rounded())
        }

        let spreadY = ((canvasHeight - spreadH) * 0.46).rounded()
        let leftRect = CGRect(x: canvasWidth - halfW, y: spreadY, width: halfW, height: spreadH)
        let rightRect = CGRect(x: 0, y: spreadY, width: halfW, height: spreadH)
        return (leftRect, rightRect)
    }

    /// Cross-Spread Left Page: pure gallery air on the left + wide photo bleeding seamlessly off the right edge (`x -> 1200`).
    private static func buildCrossSpreadLeftNodes(
        ctx: LayoutBuildContext,
        spreadRect: CGRect,
        pageNumber: Int,
        totalPages: Int
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let frame = ctx.heroFrame
        let pid = "photo::\(frame.assetToken)"
        photoMap[pid] = frame.assetToken

        // Exact left-half crop anchored to seam `x = W/2` flush to canvas right edge (`x = 1200`)
        // Honors user's vertical focus override with matching pan zoom so left & right pages stay 0px aligned.
        let spreadFraming = ctx.framingOverride(for: frame.assetToken)
        let userFocusY = (spreadFraming.mode == .customFocus) ? spreadFraming.focusY : 0.50
        let sourceSize = ctx.assets[frame.assetToken]?.cgPixelSize ?? CGSize(width: 1600, height: 1000)
        let cropSpec = crossSpreadCropSpec(
            role: .left(assetToken: frame.assetToken),
            userFocusY: userFocusY,
            sourcePixelSize: sourceSize,
            slotAspect: Double(spreadRect.width / max(1.0, spreadRect.height))
        )
        nodes.append(.photo(ArtboardPhotoNode(
            id: pid,
            role: .hero,
            x: spreadRect.minX,
            y: spreadRect.minY,
            w: spreadRect.width,
            h: spreadRect.height,
            asset: frame.assetToken,
            mask: ArtboardPhotoMask(shape: .rect),
            cropIntent: .fill,
            focus: ArtboardFocusPoint(x: cropSpec.focusX, y: cropSpec.focusY),
            zoom: cropSpec.zoom,
            grade: ctx.grade(for: frame.assetToken)
        )))

        // Restrained architectural hairline & micro date on left quiet margin
        let leftPocketW = max(160.0, spreadRect.minX - 92.0)
        if let date = ctx.authenticDate, leftPocketW >= 180.0 {
            nodes.append(.text(ArtboardTextNode(
                id: "spread_left::date",
                role: .label,
                x: 56,
                y: spreadRect.maxY - 28,
                w: leftPocketW,
                h: 26,
                text: formatAuthenticDate(date),
                style: "micro11",
                align: .start,
                vAlign: .bottom,
                maxLines: 1
            )))
        }
        if let note = ctx.notesByToken[frame.assetToken], leftPocketW >= 200.0 {
            let nid = "note::\(frame.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: 56,
                y: spreadRect.minY,
                w: leftPocketW,
                h: 96,
                text: note,
                style: "note",
                align: .start,
                vAlign: .top,
                maxLines: 3,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: frame.assetToken)
        }

        // Subtle physical book-spine fold shadow along the right gutter edge (`x = canvasWidth - 48 ... canvasWidth`)
        nodes.append(.rect(ArtboardRectNode(
            id: "spread_left::spine_fold",
            role: .decor,
            x: canvasWidth - 48,
            y: 0,
            w: 48,
            h: canvasHeight,
            r: 0,
            fill: "spineLeft"
        )))

        // Subtle magazine folio index at bottom-left
        nodes.append(.text(ArtboardTextNode(
            id: "spread_left::folio",
            role: .label,
            x: 56,
            y: 1520,
            w: 160,
            h: 24,
            text: String(format: "%02d / %02d", pageNumber, totalPages),
            style: "micro11",
            align: .start,
            maxLines: 1
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    /// Cross-Spread Right Page: seamless continuation of the wide photo from `x = 0` + contrasting Color Field / quiet wing on the right.
    private static func buildCrossSpreadRightNodes(
        ctx: LayoutBuildContext,
        spreadRect: CGRect,
        useColorFieldWing: Bool,
        pageNumber: Int,
        totalPages: Int
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let frame = ctx.heroFrame
        let rightWingX = spreadRect.maxX
        let rightWingW = max(0.0, canvasWidth - rightWingX)

        if useColorFieldWing && rightWingW >= 260.0 {
            nodes.append(.rect(ArtboardRectNode(
                id: "colorfield::wing",
                role: .decor,
                x: rightWingX,
                y: 0,
                w: rightWingW,
                h: canvasHeight,
                r: 0,
                fill: "colorField"
            )))
        }

        let pid = "photo::\(frame.assetToken)"
        photoMap[pid] = frame.assetToken

        // Exact right-half crop anchored to seam `x = W/2` seamlessly docked at canvas left edge (`x = 0`)
        let spreadFraming = ctx.framingOverride(for: frame.assetToken)
        let userFocusY = (spreadFraming.mode == .customFocus) ? spreadFraming.focusY : 0.50
        let sourceSize = ctx.assets[frame.assetToken]?.cgPixelSize ?? CGSize(width: 1600, height: 1000)
        let cropSpec = crossSpreadCropSpec(
            role: .right(assetToken: frame.assetToken),
            userFocusY: userFocusY,
            sourcePixelSize: sourceSize,
            slotAspect: Double(spreadRect.width / max(1.0, spreadRect.height))
        )
        nodes.append(.photo(ArtboardPhotoNode(
            id: pid,
            role: .hero,
            x: 0,
            y: spreadRect.minY,
            w: spreadRect.width,
            h: spreadRect.height,
            asset: frame.assetToken,
            mask: ArtboardPhotoMask(shape: .rect),
            cropIntent: .fill,
            focus: ArtboardFocusPoint(x: cropSpec.focusX, y: cropSpec.focusY),
            zoom: cropSpec.zoom,
            grade: ctx.grade(for: frame.assetToken)
        )))

        let textFill = useColorFieldWing && rightWingW >= 260.0 ? "colorFieldInk" : "ink"

        if let title = ctx.activeTitle, rightWingW >= 220.0 {
            let tid = "poster::title"
            let compactCJK = title.replacingOccurrences(of: " ", with: "")
            let isPureShortCJK = compactCJK.range(of: #"^[\u4e00-\u9fff。·日]{2,6}$"#, options: .regularExpression) != nil
                && compactCJK.range(of: #"[\u4e00-\u9fff]"#, options: .regularExpression) != nil
            if isPureShortCJK {
                let vSize: Double = compactCJK.count <= 2 ? 124 : (compactCJK.count <= 4 ? 98 : 82)
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: rightWingX + 36,
                    y: spreadRect.minY,
                    w: rightWingW - 72,
                    h: spreadRect.height,
                    text: compactCJK,
                    style: "giant",
                    fill: textFill,
                    size: vSize,
                    letterSpacing: 8.0,
                    lineHeight: 1.15,
                    align: .center,
                    vAlign: .top,
                    writingMode: .verticalRL,
                    minScale: 0.56
                )))
            } else {
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: rightWingX + 28,
                    y: spreadRect.minY,
                    w: rightWingW - 56,
                    h: 120,
                    text: title,
                    style: "title",
                    fill: textFill,
                    size: 52,
                    align: .start,
                    vAlign: .top,
                    maxLines: 2,
                    minScale: 0.56
                )))
            }
            textMap[tid] = .posterTitle
        }

        // Subtle physical book-spine fold shadow along the left gutter edge (`x = 0 ... 48`)
        nodes.append(.rect(ArtboardRectNode(
            id: "spread_right::spine_fold",
            role: .decor,
            x: 0,
            y: 0,
            w: 48,
            h: canvasHeight,
            r: 0,
            fill: "spineRight"
        )))

        let folioX = canvasWidth - 216
        let colorFieldIsDark: Bool = {
            guard let c = ArtboardColor.parse(ctx.paletteSpec.colorFieldHex) else { return true }
            return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) < 0.48
        }()
        let folioLandsOnDarkColorField = useColorFieldWing && rightWingW >= 260.0 && folioX >= rightWingX && colorFieldIsDark
        let folioFill = folioLandsOnDarkColorField ? "colorFieldMuted" : "muted"

        nodes.append(.text(ArtboardTextNode(
            id: "spread_right::folio",
            role: .label,
            x: folioX,
            y: 1520,
            w: 160,
            h: 24,
            text: String(format: "%02d / %02d", pageNumber, totalPages),
            style: "micro11",
            fill: folioFill,
            align: .end,
            maxLines: 1
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    /// Finale Closing Page: Minimalist Gallery Silence white wall with one centered small plate (32%–42% area)
    /// and restrained authentic capture date/time-of-day sign-off (zero fabricated metadata).
    private static func buildDeckFinaleNodes(
        ctx: LayoutBuildContext,
        deckDate: Date?
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let frame = ctx.heroFrame
        let pid = "photo::\(frame.assetToken)"
        photoMap[pid] = frame.assetToken

        // Deliberate minimalist museum small print (~34–40% canvas area, centered above midline)
        let ar = max(0.62, min(1.78, frame.aspectRatio))
        let plateW: Double = ar >= 1.15 ? 800.0 : (ar <= 0.85 ? 620.0 : 720.0)
        let plateH = min(840.0, max(440.0, (plateW / ar).rounded()))
        let plateX = ((canvasWidth - plateW) * 0.5).rounded()
        let plateY = max(240.0, ((canvasHeight - plateH) * 0.42).rounded())
        let plateRect = CGRect(x: plateX, y: plateY, width: plateW, height: plateH)

        let galleryShadow = ArtboardShadow(
            dx: 0,
            dy: 8,
            blur: 24,
            color: "#000000",
            opacity: ctx.paletteSpec.isDark ? 0.34 : 0.07
        )
        nodes.append(.photo(makePrintPhotoNode(
            frame: frame,
            id: pid,
            rect: plateRect,
            isHero: true,
            ctx: ctx,
            shadow: galleryShadow
        )))

        if let note = ctx.notesByToken[frame.assetToken] {
            let nid = "note::\(frame.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: plateRect.minX,
                y: plateRect.maxY + 26,
                w: plateRect.width,
                h: 36,
                text: note,
                style: "caption",
                size: 18,
                align: .center,
                vAlign: .top,
                maxLines: 1,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: frame.assetToken)
        }

        // Authentic capture date & period sign-off (e.g. "2024.05.13 · 傍晚") — NEVER fabricated when EXIF absent!
        let signOffText: String? = {
            if let foot = ctx.userFootNote, !foot.isEmpty { return foot }
            guard let date = ctx.authenticDate ?? deckDate else { return nil }
            let cal = Calendar(identifier: .gregorian)
            let h = cal.component(.hour, from: date)
            let period: String = switch h {
            case 5..<9: fzL("time.dawn")
            case 9..<12: fzL("time.morning")
            case 12..<14: fzL("time.noon")
            case 14..<17: fzL("time.afternoon")
            case 17..<20: fzL("time.dusk")
            case 20..<24: fzL("time.evening")
            default: fzL("time.late_night")
            }
            return "\(formatAuthenticDate(date)) · \(period)"
        }()

        if let signOff = signOffText {
            let fid = ctx.userFootNote != nil ? "poster::footnote" : "finale::date_signoff"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .label,
                x: 160,
                y: min(1468.0, plateRect.maxY + (ctx.notesByToken[frame.assetToken] != nil ? 96.0 : 68.0)),
                w: canvasWidth - 320,
                h: 28,
                text: signOff,
                style: "micro11",
                size: 12,
                letterSpacing: 2.6,
                align: .center,
                vAlign: .middle,
                maxLines: 1
            )))
            if ctx.userFootNote != nil {
                textMap[fid] = .footNote
            }
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    /// Letterpress Ex-Libris Keepsake Colophon closing every multi-page FolioZero photography book:
    /// - Header: Developing copper hairline + InstrumentSerif-Italic issue label + optional book title
    /// - Center: Optional private dedication in Songti serif (zero placeholder text when empty -> serene museum breathing room)
    /// - Footer: Photographer signature + authentic capture date span & location footnote (omits date cleanly when missing)
    ///   + adaptive vector 44×44pt Ex-Libris Copper Stamp + restrained single-line darkroom colophon micro-line.
    /// Zero software slogan box, zero invoice table.
    static func buildDeckColophonNodes(
        issueLabel: String,
        title: String?,
        dates: [Date],
        photoCount: Int,
        totalPages: Int,
        editionName: String,
        filmName: String,
        footNote: String? = nil,
        dedication: String? = nil,
        author: String? = nil,
        stylePack: FolioStylePack = .warmCotton,
        paletteSpec: DerivedPaletteSpec
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var textMap: [String: ArtboardEditableTextTarget] = [:]
        let margin: Double = 112.0
        let contentW: Double = canvasWidth - margin * 2

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTitle = !(trimmedTitle?.isEmpty ?? true)
        let trimmedDedication = dedication?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDedication = !(trimmedDedication?.isEmpty ?? true)
        let trimmedAuthor = author?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasAuthor = !(trimmedAuthor?.isEmpty ?? true)
        let trimmedFoot = footNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasFoot = !(trimmedFoot?.isEmpty ?? true)

        // Adaptive metallic stamp pigment across all 4 flagship packs
        let stampStrokeHex: String = {
            switch stylePack {
            case .warmCotton: return "#A65232"
            case .daylightPress: return "#A87B3E"
            case .darkroomNoir: return "#C89B6E"
            case .silverScope: return "#A8B5BF"
            }
        }()

        // Quiet page folio mark at top right
        nodes.append(.text(ArtboardTextNode(
            id: "colophon::folio",
            role: .label,
            x: margin + contentW * 0.60,
            y: 88,
            w: contentW * 0.40,
            h: 22,
            text: String(format: "%02d / %02d", totalPages, totalPages),
            style: "micro11",
            fill: "muted",
            align: .end,
            maxLines: 1
        )))

        // 1. Header zone: Developing Copper short hairline + InstrumentSerif-Italic issue label + book title
        let headerTopY: Double = hasDedication ? 228.0 : 304.0
        let shortRuleW: Double = 64.0
        nodes.append(.line(ArtboardLineNode(
            id: "colophon::copper_rule",
            opacity: 0.78,
            role: .decor,
            x1: (canvasWidth - shortRuleW) * 0.5,
            y1: headerTopY,
            x2: (canvasWidth + shortRuleW) * 0.5,
            y2: headerTopY,
            stroke: stampStrokeHex,
            strokeWidth: 1.25
        )))

        let issueDisplayText = issueLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "EDITION" : issueLabel
        nodes.append(.text(ArtboardTextNode(
            id: "colophon::issue_display",
            role: .headline,
            x: margin,
            y: headerTopY + 34.0,
            w: contentW,
            h: 112,
            text: issueDisplayText,
            style: "latinItalicDisplay",
            fill: "ink",
            size: 92,
            letterSpacing: -1.0,
            align: .center,
            vAlign: .middle,
            maxLines: 1
        )))

        if hasTitle, let t = trimmedTitle {
            nodes.append(.text(ArtboardTextNode(
                id: "colophon::title",
                role: .label,
                x: margin + 40,
                y: headerTopY + 156.0,
                w: contentW - 80,
                h: 52,
                text: t,
                style: "galleryTitle",
                fill: "ink",
                size: 36,
                letterSpacing: 4.2,
                align: .center,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap["colophon::title"] = .posterTitle
        }

        // 2. Center Private Dedication Zone (renders Songti centered prose ONLY when filled; serene breathing space when empty)
        if hasDedication, let ded = trimmedDedication {
            let dedBoxW: Double = min(760.0, contentW - 60.0)
            let dedBoxX: Double = (canvasWidth - dedBoxW) * 0.5
            let dedY: Double = 604.0
            nodes.append(.text(ArtboardTextNode(
                id: "colophon::dedication",
                role: .caption,
                x: dedBoxX,
                y: dedY,
                w: dedBoxW,
                h: 210,
                text: ded,
                style: "galleryTitle",
                fill: "ink",
                size: 29,
                letterSpacing: 2.6,
                lineHeight: 1.72,
                align: .center,
                vAlign: .middle,
                maxLines: 3,
                minScale: 0.72
            )))
            textMap["colophon::dedication"] = .colophonDedication
        }

        // 3. Footer Keepsake Signature, Authentic Date/Location & Vector 44×44pt Ex-Libris Copper Stamp
        let dateSpanText: String? = {
            guard let first = dates.first else { return nil }
            let startStr = formatAuthenticDate(first)
            if let last = dates.last {
                let endStr = formatAuthenticDate(last)
                if startStr != endStr {
                    return "\(startStr) — \(endStr)"
                }
            }
            return startStr
        }()

        let dividerY: Double = hasDedication ? 984.0 : 940.0
        let dividerW: Double = 160.0
        nodes.append(.line(ArtboardLineNode(
            id: "colophon::lower_rule",
            opacity: 0.34,
            role: .decor,
            x1: (canvasWidth - dividerW) * 0.5,
            y1: dividerY,
            x2: (canvasWidth + dividerW) * 0.5,
            y2: dividerY,
            stroke: "rule",
            strokeWidth: 0.9
        )))

        var cursorY: Double = dividerY + 38.0
        if hasAuthor, let authorText = trimmedAuthor {
            let formattedAuthor = authorText.contains("·") || authorText.hasPrefix("摄影") || authorText.hasPrefix("By") || authorText.hasPrefix("Photo by")
                ? authorText
                : fzL("brand.colophon_author_prefix", authorText)
            nodes.append(.text(ArtboardTextNode(
                id: "colophon::author",
                role: .label,
                x: margin,
                y: cursorY,
                w: contentW,
                h: 36,
                text: formattedAuthor,
                style: "galleryTitle",
                fill: "ink",
                size: 22,
                letterSpacing: 3.0,
                align: .center,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.72
            )))
            textMap["colophon::author"] = .colophonAuthor
            cursorY += 46.0
        }

        // Authentic date span & location footnote (omits missing date cleanly; NEVER prints "未记录拍摄日期")
        let provenanceParts: [String] = [dateSpanText, hasFoot ? trimmedFoot : nil].compactMap { $0 }
        if !provenanceParts.isEmpty {
            let provenanceText = provenanceParts.joined(separator: "  ·  ")
            nodes.append(.text(ArtboardTextNode(
                id: "colophon::footnote",
                role: .caption,
                x: margin,
                y: cursorY,
                w: contentW,
                h: 30,
                text: provenanceText,
                style: "caption",
                fill: "muted",
                size: 18,
                letterSpacing: 1.8,
                align: .center,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.72
            )))
            textMap["colophon::footnote"] = .footNote
            cursorY += 48.0
        }

        // CoreGraphics Native Vector 44×44pt (88×88px canvas scale) Ex-Libris Darkroom Copper Stamp
        let stampSize: Double = 88.0
        let stampY: Double = max(cursorY + 34.0, 1218.0)
        nodes.append(.rect(ArtboardRectNode(
            id: "colophon::ex_libris_stamp",
            role: .decor,
            x: (canvasWidth - stampSize) * 0.5,
            y: stampY,
            w: stampSize,
            h: stampSize,
            r: 6,
            fill: "none",
            stroke: stampStrokeHex,
            strokeWidth: 1.5
        )))

        // Single restrained darkroom archival colophon micro-line (zero software slogans / zero ad boxes)
        let microMeta = fzL("brand.colophon_micro", editionName, filmName, photoCount)
        nodes.append(.text(ArtboardTextNode(
            id: "colophon::micro_meta",
            role: .label,
            x: margin,
            y: min(1474.0, stampY + stampSize + 58.0),
            w: contentW,
            h: 24,
            text: microMeta,
            style: "micro11",
            fill: "muted",
            size: 12.5,
            letterSpacing: 2.2,
            align: .center,
            vAlign: .middle,
            maxLines: 1,
            minScale: 0.72
        )))

        _ = paletteSpec
        return BuiltLayout(nodes: nodes, photoMap: [:], textMap: textMap)
    }

    private static func buildOfflineDeckPost(title: String, pageCount: Int, date: Date?) -> ArtboardDeckPost {
        _ = pageCount
        let datePrefix = date.map { "\(formatAuthenticDate($0)) · " } ?? ""
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let caption = trimmedTitle.isEmpty ? datePrefix.trimmingCharacters(in: CharacterSet(charactersIn: " ·")) : "\(datePrefix)\(trimmedTitle)"
        return ArtboardDeckPost(
            title: trimmedTitle.isEmpty ? nil : trimmedTitle,
            caption: caption,
            hashtags: [fzL("social.tag.daily"), fzL("social.tag.life")]
        )
    }
}
