import SwiftUI

#if canImport(UIKit)
import UIKit

/// Immutable, read-only snapshot passed into `DeckSeamlessFlipPreviewView`.
/// Reuses the exact `UIImage` instances already rendered in the active generation (zero secondary full-size decode)
/// and holds no `SurfaceStore` reference so flipping can never mutate the draft or append undo entries.
public struct DeckSeamlessFlipSnapshot: Identifiable {
    public let id: UUID
    public let generation: UInt64
    public let outputIdentity: String
    public let outputs: [RealPhotoArtboardOutput]
    public let orderedImages: [UIImage]
    public let initialPageIndex: Int
    public let focusCrossSpreadOnAppear: Bool

    public init?(
        generation: UInt64,
        outputIdentity: String = "",
        outputs: [RealPhotoArtboardOutput],
        imagesByIndex: [Int: UIImage],
        initialPageIndex: Int,
        focusCrossSpreadOnAppear: Bool = false
    ) {
        let total = outputs.count
        guard total > 1 else { return nil }
        var ordered: [UIImage] = []
        ordered.reserveCapacity(total)
        for idx in 0..<total {
            guard let img = imagesByIndex[idx] else { return nil }
            ordered.append(img)
        }
        self.id = UUID()
        self.generation = generation
        self.outputIdentity = outputIdentity
        self.outputs = outputs
        self.orderedImages = ordered
        self.initialPageIndex = min(max(0, initialPageIndex), total - 1)
        self.focusCrossSpreadOnAppear = focusCrossSpreadOnAppear
    }
}

/// One-shot navigation request driven by VoiceOver step buttons or DEBUG automation.
private struct FlipNavigationCommand: Equatable {
    let id: UUID
    let targetAnchorIndex: Int
    let animated: Bool
}

/// Dedicated full-screen read-only horizontal flip preview powered by a single UIKit `UIScrollView` engine.
/// - Single unified coordinate anchor table: ordinary page = 1 anchor; cross-spread = 3 anchors (left / seam / right).
/// - Zero system equal-width paging (`isPagingEnabled = false`), `contentInset = .zero` (margin L baked into contentWidth), `.fast` deceleration.
/// - Exact 0pt seamless join on cross-spread halves drawn inside one shared container (zero gutter shadow / zero spine overlay).
/// - Mutually exclusive Wave 1 gestures: single-finger horizontal flip + pull-down dismiss (`dy > 1.4*|dx|`, scroll pan waits for pull-down failure) + single-tap HUD toggle.
/// - Closing always returns losslessly to the entry stage page or contact sheet position with ZERO mutations to draft or undo history.
public struct DeckSeamlessFlipPreviewView: View {
    public let snapshot: DeckSeamlessFlipSnapshot
    public let palette: DarkroomPalette
    public let onClose: () -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeAnchorIndex: Int = 0
    @State private var activeAnchor: DeckSeamlessFlipAnchor? = nil
    @State private var totalAnchorsCount: Int = 0
    @State private var isHUDVisible: Bool = true
    @State private var pullDownOffsetY: CGFloat = 0
    @State private var pullDownBackdropAlpha: Double = 1.0
    @State private var navCommand: FlipNavigationCommand? = nil
    @State private var didCommitClose: Bool = false

    #if DEBUG
    static let debugScrollToTargetNotification = Notification.Name("FolioZeroDebugSeamlessFlipScrollToTarget")
    #endif

    public init(
        snapshot: DeckSeamlessFlipSnapshot,
        palette: DarkroomPalette,
        onClose: @escaping () -> Void
    ) {
        self.snapshot = snapshot
        self.palette = palette
        self.onClose = onClose
    }

    private var studioBg: Color { palette.studioStageBg }
    private var hudSurface: Color { palette.studioOverlaySurface.opacity(0.90) }
    private var hudPrimaryInk: Color { palette.studioPrimaryInk }
    private var hudCopper: Color { palette.studioCopperInk }
    private var hudBorder: Color { Color.white.opacity(0.14) }

    private var effectiveHUDVisible: Bool {
        voiceOverEnabled || isHUDVisible
    }

    private var displayReadout: String {
        if let anchor = activeAnchor {
            return anchor.hudReadout(totalPages: snapshot.outputs.count)
        }
        return String(format: "%02d / %02d", snapshot.initialPageIndex + 1, snapshot.outputs.count)
    }

    private var isSpreadActive: Bool {
        activeAnchor?.isSpread == true
    }

    private func triggerSingleClose() {
        guard !didCommitClose else { return }
        didCommitClose = true
        onClose()
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let safeSize = rootGeo.size
            let pullScale = max(0.86, 1.0 - (pullDownOffsetY / max(620, safeSize.height)) * 0.14)

            ZStack {
                // Neutral darkroom backdrop; fades smoothly during pull-down without claiming transparency to underlying view
                studioBg
                    .opacity(pullDownBackdropAlpha)
                    .ignoresSafeArea()

                // Single UIKit horizontal scroll engine + mutually exclusive pull-down & tap gestures
                DeckSeamlessFlipScrollViewRepresentable(
                    snapshot: snapshot,
                    displayScale: displayScale,
                    reduceMotion: reduceMotion,
                    navCommand: navCommand,
                    isActiveScene: scenePhase == .active,
                    onAnchorChanged: { anchor, totalAnchors, shouldHaptic in
                        let changed = (activeAnchor?.id != anchor.id)
                        activeAnchor = anchor
                        activeAnchorIndex = anchor.index
                        totalAnchorsCount = totalAnchors
                        if changed && shouldHaptic {
                            FolioHaptics.trigger(.detent)
                        }
                    },
                    onToggleHUD: {
                        guard !voiceOverEnabled else { return }
                        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20)) {
                            isHUDVisible.toggle()
                        }
                    },
                    onPullDownProgress: { offsetY, alpha in
                        pullDownOffsetY = offsetY
                        pullDownBackdropAlpha = alpha
                    },
                    onPullDownCommit: {
                        FolioHaptics.trigger(.detent)
                        triggerSingleClose()
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: pullDownOffsetY)
                .scaleEffect(pullScale)

                // Floating Top HUD inside Safe Area (hiding HUD NEVER shifts page layout or viewport size!)
                VStack(spacing: 0) {
                    topHUD
                        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                        .padding(.top, 8)
                        .opacity(effectiveHUDVisible ? 1.0 : 0.0)
                        .allowsHitTesting(effectiveHUDVisible)
                        .accessibilityHidden(!effectiveHUDVisible)

                    Spacer(minLength: 0)

                    // VoiceOver accessible page steppers (hidden visually to keep full immersion)
                    if voiceOverEnabled && totalAnchorsCount > 1 {
                        voiceOverStepperBar
                            .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                            .padding(.bottom, 12)
                    }
                }
                .animation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.20), value: effectiveHUDVisible)
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Self.debugScrollToTargetNotification)) { note in
                let layout = DeckSeamlessFlipLayout.build(
                    outputs: snapshot.outputs,
                    viewportSize: safeSize,
                    displayScale: displayScale
                )
                let anchors = layout.anchors
                guard !anchors.isEmpty else { return }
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
                    navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: targetIdx, animated: animated)
                }
            }
            #endif
        }
        .preferredColorScheme(.dark)
        .accessibilityAction(.escape) {
            triggerSingleClose()
        }
        .accessibilityIdentifier("deck_seamless_flip_preview")
    }

    // MARK: - Floating Top HUD (Dynamic Readout + Discoverable Close Button)

    private var topHUD: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                if isSpreadActive {
                    Circle()
                        .fill(hudCopper)
                        .frame(width: 6, height: 6)
                }
                Text(displayReadout)
                    .font(FolioType.labelMono)
                    .tracking(0.8)
                    .monospacedDigit()
                    .foregroundStyle(isSpreadActive ? hudCopper : hudPrimaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 34)
            .background(isSpreadActive ? hudCopper.opacity(0.16) : hudSurface)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isSpreadActive ? hudCopper.opacity(0.45) : hudBorder, lineWidth: isSpreadActive ? 1.0 : 0.75)
            )
            .accessibilityLabel("当前页 \(displayReadout)")
            .accessibilityIdentifier("seamless_flip_page_readout")

            Spacer(minLength: 8)

            Button {
                FolioHaptics.trigger(.detent)
                triggerSingleClose()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                    Text("关闭")
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                }
                .foregroundStyle(hudPrimaryInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(hudSurface)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(hudBorder, lineWidth: 0.75)
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭只读试翻，返回原页")
            .accessibilityIdentifier("seamless_flip_close_button")
        }
    }

    private var voiceOverStepperBar: some View {
        HStack(spacing: 12) {
            Button("上一页") {
                let prev = max(0, activeAnchorIndex - 1)
                navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: prev, animated: !reduceMotion)
            }
            .font(FolioType.labelSemibold)
            .foregroundStyle(hudPrimaryInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(hudSurface)
            .clipShape(Capsule())
            .disabled(activeAnchorIndex <= 0)

            Spacer()

            Button("下一页") {
                let next = min(max(0, totalAnchorsCount - 1), activeAnchorIndex + 1)
                navCommand = FlipNavigationCommand(id: UUID(), targetAnchorIndex: next, animated: !reduceMotion)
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

// MARK: - Single UIKit UIScrollView Engine & Mutually-Exclusive Gesture Coordinator

private struct DeckSeamlessFlipScrollViewRepresentable: UIViewRepresentable {
    let snapshot: DeckSeamlessFlipSnapshot
    let displayScale: CGFloat
    let reduceMotion: Bool
    let navCommand: FlipNavigationCommand?
    let isActiveScene: Bool
    let onAnchorChanged: (DeckSeamlessFlipAnchor, Int, Bool) -> Void
    let onToggleHUD: () -> Void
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

        // Horizontal scroll pan waits for pull-down pan to fail (strict one-way dependency, never replaces scrollView.pan delegate)
        scrollView.panGestureRecognizer.require(toFail: pullDownPan)

        // Single-tap recognizer for toggling HUD (never fires after drag or pull-down)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.numberOfTouchesRequired = 1
        tap.require(toFail: pullDownPan)
        tap.require(toFail: scrollView.panGestureRecognizer)
        tap.delegate = context.coordinator
        host.addGestureRecognizer(tap)

        context.coordinator.hostView = host
        context.coordinator.scrollView = scrollView
        context.coordinator.pullDownPan = pullDownPan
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

        if !isActiveScene {
            coordinator.cancelActivePullDownIfNeeded()
        }

        if oldSnapshotId != snapshot.id {
            coordinator.rebuildForNewSnapshot()
        }

        if let cmd = navCommand, cmd.id != coordinator.lastHandledCommandId {
            coordinator.lastHandledCommandId = cmd.id
            coordinator.scrollToAnchor(index: cmd.targetAnchorIndex, animated: cmd.animated)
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

    // MARK: - Single Source Coordinator (Anchors, Hysteresis, k±1 Prediction, Re-Anchoring, Pull-Down)

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: DeckSeamlessFlipScrollViewRepresentable
        weak var hostView: FlipHostContainerView?
        weak var scrollView: UIScrollView?
        weak var pullDownPan: UIPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?

        private var layout: DeckSeamlessFlipLayout?
        private var currentViewportSize: CGSize = .zero
        private var currentAnchorIndex: Int = 0
        private var currentAnchorSemantic: (pageIndex: Int, position: DeckSeamlessFlipAnchorPosition)?
        private var didPerformInitialAnchor: Bool = false
        private var isPullingDown: Bool = false
        private var frozenHorizontalOffsetX: CGFloat = 0
        private var isUserActivelyDraggingOrDecelerating: Bool = false
        private var pageViewsContainer: UIView?
        private var pendingAnchorIndex: Int?
        var lastHandledCommandId: UUID?

        init(parent: DeckSeamlessFlipScrollViewRepresentable) {
            self.parent = parent
        }

        func teardown() {
            scrollView?.delegate = nil
            pullDownPan?.delegate = nil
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
            let newLayout = DeckSeamlessFlipLayout.build(
                outputs: parent.snapshot.outputs,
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
                    imgView.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
                    container.addSubview(imgView)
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
                    spreadContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor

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
                    cursorX += spreadW
                }
            }

            scrollView.addSubview(container)
            pageViewsContainer = container
            scrollView.contentSize = CGSize(width: actualContentW, height: viewportSize.height)

            // Position to initial entry page on first non-zero layout, or re-anchor by (pageIndex, position) on size change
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
            publishAnchor(index: targetAnchorIdx, in: newLayout, allowHaptic: false, force: true)
        }

        func scrollToAnchor(index: Int, animated: Bool) {
            guard let scrollView, let layout, currentViewportSize.width > 1 else {
                pendingAnchorIndex = index
                return
            }
            let anchors = layout.anchors
            guard !anchors.isEmpty else { return }
            let clamped = min(max(0, index), anchors.count - 1)
            let targetX = layout.targetOffsetX(forAnchorIndex: clamped, viewportWidth: currentViewportSize.width)
            scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: animated && !parent.reduceMotion)
            if !animated || parent.reduceMotion {
                publishAnchor(index: clamped, in: layout, allowHaptic: false, force: true)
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

        // MARK: - UIScrollViewDelegate (2pt Hysteresis, k±1 Target Prediction, Unified Settle Calibration)

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isUserActivelyDraggingOrDecelerating = true
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isPullingDown else {
                // Freeze horizontal offset while pull-down dismiss drag is active
                if abs(scrollView.contentOffset.x - frozenHorizontalOffsetX) > 0.5 {
                    scrollView.contentOffset.x = frozenHorizontalOffsetX
                }
                return
            }
            guard let layout, currentViewportSize.width > 1 else { return }
            let nextIdx = layout.nearestAnchorIndex(
                forContentOffsetX: scrollView.contentOffset.x,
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
            publishAnchor(index: targetIdx, in: layout, allowHaptic: true)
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

        // MARK: - Mutually Exclusive Pull-Down Dismiss & Single-Tap HUD Toggle

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === pullDownPan, let pan = gestureRecognizer as? UIPanGestureRecognizer {
                guard let scrollView else { return false }
                // First touch while decelerating brakes & settles horizontal scroll instead of triggering dismiss!
                if scrollView.isDecelerating {
                    return false
                }
                guard pan.numberOfTouches <= 1 else { return false }
                let vel = pan.velocity(in: hostView)
                return FolioGesturePolicy.shouldBeginPullDown(dx: vel.x, dy: vel.y)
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
            scrollView?.isScrollEnabled = true
            DispatchQueue.main.async { [weak self] in
                withAnimation(.easeOut(duration: 0.22)) {
                    self?.parent.onPullDownProgress(0, 1.0)
                }
            }
        }

        @objc func handlePullDownPan(_ pan: UIPanGestureRecognizer) {
            guard let hostView, let scrollView else { return }
            if pan.numberOfTouches > 1 {
                cancelActivePullDownIfNeeded()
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
                scrollView.isScrollEnabled = true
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
            guard tap.state == .ended, !isPullingDown else { return }
            parent.onToggleHUD()
        }
    }
}
#endif
