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

/// Format ②: Liberated Full-Screen Multi-Page Zine Stage (zero top clipping, unified with bottom 4-tab Dial Rail).
public struct EditorialCarouselView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let availableSize: CGSize
    @Binding public var selectedAssetToken: String?
    public let isComparingOriginal: Bool
    public let shutterBounce: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onTapEmptyWall: () -> Void
    public let onShowToast: (String) -> Void
    public let onRequestArtboardDeckAIDirect: ((String?) -> Void)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeSlideIndex: Int? = 0
    @State private var artboardCoverImage: UIImage?
    @State private var artboardCoverKey: String?
    @State private var curatedDeckImages: [Int: UIImage] = [:]
    @State private var curatedDeckOutputs: [RealPhotoArtboardOutput] = []
    @State private var curatedDeckRenderKey: String?
    @State private var failedDeckPageIndices: Set<Int> = []
    @State private var isPeekingOriginal: Bool = false

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        availableSize: CGSize = CGSize(width: 400, height: 640),
        selectedAssetToken: Binding<String?>,
        isComparingOriginal: Bool = false,
        shutterBounce: Bool = false,
        onOpenFineTune: @escaping (String) -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onTapEmptyWall: @escaping () -> Void = {},
        onShowToast: @escaping (String) -> Void,
        onRequestArtboardDeckAIDirect: ((String?) -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        self.availableSize = availableSize
        _selectedAssetToken = selectedAssetToken
        self.isComparingOriginal = isComparingOriginal
        self.shutterBounce = shutterBounce
        self.onOpenFineTune = onOpenFineTune
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onTapEmptyWall = onTapEmptyWall
        self.onShowToast = onShowToast
        self.onRequestArtboardDeckAIDirect = onRequestArtboardDeckAIDirect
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

    private var totalPageCount: Int {
        if let deck = curatedDeck, !deck.pages.isEmpty {
            return deck.pages.count
        }
        if usesOfflineNativeDeck {
            if !curatedDeckOutputs.isEmpty {
                return curatedDeckOutputs.count
            }
            return max(3, min(9, (store.snapshot.eligibleFrames.count + 1) / 2))
        }
        return slides.count
    }

    private var extraAvailableCount: Int {
        if usesArtboardDeckStage {
            let activeTokens = !curatedDeckOutputs.isEmpty
                ? Set(curatedDeckOutputs.flatMap(\.includedTokens))
                : RealPhotoArtboardEngine.activeCarouselTokens(for: store.snapshot)
            let overflowEligible = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }.count
            return overflowEligible + store.snapshot.culledFrames.count
        }
        let activeTokens = Set(slides.flatMap { $0.frames.map(\.assetToken) })
        let overflowEligible = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }.count
        return overflowEligible + store.snapshot.culledFrames.count
    }

    private var currentDisplayPage: Int {
        let idx = activeSlideIndex ?? 0
        return min(max(1, idx + 1), max(1, totalPageCount))
    }

    private var headerTitle: String {
        if let deckTitle = curatedDeck?.title.trimmingCharacters(in: .whitespacesAndNewlines), !deckTitle.isEmpty {
            return deckTitle
        }
        if let anchor = store.snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
            return anchor
        }
        if usesOfflineNativeDeck, let firstTitle = curatedDeckOutputs.first?.suggestedTitles.first, !firstTitle.isEmpty {
            return firstTitle
        }
        let trimmed = store.snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return store.snapshot.isBuiltInDemo ? BuiltInFixtures.defaultDemoTitle : "这组画刊"
    }

    private var usesArtboardCover: Bool {
        !usesArtboardDeckStage && store.snapshot.resolvedArtboardDraft().useAsCarouselCover && !store.snapshot.eligibleFrames.isEmpty
    }

    private var artboardCoverSignature: String {
        "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(store.snapshot.resolvedArtboardDraft().draftSignature)|\(store.snapshot.userLockedCoverToken ?? "")"
    }

    private var curatedDeckSignature: String {
        let draftSig = store.snapshot.resolvedArtboardDraft().draftSignature
        let gradesSig = store.snapshot.eligibleFrames.prefix(RealPhotoArtboardEngine.offlineDeckMaxPhotoCount).map { f in
            let g = f.manualGrade ?? .neutral
            let mono = store.snapshot.monochromeAssets.contains(f.assetToken) ? 1 : 0
            return "\(f.assetToken):\(mono):\(g.tempDeltaK):\(Int(g.contrast * 100)):\(Int(g.fade * 100))"
        }.joined(separator: ",")
        if let deck = curatedDeck, !deck.pages.isEmpty {
            let pageIds = deck.pages.map(\.id).joined(separator: ",")
            return "curated|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(deck.id)|\(pageIds)|\(store.snapshot.userLockedCoverToken ?? "")|\(draftSig)|\(gradesSig)"
        }
        if usesOfflineNativeDeck {
            let orderSig = store.snapshot.activeCarouselOrder.joined(separator: ",")
            return "offline|\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|n\(store.snapshot.eligibleFrames.count)|\(store.snapshot.userLockedCoverToken ?? "")|\(draftSig)|\(orderSig)|\(gradesSig)"
        }
        return "none"
    }

    private func refreshArtboardCoverIfNeeded() {
        guard usesArtboardCover else { return }
        let sig = artboardCoverSignature
        guard sig != artboardCoverKey || artboardCoverImage == nil else { return }
        let snap = store.snapshot
        Task.detached(priority: .userInitiated) {
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else { return }
            var (cg, _) = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: true)
            if cg == nil {
                cg = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: false).image
            }
            let ui = cg.map { UIImage(cgImage: $0) }
            await MainActor.run {
                if let ui {
                    self.artboardCoverImage = ui
                    self.artboardCoverKey = sig
                }
            }
        }
    }

    private func refreshCuratedDeckIfNeeded() {
        guard usesArtboardDeckStage else {
            curatedDeckImages = [:]
            curatedDeckOutputs = []
            curatedDeckRenderKey = nil
            failedDeckPageIndices = []
            return
        }
        let sig = curatedDeckSignature
        guard sig != curatedDeckRenderKey || curatedDeckImages.isEmpty else { return }
        let snap = store.snapshot
        failedDeckPageIndices = []
        Task.detached(priority: .userInitiated) {
            guard let outputs = RealPhotoArtboardEngine.buildDeckOutputs(from: snap) else { return }
            var rendered: [Int: UIImage] = [:]
            var failed: Set<Int> = []
            for (idx, pageOut) in outputs.enumerated() {
                var (cg, _) = RealPhotoArtboardEngine.render(output: pageOut, scale: 0.85, strict: true)
                if cg == nil {
                    cg = RealPhotoArtboardEngine.render(output: pageOut, scale: 0.85, strict: false).image
                }
                if let cg {
                    rendered[idx] = UIImage(cgImage: cg)
                } else {
                    failed.insert(idx)
                }
            }
            await MainActor.run {
                self.curatedDeckOutputs = outputs
                self.curatedDeckImages = rendered
                self.failedDeckPageIndices = failed
                self.curatedDeckRenderKey = sig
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

            VStack(spacing: 8) {
                if let alert = store.fallbackAlert {
                    FallbackErrorCardView(alert: alert, palette: palette) {
                        store.dismissFallbackAlert()
                    }
                    .padding(.horizontal, 16)
                }

                if totalPageCount == 0 {
                    emptyState
                        .padding(.horizontal, 16)
                } else {
                    Spacer(minLength: 0)

                    carouselHeader
                        .padding(.horizontal, 26)

                    carouselDeck
                        .offset(y: shutterBounce ? 8 : 0)
                        .animation(
                            reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.65),
                            value: shutterBounce
                        )

                    minimalCarouselFooterRow

                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                onTapEmptyWall()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            refreshArtboardCoverIfNeeded()
            refreshCuratedDeckIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            ArtboardNativeRenderer.shared.clearCaches()
            artboardCoverKey = nil
            curatedDeckRenderKey = nil
            refreshArtboardCoverIfNeeded()
            refreshCuratedDeckIfNeeded()
        }
        .onChange(of: artboardCoverSignature) { _, _ in
            refreshArtboardCoverIfNeeded()
        }
        .onChange(of: curatedDeckSignature) { _, _ in
            refreshCuratedDeckIfNeeded()
        }
        .onChange(of: totalPageCount) { _, newCount in
            if let idx = activeSlideIndex, idx >= newCount {
                activeSlideIndex = 0
            }
        }
        .onChange(of: activeSlideIndex) { oldVal, newVal in
            if oldVal != nil, newVal != nil, oldVal != newVal {
                FolioHaptics.trigger(.detent)
            }
        }
    }

    // MARK: - Quiet Single-Line Header (Always Fully Visible Inside Safe Area, Zero Top Clipping)

    private var carouselHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(headerTitle)
                .font(FolioType.bodySemibold)
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            if effectiveCompareOriginal {
                Text("原片对照")
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.copperFill)
                    .foregroundStyle(palette.copperAccent)
                    .clipShape(Capsule())
            } else {
                Text(String(format: "%02d / %02d", currentDisplayPage, max(1, totalPageCount)))
                    .font(FolioType.monoSemibold)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .frame(height: 24)
        .accessibilityIdentifier("carousel_stage_header")
    }

    // MARK: - Liberated Full-Screen Paging Deck (Height-Constrained, Zero Top Clipping)

    private var carouselDeck: some View {
        let headerAndFooterAllowance: CGFloat = 68
        let maxH = max(260, availableSize.height - headerAndFooterAllowance)
        let maxW: CGFloat = totalPageCount == 1
            ? max(220, availableSize.width - 32)
            : max(220, availableSize.width - 52)
        let cardWidth = min(maxW, (maxH * 0.75).rounded(.down))
        let cardH = (cardWidth * (4.0 / 3.0)).rounded(.down)
        let sidePad = max(16, (availableSize.width - cardWidth) * 0.5)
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
                    LazyHStack(spacing: 14) {
                        ForEach(0..<renderCount, id: \.self) { idx in
                            let pageTitle = idx < pageDocs.count ? pageDocs[idx].direction.title : "第 \(idx + 1) 页"
                            Group {
                                if let pageUI = curatedDeckImages[idx] {
                                    ZStack {
                                        Image(uiImage: pageUI)
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFill()
                                            .frame(width: cardWidth, height: cardH)
                                            .clipped()
                                            .opacity(effectiveCompareOriginal ? 0.14 : 1.0)

                                        if effectiveCompareOriginal,
                                           idx < curatedDeckOutputs.count,
                                           let origImg = LocalAssetStore.shared.loadDisplayUIImage(for: curatedDeckOutputs[idx].heroToken, tier: .display)
                                        {
                                            Image(uiImage: origImg)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: cardWidth * 0.92, height: cardH * 0.92)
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
                                    .contentShape(Rectangle())
                                    .onTapGesture { pt in
                                        let norm = CGPoint(
                                            x: max(0, min(1, pt.x / max(1, cardWidth))),
                                            y: max(0, min(1, pt.y / max(1, cardH)))
                                        )
                                        let token: String? = {
                                            if idx < curatedDeckOutputs.count {
                                                let out = curatedDeckOutputs[idx]
                                                return RealPhotoArtboardEngine.hitTestPhotoToken(
                                                    atNormalizedPoint: norm,
                                                    in: out.document,
                                                    tokenMap: out.photoNodeTokenMap
                                                ) ?? out.heroToken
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
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.95)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.84)
                            }
                            .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, sidePad)
                    .padding(.vertical, 6)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeSlideIndex)
                .frame(height: cardH + 12)
            } else if slides.count == 1, let onlySlide = slides.first {
                let spec = EditorialPageSpec.build(for: onlySlide, dna: currentDNA)
                HStack {
                    Spacer(minLength: 0)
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
                    .onLongPressGesture(
                        minimumDuration: 0.22,
                        maximumDistance: 16,
                        pressing: { pressing in
                            if pressing != isPeekingOriginal {
                                if pressing { FolioHaptics.trigger(.detent) }
                                isPeekingOriginal = pressing
                            }
                        },
                        perform: {}
                    )
                    Spacer(minLength: 0)
                }
                .frame(height: cardH + 12)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(Array(slides.enumerated()), id: \.element.id) { idx, slide in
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
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.95)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.84)
                            }
                            .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, sidePad)
                    .padding(.vertical, 6)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeSlideIndex)
                .frame(height: cardH + 12)
            }
        }
    }

    private var minimalCarouselFooterRow: some View {
        HStack(spacing: 10) {
            if totalPageCount > 1 {
                HStack(spacing: 5) {
                    ForEach(0..<totalPageCount, id: \.self) { idx in
                        let isCurrent = idx == (activeSlideIndex ?? 0)
                        Capsule()
                            .fill(isCurrent ? palette.copperAccent : palette.secondaryText.opacity(0.35))
                            .frame(width: isCurrent ? 14 : 5, height: 5)
                            .animation(reduceMotion ? .none : .easeOut(duration: 0.18), value: activeSlideIndex)
                    }
                }
            }

            Text(activePack.displayName)
                .font(FolioType.micro)
                .tracking(FolioType.microTracking)
                .foregroundStyle(palette.secondaryText)
        }
        .frame(height: 18)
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
