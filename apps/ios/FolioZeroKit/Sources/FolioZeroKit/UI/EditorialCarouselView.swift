import SwiftUI

#if canImport(UIKit)
import UIKit

/// Shared single-source-of-truth 3:4 card renderer consuming `EditorialPageSpec`.
/// Renders identically in SwiftUI preview, home showcase gallery, and `DarkroomRenderer.exportEditorialCarouselBatch`.
public struct EditorialPageSpecCardView: View {
    public let spec: EditorialPageSpec
    public let cardWidth: CGFloat
    public let monochromeAssets: Set<String>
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
        selectedAssetToken: String? = nil,
        isComparingOriginal: Bool = false,
        tier: AssetRenderTier = .display,
        isInteractive: Bool = true,
        onTapFrame: ((SemanticFrame) -> Void)? = nil
    ) {
        self.spec = spec
        self.cardWidth = cardWidth
        self.monochromeAssets = monochromeAssets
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
                    placeholderHex: frame.dominantPalette.first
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
                        .accessibilityLabel("\(frame.sceneCategory.displayName)，轻点可换图或调整")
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

/// Unified Multi-Page Zine Stage (>=5 photos or curated deck):
/// - Vertical paging swipe (or clear page steppers) flips page-by-page across the entire zine
/// - Horizontal swipe switches across the 5 flagship `FolioStylePack` aesthetics (re-grading the whole book)
/// - Two-finger pinch-in (or tapping the top-bar monospaced `01 / 06` page counter) zooms out into the
///   full-book **Contact Sheet** grid; tapping any page zooms smoothly back onto the stage
public struct EditorialCarouselView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let availableSize: CGSize
    @Binding public var selectedAssetToken: String?
    @Binding public var isFramingPhoto: Bool
    @Binding public var showContactSheet: Bool
    public let isComparingOriginal: Bool
    public let shutterBounce: Bool
    public let hideFooterIndicator: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onTapEmptyWall: () -> Void
    public let onShowToast: (String) -> Void
    public let onPageCounterChanged: ((Int, Int?) -> Void)?
    public let onUpdateSuggestedTitles: (([String]) -> Void)?
    public let onUpdatePackThumbnails: (([FolioStylePack: UIImage]) -> Void)?
    public let onRequestArtboardDeckAIDirect: ((String?) -> Void)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var contactSheetNamespace
    @State private var activeSlideIndex: Int? = 0
    @State private var artboardCoverImage: UIImage?
    @State private var artboardCoverKey: String?
    @State private var artboardCoverTask: Task<Void, Never>?
    @State private var curatedDeckImages: [Int: UIImage] = [:]
    @State private var curatedDeckOutputs: [RealPhotoArtboardOutput] = []
    @State private var curatedDeckRenderKey: String?
    @State private var deckRenderGuard = DeckRenderRevisionGuard()
    @State private var deckRenderTask: Task<Void, Never>?
    @State private var failedDeckPageIndices: Set<Int> = []
    @State private var activeFlipSnapshot: DeckSeamlessFlipSnapshot? = nil
    @State private var didAutoOpenDebugFlip: Bool = false
    @State private var isPeekingOriginal: Bool = false
    @State private var pinchScale: CGFloat = 1.0
    @State private var packSwipeOffsetX: CGFloat = 0
    @State private var packCoverThumbs: [FolioStylePack: UIImage] = [:]
    @State private var packCoverThumbsSig: String?

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        availableSize: CGSize = CGSize(width: 400, height: 640),
        selectedAssetToken: Binding<String?>,
        isFramingPhoto: Binding<Bool> = .constant(false),
        showContactSheet: Binding<Bool> = .constant(false),
        isComparingOriginal: Bool = false,
        shutterBounce: Bool = false,
        hideFooterIndicator: Bool = false,
        onOpenFineTune: @escaping (String) -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onTapEmptyWall: @escaping () -> Void = {},
        onShowToast: @escaping (String) -> Void,
        onPageCounterChanged: ((Int, Int?) -> Void)? = nil,
        onUpdateSuggestedTitles: (([String]) -> Void)? = nil,
        onUpdatePackThumbnails: (([FolioStylePack: UIImage]) -> Void)? = nil,
        onRequestArtboardDeckAIDirect: ((String?) -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        self.availableSize = availableSize
        _selectedAssetToken = selectedAssetToken
        _isFramingPhoto = isFramingPhoto
        _showContactSheet = showContactSheet
        self.isComparingOriginal = isComparingOriginal
        self.shutterBounce = shutterBounce
        self.hideFooterIndicator = hideFooterIndicator
        self.onOpenFineTune = onOpenFineTune
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onTapEmptyWall = onTapEmptyWall
        self.onShowToast = onShowToast
        self.onPageCounterChanged = onPageCounterChanged
        self.onUpdateSuggestedTitles = onUpdateSuggestedTitles
        self.onUpdatePackThumbnails = onUpdatePackThumbnails
        self.onRequestArtboardDeckAIDirect = onRequestArtboardDeckAIDirect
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

    private var usesArtboardCover: Bool {
        !usesArtboardDeckStage && store.snapshot.resolvedArtboardDraft().useAsCarouselCover && !store.snapshot.eligibleFrames.isEmpty
    }

    private var artboardCoverSignature: String {
        "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(store.snapshot.resolvedArtboardDraft().draftSignature)|\(store.snapshot.userLockedCoverToken ?? "")"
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
            return "curated|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(deck.id)|\(pageIds)|\(store.snapshot.userLockedCoverToken ?? "")|\(store.snapshot.userLockedClosingToken ?? "")|\(draftSig)|\(gradesSig)"
        }
        if usesOfflineNativeDeck {
            let rosterSig = activeRoster.map(\.assetToken).joined(separator: ",")
            return "offline|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|n\(store.snapshot.eligibleFrames.count)|\(store.snapshot.userLockedCoverToken ?? "")|\(store.snapshot.userLockedClosingToken ?? "")|\(draftSig)|\(rosterSig)|\(gradesSig)"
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

    private func openSeamlessFlipPreview(focusCrossSpread: Bool = false) {
        guard usesArtboardDeckStage,
              deckRenderGuard.canOpenSeamlessFlip(
                  isFramingPhoto: isFramingPhoto,
                  availableImageIndices: Set(curatedDeckImages.keys)
              ),
              let snap = DeckSeamlessFlipSnapshot(
                  generation: deckRenderGuard.activeGeneration,
                  outputs: curatedDeckOutputs,
                  imagesByIndex: curatedDeckImages,
                  initialPageIndex: activeSlideIndex ?? 0,
                  focusCrossSpreadOnAppear: focusCrossSpread
              )
        else {
            return
        }
        FolioHaptics.trigger(.detent)
        activeFlipSnapshot = snap
    }

    private func refreshCuratedDeckIfNeeded() {
        guard usesArtboardDeckStage else {
            deckRenderTask?.cancel()
            deckRenderTask = nil
            deckRenderGuard.reset()
            curatedDeckImages = [:]
            curatedDeckOutputs = []
            curatedDeckRenderKey = nil
            failedDeckPageIndices = []
            activeFlipSnapshot = nil
            return
        }
        let sig = curatedDeckSignature
        guard sig != curatedDeckRenderKey || curatedDeckImages.isEmpty else { return }
        let snap = store.snapshot
        let targetPack = activePack
        let targetTripId = snap.tripId
        deckRenderTask?.cancel()
        let generation = deckRenderGuard.beginRender(signature: sig, pack: targetPack)
        curatedDeckImages = [:]
        curatedDeckOutputs = []
        failedDeckPageIndices = []
        activeFlipSnapshot = nil
        onPageCounterChanged?(1, resolvedRealPageCount)

        deckRenderTask = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return }
            guard let outputs = RealPhotoArtboardEngine.buildDeckOutputs(from: snap) else { return }
            guard !Task.isCancelled else { return }
            let canProceed = await MainActor.run { () -> Bool in
                guard !Task.isCancelled,
                      self.curatedDeckSignature == sig,
                      self.deckRenderGuard.commitPageCount(outputs.count, signature: sig, generation: generation)
                else {
                    return false
                }
                self.curatedDeckOutputs = outputs
                self.store.recordResolvedDeckPageCount(outputs.count, forProjectId: targetTripId)
                if let titles = outputs.first?.suggestedTitles, !titles.isEmpty {
                    self.onUpdateSuggestedTitles?(titles)
                }
                self.onPageCounterChanged?(self.currentDisplayPage, outputs.count)
                return true
            }
            guard canProceed else { return }

            // Stream each page onto the stage & Contact Sheet with full strict render audit preservation!
            for (idx, pageOut) in outputs.enumerated() {
                guard !Task.isCancelled else { return }
                let (strictCG, strictReport) = RealPhotoArtboardEngine.render(output: pageOut, scale: 0.78, strict: true)
                let fallbackCG: CGImage? = (strictCG == nil)
                    ? RealPhotoArtboardEngine.render(output: pageOut, scale: 0.78, strict: false).image
                    : nil
                let audit = DeckPageRenderAudit.evaluate(
                    pageIndex: idx,
                    strictImage: strictCG,
                    strictReport: strictReport,
                    fallbackImage: fallbackCG
                )
                let displayCG = strictCG ?? fallbackCG
                guard !Task.isCancelled else { return }
                let stillCurrent = await MainActor.run { () -> Bool in
                    guard !Task.isCancelled,
                          self.curatedDeckSignature == sig,
                          self.deckRenderGuard.commitPage(index: idx, audit: audit, signature: sig, generation: generation)
                    else {
                        return false
                    }
                    if let displayCG {
                        let pageUI = UIImage(cgImage: displayCG)
                        self.curatedDeckImages[idx] = pageUI
                        if idx == 0 && audit.isStrictVerified {
                            self.packCoverThumbs[targetPack] = pageUI
                            self.onUpdatePackThumbnails?(self.packCoverThumbs)
                        }
                    } else {
                        self.failedDeckPageIndices.insert(idx)
                    }
                    return true
                }
                if !stillCurrent { return }
            }
            await MainActor.run {
                guard !Task.isCancelled,
                      self.curatedDeckSignature == sig,
                      self.deckRenderGuard.canCommit(signature: sig, generation: generation)
                else { return }
                self.curatedDeckRenderKey = sig
                #if DEBUG
                if !self.didAutoOpenDebugFlip,
                   ProcessInfo.processInfo.arguments.contains("--folio-flip-preview=1")
                {
                    self.didAutoOpenDebugFlip = true
                    self.openSeamlessFlipPreview(focusCrossSpread: true)
                }
                #endif
            }
        }
    }

    private func refreshPackCoverThumbnailsIfNeeded() {
        let baseSig = "\(store.snapshot.tripId)|\(store.snapshot.userLockedCoverToken ?? "")|\(store.snapshot.eligibleFrames.count)"
        guard packCoverThumbsSig != baseSig else { return }
        packCoverThumbsSig = baseSig
        let baseSnap = store.snapshot
        Task.detached(priority: .utility) {
            var thumbs: [FolioStylePack: UIImage] = [:]
            for pack in FolioStylePack.allCases {
                guard !Task.isCancelled else { return }
                var s = baseSnap
                var d = s.resolvedArtboardDraft()
                d.stylePack = pack
                d.layoutKind = pack.primaryLayout
                d.toneVariantIndex = pack.defaultToneVariant
                s.artboardDraft = d
                s.curatedArtboardDocument = nil
                if let out = RealPhotoArtboardEngine.buildArtboard(from: s) {
                    let (cg, _) = RealPhotoArtboardEngine.render(output: out, scale: 0.28, strict: false, preferAnalysisTier: true)
                    if let cg {
                        thumbs[pack] = UIImage(cgImage: cg)
                    }
                }
            }
            await MainActor.run {
                guard self.packCoverThumbsSig == baseSig else { return }
                self.packCoverThumbs = thumbs
                self.onUpdatePackThumbnails?(thumbs)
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

    private func switchStylePackByDelta(_ delta: Int) {
        let all = FolioStylePack.allCases
        guard let idx = all.firstIndex(of: activePack) else { return }
        let nextIdx = (idx + delta + all.count) % all.count
        let nextPack = all[nextIdx]
        FolioHaptics.trigger(.detent)
        if !reduceMotion {
            packSwipeOffsetX = delta > 0 ? -18 : 18
            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                store.setStylePack(nextPack)
                packSwipeOffsetX = 0
            }
        } else {
            store.setStylePack(nextPack)
        }
    }

    private func stepPage(by delta: Int) {
        guard totalPageCount > 1 else { return }
        let current = activeSlideIndex ?? 0
        let next = min(max(0, current + delta), totalPageCount - 1)
        guard next != current else { return }
        FolioHaptics.trigger(.detent)
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.86)) {
            activeSlideIndex = next
        }
    }

    public var body: some View {
        ZStack {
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

            if store.snapshot.eligibleFrames.isEmpty {
                emptyState
                    .padding(.horizontal, 16)
            } else if totalPageCount == 0 {
                VStack(spacing: 10) {
                    ProgressView().tint(palette.copperAccent)
                    Text("正在编排多页画刊…")
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if showContactSheet {
                contactSheetGridView
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
            } else {
                VStack(spacing: 10) {
                    if let alert = store.fallbackAlert {
                        FallbackErrorCardView(alert: alert, palette: palette) {
                            store.dismissFallbackAlert()
                        }
                        .padding(.horizontal, 16)
                    }

                    Spacer(minLength: 0)

                    verticalPagingDeckStage
                        .scaleEffect(reduceMotion ? 1.0 : max(0.84, min(1.04, pinchScale)))
                        .offset(x: packSwipeOffsetX, y: shutterBounce ? 8 : 0)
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
                .onTapGesture {
                    onTapEmptyWall()
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            guard !isFramingPhoto else { return }
                            pinchScale = value
                        }
                        .onEnded { value in
                            guard !isFramingPhoto else {
                                pinchScale = 1.0
                                return
                            }
                            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.86)) {
                                pinchScale = 1.0
                                if value < 0.88 && totalPageCount > 1 {
                                    FolioHaptics.trigger(.detent)
                                    showContactSheet = true
                                }
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 32)
                        .onEnded { value in
                            guard !isFramingPhoto else { return }
                            let dx = value.translation.width
                            let dy = value.translation.height
                            guard abs(dx) > abs(dy) * 1.35 && abs(dx) > 48 else { return }
                            switchStylePackByDelta(dx < 0 ? 1 : -1)
                        }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86), value: showContactSheet)
        .onAppear {
            refreshArtboardCoverIfNeeded()
            refreshCuratedDeckIfNeeded()
            refreshPackCoverThumbnailsIfNeeded()
            onPageCounterChanged?(currentDisplayPage, resolvedRealPageCount)
        }
        .onDisappear {
            deckRenderTask?.cancel()
            artboardCoverTask?.cancel()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            ArtboardNativeRenderer.shared.clearCaches()
            artboardCoverKey = nil
            curatedDeckRenderKey = nil
            activeFlipSnapshot = nil
            deckRenderGuard.reset()
            curatedDeckImages = [:]
            failedDeckPageIndices = []
            refreshArtboardCoverIfNeeded()
            refreshCuratedDeckIfNeeded()
        }
        .onChange(of: artboardCoverSignature) { _, _ in
            refreshArtboardCoverIfNeeded()
        }
        .onChange(of: curatedDeckSignature) { _, _ in
            refreshCuratedDeckIfNeeded()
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
        #endif
        .fullScreenCover(item: $activeFlipSnapshot) { flipSnap in
            DeckSeamlessFlipPreviewView(
                snapshot: flipSnap,
                palette: palette,
                onClose: {
                    activeFlipSnapshot = nil
                }
            )
            .preferredColorScheme(palette.isDark ? .dark : .light)
        }
        .onChange(of: totalPageCount) { _, newCount in
            if let idx = activeSlideIndex, newCount > 0, idx >= newCount {
                activeSlideIndex = 0
            }
            onPageCounterChanged?(currentDisplayPage, resolvedRealPageCount)
        }
        .onChange(of: activeSlideIndex) { oldVal, newVal in
            if oldVal != nil, newVal != nil, oldVal != newVal {
                FolioHaptics.trigger(.detent)
            }
            onPageCounterChanged?(currentDisplayPage, resolvedRealPageCount)
        }
    }

    // MARK: - Full-Book Contact Sheet Grid (Paired Cross-Spreads + Cover / Closing Pin Controls)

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
        let selectedSingleItem: (pageIndex: Int, token: String, isCover: Bool, isClosing: Bool)? = {
            for item in items {
                if case .singlePage(let idx, let tok, let isCover, let isClosing) = item,
                   idx == currentIdx,
                   let tok, !tok.isEmpty
                {
                    return (idx, tok, isCover, isClosing)
                }
            }
            return nil
        }()

        let showPackChip = availableSize.width >= 390 && dynamicTypeSize < .accessibility1
        let attentionPages = deckRenderGuard.attentionPageIndices
        let canOpenFlip = usesArtboardDeckStage && deckRenderGuard.canOpenSeamlessFlip(
            isFramingPhoto: isFramingPhoto,
            availableImageIndices: Set(curatedDeckImages.keys)
        )
        let isStillRendering = usesArtboardDeckStage && !deckRenderGuard.isRenderComplete

        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(String(format: "印样总览 · %02d 页", count))
                    .font(FolioType.labelMono)
                    .monospacedDigit()
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)

                if showPackChip {
                    Text(activePack.displayName)
                        .font(FolioType.micro)
                        .tracking(FolioType.microTracking)
                        .foregroundStyle(palette.copperAccent)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(palette.copperFill)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                if usesArtboardDeckStage && count > 1 {
                    Button {
                        openSeamlessFlipPreview(focusCrossSpread: false)
                    } label: {
                        HStack(spacing: 4) {
                            if isStillRendering {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(palette.secondaryText)
                                Text("\(deckRenderGuard.completedPageCount)/\(count)")
                                    .font(FolioType.monoSemibold)
                                    .monospacedDigit()
                                    .lineLimit(1)
                            } else if !attentionPages.isEmpty {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("待核对")
                                    .font(FolioType.labelSemibold)
                                    .lineLimit(1)
                            } else {
                                Image(systemName: "book.pages")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("试翻")
                                    .font(FolioType.labelSemibold)
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(
                            canOpenFlip
                                ? palette.primaryText
                                : (!attentionPages.isEmpty ? palette.dangerText : palette.secondaryText)
                        )
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(
                            canOpenFlip
                                ? palette.surface
                                : (!attentionPages.isEmpty ? palette.dangerBg : palette.surface.opacity(0.65))
                        )
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(
                                    canOpenFlip
                                        ? palette.border
                                        : (!attentionPages.isEmpty ? palette.dangerStroke : palette.border.opacity(0.65)),
                                    lineWidth: hairline
                                )
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canOpenFlip)
                    .accessibilityLabel(
                        canOpenFlip
                            ? "打开全屏只读横滑试翻"
                            : (isStillRendering
                                ? "正在渲染整本页面，已完成 \(deckRenderGuard.completedPageCount) / \(count) 页"
                                : (!attentionPages.isEmpty ? "存在待核对页面，请先点击异常页检查" : "退出构图模式后可试翻"))
                    )
                    .accessibilityIdentifier("contact_sheet_flip_preview_button")
                }

                Button {
                    FolioHaptics.trigger(.detent)
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                        showContactSheet = false
                    }
                } label: {
                    Text("回舞台")
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                        .foregroundStyle(palette.copperAccent)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(palette.copperFill)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(palette.copperStroke, lineWidth: 1.0)
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("contact_sheet_close_button")
            }
            .padding(.horizontal, horizontalPad)
            .padding(.top, 2)

            // Strict audit warning banner when any page has missing image / fallback / unresolved violations
            if !attentionPages.isEmpty {
                contactSheetAuditWarningBanner(attentionPages: attentionPages)
                    .padding(.horizontal, horizontalPad)
            }

            // Selected single-page quick pin bar (设为封面 / 设为尾页 / 恢复自动排序)
            if let sel = selectedSingleItem, count >= 2 {
                contactSheetSelectedActionBar(
                    pageIndex: sel.pageIndex,
                    token: sel.token,
                    isCover: sel.isCover,
                    isClosing: sel.isClosing
                )
                .padding(.horizontal, horizontalPad)
            }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(rows) { row in
                        switch row {
                        case .fullWidthSpread(let leftIdx, let rightIdx, _):
                            contactSheetCrossSpreadCard(
                                leftIdx: leftIdx,
                                rightIdx: rightIdx,
                                halfW: spreadHalfW,
                                spreadH: spreadH,
                                currentIdx: currentIdx,
                                dna: currentDNA
                            )

                        case .singlePair(let leftItem, let rightItem):
                            HStack(alignment: .top, spacing: spacing) {
                                contactSheetSingleCell(
                                    item: leftItem,
                                    cellW: cellW,
                                    cellH: cellH,
                                    currentIdx: currentIdx,
                                    dna: currentDNA
                                )
                                if let rightItem {
                                    contactSheetSingleCell(
                                        item: rightItem,
                                        cellW: cellW,
                                        cellH: cellH,
                                        currentIdx: currentIdx,
                                        dna: currentDNA
                                    )
                                } else {
                                    Color.clear.frame(width: cellW, height: 1)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, horizontalPad)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .simultaneousGesture(
            MagnificationGesture()
                .onEnded { value in
                    if value > 1.12 {
                        FolioHaptics.trigger(.detent)
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                            showContactSheet = false
                        }
                    }
                }
        )
        .accessibilityIdentifier("multipage_contact_sheet_grid")
    }

    private func contactSheetSelectedActionBar(
        pageIndex: Int,
        token: String,
        isCover: Bool,
        isClosing: Bool
    ) -> some View {
        let isCoverLocked = (store.snapshot.userLockedCoverToken == token)
        let isClosingLocked = (store.snapshot.userLockedClosingToken == token)

        return HStack(spacing: 8) {
            Text(String(format: "第 %02d 页", pageIndex + 1))
                .font(FolioType.monoSemibold)
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)

            Button {
                FolioHaptics.trigger(.detent)
                if isCoverLocked {
                    store.unpinArtboardHero()
                    onShowToast("已恢复自动封面")
                } else {
                    store.setCoverAsset(assetToken: token)
                    activeSlideIndex = 0
                    onShowToast("已设为封面")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isCoverLocked ? "pin.slash.fill" : "pin.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(isCoverLocked ? "恢复自动封面" : (isCover ? "已为封面" : "设为封面"))
                        .font(FolioType.micro)
                }
                .foregroundStyle((isCover || isCoverLocked) ? palette.copperAccent : palette.primaryText)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background((isCover || isCoverLocked) ? palette.copperFill : palette.surface)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke((isCover || isCoverLocked) ? palette.copperAccent : palette.border, lineWidth: hairline)
                )
            }
            .buttonStyle(.plain)
            .disabled(isCover && !isCoverLocked)
            .accessibilityIdentifier("contact_sheet_pin_cover_button")

            Button {
                FolioHaptics.trigger(.detent)
                if isClosingLocked {
                    store.unpinClosingAsset()
                    onShowToast("已恢复自动尾页")
                } else {
                    store.setClosingAsset(assetToken: token)
                    activeSlideIndex = max(0, totalPageCount - 1)
                    onShowToast("已设为尾页")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isClosingLocked ? "bookmark.slash.fill" : "bookmark.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(isClosingLocked ? "恢复自动尾页" : (isClosing ? "已为尾页" : "设为尾页"))
                        .font(FolioType.micro)
                }
                .foregroundStyle((isClosing || isClosingLocked) ? palette.copperAccent : palette.primaryText)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background((isClosing || isClosingLocked) ? palette.copperFill : palette.surface)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke((isClosing || isClosingLocked) ? palette.copperAccent : palette.border, lineWidth: hairline)
                )
            }
            .buttonStyle(.plain)
            .disabled(isClosing && !isClosingLocked)
            .accessibilityIdentifier("contact_sheet_pin_closing_button")

            Spacer(minLength: 2)

            Button {
                FolioHaptics.trigger(.detent)
                activeSlideIndex = pageIndex
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                    showContactSheet = false
                }
            } label: {
                Text("查看")
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(palette.surface.opacity(0.75))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .accessibilityIdentifier("contact_sheet_selected_action_bar")
    }

    private func contactSheetAuditWarningBanner(attentionPages: [Int]) -> some View {
        let firstBad = attentionPages[0]
        let summaryText: String = {
            if attentionPages.count == 1 {
                let audit = deckRenderGuard.pageAudits[firstBad]
                if audit?.missingImage == true {
                    return "第 \(firstBad + 1) 页缺图待补"
                }
                return "第 \(firstBad + 1) 页待核对"
            }
            let pageList = attentionPages.prefix(3).map { "\($0 + 1)" }.joined(separator: "、")
            let suffix = attentionPages.count > 3 ? " 等 \(attentionPages.count) 页" : " 页"
            return "第 \(pageList)\(suffix)待核对"
        }()

        return Button {
            FolioHaptics.trigger(.detent)
            activeSlideIndex = firstBad
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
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
                Text("回该页检查 ›")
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
            let isCoverLocked = primaryToken != nil && store.snapshot.userLockedCoverToken == primaryToken
            let isClosingLocked = primaryToken != nil && store.snapshot.userLockedClosingToken == primaryToken
            let pageAudit = deckRenderGuard.pageAudits[idx]
            let isAttention = (pageAudit?.needsAttention == true) || failedDeckPageIndices.contains(idx)
            let attentionBadge = pageAudit?.badgeTitle ?? (failedDeckPageIndices.contains(idx) ? "缺图待补" : nil)
            let roleTag: String = {
                if isCover { return "封面" }
                if isClosing { return "尾页" }
                return "内页"
            }()

            Button {
                FolioHaptics.trigger(.detent)
                if isCurrent || isAttention {
                    activeSlideIndex = idx
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                        showContactSheet = false
                    }
                } else {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)) {
                        activeSlideIndex = idx
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        contactSheetThumbnail(index: idx, width: cellW, height: cellH, dna: dna)
                            .frame(width: cellW, height: cellH)
                            .clipped()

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

                        if isCover || isClosing {
                            HStack(spacing: 3) {
                                if isCoverLocked || isClosingLocked {
                                    Image(systemName: isCoverLocked ? "pin.fill" : "bookmark.fill")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                Text(roleTag)
                                    .font(FolioType.micro)
                            }
                            .foregroundStyle(palette.studioPrimaryInk)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(palette.copperAccent.opacity(0.92))
                            .clipShape(Capsule())
                            .padding(7)
                        }
                    }
                    .frame(width: cellW, height: cellH)
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .stroke(
                                isAttention
                                    ? palette.dangerStroke
                                    : (isCurrent ? palette.copperAccent : palette.border),
                                lineWidth: (isCurrent || isAttention) ? 2.0 : hairline
                            )
                    )
                    .shadow(
                        color: Color.black.opacity(palette.isDark ? 0.46 : 0.14),
                        radius: 10,
                        x: 0,
                        y: 5
                    )
                    .matchedGeometryEffect(id: "zine_page_\(idx)", in: contactSheetNamespace)

                    HStack(spacing: 6) {
                        Text(String(format: "%02d", idx + 1))
                            .font(FolioType.monoSemibold)
                            .monospacedDigit()
                            .foregroundStyle(isAttention ? palette.dangerText : (isCurrent ? palette.copperAccent : palette.secondaryText))
                        Text(isAttention ? "第 \(idx + 1) 页待核对" : roleTag)
                            .font(FolioType.micro)
                            .lineLimit(1)
                            .foregroundStyle(
                                isAttention
                                    ? palette.dangerText
                                    : ((isCover || isClosing) ? palette.copperAccent : (isCurrent ? palette.primaryText : palette.secondaryText))
                            )
                        Spacer()
                        if isCurrent {
                            Circle()
                                .fill(palette.copperAccent)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            .buttonStyle(FolioPhotoPressStyle())
            .contextMenu {
                if let token = primaryToken {
                    if isCoverLocked {
                        Button {
                            store.unpinArtboardHero()
                            onShowToast("已恢复自动封面")
                        } label: {
                            Label("恢复自动封面", systemImage: "pin.slash")
                        }
                    } else if !isCover {
                        Button {
                            store.setCoverAsset(assetToken: token)
                            activeSlideIndex = 0
                            onShowToast("已设为封面")
                        } label: {
                            Label("设为封面", systemImage: "pin.fill")
                        }
                    }

                    if isClosingLocked {
                        Button {
                            store.unpinClosingAsset()
                            onShowToast("已恢复自动尾页")
                        } label: {
                            Label("恢复自动尾页", systemImage: "bookmark.slash")
                        }
                    } else if !isClosing {
                        Button {
                            store.setClosingAsset(assetToken: token)
                            activeSlideIndex = max(0, totalPageCount - 1)
                            onShowToast("已设为尾页")
                        } label: {
                            Label("设为尾页", systemImage: "bookmark.fill")
                        }
                    }
                }

                Button {
                    activeSlideIndex = idx
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                        showContactSheet = false
                    }
                } label: {
                    Label("回到第 \(idx + 1) 页", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
            .accessibilityLabel("第 \(idx + 1) 页，\(roleTag)，点此选中或长按设为封面尾页")
            .accessibilityIdentifier("contact_sheet_page_\(idx)")
        }
    }

    private func contactSheetCrossSpreadCard(
        leftIdx: Int,
        rightIdx: Int,
        halfW: CGFloat,
        spreadH: CGFloat,
        currentIdx: Int,
        dna: CollectionStyleDNA
    ) -> some View {
        let isCurrent = (currentIdx == leftIdx || currentIdx == rightIdx)
        let leftAudit = deckRenderGuard.pageAudits[leftIdx]
        let rightAudit = deckRenderGuard.pageAudits[rightIdx]
        let leftBad = (leftAudit?.needsAttention == true) || failedDeckPageIndices.contains(leftIdx)
        let rightBad = (rightAudit?.needsAttention == true) || failedDeckPageIndices.contains(rightIdx)
        let hasSpreadAttention = leftBad || rightBad
        let targetReturnIdx = leftBad ? leftIdx : (rightBad ? rightIdx : leftIdx)
        let totalW = halfW * 2
        let spreadLabel = String(format: "跨页 · %02d–%02d", leftIdx + 1, rightIdx + 1)

        return Button {
            FolioHaptics.trigger(.detent)
            activeSlideIndex = targetReturnIdx
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                showContactSheet = false
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    HStack(spacing: 0) {
                        contactSheetThumbnail(index: leftIdx, width: halfW, height: spreadH, dna: dna)
                            .frame(width: halfW, height: spreadH)
                            .clipped()
                            .matchedGeometryEffect(id: "zine_page_\(leftIdx)", in: contactSheetNamespace)

                        contactSheetThumbnail(index: rightIdx, width: halfW, height: spreadH, dna: dna)
                            .frame(width: halfW, height: spreadH)
                            .clipped()
                            .matchedGeometryEffect(id: "zine_page_\(rightIdx)", in: contactSheetNamespace)
                    }

                    // Tactile 1px book-spine gutter crease with gentle inner shadow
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
                            Text("第 \(targetReturnIdx + 1) 页待核对")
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
                    }
                }
                .frame(width: totalW, height: spreadH)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .stroke(
                            hasSpreadAttention
                                ? palette.dangerStroke
                                : (isCurrent ? palette.copperAccent : palette.border),
                            lineWidth: (isCurrent || hasSpreadAttention) ? 2.2 : hairline
                        )
                )
                .shadow(
                    color: Color.black.opacity(palette.isDark ? 0.50 : 0.16),
                    radius: 12,
                    x: 0,
                    y: 6
                )

                HStack(spacing: 8) {
                    Text(String(format: "%02d–%02d", leftIdx + 1, rightIdx + 1))
                        .font(FolioType.monoSemibold)
                        .monospacedDigit()
                        .foregroundStyle(hasSpreadAttention ? palette.dangerText : (isCurrent ? palette.copperAccent : palette.secondaryText))

                    Text(hasSpreadAttention ? "第 \(targetReturnIdx + 1) 页待核对" : spreadLabel)
                        .font(FolioType.micro)
                        .foregroundStyle(hasSpreadAttention ? palette.dangerText : palette.copperAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(hasSpreadAttention ? palette.dangerBg : palette.copperFill)
                        .clipShape(Capsule())

                    Spacer()

                    Text(hasSpreadAttention ? "点此检查 ›" : "点此跳至跨页首页 ›")
                        .font(FolioType.micro)
                        .foregroundStyle(hasSpreadAttention ? palette.dangerText : palette.secondaryText)
                }
                .padding(.horizontal, 2)
            }
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel("\(spreadLabel)，点此跳转到跨页首页")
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
                    Rectangle().fill(palette.surface)
                    ProgressView().controlSize(.small).tint(palette.copperAccent)
                }
            }
        } else if idx == 0, usesArtboardCover, let coverUI = artboardCoverImage {
            Image(uiImage: coverUI)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
        } else if idx < slides.count {
            let spec = EditorialPageSpec.build(for: slides[idx], dna: dna)
            EditorialPageSpecCardView(
                spec: spec,
                cardWidth: width,
                monochromeAssets: store.snapshot.monochromeAssets,
                selectedAssetToken: nil,
                isComparingOriginal: false,
                tier: .analysis,
                isInteractive: false
            )
        } else {
            Rectangle().fill(palette.surface)
        }
    }

    // MARK: - Vertical Page-by-Page Stage (Swipe Vertically to Flip Pages, Swipe Horizontally to Switch 5 Style Packs)

    private var verticalPagingDeckStage: some View {
        // Reserve full vertical budget for viewport padding (12pt) + spacing (10pt) + footer (22pt) + breathing margin (8pt)
        let footerAllowance: CGFloat = hideFooterIndicator ? 20 : 52
        let maxH = max(120, availableSize.height - footerAllowance)
        let maxW = max(120, availableSize.width - 32)
        let cardWidth = min(maxW, (maxH * 0.75).rounded(.down))
        let cardH = (cardWidth * (4.0 / 3.0)).rounded(.down)
        let viewportH = cardH + 12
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

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 14) {
                        ForEach(0..<renderCount, id: \.self) { idx in
                            let pageTitle = idx < pageDocs.count ? pageDocs[idx].direction.title : "第 \(idx + 1) 页"
                            HStack {
                                Spacer(minLength: 0)
                                deckPageCard(idx: idx, pageTitle: pageTitle, cardWidth: cardWidth, cardH: cardH)
                                    .matchedGeometryEffect(id: "zine_page_\(idx)", in: contactSheetNamespace)
                                Spacer(minLength: 0)
                            }
                            .frame(height: viewportH)
                            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.96)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.80)
                            }
                            .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeSlideIndex)
                .scrollDisabled(isFramingPhoto)
                .frame(height: viewportH)
                .accessibilityIdentifier("multipage_vertical_deck_stage")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 14) {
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
                                        EditorialPageSpecCardView(
                                            spec: spec,
                                            cardWidth: cardWidth,
                                            monochromeAssets: store.snapshot.monochromeAssets,
                                            selectedAssetToken: selectedAssetToken,
                                            isComparingOriginal: effectiveCompareOriginal,
                                            tier: .display,
                                            isInteractive: true,
                                            onTapFrame: { frame in
                                                FolioHaptics.trigger(.detent)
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
                            .frame(height: viewportH)
                            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.96)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.80)
                            }
                            .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeSlideIndex)
                .scrollDisabled(isFramingPhoto)
                .frame(height: viewportH)
                .accessibilityIdentifier("multipage_vertical_deck_stage")
            }
        }
    }

    @ViewBuilder
    private func deckPageCard(idx: Int, pageTitle: String, cardWidth: CGFloat, cardH: CGFloat) -> some View {
        if let pageUI = curatedDeckImages[idx] {
            let output = idx < curatedDeckOutputs.count ? curatedDeckOutputs[idx] : nil
            let scaleX = cardWidth / RealPhotoArtboardEngine.canvasWidth
            let scaleY = cardH / RealPhotoArtboardEngine.canvasHeight
            let photoRects: [String: CGRect] = output.map {
                RealPhotoArtboardEngine.photoRectsByToken(in: $0.document, tokenMap: $0.photoNodeTokenMap)
            } ?? [:]

            ZStack(alignment: .topLeading) {
                Image(uiImage: pageUI)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: cardWidth, height: cardH)
                    .clipped()
                    .opacity(effectiveCompareOriginal ? 0.14 : 1.0)

                if effectiveCompareOriginal,
                   let output,
                   let origImg = LocalAssetStore.shared.loadDisplayUIImage(for: output.heroToken, tier: .display)
                {
                    Image(uiImage: origImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: cardWidth * 0.92, height: cardH * 0.92)
                        .position(x: cardWidth * 0.5, y: cardH * 0.5)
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
                        .shadow(color: Color.black.opacity(0.32), radius: 10, y: 4)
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
                            let token: String? = {
                                if let output {
                                    return RealPhotoArtboardEngine.hitTestPhotoToken(
                                        atNormalizedPoint: norm,
                                        in: output.document,
                                        tokenMap: output.photoNodeTokenMap
                                    ) ?? output.heroToken
                                }
                                return nil
                            }()
                            if let token {
                                FolioHaptics.trigger(.detent)
                                selectedAssetToken = (selectedAssetToken == token) ? nil : token
                            }
                        }
                        .onLongPressGesture(
                            minimumDuration: 0.22,
                            maximumDistance: 16,
                            pressing: { pressing in
                                if pressing != isPeekingOriginal {
                                    if pressing { FolioHaptics.trigger(.detent) }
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
                        viewRect: viewRect,
                        framingOverride: framingOverride,
                        autoFocusCenter: autoCenter,
                        palette: palette,
                        onCommitFocus: { fx, fy in
                            store.setPhotoFraming(.customFocus(x: fx, y: fy), forAssetToken: sel)
                        }
                    )
                }
            }
            .frame(width: cardWidth, height: cardH)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.55 : 0.22),
                radius: 26,
                x: 0,
                y: 14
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
                        Text("第 \(idx + 1) 页预览未加载成功")
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                        Button("重试") {
                            curatedDeckRenderKey = nil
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
                        ProgressView().tint(palette.copperAccent)
                        Text(pageTitle)
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                    }
                )
        }
    }

    // MARK: - Minimal Unified Footer: 5 Style-Pack Dots + Page Steppers & Contact-Sheet Toggle

    private var minimalUnifiedFooterRow: some View {
        HStack(spacing: 12) {
            // Left: Clean style-pack name (zero duplicate style dot counters)
            Text(activePack.displayName)
                .font(FolioType.micro)
                .tracking(FolioType.microTracking)
                .foregroundStyle(palette.secondaryText)

            if totalPageCount > 1 {
                HStack(spacing: 6) {
                    Button {
                        stepPage(by: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(currentDisplayPage > 1 ? palette.primaryText : palette.secondaryText.opacity(0.35))
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDisplayPage <= 1)
                    .accessibilityLabel("上一页")

                    Button {
                        FolioHaptics.trigger(.detent)
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                            showContactSheet = true
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 9, weight: .semibold))
                            Text("印样")
                                .font(FolioType.micro)
                        }
                        .foregroundStyle(palette.copperAccent)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 20)
                        .background(palette.copperFill)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看整本印样总览")

                    Button {
                        stepPage(by: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(currentDisplayPage < totalPageCount ? palette.primaryText : palette.secondaryText.opacity(0.35))
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDisplayPage >= totalPageCount)
                    .accessibilityLabel("下一页")
                }
            }
        }
        .frame(height: 22)
        .accessibilityIdentifier("multipage_stage_footer_row")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前画布里的照片都已收起")
                .font(FolioType.bodySemibold)
                .foregroundStyle(palette.primaryText)
            if !store.snapshot.culledFrames.isEmpty {
                Button("找回照片（\(store.snapshot.culledFrames.count)）") {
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
