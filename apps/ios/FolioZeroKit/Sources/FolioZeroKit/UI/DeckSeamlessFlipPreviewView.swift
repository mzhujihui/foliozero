import SwiftUI

/// Pure pinch-zoom relay & scrubber tooltip math for `DeckSeamlessFlipPreviewView` (platform-independent for unit testing).
public enum DeckPinchRelayPolicy {
    public static let minLiveScale: CGFloat = 0.96
    public static let maxLiveScale: CGFloat = 3.0
    public static let handoffCommitThreshold: CGFloat = 1.08

    /// Clamps continuous live pinch scale during relay zoom without ever resetting the active pinch recognizer.
    public static func clampedLiveScale(_ rawScale: CGFloat) -> CGFloat {
        guard rawScale.isFinite else { return 1.0 }
        return min(maxLiveScale, max(minLiveScale, rawScale))
    }

    /// Commits to the dedicated zoom inspection scroll view ONLY when the user finishes a pinch above 1.08x.
    public static func shouldCommitToZoomInspection(finalScale: CGFloat) -> Bool {
        finalScale > handoffCommitThreshold
    }

    /// Compact floating scrubber thumb label (`04–05 跨页` or `03 / 07`) with zero instructional fluff.
    public static func scrubberTooltipText(for anchor: DeckSeamlessFlipAnchor, totalPages: Int) -> String {
        if let rightIdx = anchor.pairedRightPageIndex {
            return fzL("flip.tooltip_spread", anchor.pageIndex + 1, rightIdx + 1)
        }
        return String(format: "%02d / %02d", anchor.pageIndex + 1, max(1, totalPages))
    }
}

#if canImport(UIKit)
import UIKit

/// Immutable, read-only snapshot passed into `DeckSeamlessFlipPreviewView`.
/// Reuses the exact `UIImage` instances already rendered in the active generation (zero secondary full-size decode)
/// and holds no `SurfaceStore` reference so flipping can never mutate the draft or append undo entries.
public struct DeckSeamlessFlipSnapshot: Identifiable {
    public let id: UUID
    public let projectId: String
    public let generation: UInt64
    public let outputIdentity: String
    public let outputs: [RealPhotoArtboardOutput]
    public let segments: [DeckSeamlessFlipSegment]
    public let orderedImages: [UIImage]
    public let initialPageIndex: Int
    public let focusCrossSpreadOnAppear: Bool
    public let isLegacyDeck: Bool
    public let isReadOnlyDemo: Bool

    /// Native multi-page deck initializer (supports cross-spread 3-anchor segments & on-demand HD zoom upgrade).
    public init?(
        projectId: String = "",
        generation: UInt64,
        outputIdentity: String = "",
        outputs: [RealPhotoArtboardOutput],
        imagesByIndex: [Int: UIImage],
        initialPageIndex: Int,
        focusCrossSpreadOnAppear: Bool = false,
        isReadOnlyDemo: Bool = false
    ) {
        let total = outputs.count
        guard total > 1 else { return nil }
        var ordered: [UIImage] = []
        ordered.reserveCapacity(total)
        for idx in 0..<total {
            guard let img = imagesByIndex[idx] else { return nil }
            ordered.append(img)
        }
        let items = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)
        let builtSegments: [DeckSeamlessFlipSegment] = items.map { item in
            switch item {
            case .singlePage(let idx, _, _, _):
                return .single(pageIndex: idx)
            case .crossSpreadPair(let l, let r, let tok):
                return .crossSpread(leftPageIndex: l, rightPageIndex: r, assetToken: tok)
            }
        }
        self.id = UUID()
        self.projectId = projectId
        self.generation = generation
        self.outputIdentity = outputIdentity
        self.outputs = outputs
        self.segments = builtSegments
        self.orderedImages = ordered
        self.initialPageIndex = min(max(0, initialPageIndex), total - 1)
        self.focusCrossSpreadOnAppear = focusCrossSpreadOnAppear
        self.isLegacyDeck = false
        self.isReadOnlyDemo = isReadOnlyDemo
    }

    /// Verified legacy multi-page (`EditorialPageSpec`) initializer: strictly single-page segments (no fabricated cross-spreads).
    public init?(
        legacyProjectId: String,
        generation: UInt64,
        outputIdentity: String,
        orderedImages: [UIImage],
        initialPageIndex: Int,
        isReadOnlyDemo: Bool = false
    ) {
        let total = orderedImages.count
        guard total > 1 else { return nil }
        self.id = UUID()
        self.projectId = legacyProjectId
        self.generation = generation
        self.outputIdentity = outputIdentity
        self.outputs = []
        self.segments = (0..<total).map { .single(pageIndex: $0) }
        self.orderedImages = orderedImages
        self.initialPageIndex = min(max(0, initialPageIndex), total - 1)
        self.focusCrossSpreadOnAppear = false
        self.isLegacyDeck = true
        self.isReadOnlyDemo = isReadOnlyDemo
    }

    public var totalPages: Int {
        orderedImages.count
    }

    public func buildLayout(viewportSize: CGSize, displayScale: CGFloat) -> DeckSeamlessFlipLayout {
        if !isLegacyDeck && !outputs.isEmpty {
            return DeckSeamlessFlipLayout.build(
                outputs: outputs,
                viewportSize: viewportSize,
                displayScale: displayScale
            )
        }
        return DeckSeamlessFlipLayout.build(
            segments: segments,
            totalPages: totalPages,
            viewportSize: viewportSize,
            displayScale: displayScale
        )
    }
}

/// One-shot navigation request driven by scrubber, VoiceOver step buttons, or DEBUG automation.
private struct FlipNavigationCommand: Equatable {
    let id: UUID
    let targetAnchorIndex: Int
    let animated: Bool
    let isScrubberDrag: Bool
}

/// Active zoom inspection target (reuses exact single-page or cross-spread `UIImage` references; zero combined bitmap stitching).
private struct DeckZoomInspectionTarget: Equatable {
    let anchor: DeckSeamlessFlipAnchor
    let isFromPanoramic: Bool
    let initialScale: CGFloat
}

/// Dedicated full-screen read-only horizontal flip preview powered by a single UIKit `UIScrollView` engine.
/// Wave 2 upgrades:
/// - Physical anchor scrubber track (proportional widths: single = 1x, cross-spread = 2x split into 3 anchor zones; <=1 update/frame; zero continuous buzz)
/// - HUD whole-spread minimap with live visible-window indicator + explicit「看整幅 / 返回阅读」panoramic spread mode (wide viewports prefer panoramic fit)
/// - Up to 3x pinch-to-zoom inspection layer (installed on stable scroll parent; freezes outer scroll; double-tap reset; on-demand synchronized HD upgrade)
/// - One-shot「分享整本」emits `DeckFlipShareRequest` and dismisses flip FIRST so root view validates identity after `fullScreenCover(onDismiss:)`
public struct DeckSeamlessFlipPreviewView: View {
    public let snapshot: DeckSeamlessFlipSnapshot
    public let palette: DarkroomPalette
    public let onClose: () -> Void
    public let onRequestShareWholeBook: ((DeckFlipShareRequest) -> Void)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeAnchorIndex: Int = 0
    @State private var activeAnchor: DeckSeamlessFlipAnchor? = nil
    @State private var totalAnchorsCount: Int = 0
    @State private var currentScrollOffsetX: CGFloat = 0
    @State private var currentLayout: DeckSeamlessFlipLayout? = nil
    @State private var currentViewportSize: CGSize = .zero

    @State private var isHUDVisible: Bool = true
    @State private var hudAutoFadeTask: Task<Void, Never>? = nil
    @State private var isScrubbingTrack: Bool = false
    @State private var scrubberLastFrameTime: CFTimeInterval = 0
    @State private var scrubberPreviewAnchorIndex: Int? = nil

    @State private var isPanoramicMode: Bool = false
    @State private var panoramicLivePinchScale: CGFloat = 1.0
    @State private var didAutoEnableWidePanorama: Bool = false
    @State private var zoomTarget: DeckZoomInspectionTarget? = nil
    @State private var liveZoomScaleReadout: CGFloat = 1.0
    @State private var isLivePinchingOuter: Bool = false
    @State private var upgradedHDImagesByPage: [Int: UIImage] = [:]
    @State private var hdUpgradeTask: Task<Void, Never>? = nil

    @State private var pullDownOffsetY: CGFloat = 0
    @State private var pullDownBackdropAlpha: Double = 1.0
    @State private var presentationRevealProgress: CGFloat = 0.0
    @State private var navCommand: FlipNavigationCommand? = nil
    @State private var didCommitClose: Bool = false
    @State private var isSubmittingShare: Bool = false
    @State private var coverFadeInOpacity: Double = 1.0

    #if DEBUG
    static let debugScrollToTargetNotification = Notification.Name("FolioZeroDebugSeamlessFlipScrollToTarget")
    #endif

    public init(
        snapshot: DeckSeamlessFlipSnapshot,
        palette: DarkroomPalette,
        onClose: @escaping () -> Void,
        onRequestShareWholeBook: ((DeckFlipShareRequest) -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.palette = palette
        self.onClose = onClose
        self.onRequestShareWholeBook = onRequestShareWholeBook
    }

    private var studioBg: Color { palette.studioStageBg }
    private var hudSurface: Color { palette.studioOverlaySurface.opacity(0.92) }
    private var hudPrimaryInk: Color { palette.studioPrimaryInk }
    private var hudSecondaryInk: Color { palette.studioSecondaryInk }
    private var hudCopper: Color { palette.studioCopperInk }
    private var hudBorder: Color { Color.white.opacity(0.14) }

    private var effectiveHUDVisible: Bool {
        !isLivePinchingOuter && (voiceOverEnabled || isHUDVisible || isScrubbingTrack || isPanoramicMode || isSubmittingShare)
    }

    private var canShareWholeBook: Bool {
        !snapshot.isReadOnlyDemo && onRequestShareWholeBook != nil && !snapshot.outputIdentity.isEmpty
    }

    private var displayReadout: String {
        if let anchor = activeAnchor {
            if isPanoramicMode, let rightIdx = anchor.pairedRightPageIndex {
                return fzL("flip.readout_panorama", anchor.pageIndex + 1, rightIdx + 1, snapshot.totalPages)
            }
            if let rightIdx = anchor.pairedRightPageIndex, let suffix = anchor.position.shortSuffix {
                return String(format: "%02d–%02d/%02d · %@", anchor.pageIndex + 1, rightIdx + 1, snapshot.totalPages, suffix)
            }
            return anchor.hudReadout(totalPages: snapshot.totalPages)
        }
        return String(format: "%02d / %02d", snapshot.initialPageIndex + 1, snapshot.totalPages)
    }

    private var activeSpreadPair: (left: Int, right: Int)? {
        guard let anchor = activeAnchor, let rightIdx = anchor.pairedRightPageIndex else { return nil }
        return (anchor.pageIndex, rightIdx)
    }

    private var isSpreadActive: Bool {
        activeSpreadPair != nil
    }

    private func triggerSingleClose(immediate: Bool = false) {
        guard !didCommitClose else { return }
        didCommitClose = true
        hudAutoFadeTask?.cancel()
        hdUpgradeTask?.cancel()
        if immediate || reduceMotion {
            onClose()
            return
        }
        withAnimation(.easeIn(duration: 0.16)) {
            presentationRevealProgress = 0.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            onClose()
        }
    }

    private func triggerShareWholeBook() {
        guard canShareWholeBook, !isSubmittingShare, !didCommitClose else { return }
        isSubmittingShare = true
        hudAutoFadeTask?.cancel()
        let request = DeckFlipShareRequest(
            projectId: snapshot.projectId,
            outputIdentity: snapshot.outputIdentity,
            generation: snapshot.generation
        )
        onRequestShareWholeBook?(request)
        triggerSingleClose()
    }

    private func scheduleHUDAutoFade() {
        hudAutoFadeTask?.cancel()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--folio-flip-keep-hud=1") {
            return
        }
        #endif
        guard !voiceOverEnabled,
              !isScrubbingTrack,
              !isPanoramicMode,
              zoomTarget == nil,
              !isSubmittingShare,
              isHUDVisible
        else { return }
        hudAutoFadeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            guard !Task.isCancelled,
                  !self.voiceOverEnabled,
                  !self.isScrubbingTrack,
                  !self.isPanoramicMode,
                  self.zoomTarget == nil,
                  !self.isSubmittingShare
            else { return }
            withAnimation(self.reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.24)) {
                self.isHUDVisible = false
            }
        }
    }

    private func revealHUDAndResetTimer() {
        if !isHUDVisible {
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20)) {
                isHUDVisible = true
            }
        }
        scheduleHUDAutoFade()
    }

    private func enterZoomInspection(initialScale: CGFloat = 1.0) {
        guard let anchor = activeAnchor ?? currentLayout?.anchors.first else { return }
        let clamped = max(1.0, min(3.0, initialScale))
        hudAutoFadeTask?.cancel()
        isLivePinchingOuter = false
        liveZoomScaleReadout = clamped
        zoomTarget = DeckZoomInspectionTarget(
            anchor: anchor,
            isFromPanoramic: isPanoramicMode,
            initialScale: clamped
        )
    }

    private func exitZoomInspection() {
        hdUpgradeTask?.cancel()
        hdUpgradeTask = nil
        zoomTarget = nil
        liveZoomScaleReadout = 1.0
        scheduleHUDAutoFade()
    }

    private func requestOnDemandHDUpgradeIfNeeded(for anchor: DeckSeamlessFlipAnchor, zoomScale: CGFloat) {
        guard !snapshot.isLegacyDeck, zoomScale >= 1.35 else { return }
        let neededPages: [Int] = {
            if let rightIdx = anchor.pairedRightPageIndex {
                return [anchor.pageIndex, rightIdx]
            }
            return [anchor.pageIndex]
        }()
        guard neededPages.contains(where: { upgradedHDImagesByPage[$0] == nil }) else { return }
        guard hdUpgradeTask == nil else { return }

        let targetGen = snapshot.generation
        let targetOutputs = snapshot.outputs
        hdUpgradeTask = Task {
            // Render all required pages (both halves simultaneously for a cross-spread before swapping!)
            var renderedPair: [Int: UIImage] = [:]
            for idx in neededPages {
                guard !Task.isCancelled, idx < targetOutputs.count else { return }
                let pageOut = targetOutputs[idx]
                let cg: CGImage? = await FolioRenderScheduler.shared.schedule(
                    dedupeKey: "flip_hd_zoom|\(snapshot.outputIdentity)|g\(targetGen)|p\(idx)",
                    priority: .stageHero,
                    lane: .heavy
                ) {
                    let (strictCG, report) = RealPhotoArtboardEngine.render(
                        output: pageOut,
                        scale: 1.0,
                        strict: true
                    )
                    guard let strictCG, report.unresolvedViolations.isEmpty else { return nil }
                    return strictCG
                }
                guard let cg, !Task.isCancelled else {
                    await MainActor.run { self.hdUpgradeTask = nil }
                    return
                }
                renderedPair[idx] = UIImage(cgImage: cg)
            }
            await MainActor.run {
                self.hdUpgradeTask = nil
                guard !Task.isCancelled,
                      self.snapshot.generation == targetGen,
                      self.zoomTarget != nil
                else { return }
                // Atomic swap for both spread halves simultaneously
                for (k, v) in renderedPair {
                    self.upgradedHDImagesByPage[k] = v
                }
            }
        }
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let safeSize = rootGeo.size
            let pullScale = max(0.86, 1.0 - (pullDownOffsetY / max(620, safeSize.height)) * 0.14)
            let revealScale: CGFloat = reduceMotion ? 1.0 : (0.96 + 0.04 * presentationRevealProgress)
            let revealAlpha: Double = Double(presentationRevealProgress)

            ZStack {
                // Unified neutral darkroom backdrop (symmetrical in-place dim-in <-> pull-down dismiss)
                studioBg
                    .opacity(pullDownBackdropAlpha * revealAlpha)
                    .ignoresSafeArea()

                // 1. Primary UIKit single-engine horizontal scroll view (frozen when panoramic or zoomed)
                DeckSeamlessFlipScrollViewRepresentable(
                    snapshot: snapshot,
                    displayScale: displayScale,
                    reduceMotion: reduceMotion,
                    navCommand: navCommand,
                    isActiveScene: scenePhase == .active,
                    isOuterScrollFrozen: zoomTarget != nil || isPanoramicMode,
                    onLayoutUpdated: { layout, vpSize in
                        currentLayout = layout
                        currentViewportSize = vpSize
                        if DeckSeamlessFlipLayout.prefersPanoramicSpreadFit(for: vpSize),
                           isSpreadActive,
                           !didAutoEnableWidePanorama
                        {
                            didAutoEnableWidePanorama = true
                            isPanoramicMode = true
                        }
                    },
                    onScrollOffsetChanged: { offsetX in
                        currentScrollOffsetX = offsetX
                    },
                    onAnchorChanged: { anchor, totalAnchors, shouldHaptic in
                        let changed = (activeAnchor?.id != anchor.id)
                        activeAnchor = anchor
                        activeAnchorIndex = anchor.index
                        totalAnchorsCount = totalAnchors
                        if !anchor.isSpread && isPanoramicMode {
                            isPanoramicMode = false
                        }
                        if changed && shouldHaptic && !isScrubbingTrack {
                            FolioHapticsEngine.shared.triggerPageFlip()
                        }
                        if changed && !isScrubbingTrack {
                            scheduleHUDAutoFade()
                        }
                    },
                    onToggleHUD: {
                        guard !voiceOverEnabled else { return }
                        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20)) {
                            isHUDVisible.toggle()
                        }
                        if isHUDVisible {
                            scheduleHUDAutoFade()
                        } else {
                            hudAutoFadeTask?.cancel()
                        }
                    },
                    onLivePinchChanged: { pinching, liveScale in
                        isLivePinchingOuter = pinching
                        if pinching {
                            hudAutoFadeTask?.cancel()
                            liveZoomScaleReadout = liveScale
                        } else {
                            scheduleHUDAutoFade()
                        }
                    },
                    onPinchCommitted: { finalScale in
                        guard zoomTarget == nil else { return }
                        enterZoomInspection(initialScale: finalScale)
                    },
                    onPullDownProgress: { offsetY, alpha in
                        pullDownOffsetY = offsetY
                        pullDownBackdropAlpha = alpha
                    },
                    onPullDownCommit: {
                        triggerSingleClose(immediate: true)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity((isPanoramicMode || zoomTarget != nil) ? 0.0 : (coverFadeInOpacity * revealAlpha))
                .offset(y: pullDownOffsetY)
                .scaleEffect(pullScale * revealScale)

                // 2. Explicit Whole-Spread Panoramic Mode (reuses the exact same two UIImage references at 0pt seam, zero stitched bitmap)
                if isPanoramicMode, zoomTarget == nil, let pair = activeSpreadPair,
                   pair.left < snapshot.orderedImages.count,
                   pair.right < snapshot.orderedImages.count
                {
                    panoramicSpreadView(
                        leftImage: snapshot.orderedImages[pair.left],
                        rightImage: snapshot.orderedImages[pair.right],
                        viewportSize: safeSize
                    )
                    .transition(.opacity)
                }

                // 3. Up to 3x Pinch-to-Zoom Inspection Overlay (blocks pull-down, scrubber, and page flip)
                if let target = zoomTarget {
                    zoomInspectionOverlay(target: target, viewportSize: safeSize)
                        .transition(.opacity)
                }

                // 4. Minimal Floating Top & Bottom HUD inside Safe Area (hiding HUD NEVER shifts page layout!)
                if zoomTarget == nil {
                    VStack(spacing: 0) {
                        topHUD(viewportWidth: safeSize.width)
                            .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                            .padding(.top, 6)
                            .padding(.bottom, 16)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color.black.opacity(0.56),
                                        Color.black.opacity(0.18),
                                        Color.clear,
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .ignoresSafeArea(edges: .top)
                                .allowsHitTesting(false)
                            )
                            .opacity(effectiveHUDVisible ? 1.0 : 0.0)
                            .allowsHitTesting(effectiveHUDVisible)
                            .accessibilityHidden(!effectiveHUDVisible)

                        Spacer(minLength: 0)

                        if effectiveHUDVisible {
                            bottomHUDDeck(viewportSize: safeSize)
                                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                                .padding(.top, 14)
                                .padding(.bottom, 10)
                                .background(
                                    LinearGradient(
                                        colors: [
                                            Color.clear,
                                            Color.black.opacity(0.32),
                                            Color.black.opacity(0.66),
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .ignoresSafeArea(edges: .bottom)
                                    .allowsHitTesting(false)
                                )
                                .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20), value: effectiveHUDVisible)
                }
            }
            .onAppear {
                // Symmetrical in-place darkroom expand (220ms scale 0.96 -> 1.0 + backdrop dim-in)
                presentationRevealProgress = 0.0
                coverFadeInOpacity = 1.0
                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeOut(duration: 0.22)) {
                    presentationRevealProgress = 1.0
                }
                scheduleHUDAutoFade()
            }
            .onDisappear {
                hudAutoFadeTask?.cancel()
                hdUpgradeTask?.cancel()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                upgradedHDImagesByPage.removeAll()
                hdUpgradeTask?.cancel()
                hdUpgradeTask = nil
                if zoomTarget != nil {
                    exitZoomInspection()
                }
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Self.debugScrollToTargetNotification)) { note in
                let layout = snapshot.buildLayout(viewportSize: safeSize, displayScale: displayScale)
                let anchors = layout.anchors
                guard !anchors.isEmpty else { return }
                if let mode = note.userInfo?["mode"] as? String {
                    switch mode {
                    case "panorama":
                        if let seam = anchors.first(where: { $0.position == .spreadSeam }) {
                            navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: seam.index, animated: false, isScrubberDrag: false)
                            activeAnchor = seam
                            activeAnchorIndex = seam.index
                            isPanoramicMode = true
                            zoomTarget = nil
                            isHUDVisible = true
                            hudAutoFadeTask?.cancel()
                        }
                        return
                    case "zoom":
                        let desiredScale = (note.userInfo?["scale"] as? CGFloat) ?? 2.2
                        if let seam = anchors.first(where: { $0.position == .spreadSeam }) {
                            activeAnchor = seam
                            activeAnchorIndex = seam.index
                        }
                        isPanoramicMode = false
                        enterZoomInspection(initialScale: desiredScale)
                        return
                    case "reading":
                        zoomTarget = nil
                        isPanoramicMode = false
                        isScrubbingTrack = false
                        scrubberPreviewAnchorIndex = nil
                        isHUDVisible = true
                        return
                    case "scrub":
                        zoomTarget = nil
                        isPanoramicMode = false
                        isHUDVisible = true
                        hudAutoFadeTask?.cancel()
                        let target = anchors.first(where: { $0.position == .spreadSeam })
                            ?? anchors[min(1, anchors.count - 1)]
                        currentLayout = layout
                        isScrubbingTrack = true
                        scrubberPreviewAnchorIndex = target.index
                        activeAnchor = target
                        activeAnchorIndex = target.index
                        navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: target.index, animated: false, isScrubberDrag: true)
                        return
                    default:
                        break
                    }
                }
                let targetIdx: Int? = {
                    if let explicitIdx = note.userInfo?["anchorIndex"] as? Int {
                        return min(max(0, explicitIdx), anchors.count - 1)
                    }
                    guard let kind = note.userInfo?["target"] as? String else { return nil }
                    switch kind {
                    case "first":
                        return 0
                    case "spreadLeft":
                        return anchors.first(where: { $0.position == .spreadLeft })?.index
                    case "spread", "spreadSeam":
                        return anchors.first(where: { $0.position == .spreadSeam })?.index
                            ?? min(1, anchors.count - 1)
                    case "spreadRight":
                        return anchors.first(where: { $0.position == .spreadRight })?.index
                    case "last":
                        return anchors.count - 1
                    default:
                        return nil
                    }
                }()
                if let targetIdx {
                    let animated = (note.userInfo?["animated"] as? Bool) ?? true
                    isPanoramicMode = false
                    zoomTarget = nil
                    isHUDVisible = true
                    hudAutoFadeTask?.cancel()
                    navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: targetIdx, animated: animated, isScrubberDrag: false)
                }
            }
            #endif
        }
        .preferredColorScheme(.dark)
        .accessibilityAction(.escape) {
            if zoomTarget != nil {
                exitZoomInspection()
            } else if isPanoramicMode {
                isPanoramicMode = false
                scheduleHUDAutoFade()
            } else {
                triggerSingleClose()
            }
        }
        .accessibilityIdentifier("deck_seamless_flip_preview")
    }

    // MARK: - Minimal Frameless Top HUD (Single-Row Monospaced Page Readout + Restrained Actions + Close)

    private func topHUD(viewportWidth: CGFloat) -> some View {
        let useCompactPanoramaButton = dynamicTypeSize >= .xLarge
            || viewportWidth < 360
            || (isPanoramicMode && viewportWidth < 390 && dynamicTypeSize > .large)

        return HStack(spacing: useCompactPanoramaButton ? 6 : 10) {
            HStack(spacing: 6) {
                if isSpreadActive {
                    Circle()
                        .fill(hudCopper)
                        .frame(width: 4.5, height: 4.5)
                        .fixedSize()
                }
                Text(displayReadout)
                    .font(FolioType.monoSemibold)
                    .tracking(0.6)
                    .monospacedDigit()
                    .foregroundStyle(isSpreadActive ? hudCopper : hudPrimaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
            }
            .shadow(color: Color.black.opacity(0.65), radius: 4, y: 1)
            .frame(minHeight: 44, alignment: .leading)
            .layoutPriority(0)
            .accessibilityLabel(fzL("flip.current_a11y", displayReadout))
            .accessibilityIdentifier("seamless_flip_page_readout")

            Spacer(minLength: 4)

            if isSpreadActive {
                Button {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20)) {
                        isPanoramicMode.toggle()
                    }
                    if isPanoramicMode {
                        hudAutoFadeTask?.cancel()
                    } else {
                        scheduleHUDAutoFade()
                    }
                } label: {
                    Group {
                        if useCompactPanoramaButton {
                            Image(systemName: isPanoramicMode ? "book.closed" : "rectangle.split.2x1")
                                .font(.system(size: 14, weight: .medium))
                                .frame(width: 40, height: 44)
                        } else {
                            HStack(spacing: 4) {
                                Image(systemName: isPanoramicMode ? "book.closed" : "rectangle.split.2x1")
                                    .font(.system(size: 12, weight: .medium))
                                Text(isPanoramicMode ? fzL("flip.back_reading") : fzL("flip.panorama"))
                                    .font(FolioType.labelSemibold)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, 4)
                            .frame(minHeight: 44)
                        }
                    }
                    .foregroundStyle(isPanoramicMode ? hudCopper : hudPrimaryInk.opacity(0.92))
                    .shadow(color: Color.black.opacity(0.65), radius: 4, y: 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityLabel(isPanoramicMode ? fzL("flip.back_reading") : fzL("flip.panorama_a11y"))
                .accessibilityIdentifier("seamless_flip_panorama_toggle")
            }

            if canShareWholeBook {
                Menu {
                    Button {
                        triggerShareWholeBook()
                    } label: {
                        Label(fzL("flip.share_book"), systemImage: "square.and.arrow.up")
                    }
                    .disabled(isSubmittingShare)
                    .accessibilityIdentifier("seamless_flip_share_whole_book")
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(hudPrimaryInk.opacity(0.92))
                        .shadow(color: Color.black.opacity(0.65), radius: 4, y: 1)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .fixedSize()
                .layoutPriority(2)
                .accessibilityLabel(fzL("common.more_actions"))
                .accessibilityIdentifier("seamless_flip_more_menu")
            }

            Button {
                triggerSingleClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(hudPrimaryInk.opacity(0.92))
                    .shadow(color: Color.black.opacity(0.65), radius: 4, y: 1)
                    .frame(width: 40, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .layoutPriority(3)
            .accessibilityLabel(fzL("flip.close_a11y"))
            .accessibilityIdentifier("seamless_flip_close_button")
        }
    }

    // MARK: - Minimal Bottom HUD (Frameless Spread Preview Plate + Slender Anchor Scrubber Rail + VoiceOver Steppers)

    @ViewBuilder
    private func bottomHUDDeck(viewportSize: CGSize) -> some View {
        VStack(spacing: 8) {
            // Minimal frameless spread reticle thumbnail (yields cleanly while scrubbing so the floating page tooltip never collides!)
            if !isScrubbingTrack,
               let pair = activeSpreadPair,
               pair.left < snapshot.orderedImages.count,
               pair.right < snapshot.orderedImages.count,
               !isPanoramicMode
            {
                spreadMinimapCard(
                    leftImage: snapshot.orderedImages[pair.left],
                    rightImage: snapshot.orderedImages[pair.right],
                    leftIndex: pair.left,
                    rightIndex: pair.right,
                    viewportWidth: viewportSize.width
                )
                .transition(.opacity)
            }

            // Slender frameless physical anchor scrubber track
            if let layout = currentLayout, layout.anchors.count > 1, !isPanoramicMode {
                physicalAnchorScrubberRail(layout: layout)
            }

            // VoiceOver accessible page steppers
            if voiceOverEnabled && totalAnchorsCount > 1 && !isPanoramicMode {
                voiceOverStepperBar
            }
        }
    }

    private func spreadMinimapCard(
        leftImage: UIImage,
        rightImage: UIImage,
        leftIndex: Int,
        rightIndex: Int,
        viewportWidth: CGFloat
    ) -> some View {
        let halfW: CGFloat = 34
        let mapH: CGFloat = 45
        let totalW = halfW * 2
        let visibleRange: ClosedRange<CGFloat> = currentLayout?.spreadVisibleWindow(
            contentOffsetX: currentScrollOffsetX,
            viewportWidth: viewportWidth,
            leftPageIndex: leftIndex,
            rightPageIndex: rightIndex
        ) ?? (0.0...0.5)
        let winX = visibleRange.lowerBound * totalW
        let winW = max(12, (visibleRange.upperBound - visibleRange.lowerBound) * totalW)

        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20)) {
                isPanoramicMode = true
            }
            hudAutoFadeTask?.cancel()
        } label: {
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Image(uiImage: leftImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: halfW, height: mapH)
                        .clipped()
                    Image(uiImage: rightImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: halfW, height: mapH)
                        .clipped()
                }
                .frame(width: totalW, height: mapH)
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 0.75)
                )

                // Active viewport reticle in Developing Copper
                RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                    .stroke(hudCopper, lineWidth: 1.5)
                    .background(hudCopper.opacity(0.10))
                    .frame(width: min(totalW, winW), height: mapH)
                    .offset(x: max(0, min(totalW - min(totalW, winW), winX)))
            }
            .shadow(color: Color.black.opacity(0.55), radius: 8, y: 3)
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fzL("flip.thumb_panorama_a11y"))
        .accessibilityIdentifier("seamless_flip_spread_minimap")
    }

    private func physicalAnchorScrubberRail(layout: DeckSeamlessFlipLayout) -> some View {
        let specs = layout.scrubberSegments
        let totalWeight = max(1.0, specs.reduce(0) { $0 + $1.weight })
        let displayedAnchorIdx = scrubberPreviewAnchorIndex ?? activeAnchorIndex
        let indicatorProgress = layout.scrubberProgress(forAnchorIndex: displayedAnchorIdx)

        return GeometryReader { geo in
            let trackW = max(120, geo.size.width)
            let gap: CGFloat = 5
            let usableW = max(60, trackW - gap * CGFloat(max(0, specs.count - 1)))

            ZStack(alignment: .leading) {
                HStack(spacing: gap) {
                    ForEach(specs) { spec in
                        let segW = max(10, usableW * (spec.weight / totalWeight))
                        let isActiveSeg = spec.anchorIndices.contains(displayedAnchorIdx)
                        ZStack {
                            Capsule()
                                .fill(isActiveSeg ? hudCopper.opacity(0.52) : Color.white.opacity(0.24))
                                .frame(width: segW, height: spec.isSpread ? 4 : 2.5)

                            // Cross-spread wide bar shows 3 subtle anchor ticks (left / seam / right)
                            if spec.isSpread {
                                HStack(spacing: 0) {
                                    ForEach(spec.anchorIndices, id: \.self) { aIdx in
                                        let isDotActive = (aIdx == displayedAnchorIdx)
                                        Circle()
                                            .fill(isDotActive ? hudCopper : Color.white.opacity(0.60))
                                            .frame(width: isDotActive ? 4.5 : 2.5, height: isDotActive ? 4.5 : 2.5)
                                            .frame(maxWidth: .infinity)
                                    }
                                }
                                .frame(width: segW)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                // Active position thumb knob
                let thumbX = max(0, min(trackW - 12, indicatorProgress * trackW - 6))
                Circle()
                    .fill(hudCopper)
                    .frame(width: isScrubbingTrack ? 12 : 8, height: isScrubbingTrack ? 12 : 8)
                    .shadow(color: Color.black.opacity(0.65), radius: 3, y: 1)
                    .offset(x: thumbX)
                    .animation(.easeOut(duration: 0.12), value: isScrubbingTrack)

                // P1-1: Floating page/spread tooltip 28pt above thumb while actively scrubbing (fades out in 150ms on release)
                if let tooltipAnchor = layout.anchors.indices.contains(displayedAnchorIdx) ? layout.anchors[displayedAnchorIdx] : nil {
                    let tooltipText = DeckPinchRelayPolicy.scrubberTooltipText(for: tooltipAnchor, totalPages: snapshot.totalPages)
                    let bubbleW: CGFloat = 92
                    let clampedBubbleX = max(0, min(trackW - bubbleW, indicatorProgress * trackW - bubbleW * 0.5))
                    Text(tooltipText)
                        .font(FolioType.monoSemibold)
                        .monospacedDigit()
                        .foregroundStyle(hudPrimaryInk)
                        .lineLimit(1)
                        .frame(width: bubbleW, height: 26)
                        .background(palette.studioOverlaySurface.opacity(0.96))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(hudCopper.opacity(0.65), lineWidth: 0.9)
                        )
                        .shadow(color: Color.black.opacity(0.50), radius: 6, y: 2)
                        .offset(x: clampedBubbleX, y: -34)
                        .opacity(isScrubbingTrack ? 1.0 : 0.0)
                        .scaleEffect(isScrubbingTrack ? 1.0 : 0.94)
                        .animation(reduceMotion ? .none : .easeOut(duration: 0.15), value: isScrubbingTrack)
                        .zIndex(5)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("seamless_flip_scrubber_tooltip")
                }
            }
            .frame(height: 36)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isScrubbingTrack = true
                        hudAutoFadeTask?.cancel()
                        let progress = max(0, min(1, value.location.x / max(1, trackW)))
                        let targetIdx = layout.anchorIndex(forScrubberProgress: progress)
                        scrubberPreviewAnchorIndex = targetIdx
                        // Throttle scroll updates to at most once per refresh frame (~16ms), ZERO continuous haptics
                        let now = CACurrentMediaTime()
                        if (now - scrubberLastFrameTime) >= 0.016 {
                            scrubberLastFrameTime = now
                            navCommand = FlipNavigationCommand(
                                id: UUID(),
                                targetAnchorIndex: targetIdx,
                                animated: false,
                                isScrubberDrag: true
                            )
                        }
                    }
                    .onEnded { value in
                        let progress = max(0, min(1, value.location.x / max(1, trackW)))
                        let finalIdx = layout.anchorIndex(forScrubberProgress: progress)
                        isScrubbingTrack = false
                        scrubberPreviewAnchorIndex = nil
                        navCommand = FlipNavigationCommand(
                            id: UUID(),
                            targetAnchorIndex: finalIdx,
                            animated: !reduceMotion,
                            isScrubberDrag: false
                        )
                        scheduleHUDAutoFade()
                    }
            )
        }
        .frame(height: 36)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fzL("flip.scrubber_a11y"))
        .accessibilityValue(displayReadout)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                let next = min(max(0, totalAnchorsCount - 1), activeAnchorIndex + 1)
                navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: next, animated: !reduceMotion, isScrubberDrag: false)
            case .decrement:
                let prev = max(0, activeAnchorIndex - 1)
                navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: prev, animated: !reduceMotion, isScrubberDrag: false)
            @unknown default:
                break
            }
        }
        .accessibilityIdentifier("seamless_flip_scrubber_rail")
    }

    // MARK: - Whole-Spread Panoramic Mode (Unified 0pt Coordinates, Same 2 UIImage References)

    private func panoramicSpreadView(
        leftImage: UIImage,
        rightImage: UIImage,
        viewportSize: CGSize
    ) -> some View {
        let scale = max(1.0, displayScale)
        let availW = max(160, viewportSize.width - 24)
        let availH = max(160, viewportSize.height - 140)
        // Two 3:4 pages side by side => combined aspect ratio 6:4 = 1.5
        let halfWFromWidth = floor(((availW * 0.5) * scale) / 3.0) * 3.0 / scale
        let halfWFromHeight = floor(((availH * 0.75) * scale) / 3.0) * 3.0 / scale
        let halfW = max(60, min(halfWFromWidth, halfWFromHeight))
        let pageH = (halfW / 3.0) * 4.0

        return ZStack {
            HStack(spacing: 0) {
                Image(uiImage: leftImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: halfW, height: pageH)
                    .clipped()

                Image(uiImage: rightImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: halfW, height: pageH)
                    .clipped()
            }
            .frame(width: halfW * 2, height: pageH)
            .clipped()
            .overlay(
                Rectangle()
                    .stroke(Color.white.opacity(0.14), lineWidth: 1.0 / scale)
            )
            .scaleEffect(panoramicLivePinchScale)
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { val in
                        panoramicLivePinchScale = DeckPinchRelayPolicy.clampedLiveScale(val)
                    }
                    .onEnded { val in
                        let finalScale = DeckPinchRelayPolicy.clampedLiveScale(val)
                        if DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: finalScale), zoomTarget == nil {
                            panoramicLivePinchScale = 1.0
                            enterZoomInspection(initialScale: finalScale)
                        } else {
                            withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                                panoramicLivePinchScale = 1.0
                            }
                        }
                    }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("seamless_flip_panoramic_spread")
    }

    // MARK: - Up to 3x Zoom Inspection Overlay (Double-Tap Reset, Pan, On-Demand Synced HD Upgrade)

    private func zoomInspectionOverlay(
        target: DeckZoomInspectionTarget,
        viewportSize: CGSize
    ) -> some View {
        let isSpread = (target.anchor.pairedRightPageIndex != nil)
        let leftIdx = target.anchor.pageIndex
        let rightIdx = target.anchor.pairedRightPageIndex
        let leftImg: UIImage = upgradedHDImagesByPage[leftIdx] ?? snapshot.orderedImages[min(leftIdx, snapshot.orderedImages.count - 1)]
        let rightImg: UIImage? = rightIdx.map { rIdx in
            upgradedHDImagesByPage[rIdx] ?? snapshot.orderedImages[min(rIdx, snapshot.orderedImages.count - 1)]
        }

        return ZStack(alignment: .top) {
            studioBg.ignoresSafeArea()

            DeckZoomInspectionScrollRepresentable(
                leftImage: leftImg,
                rightImage: isSpread ? rightImg : nil,
                initialScale: target.initialScale,
                displayScale: displayScale,
                onZoomScaleChanged: { currentScale in
                    liveZoomScaleReadout = max(1.0, min(3.0, currentScale))
                    requestOnDemandHDUpgradeIfNeeded(for: target.anchor, zoomScale: currentScale)
                },
                onSingleTap: {
                    // Single tap waits for double-tap failure; keep controls responsive
                },
                onRequestExitZoom: {
                    exitZoomInspection()
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                liveZoomScaleReadout = max(1.0, min(3.0, target.initialScale))
                if target.initialScale >= 1.35 {
                    requestOnDemandHDUpgradeIfNeeded(for: target.anchor, zoomScale: target.initialScale)
                }
            }

            HStack(spacing: 10) {
                // P1-1: Strip instructional prose ("双击还原"); display crisp live zoom magnification only.
                HStack(spacing: 6) {
                    Circle()
                        .fill(hudCopper)
                        .frame(width: 4.5, height: 4.5)
                    Text(String(format: "%.1f×", liveZoomScaleReadout))
                        .font(FolioType.monoSemibold)
                        .monospacedDigit()
                        .tracking(0.4)
                        .foregroundStyle(hudPrimaryInk)
                }
                .shadow(color: Color.black.opacity(0.65), radius: 4, y: 1)
                .accessibilityLabel(fzL("flip.zoom_a11y", liveZoomScaleReadout))
                .accessibilityIdentifier("seamless_flip_zoom_scale_readout")

                Spacer()

                Button {
                    exitZoomInspection()
                } label: {
                    Text(target.isFromPanoramic ? fzL("flip.panorama") : fzL("common.exit"))
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(hudCopper)
                        .shadow(color: Color.black.opacity(0.65), radius: 4, y: 1)
                        .padding(.horizontal, 4)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("seamless_flip_exit_zoom_button")
            }
            .padding(.horizontal, FolioChromeLayout.horizontalPadding)
            .padding(.top, 8)
        }
        .accessibilityIdentifier("seamless_flip_zoom_inspection")
    }

    private var voiceOverStepperBar: some View {
        HStack(spacing: 12) {
            Button(fzL("common.previous_page")) {
                let prev = max(0, activeAnchorIndex - 1)
                navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: prev, animated: !reduceMotion, isScrubberDrag: false)
            }
            .font(FolioType.labelSemibold)
            .foregroundStyle(hudPrimaryInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(hudSurface)
            .clipShape(Capsule())
            .disabled(activeAnchorIndex <= 0)

            Spacer()

            Button(fzL("common.next_page")) {
                let next = min(max(0, totalAnchorsCount - 1), activeAnchorIndex + 1)
                navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: next, animated: !reduceMotion, isScrubberDrag: false)
            }
            .font(FolioType.labelSemibold)
            .foregroundStyle(hudPrimaryInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(hudSurface)
            .clipShape(Capsule())
            .disabled(activeAnchorIndex >= totalAnchorsCount - 1)
        }
    }
}

// MARK: - Dedicated 1x–3x UIKit Zoom Inspection Container (Blocks Pull-Down/Scrubber/Page Flip; Double-Tap Resets)

private struct DeckZoomInspectionScrollRepresentable: UIViewRepresentable {
    let leftImage: UIImage
    let rightImage: UIImage?
    let initialScale: CGFloat
    let displayScale: CGFloat
    let onZoomScaleChanged: (CGFloat) -> Void
    let onSingleTap: () -> Void
    let onRequestExitZoom: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> ZoomHostView {
        let host = ZoomHostView()
        host.backgroundColor = .clear

        let scroll = UIScrollView(frame: .zero)
        scroll.backgroundColor = .clear
        scroll.minimumZoomScale = 1.0
        scroll.maximumZoomScale = 3.0
        scroll.bouncesZoom = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.delegate = context.coordinator
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let contentPlate = UIView(frame: .zero)
        contentPlate.backgroundColor = .clear
        contentPlate.clipsToBounds = true

        let leftIV = UIImageView(image: leftImage)
        leftIV.contentMode = .scaleAspectFill
        leftIV.clipsToBounds = true
        contentPlate.addSubview(leftIV)

        var rightIV: UIImageView?
        if let rightImage {
            let riv = UIImageView(image: rightImage)
            riv.contentMode = .scaleAspectFill
            riv.clipsToBounds = true
            contentPlate.addSubview(riv)
            rightIV = riv
        }

        scroll.addSubview(contentPlate)
        host.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: host.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(singleTap)

        context.coordinator.scrollView = scroll
        context.coordinator.contentPlate = contentPlate
        context.coordinator.leftImageView = leftIV
        context.coordinator.rightImageView = rightIV

        host.onBoundsDidChange = { [weak coordinator = context.coordinator] size in
            coordinator?.layoutPlate(for: size)
        }
        return host
    }

    func updateUIView(_ uiView: ZoomHostView, context: Context) {
        context.coordinator.parent = self
        // Synchronized in-place image upgrade (preserves exact current zoomScale & contentOffset!)
        if context.coordinator.leftImageView?.image !== leftImage {
            context.coordinator.leftImageView?.image = leftImage
        }
        if let rightImage, context.coordinator.rightImageView?.image !== rightImage {
            context.coordinator.rightImageView?.image = rightImage
        }
    }

    static func dismantleUIView(_ uiView: ZoomHostView, coordinator: Coordinator) {
        coordinator.scrollView?.delegate = nil
    }

    final class ZoomHostView: UIView {
        var onBoundsDidChange: ((CGSize) -> Void)?
        private var lastSize: CGSize = .zero

        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.size.width > 1 && bounds.size.height > 1 && bounds.size != lastSize {
                lastSize = bounds.size
                onBoundsDidChange?(bounds.size)
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: DeckZoomInspectionScrollRepresentable
        weak var scrollView: UIScrollView?
        weak var contentPlate: UIView?
        weak var leftImageView: UIImageView?
        weak var rightImageView: UIImageView?
        private var didApplyInitialScale: Bool = false

        init(parent: DeckZoomInspectionScrollRepresentable) {
            self.parent = parent
        }

        func layoutPlate(for viewportSize: CGSize) {
            guard let scrollView, let contentPlate, let leftImageView else { return }
            let scale = max(1.0, parent.displayScale)
            let isSpread = (rightImageView != nil)
            let availW = max(120, viewportSize.width - 16)
            let availH = max(160, viewportSize.height - 96)

            let plateW: CGFloat
            let plateH: CGFloat
            if isSpread {
                let halfWFromW = floor(((availW * 0.5) * scale) / 3.0) * 3.0 / scale
                let halfWFromH = floor(((availH * 0.75) * scale) / 3.0) * 3.0 / scale
                let halfW = max(60, min(halfWFromW, halfWFromH))
                plateW = halfW * 2.0
                plateH = (halfW / 3.0) * 4.0
                leftImageView.frame = CGRect(x: 0, y: 0, width: halfW, height: plateH)
                rightImageView?.frame = CGRect(x: halfW, y: 0, width: halfW, height: plateH)
            } else {
                let wFromW = floor((availW * scale) / 3.0) * 3.0 / scale
                let wFromH = floor(((availH * 0.75) * scale) / 3.0) * 3.0 / scale
                plateW = max(120, min(wFromW, wFromH))
                plateH = (plateW / 3.0) * 4.0
                leftImageView.frame = CGRect(x: 0, y: 0, width: plateW, height: plateH)
            }

            let savedZoom = scrollView.zoomScale
            scrollView.zoomScale = 1.0
            contentPlate.frame = CGRect(x: 0, y: 0, width: plateW, height: plateH)
            scrollView.contentSize = CGSize(width: plateW, height: plateH)

            let targetZoom: CGFloat
            if !didApplyInitialScale {
                didApplyInitialScale = true
                targetZoom = max(1.0, min(3.0, parent.initialScale))
            } else {
                targetZoom = max(1.0, min(3.0, savedZoom))
            }
            scrollView.zoomScale = targetZoom
            centerContent(in: scrollView)
        }

        private func centerContent(in scrollView: UIScrollView) {
            let boundsSize = scrollView.bounds.size
            let contentSize = scrollView.contentSize
            let insetX = max(0, (boundsSize.width - contentSize.width) * 0.5)
            let insetY = max(0, (boundsSize.height - contentSize.height) * 0.5)
            scrollView.contentInset = UIEdgeInsets(top: insetY, left: insetX, bottom: insetY, right: insetX)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            contentPlate
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerContent(in: scrollView)
            parent.onZoomScaleChanged(scrollView.zoomScale)
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            centerContent(in: scrollView)
            if scale <= 1.02 {
                parent.onRequestExitZoom()
            }
        }

        @objc func handleDoubleTap(_ tap: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                parent.onRequestExitZoom()
            }
        }

        @objc func handleSingleTap(_ tap: UITapGestureRecognizer) {
            parent.onSingleTap()
        }
    }
}

// MARK: - Single UIKit UIScrollView Engine & Mutually-Exclusive Gesture Coordinator

private struct DeckSeamlessFlipScrollViewRepresentable: UIViewRepresentable {
    let snapshot: DeckSeamlessFlipSnapshot
    let displayScale: CGFloat
    let reduceMotion: Bool
    let navCommand: FlipNavigationCommand?
    let isActiveScene: Bool
    let isOuterScrollFrozen: Bool
    let onLayoutUpdated: (DeckSeamlessFlipLayout, CGSize) -> Void
    let onScrollOffsetChanged: (CGFloat) -> Void
    let onAnchorChanged: (DeckSeamlessFlipAnchor, Int, Bool) -> Void
    let onToggleHUD: () -> Void
    let onLivePinchChanged: (Bool, CGFloat) -> Void
    let onPinchCommitted: (CGFloat) -> Void
    let onPullDownProgress: (CGFloat, Double) -> Void
    let onPullDownCommit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> FlipHostContainerView {
        let host = FlipHostContainerView()
        host.backgroundColor = .clear

        let scrollView = UIScrollView(frame: .zero)
        scrollView.backgroundColor = .clear
        scrollView.isPagingEnabled = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset = .zero
        scrollView.scrollIndicatorInsets = .zero
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = false
        scrollView.isDirectionalLockEnabled = true
        scrollView.decelerationRate = .fast
        scrollView.panGestureRecognizer.maximumNumberOfTouches = 1
        scrollView.delegate = context.coordinator
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        host.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: host.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])

        // Mutually exclusive pull-down dismiss recognizer (downward only, dy > 1.4*|dx|)
        let pullDownPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePullDownPan(_:)))
        pullDownPan.minimumNumberOfTouches = 1
        pullDownPan.maximumNumberOfTouches = 1
        pullDownPan.delegate = context.coordinator
        host.addGestureRecognizer(pullDownPan)

        // Horizontal scroll pan waits for pull-down pan to fail (strict one-way dependency, NEVER waits for pinch!)
        scrollView.panGestureRecognizer.require(toFail: pullDownPan)

        // Pinch-to-zoom recognizer installed on stable parent container (ONLY begins when idle/not dragging/not pulling down)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator
        host.addGestureRecognizer(pinch)

        // Single-tap recognizer for toggling HUD (never fires after drag, pull-down, or pinch)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.numberOfTouchesRequired = 1
        tap.require(toFail: pullDownPan)
        tap.require(toFail: scrollView.panGestureRecognizer)
        tap.require(toFail: pinch)
        tap.delegate = context.coordinator
        host.addGestureRecognizer(tap)

        context.coordinator.hostView = host
        context.coordinator.scrollView = scrollView
        context.coordinator.pullDownPan = pullDownPan
        context.coordinator.pinchRecognizer = pinch
        context.coordinator.tapRecognizer = tap

        host.onBoundsDidChange = { [weak coordinator = context.coordinator] size in
            coordinator?.handleViewportBoundsChanged(size: size)
        }

        return host
    }

    func updateUIView(_ uiView: FlipHostContainerView, context: Context) {
        let coordinator = context.coordinator
        let oldSnapshotId = coordinator.parent.snapshot.id
        coordinator.parent = self

        coordinator.scrollView?.isScrollEnabled = !isOuterScrollFrozen && !coordinator.isPullingDown
        coordinator.pullDownPan?.isEnabled = !isOuterScrollFrozen
        coordinator.pinchRecognizer?.isEnabled = !isOuterScrollFrozen

        if !isActiveScene {
            coordinator.cancelActivePullDownIfNeeded()
        }

        if oldSnapshotId != snapshot.id {
            coordinator.rebuildForNewSnapshot()
        }

        if let cmd = navCommand, cmd.id != coordinator.lastHandledCommandId {
            coordinator.lastHandledCommandId = cmd.id
            coordinator.scrollToAnchor(index: cmd.targetAnchorIndex, animated: cmd.animated, isScrubber: cmd.isScrubberDrag)
        }
    }

    static func dismantleUIView(_ uiView: FlipHostContainerView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    // MARK: - Host View Reporting Exact Bounds Changes (Rotation / Split View)

    final class FlipHostContainerView: UIView {
        var onBoundsDidChange: ((CGSize) -> Void)?
        private var lastReportedSize: CGSize = .zero

        override func layoutSubviews() {
            super.layoutSubviews()
            let sz = bounds.size
            if sz.width > 1 && sz.height > 1 && sz != lastReportedSize {
                lastReportedSize = sz
                onBoundsDidChange?(sz)
            }
        }
    }

    // MARK: - Single Source Coordinator (Anchors, Hysteresis, k±1 Prediction, Re-Anchoring, Pull-Down, Pinch)

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: DeckSeamlessFlipScrollViewRepresentable
        weak var hostView: FlipHostContainerView?
        weak var scrollView: UIScrollView?
        weak var pullDownPan: UIPanGestureRecognizer?
        weak var pinchRecognizer: UIPinchGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?

        private var layout: DeckSeamlessFlipLayout?
        private var currentViewportSize: CGSize = .zero
        private var currentAnchorIndex: Int = 0
        private var currentAnchorSemantic: (pageIndex: Int, position: DeckSeamlessFlipAnchorPosition)?
        private var didPerformInitialAnchor: Bool = false
        var isPullingDown: Bool = false
        private var frozenHorizontalOffsetX: CGFloat = 0
        private var isUserActivelyDraggingOrDecelerating: Bool = false
        private var pageViewsContainer: UIView?
        private var segmentViewsByPageIndex: [Int: UIView] = [:]
        private var isLivePinching: Bool = false
        private weak var activePinchTargetView: UIView?
        private var pinchStartCentroid: CGPoint = .zero
        private var pendingAnchorIndex: Int?
        var lastHandledCommandId: UUID?

        init(parent: DeckSeamlessFlipScrollViewRepresentable) {
            self.parent = parent
        }

        func teardown() {
            scrollView?.delegate = nil
            pullDownPan?.delegate = nil
            pinchRecognizer?.delegate = nil
            tapRecognizer?.delegate = nil
            hostView?.onBoundsDidChange = nil
        }

        func rebuildForNewSnapshot() {
            didPerformInitialAnchor = false
            currentAnchorSemantic = nil
            if currentViewportSize.width > 1 && currentViewportSize.height > 1 {
                rebuildPages(for: currentViewportSize)
            }
        }

        func handleViewportBoundsChanged(size: CGSize) {
            guard size.width > 1 && size.height > 1 else { return }
            currentViewportSize = size
            rebuildPages(for: size)
        }

        private func rebuildPages(for viewportSize: CGSize) {
            guard let scrollView else { return }
            let scale = max(1.0, parent.displayScale)
            let newLayout = parent.snapshot.buildLayout(
                viewportSize: viewportSize,
                displayScale: scale
            )
            self.layout = newLayout

            let leadingL = newLayout.leadingMargin(forViewportWidth: viewportSize.width)
            let actualContentW = newLayout.actualContentWidth(forViewportWidth: viewportSize.width)
            let pageH = newLayout.pageHeight
            let pageW = newLayout.pageWidth
            let topY = floor(((viewportSize.height - pageH) * 0.5) * scale) / scale

            pageViewsContainer?.removeFromSuperview()
            segmentViewsByPageIndex.removeAll()
            let container = UIView(frame: CGRect(x: 0, y: 0, width: actualContentW, height: viewportSize.height))
            container.backgroundColor = .clear

            var cursorX: CGFloat = leadingL
            for (segIdx, segment) in newLayout.segments.enumerated() {
                if segIdx > 0 {
                    cursorX += DeckSeamlessFlipLayout.normalPageSpacing
                }
                switch segment {
                case .single(let pageIdx):
                    guard pageIdx < parent.snapshot.orderedImages.count else { continue }
                    let imgView = UIImageView(image: parent.snapshot.orderedImages[pageIdx])
                    imgView.frame = CGRect(x: cursorX, y: topY, width: pageW, height: pageH)
                    imgView.contentMode = .scaleAspectFill
                    imgView.clipsToBounds = true
                    imgView.layer.borderWidth = 1.0 / scale
                    imgView.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
                    container.addSubview(imgView)
                    segmentViewsByPageIndex[pageIdx] = imgView
                    cursorX += pageW

                case .crossSpread(let leftIdx, let rightIdx, _):
                    guard leftIdx < parent.snapshot.orderedImages.count,
                          rightIdx < parent.snapshot.orderedImages.count
                    else { continue }
                    let spreadW = pageW * 2.0 + DeckSeamlessFlipLayout.crossSpreadSeamSpacing
                    // Single shared plate container: exact 0pt seam, zero gutter shadow, zero inner rounding!
                    let spreadContainer = UIView(frame: CGRect(x: cursorX, y: topY, width: spreadW, height: pageH))
                    spreadContainer.clipsToBounds = true
                    spreadContainer.backgroundColor = .clear
                    spreadContainer.layer.borderWidth = 1.0 / scale
                    spreadContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor

                    let leftView = UIImageView(image: parent.snapshot.orderedImages[leftIdx])
                    leftView.frame = CGRect(x: 0, y: 0, width: pageW, height: pageH)
                    leftView.contentMode = .scaleAspectFill
                    leftView.clipsToBounds = true

                    let rightView = UIImageView(image: parent.snapshot.orderedImages[rightIdx])
                    rightView.frame = CGRect(
                        x: pageW + DeckSeamlessFlipLayout.crossSpreadSeamSpacing,
                        y: 0,
                        width: pageW,
                        height: pageH
                    )
                    rightView.contentMode = .scaleAspectFill
                    rightView.clipsToBounds = true

                    spreadContainer.addSubview(leftView)
                    spreadContainer.addSubview(rightView)
                    container.addSubview(spreadContainer)
                    segmentViewsByPageIndex[leftIdx] = spreadContainer
                    segmentViewsByPageIndex[rightIdx] = spreadContainer
                    cursorX += spreadW
                }
            }

            scrollView.addSubview(container)
            pageViewsContainer = container
            scrollView.contentSize = CGSize(width: actualContentW, height: viewportSize.height)

            let targetAnchorIdx: Int
            if let pending = pendingAnchorIndex {
                pendingAnchorIndex = nil
                didPerformInitialAnchor = true
                targetAnchorIdx = min(max(0, pending), max(0, newLayout.anchors.count - 1))
            } else if !didPerformInitialAnchor {
                didPerformInitialAnchor = true
                targetAnchorIdx = newLayout.initialAnchorIndex(
                    forPageIndex: parent.snapshot.initialPageIndex,
                    focusCrossSpread: parent.snapshot.focusCrossSpreadOnAppear
                )
            } else if let semantic = currentAnchorSemantic {
                targetAnchorIdx = newLayout.anchorIndex(
                    matchingPageIndex: semantic.pageIndex,
                    position: semantic.position
                )
            } else {
                targetAnchorIdx = min(max(0, currentAnchorIndex), max(0, newLayout.anchors.count - 1))
            }

            let offsetX = newLayout.targetOffsetX(forAnchorIndex: targetAnchorIdx, viewportWidth: viewportSize.width)
            scrollView.setContentOffset(CGPoint(x: offsetX, y: 0), animated: false)
            DispatchQueue.main.async { [weak self] in
                self?.parent.onLayoutUpdated(newLayout, viewportSize)
                self?.parent.onScrollOffsetChanged(offsetX)
            }
            publishAnchor(index: targetAnchorIdx, in: newLayout, allowHaptic: false, force: true)
        }

        func scrollToAnchor(index: Int, animated: Bool, isScrubber: Bool) {
            guard let scrollView, let layout, currentViewportSize.width > 1 else {
                pendingAnchorIndex = index
                return
            }
            let anchors = layout.anchors
            guard !anchors.isEmpty else { return }
            let clamped = min(max(0, index), anchors.count - 1)
            let targetX = layout.targetOffsetX(forAnchorIndex: clamped, viewportWidth: currentViewportSize.width)
            scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: animated && !parent.reduceMotion)
            if !animated || parent.reduceMotion || isScrubber {
                publishAnchor(index: clamped, in: layout, allowHaptic: false, force: true)
                DispatchQueue.main.async { [weak self] in
                    self?.parent.onScrollOffsetChanged(targetX)
                }
            }
        }

        private func publishAnchor(index: Int, in layout: DeckSeamlessFlipLayout, allowHaptic: Bool, force: Bool = false) {
            let anchors = layout.anchors
            guard index >= 0, index < anchors.count else { return }
            let anchor = anchors[index]
            let didChange = (currentAnchorIndex != index || currentAnchorSemantic?.pageIndex != anchor.pageIndex || currentAnchorSemantic?.position != anchor.position)
            currentAnchorIndex = index
            currentAnchorSemantic = (anchor.pageIndex, anchor.position)
            if force || didChange || !didPerformInitialAnchor {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.parent.onAnchorChanged(anchor, anchors.count, allowHaptic)
                }
            }
        }

        // MARK: - UIScrollViewDelegate

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isUserActivelyDraggingOrDecelerating = true
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isPullingDown else {
                if abs(scrollView.contentOffset.x - frozenHorizontalOffsetX) > 0.5 {
                    scrollView.contentOffset.x = frozenHorizontalOffsetX
                }
                return
            }
            guard let layout, currentViewportSize.width > 1 else { return }
            let offX = scrollView.contentOffset.x
            DispatchQueue.main.async { [weak self] in
                self?.parent.onScrollOffsetChanged(offX)
            }
            let nextIdx = layout.nearestAnchorIndex(
                forContentOffsetX: offX,
                viewportWidth: currentViewportSize.width,
                currentAnchorIndex: currentAnchorIndex,
                hysteresis: DeckSeamlessFlipLayout.defaultHysteresis
            )
            if nextIdx != currentAnchorIndex {
                publishAnchor(index: nextIdx, in: layout, allowHaptic: isUserActivelyDraggingOrDecelerating)
            }
        }

        func scrollViewWillEndDragging(
            _ scrollView: UIScrollView,
            withVelocity velocity: CGPoint,
            targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            guard !isPullingDown, let layout, currentViewportSize.width > 1 else { return }
            let targetIdx = layout.predictedTargetAnchorIndex(
                currentOffsetX: scrollView.contentOffset.x,
                proposedOffsetX: targetContentOffset.pointee.x,
                velocityX: velocity.x,
                viewportWidth: currentViewportSize.width
            )
            let exactOffset = layout.targetOffsetX(forAnchorIndex: targetIdx, viewportWidth: currentViewportSize.width)
            targetContentOffset.pointee.x = exactOffset
            // Avoid premature HUD jump ahead of deceleration (which would otherwise revert on the next scrollViewDidScroll frame).
            if DeckFlipDecelerationPolicy.shouldPublishAnchorOnRelease(
                currentOffsetX: scrollView.contentOffset.x,
                targetOffsetX: exactOffset
            ) {
                publishAnchor(index: targetIdx, in: layout, allowHaptic: false)
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {
                settleToNearestAnchor(in: scrollView)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            settleToNearestAnchor(in: scrollView)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            settleToNearestAnchor(in: scrollView)
        }

        private func settleToNearestAnchor(in scrollView: UIScrollView) {
            isUserActivelyDraggingOrDecelerating = false
            guard !isPullingDown, let layout, currentViewportSize.width > 1 else { return }
            let nearest = layout.nearestAnchorIndex(
                forContentOffsetX: scrollView.contentOffset.x,
                viewportWidth: currentViewportSize.width,
                currentAnchorIndex: nil,
                hysteresis: 0
            )
            let exactOffset = layout.targetOffsetX(forAnchorIndex: nearest, viewportWidth: currentViewportSize.width)
            if abs(scrollView.contentOffset.x - exactOffset) > (1.0 / max(1.0, parent.displayScale)) {
                scrollView.setContentOffset(CGPoint(x: exactOffset, y: 0), animated: !parent.reduceMotion)
            }
            publishAnchor(index: nearest, in: layout, allowHaptic: false)
        }

        // MARK: - Mutually Exclusive Pull-Down, Pinch-to-Zoom & Single-Tap HUD Toggle

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if parent.isOuterScrollFrozen { return false }

            if gestureRecognizer === pullDownPan, let pan = gestureRecognizer as? UIPanGestureRecognizer {
                guard let scrollView else { return false }
                if scrollView.isDecelerating { return false }
                guard pan.numberOfTouches <= 1 else { return false }
                let vel = pan.velocity(in: hostView)
                return FolioGesturePolicy.shouldBeginPullDown(dx: vel.x, dy: vel.y)
            }
            if gestureRecognizer === pinchRecognizer {
                guard let scrollView else { return false }
                // Second finger arriving AFTER flip or pull-down claimed the touch cancels & settles instead of zooming!
                if isPullingDown || scrollView.isDragging || scrollView.isDecelerating {
                    cancelActivePullDownIfNeeded()
                    settleToNearestAnchor(in: scrollView)
                    return false
                }
                return true
            }
            if gestureRecognizer === tapRecognizer {
                if isPullingDown { return false }
                if let scrollView, scrollView.isDragging || scrollView.isDecelerating { return false }
                return true
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func cancelActivePullDownIfNeeded() {
            guard isPullingDown else { return }
            isPullingDown = false
            scrollView?.isScrollEnabled = !parent.isOuterScrollFrozen
            DispatchQueue.main.async { [weak self] in
                withAnimation(.easeOut(duration: 0.22)) {
                    self?.parent.onPullDownProgress(0, 1.0)
                }
            }
        }

        @objc func handlePinch(_ pinch: UIPinchGestureRecognizer) {
            guard !parent.isOuterScrollFrozen, let hostView, let scrollView else { return }

            switch pinch.state {
            case .began:
                let activePageIdx: Int = {
                    if let semantic = currentAnchorSemantic {
                        return semantic.pageIndex
                    }
                    if let anchors = layout?.anchors, anchors.indices.contains(currentAnchorIndex) {
                        return anchors[currentAnchorIndex].pageIndex
                    }
                    return 0
                }()
                guard let targetView = segmentViewsByPageIndex[activePageIdx] else { return }
                isLivePinching = true
                activePinchTargetView = targetView
                pinchStartCentroid = pinch.location(in: hostView)
                pageViewsContainer?.bringSubviewToFront(targetView)
                scrollView.isScrollEnabled = false
                parent.onLivePinchChanged(true, 1.0)

            case .changed:
                guard isLivePinching, let targetView = activePinchTargetView else { return }
                let clampedScale = DeckPinchRelayPolicy.clampedLiveScale(pinch.scale)
                let curPt = pinch.location(in: hostView)
                let dx = curPt.x - pinchStartCentroid.x
                let dy = curPt.y - pinchStartCentroid.y
                targetView.transform = CGAffineTransform(translationX: dx, y: dy)
                    .scaledBy(x: clampedScale, y: clampedScale)
                parent.onLivePinchChanged(true, clampedScale)

            case .ended:
                guard isLivePinching else { return }
                let targetView = activePinchTargetView
                let finalScale = DeckPinchRelayPolicy.clampedLiveScale(pinch.scale)
                isLivePinching = false
                activePinchTargetView = nil

                if DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: finalScale) {
                    // Seamless relay handoff into dedicated 1x-3x zoom scroll view at matching scale
                    targetView?.transform = .identity
                    scrollView.isScrollEnabled = !parent.isOuterScrollFrozen
                    parent.onPinchCommitted(finalScale)
                } else {
                    // Elastic spring-back when user pinches back near 1.0x
                    UIView.animate(
                        withDuration: parent.reduceMotion ? 0.12 : 0.22,
                        delay: 0,
                        usingSpringWithDamping: 0.86,
                        initialSpringVelocity: 0,
                        options: [.allowUserInteraction, .beginFromCurrentState]
                    ) {
                        targetView?.transform = .identity
                    }
                    scrollView.isScrollEnabled = !parent.isOuterScrollFrozen
                    parent.onLivePinchChanged(false, 1.0)
                }

            case .cancelled, .failed:
                guard isLivePinching else { return }
                let targetView = activePinchTargetView
                isLivePinching = false
                activePinchTargetView = nil
                UIView.animate(withDuration: 0.18) {
                    targetView?.transform = .identity
                }
                scrollView.isScrollEnabled = !parent.isOuterScrollFrozen
                parent.onLivePinchChanged(false, 1.0)

            default:
                break
            }
        }

        @objc func handlePullDownPan(_ pan: UIPanGestureRecognizer) {
            guard let hostView, let scrollView else { return }
            if pan.numberOfTouches > 1 {
                cancelActivePullDownIfNeeded()
                settleToNearestAnchor(in: scrollView)
                return
            }
            let t = pan.translation(in: hostView)
            let v = pan.velocity(in: hostView)
            let availH = max(300, hostView.bounds.height)

            switch pan.state {
            case .began:
                isPullingDown = true
                frozenHorizontalOffsetX = scrollView.contentOffset.x
                scrollView.isScrollEnabled = false

            case .changed:
                guard isPullingDown else { return }
                let dy = max(0, t.y)
                let alpha = max(0.28, 1.0 - Double(dy) / Double(availH * 0.60))
                parent.onPullDownProgress(dy, alpha)

            case .ended:
                guard isPullingDown else { return }
                isPullingDown = false
                scrollView.isScrollEnabled = !parent.isOuterScrollFrozen
                if FolioGesturePolicy.shouldCommitPullDown(
                    translationY: t.y,
                    velocityY: v.y,
                    availableHeight: availH
                ) {
                    parent.onPullDownCommit()
                } else {
                    withAnimation(.easeOut(duration: 0.22)) {
                        parent.onPullDownProgress(0, 1.0)
                    }
                    settleToNearestAnchor(in: scrollView)
                }

            case .cancelled, .failed:
                cancelActivePullDownIfNeeded()
                settleToNearestAnchor(in: scrollView)

            default:
                break
            }
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended, !isPullingDown, !parent.isOuterScrollFrozen else { return }
            parent.onToggleHUD()
        }
    }
}
#endif
