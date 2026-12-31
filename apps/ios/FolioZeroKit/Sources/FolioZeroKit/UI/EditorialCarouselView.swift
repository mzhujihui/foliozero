import SwiftUI

#if canImport(UIKit)
import UIKit

/// Shared single-source-of-truth 3:4 card renderer consuming `EditorialPageSpec`.
/// Renders identically in SwiftUI preview, home showcase gallery, and `DarkroomRenderer.exportEditorialCarouselBatch`.
public struct EditorialPageSpecCardView: View {
    public let spec: EditorialPageSpec
    public let cardWidth: CGFloat
    public let monochromeAssets: Set<String>
    public let filmLUT: ArtboardFilmLUT?
    public let filmIntensityScale: Double
    public let selectedAssetToken: String?
    public let isComparingOriginal: Bool
    public let tier: AssetRenderTier
    public let isInteractive: Bool
    public let onTapFrame: ((SemanticFrame) -> Void)?

    @Environment(\.displayScale) private var displayScale

    public init(
        spec: EditorialPageSpec,
        cardWidth: CGFloat,
        monochromeAssets: Set<String> = [],
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        selectedAssetToken: String? = nil,
        isComparingOriginal: Bool = false,
        tier: AssetRenderTier = .display,
        isInteractive: Bool = true,
        onTapFrame: ((SemanticFrame) -> Void)? = nil
    ) {
        self.spec = spec
        self.cardWidth = cardWidth
        self.monochromeAssets = monochromeAssets
        self.filmLUT = filmLUT
        self.filmIntensityScale = filmIntensityScale
        self.selectedAssetToken = selectedAssetToken
        self.isComparingOriginal = isComparingOriginal
        self.tier = tier
        self.isInteractive = isInteractive
        self.onTapFrame = onTapFrame
    }

    private var cardHeight: CGFloat {
        (cardWidth * (4.0 / 3.0)).rounded()
    }

    private var scale: CGFloat {
        cardWidth / EditorialPageSpec.canonicalSize.width
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    public var body: some View {
        let canvasSize = CGSize(width: cardWidth, height: cardHeight)
        let paper = spec.paperTheme

        ZStack(alignment: .topLeading) {
            Color(hex: paper.canvasHex)

            // 0. Archetype-specific graphic frame backdrop (1:1 parity with DarkroomRenderer export)
            switch spec.frameStyle {
            case .polaroidCard:
                let cardRect = CGRect(
                    x: canvasSize.width * 0.065,
                    y: canvasSize.height * 0.06,
                    width: canvasSize.width * 0.87,
                    height: canvasSize.height * 0.895
                )
                Rectangle()
                    .fill(Color(hex: paper.surfaceHex))
                    .overlay(Rectangle().stroke(Color(hex: paper.borderHex), lineWidth: max(hairline, 1.5 * scale)))
                    .shadow(color: Color.black.opacity(0.08), radius: 6 * scale, y: 3 * scale)
                    .frame(width: cardRect.width, height: cardRect.height)
                    .position(x: cardRect.midX, y: cardRect.midY)
            case .newsprintRule:
                let topRuleY = canvasSize.height * 0.165
                let bottomRuleY = canvasSize.height * 0.85
                let ruleW = canvasSize.width * 0.87
                Rectangle()
                    .fill(Color(hex: paper.primaryInkHex))
                    .frame(width: ruleW, height: max(1.2, 3.0 * scale))
                    .position(x: canvasSize.width * 0.5, y: topRuleY)
                Rectangle()
                    .fill(Color(hex: paper.primaryInkHex))
                    .frame(width: ruleW, height: max(hairline, 1.5 * scale))
                    .position(x: canvasSize.width * 0.5, y: topRuleY + max(2.5, 7.0 * scale))
                Rectangle()
                    .fill(Color(hex: paper.primaryInkHex))
                    .frame(width: ruleW, height: max(hairline, 1.5 * scale))
                    .position(x: canvasSize.width * 0.5, y: bottomRuleY)
            case .celadonJournal, .galleryMat, .walnutDarkroom:
                let insetRect = CGRect(
                    x: canvasSize.width * 0.032,
                    y: canvasSize.height * 0.025,
                    width: canvasSize.width * 0.936,
                    height: canvasSize.height * 0.95
                )
                Rectangle()
                    .stroke(Color(hex: paper.borderHex), lineWidth: max(hairline, 1.5 * scale))
                    .frame(width: insetRect.width, height: insetRect.height)
                    .position(x: insetRect.midX, y: insetRect.midY)
            case .clean, .cinemaLetterbox:
                EmptyView()
            }

            // 1. Photo slots at exact normalized PageSpec coordinates
            ForEach(spec.photoSlots) { slot in
                let rect = slot.normalizedRect.resolvedRect(in: canvasSize)
                let frame = slot.frame
                let isSelected = isInteractive && (selectedAssetToken == frame.assetToken)
                let photoView = GradedPhotoView(
                    assetToken: frame.assetToken,
                    grade: frame.manualGrade,
                    isMonochrome: monochromeAssets.contains(frame.assetToken),
                    tier: tier,
                    bypassGrade: isComparingOriginal,
                    saliencyBox: frame.saliencyBox,
                    contentMode: slot.contentFit == .aspectFitNatural ? .fit : .fill,
                    placeholderHex: frame.dominantPalette.first,
                    filmLUT: filmLUT,
                    filmIntensityScale: filmIntensityScale
                )
                .frame(width: rect.width, height: rect.height)
                .clipped()
                .overlay(
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .stroke(
                            isSelected ? Color(hex: paper.accentHex) : Color.clear,
                            lineWidth: isSelected ? 2.2 : 0
                        )
                )

                Group {
                    if isInteractive, let onTapFrame {
                        Button {
                            onTapFrame(frame)
                        } label: {
                            photoView
                        }
                        .buttonStyle(FolioPhotoPressStyle())
                        .accessibilityLabel(fzL("carousel.frame_a11y", frame.sceneCategory.displayName))
                    } else {
                        photoView
                    }
                }
                .position(x: rect.midX, y: rect.midY)
            }

            // 2. Typography slots scaled proportionally from 1200x1600 PageSpec
            ForEach(spec.textSlots) { textSlot in
                let rect = textSlot.normalizedRect.resolvedRect(in: canvasSize)
                let fontSize = max(9.0, CGFloat(textSlot.fontSizeAt1200) * scale)
                let inkColor: Color = textSlot.usesAccentColor
                    ? Color(hex: paper.accentHex)
                    : (textSlot.usesSecondaryColor ? Color(hex: paper.secondaryInkHex) : Color(hex: paper.primaryInkHex))
                let textAlign: TextAlignment = switch textSlot.alignment {
                case .leading: .leading
                case .center: .center
                case .trailing: .trailing
                }
                let frameAlign: Alignment = switch textSlot.alignment {
                case .leading: .topLeading
                case .center: .top
                case .trailing: .topTrailing
                }

                Text(textSlot.text)
                    .font(resolvedFont(for: textSlot, size: fontSize))
                    .tracking(CGFloat(textSlot.trackingAt1200) * scale)
                    .foregroundStyle(inkColor)
                    .multilineTextAlignment(textAlign)
                    .lineLimit(textSlot.maxLines)
                    .minimumScaleFactor(0.78)
                    .frame(width: rect.width, height: rect.height, alignment: frameAlign)
                    .position(x: rect.midX, y: rect.midY)
            }

            // 3. Curated single 5-color ink ribbon (cover / triptych plate only)
            if let bar = spec.paletteBar, !bar.hexes.isEmpty {
                let rect = bar.normalizedRect.resolvedRect(in: canvasSize)
                HStack(spacing: max(1.5, 6.0 * scale)) {
                    ForEach(Array(bar.hexes.prefix(5).enumerated()), id: \.offset) { _, hex in
                        Rectangle()
                            .fill(Color(hex: hex))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .shadow(color: Color.black.opacity(paper.isDark ? 0.52 : 0.18), radius: 24, x: 0, y: 14)
    }

    private func resolvedFont(for slot: EditorialTextSlotSpec, size: CGFloat) -> Font {
        if slot.isMonospaced {
            return .system(size: size, weight: .medium, design: .monospaced)
        }
        if slot.isSerif {
            for candidate in ["SongtiSC-Regular", "STSongti-SC-Regular", "STSong"] {
                if UIFont(name: candidate, size: size) != nil {
                    return .custom(candidate, size: size)
                }
            }
            return .system(size: size, weight: .regular, design: .serif)
        }
        return .system(size: size, weight: .regular, design: .default)
    }
}

/// Shared flip-preview entry capability published by `EditorialCarouselView` to the unified Contact Sheet top bar.
public enum DeckFlipEntryState: Equatable, Sendable {
    case hidden
    case preparing(completed: Int, total: Int)
    case refreshing(totalPages: Int)
    case attention(firstBadPageIndex: Int)
    case blockedByFraming
    case ready(totalPages: Int)
}

/// Unified Multi-Page Zine Stage (>=5 photos or curated deck):
/// - Horizontal paging swipe (or >=44pt `‹ / ›` page steppers) flips page-by-page across the entire zine
///   (style pack switching lives strictly in the bottom「刊格」dial so horizontal swiping never re-renders the book)
/// - Double-buffered parent-lifted cache (`DeckStageRenderCache`) eliminates blank flashes across mode switches,
///   style pack edits, and Contact Sheet hero/closing pins
/// - Two-finger pinch-in (or tapping the centered `01/07 ⊞ 印样` bar) zooms out into the full-book **Contact Sheet** grid;
///   single-tapping any page or spread half returns directly to that page on stage
public struct EditorialCarouselView: View {
    @ObservedObject public var store: SurfaceStore
    @ObservedObject public var deckStageCache: DeckStageRenderCache
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let availableSize: CGSize
    @Binding public var selectedAssetToken: String?
    @Binding public var isFramingPhoto: Bool
    @Binding public var showContactSheet: Bool
    @Binding public var flipPreviewRequestToken: UUID?
    @Binding public var jumpToPageRequest: Int?
    public let isComparingOriginal: Bool
    public let isFilmDialActive: Bool
    public let liveFilmBlendIntensity: Double?
    public let suppressAmbientGlow: Bool
    public let leftEdgeExclusionWidth: CGFloat
    public let isInlineTextActive: Bool
    public let shutterBounce: Bool
    public let hideFooterIndicator: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onTapEmptyWall: () -> Void
    public let onTapEditableText: ((ArtboardEditableTextTarget, String) -> Void)?
    public let onShowToast: (String) -> Void
    public let onPageCounterChanged: ((Int, Int?) -> Void)?
    public let onFlipEntryStateChanged: ((DeckFlipEntryState) -> Void)?
    public let onUpdateSuggestedTitles: (([String]) -> Void)?
    public let onUpdatePackThumbnails: (([FolioStylePack: UIImage]) -> Void)?
    public let onRequestArtboardDeckAIDirect: ((String?) -> Void)?
    public let onRequestShareWholeBook: ((DeckFlipShareRequest) -> Void)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var contactSheetNamespace
    @State private var activeSlideIndex: Int? = 0
    @State private var artboardCoverImage: UIImage?
    @State private var artboardCoverKey: String?
    @State private var artboardCoverTask: Task<Void, Never>?
    @State private var legacyVerifiedImages: [Int: UIImage] = [:]
    @State private var legacyVerifySignature: String? = nil
    @State private var legacyVerifyGeneration: UInt64 = 0
    @State private var legacyVerifyFirstBadIndex: Int? = nil
    @State private var isLegacyVerifying: Bool = false
    @State private var legacyVerifyTask: Task<Void, Never>?
    @State private var pendingLocatePhotoToken: String? = nil
    @State private var activeFlipSnapshot: DeckSeamlessFlipSnapshot? = nil
    @State private var pendingWholeBookShareRequest: DeckFlipShareRequest? = nil
    @State private var didAutoOpenDebugFlip: Bool = false
    @State private var isPeekingOriginal: Bool = false
    @State private var pinchScale: CGFloat = 1.0
    @State private var packCoverThumbs: [FolioStylePack: UIImage] = [:]
    @State private var strictPackCoverThumbs: Set<FolioStylePack> = []
    @State private var packCoverThumbsSig: String?
    // P0-3: Zero-latency GPU alpha-blend pair for active multi-page deck slide while dragging film VernierRuler
    @State private var deckFilmBlendKey: String? = nil
    @State private var deckFilmBlendInFlightKey: String? = nil
    @State private var deckFilmBlendZeroImage: UIImage? = nil
    @State private var deckFilmBlendFullImage: UIImage? = nil
    @State private var deckFilmBlendTask: Task<Void, Never>? = nil
    @State private var deckFilmBlendHoldIntensity: Double? = nil
    @State private var deckFilmBlendHoldResetTask: Task<Void, Never>? = nil
    // P1-3: Immediate breathing copper border feedback on Contact Sheet cover when pinning hero
    @State private var isHeroPinReorderingFeedback: Bool = false
    @State private var heroPinBreathingHigh: Bool = false
    @State private var heroPinFallbackResetTask: Task<Void, Never>? = nil

    public init(
        store: SurfaceStore,
        deckStageCache: DeckStageRenderCache,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        availableSize: CGSize = CGSize(width: 400, height: 640),
        selectedAssetToken: Binding<String?>,
        isFramingPhoto: Binding<Bool> = .constant(false),
        showContactSheet: Binding<Bool> = .constant(false),
        flipPreviewRequestToken: Binding<UUID?> = .constant(nil),
        jumpToPageRequest: Binding<Int?> = .constant(nil),
        isComparingOriginal: Bool = false,
        isFilmDialActive: Bool = false,
        liveFilmBlendIntensity: Double? = nil,
        suppressAmbientGlow: Bool = false,
        leftEdgeExclusionWidth: CGFloat = 28,
        isInlineTextActive: Bool = false,
        shutterBounce: Bool = false,
        hideFooterIndicator: Bool = false,
        onOpenFineTune: @escaping (String) -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onTapEmptyWall: @escaping () -> Void = {},
        onTapEditableText: ((ArtboardEditableTextTarget, String) -> Void)? = nil,
        onShowToast: @escaping (String) -> Void,
        onPageCounterChanged: ((Int, Int?) -> Void)? = nil,
        onFlipEntryStateChanged: ((DeckFlipEntryState) -> Void)? = nil,
        onUpdateSuggestedTitles: (([String]) -> Void)? = nil,
        onUpdatePackThumbnails: (([FolioStylePack: UIImage]) -> Void)? = nil,
        onRequestArtboardDeckAIDirect: ((String?) -> Void)? = nil,
        onRequestShareWholeBook: ((DeckFlipShareRequest) -> Void)? = nil
    ) {
        self.store = store
        self.deckStageCache = deckStageCache
        self.palette = palette
        self.metrics = metrics
        self.availableSize = availableSize
        _selectedAssetToken = selectedAssetToken
        _isFramingPhoto = isFramingPhoto
        _showContactSheet = showContactSheet
        _flipPreviewRequestToken = flipPreviewRequestToken
        _jumpToPageRequest = jumpToPageRequest
        self.isComparingOriginal = isComparingOriginal
        self.isFilmDialActive = isFilmDialActive
        self.liveFilmBlendIntensity = liveFilmBlendIntensity
        self.suppressAmbientGlow = suppressAmbientGlow
        self.leftEdgeExclusionWidth = leftEdgeExclusionWidth
        self.isInlineTextActive = isInlineTextActive
        self.shutterBounce = shutterBounce
        self.hideFooterIndicator = hideFooterIndicator
        self.onOpenFineTune = onOpenFineTune
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onTapEmptyWall = onTapEmptyWall
        self.onTapEditableText = onTapEditableText
        self.onShowToast = onShowToast
        self.onPageCounterChanged = onPageCounterChanged
        self.onFlipEntryStateChanged = onFlipEntryStateChanged
        self.onUpdateSuggestedTitles = onUpdateSuggestedTitles
        self.onUpdatePackThumbnails = onUpdatePackThumbnails
        self.onRequestArtboardDeckAIDirect = onRequestArtboardDeckAIDirect
        self.onRequestShareWholeBook = onRequestShareWholeBook
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var dna: CollectionStyleDNA {
        store.snapshot.computedStyleDNA()
    }

    private var curatedDeck: ArtboardDeck? {
        store.snapshot.curatedArtboardDeck
    }

    private var usesOfflineNativeDeck: Bool {
        RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: store.snapshot)
    }

    private var usesArtboardDeckStage: Bool {
        (curatedDeck != nil && !(curatedDeck?.pages.isEmpty ?? true)) || usesOfflineNativeDeck
    }

    private var deckBufferMatchesCurrentProject: Bool {
        deckStageCache.buffer.projectId == store.snapshot.tripId
    }

    private var curatedDeckOutputs: [RealPhotoArtboardOutput] {
        deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedOutputs : []
    }

    private var curatedDeckImages: [Int: UIImage] {
        deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedImages : [:]
    }

    private var curatedDeckReports: [Int: ArtboardSolverResult] {
        deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedReports : [:]
    }

    private var failedDeckPageIndices: Set<Int> {
        deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedFailedIndices : []
    }

    private var slides: [EditorialCarouselSlide] {
        store.snapshot.plannedCarouselSlides()
    }

    /// Authoritative page count from the single source of truth; `nil` while an offline native deck is still computing its real pagination.
    private var resolvedRealPageCount: Int? {
        RealPhotoArtboardEngine.resolvedDeckPageCount(
            for: store.snapshot,
            renderedPageCount: curatedDeckOutputs.isEmpty ? nil : curatedDeckOutputs.count
        )
    }

    private var totalPageCount: Int {
        resolvedRealPageCount ?? 0
    }

    private var currentDisplayPage: Int {
        let idx = activeSlideIndex ?? 0
        return min(max(1, idx + 1), max(1, totalPageCount))
    }

    private var currentFontGeneration: Int {
        ArtboardFontRegistry.fontGeneration
    }

    private var currentDeckLayoutIdentity: String {
        FolioOutputIdentity.compute(from: store.snapshot).layoutIdentity
    }

    /// Strictly verified page count published to parent / Export / Caption (returns `nil` when refreshing or identity mismatches).
    private var verifiedPublishedPageCount: Int? {
        if usesArtboardDeckStage {
            return deckStageCache.buffer.verifiedCommittedPageCount(
                forProjectId: store.snapshot.tripId,
                expectedLayoutIdentity: currentDeckLayoutIdentity,
                expectedFontGeneration: currentFontGeneration
            )
        }
        return resolvedRealPageCount
    }

    private var usesArtboardCover: Bool {
        !usesArtboardDeckStage && store.snapshot.resolvedArtboardDraft().useAsCarouselCover && !store.snapshot.eligibleFrames.isEmpty
    }

    private var artboardCoverSignature: String {
        "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|fg\(currentFontGeneration)|\(store.snapshot.resolvedArtboardDraft().draftSignature)|\(store.snapshot.userLockedCoverToken ?? "")"
    }

    private var curatedDeckSignature: String {
        let draftSig = store.snapshot.resolvedArtboardDraft().draftSignature
        let activeRoster = RealPhotoArtboardEngine.resolvedCarouselFrames(for: store.snapshot)
        let gradesSig = activeRoster.map { f in
            let g = f.manualGrade ?? .neutral
            let mono = store.snapshot.monochromeAssets.contains(f.assetToken) ? 1 : 0
            return "\(f.assetToken):\(mono):\(g.tempDeltaK):\(Int((g.contrast * 100).rounded())):\(Int((g.fade * 100).rounded())):\(Int((g.grain * 100).rounded())):\(Int(((g.exposureEv ?? 0) * 100).rounded()))"
        }.joined(separator: ",")
        if let deck = curatedDeck, !deck.pages.isEmpty {
            let pageIds = deck.pages.map(\.id).joined(separator: ",")
            return "curated|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|fg\(currentFontGeneration)|\(deck.id)|\(pageIds)|\(store.snapshot.userLockedCoverToken ?? "")|\(store.snapshot.userLockedClosingToken ?? "")|\(draftSig)|\(gradesSig)"
        }
        if usesOfflineNativeDeck {
            let rosterSig = activeRoster.map(\.assetToken).joined(separator: ",")
            return "offline|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|fg\(currentFontGeneration)|n\(store.snapshot.eligibleFrames.count)|\(store.snapshot.userLockedCoverToken ?? "")|\(store.snapshot.userLockedClosingToken ?? "")|\(draftSig)|\(rosterSig)|\(gradesSig)"
        }
        return "none"
    }

    private func refreshArtboardCoverIfNeeded() {
        guard usesArtboardCover else {
            artboardCoverTask?.cancel()
            artboardCoverTask = nil
            return
        }
        let sig = artboardCoverSignature
        guard sig != artboardCoverKey || artboardCoverImage == nil else { return }
        let snap = store.snapshot
        artboardCoverTask?.cancel()
        artboardCoverTask = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return }
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else { return }
            var (cg, _) = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: true)
            if cg == nil {
                cg = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: false).image
            }
            guard !Task.isCancelled else { return }
            let ui = cg.map { UIImage(cgImage: $0) }
            await MainActor.run {
                guard !Task.isCancelled, self.artboardCoverSignature == sig else { return }
                if let ui {
                    self.artboardCoverImage = ui
                    self.artboardCoverKey = sig
                }
            }
        }
    }

    private var legacyDeckSignature: String {
        guard !usesArtboardDeckStage else { return "none" }
        let slideIds = slides.map { s in
            let toks = s.frames.map(\.assetToken).joined(separator: ",")
            return "\(s.id):\(toks)"
        }.joined(separator: ";")
        return "legacy|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|fg\(currentFontGeneration)|\(usesArtboardCover ? 1 : 0)|\(dna.archetype.rawValue)|\(slideIds)"
    }

    private func refreshLegacyFlipVerificationIfNeeded() {
        guard !usesArtboardDeckStage else {
            legacyVerifyTask?.cancel()
            legacyVerifyTask = nil
            legacyVerifiedImages = [:]
            legacyVerifySignature = nil
            legacyVerifyFirstBadIndex = nil
            isLegacyVerifying = false
            return
        }
        let currentSlides = slides
        guard currentSlides.count >= 2 else {
            legacyVerifyTask?.cancel()
            legacyVerifyTask = nil
            legacyVerifiedImages = [:]
            legacyVerifySignature = nil
            legacyVerifyFirstBadIndex = nil
            isLegacyVerifying = false
            publishFlipEntryState()
            return
        }
        let sig = legacyDeckSignature
        if legacyVerifySignature == sig && !isLegacyVerifying && legacyVerifiedImages.count == currentSlides.count {
            publishFlipEntryState()
            return
        }
        legacyVerifyTask?.cancel()
        legacyVerifyGeneration &+= 1
        let gen = legacyVerifyGeneration
        legacyVerifySignature = sig
        legacyVerifiedImages = [:]
        legacyVerifyFirstBadIndex = nil
        isLegacyVerifying = true
        publishFlipEntryState()

        let snap = store.snapshot
        legacyVerifyTask = Task {
            defer {
                Task { @MainActor in
                    if self.legacyVerifyGeneration == gen {
                        self.isLegacyVerifying = false
                        self.publishFlipEntryState()
                    }
                }
            }
            let result: DarkroomRenderer.LegacyCarouselStrictResult? = await FolioRenderScheduler.shared.schedule(
                dedupeKey: "legacy_flip|\(sig)",
                priority: .selectedOrVisibleThumb,
                lane: .heavy
            ) {
                DarkroomRenderer.shared.renderLegacyCarouselPagesStrict(for: snap, scale: 0.78)
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.legacyVerifySignature == sig, self.legacyVerifyGeneration == gen else { return }
                self.isLegacyVerifying = false
                if let result, result.allStrictPassed {
                    var mapped: [Int: UIImage] = [:]
                    for (idx, cg) in result.imagesByIndex {
                        mapped[idx] = UIImage(cgImage: cg)
                    }
                    self.legacyVerifiedImages = mapped
                    self.legacyVerifyFirstBadIndex = nil
                } else {
                    self.legacyVerifiedImages = [:]
                    self.legacyVerifyFirstBadIndex = result?.firstAttentionPageIndex
                }
                self.publishFlipEntryState()
            }
        }
    }

    private var currentFlipEntryState: DeckFlipEntryState {
        if usesArtboardDeckStage {
            let buffer = deckStageCache.buffer
            let isSameProject = (buffer.projectId == store.snapshot.tripId)
            let committedCount = isSameProject ? buffer.committedPageCount : 0
            if isFramingPhoto || isInlineTextActive {
                return committedCount > 1 ? .blockedByFraming : .hidden
            }
            if isSameProject && buffer.isRefreshingInBackground {
                if committedCount > 1 {
                    return .refreshing(totalPages: committedCount)
                }
                let expected = buffer.inFlightTotalPages ?? 0
                if expected > 1 {
                    return .preparing(completed: buffer.inFlightCompletedPages, total: expected)
                }
                return .hidden
            }
            guard committedCount > 1 else { return .hidden }
            if let firstBad = buffer.committedAttentionPageIndices.first {
                return .attention(firstBadPageIndex: firstBad)
            }
            if buffer.canOpenSeamlessFlip(
                isFramingPhoto: isFramingPhoto,
                expectedProjectId: store.snapshot.tripId,
                expectedSignature: curatedDeckSignature,
                expectedLayoutIdentity: currentDeckLayoutIdentity,
                expectedFontGeneration: currentFontGeneration
            ) {
                return .ready(totalPages: committedCount)
            }
            return .refreshing(totalPages: committedCount)
        }

        // Wave 2: verified genuine multi-slide legacy deck (2+ slides, strict asset verification, zero cross-spread semantics)
        let slideCount = slides.count
        guard slideCount >= 2 else { return .hidden }
        if isFramingPhoto || isInlineTextActive {
            return .blockedByFraming
        }
        if isLegacyVerifying {
            return .preparing(completed: legacyVerifiedImages.count, total: slideCount)
        }
        if let badIdx = legacyVerifyFirstBadIndex {
            return .attention(firstBadPageIndex: badIdx)
        }
        if legacyVerifySignature == legacyDeckSignature,
           legacyVerifiedImages.count == slideCount
        {
            return .ready(totalPages: slideCount)
        }
        return .hidden
    }

    private func publishFlipEntryState() {
        onFlipEntryStateChanged?(currentFlipEntryState)
    }

    // MARK: - P0-3 Multi-Page Active Slide 0ms GPU Film Blend & P1-3 Hero Pin Immediate Feedback

    private func triggerHeroPinImmediateFeedback() {
        heroPinFallbackResetTask?.cancel()
        isHeroPinReorderingFeedback = true
        if !reduceMotion {
            heroPinBreathingHigh = false
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                heroPinBreathingHigh = true
            }
        }
        // Safety fallback so breathing always converges even if store mutation yields identical layout with no background refresh.
        heroPinFallbackResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            if !self.deckStageCache.buffer.isRefreshingInBackground {
                withAnimation(self.reduceMotion ? .none : FolioMotion.snap) {
                    self.isHeroPinReorderingFeedback = false
                    self.heroPinBreathingHigh = false
                }
            }
        }
    }

    private func deckFilmBlendAnchorKey(forPageIndex pageIndex: Int) -> String {
        let draft = store.snapshot.resolvedArtboardDraft()
        let lutPart = draft.filmLUTOverride?.rawValue ?? ""
        let packPart = draft.stylePack?.rawValue ?? ""
        return "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|p\(pageIndex)|\(packPart)|\(lutPart)"
    }

    private func effectiveDeckLiveFilmBlendAlpha(forPageIndex pageIndex: Int) -> Double? {
        guard deckFilmBlendKey == deckFilmBlendAnchorKey(forPageIndex: pageIndex),
              deckFilmBlendZeroImage != nil,
              deckFilmBlendFullImage != nil
        else { return nil }
        return liveFilmBlendIntensity ?? deckFilmBlendHoldIntensity
    }

    private func prepareActiveDeckPageFilmBlendIfNeeded() {
        guard usesArtboardDeckStage else { return }
        let pageIdx = min(max(0, activeSlideIndex ?? 0), max(0, curatedDeckOutputs.count - 1))
        guard curatedDeckOutputs.indices.contains(pageIdx) else { return }
        let anchorKey = deckFilmBlendAnchorKey(forPageIndex: pageIdx)
        guard FilmBlendRenderCoordinatorPolicy.shouldStartNewBlendTask(
            anchorKey: anchorKey,
            readyKey: deckFilmBlendKey,
            hasReadyImages: deckFilmBlendZeroImage != nil && deckFilmBlendFullImage != nil,
            inFlightKey: deckFilmBlendInFlightKey
        ) else {
            return
        }

        let baseOutput = curatedDeckOutputs[pageIdx]
        let baseSnap = store.snapshot
        let resolvedLUT = store.resolvedEffectiveFilmSetting().filmLUT

        deckFilmBlendTask?.cancel()
        deckFilmBlendInFlightKey = anchorKey
        deckFilmBlendTask = Task.detached(priority: .userInitiated) {
            defer {
                Task { @MainActor in
                    if self.deckFilmBlendInFlightKey == anchorKey {
                        self.deckFilmBlendInFlightKey = nil
                    }
                }
            }
            func renderWithIntensity(_ intensity: Double) -> CGImage? {
                var snap = baseSnap
                var d = snap.resolvedArtboardDraft()
                d.filmLUTOverride = resolvedLUT
                d.filmIntensityScale = intensity
                snap.artboardDraft = d
                let outputs = RealPhotoArtboardEngine.buildDeckOutputs(from: snap) ?? []
                let targetOut = outputs.indices.contains(pageIdx) ? outputs[pageIdx] : baseOutput
                return RealPhotoArtboardEngine.render(output: targetOut, scale: 0.72, strict: false).image
            }

            guard !Task.isCancelled else { return }
            guard let zeroCG = renderWithIntensity(0.0), !Task.isCancelled else { return }
            guard let fullCG = renderWithIntensity(1.0), !Task.isCancelled else { return }

            let zImg = UIImage(cgImage: zeroCG)
            let fImg = UIImage(cgImage: fullCG)
            await MainActor.run {
                guard self.deckFilmBlendAnchorKey(forPageIndex: pageIdx) == anchorKey else { return }
                self.deckFilmBlendKey = anchorKey
                self.deckFilmBlendZeroImage = zImg
                self.deckFilmBlendFullImage = fImg
            }
        }
    }

    private func openSeamlessFlipPreview(focusCrossSpread: Bool = false) {
        guard !isInlineTextActive, !isFramingPhoto else { return }
        let identity = FolioOutputIdentity.compute(from: store.snapshot).layoutIdentity
        let isDemo = store.isReadOnlyDemoSession || store.snapshot.isBuiltInDemo

        if usesArtboardDeckStage {
            let buffer = deckStageCache.buffer
            guard buffer.canOpenSeamlessFlip(
                isFramingPhoto: isFramingPhoto,
                expectedProjectId: store.snapshot.tripId,
                expectedSignature: curatedDeckSignature,
                expectedLayoutIdentity: identity,
                expectedFontGeneration: currentFontGeneration
            ),
            let snap = DeckSeamlessFlipSnapshot(
                projectId: store.snapshot.tripId,
                generation: buffer.committedGeneration,
                outputIdentity: identity,
                outputs: buffer.committedOutputs,
                imagesByIndex: buffer.committedImages,
                initialPageIndex: activeSlideIndex ?? 0,
                focusCrossSpreadOnAppear: focusCrossSpread,
                isReadOnlyDemo: isDemo
            ) else {
                return
            }
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                activeFlipSnapshot = snap
            }
            return
        }

        // Verified legacy multi-page deck
        let slideCount = slides.count
        guard slideCount >= 2,
              legacyVerifySignature == legacyDeckSignature,
              legacyVerifiedImages.count == slideCount
        else { return }
        let ordered = (0..<slideCount).compactMap { legacyVerifiedImages[$0] }
        guard ordered.count == slideCount,
              let legacySnap = DeckSeamlessFlipSnapshot(
                  legacyProjectId: store.snapshot.tripId,
                  generation: legacyVerifyGeneration,
                  outputIdentity: identity,
                  orderedImages: ordered,
                  initialPageIndex: activeSlideIndex ?? 0,
                  isReadOnlyDemo: isDemo
              )
        else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            activeFlipSnapshot = legacySnap
        }
    }

    private func refreshCuratedDeckIfNeeded() {
        guard usesArtboardDeckStage else {
            deckStageCache.cancelActiveTask()
            deckStageCache.buffer.cancelInFlightKeepingCommitted()
            activeFlipSnapshot = nil
            publishFlipEntryState()
            return
        }
        // Pure GPU dual-base alpha blend while scrubbing VernierRuler; defer full-deck re-render until drag release!
        if FilmBlendRenderCoordinatorPolicy.shouldDeferUnderlyingDeckRender(
            liveFilmBlendIntensity: liveFilmBlendIntensity
        ) {
            return
        }
        let sig = curatedDeckSignature
        let targetTripId = store.snapshot.tripId
        let expectedOutputIdentity = currentDeckLayoutIdentity
        let targetFontGeneration = currentFontGeneration

        // Cache hit (including mode round-trip 多页刊 -> 画报/九宫格/长图 -> 多页刊 & rapid A -> B(partial) -> A):
        // Display committed front buffer immediately on frame 0 ONLY when signature, layoutIdentity & fontGeneration match!
        if deckStageCache.buffer.cancelInFlightIfMatchingCommitted(
            projectId: targetTripId,
            signature: sig,
            layoutIdentity: expectedOutputIdentity,
            fontGeneration: targetFontGeneration
        ) {
            deckStageCache.cancelActiveTask()
            let committedCount = deckStageCache.buffer.committedPageCount
            let clampedSlide = min(max(0, activeSlideIndex ?? deckStageCache.buffer.lastActiveSlideIndex), max(0, committedCount - 1))
            activeSlideIndex = clampedSlide
            deckStageCache.buffer.lastActiveSlideIndex = clampedSlide
            if let titles = deckStageCache.buffer.committedOutputs.first?.suggestedTitles, !titles.isEmpty {
                onUpdateSuggestedTitles?(titles)
            }
            onPageCounterChanged?(currentDisplayPage, verifiedPublishedPageCount)
            publishFlipEntryState()
            return
        }

        // Coalesce identical in-flight background render
        if deckStageCache.buffer.shouldCoalesceInFlight(projectId: targetTripId, signature: sig) {
            onPageCounterChanged?(currentDisplayPage, nil)
            publishFlipEntryState()
            return
        }

        let snap = store.snapshot
        let targetPack = activePack
        let hadCommittedBeforeRefresh = (deckStageCache.buffer.projectId == targetTripId && deckStageCache.buffer.hasCommittedDeck)

        // Double-buffered background render: NEVER clear committedOutputs / committedImages before the new batch is ready,
        // while immediately clearing the external published page count so Export/Caption never reports a stale count during relayout!
        deckStageCache.cancelActiveTask()
        let generation = deckStageCache.buffer.beginBackgroundRender(projectId: targetTripId, signature: sig)
        activeFlipSnapshot = nil
        onPageCounterChanged?(currentDisplayPage, nil)
        publishFlipEntryState()

        let startVisibleIdx = activeSlideIndex ?? deckStageCache.buffer.lastActiveSlideIndex
        let isDemoSnap = store.isReadOnlyDemoSession || snap.isBuiltInDemo
        let diskWriteToken = isDemoSnap ? nil : FolioDiskCoverCache.shared.captureWriteToken(forProjectId: targetTripId)

        deckStageCache.activeRenderTask = Task.detached(priority: .userInitiated) {
            defer {
                Task { @MainActor in
                    if self.deckStageCache.buffer.cancelInFlightIfMatchingGeneration(
                        projectId: targetTripId,
                        generation: generation
                    ) {
                        self.publishFlipEntryState()
                    }
                }
            }
            guard !Task.isCancelled else { return }
            guard let outputs = RealPhotoArtboardEngine.buildDeckOutputs(from: snap), !outputs.isEmpty else {
                await MainActor.run {
                    guard !Task.isCancelled, self.curatedDeckSignature == sig else { return }
                    _ = self.deckStageCache.buffer.markBackgroundRenderFailed(
                        projectId: targetTripId,
                        signature: sig,
                        generation: generation
                    )
                    self.publishFlipEntryState()
                }
                return
            }
            guard !Task.isCancelled else { return }
            let stillValidAfterPlan = await MainActor.run { () -> Bool in
                guard !Task.isCancelled,
                      self.curatedDeckSignature == sig,
                      self.deckStageCache.buffer.updateInFlightProgress(
                          projectId: targetTripId,
                          signature: sig,
                          generation: generation,
                          completedPages: 0,
                          totalPages: outputs.count
                      )
                else {
                    return false
                }
                return true
            }
            guard stillValidAfterPlan else { return }

            // Render entire new generation off-screen into a private back buffer before committing atomically
            let prioritizedIndices = RealPhotoArtboardEngine.prioritizedDeckRenderIndices(
                outputs: outputs,
                currentPageIndex: startVisibleIdx
            )
            var backImages: [Int: UIImage] = [:]
            var backReports: [Int: ArtboardSolverResult] = [:]
            var backAudits: [Int: DeckPageRenderAudit] = [:]
            var backFailedIndices: Set<Int> = []
            var strictPage0CG: CGImage? = nil
            var completedCount = 0

            for (orderPos, idx) in prioritizedIndices.enumerated() {
                guard !Task.isCancelled, idx < outputs.count else { return }
                let pageOut = outputs[idx]
                let lanePriority: FolioRenderPriority = (orderPos == 0 || idx == 0) ? .stageHero : .selectedOrVisibleThumb
                let renderTuple: (CGImage?, ArtboardSolverResult, DeckPageRenderAudit)? = await FolioRenderScheduler.shared.schedule(
                    dedupeKey: "deck_page|\(expectedOutputIdentity)|g\(generation)|p\(idx)",
                    priority: lanePriority,
                    lane: .heavy
                ) {
                    let (strictCG, strictReport) = RealPhotoArtboardEngine.render(output: pageOut, scale: 0.78, strict: true)
                    let fallbackResult: (image: CGImage?, report: ArtboardSolverResult)? = (strictCG == nil)
                        ? RealPhotoArtboardEngine.render(output: pageOut, scale: 0.78, strict: false)
                        : nil
                    let fallbackCG = fallbackResult?.image
                    let effectiveReport = (strictCG != nil) ? strictReport : (fallbackResult?.report ?? strictReport)
                    let audit = DeckPageRenderAudit.evaluate(
                        pageIndex: idx,
                        strictImage: strictCG,
                        strictReport: strictReport,
                        fallbackImage: fallbackCG
                    )
                    return (strictCG ?? fallbackCG, effectiveReport, audit)
                }
                guard !Task.isCancelled, let (displayCG, effectiveReport, audit) = renderTuple else { return }

                backReports[idx] = effectiveReport
                backAudits[idx] = audit
                if let displayCG {
                    backImages[idx] = UIImage(cgImage: displayCG)
                    if idx == 0 && audit.isStrictVerified {
                        strictPage0CG = displayCG
                    }
                } else {
                    backFailedIndices.insert(idx)
                }
                completedCount += 1

                if !hadCommittedBeforeRefresh {
                    let progressDone = completedCount
                    let progressTotal = outputs.count
                    let stillValid = await MainActor.run { () -> Bool in
                        guard !Task.isCancelled, self.curatedDeckSignature == sig else { return false }
                        return self.deckStageCache.buffer.updateInFlightProgress(
                            projectId: targetTripId,
                            signature: sig,
                            generation: generation,
                            completedPages: progressDone,
                            totalPages: progressTotal
                        )
                    }
                    if !stillValid { return }
                }
            }

            guard !Task.isCancelled else { return }
            let finalImages = backImages
            let finalReports = backReports
            let finalAudits = backAudits
            let finalFailed = backFailedIndices
            let finalPage0CG = strictPage0CG

            // Single atomic swap from back buffer -> front buffer (zero blank flash, zero partial render!)
            await MainActor.run {
                guard !Task.isCancelled,
                      self.curatedDeckSignature == sig,
                      self.deckStageCache.buffer.commitAtomically(
                          projectId: targetTripId,
                          signature: sig,
                          layoutIdentity: expectedOutputIdentity,
                          fontGeneration: targetFontGeneration,
                          generation: generation,
                          pack: targetPack,
                          outputs: outputs,
                          images: finalImages,
                          reports: finalReports,
                          audits: finalAudits,
                          failedIndices: finalFailed
                      )
                else {
                    return
                }

                self.store.recordResolvedDeckPageCount(
                    outputs.count,
                    forProjectId: targetTripId,
                    expectedIdentity: expectedOutputIdentity
                )

                if let locateTok = self.pendingLocatePhotoToken {
                    self.pendingLocatePhotoToken = nil
                    if let matchedIdx = outputs.firstIndex(where: { $0.includedTokens.contains(locateTok) || $0.heroToken == locateTok }) {
                        self.activeSlideIndex = matchedIdx
                        self.deckStageCache.buffer.lastActiveSlideIndex = matchedIdx
                    }
                } else if let cur = self.activeSlideIndex, cur >= outputs.count {
                    let clamped = max(0, outputs.count - 1)
                    self.activeSlideIndex = clamped
                    self.deckStageCache.buffer.lastActiveSlideIndex = clamped
                }

                if let titles = outputs.first?.suggestedTitles, !titles.isEmpty {
                    self.onUpdateSuggestedTitles?(titles)
                }

                if let page0CG = finalPage0CG, let page0UI = finalImages[0] {
                    let smallThumb = LocalAssetStore.scaleDownCGImage(page0CG, maxPixelSize: 220).map(UIImage.init(cgImage:)) ?? page0UI
                    self.strictPackCoverThumbs.insert(targetPack)
                    self.packCoverThumbs[targetPack] = smallThumb
                    self.onUpdatePackThumbnails?(self.packCoverThumbs)
                    if !self.store.isReadOnlyDemoSession && !snap.isBuiltInDemo {
                        let coverId = FolioOutputIdentity(
                            projectId: targetTripId,
                            projectRevision: snap.projectRevision,
                            publishMode: .xiaohongshuCarousel,
                            layoutIdentity: expectedOutputIdentity
                        ).coverIdentity(maxPixelEdge: 600)
                        let totalPagesCount = outputs.count
                        Task.detached(priority: .utility) {
                            let scaled = LocalAssetStore.scaleDownCGImage(page0CG, maxPixelSize: 600) ?? page0CG
                            let coverUI = UIImage(cgImage: scaled)
                            await MainActor.run {
                                FolioMemoryCoverCache.shared.store(
                                    image: coverUI,
                                    projectId: targetTripId,
                                    layoutIdentity: expectedOutputIdentity,
                                    coverIdentity: coverId,
                                    resolvedPageCount: totalPagesCount
                                )
                            }
                            if FolioDiskCoverCache.isEligibleForDiskCache(snapshot: snap) {
                                FolioDiskCoverCache.shared.storeCoverAsync(
                                    cgImage: scaled,
                                    projectId: targetTripId,
                                    layoutIdentity: expectedOutputIdentity,
                                    coverIdentity: coverId,
                                    resolvedPageCount: totalPagesCount,
                                    writeToken: diskWriteToken
                                )
                            }
                        }
                    }
                }

                self.onPageCounterChanged?(self.currentDisplayPage, self.verifiedPublishedPageCount)
                self.publishFlipEntryState()
                #if DEBUG
                if !self.didAutoOpenDebugFlip,
                   ProcessInfo.processInfo.arguments.contains("--folio-flip-preview=1")
                {
                    self.didAutoOpenDebugFlip = true
                    self.openSeamlessFlipPreview(focusCrossSpread: false)
                    if let targetArg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--folio-flip-target=") }) {
                        let target = String(targetArg.dropFirst("--folio-flip-target=".count))
                        let modeArg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--folio-flip-mode=") })
                            .map { String($0.dropFirst("--folio-flip-mode=".count)) }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 900_000_000)
                            NotificationCenter.default.post(
                                name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                                object: nil,
                                userInfo: ["target": target, "animated": false]
                            )
                            if let modeArg {
                                try? await Task.sleep(nanoseconds: 450_000_000)
                                NotificationCenter.default.post(
                                    name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                                    object: nil,
                                    userInfo: ["mode": modeArg, "scale": CGFloat(2.2)]
                                )
                            }
                        }
                    }
                }
                #endif
            }
        }
    }

    private func refreshPackCoverThumbnailsIfNeeded() {
        let activeHeroAnchor = store.snapshot.userLockedCoverToken
            ?? deckStageCache.buffer.committedOutputs.first?.heroToken
            ?? store.snapshot.coverAssetToken
        let baseSig = "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(activeHeroAnchor ?? "")|\(store.snapshot.eligibleFrames.count)"
        guard packCoverThumbsSig != baseSig else { return }
        packCoverThumbsSig = baseSig
        strictPackCoverThumbs = []
        let baseSnap = store.snapshot
        let currentPack = activePack
        Task {
            for pack in FolioStylePack.allCases {
                guard !Task.isCancelled else { return }
                let isSelected = (pack == currentPack)
                var candidateSnap = RealPhotoArtboardEngine.applyingStylePackDraftTransform(
                    to: baseSnap,
                    pack: pack,
                    isCurrentSelectedPack: isSelected
                )
                if candidateSnap.userLockedCoverToken == nil, let anchor = activeHeroAnchor, !anchor.isEmpty {
                    candidateSnap.userLockedCoverToken = anchor
                }
                let cg: CGImage? = await FolioRenderScheduler.shared.schedule(
                    dedupeKey: "deck_pack_thumb|\(baseSig)|\(pack.rawValue)",
                    priority: isSelected ? .selectedOrVisibleThumb : .adjacentPrefetch,
                    lane: .light
                ) {
                    // Multi-page thumbnail MUST come from the target deck's real page 0, NEVER a single-page poster!
                    guard let firstPageOut = RealPhotoArtboardEngine.buildDeckOutputs(from: candidateSnap)?.first else {
                        return nil
                    }
                    let (rawCG, _) = RealPhotoArtboardEngine.render(
                        output: firstPageOut,
                        scale: 0.24,
                        strict: false,
                        preferAnalysisTier: true
                    )
                    return rawCG
                }
                guard let cg, !Task.isCancelled else { continue }
                let thumbUI = UIImage(cgImage: cg)
                await MainActor.run {
                    guard self.packCoverThumbsSig == baseSig else { return }
                    // Late low-res thumb MUST NEVER overwrite an already-verified strict page 0!
                    if self.strictPackCoverThumbs.contains(pack) { return }
                    self.packCoverThumbs[pack] = thumbUI
                    self.onUpdatePackThumbnails?(self.packCoverThumbs)
                }
            }
        }
    }

    private var effectiveCompareOriginal: Bool {
        isComparingOriginal || isPeekingOriginal
    }

    private var activePack: FolioStylePack {
        let draft = store.snapshot.resolvedArtboardDraft()
        return draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
    }

    private var heroAmbientColor: Color {
        let heroToken = store.snapshot.userLockedCoverToken
            ?? store.snapshot.coverAssetToken
            ?? store.snapshot.eligibleFrames.first?.assetToken
        if let token = heroToken,
           let hex = store.snapshot.frames.first(where: { $0.assetToken == token })?.dominantPalette.first,
           PrivacyFirewall.isValidHexColor(hex)
        {
            return Color(hex: hex)
        }
        return palette.copperAccent
    }

    private func stepPage(by delta: Int) {
        guard totalPageCount > 1 else { return }
        let current = activeSlideIndex ?? 0
        let next = min(max(0, current + delta), totalPageCount - 1)
        guard next != current else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.86)) {
            activeSlideIndex = next
        }
    }

    public var body: some View {
        let showAmbient = !suppressAmbientGlow && !effectiveCompareOriginal && !isFramingPhoto && !showContactSheet
        ZStack {
            if showAmbient {
                RadialGradient(
                    colors: [
                        heroAmbientColor.opacity(palette.isDark ? 0.06 : 0.045),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 24,
                    endRadius: max(availableSize.width * 0.75, 280)
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(reduceMotion ? .none : .easeInOut(duration: 0.40), value: activePack)
            }

            if store.snapshot.eligibleFrames.isEmpty {
                emptyState
                    .padding(.horizontal, 16)
            } else if deckBufferMatchesCurrentProject && deckStageCache.buffer.lastRenderFailed && curatedDeckOutputs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(palette.secondaryText)
                    Text(fzL("carousel.build_failed"))
                        .font(FolioType.bodySemibold)
                        .foregroundStyle(palette.primaryText)
                    Button(fzL("carousel.rebuild")) {
                        deckStageCache.buffer.invalidateSignatureKeepingFrontBuffer()
                        refreshCuratedDeckIfNeeded()
                    }
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 40)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if totalPageCount == 0 {
                // Seamless handoff from streaming/unseal first-frame into multi-page stage:
                // Never flash a blank white screen while initial deck pages compose!
                let seedCG: CGImage? = store.latestImportedPreviewSeed ?? {
                    guard let firstTok = store.snapshot.userLockedCoverToken
                        ?? store.snapshot.coverAssetToken
                        ?? store.snapshot.eligibleFrames.first?.assetToken
                    else { return nil }
                    return LocalAssetStore.shared.loadDownsampledCGImage(for: firstTok, tier: .analysis)
                }()
                if let seedCG {
                    let maxW = max(160, availableSize.width - 32)
                    let maxH = max(160, availableSize.height - (hideFooterIndicator ? 24 : 58))
                    let cardW = min(maxW, (maxH * 0.75).rounded(.down))
                    let cardH = (cardW * (4.0 / 3.0)).rounded(.down)
                    VStack(spacing: 10) {
                        Spacer(minLength: 0)
                        ZStack(alignment: .bottom) {
                            Image(uiImage: UIImage(cgImage: seedCG))
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fill)
                                .frame(width: cardW, height: cardH)
                                .clipped()

                            HStack(spacing: cardW < 170 ? 6 : 8) {
                                FolioDarkroomDevelopingIndicator(color: palette.studioCopperInk, style: .compact)
                                Text(cardW < 170 ? fzL("carousel.building_short") : fzL("carousel.building_long"))
                                    .font(FolioType.mono)
                                    .foregroundStyle(palette.studioPrimaryInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, cardW < 170 ? 9 : 12)
                            .padding(.vertical, cardW < 170 ? 5 : 6)
                            .background(palette.studioOverlaySurface.opacity(0.84))
                            .clipShape(Capsule())
                            .padding(.bottom, cardW < 170 ? 10 : 14)
                        }
                        .frame(width: cardW, height: cardH)
                        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .stroke(palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.05), lineWidth: hairline)
                        )
                        .shadow(color: Color.black.opacity(palette.isDark ? 0.46 : 0.14), radius: 14, x: 0, y: 8)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 10) {
                        FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                        Text(fzL("carousel.building_short"))
                            .font(FolioType.mono)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if showContactSheet {
                contactSheetGridView
                    .transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    if let alert = store.fallbackAlert {
                        FallbackErrorCardView(alert: alert, palette: palette) {
                            store.dismissFallbackAlert()
                        }
                        .padding(.horizontal, 16)
                    }

                    Spacer(minLength: 0)

                    horizontalPagingDeckStage
                        .scaleEffect(reduceMotion ? 1.0 : max(0.84, min(1.04, pinchScale)))
                        .offset(y: shutterBounce ? 8 : 0)
                        .animation(
                            reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.65),
                            value: shutterBounce
                        )

                    if !hideFooterIndicator {
                        minimalUnifiedFooterRow
                            .transition(.opacity)
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .contentShape(Rectangle())
                .transition(.opacity)
                .onTapGesture {
                    onTapEmptyWall()
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            guard !isFramingPhoto, !isInlineTextActive else { return }
                            pinchScale = value
                        }
                        .onEnded { value in
                            guard !isFramingPhoto, !isInlineTextActive else {
                                pinchScale = 1.0
                                return
                            }
                            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                                pinchScale = 1.0
                                if value < 0.88 && totalPageCount > 1 {
                                    FolioHaptics.trigger(.detent)
                                    showContactSheet = true
                                }
                            }
                        }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page, value: showContactSheet)
        .onAppear {
            if deckBufferMatchesCurrentProject && deckStageCache.buffer.hasCommittedDeck {
                let restored = min(
                    max(0, deckStageCache.buffer.lastActiveSlideIndex),
                    max(0, deckStageCache.buffer.committedPageCount - 1)
                )
                activeSlideIndex = restored
            }
            refreshArtboardCoverIfNeeded()
            refreshCuratedDeckIfNeeded()
            refreshLegacyFlipVerificationIfNeeded()
            refreshPackCoverThumbnailsIfNeeded()
            onPageCounterChanged?(currentDisplayPage, verifiedPublishedPageCount)
            publishFlipEntryState()
        }
        .onDisappear {
            // Preserve parent-lifted committed deck cache across mode switches; only cancel in-flight tasks cleanly.
            deckStageCache.cancelActiveTask()
            deckStageCache.buffer.cancelInFlightKeepingCommitted()
            artboardCoverTask?.cancel()
            legacyVerifyTask?.cancel()
            deckFilmBlendTask?.cancel()
            deckFilmBlendInFlightKey = nil
            deckFilmBlendHoldResetTask?.cancel()
            heroPinFallbackResetTask?.cancel()
        }
        .onChange(of: isFilmDialActive) { _, active in
            if active {
                prepareActiveDeckPageFilmBlendIfNeeded()
            } else {
                deckFilmBlendTask?.cancel()
                deckFilmBlendInFlightKey = nil
                deckFilmBlendHoldResetTask?.cancel()
                deckFilmBlendHoldIntensity = nil
            }
        }
        .onChange(of: liveFilmBlendIntensity) { oldVal, newVal in
            if let newVal {
                deckFilmBlendHoldResetTask?.cancel()
                deckFilmBlendHoldIntensity = newVal
                prepareActiveDeckPageFilmBlendIfNeeded()
            } else if let oldVal {
                deckFilmBlendHoldIntensity = oldVal
                refreshCuratedDeckIfNeeded()
                deckFilmBlendHoldResetTask?.cancel()
                deckFilmBlendHoldResetTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 480_000_000)
                    guard !Task.isCancelled else { return }
                    if self.liveFilmBlendIntensity == nil {
                        self.deckFilmBlendHoldIntensity = nil
                    }
                }
            }
        }
        .onChange(of: deckStageCache.buffer.isRefreshingInBackground) { wasRefreshing, isRefreshing in
            if wasRefreshing && !isRefreshing {
                if liveFilmBlendIntensity == nil {
                    deckFilmBlendHoldIntensity = nil
                }
                if isHeroPinReorderingFeedback {
                    FolioHaptics.trigger(.detent)
                    withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                        isHeroPinReorderingFeedback = false
                        heroPinBreathingHigh = false
                    }
                    heroPinFallbackResetTask?.cancel()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            ArtboardNativeRenderer.shared.clearCaches()
            artboardCoverKey = nil
            activeFlipSnapshot = nil
            pendingWholeBookShareRequest = nil
            // Double-buffered font reload: keep current front buffer visible until refreshed pages swap in atomically!
            deckStageCache.invalidateForFontUpdate()
            legacyVerifySignature = nil
            legacyVerifiedImages = [:]
            refreshArtboardCoverIfNeeded()
            refreshCuratedDeckIfNeeded()
            refreshLegacyFlipVerificationIfNeeded()
        }
        .onChange(of: artboardCoverSignature) { _, _ in
            refreshArtboardCoverIfNeeded()
        }
        .onChange(of: curatedDeckSignature) { _, _ in
            pendingWholeBookShareRequest = nil
            refreshCuratedDeckIfNeeded()
        }
        .onChange(of: legacyDeckSignature) { _, _ in
            pendingWholeBookShareRequest = nil
            refreshLegacyFlipVerificationIfNeeded()
        }
        .onChange(of: isFramingPhoto) { _, _ in
            publishFlipEntryState()
        }
        .onChange(of: isInlineTextActive) { _, _ in
            publishFlipEntryState()
        }
        .onChange(of: flipPreviewRequestToken) { _, token in
            guard token != nil else { return }
            flipPreviewRequestToken = nil
            switch currentFlipEntryState {
            case .ready:
                openSeamlessFlipPreview(focusCrossSpread: false)
            case .attention(let firstBad):
                activeSlideIndex = firstBad
                showContactSheet = false
            case .refreshing:
                onShowToast(fzL("carousel.toast.updating"))
            case .preparing(let done, let total):
                onShowToast(fzL("carousel.toast.preparing", done, total))
            case .blockedByFraming:
                onShowToast(fzL("carousel.toast.finish_edit"))
            case .hidden:
                break
            }
        }
        .onChange(of: jumpToPageRequest) { _, targetPage in
            guard let targetPage else { return }
            jumpToPageRequest = nil
            activeSlideIndex = min(max(0, targetPage), max(0, totalPageCount - 1))
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                showContactSheet = false
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("FolioZeroDebugToggleSeamlessFlip"))) { note in
            let open = (note.userInfo?["open"] as? Bool) ?? false
            let focusSpread = (note.userInfo?["focusSpread"] as? Bool) ?? false
            if open {
                openSeamlessFlipPreview(focusCrossSpread: focusSpread)
            } else {
                activeFlipSnapshot = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("FolioZeroDebugStepDeckPage"))) { note in
            if let delta = note.userInfo?["delta"] as? Int {
                stepPage(by: delta)
            } else if let target = note.userInfo?["index"] as? Int, totalPageCount > 0 {
                let clamped = min(max(0, target), totalPageCount - 1)
                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.86)) {
                    activeSlideIndex = clamped
                }
            }
        }
        #endif
        .fullScreenCover(item: $activeFlipSnapshot, onDismiss: {
            if let req = pendingWholeBookShareRequest {
                pendingWholeBookShareRequest = nil
                onRequestShareWholeBook?(req)
            }
        }) { flipSnap in
            DeckSeamlessFlipPreviewView(
                snapshot: flipSnap,
                palette: palette,
                onClose: {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        activeFlipSnapshot = nil
                    }
                },
                onRequestShareWholeBook: { req in
                    pendingWholeBookShareRequest = req
                }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .onChange(of: totalPageCount) { _, newCount in
            if let idx = activeSlideIndex, newCount > 0, idx >= newCount {
                activeSlideIndex = 0
            }
            onPageCounterChanged?(currentDisplayPage, verifiedPublishedPageCount)
        }
        .onChange(of: activeSlideIndex) { oldVal, newVal in
            if deckBufferMatchesCurrentProject {
                deckStageCache.buffer.lastActiveSlideIndex = newVal ?? 0
            }
            if oldVal != nil, newVal != nil, oldVal != newVal {
                FolioHaptics.trigger(.detent)
                if isFilmDialActive || liveFilmBlendIntensity != nil {
                    prepareActiveDeckPageFilmBlendIfNeeded()
                }
            }
            onPageCounterChanged?(currentDisplayPage, verifiedPublishedPageCount)
        }
    }

    // MARK: - Full-Book Contact Sheet Grid (Paired Cross-Spreads + Cover / Closing Pin Controls)

    /// Identifies the editorial colophon plate (never mislabelled as an interior photo page).
    private func isColophonPage(at idx: Int) -> Bool {
        guard usesArtboardDeckStage, idx >= 0, idx < curatedDeckOutputs.count else { return false }
        let doc = curatedDeckOutputs[idx].document
        return doc.direction.axes.layout == "colophon" || doc.id.contains("_colophon_")
    }

    private var contactSheetItems: [ContactSheetGridItem] {
        if usesArtboardDeckStage && !curatedDeckOutputs.isEmpty {
            return RealPhotoArtboardEngine.buildContactSheetItems(from: curatedDeckOutputs)
        }
        let count = max(1, totalPageCount)
        return (0..<count).map { idx in
            let tok: String? = {
                if idx < slides.count { return slides[idx].frames.first?.assetToken }
                return nil
            }()
            return .singlePage(
                pageIndex: idx,
                primaryToken: tok,
                isCover: idx == 0,
                isClosing: idx == count - 1 && count >= 3
            )
        }
    }

    private enum ContactSheetRow: Identifiable {
        case singlePair(left: ContactSheetGridItem, right: ContactSheetGridItem?)
        case fullWidthSpread(leftPageIndex: Int, rightPageIndex: Int, assetToken: String)

        var id: String {
            switch self {
            case .singlePair(let l, let r):
                return "row_\(l.id)_\(r?.id ?? "none")"
            case .fullWidthSpread(let l, let r, _):
                return "row_spread_\(l)_\(r)"
            }
        }
    }

    private func buildContactSheetRows(from items: [ContactSheetGridItem]) -> [ContactSheetRow] {
        var rows: [ContactSheetRow] = []
        var pendingSingle: ContactSheetGridItem? = nil

        for item in items {
            switch item {
            case .crossSpreadPair(let l, let r, let tok):
                if let pending = pendingSingle {
                    rows.append(.singlePair(left: pending, right: nil))
                    pendingSingle = nil
                }
                rows.append(.fullWidthSpread(leftPageIndex: l, rightPageIndex: r, assetToken: tok))
            case .singlePage:
                if let pending = pendingSingle {
                    rows.append(.singlePair(left: pending, right: item))
                    pendingSingle = nil
                } else {
                    pendingSingle = item
                }
            }
        }
        if let pending = pendingSingle {
            rows.append(.singlePair(left: pending, right: nil))
        }
        return rows
    }

    private var contactSheetGridView: some View {
        let count = max(1, totalPageCount)
        let spacing: CGFloat = 12
        let horizontalPad: CGFloat = FolioChromeLayout.horizontalPadding
        let fullRowW = max(200, availableSize.width - horizontalPad * 2)
        let cellW = max(110, ((fullRowW - spacing) / 2.0).rounded(.down))
        let cellH = (cellW * (4.0 / 3.0)).rounded(.down)
        let spreadHalfW = (fullRowW * 0.5).rounded(.down)
        let spreadH = (spreadHalfW * (4.0 / 3.0)).rounded(.down)
        let currentIdx = min(max(0, activeSlideIndex ?? 0), max(0, count - 1))
        let currentDNA = dna
        let items = contactSheetItems
        let rows = buildContactSheetRows(from: items)
        let attentionPages = deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedAttentionPageIndices : []

        // Unified single top bar (`‹ 舞台 | 印样 · N 页 | 试翻`) owns navigation; zero redundant 2nd/3rd headers!
        return VStack(spacing: 10) {
            if !attentionPages.isEmpty {
                contactSheetAuditWarningBanner(attentionPages: attentionPages)
                    .padding(.horizontal, horizontalPad)
                    .padding(.top, 4)
            }

            ScrollViewReader { scrollProxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    if store.snapshot.eligibleFrames.count >= 2 {
                        contactSheetHeroPinBar(horizontalPad: horizontalPad)
                    }

                    ForEach(rows) { row in
                        Group {
                        switch row {
                        case .fullWidthSpread(let leftIdx, let rightIdx, let spreadToken):
                            contactSheetCrossSpreadCard(
                                leftIdx: leftIdx,
                                rightIdx: rightIdx,
                                assetToken: spreadToken,
                                halfW: spreadHalfW,
                                spreadH: spreadH,
                                currentIdx: currentIdx,
                                dna: currentDNA
                            )

                        case .singlePair(let leftItem, let rightItem):
                            if let rightItem {
                                HStack(alignment: .top, spacing: spacing) {
                                    contactSheetSingleCell(
                                        item: leftItem,
                                        cellW: cellW,
                                        cellH: cellH,
                                        currentIdx: currentIdx,
                                        dna: currentDNA
                                    )
                                    contactSheetSingleCell(
                                        item: rightItem,
                                        cellW: cellW,
                                        cellH: cellH,
                                        currentIdx: currentIdx,
                                        dna: currentDNA
                                    )
                                }
                            } else {
                                // S2-03: Center lone single page before a cross-spread (or final page) as a balanced spotlight plate
                                // instead of leaving an awkward half-screen dead void on the right!
                                let soloW = min(fullRowW * 0.62, (cellW * 1.18).rounded(.down))
                                let soloH = (soloW * (4.0 / 3.0)).rounded(.down)
                                HStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    contactSheetSingleCell(
                                        item: leftItem,
                                        cellW: soloW,
                                        cellH: soloH,
                                        currentIdx: currentIdx,
                                        dna: currentDNA
                                    )
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 8)
                                .background(palette.surface.opacity(palette.isDark ? 0.24 : 0.36))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(palette.border.opacity(0.65), lineWidth: hairline)
                                )
                            }
                        }
                        }
                        .id(row.id)
                    }
                }
                .padding(.horizontal, horizontalPad)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--folio-contact-sheet-scroll=bottom"),
                   let lastRowId = rows.last?.id
                {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        scrollProxy.scrollTo(lastRowId, anchor: .bottom)
                    }
                }
            }
            .onChange(of: rows.count) { _, _ in
                if ProcessInfo.processInfo.arguments.contains("--folio-contact-sheet-scroll=bottom"),
                   let lastRowId = rows.last?.id
                {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        scrollProxy.scrollTo(lastRowId, anchor: .bottom)
                    }
                }
            }
            #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .simultaneousGesture(
            MagnificationGesture()
                .onEnded { value in
                    if value > 1.12 {
                        FolioHaptics.trigger(.detent)
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                            showContactSheet = false
                        }
                    }
                }
        )
        .accessibilityIdentifier("multipage_contact_sheet_grid")
    }

    /// Restrained Darkroom + Developing Copper single-strip Soul Hero selector inside Contact Sheet.
    /// Allows 1-tap pinning / unpinning of ANY photo in the roll (including photos inside multi-photo interior pages)
    /// without opening a secondary modal, immediately re-anchoring cover, narrative opening, and roll grading.
    @ViewBuilder
    private func contactSheetHeroPinBar(horizontalPad: CGFloat) -> some View {
        let rosterFrames = RealPhotoArtboardEngine.resolvedCarouselFrames(for: store.snapshot)
        let pinnedToken = store.snapshot.userLockedCoverToken
        let activeHeroToken = pinnedToken
            ?? curatedDeckOutputs.first?.heroToken
            ?? store.snapshot.coverAssetToken

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(pinnedToken != nil ? palette.copperAccent : palette.secondaryText.opacity(0.45))
                    .frame(width: 5, height: 5)

                Text(fzL("carousel.hero.header"))
                    .font(FolioType.micro)
                    .tracking(0.6)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)

                if pinnedToken == nil {
                    Text(fzL("carousel.hero.tap_hint"))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if pinnedToken != nil {
                    Button {
                        FolioHaptics.trigger(.detent)
                        triggerHeroPinImmediateFeedback()
                        store.unpinArtboardHero()
                        onShowToast(fzL("carousel.hero.unpinned_toast"))
                    } label: {
                        Text(fzL("carousel.hero.restore_auto"))
                            .font(FolioType.micro)
                            .foregroundStyle(palette.copperAccent)
                            .frame(minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fzL("carousel.hero.restore_auto_a11y"))
                    .accessibilityIdentifier("contact_sheet_unpin_hero_button")
                } else {
                    Text(fzL("carousel.hero.auto_label"))
                        .font(FolioType.mono)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(rosterFrames.enumerated()), id: \.element.assetToken) { idx, frame in
                        let token = frame.assetToken
                        let isPinned = (pinnedToken == token)
                        let isCurrentAutoHero = (pinnedToken == nil && activeHeroToken == token)

                        Button {
                            FolioHaptics.trigger(.detent)
                            triggerHeroPinImmediateFeedback()
                            if isPinned {
                                store.unpinArtboardHero()
                                onShowToast(fzL("carousel.hero.unpinned_toast"))
                            } else {
                                store.pinArtboardHero(assetToken: token)
                                activeSlideIndex = 0
                                onShowToast(fzL("carousel.hero.pinned_toast"))
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                FolioAsyncAssetThumbnailView(
                                    assetToken: token,
                                    tier: .analysis,
                                    placeholderColor: palette.envelopeSurface
                                )
                                .frame(width: 46, height: 60)
                                .clipped()

                                if isPinned || isCurrentAutoHero {
                                    Circle()
                                        .fill(palette.copperAccent)
                                        .frame(width: isPinned ? 6 : 5, height: isPinned ? 6 : 5)
                                        .overlay(
                                            Circle().stroke(palette.studioStageBg.opacity(0.65), lineWidth: 1)
                                        )
                                        .padding(4)
                                }
                            }
                            .frame(width: 46, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                    .stroke(
                                        isPinned
                                            ? palette.copperAccent
                                            : (isCurrentAutoHero ? palette.copperAccent.opacity(0.48) : palette.border),
                                        lineWidth: isPinned ? 1.8 : (isCurrentAutoHero ? 1.0 : hairline)
                                    )
                            )
                        }
                        .buttonStyle(FolioPhotoPressStyle())
                        .accessibilityLabel(
                            isPinned
                                ? fzL("carousel.hero.thumb_pinned_a11y", idx + 1)
                                : fzL("carousel.hero.thumb_unpinned_a11y", idx + 1)
                        )
                        .accessibilityIdentifier("contact_sheet_hero_strip_\(idx)")
                    }
                }
                .padding(.vertical, 2)
            }
            .folioHorizontalEdgeFade(trailing: 16)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.surface.opacity(palette.isDark ? 0.68 : 0.82))
        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                .stroke(palette.border.opacity(0.85), lineWidth: hairline)
        )
        .accessibilityIdentifier("contact_sheet_hero_pin_bar")
    }

    private func contactSheetAuditWarningBanner(attentionPages: [Int]) -> some View {
        let firstBad = attentionPages[0]
        let summaryText: String = {
            if attentionPages.count == 1 {
                let audit = deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedAudits[firstBad] : nil
                if audit?.missingImage == true {
                    return fzL("carousel.attention.missing_single", firstBad + 1)
                }
                return fzL("carousel.attention.check_single", firstBad + 1)
            }
            let pageList = attentionPages.prefix(3).map { "\($0 + 1)" }.joined(separator: "、")
            return attentionPages.count > 3 ? fzL("carousel.attention.check_many", pageList, attentionPages.count) : fzL("carousel.attention.check_multi", pageList)
        }()

        return Button {
            activeSlideIndex = firstBad
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                showContactSheet = false
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.dangerText)
                Text(summaryText)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.dangerText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(fzL("carousel.attention.jump"))
                    .font(FolioType.micro)
                    .foregroundStyle(palette.dangerText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.dangerBg)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.dangerStroke, lineWidth: hairline)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("contact_sheet_audit_warning_banner")
    }

    @ViewBuilder
    private func contactSheetSingleCell(
        item: ContactSheetGridItem,
        cellW: CGFloat,
        cellH: CGFloat,
        currentIdx: Int,
        dna: CollectionStyleDNA
    ) -> some View {
        if case .singlePage(let idx, let primaryToken, let isCover, let isClosing) = item {
            let isCurrent = (idx == currentIdx)
            let isColophon = isColophonPage(at: idx)
            let isCoverLocked = primaryToken != nil && store.snapshot.userLockedCoverToken == primaryToken
            let isClosingLocked = primaryToken != nil && store.snapshot.userLockedClosingToken == primaryToken
            let pageAudit = deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedAudits[idx] : nil
            let isAttention = (pageAudit?.needsAttention == true) || failedDeckPageIndices.contains(idx)
            let attentionBadge = pageAudit?.badgeTitle ?? (failedDeckPageIndices.contains(idx) ? fzL("carousel.role.missing") : nil)
            let roleTag: String = {
                if isColophon { return fzL("carousel.role.colophon") }
                if isCover { return isCoverLocked ? fzL("carousel.role.hero") : fzL("carousel.role.cover") }
                if isClosing { return fzL("carousel.role.closing") }
                return fzL("carousel.role.interior")
            }()

            VStack(alignment: .leading, spacing: 2) {
                Button {
                    // Single tap on ANY single page returns directly to that page on stage!
                    activeSlideIndex = idx
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                        showContactSheet = false
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        contactSheetThumbnail(index: idx, width: cellW, height: cellH, dna: dna)
                            .frame(width: cellW, height: cellH)
                            .clipped()

                        let isCoverBreathing = isCover && (
                            isHeroPinReorderingFeedback
                                || (deckBufferMatchesCurrentProject && deckStageCache.buffer.isRefreshingInBackground)
                        )
                        if isCoverBreathing && attentionBadge == nil {
                            Circle()
                                .fill(palette.copperAccent)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(palette.surface.opacity(0.9), lineWidth: 1.0))
                                .scaleEffect(reduceMotion ? 1.0 : (heroPinBreathingHigh ? 1.25 : 0.85))
                                .padding(7)
                                .accessibilityIdentifier("contact_sheet_cover_pin_feedback_badge")
                        }

                        if let attentionBadge {
                            HStack(spacing: 3) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 8, weight: .bold))
                                Text(attentionBadge)
                                    .font(FolioType.micro)
                            }
                            .foregroundStyle(palette.dangerText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(palette.surface.opacity(0.94))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(palette.dangerStroke, lineWidth: hairline))
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(7)
                        }
                    }
                    .frame(width: cellW, height: cellH)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                            .stroke(
                                isAttention
                                    ? palette.dangerStroke
                                    : ((isCover && (isHeroPinReorderingFeedback || (deckBufferMatchesCurrentProject && deckStageCache.buffer.isRefreshingInBackground)))
                                        ? palette.copperAccent.opacity(reduceMotion ? 0.92 : (heroPinBreathingHigh ? 0.96 : 0.42))
                                        : (isCurrent ? palette.copperAccent : palette.border)),
                                lineWidth: (isCurrent || isAttention || (isCover && (isHeroPinReorderingFeedback || (deckBufferMatchesCurrentProject && deckStageCache.buffer.isRefreshingInBackground)))) ? 1.9 : hairline
                            )
                    )
                    .folioPrintShadow(isDark: palette.isDark)
                    .matchedGeometryEffect(id: "zine_page_\(idx)", in: contactSheetNamespace)
                }
                .buttonStyle(FolioPhotoPressStyle())

                // Fixed-height 32pt footer baseline guarantees pixel-exact alignment across pages with or without `...` menu!
                HStack(alignment: .center, spacing: 5) {
                    Text(String(format: "%02d", idx + 1))
                        .font(FolioType.monoSemibold)
                        .monospacedDigit()
                        .foregroundStyle(isAttention ? palette.dangerText : (isCurrent ? palette.copperAccent : palette.secondaryText))

                    if isCover && isCoverLocked && !isAttention {
                        Circle()
                            .fill(palette.copperAccent)
                            .frame(width: 4.5, height: 4.5)
                    }

                    Text(isAttention ? fzL("carousel.role.attention") : roleTag)
                        .font(FolioType.mono)
                        .lineLimit(1)
                        .foregroundStyle(
                            isAttention
                                ? palette.dangerText
                                : ((isCover || isClosing) ? palette.copperAccent : (isCurrent ? palette.primaryText : palette.secondaryText))
                        )

                    Spacer(minLength: 2)

                    if let token = primaryToken, totalPageCount >= 2 {
                        Menu {
                            if isCoverLocked {
                                Button {
                                    FolioHaptics.trigger(.detent)
                                    triggerHeroPinImmediateFeedback()
                                    store.unpinArtboardHero()
                                    onShowToast(fzL("carousel.hero.unpinned_toast"))
                                } label: {
                                    Label(fzL("carousel.menu.unpin_hero"), systemImage: "pin.slash")
                                }
                            } else {
                                Button {
                                    FolioHaptics.trigger(.detent)
                                    triggerHeroPinImmediateFeedback()
                                    store.pinArtboardHero(assetToken: token)
                                    activeSlideIndex = 0
                                    onShowToast(fzL("carousel.hero.pinned_toast"))
                                } label: {
                                    Label(fzL("carousel.menu.pin_hero"), systemImage: "pin.fill")
                                }
                            }

                            if isClosingLocked {
                                Button {
                                    store.unpinClosingAsset()
                                    onShowToast(fzL("carousel.toast.auto_closing"))
                                } label: {
                                    Label(fzL("carousel.menu.auto_closing"), systemImage: "bookmark.slash")
                                }
                            } else if !isClosing {
                                Button {
                                    store.setClosingAsset(assetToken: token)
                                    activeSlideIndex = max(0, totalPageCount - 1)
                                    onShowToast(fzL("carousel.toast.set_closing"))
                                } label: {
                                    Label(fzL("carousel.menu.set_closing"), systemImage: "bookmark.fill")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                                .frame(width: 32, height: 32, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(fzL("carousel.menu.page_more_a11y", idx + 1))
                        .accessibilityIdentifier("contact_sheet_page_more_\(idx)")
                    }
                }
                .frame(height: 32, alignment: .center)
                .padding(.horizontal, 2)
            }
            .frame(width: cellW)
            .contextMenu {
                if let token = primaryToken {
                    if isCoverLocked {
                        Button {
                            FolioHaptics.trigger(.detent)
                            store.unpinArtboardHero()
                            onShowToast(fzL("carousel.hero.unpinned_toast"))
                        } label: {
                            Label(fzL("carousel.menu.unpin_hero"), systemImage: "pin.slash")
                        }
                    } else {
                        Button {
                            FolioHaptics.trigger(.detent)
                            store.pinArtboardHero(assetToken: token)
                            activeSlideIndex = 0
                            onShowToast(fzL("carousel.hero.pinned_toast"))
                        } label: {
                            Label(fzL("carousel.menu.pin_hero"), systemImage: "pin.fill")
                        }
                    }

                    if isClosingLocked {
                        Button {
                            store.unpinClosingAsset()
                            onShowToast(fzL("carousel.toast.auto_closing"))
                        } label: {
                            Label(fzL("carousel.menu.auto_closing"), systemImage: "bookmark.slash")
                        }
                    } else if !isClosing {
                        Button {
                            store.setClosingAsset(assetToken: token)
                            activeSlideIndex = max(0, totalPageCount - 1)
                            onShowToast(fzL("carousel.toast.set_closing"))
                        } label: {
                            Label(fzL("carousel.menu.set_closing"), systemImage: "bookmark.fill")
                        }
                    }
                }

                Button {
                    activeSlideIndex = idx
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                        showContactSheet = false
                    }
                } label: {
                    Label(fzL("carousel.menu.jump_page", idx + 1), systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
            .accessibilityLabel(fzL("carousel.card.a11y", idx + 1, roleTag))
            .accessibilityIdentifier("contact_sheet_page_\(idx)")
        }
    }

    private func contactSheetCrossSpreadCard(
        leftIdx: Int,
        rightIdx: Int,
        assetToken: String,
        halfW: CGFloat,
        spreadH: CGFloat,
        currentIdx: Int,
        dna: CollectionStyleDNA
    ) -> some View {
        let isCurrent = (currentIdx == leftIdx || currentIdx == rightIdx)
        let isCoverLocked = (store.snapshot.userLockedCoverToken == assetToken)
        let leftAudit = deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedAudits[leftIdx] : nil
        let rightAudit = deckBufferMatchesCurrentProject ? deckStageCache.buffer.committedAudits[rightIdx] : nil
        let leftBad = (leftAudit?.needsAttention == true) || failedDeckPageIndices.contains(leftIdx)
        let rightBad = (rightAudit?.needsAttention == true) || failedDeckPageIndices.contains(rightIdx)
        let hasSpreadAttention = leftBad || rightBad
        let targetReturnIdx = leftBad ? leftIdx : (rightBad ? rightIdx : leftIdx)
        let totalW = halfW * 2

        // Independent left-half & right-half tap targets returning straight to left or right page (or problem side first)
        return VStack(alignment: .leading, spacing: 2) {
            ZStack {
                HStack(spacing: 0) {
                    Button {
                        activeSlideIndex = hasSpreadAttention ? targetReturnIdx : leftIdx
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                            showContactSheet = false
                        }
                    } label: {
                        contactSheetThumbnail(index: leftIdx, width: halfW, height: spreadH, dna: dna)
                            .frame(width: halfW, height: spreadH)
                            .clipped()
                            .matchedGeometryEffect(id: "zine_page_\(leftIdx)", in: contactSheetNamespace)
                    }
                    .buttonStyle(FolioPhotoPressStyle())
                    .accessibilityLabel(fzL("carousel.spread.left_a11y", leftIdx + 1))

                    Button {
                        activeSlideIndex = hasSpreadAttention ? targetReturnIdx : rightIdx
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                            showContactSheet = false
                        }
                    } label: {
                        contactSheetThumbnail(index: rightIdx, width: halfW, height: spreadH, dna: dna)
                            .frame(width: halfW, height: spreadH)
                            .clipped()
                            .matchedGeometryEffect(id: "zine_page_\(rightIdx)", in: contactSheetNamespace)
                    }
                    .buttonStyle(FolioPhotoPressStyle())
                    .accessibilityLabel(fzL("carousel.spread.right_a11y", rightIdx + 1))
                }

                // Tactile 1px book-spine gutter crease (Contact Sheet ONLY; forbidden in Flip Preview!)
                HStack(spacing: 0) {
                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.22)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 8, height: spreadH)

                    Rectangle()
                        .fill(Color.black.opacity(0.42))
                        .frame(width: 1, height: spreadH)

                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 6, height: spreadH)
                }
                .allowsHitTesting(false)

                if hasSpreadAttention {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text(fzL("carousel.attention.check_single", targetReturnIdx + 1))
                            .font(FolioType.micro)
                    }
                    .foregroundStyle(palette.dangerText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.surface.opacity(0.95))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.dangerStroke, lineWidth: hairline))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: totalW, height: spreadH)
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                    .stroke(
                        hasSpreadAttention
                            ? palette.dangerStroke
                            : (isCurrent ? palette.copperAccent : palette.border),
                        lineWidth: (isCurrent || hasSpreadAttention) ? 1.8 : hairline
                    )
            )
            .folioPrintShadow(isDark: palette.isDark)

            // Clean single-line editorial spread caption: `04–05 · 跨页` (zero duplicated page numbers or capsules)
            HStack(alignment: .center, spacing: 5) {
                Text(String(format: "%02d–%02d", leftIdx + 1, rightIdx + 1))
                    .font(FolioType.monoSemibold)
                    .monospacedDigit()
                    .foregroundStyle(hasSpreadAttention ? palette.dangerText : (isCurrent ? palette.copperAccent : palette.secondaryText))

                Text("·")
                    .font(FolioType.mono)
                    .foregroundStyle(palette.secondaryText.opacity(0.65))

                Text(hasSpreadAttention ? fzL("carousel.attention.check_single", targetReturnIdx + 1) : fzL("carousel.role.spread"))
                    .font(FolioType.mono)
                    .foregroundStyle(hasSpreadAttention ? palette.dangerText : palette.copperAccent)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Menu {
                    if isCoverLocked {
                        Button {
                            FolioHaptics.trigger(.detent)
                            store.unpinArtboardHero()
                            onShowToast(fzL("carousel.hero.unpinned_toast"))
                        } label: {
                            Label(fzL("carousel.menu.unpin_hero"), systemImage: "pin.slash")
                        }
                    } else {
                        Button {
                            FolioHaptics.trigger(.detent)
                            store.pinArtboardHero(assetToken: assetToken)
                            activeSlideIndex = 0
                            onShowToast(fzL("carousel.hero.pinned_toast"))
                        } label: {
                            Label(fzL("carousel.menu.pin_hero"), systemImage: "pin.fill")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 32, height: 32, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(fzL("carousel.spread.more_a11y"))
                .accessibilityIdentifier("contact_sheet_spread_more_\(leftIdx)_\(rightIdx)")
            }
            .frame(height: 32, alignment: .center)
            .padding(.horizontal, 2)
        }
        .contextMenu {
            if isCoverLocked {
                Button {
                    FolioHaptics.trigger(.detent)
                    store.unpinArtboardHero()
                    onShowToast(fzL("carousel.hero.unpinned_toast"))
                } label: {
                    Label(fzL("carousel.menu.unpin_hero"), systemImage: "pin.slash")
                }
            } else {
                Button {
                    FolioHaptics.trigger(.detent)
                    store.pinArtboardHero(assetToken: assetToken)
                    activeSlideIndex = 0
                    onShowToast(fzL("carousel.hero.pinned_toast"))
                } label: {
                    Label(fzL("carousel.menu.pin_hero"), systemImage: "pin.fill")
                }
            }
        }
        .accessibilityIdentifier("contact_sheet_spread_\(leftIdx)_\(rightIdx)")
    }

    @ViewBuilder
    private func contactSheetThumbnail(index idx: Int, width: CGFloat, height: CGFloat, dna: CollectionStyleDNA) -> some View {
        if usesArtboardDeckStage {
            if let pageUI = curatedDeckImages[idx] {
                Image(uiImage: pageUI)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(palette.envelopeSurface)
                    FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)
                }
            }
        } else if idx == 0, usesArtboardCover, let coverUI = artboardCoverImage {
            Image(uiImage: coverUI)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
        } else if idx < slides.count {
            let spec = EditorialPageSpec.build(for: slides[idx], dna: dna)
            let activeFilm = store.resolvedEffectiveFilmSetting()
            EditorialPageSpecCardView(
                spec: spec,
                cardWidth: width,
                monochromeAssets: store.snapshot.monochromeAssets,
                filmLUT: activeFilm.filmLUT,
                filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0,
                selectedAssetToken: nil,
                isComparingOriginal: false,
                tier: .analysis,
                isInteractive: false
            )
        } else {
            Rectangle().fill(palette.surface)
        }
    }

    // MARK: - Horizontal Page-by-Page Stage (Swipe Left/Right to Flip Pages; Style Pack Switching Lives Exclusively in Bottom Dial)

    private var horizontalPagingDeckStage: some View {
        // Reserve full vertical budget for shadow headroom (28pt) + VStack(spacing: 8) * 3 gaps (24pt) + >=44pt action bar
        let footerAllowance: CGFloat = hideFooterIndicator ? 46 : 98
        let maxH = max(120, availableSize.height - footerAllowance)
        let maxW = max(120, availableSize.width - 32)
        let cardWidth = min(maxW, (maxH * 0.75).rounded(.down))
        let cardH = (cardWidth * (4.0 / 3.0)).rounded(.down)
        let viewportW = max(160, availableSize.width)
        let viewportH = cardH + 28
        let currentDNA = dna

        return Group {
            if usesArtboardDeckStage {
                let pageDocs: [ArtboardDocument] = {
                    if let activeDeck = curatedDeck, !activeDeck.pages.isEmpty {
                        return activeDeck.pages
                    }
                    return curatedDeckOutputs.map(\.document)
                }()
                let renderCount = max(pageDocs.count, curatedDeck == nil ? totalPageCount : 0)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<renderCount, id: \.self) { idx in
                            let pageTitle = fzL("common.page_index", idx + 1)
                            HStack {
                                Spacer(minLength: 0)
                                deckPageCard(idx: idx, pageTitle: pageTitle, cardWidth: cardWidth, cardH: cardH)
                                    .matchedGeometryEffect(id: "zine_page_\(idx)", in: contactSheetNamespace)
                                Spacer(minLength: 0)
                            }
                            .frame(width: viewportW, height: viewportH)
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.96)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.84)
                            }
                            .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeSlideIndex)
                .scrollDisabled(isFramingPhoto)
                .frame(width: viewportW, height: viewportH)
                .accessibilityIdentifier("multipage_horizontal_deck_stage")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(slides.enumerated()), id: \.element.id) { idx, slide in
                            HStack {
                                Spacer(minLength: 0)
                                Group {
                                    if idx == 0, usesArtboardCover, let coverUI = artboardCoverImage {
                                        Image(uiImage: coverUI)
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFill()
                                            .frame(width: cardWidth, height: cardH)
                                            .clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                                            .shadow(
                                                color: Color.black.opacity(palette.isDark ? 0.55 : 0.22),
                                                radius: 26,
                                                x: 0,
                                                y: 14
                                            )
                                    } else {
                                        let spec = EditorialPageSpec.build(for: slide, dna: currentDNA)
                                        let activeFilm = store.resolvedEffectiveFilmSetting()
                                        EditorialPageSpecCardView(
                                            spec: spec,
                                            cardWidth: cardWidth,
                                            monochromeAssets: store.snapshot.monochromeAssets,
                                            filmLUT: activeFilm.filmLUT,
                                            filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0,
                                            selectedAssetToken: selectedAssetToken,
                                            isComparingOriginal: effectiveCompareOriginal,
                                            tier: .display,
                                            isInteractive: true,
                                            onTapFrame: { frame in
                                                withAnimation(.easeOut(duration: 0.2)) {
                                                    selectedAssetToken = (selectedAssetToken == frame.assetToken) ? nil : frame.assetToken
                                                }
                                            }
                                        )
                                    }
                                }
                                .matchedGeometryEffect(id: "zine_page_\(idx)", in: contactSheetNamespace)
                                Spacer(minLength: 0)
                            }
                            .frame(width: viewportW, height: viewportH)
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.96)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.84)
                            }
                            .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeSlideIndex)
                .scrollDisabled(isFramingPhoto)
                .frame(width: viewportW, height: viewportH)
                .accessibilityIdentifier("multipage_horizontal_deck_stage")
            }
        }
    }

    @ViewBuilder
    private func deckPageCard(idx: Int, pageTitle: String, cardWidth: CGFloat, cardH: CGFloat) -> some View {
        if let pageUI = curatedDeckImages[idx] {
            let output = idx < curatedDeckOutputs.count ? curatedDeckOutputs[idx] : nil
            let solvedDoc = curatedDeckReports[idx]?.document ?? output?.document
            let scaleX = cardWidth / RealPhotoArtboardEngine.canvasWidth
            let scaleY = cardH / RealPhotoArtboardEngine.canvasHeight
            let photoRects: [String: CGRect] = {
                guard let output, let doc = solvedDoc else { return [:] }
                return RealPhotoArtboardEngine.photoRectsByToken(in: doc, tokenMap: output.photoNodeTokenMap)
            }()
            let isCrossSpreadPage = (output?.crossSpreadRole != nil)

            ZStack(alignment: .topLeading) {
                if !effectiveCompareOriginal,
                   idx == (activeSlideIndex ?? 0),
                   let blendAlpha = effectiveDeckLiveFilmBlendAlpha(forPageIndex: idx),
                   let zeroImg = deckFilmBlendZeroImage,
                   let fullImg = deckFilmBlendFullImage
                {
                    ZStack {
                        Image(uiImage: zeroImg)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: cardWidth, height: cardH)
                            .clipped()
                        Image(uiImage: fullImg)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: cardWidth, height: cardH)
                            .clipped()
                            .opacity(min(1.0, max(0.0, blendAlpha)))
                    }
                    .accessibilityIdentifier("deck_live_film_gpu_blend")
                } else {
                    Image(uiImage: pageUI)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: cardWidth, height: cardH)
                        .clipped()
                        .opacity(effectiveCompareOriginal ? 0.14 : 1.0)
                        .animation(reduceMotion ? .none : .easeOut(duration: 0.16), value: effectiveCompareOriginal)
                }

                // P1-3: Multi-page per-slot original X-Ray compare (matches single-page stage; keeps every photo in place!)
                if effectiveCompareOriginal, let output {
                    ForEach(output.includedTokens, id: \.self) { token in
                        if let rect = photoRects[token] {
                            let viewRect = CGRect(
                                x: rect.minX * scaleX,
                                y: rect.minY * scaleY,
                                width: rect.width * scaleX,
                                height: rect.height * scaleY
                            )
                            ZStack {
                                FolioAsyncAssetThumbnailView(
                                    assetToken: token,
                                    tier: .display,
                                    priority: .userInitiated,
                                    placeholderColor: Color.clear
                                )
                                .frame(width: viewRect.width, height: viewRect.height)
                                .clipped()
                                Rectangle()
                                    .stroke(Color.white.opacity(0.80), lineWidth: 1.0)
                                    .frame(width: viewRect.width, height: viewRect.height)
                            }
                            .position(x: viewRect.midX, y: viewRect.midY)
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)

                    VStack {
                        Text(fzL("stage.compare_hold"))
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.studioPrimaryInk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.74))
                            .clipShape(Capsule())
                            .padding(.top, 12)
                        Spacer()
                    }
                    .frame(width: cardWidth, height: cardH)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // Selected photo copper highlight frame (non-framing state)
                if !effectiveCompareOriginal,
                   !isFramingPhoto,
                   let sel = selectedAssetToken,
                   let rect = photoRects[sel]
                {
                    let viewRect = CGRect(
                        x: rect.minX * scaleX,
                        y: rect.minY * scaleY,
                        width: rect.width * scaleX,
                        height: rect.height * scaleY
                    )
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .stroke(palette.copperAccent, lineWidth: 2.0)
                        .frame(width: viewRect.width, height: viewRect.height)
                        .position(x: viewRect.midX, y: viewRect.midY)
                        .allowsHitTesting(false)
                }

                // Tap & long-press layer (disabled during in-frame focus drag so drag stays uninterrupted)
                if !isFramingPhoto {
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: cardWidth, height: cardH)
                        .onTapGesture { pt in
                            let norm = CGPoint(
                                x: max(0, min(1, pt.x / max(1, cardWidth))),
                                y: max(0, min(1, pt.y / max(1, cardH)))
                            )
                            // Hit test strictly against solved document: editable text first (e.g. colophon dedication/author/title),
                            // then photo frame; tapping non-interactive wall area NEVER falls back to hero!
                            if let output,
                               let doc = solvedDoc,
                               let onTapEditableText,
                               let textHit = RealPhotoArtboardEngine.hitTestEditableText(
                                   atNormalizedPoint: norm,
                                   in: doc,
                                   bindingMap: output.textNodeBindingMap
                               )
                            {
                                selectedAssetToken = nil
                                onTapEditableText(textHit.target, textHit.currentText)
                            } else if let output,
                               let doc = solvedDoc,
                               let token = RealPhotoArtboardEngine.hitTestPhotoToken(
                                   atNormalizedPoint: norm,
                                   in: doc,
                                   tokenMap: output.photoNodeTokenMap
                               )
                            {
                                selectedAssetToken = (selectedAssetToken == token) ? nil : token
                            } else {
                                onTapEmptyWall()
                            }
                        }
                        .onLongPressGesture(
                            minimumDuration: 0.22,
                            maximumDistance: 16,
                            pressing: { pressing in
                                if pressing != isPeekingOriginal {
                                    withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                        isPeekingOriginal = pressing
                                    }
                                }
                            },
                            perform: {}
                        )
                }

                // In-frame copper focus drag overlay (100% shared with single-page stage)
                if !effectiveCompareOriginal,
                   isFramingPhoto,
                   let sel = selectedAssetToken,
                   let rect = photoRects[sel],
                   let output,
                   let assetMeta = output.assets[sel]
                {
                    let viewRect = CGRect(
                        x: rect.minX * scaleX,
                        y: rect.minY * scaleY,
                        width: rect.width * scaleX,
                        height: rect.height * scaleY
                    )
                    let framingOverride = store.snapshot.resolvedArtboardDraft().framingOverride(for: sel)
                    let autoCenter = RealPhotoArtboardStageView.computeAutoFocusCenter(
                        slotRect: rect,
                        asset: assetMeta,
                        hasFaces: !assetMeta.faces.isEmpty
                    )
                    ArtboardInFrameFocusOverlay(
                        assetToken: sel,
                        assetMeta: assetMeta,
                        manualGrade: store.snapshot.frames.first(where: { $0.assetToken == sel })?.manualGrade,
                        isMonochrome: store.isMonochrome(assetToken: sel),
                        viewRect: viewRect,
                        framingOverride: framingOverride,
                        autoFocusCenter: autoCenter,
                        crossSpreadRole: output.crossSpreadRole,
                        palette: palette,
                        onCommitFocus: { fx, fy in
                            let willExitSpread = isCrossSpreadPage && abs(fx - 0.5) > RealPhotoArtboardEngine.crossSpreadHorizontalFocusTolerance
                            if willExitSpread {
                                pendingLocatePhotoToken = sel
                                onShowToast(fzL("carousel.spread.split_toast"))
                            }
                            store.setPhotoFraming(.customFocus(x: fx, y: fy), forAssetToken: sel)
                        }
                    )
                }
            }
            .frame(width: cardWidth, height: cardH)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(
                        palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.05),
                        lineWidth: palette.isDark ? 1.0 : (1.0 / max(1.0, displayScale))
                    )
            )
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.46 : 0.14),
                radius: 14,
                x: 0,
                y: 8
            )
        } else if failedDeckPageIndices.contains(idx) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(palette.surface)
                .frame(width: cardWidth, height: cardH)
                .overlay(
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(palette.secondaryText)
                        Text(fzL("carousel.page.load_failed", idx + 1))
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                        Button(fzL("common.retry")) {
                            deckStageCache.buffer.invalidateSignatureKeepingFrontBuffer()
                            refreshCuratedDeckIfNeeded()
                        }
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.copperAccent)
                    }
                )
        } else {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(palette.surface)
                .frame(width: cardWidth, height: cardH)
                .overlay(
                    VStack(spacing: 8) {
                        FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                        Text(pageTitle)
                            .font(FolioType.mono)
                            .foregroundStyle(palette.secondaryText)
                    }
                )
        }
    }

    // MARK: - Centered-Anchor + Fixed-Width Multi-Page Stage Action Bar (`素棉日刊   ‹ 01/07 ⊞ 印样 ›   试翻`)

    private var minimalUnifiedFooterRow: some View {
        let flipState = currentFlipEntryState
        let hidePackName = availableSize.width < 385 || dynamicTypeSize >= .xLarge
        let sideWidth: CGFloat = hidePackName ? 68 : 78
        let pageLabel: String = {
            if totalPageCount > 0 {
                return String(format: "%02d/%02d", currentDisplayPage, totalPageCount)
            }
            return fzL("carousel.building_plain")
        }()

        return HStack(spacing: 4) {
            // Left slot: pack name (auto-hidden on compact width or large Dynamic Type to prevent touch-target collision)
            Group {
                if !hidePackName {
                    Text(activePack.displayName)
                        .font(FolioType.micro)
                        .tracking(FolioType.microTracking)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                } else {
                    Color.clear
                }
            }
            .frame(width: hidePackName ? 0 : sideWidth, height: 44, alignment: .leading)

            Spacer(minLength: 2)

            // Center slot: page step + contact-sheet button (guaranteed non-overlapping in HStack!)
            if totalPageCount > 1 {
                HStack(spacing: 0) {
                    Button {
                        stepPage(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(currentDisplayPage > 1 ? palette.primaryText : palette.secondaryText.opacity(0.32))
                            .frame(width: 34, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDisplayPage <= 1 || isFramingPhoto)
                    .accessibilityLabel(fzL("common.previous_page"))
                    .accessibilityIdentifier("multipage_footer_prev_button")

                    Button {
                        guard !isFramingPhoto, !isInlineTextActive else { return }
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                            showContactSheet = true
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(pageLabel)
                                .font(FolioType.labelMono)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                            Text(fzL("carousel.overview_btn"))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isFramingPhoto || isInlineTextActive)
                    .accessibilityLabel(fzL("carousel.page_counter_a11y", currentDisplayPage, totalPageCount))
                    .accessibilityIdentifier("multipage_footer_contact_sheet_button")

                    Button {
                        stepPage(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(currentDisplayPage < totalPageCount ? palette.primaryText : palette.secondaryText.opacity(0.32))
                            .frame(width: 34, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDisplayPage >= totalPageCount || isFramingPhoto)
                    .accessibilityLabel(fzL("common.next_page"))
                    .accessibilityIdentifier("multipage_footer_next_button")
                }
            }

            Spacer(minLength: 2)

            // Right slot: fixed-width Flip Preview slot (zero horizontal bounce, zero overlap!)
            Group {
                switch flipState {
                case .hidden, .blockedByFraming:
                    Color.clear
                case .preparing:
                    HStack(spacing: 4) {
                        Circle()
                            .fill(palette.copperAccent.opacity(0.72))
                            .frame(width: 4.5, height: 4.5)
                        Image(systemName: "book.pages")
                            .font(.system(size: 13, weight: .medium))
                        Text(fzL("stage.flip_cta"))
                            .font(FolioType.labelSemibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                    .foregroundStyle(palette.secondaryText.opacity(0.55))
                    .accessibilityLabel(fzL("stage.flip_preparing_a11y"))
                    .accessibilityIdentifier("multipage_footer_flip_preparing")
                case .refreshing:
                    Button {
                        onShowToast(fzL("carousel.toast.updating"))
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(palette.copperAccent)
                                .frame(width: 4.5, height: 4.5)
                            Image(systemName: "book.pages")
                                .font(.system(size: 13, weight: .medium))
                            Text(fzL("stage.flip_cta"))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .foregroundStyle(palette.copperAccent.opacity(0.48))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fzL("stage.flip_updating_a11y"))
                    .accessibilityIdentifier("multipage_footer_flip_refreshing")
                case .attention(let badIdx):
                    Button {
                        activeSlideIndex = badIdx
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text(fzL("common.page_index", badIdx + 1))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(palette.dangerText)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("multipage_footer_flip_attention")
                case .ready:
                    Button {
                        openSeamlessFlipPreview(focusCrossSpread: false)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "book.pages")
                                .font(.system(size: 13, weight: .medium))
                            Text(fzL("stage.flip_cta"))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .foregroundStyle(palette.copperAccent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fzL("stage.flip_open_book_a11y"))
                    .accessibilityIdentifier("multipage_footer_flip_button")
                }
            }
            .frame(minWidth: sideWidth, maxWidth: sideWidth, minHeight: 44, maxHeight: 44, alignment: .trailing)
        }
        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
        .frame(height: 44)
        .accessibilityIdentifier("multipage_stage_footer_row")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text(fzL("stage.all_hidden_canvas"))
                .font(FolioType.bodySemibold)
                .foregroundStyle(palette.primaryText)
            if !store.snapshot.culledFrames.isEmpty {
                Button(fzL("stage.restore_photos_count", store.snapshot.culledFrames.count)) {
                    onOpenUnselectedPool()
                }
                .font(FolioType.labelSemibold)
                .padding(.horizontal, 18)
                .frame(minHeight: 40)
                .background(palette.copperFill)
                .foregroundStyle(palette.copperAccent)
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
