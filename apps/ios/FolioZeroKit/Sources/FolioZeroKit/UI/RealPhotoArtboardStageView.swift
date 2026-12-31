import SwiftUI

#if canImport(UIKit)
import UIKit

/// Pending photo swap confirmation when the replaced photo carries a user-written bound note.
public struct PendingNoteSwapPrompt: Identifiable, Equatable {
    public let id = UUID()
    public let oldToken: String
    public let newToken: String
    public let existingNote: String

    public init(oldToken: String, newToken: String, existingNote: String) {
        self.oldToken = oldToken
        self.newToken = newToken
        self.existingNote = existingNote
    }
}

/// Full-bleed Gallery Stage for single-page posters.
/// - Liberated 3:4 canvas (no 342pt cap, 16pt wall breathing margin, crisp 2pt print corners, gallery drop shadow)
/// - 4%–6% ambient color halo derived from the hero photo's dominant tone
/// - Horizontal paging swipe across the 5 flagship `FolioStylePack` blind-box styles with adjacent pre-render cache
/// - Intuitive stage gestures:
///   * Long-press anywhere -> live un-graded original X-Ray peek
///   * Tap text on canvas -> copper box highlight + bottom dial switches to「文字」
///   * Tap photo on canvas -> subtle lift + copper frame + bottom dial switches to photo quick actions
///   * Tap empty wall -> dismisses selection & collapses dial rail
public struct RealPhotoArtboardStageView: View {
    @ObservedObject public var store: SurfaceStore
    public var deckStageCache: DeckStageRenderCache?
    public let palette: DarkroomPalette
    public let availableSize: CGSize
    @Binding public var selectedAssetToken: String?
    @Binding public var isFramingPhoto: Bool
    public let highlightedTextTarget: ArtboardEditableTextTarget?
    public let isComparingOriginal: Bool
    public let isFilmDialActive: Bool
    public let liveFilmBlendIntensity: Double?
    public let suppressAmbientGlow: Bool
    public let isDialExpanded: Bool
    public let shutterBounce: Bool
    public let hideFooterIndicator: Bool
    public let onTapEditableText: (ArtboardEditableTextTarget, String) -> Void
    public let onTapEmptyWall: () -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onUpdateSuggestedTitles: ([String]) -> Void
    public let onUpdatePackThumbnails: ([FolioStylePack: UIImage]) -> Void
    public let onUpdateIncludedTokens: ([String]) -> Void
    public let onCancelStreamingImport: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    // Flagship 5-pack swipe carousel cache & state
    @State private var scrolledPack: FolioStylePack?
    @State private var isProgrammaticPackSync: Bool = false
    @State private var pendingPackSettleTask: Task<Void, Never>?
    @State private var renderedByPack: [FolioStylePack: UIImage] = [:]
    @State private var dialThumbByPack: [FolioStylePack: UIImage] = [:]
    @State private var lowResByPack: [FolioStylePack: UIImage] = [:]
    @State private var previousRenderedByPack: [FolioStylePack: UIImage] = [:]
    @State private var outputByPack: [FolioStylePack: RealPhotoArtboardOutput] = [:]
    @State private var reportByPack: [FolioStylePack: ArtboardSolverResult] = [:]
    @State private var packCacheSignature: String?
    @State private var packRenderTask: Task<Void, Never>?

    // Non-flagship (long-tail or curated AI) single-canvas cache
    @State private var singleRenderedImage: UIImage?
    @State private var lowResSingleImage: UIImage?
    @State private var previousSingleImage: UIImage?
    @State private var singleOutput: RealPhotoArtboardOutput?
    @State private var singleReport: ArtboardSolverResult?
    @State private var singleRenderedKey: String?
    @State private var isRenderingSingle: Bool = false
    @State private var singleRenderGeneration: UInt64 = 0
    @State private var renderFailedMessage: String?
    @State private var singleRenderTask: Task<Void, Never>?

    // Phase 2A: 0.5s low-res darkroom developing first-frame (350ms desaturated -> full color; 0.15s fade under Reduce Motion)
    @State private var developingFirstFrameRevealed: Bool = true
    @State private var lastDevelopedStageSeedKey: String?

    // P0-3: Zero-latency GPU alpha-blend pair (0% raw plate + 100% film plate) while scrubbing film concentration
    @State private var filmBlendPairKey: String?
    @State private var filmBlendInFlightKey: String?
    @State private var filmBlendZeroImage: UIImage?
    @State private var filmBlendFullImage: UIImage?
    @State private var filmBlendTask: Task<Void, Never>?
    @State private var filmBlendHoldIntensity: Double?
    @State private var filmBlendHoldResetTask: Task<Void, Never>?

    // Micro-interactions: Long-press original X-Ray, face-avoidance halo, hero pin pulse
    @State private var isPeekingOriginal: Bool = false
    @State private var faceHaloOpacity: Double = 0
    @State private var faceAvoidBanner: String?
    @State private var faceHaloTask: Task<Void, Never>?
    @State private var lastFaceHaloSignature: String?
    @State private var pinPulseScale: CGFloat = 1.0
    @State private var heroGuardBanner: String?
    @State private var heroGuardTask: Task<Void, Never>?

    public init(
        store: SurfaceStore,
        deckStageCache: DeckStageRenderCache? = nil,
        palette: DarkroomPalette,
        availableSize: CGSize,
        selectedAssetToken: Binding<String?>,
        isFramingPhoto: Binding<Bool> = .constant(false),
        highlightedTextTarget: ArtboardEditableTextTarget? = nil,
        isComparingOriginal: Bool = false,
        isFilmDialActive: Bool = false,
        liveFilmBlendIntensity: Double? = nil,
        suppressAmbientGlow: Bool = false,
        isDialExpanded: Bool = false,
        shutterBounce: Bool = false,
        hideFooterIndicator: Bool = false,
        onTapEditableText: @escaping (ArtboardEditableTextTarget, String) -> Void,
        onTapEmptyWall: @escaping () -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onUpdateSuggestedTitles: @escaping ([String]) -> Void,
        onUpdatePackThumbnails: @escaping ([FolioStylePack: UIImage]) -> Void,
        onUpdateIncludedTokens: @escaping ([String]) -> Void,
        onCancelStreamingImport: (() -> Void)? = nil
    ) {
        self.store = store
        self.deckStageCache = deckStageCache
        self.palette = palette
        self.availableSize = availableSize
        _selectedAssetToken = selectedAssetToken
        _isFramingPhoto = isFramingPhoto
        self.highlightedTextTarget = highlightedTextTarget
        self.isComparingOriginal = isComparingOriginal
        self.isFilmDialActive = isFilmDialActive
        self.liveFilmBlendIntensity = liveFilmBlendIntensity
        self.suppressAmbientGlow = suppressAmbientGlow
        self.isDialExpanded = isDialExpanded
        self.shutterBounce = shutterBounce
        self.hideFooterIndicator = hideFooterIndicator
        self.onTapEditableText = onTapEditableText
        self.onTapEmptyWall = onTapEmptyWall
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onUpdateSuggestedTitles = onUpdateSuggestedTitles
        self.onUpdatePackThumbnails = onUpdatePackThumbnails
        self.onUpdateIncludedTokens = onUpdateIncludedTokens
        self.onCancelStreamingImport = onCancelStreamingImport
    }

    private var draft: RealPhotoArtboardDraft {
        store.snapshot.resolvedArtboardDraft()
    }

    private var isFlagshipPackMode: Bool {
        RealPhotoArtboardEngine.resolveEffectiveArtboardLayout(for: store.snapshot).isFlagshipPrimaryLayout
    }

    private var activeStylePack: FolioStylePack {
        draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
    }

    private var isXRayActive: Bool {
        isPeekingOriginal || isComparingOriginal
    }

    /// Signature for the 5-pack swipe carousel (excludes `stylePack`/`layoutKind`/`toneVariantIndex` so swiping stays instant).
    /// Includes grain & projectRevision so grain-only darkroom adjustments refresh immediately.
    private var sharedPackInputSignature: String {
        let framesPart = store.snapshot.eligibleFrames.map { f in
            let g = f.manualGrade ?? .neutral
            let mono = store.snapshot.monochromeAssets.contains(f.assetToken) ? 1 : 0
            return "\(f.assetToken):\(mono):\(g.tempDeltaK):\(Int((g.contrast * 100).rounded())):\(Int((g.fade * 100).rounded())):\(Int((g.grain * 100).rounded())):\(Int(((g.exposureEv ?? 0) * 100).rounded()))"
        }.joined(separator: ",")
        let notesPart = draft.notesByAssetToken.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
        let framingPart = draft.photoFramingByToken
            .filter { $0.value.mode != .auto }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.signature)" }
            .joined(separator: ";")
        let lutPart = draft.filmLUTOverride?.rawValue ?? ""
        let strengthPart = draft.filmIntensityScale.map { String(format: "%.2f", $0) } ?? ""
        let quartzPart = draft.isQuartzDateImprintEnabled ? "Q1" : "Q0"
        return [
            store.snapshot.tripId,
            "r\(store.snapshot.projectRevision)",
            store.snapshot.userLockedCoverToken ?? "",
            draft.selectedTokens.joined(separator: ","),
            notesPart,
            framingPart,
            draft.customTitle ?? "",
            draft.hideAutoTitle ? "H1" : "H0",
            draft.customFootNote ?? "",
            draft.colophonDedication ?? "",
            draft.colophonAuthor ?? "",
            "\(draft.toneVariantIndex)",
            lutPart,
            strengthPart,
            quartzPart,
            framesPart,
        ].joined(separator: "|")
    }

    private var fullSingleSignature: String {
        let curatedPart = store.snapshot.curatedArtboardDocument.map {
            "\($0.id):\($0.direction.title):\($0.designSystem.palette["paper"] ?? ""):\($0.nodes.count)"
        } ?? "offline"
        return "\(sharedPackInputSignature)|\(draft.layoutKind.rawValue)|\(draft.stylePack?.rawValue ?? "")|\(curatedPart)"
    }

    /// Signature excluding `filmIntensityScale` so 0% / 100% GPU blend plates stay valid across ruler scrubbing.
    private var filmBlendAnchorSignature: String {
        let framesPart = store.snapshot.eligibleFrames.map { f in
            let g = f.manualGrade ?? .neutral
            let mono = store.snapshot.monochromeAssets.contains(f.assetToken) ? 1 : 0
            return "\(f.assetToken):\(mono):\(g.tempDeltaK):\(Int((g.contrast * 100).rounded())):\(Int((g.fade * 100).rounded())):\(Int((g.grain * 100).rounded())):\(Int(((g.exposureEv ?? 0) * 100).rounded()))"
        }.joined(separator: ",")
        let notesPart = draft.notesByAssetToken.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
        let framingPart = draft.photoFramingByToken
            .filter { $0.value.mode != .auto }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.signature)" }
            .joined(separator: ";")
        let lutPart = draft.filmLUTOverride?.rawValue ?? ""
        let quartzPart = draft.isQuartzDateImprintEnabled ? "Q1" : "Q0"
        let currentPack = scrolledPack ?? activeStylePack
        return [
            store.snapshot.tripId,
            currentPack.rawValue,
            draft.layoutKind.rawValue,
            store.snapshot.userLockedCoverToken ?? "",
            draft.selectedTokens.joined(separator: ","),
            notesPart,
            framingPart,
            draft.customTitle ?? "",
            draft.hideAutoTitle ? "H1" : "H0",
            draft.customFootNote ?? "",
            draft.colophonDedication ?? "",
            draft.colophonAuthor ?? "",
            "\(draft.toneVariantIndex)",
            lutPart,
            quartzPart,
            framesPart,
        ].joined(separator: "|")
    }

    private var effectiveLiveFilmBlendAlpha: Double? {
        guard !isXRayActive else { return nil }
        guard filmBlendPairKey == filmBlendAnchorSignature,
              filmBlendZeroImage != nil,
              filmBlendFullImage != nil
        else { return nil }
        return liveFilmBlendIntensity ?? filmBlendHoldIntensity
    }

    private var heroDominantColor: Color {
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

    private var stageCardSize: CGSize {
        let wallHorizontalPadding: CGFloat = 32 // 16pt breathing wall on left and right
        // Reserve full vertical budget for shadow headroom (34pt) + VStack(spacing: 10) * 3 gaps (30pt) + footer (24pt) + 4pt breathing
        let indicatorAndBreathingHeight: CGFloat = hideFooterIndicator ? 56 : 92
        let maxW = max(120, availableSize.width - wallHorizontalPadding)
        let maxH = max(120, availableSize.height - indicatorAndBreathingHeight)
        let cardW = min(maxW, (maxH * 0.75).rounded(.down))
        let cardH = (cardW * (4.0 / 3.0)).rounded(.down)
        return CGSize(width: max(120, cardW), height: max(160, cardH))
    }

    public var body: some View {
        let showAmbient = !suppressAmbientGlow && !isXRayActive && !isFramingPhoto
        ZStack {
            // Subtle 4%–6% ambient wall glow (automatically disabled during film grading, original X-ray, and framing!)
            if showAmbient {
                RadialGradient(
                    colors: [
                        heroDominantColor.opacity(palette.isDark ? 0.06 : 0.045),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 24,
                    endRadius: max(availableSize.width * 0.75, 280)
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(reduceMotion ? .none : .easeInOut(duration: 0.45), value: activeStylePack)
            }

            if let streamingPreview = store.streamingImportPreview {
                VStack(spacing: 12) {
                    Spacer(minLength: 0)
                    streamingDevelopingStageCard(preview: streamingPreview, cardSize: stageCardSize)

                    // Single unified darkroom developing micro-rail (eliminates colliding pill over text!)
                    HStack(spacing: 10) {
                        FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)

                        Text(fzL("stage.developing_counter", streamingPreview.progressCounterText))
                            .font(FolioType.mono)
                            .monospacedDigit()
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)

                        Spacer(minLength: 6)

                        if let onCancelStreamingImport {
                            Button(fzL("common.cancel")) {
                                onCancelStreamingImport()
                            }
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(minWidth: 40, minHeight: 32, alignment: .trailing)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .accessibilityLabel(fzL("stage.cancel_import_a11y"))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(width: stageCardSize.width, height: 38)
                    .background(palette.surface.opacity(palette.isDark ? 0.90 : 0.95))
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                            .stroke(palette.border, lineWidth: 1.0 / max(1.0, displayScale))
                    )
                    .accessibilityIdentifier("streaming_developing_status_pill")

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.snapshot.eligibleFrames.isEmpty {
                emptyPosterState
            } else {
                VStack(spacing: 10) {
                    Spacer(minLength: 0)

                    if isFlagshipPackMode {
                        flagshipBlindBoxCarousel
                            .offset(y: shutterBounce ? 8 : 0)
                            .animation(
                                reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.65),
                                value: shutterBounce
                            )
                    } else {
                        singleArtboardCanvas(
                            image: singleRenderedImage,
                            lowResImage: lowResSingleImage,
                            fallbackPreviousImage: previousSingleImage
                                ?? deckStageCache?.fallbackPosterImage(
                                    forPack: activeStylePack,
                                    projectId: store.snapshot.tripId,
                                    expectedPosterSignature: fullSingleSignature,
                                    expectedDeckLayoutIdentity: FolioOutputIdentity.compute(from: store.snapshot, modeOverride: .xiaohongshuCarousel).layoutIdentity,
                                    fontGeneration: ArtboardFontRegistry.fontGeneration
                                )
                                ?? store.latestImportedPreviewSeed.map(UIImage.init(cgImage:)),
                            output: singleOutput,
                            report: singleReport,
                            cardSize: stageCardSize,
                            applyLiveFilmBlend: true
                        )
                        .offset(y: shutterBounce ? 8 : 0)
                        .animation(
                            reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.65),
                            value: shutterBounce
                        )
                    }

                    if !hideFooterIndicator {
                        minimalStageIndicatorRow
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
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isProgrammaticPackSync = true
            scrolledPack = activeStylePack
            DispatchQueue.main.async {
                isProgrammaticPackSync = false
            }
            scheduleStageRender(triggerHeroGuardFeedback: false)
        }
        .onDisappear {
            pendingPackSettleTask?.cancel()
            packRenderTask?.cancel()
            singleRenderTask?.cancel()
            filmBlendTask?.cancel()
            filmBlendInFlightKey = nil
            filmBlendHoldResetTask?.cancel()
        }
        .onChange(of: isFilmDialActive) { _, active in
            if active {
                prepareFilmBlendPairIfNeeded()
            } else {
                filmBlendTask?.cancel()
                filmBlendInFlightKey = nil
                filmBlendHoldResetTask?.cancel()
                filmBlendHoldIntensity = nil
            }
        }
        .onChange(of: liveFilmBlendIntensity) { oldVal, newVal in
            if let newVal {
                filmBlendHoldResetTask?.cancel()
                filmBlendHoldIntensity = newVal
                prepareFilmBlendPairIfNeeded()
            } else if let oldVal {
                // Hold the last GPU blend ratio briefly until exact re-render lands so release has 0 flicker.
                filmBlendHoldIntensity = oldVal
                filmBlendHoldResetTask?.cancel()
                filmBlendHoldResetTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 420_000_000)
                    guard !Task.isCancelled else { return }
                    if self.liveFilmBlendIntensity == nil {
                        self.filmBlendHoldIntensity = nil
                    }
                }
            }
        }
        .onChange(of: filmBlendAnchorSignature) { _, _ in
            if isFilmDialActive || liveFilmBlendIntensity != nil {
                prepareFilmBlendPairIfNeeded()
            } else {
                filmBlendPairKey = nil
                filmBlendZeroImage = nil
                filmBlendFullImage = nil
            }
        }
        .onChange(of: sharedPackInputSignature) { _, _ in
            scheduleStageRender(triggerHeroGuardFeedback: false)
        }
        .onChange(of: fullSingleSignature) { _, _ in
            if !isFlagshipPackMode {
                scheduleSingleRender(triggerHeroGuardFeedback: false)
            }
        }
        .onChange(of: activeStylePack) { _, newPack in
            if isFlagshipPackMode && scrolledPack != newPack {
                isProgrammaticPackSync = true
                withAnimation(reduceMotion ? .none : .spring(response: 0.32, dampingFraction: 0.86)) {
                    scrolledPack = newPack
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
                    isProgrammaticPackSync = false
                }
            }
            if isFlagshipPackMode {
                syncCallbacks(for: newPack)
                scheduleFlagshipPackRenders(priorityPack: newPack)
            }
        }
        .onChange(of: scrolledPack) { _, landedPack in
            guard isFlagshipPackMode, let landedPack else { return }
            syncCallbacks(for: landedPack)
            scheduleFlagshipPackRenders(priorityPack: landedPack)
            guard !isProgrammaticPackSync else { return }
            // On iOS 17 (or as fallback), commit ONLY after carousel stays continuously settled on target pack
            pendingPackSettleTask?.cancel()
            pendingPackSettleTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled, self.scrolledPack == landedPack else { return }
                self.commitSettledStylePack(landedPack)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            ArtboardNativeRenderer.shared.clearCaches()
            packCacheSignature = nil
            singleRenderedKey = nil
            renderedByPack = [:]
            scheduleStageRender(triggerHeroGuardFeedback: false)
        }
    }

    // MARK: - 5 Flagship Style-Pack Horizontal Blind-Box Carousel

    private var flagshipBlindBoxCarousel: some View {
        let cardSize = stageCardSize
        let viewportW = max(200, availableSize.width)
        let shadowHeadroom: CGFloat = 34
        let currentPack = scrolledPack ?? activeStylePack

        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(FolioStylePack.allCases) { pack in
                    let isCurrentPack = (pack == currentPack)
                    singleArtboardCanvas(
                        image: renderedByPack[pack],
                        lowResImage: lowResByPack[pack],
                        fallbackPreviousImage: previousRenderedByPack[pack]
                            ?? deckStageCache?.fallbackPosterImage(
                                forPack: pack,
                                projectId: store.snapshot.tripId,
                                expectedPosterSignature: sharedPackInputSignature,
                                expectedDeckLayoutIdentity: FolioOutputIdentity.compute(from: store.snapshot, modeOverride: .xiaohongshuCarousel).layoutIdentity,
                                fontGeneration: ArtboardFontRegistry.fontGeneration
                            )
                            ?? (pack == activeStylePack ? store.latestImportedPreviewSeed.map(UIImage.init(cgImage:)) : nil),
                        output: outputByPack[pack],
                        report: reportByPack[pack],
                        cardSize: cardSize,
                        showDropShadow: isCurrentPack,
                        applyLiveFilmBlend: isCurrentPack
                    )
                    .frame(width: viewportW, height: cardSize.height + shadowHeadroom, alignment: .center)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .scaleEffect((reduceMotion || phase.isIdentity) ? 1.0 : 0.96)
                            .opacity((reduceMotion || phase.isIdentity) ? 1.0 : 0.84)
                            .rotation3DEffect(
                                .degrees(reduceMotion ? 0 : Double(phase.value) * -4.0),
                                axis: (x: 0, y: 1, z: 0),
                                perspective: 0.45
                            )
                    }
                    .id(pack)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledPack)
        .observeScrollIdleIfAvailable {
            guard isFlagshipPackMode, !isProgrammaticPackSync, let landed = scrolledPack else { return }
            pendingPackSettleTask?.cancel()
            commitSettledStylePack(landed)
        }
        .scrollDisabled(isFramingPhoto)
        .frame(width: viewportW, height: cardSize.height + shadowHeadroom)
        .accessibilityIdentifier("flagship_style_pack_carousel")
    }

    private func commitSettledStylePack(_ landedPack: FolioStylePack) {
        guard landedPack != activeStylePack else { return }
        FolioHapticsEngine.shared.triggerEditionSwitch()
        let hadPinned = (store.snapshot.userLockedCoverToken != nil)
        store.setStylePack(landedPack)
        if hadPinned {
            triggerHeroGuardPulse()
        }
    }

    private func notifyDepthCoverLockIfPresent(output: RealPhotoArtboardOutput, contextKey: String) {
        func firstDepthMatteAsset(in nodes: [ArtboardNode]) -> String? {
            for node in nodes {
                switch node {
                case .photo(let photo):
                    if let matte = photo.matte, matte == .person || matte == .subject {
                        return "\(photo.asset)|\(matte.rawValue)"
                    }
                case .group(let group):
                    if let nested = firstDepthMatteAsset(in: group.children) {
                        return nested
                    }
                default:
                    break
                }
            }
            return nil
        }
        if let matteTag = firstDepthMatteAsset(in: output.document.nodes) {
            FolioHapticsEngine.shared.triggerDepthCoverConfirmed(signature: "\(contextKey)|\(matteTag)")
        }
    }

    // MARK: - Minimal Single-Line Label Below Canvas (Restrained Style Ticks & Tappable Chevrons)

    private var minimalStageIndicatorRow: some View {
        let allPacks = FolioStylePack.allCases
        let currentPack = scrolledPack ?? activeStylePack
        let packIdx = allPacks.firstIndex(of: currentPack) ?? 0

        return HStack(spacing: 10) {
            if isFlagshipPackMode {
                Button {
                    let prevIdx = (packIdx - 1 + allPacks.count) % allPacks.count
                    FolioHapticsEngine.shared.triggerEditionSwitch()
                    store.setStylePack(allPacks[prevIdx])
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText.opacity(0.75))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fzL("stage.prev_pack_a11y"))

                HStack(spacing: 6) {
                    Text(currentPack.displayName)
                        .font(FolioType.micro)
                        .tracking(FolioType.microTracking)
                        .foregroundStyle(palette.secondaryText)

                    HStack(spacing: 3.5) {
                        ForEach(Array(allPacks.enumerated()), id: \.element.id) { idx, _ in
                            Capsule()
                                .fill(idx == packIdx ? palette.copperAccent : palette.secondaryText.opacity(0.30))
                                .frame(width: idx == packIdx ? 14 : 4.5, height: 2.5)
                        }
                    }
                    .animation(reduceMotion ? .none : FolioMotion.snap, value: packIdx)
                }

                Button {
                    let nextIdx = (packIdx + 1) % allPacks.count
                    FolioHapticsEngine.shared.triggerEditionSwitch()
                    store.setStylePack(allPacks[nextIdx])
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText.opacity(0.75))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fzL("stage.next_pack_a11y"))
            } else {
                Text(store.snapshot.curatedArtboardDocument?.direction.concept ?? draft.layoutKind.displayTitle)
                    .font(FolioType.micro)
                    .tracking(FolioType.microTracking)
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stage_style_indicator")
    }

    // MARK: - Phase 2A: In-Stage 0.5s Darkroom Developing First-Frame (No Blocking Import Cover)

    private func streamingDevelopingStageCard(
        preview: StreamingImportPreviewState,
        cardSize: CGSize
    ) -> some View {
        let cardW = cardSize.width
        let cardH = cardSize.height
        let firstCG = preview.firstAvailablePreviewImage
        let arrivedThumbs = preview.availablePreviewImages
        let seedKey = "stream|\(preview.epoch)|\(preview.firstArrivedIndex ?? -1)"

        return ZStack(alignment: .bottomLeading) {
            Rectangle().fill(palette.surface)

            if let cg = firstCG {
                // S2-07: Keep developing card framed at matching 3:4 editorial print proportion so transitioning
                // to the finished artboard cover cross-fades cleanly in-place without an abrupt full-bleed shrink jump.
                let insetPad: CGFloat = min(18, cardW * 0.055)
                Image(uiImage: UIImage(cgImage: cg))
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: max(80, cardW - insetPad * 2), height: max(100, cardH - insetPad * 2))
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .frame(width: cardW, height: cardH)
                    .opacity(developingFirstFrameRevealed ? 1.0 : 0.72)
                    .onAppear {
                        triggerDarkroomDevelopingReveal(seedKey: seedKey)
                    }
                    .onChange(of: seedKey) { _, newKey in
                        triggerDarkroomDevelopingReveal(seedKey: newKey)
                    }

                // Subtle arrived frame contact strip tucked cleanly at bottom-left while remaining frames stream in
                if arrivedThumbs.count > 1 {
                    HStack(spacing: 5) {
                        ForEach(Array(arrivedThumbs.enumerated()), id: \.offset) { _, thumbCG in
                            Image(uiImage: UIImage(cgImage: thumbCG))
                                .resizable()
                                .scaledToFill()
                                .frame(width: 28, height: 36)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .stroke(palette.studioPrimaryInk.opacity(0.65), lineWidth: 0.75)
                                )
                        }
                    }
                    .padding(12)
                    .transition(.opacity)
                }
            } else {
                VStack(spacing: 10) {
                    FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                    Text(fzL("stage.preparing_photos"))
                        .font(FolioType.mono)
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(width: cardW, height: cardH)
            }
        }
        .frame(width: cardW, height: cardH)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .stroke(palette.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 0.5)
        )
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.50 : 0.16),
            radius: 14,
            x: 0,
            y: 9
        )
        .accessibilityIdentifier("stage_streaming_developing_card")
    }

    private func triggerDarkroomDevelopingReveal(seedKey: String) {
        guard lastDevelopedStageSeedKey != seedKey else { return }
        lastDevelopedStageSeedKey = seedKey
        developingFirstFrameRevealed = false
        let duration: Double = reduceMotion ? 0.15 : 0.35
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: duration)) {
                developingFirstFrameRevealed = true
            }
        }
    }

    // MARK: - Liberated 3:4 Artboard Canvas (Crisp 2pt Print Corners, Wall Shadow, Direct Gestures)

    private func singleArtboardCanvas(
        image: UIImage?,
        lowResImage: UIImage? = nil,
        fallbackPreviousImage: UIImage? = nil,
        output: RealPhotoArtboardOutput?,
        report: ArtboardSolverResult?,
        cardSize: CGSize,
        showDropShadow: Bool = true,
        applyLiveFilmBlend: Bool = false
    ) -> some View {
        let cardW = cardSize.width
        let cardH = cardSize.height
        let canvasW = RealPhotoArtboardEngine.canvasWidth
        let canvasH = RealPhotoArtboardEngine.canvasHeight
        let scaleX = cardW / canvasW
        let scaleY = cardH / canvasH
        let solvedDoc = report?.document ?? output?.document
        let photoRects: [String: CGRect] = {
            guard let output, let doc = solvedDoc else { return [:] }
            return RealPhotoArtboardEngine.photoRectsByToken(in: doc, tokenMap: output.photoNodeTokenMap)
        }()
        let basePreviewImage = lowResImage ?? fallbackPreviousImage

        return ZStack(alignment: .topLeading) {
            // 1. Atomic flicker-free print layer (+ P0-3 0ms GPU alpha-blend pair while scrubbing film VernierRuler):
            ZStack {
                if applyLiveFilmBlend,
                   let blendAlpha = effectiveLiveFilmBlendAlpha,
                   let zeroImg = filmBlendZeroImage,
                   let fullImg = filmBlendFullImage
                {
                    ZStack {
                        Image(uiImage: zeroImg)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: cardW, height: cardH)
                            .clipped()

                        Image(uiImage: fullImg)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: cardW, height: cardH)
                            .clipped()
                            .opacity(min(1.0, max(0.0, blendAlpha)))
                    }
                    .accessibilityIdentifier("stage_live_film_gpu_blend")
                } else if let uiImg = image {
                    Image(uiImage: uiImg)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: cardW, height: cardH)
                        .clipped()
                        .opacity(isXRayActive ? 0.12 : 1.0)
                        .animation(reduceMotion ? .none : .easeOut(duration: 0.18), value: isXRayActive)
                } else if let baseImg = basePreviewImage {
                    // S2-07: Direct full-color double-buffered cross-fade (zero desaturated gray wash across mode switches!)
                    Image(uiImage: baseImg)
                        .resizable()
                        .interpolation(lowResImage != nil ? .medium : .high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: cardW, height: cardH)
                        .clipped()
                        .opacity(isXRayActive ? 0.12 : 1.0)
                        .animation(reduceMotion ? .none : .easeOut(duration: 0.18), value: isXRayActive)
                } else {
                    ZStack {
                        Rectangle().fill(palette.surface)
                        if let failMsg = renderFailedMessage, !isRenderingSingle {
                            VStack(spacing: 10) {
                                Image(systemName: "photo.badge.exclamationmark")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(palette.secondaryText)
                                Text(failMsg)
                                    .font(FolioType.label)
                                    .foregroundStyle(palette.secondaryText)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 20)
                                Button(fzL("stage.relayout_btn")) {
                                    packCacheSignature = nil
                                    singleRenderedKey = nil
                                    renderFailedMessage = nil
                                    scheduleStageRender(triggerHeroGuardFeedback: false)
                                }
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.copperAccent)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(palette.copperFill)
                                .clipShape(Capsule())
                            }
                        } else {
                            FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                        }
                    }
                    .frame(width: cardW, height: cardH)
                }
            }

            // 2. Long-press anywhere -> live un-graded original X-Ray overlay
            if isXRayActive, let output {
                ForEach(output.includedTokens, id: \.self) { token in
                    if let rect = photoRects[token] {
                        let viewRect = CGRect(
                            x: rect.minX * scaleX,
                            y: rect.minY * scaleY,
                            width: rect.width * scaleX,
                            height: rect.height * scaleY
                        )
                        ZStack {
                            if let origImg = LocalAssetStore.shared.loadDisplayUIImage(for: token, tier: .display) {
                                Image(uiImage: origImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: viewRect.width, height: viewRect.height)
                                    .clipped()
                            }
                            Rectangle()
                                .stroke(Color.white.opacity(0.80), lineWidth: 1.0)
                                .frame(width: viewRect.width, height: viewRect.height)
                        }
                        .position(x: viewRect.midX, y: viewRect.midY)
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // 3. Face-avoidance breathing halo (real solver coordinates, semantic token color)
            if !isXRayActive, faceHaloOpacity > 0.005, let zones = report?.protectedFaceZones, !zones.isEmpty {
                ForEach(Array(zones.enumerated()), id: \.offset) { _, zone in
                    let r = CGRect(
                        x: zone.canvasRect.minX * scaleX,
                        y: zone.canvasRect.minY * scaleY,
                        width: zone.canvasRect.width * scaleX,
                        height: zone.canvasRect.height * scaleY
                    )
                    RoundedRectangle(cornerRadius: max(6, min(r.width, r.height) * 0.24), style: .continuous)
                        .stroke(palette.faceHaloStroke, lineWidth: 1.25)
                        .background(
                            RoundedRectangle(cornerRadius: max(6, min(r.width, r.height) * 0.24), style: .continuous)
                                .fill(palette.faceHaloStroke.opacity(0.08))
                        )
                        .frame(width: max(18, r.width), height: max(18, r.height))
                        .position(x: r.midX, y: r.midY)
                        .opacity(faceHaloOpacity)
                }
                .allowsHitTesting(false)
            }

            // 4. Tapped text in-place copper fine-frame highlight
            if !isXRayActive,
               let target = highlightedTextTarget,
               let output,
               let doc = solvedDoc,
               let textRect = textRectForTarget(target, in: doc, bindingMap: output.textNodeBindingMap)
            {
                let viewRect = CGRect(
                    x: textRect.minX * scaleX,
                    y: textRect.minY * scaleY,
                    width: max(48, textRect.width * scaleX),
                    height: max(22, textRect.height * scaleY)
                )
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(palette.copperAccent, lineWidth: 1.6)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.copperAccent.opacity(0.08))
                    )
                    .frame(width: viewRect.width + 8, height: viewRect.height + 6)
                    .position(x: viewRect.midX, y: viewRect.midY)
                    .allowsHitTesting(false)
            }

            // 5. Tapped photo highlight frame (strictly mutually exclusive with framing copper overlay — zero double copper frame, zero 1.015x scale, zero 0.001 raw image)
            if !isXRayActive, !isFramingPhoto, let sel = selectedAssetToken, let rect = photoRects[sel] {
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

            // 6. Restrained Warm-Copper Pin on Pinned Hero (UI Overlay Only, Hidden on Export)
            if !isXRayActive,
               let pinnedToken = store.snapshot.userLockedCoverToken,
               let heroRect = photoRects[pinnedToken]
            {
                let vx = heroRect.maxX * scaleX - 13
                let vy = heroRect.minY * scaleY + 13
                ZStack {
                    Circle()
                        .fill(palette.heroPinBg.opacity(0.92))
                        .frame(width: 18, height: 18)
                        .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1.5)
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.heroPinFg)
                }
                .scaleEffect(pinPulseScale)
                .position(x: vx, y: vy)
                .allowsHitTesting(false)
                .accessibilityLabel(fzL("stage.hero_pinned_a11y"))
            }

            // 7. Interactive gesture layer (Tap text / Tap photo / Long-press anywhere for original X-Ray)
            // Disabled while actively dragging focal crop inside the selected copper frame.
            if !isFramingPhoto {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: cardW, height: cardH)
                    .onTapGesture { location in
                        handleCanvasTap(
                            at: location,
                            canvasDisplaySize: CGSize(width: cardW, height: cardH),
                            output: output,
                            report: report
                        )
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

            // 7B. Active In-Frame Copper Framing Drag Layer (single-finger focus drag ONLY, never pinch!)
            if !isXRayActive,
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
                let framingOverride = draft.framingOverride(for: sel)
                let autoCenter = Self.computeAutoFocusCenter(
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
                    crossSpreadRole: nil,
                    palette: palette,
                    onCommitFocus: { fx, fy in
                        store.setPhotoFraming(.customFocus(x: fx, y: fy), forAssetToken: sel)
                    }
                )
            }

            // 8. Quiet ephemeral badges (ONLY visible while long-pressing original or for 2s after face/pin guard)
            VStack {
                if isXRayActive {
                    Text(fzL("stage.compare_hold"))
                        .font(FolioType.micro)
                        .tracking(FolioType.microTracking)
                        .foregroundStyle(palette.studioPrimaryInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.74))
                        .clipShape(Capsule())
                        .padding(.top, 12)
                        .transition(.opacity)
                }

                Spacer()

                if let guardMsg = heroGuardBanner {
                    microFeedbackPill(text: guardMsg, icon: "pin.fill")
                        .padding(.bottom, 12)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if let faceMsg = faceAvoidBanner {
                    microFeedbackPill(text: faceMsg, icon: "sparkles")
                        .padding(.bottom, 12)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(width: cardW, height: cardH)
            .allowsHitTesting(false)
        }
        .frame(width: cardW, height: cardH)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .stroke(
                    palette.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.05),
                    lineWidth: palette.isDark ? 1.0 : (1.0 / max(1.0, displayScale))
                )
        )
        .shadow(
            color: showDropShadow ? Color.black.opacity(palette.isDark ? 0.46 : 0.14) : Color.clear,
            radius: showDropShadow ? 14 : 0,
            x: 0,
            y: showDropShadow ? 8 : 0
        )
    }

    private func microFeedbackPill(text: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.studioCopperInk)
            Text(text)
                .font(FolioType.micro)
                .foregroundStyle(palette.studioPrimaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.74))
        .clipShape(Capsule())
    }

    private var emptyPosterState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.inset.filled")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text(fzL("stage.all_hidden_poster"))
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

    // MARK: - Tap Hit Testing

    private func handleCanvasTap(
        at location: CGPoint,
        canvasDisplaySize: CGSize,
        output: RealPhotoArtboardOutput?,
        report: ArtboardSolverResult?
    ) {
        guard canvasDisplaySize.width > 1, canvasDisplaySize.height > 1,
              let output
        else {
            onTapEmptyWall()
            return
        }
        let solvedDoc = report?.document ?? output.document
        let norm = CGPoint(
            x: max(0, min(1, location.x / canvasDisplaySize.width)),
            y: max(0, min(1, location.y / canvasDisplaySize.height))
        )

        // 1. Editable text hit -> copper frame highlight + bottom dial switches to「文字」
        if let textHit = RealPhotoArtboardEngine.hitTestEditableText(
            atNormalizedPoint: norm,
            in: solvedDoc,
            bindingMap: output.textNodeBindingMap
        ) {
            selectedAssetToken = nil
            onTapEditableText(textHit.target, textHit.currentText)
            return
        }

        // 2. Photo hit -> subtle lift + copper frame + bottom dial switches to photo quick actions
        if let photoToken = RealPhotoArtboardEngine.hitTestPhotoToken(
            atNormalizedPoint: norm,
            in: solvedDoc,
            tokenMap: output.photoNodeTokenMap
        ) {
            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.18)) {
                selectedAssetToken = (selectedAssetToken == photoToken) ? nil : photoToken
            }
            return
        }

        // 3. Empty print area -> dismiss selection & collapse dial
        onTapEmptyWall()
    }

    private func textRectForTarget(
        _ target: ArtboardEditableTextTarget,
        in doc: ArtboardDocument,
        bindingMap: [String: ArtboardEditableTextTarget]
    ) -> CGRect? {
        for node in doc.nodes {
            if case .text(let t) = node, let tid = t.id, bindingMap[tid] == target {
                return CGRect(x: t.x, y: t.y, width: t.w, height: t.h)
            }
        }
        return nil
    }

    // MARK: - Background Pre-Rendering Engine (Active Pack First -> Adjacent Packs -> All 5 Thumbs)

    private func scheduleStageRender(triggerHeroGuardFeedback: Bool) {
        if isFlagshipPackMode {
            scheduleFlagshipPackRenders(priorityPack: scrolledPack ?? activeStylePack)
        } else {
            scheduleSingleRender(triggerHeroGuardFeedback: triggerHeroGuardFeedback)
        }
    }

    private func scheduleFlagshipPackRenders(priorityPack: FolioStylePack) {
        let baseSig = sharedPackInputSignature
        if packCacheSignature != baseSig {
            // Retain prior rendered prints as flicker-free backdrop while new HD renders complete
            if !renderedByPack.isEmpty {
                previousRenderedByPack = renderedByPack
            }
            packCacheSignature = baseSig
            renderedByPack = [:]
            lowResByPack = [:]
            outputByPack = [:]
            reportByPack = [:]
        }

        let all = FolioStylePack.allCases
        let centerIdx = all.firstIndex(of: priorityPack) ?? 0
        // Trim HD cache to retain ONLY current pack + immediate left/right neighbors (prevents holding all 5 HD sheets)
        let retainedPacks = Set(all.enumerated().compactMap { idx, p in
            abs(idx - centerIdx) <= 1 ? p : nil
        })
        for key in Array(renderedByPack.keys) where !retainedPacks.contains(key) {
            renderedByPack.removeValue(forKey: key)
        }

        // Priority order: active pack -> immediate right & left neighbors -> remaining packs (dial thumb only)
        var ordered: [FolioStylePack] = [all[centerIdx]]
        for offset in 1..<all.count {
            let right = centerIdx + offset
            let left = centerIdx - offset
            if right < all.count { ordered.append(all[right]) }
            if left >= 0 { ordered.append(all[left]) }
        }
        let missing = ordered.filter { pack in
            retainedPacks.contains(pack) ? (renderedByPack[pack] == nil) : (dialThumbByPack[pack] == nil)
        }
        guard !missing.isEmpty else {
            syncCallbacks(for: priorityPack)
            return
        }

        let needsFirstFrameDeveloping = (previousRenderedByPack[priorityPack] == nil && lowResByPack[priorityPack] == nil)
        let baseSnapshot = store.snapshot
        let currentSelectedPack = activeStylePack
        let isDemo = store.isReadOnlyDemoSession || baseSnapshot.isBuiltInDemo
        let diskWriteToken = isDemo ? nil : FolioDiskCoverCache.shared.captureWriteToken(forProjectId: baseSnapshot.tripId)

        packRenderTask?.cancel()
        packRenderTask = Task {
            // Helper to quickly populate lightweight 0.24x dial thumbnails for all packs missing a thumb
            // right after priorityPack lands so expanding the Style dial never shows gray placeholder blocks.
            var didWarmOtherThumbs = false
            for pack in missing {
                guard !Task.isCancelled else { return }
                let isCurrentSelected = (pack == currentSelectedPack)
                let needsHD = retainedPacks.contains(pack)
                var packSnap = RealPhotoArtboardEngine.applyingStylePackDraftTransform(
                    to: baseSnapshot,
                    pack: pack,
                    isCurrentSelectedPack: isCurrentSelected
                )
                if packSnap.userLockedCoverToken == nil, let anchor = baseSnapshot.coverAssetToken, !anchor.isEmpty {
                    packSnap.userLockedCoverToken = anchor
                }

                // Stage 1 (Active pack cold start): ultra-fast 0.34x analysis-tier developing first frame (<=0.5s)
                if pack == priorityPack && needsFirstFrameDeveloping {
                    let fastResult: (RealPhotoArtboardOutput, CGImage, ArtboardSolverResult)? = await FolioRenderScheduler.shared.schedule(
                        dedupeKey: "stage_fast|\(baseSig)|\(pack.rawValue)",
                        priority: .stageHero,
                        lane: .light
                    ) {
                        guard let output = RealPhotoArtboardEngine.buildArtboard(from: packSnap) else { return nil }
                        let (fastCG, fastReport) = RealPhotoArtboardEngine.render(
                            output: output,
                            scale: 0.34,
                            strict: false,
                            preferAnalysisTier: true
                        )
                        guard let fastCG else { return nil }
                        return (output, fastCG, fastReport)
                    }
                    if let (output, fastCG, fastReport) = fastResult, !Task.isCancelled {
                        let fastUI = UIImage(cgImage: fastCG)
                        await MainActor.run {
                            guard self.packCacheSignature == baseSig else { return }
                            self.lowResByPack[pack] = fastUI
                            self.outputByPack[pack] = output
                            self.reportByPack[pack] = fastReport
                            self.syncCallbacks(for: pack)
                            self.triggerDarkroomDevelopingReveal(seedKey: "low|\(baseSig)|\(pack.rawValue)")
                        }
                    }
                }

                if pack != priorityPack && !didWarmOtherThumbs {
                    didWarmOtherThumbs = true
                    for otherPack in all where otherPack != priorityPack {
                        guard !Task.isCancelled else { return }
                        let alreadyHasThumb = await MainActor.run { self.dialThumbByPack[otherPack] != nil }
                        if alreadyHasThumb { continue }
                        var thumbSnap = RealPhotoArtboardEngine.applyingStylePackDraftTransform(
                            to: baseSnapshot,
                            pack: otherPack,
                            isCurrentSelectedPack: (otherPack == currentSelectedPack)
                        )
                        if thumbSnap.userLockedCoverToken == nil, let anchor = baseSnapshot.coverAssetToken, !anchor.isEmpty {
                            thumbSnap.userLockedCoverToken = anchor
                        }
                        let thumbCG: CGImage? = await FolioRenderScheduler.shared.schedule(
                            dedupeKey: "dial_thumb|\(baseSig)|\(otherPack.rawValue)",
                            priority: .selectedOrVisibleThumb,
                            lane: .light
                        ) {
                            guard let output = RealPhotoArtboardEngine.buildArtboard(from: thumbSnap) else { return nil }
                            return RealPhotoArtboardEngine.render(output: output, scale: 0.24, strict: false, preferAnalysisTier: true).image
                        }
                        if let thumbCG, !Task.isCancelled {
                            let thumbUI = UIImage(cgImage: thumbCG)
                            await MainActor.run {
                                guard self.packCacheSignature == baseSig else { return }
                                self.dialThumbByPack[otherPack] = thumbUI
                                self.onUpdatePackThumbnails(self.dialThumbByPack)
                            }
                        }
                    }
                }

                // Stage 2: Active & immediate neighbors get crisp 0.85x HD; distant packs render lightweight 0.24x dial thumb only
                if !needsHD {
                    let thumbCG: CGImage? = await FolioRenderScheduler.shared.schedule(
                        dedupeKey: "dial_thumb|\(baseSig)|\(pack.rawValue)",
                        priority: .adjacentPrefetch,
                        lane: .light
                    ) {
                        guard let output = RealPhotoArtboardEngine.buildArtboard(from: packSnap) else { return nil }
                        return RealPhotoArtboardEngine.render(output: output, scale: 0.24, strict: false, preferAnalysisTier: true).image
                    }
                    if let thumbCG, !Task.isCancelled {
                        let thumbUI = UIImage(cgImage: thumbCG)
                        await MainActor.run {
                            guard self.packCacheSignature == baseSig else { return }
                            self.dialThumbByPack[pack] = thumbUI
                            self.onUpdatePackThumbnails(self.dialThumbByPack)
                        }
                    }
                    continue
                }

                let hdResult: (RealPhotoArtboardOutput, CGImage, ArtboardSolverResult, CGImage)? = await FolioRenderScheduler.shared.schedule(
                    dedupeKey: "stage_hd|\(baseSig)|\(pack.rawValue)",
                    priority: pack == priorityPack ? .stageHero : .adjacentPrefetch,
                    lane: .heavy
                ) {
                    guard let output = RealPhotoArtboardEngine.buildArtboard(from: packSnap) else { return nil }
                    var (cgOpt, report) = RealPhotoArtboardEngine.render(
                        output: output,
                        scale: 0.85,
                        strict: true
                    )
                    if cgOpt == nil {
                        let fallback = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: false)
                        cgOpt = fallback.image
                        report = fallback.report
                    }
                    guard let cg = cgOpt else { return nil }
                    let dialSmall = LocalAssetStore.scaleDownCGImage(cg, maxPixelSize: 220) ?? cg
                    return (output, cg, report, dialSmall)
                }

                guard let (output, cg, report, dialSmall) = hdResult, !Task.isCancelled else { continue }
                let uiImg = UIImage(cgImage: cg)
                let dialThumbUI = UIImage(cgImage: dialSmall)

                await MainActor.run {
                    guard self.packCacheSignature == baseSig else { return }
                    self.renderedByPack[pack] = uiImg
                    self.deckStageCache?.storePosterImage(
                        uiImg,
                        forPack: pack,
                        projectId: baseSnapshot.tripId,
                        signature: baseSig,
                        fontGeneration: ArtboardFontRegistry.fontGeneration
                    )
                    self.dialThumbByPack[pack] = dialThumbUI
                    self.lowResByPack[pack] = nil
                    self.previousRenderedByPack[pack] = nil
                    self.outputByPack[pack] = output
                    self.reportByPack[pack] = report
                    self.onUpdatePackThumbnails(self.dialThumbByPack)

                    if pack == (self.scrolledPack ?? self.activeStylePack) {
                        if self.liveFilmBlendIntensity == nil {
                            self.filmBlendHoldIntensity = nil
                        }
                        self.store.clearImportedPreviewSeed()
                        self.syncCallbacks(for: pack)
                        self.notifyDepthCoverLockIfPresent(
                            output: output,
                            contextKey: "\(baseSnapshot.tripId)|r\(baseSnapshot.projectRevision)|\(pack.rawValue)"
                        )
                        // Hand off bounded 600px cover to root memory cache + serial 64MiB disk cache
                        if !self.store.isReadOnlyDemoSession && !self.store.snapshot.isBuiltInDemo && report.unresolvedViolations.isEmpty {
                            let snapForCache = self.store.snapshot
                            let cgForCache = cg
                            let tokenForDisk = diskWriteToken
                            Task.detached(priority: .utility) {
                                let identity = FolioOutputIdentity.compute(from: snapForCache)
                                let coverId = identity.coverIdentity(maxPixelEdge: 600)
                                let scaled = LocalAssetStore.scaleDownCGImage(cgForCache, maxPixelSize: 600) ?? cgForCache
                                let coverUI = UIImage(cgImage: scaled)
                                await MainActor.run {
                                    FolioMemoryCoverCache.shared.store(
                                        image: coverUI,
                                        projectId: snapForCache.tripId,
                                        layoutIdentity: identity.layoutIdentity,
                                        coverIdentity: coverId
                                    )
                                }
                                if FolioDiskCoverCache.isEligibleForDiskCache(snapshot: snapForCache) {
                                    FolioDiskCoverCache.shared.storeCoverAsync(
                                        cgImage: scaled,
                                        projectId: snapForCache.tripId,
                                        layoutIdentity: identity.layoutIdentity,
                                        coverIdentity: coverId,
                                        writeToken: tokenForDisk
                                    )
                                }
                            }
                        }
                        if report.protectedFaceCount > 0 && self.lastFaceHaloSignature != "\(baseSig)|\(pack.rawValue)" {
                            self.lastFaceHaloSignature = "\(baseSig)|\(pack.rawValue)"
                            self.triggerFaceAvoidHalo(report: report)
                        }
                    }
                }
            }
        }
    }

    private func scheduleSingleRender(triggerHeroGuardFeedback: Bool) {
        let snap = store.snapshot
        let sig = fullSingleSignature
        guard sig != singleRenderedKey || singleRenderedImage == nil else { return }

        if let prev = singleRenderedImage {
            previousSingleImage = prev
        }
        let needsFirstFrameDeveloping = (previousSingleImage == nil && lowResSingleImage == nil)

        singleRenderTask?.cancel()
        singleRenderGeneration &+= 1
        let myGen = singleRenderGeneration
        isRenderingSingle = true
        renderFailedMessage = nil

        singleRenderTask = Task.detached(priority: .userInitiated) {
            defer {
                Task { @MainActor in
                    if self.singleRenderGeneration == myGen {
                        self.isRenderingSingle = false
                    }
                }
            }
            guard !Task.isCancelled else { return }
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.singleRenderGeneration == myGen else { return }
                    self.isRenderingSingle = false
                    self.renderFailedMessage = fzL("stage.render_failed")
                }
                return
            }

            if needsFirstFrameDeveloping {
                let (fastCG, fastReport) = RealPhotoArtboardEngine.render(
                    output: output,
                    scale: 0.34,
                    strict: false,
                    preferAnalysisTier: true
                )
                if let fastCG, !Task.isCancelled {
                    let fastUI = UIImage(cgImage: fastCG)
                    await MainActor.run {
                        guard self.singleRenderGeneration == myGen else { return }
                        self.lowResSingleImage = fastUI
                        self.singleOutput = output
                        self.singleReport = fastReport
                        self.onUpdateSuggestedTitles(output.suggestedTitles)
                        self.onUpdateIncludedTokens(output.includedTokens)
                        self.triggerDarkroomDevelopingReveal(seedKey: "single|\(sig)")
                    }
                }
            }

            var (cgOpt, report) = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: true)
            if cgOpt == nil {
                let fallback = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: false)
                cgOpt = fallback.image
                report = fallback.report
            }
            let uiImg = cgOpt.map { UIImage(cgImage: $0) }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.singleRenderGeneration == myGen else { return }
                self.isRenderingSingle = false
                self.singleOutput = output
                self.singleReport = report
                self.singleRenderedKey = sig
                self.onUpdateSuggestedTitles(output.suggestedTitles)
                self.onUpdateIncludedTokens(output.includedTokens)
                if let uiImg {
                    self.singleRenderedImage = uiImg
                    if self.liveFilmBlendIntensity == nil {
                        self.filmBlendHoldIntensity = nil
                    }
                    self.deckStageCache?.storePosterImage(
                        uiImg,
                        forPack: self.activeStylePack,
                        projectId: snap.tripId,
                        signature: sig,
                        fontGeneration: ArtboardFontRegistry.fontGeneration
                    )
                    self.lowResSingleImage = nil
                    self.previousSingleImage = nil
                    self.renderFailedMessage = nil
                    self.store.clearImportedPreviewSeed()
                    self.notifyDepthCoverLockIfPresent(
                        output: output,
                        contextKey: "\(snap.tripId)|r\(snap.projectRevision)|\(sig)"
                    )
                    if !self.store.isReadOnlyDemoSession && !self.store.snapshot.isBuiltInDemo,
                       let cgForCache = cgOpt, report.unresolvedViolations.isEmpty
                    {
                        let snapForCache = self.store.snapshot
                        let writeToken = FolioDiskCoverCache.shared.captureWriteToken(forProjectId: snapForCache.tripId)
                        Task.detached(priority: .utility) {
                            let identity = FolioOutputIdentity.compute(from: snapForCache)
                            let coverId = identity.coverIdentity(maxPixelEdge: 600)
                            let scaled = LocalAssetStore.scaleDownCGImage(cgForCache, maxPixelSize: 600) ?? cgForCache
                            let coverUI = UIImage(cgImage: scaled)
                            await MainActor.run {
                                FolioMemoryCoverCache.shared.store(
                                    image: coverUI,
                                    projectId: snapForCache.tripId,
                                    layoutIdentity: identity.layoutIdentity,
                                    coverIdentity: coverId
                                )
                            }
                            if FolioDiskCoverCache.isEligibleForDiskCache(snapshot: snapForCache) {
                                FolioDiskCoverCache.shared.storeCoverAsync(
                                    cgImage: scaled,
                                    projectId: snapForCache.tripId,
                                    layoutIdentity: identity.layoutIdentity,
                                    coverIdentity: coverId,
                                    writeToken: writeToken
                                )
                            }
                        }
                    }
                } else if self.singleRenderedImage == nil {
                    self.renderFailedMessage = fzL("stage.preview_load_failed")
                }
                if report.protectedFaceCount > 0 && self.lastFaceHaloSignature != sig {
                    self.lastFaceHaloSignature = sig
                    self.triggerFaceAvoidHalo(report: report)
                }
                if triggerHeroGuardFeedback {
                    self.triggerHeroGuardPulse()
                }
            }
        }
    }

    private func prepareFilmBlendPairIfNeeded() {
        let anchorKey = filmBlendAnchorSignature
        guard FilmBlendRenderCoordinatorPolicy.shouldStartNewBlendTask(
            anchorKey: anchorKey,
            readyKey: filmBlendPairKey,
            hasReadyImages: filmBlendZeroImage != nil && filmBlendFullImage != nil,
            inFlightKey: filmBlendInFlightKey
        ) else {
            return
        }
        let baseSnap = store.snapshot
        let targetPack = scrolledPack ?? activeStylePack
        let isFlagship = isFlagshipPackMode

        filmBlendTask?.cancel()
        filmBlendInFlightKey = anchorKey
        filmBlendTask = Task.detached(priority: .userInitiated) {
            defer {
                Task { @MainActor in
                    if self.filmBlendInFlightKey == anchorKey {
                        self.filmBlendInFlightKey = nil
                    }
                }
            }
            func makeSnapshot(intensity: Double) -> FolioSnapshot {
                var snap = baseSnap
                var d = snap.resolvedArtboardDraft()
                d.filmIntensityScale = intensity
                snap.artboardDraft = d
                if isFlagship {
                    return RealPhotoArtboardEngine.applyingStylePackDraftTransform(
                        to: snap,
                        pack: targetPack,
                        isCurrentSelectedPack: true
                    )
                }
                return snap
            }

            guard !Task.isCancelled else { return }
            let zeroSnap = makeSnapshot(intensity: 0.0)
            let fullSnap = makeSnapshot(intensity: 1.0)
            guard let zeroOut = RealPhotoArtboardEngine.buildArtboard(from: zeroSnap),
                  let fullOut = RealPhotoArtboardEngine.buildArtboard(from: fullSnap)
            else { return }

            guard !Task.isCancelled else { return }
            let zeroCG = RealPhotoArtboardEngine.render(output: zeroOut, scale: 0.72, strict: false).image
            guard !Task.isCancelled else { return }
            let fullCG = RealPhotoArtboardEngine.render(output: fullOut, scale: 0.72, strict: false).image
            guard !Task.isCancelled, let zeroCG, let fullCG else { return }

            let zImg = UIImage(cgImage: zeroCG)
            let fImg = UIImage(cgImage: fullCG)
            await MainActor.run {
                guard self.filmBlendAnchorSignature == anchorKey else { return }
                self.filmBlendPairKey = anchorKey
                self.filmBlendZeroImage = zImg
                self.filmBlendFullImage = fImg
            }
        }
    }

    private func syncCallbacks(for pack: FolioStylePack) {
        if let out = outputByPack[pack] {
            onUpdateSuggestedTitles(out.suggestedTitles)
            onUpdateIncludedTokens(out.includedTokens)
        }
    }

    private func triggerFaceAvoidHalo(report: ArtboardSolverResult) {
        let zones = report.protectedFaceZones
        guard !zones.isEmpty else { return }
        let humanCount = zones.filter { $0.kind == .human }.count
        let petCount = zones.filter { $0.kind == .pet }.count

        let message: String
        if humanCount > 0 && petCount > 0 {
            message = fzL("stage.guard.faces_and_pets")
        } else if petCount > 0 {
            message = fzL("stage.guard.pets")
        } else {
            message = fzL("stage.guard.faces", humanCount)
        }

        faceHaloTask?.cancel()
        faceHaloTask = Task { @MainActor in
            withAnimation(.easeIn(duration: reduceMotion ? 0.16 : 0.24)) {
                faceHaloOpacity = 0.72
                faceAvoidBanner = message
            }
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: reduceMotion ? 0.18 : 0.33)) {
                faceHaloOpacity = 0
            }
            try? await Task.sleep(nanoseconds: 1_880_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                faceAvoidBanner = nil
            }
        }
    }

    private func triggerHeroGuardPulse(customMessage: String? = nil) {
        let resolvedMessage = customMessage ?? fzL("stage.guard.hero")
        heroGuardTask?.cancel()
        heroGuardTask = Task { @MainActor in
            if !reduceMotion {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.60)) {
                    pinPulseScale = 1.24
                }
            }
            withAnimation(.easeOut(duration: 0.18)) {
                heroGuardBanner = resolvedMessage
            }
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard !Task.isCancelled else { return }
            if !reduceMotion {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                    pinPulseScale = 1.0
                }
            }
            try? await Task.sleep(nanoseconds: 1_750_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                heroGuardBanner = nil
            }
        }
    }

    /// Computes the default auto/face-safe crop center in normalized `0...1` source coordinates for tactile snap detents.
    static func computeAutoFocusCenter(
        slotRect: CGRect,
        asset: ArtboardAssetMeta,
        hasFaces: Bool
    ) -> CGPoint {
        let probe = ArtboardPhotoNode(
            x: slotRect.minX,
            y: slotRect.minY,
            w: slotRect.width,
            h: slotRect.height,
            asset: asset.file,
            mask: ArtboardPhotoMask(shape: .rect),
            cropIntent: hasFaces ? .keepAllFaces : .salientCenter
        )
        let crop = ArtboardConstraintSolver.computeCropRect(photo: probe, asset: asset).crop
        let w = max(1.0, asset.cgPixelSize.width)
        let h = max(1.0, asset.cgPixelSize.height)
        return CGPoint(
            x: min(1.0, max(0.0, crop.midX / w)),
            y: min(1.0, max(0.0, crop.midY / h))
        )
    }
}

/// Shared minimalist darkroom copper-frame single-finger focus drag overlay (used identically in Single-Page Stage & Multi-Page Deck).
/// - Strictly single-finger drag (zero pinch-zoom gestures to avoid conflicting with Contact Sheet pinch-out)
/// - Uses graded proxy image during drag (never flashes raw ungraded original)
/// - Commits focus ONCE on drag end; system interruption / scene background discards temporary drag without mutating store
/// - For cross-spread halves, previews the EXACT left or right half (`CrossSpreadPageRole`) with live vertical pan tracking 1:1 to persisted render
struct ArtboardInFrameFocusOverlay: View {
    let assetToken: String
    let assetMeta: ArtboardAssetMeta
    let manualGrade: ManualGrade?
    let isMonochrome: Bool
    let viewRect: CGRect
    let framingOverride: ArtboardPhotoFramingOverride
    let autoFocusCenter: CGPoint
    let crossSpreadRole: CrossSpreadPageRole?
    let palette: DarkroomPalette
    let onCommitFocus: (Double, Double) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragStartFocus: CGPoint?
    @State private var liveFocus: CGPoint?
    @State private var gradedProxyImage: UIImage?
    @State private var isSnappedToAuto: Bool = false
    @State private var didTriggerSnapHaptic: Bool = false
    @State private var didTriggerSplitWarningHaptic: Bool = false
    @State private var cornerBreathScale: CGFloat = 1.04

    private var isCrossSpreadHalf: Bool {
        crossSpreadRole != nil
    }

    private var baseFocus: CGPoint {
        switch framingOverride.mode {
        case .customFocus:
            return CGPoint(x: framingOverride.focusX, y: framingOverride.focusY)
        case .auto, .fitWhole:
            return isCrossSpreadHalf ? CGPoint(x: 0.5, y: 0.5) : autoFocusCenter
        }
    }

    private var displayedFocus: CGPoint {
        liveFocus ?? baseFocus
    }

    private func discardTemporaryDrag() {
        dragStartFocus = nil
        liveFocus = nil
        isSnappedToAuto = false
        didTriggerSnapHaptic = false
        didTriggerSplitWarningHaptic = false
    }

    var body: some View {
        let imgW = max(1.0, assetMeta.cgPixelSize.width)
        let imgH = max(1.0, assetMeta.cgPixelSize.height)
        let imgAR = imgW / imgH
        let slotAR = max(0.05, viewRect.width / max(1.0, viewRect.height))

        let focus = displayedFocus
        let isExceedingCrossSpreadSplit = isCrossSpreadHalf
            && liveFocus != nil
            && abs(focus.x - 0.5) > RealPhotoArtboardEngine.crossSpreadHorizontalFocusTolerance

        let previewLayout: (drawW: CGFloat, drawH: CGFloat, offsetX: CGFloat, offsetY: CGFloat, maxPanX: CGFloat, maxPanY: CGFloat) = {
            if let role = crossSpreadRole {
                let splitDrift = Double(focus.x - 0.5) * 0.35
                let spec = RealPhotoArtboardEngine.crossSpreadCropSpec(
                    role: role,
                    userFocusY: Double(focus.y),
                    sourcePixelSize: assetMeta.cgPixelSize,
                    slotAspect: Double(slotAR),
                    horizontalSplitDrift: splitDrift
                )
                let crop = spec.cropRect
                let scale = viewRect.width / max(1.0, crop.width)
                let drawW = imgW * scale
                let drawH = imgH * scale
                let offsetX = (imgW * 0.5 - crop.midX) * scale
                let offsetY = (imgH * 0.5 - crop.midY) * scale
                return (
                    drawW: drawW,
                    drawH: drawH,
                    offsetX: offsetX,
                    offsetY: offsetY,
                    maxPanX: max(0, drawW - viewRect.width),
                    maxPanY: max(0, drawH - viewRect.height)
                )
            } else {
                // Single-frame cover dimensions inside `viewRect` mapping 1:1 to `computeCropRect`
                let coverW: CGFloat = (imgAR > slotAR) ? (viewRect.height * imgAR) : viewRect.width
                let coverH: CGFloat = (imgAR > slotAR) ? viewRect.height : (viewRect.width / max(0.05, imgAR))
                let maxPanX = max(0, coverW - viewRect.width)
                let maxPanY = max(0, coverH - viewRect.height)
                let cropW = (imgAR > slotAR) ? (imgH * slotAR) : imgW
                let cropH = (imgAR > slotAR) ? imgH : (imgW / max(0.05, slotAR))
                let cx = min(max(focus.x * imgW - cropW * 0.5, 0), max(0, imgW - cropW))
                let cy = min(max(focus.y * imgH - cropH * 0.5, 0), max(0, imgH - cropH))
                let fracX = (imgW - cropW) > 0.5 ? (cx / (imgW - cropW)) : 0.5
                let fracY = (imgH - cropH) > 0.5 ? (cy / (imgH - cropH)) : 0.5
                return (
                    drawW: coverW,
                    drawH: coverH,
                    offsetX: (0.5 - fracX) * maxPanX,
                    offsetY: (0.5 - fracY) * maxPanY,
                    maxPanX: maxPanX,
                    maxPanY: maxPanY
                )
            }
        }()

        ZStack {
            // Live direct-manipulation preview using graded proxy (enabled for BOTH single frames & cross-spread halves!)
            if liveFocus != nil, let liveImg = gradedProxyImage {
                Image(uiImage: liveImg)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: previewLayout.drawW, height: previewLayout.drawH)
                    .offset(x: previewLayout.offsetX, y: previewLayout.offsetY)
                    .frame(width: viewRect.width, height: viewRect.height)
                    .clipped()
            }

            // Subtle darkroom rule-of-thirds guides + 8pt L-shaped viewfinder corner brackets
            Canvas { context, size in
                var grid = Path()
                for i in 1...2 {
                    let gx = size.width * CGFloat(i) / 3.0
                    let gy = size.height * CGFloat(i) / 3.0
                    grid.move(to: CGPoint(x: gx, y: 0))
                    grid.addLine(to: CGPoint(x: gx, y: size.height))
                    grid.move(to: CGPoint(x: 0, y: gy))
                    grid.addLine(to: CGPoint(x: size.width, y: gy))
                }
                context.stroke(
                    grid,
                    with: .color(Color.white.opacity(liveFocus != nil ? 0.42 : 0.22)),
                    lineWidth: 0.75
                )

                // Center auto-snap reticle when passing through auto/face-safe center
                if isSnappedToAuto {
                    let cxMid = size.width * 0.5
                    let cyMid = size.height * 0.5
                    var cross = Path()
                    cross.move(to: CGPoint(x: cxMid - 10, y: cyMid))
                    cross.addLine(to: CGPoint(x: cxMid + 10, y: cyMid))
                    cross.move(to: CGPoint(x: cxMid, y: cyMid - 10))
                    cross.addLine(to: CGPoint(x: cxMid, y: cyMid + 10))
                    context.stroke(cross, with: .color(palette.copperAccent), lineWidth: 1.5)
                }
            }
            .frame(width: viewRect.width, height: viewRect.height)
            .allowsHitTesting(false)

            // Crisp copper darkroom viewfinder frame + 8pt L-shaped corner reticles (zero permanent instructional pills!)
            ZStack {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(palette.copperAccent.opacity(0.82), lineWidth: 1.5)

                Canvas { ctx, sz in
                    let arm: CGFloat = min(10.0, min(sz.width, sz.height) * 0.16)
                    let inset: CGFloat = 1.5
                    var corners = Path()
                    // Top-Left
                    corners.move(to: CGPoint(x: inset, y: inset + arm))
                    corners.addLine(to: CGPoint(x: inset, y: inset))
                    corners.addLine(to: CGPoint(x: inset + arm, y: inset))
                    // Top-Right
                    corners.move(to: CGPoint(x: sz.width - inset - arm, y: inset))
                    corners.addLine(to: CGPoint(x: sz.width - inset, y: inset))
                    corners.addLine(to: CGPoint(x: sz.width - inset, y: inset + arm))
                    // Bottom-Left
                    corners.move(to: CGPoint(x: inset, y: sz.height - inset - arm))
                    corners.addLine(to: CGPoint(x: inset, y: sz.height - inset))
                    corners.addLine(to: CGPoint(x: inset + arm, y: sz.height - inset))
                    // Bottom-Right
                    corners.move(to: CGPoint(x: sz.width - inset - arm, y: sz.height - inset))
                    corners.addLine(to: CGPoint(x: sz.width - inset, y: sz.height - inset))
                    corners.addLine(to: CGPoint(x: sz.width - inset, y: sz.height - inset - arm))
                    ctx.stroke(corners, with: .color(palette.copperAccent), lineWidth: 2.5)
                }
                .scaleEffect(reduceMotion ? 1.0 : cornerBreathScale)
            }
            .frame(width: viewRect.width, height: viewRect.height)
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion else {
                    cornerBreathScale = 1.0
                    return
                }
                cornerBreathScale = 1.04
                withAnimation(.easeOut(duration: 0.18)) {
                    cornerBreathScale = 1.0
                }
            }

            // Ephemeral single-line micro-cue ONLY on active exception (splitting cross-spread) or snap detent
            if isExceedingCrossSpreadSplit || (liveFocus != nil && isSnappedToAuto) {
                VStack {
                    Text(isExceedingCrossSpreadSplit ? fzL("stage.framing.split_spread") : fzL("stage.framing.centered"))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.studioPrimaryInk)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.74))
                        .clipShape(Capsule())
                        .padding(.top, 8)
                    Spacer()
                }
                .frame(width: viewRect.width, height: viewRect.height)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(width: viewRect.width, height: viewRect.height)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    if dragStartFocus == nil {
                        dragStartFocus = baseFocus
                    }
                    let start = dragStartFocus ?? baseFocus
                    // Direct manipulation: dragging image right moves crop focal center left
                    let sensitivityX = max(120.0, Double(max(viewRect.width, previewLayout.maxPanX)))
                    let sensitivityY = isCrossSpreadHalf
                        ? max(240.0, Double(viewRect.height) * 1.6)
                        : max(120.0, Double(max(viewRect.height, previewLayout.maxPanY)))
                    let deltaXNorm = Double(value.translation.width) / sensitivityX
                    let deltaYNorm = Double(value.translation.height) / sensitivityY

                    let rawX: Double = {
                        if isCrossSpreadHalf && abs(value.translation.height) > abs(value.translation.width) * 1.35 && abs(deltaXNorm) <= RealPhotoArtboardEngine.crossSpreadHorizontalFocusTolerance {
                            return 0.5
                        }
                        return min(1.0, max(0.0, Double(start.x) - deltaXNorm))
                    }()
                    let rawY = min(1.0, max(0.0, Double(start.y) - deltaYNorm))

                    if isCrossSpreadHalf {
                        let willSplit = abs(rawX - 0.5) > RealPhotoArtboardEngine.crossSpreadHorizontalFocusTolerance
                        if willSplit && !didTriggerSplitWarningHaptic {
                            FolioHaptics.trigger(.detent)
                            didTriggerSplitWarningHaptic = true
                        } else if !willSplit && didTriggerSplitWarningHaptic {
                            didTriggerSplitWarningHaptic = false
                        }
                    }

                    // Tactile snap when crossing the auto / face-safe focal center
                    let snapTarget = isCrossSpreadHalf ? CGPoint(x: 0.5, y: 0.5) : autoFocusCenter
                    let nearAutoX = abs(rawX - Double(snapTarget.x)) < 0.028
                    let nearAutoY = abs(rawY - Double(snapTarget.y)) < 0.028
                    let snapped = nearAutoX && nearAutoY
                    if snapped {
                        if !didTriggerSnapHaptic {
                            FolioHaptics.trigger(.detent)
                            didTriggerSnapHaptic = true
                        }
                        isSnappedToAuto = true
                        liveFocus = snapTarget
                    } else {
                        if didTriggerSnapHaptic && (abs(rawX - Double(snapTarget.x)) > 0.05 || abs(rawY - Double(snapTarget.y)) > 0.05) {
                            didTriggerSnapHaptic = false
                        }
                        isSnappedToAuto = false
                        liveFocus = CGPoint(x: rawX, y: rawY)
                    }
                }
                .onEnded { _ in
                    guard let finalPt = liveFocus else {
                        discardTemporaryDrag()
                        return
                    }
                    discardTemporaryDrag()
                    onCommitFocus(Double(finalPt.x), Double(finalPt.y))
                }
        )
        .position(x: viewRect.midX, y: viewRect.midY)
        .task(id: "\(assetToken)|\(isMonochrome)|\(manualGrade?.tempDeltaK ?? 0)") {
            let tok = assetToken
            let g = manualGrade
            let mono = isMonochrome
            let proxy: UIImage? = await Task.detached(priority: .userInitiated) {
                if g == nil && !mono {
                    return LocalAssetStore.shared.loadDisplayUIImage(for: tok, tier: .display)
                }
                return DarkroomRenderer.shared.renderGradedUIImage(for: tok, grade: g, isMonochrome: mono, tier: .display)
            }.value
            if !Task.isCancelled {
                gradedProxyImage = proxy
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                discardTemporaryDrag()
            }
        }
        .onDisappear {
            discardTemporaryDrag()
        }
        .accessibilityIdentifier("stage_inframe_focus_overlay")
    }
}
#endif
