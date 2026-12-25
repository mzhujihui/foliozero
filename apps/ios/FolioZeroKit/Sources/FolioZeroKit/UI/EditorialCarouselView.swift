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
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(hex: paper.borderHex), lineWidth: hairline)
        )
        .shadow(color: Color.black.opacity(paper.isDark ? 0.42 : 0.10), radius: 14, y: 6)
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

/// Format ②: Adaptive 3:4 Editorial Deck / Triptych Plate / Cinema Darkroom Studio.
/// 100% backed by `EditorialPageSpec` and `CollectionStyleDNA.paperTheme` (decoupled from device appearance).
public struct EditorialCarouselView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    @Binding public var selectedAssetToken: String?
    public let isComparingOriginal: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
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
    @State private var showAIDeckPromptSheet: Bool = false
    @State private var aiDeckPromptDraft: String = ""

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        selectedAssetToken: Binding<String?>,
        isComparingOriginal: Bool = false,
        onOpenFineTune: @escaping (String) -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void,
        onRequestArtboardDeckAIDirect: ((String?) -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        _selectedAssetToken = selectedAssetToken
        self.isComparingOriginal = isComparingOriginal
        self.onOpenFineTune = onOpenFineTune
        self.onOpenUnselectedPool = onOpenUnselectedPool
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

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
                .padding(.horizontal, metrics.horizontalMargin)
            }

            if totalPageCount == 0 {
                emptyState
                    .padding(.horizontal, metrics.horizontalMargin)
            } else {
                carouselHeader
                    .padding(.horizontal, metrics.horizontalMargin)

                carouselDeck

                if let onRequestArtboardDeckAIDirect {
                    aiDeckControlBar(trigger: onRequestArtboardDeckAIDirect)
                        .padding(.horizontal, metrics.horizontalMargin)
                }

                // Quiet unified linkage toggle: reuse the current freeform artboard as Slide 1 cover when in <5 legacy slide mode
                if !usesArtboardDeckStage && slides.count >= 2 && (activeSlideIndex ?? 0) == 0 {
                    HStack(spacing: 8) {
                        Image(systemName: usesArtboardCover ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(usesArtboardCover ? palette.copperAccent : palette.secondaryText)
                        Text("封面复用当前「画报」")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Button(usesArtboardCover ? "已开启" : "开启") {
                            FolioHaptics.selection()
                            store.setUseArtboardAsCarouselCover(!usesArtboardCover)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(usesArtboardCover ? palette.copperAccent : palette.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(usesArtboardCover ? palette.copperStroke : palette.border, lineWidth: 1.0 / max(1.0, displayScale))
                    )
                    .padding(.horizontal, metrics.horizontalMargin)
                }

                if totalPageCount > 1 {
                    pageIndicatorRow
                        .padding(.horizontal, metrics.horizontalMargin)
                }

                if extraAvailableCount > 0 {
                    Button {
                        FolioHaptics.selection()
                        onOpenUnselectedPool()
                    } label: {
                        HStack(spacing: 4) {
                            let summary = (curatedDeck == nil && slides.count == 1 && slides.first?.kind == .triptychPlate)
                                ? "已合成 1 张展板"
                                : "共 \(totalPageCount) 页"
                            Text("\(summary) · 另有 \(extraAvailableCount) 张可换")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 30)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, metrics.horizontalMargin)
                }

                OneTapStyleStripView(
                    store: store,
                    palette: palette,
                    onOpenFineTune: {
                        let pageIdx = min(max(0, activeSlideIndex ?? 0), max(0, totalPageCount - 1))
                        let pageToken = (pageIdx < curatedDeckOutputs.count)
                            ? curatedDeckOutputs[pageIdx].heroToken
                            : (pageIdx < slides.count ? slides[pageIdx].frames.first?.assetToken : nil)
                        let target = selectedAssetToken ?? pageToken ?? store.snapshot.coverAssetToken
                        if let target {
                            onOpenFineTune(target)
                        }
                    }
                )
                .padding(.horizontal, metrics.horizontalMargin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .sheet(isPresented: $showAIDeckPromptSheet) {
            aiDeckPromptSheetView
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Quiet Header (Zero Technical Jargon, Single Page Readout)

    private var carouselHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(headerTitle)
                .font(FolioFonts.chapterTitle())
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            if curatedDeck != nil {
                Text("· \(totalPageCount) 页自由现画")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.copperAccent)
                    .lineLimit(1)
            } else if usesOfflineNativeDeck {
                Text("· \(totalPageCount) 页原生画刊")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.copperAccent)
                    .lineLimit(1)
            } else if slides.count == 1, let first = slides.first, first.kind == .triptychPlate {
                Text("· \(first.frames.count) 张合图")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            } else {
                Text("· \(totalPageCount) 页")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isComparingOriginal {
                Text("原图")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.copperFill)
                    .foregroundStyle(palette.copperAccent)
                    .clipShape(Capsule())
            } else if totalPageCount > 1 {
                Text(String(format: "%02d / %02d", currentDisplayPage, totalPageCount))
                    .font(FolioFonts.indexMono())
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    // MARK: - Large-Scale 84% Screen-Width Paging Deck (Same PageSpec as Export)

    private var carouselDeck: some View {
        let cardWidth: CGFloat = totalPageCount == 1
            ? min(metrics.containerWidth * 0.82, 356)
            : min(metrics.containerWidth * 0.74, 316)
        let sidePad = max(metrics.horizontalMargin, (metrics.containerWidth - cardWidth) * 0.5)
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
                            let cardH = (cardWidth * (4.0 / 3.0)).rounded()
                            let pageTitle = idx < pageDocs.count ? pageDocs[idx].direction.title : "第 \(idx + 1) 页"
                            Group {
                                if let pageUI = curatedDeckImages[idx] {
                                    Image(uiImage: pageUI)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFill()
                                        .frame(width: cardWidth, height: cardH)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(palette.copperStroke, lineWidth: 1.0 / max(1.0, displayScale))
                                        )
                                        .shadow(color: Color.black.opacity(currentDNA.paperTheme.isDark ? 0.42 : 0.10), radius: 14, y: 6)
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
                                                FolioHaptics.selection()
                                                selectedAssetToken = (selectedAssetToken == token) ? nil : token
                                            }
                                        }
                                } else if failedDeckPageIndices.contains(idx) {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(palette.surface)
                                        .frame(width: cardWidth, height: cardH)
                                        .overlay(
                                            VStack(spacing: 8) {
                                                Image(systemName: "photo.badge.exclamationmark")
                                                    .font(.system(size: 20, weight: .light))
                                                    .foregroundStyle(palette.secondaryText)
                                                Text("第 \(idx + 1) 页预览未加载成功")
                                                    .font(.system(size: 12.5, weight: .medium))
                                                    .foregroundStyle(palette.secondaryText)
                                                Button("重试") {
                                                    curatedDeckRenderKey = nil
                                                    refreshCuratedDeckIfNeeded()
                                                }
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(palette.copperAccent)
                                            }
                                        )
                                } else {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(palette.surface)
                                        .frame(width: cardWidth, height: cardH)
                                        .overlay(
                                            VStack(spacing: 8) {
                                                ProgressView()
                                                Text(pageTitle)
                                                    .font(.system(size: 12.5, weight: .medium))
                                                    .foregroundStyle(palette.secondaryText)
                                            }
                                        )
                                }
                            }
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.94)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.86)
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
            } else if slides.count == 1, let onlySlide = slides.first {
                let spec = EditorialPageSpec.build(for: onlySlide, dna: currentDNA)
                HStack {
                    Spacer(minLength: 0)
                    EditorialPageSpecCardView(
                        spec: spec,
                        cardWidth: cardWidth,
                        monochromeAssets: store.snapshot.monochromeAssets,
                        selectedAssetToken: selectedAssetToken,
                        isComparingOriginal: isComparingOriginal,
                        tier: .display,
                        isInteractive: true,
                        onTapFrame: { frame in
                            FolioHaptics.selection()
                            withAnimation(.easeOut(duration: 0.2)) {
                                selectedAssetToken = (selectedAssetToken == frame.assetToken) ? nil : frame.assetToken
                            }
                        }
                    )
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(Array(slides.enumerated()), id: \.element.id) { idx, slide in
                            Group {
                                if idx == 0, usesArtboardCover, let coverUI = artboardCoverImage {
                                    let cardH = (cardWidth * (4.0 / 3.0)).rounded()
                                    Image(uiImage: coverUI)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFill()
                                        .frame(width: cardWidth, height: cardH)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(palette.copperStroke, lineWidth: 1.0 / max(1.0, displayScale))
                                        )
                                        .shadow(color: Color.black.opacity(currentDNA.paperTheme.isDark ? 0.42 : 0.10), radius: 14, y: 6)
                                } else {
                                    let spec = EditorialPageSpec.build(for: slide, dna: currentDNA)
                                    EditorialPageSpecCardView(
                                        spec: spec,
                                        cardWidth: cardWidth,
                                        monochromeAssets: store.snapshot.monochromeAssets,
                                        selectedAssetToken: selectedAssetToken,
                                        isComparingOriginal: isComparingOriginal,
                                        tier: .display,
                                        isInteractive: true,
                                        onTapFrame: { frame in
                                            FolioHaptics.selection()
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                selectedAssetToken = (selectedAssetToken == frame.assetToken) ? nil : frame.assetToken
                                            }
                                        }
                                    )
                                }
                            }
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.94)
                                    .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.86)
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
            }
        }
    }

    private func aiDeckControlBar(trigger: @escaping (String?) -> Void) -> some View {
        HStack(spacing: 8) {
            Button {
                FolioHaptics.selection()
                showAIDeckPromptSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                    Text(curatedDeck == nil ? "AI 自由现画多页刊" : "换个想法现画多页刊")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(palette.surface)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(palette.copperStroke, lineWidth: 1.0 / max(1.0, displayScale))
                )
            }
            .buttonStyle(.plain)

            if usesArtboardDeckStage {
                Button {
                    FolioHaptics.selection()
                    store.cycleArtboardToneVariant()
                } label: {
                    Text("换纸感")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 34)
                        .background(palette.surface)
                        .foregroundStyle(palette.secondaryText)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(palette.border, lineWidth: 1.0 / max(1.0, displayScale))
                        )
                }
                .buttonStyle(.plain)

                if usesOfflineNativeDeck {
                    Button {
                        FolioHaptics.selection()
                        let cur = store.snapshot.resolvedArtboardDraft().layoutKind
                        store.setArtboardLayoutKind(cur == .colorField ? .coverBleed : .colorField)
                    } label: {
                        Text("换封面风格")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 34)
                            .background(palette.surface)
                            .foregroundStyle(palette.secondaryText)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(palette.border, lineWidth: 1.0 / max(1.0, displayScale))
                            )
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        FolioHaptics.selection()
                        store.clearCuratedArtboardDeck()
                    } label: {
                        Text("切回离线版")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var aiDeckPromptSheetView: some View {
        let suggestions = [
            "独立画刊：封面大字穿插人像景深，内页留白对页与票根收尾",
            "暗调夜墨胶片集：高反差暗房质感，节奏克制",
            "建筑与街巷漫游手记：竖排宋体刊头 + 现场观察细线",
            "萌宠与日常拍立得活页手账：轻松温暖",
        ]
        return NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("大模型会基于每张照片的构图留白、人像前景景深与影调，直接为你现画整套 3:4 多页自由图元画刊（原图 0 字节离开手机），并同步写好小红书配文。")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)

                TextField("说说你想要的多页刊气质（留空则由 AI 读懂画面自由发挥）", text: $aiDeckPromptDraft, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(12)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { chip in
                            Button {
                                FolioHaptics.selection()
                                aiDeckPromptDraft = chip
                            } label: {
                                Text(chip)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(palette.surface)
                                    .foregroundStyle(palette.primaryText)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    FolioHaptics.lightImpact()
                    let submitted = aiDeckPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    showAIDeckPromptSheet = false
                    onRequestArtboardDeckAIDirect?(submitted.isEmpty ? nil : submitted)
                } label: {
                    Text("开始自由现画多页刊")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
            .padding(18)
            .navigationTitle("AI 自由现画多页刊")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var pageIndicatorRow: some View {
        HStack(spacing: 6) {
            Spacer()
            ForEach(0..<totalPageCount, id: \.self) { idx in
                let isCurrent = idx == (activeSlideIndex ?? 0)
                Capsule()
                    .fill(isCurrent ? palette.copperAccent : palette.border)
                    .frame(width: isCurrent ? 18 : 6, height: 4)
                    .animation(.easeOut(duration: 0.18), value: activeSlideIndex)
            }
            Spacer()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前画布里的照片都已收起")
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            if !store.snapshot.culledFrames.isEmpty {
                Button("找回照片（\(store.snapshot.culledFrames.count)）") {
                    onOpenUnselectedPool()
                }
                .font(FolioFonts.action())
                .padding(.horizontal, 18)
                .frame(minHeight: 42)
                .background(palette.ghostButtonBg)
                .foregroundStyle(palette.primaryText)
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}
#endif
