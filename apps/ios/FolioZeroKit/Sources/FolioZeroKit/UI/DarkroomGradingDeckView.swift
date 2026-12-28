import SwiftUI

#if canImport(UIKit)
import UIKit

// MARK: - Latest-Wins Background Render Coordinator (Zero Stale Frame Flashback)

private final class DarkroomRenderCoordinator: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.foliozero.darkroom.render", qos: .userInitiated)
    private let lock = NSLock()
    private var latestRequestId: Int = 0

    func render(
        token: String,
        grade: ManualGrade?,
        isMonochrome: Bool,
        tier: AssetRenderTier,
        completion: @escaping @MainActor (Int, UIImage?) -> Void
    ) -> Int {
        lock.lock()
        latestRequestId += 1
        let requestId = latestRequestId
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let currentLatest = self.latestRequestId
            self.lock.unlock()
            guard requestId == currentLatest else { return }

            let image = DarkroomRenderer.shared.renderGradedUIImage(
                for: token,
                grade: grade,
                isMonochrome: isMonochrome,
                tier: tier
            )

            self.lock.lock()
            let stillLatest = (requestId == self.latestRequestId)
            self.lock.unlock()
            guard stillLatest else { return }

            Task { @MainActor in
                completion(requestId, image)
            }
        }
        return requestId
    }

    func cancelPending() {
        lock.lock()
        latestRequestId += 1
        lock.unlock()
    }
}

// MARK: - Host Chrome: Darkroom Grading Deck (Full-Screen Studio)

public struct DarkroomGradingDeckView: View {
    public enum DialChannel: String, CaseIterable, Identifiable {
        case temperature = "冷暖"
        case exposure = "明暗"
        case contrast = "对比"
        case fade = "柔和"
        case grain = "颗粒感"

        public var id: String { rawValue }

        var stepSize: Double {
            switch self {
            case .temperature: return 50.0
            case .exposure: return 0.05
            case .contrast: return 0.01
            case .fade: return 0.01
            case .grain: return 0.01
            }
        }

        var pitch: CGFloat {
            switch self {
            case .temperature: return 8.0
            case .exposure: return 7.0
            case .contrast: return 6.0
            case .fade: return 7.0
            case .grain: return 7.0
            }
        }

        var minStep: Int {
            switch self {
            case .temperature: return -40 // -2000
            case .exposure: return -60    // -3.00
            case .contrast: return -100   // -1.00
            case .fade: return 0          // 0%
            case .grain: return 0         // 0%
            }
        }

        var maxStep: Int {
            switch self {
            case .temperature: return 40  // +2000
            case .exposure: return 60     // +3.00
            case .contrast: return 100    // +1.00
            case .fade: return 100        // 100%
            case .grain: return 100       // 100%
            }
        }

        var isBipolar: Bool {
            self == .temperature || self == .exposure || self == .contrast
        }
    }

    @ObservedObject public var store: SurfaceStore
    public let assetToken: String
    public let palette: DarkroomPalette
    public let onSwitchToFrame: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var channelIndicatorNamespace

    // Draft & baseline state (NEVER writes on appear or on drag end!)
    @State private var baselineGrade: ManualGrade?
    @State private var baselineMonochrome: Bool
    @State private var baselineApplyToGroup: Bool
    @State private var draftGrade: ManualGrade
    @State private var draftMonochrome: Bool
    @State private var hasModifiedDraft: Bool = false
    @State private var applyToWholeGroup: Bool
    @State private var didCommitAnyChange: Bool = false
    @State private var showDiscardConfirm: Bool = false
    @State private var pendingSwitchToken: String? = nil
    @State private var pullDownOffsetY: CGFloat = 0

    // Viewport & comparison state
    @State private var originalImage: UIImage?
    @State private var gradedImage: UIImage?
    @State private var activeRenderId: Int = 0
    @State private var splitEnabled: Bool = false
    @State private var splitFraction: CGFloat = 0.5
    @State private var splitDragStartFraction: CGFloat?
    @State private var crossedSplitCenter: Bool = false
    @State private var fillViewport: Bool = false
    @State private var manualShowOriginal: Bool = false
    @GestureState private var isLongPressingOriginal: Bool = false
    @GestureState private var isRevealingNumericReadout: Bool = false

    // Dial & haptics state
    @State private var activeChannel: DialChannel = .temperature
    @State private var isDraggingDial: Bool = false
    @State private var haptics = FolioRatchetHapticsEngine.shared

    // Presets & Strategy state
    @State private var presetThumbnails: [DarkroomPreset: UIImage] = [:]
    @State private var isStrategyExpanded: Bool = false
    @State private var disabledSyncTargets: Set<String> = []
    @State private var cachedPlan: GroupGradePlan?
    @State private var planDebounceTask: Task<Void, Never>?
    @State private var justSyncedCount: Int?

    @State private var renderCoordinator = DarkroomRenderCoordinator()

    public init(
        store: SurfaceStore,
        assetToken: String,
        palette: DarkroomPalette,
        defaultApplyToGroup: Bool = false,
        onSwitchToFrame: ((String) -> Void)? = nil
    ) {
        self.store = store
        self.assetToken = assetToken
        self.palette = palette
        self.onSwitchToFrame = onSwitchToFrame
        let existing = store.snapshot.frames.first(where: { $0.assetToken == assetToken })?.manualGrade
        let existingMono = store.isMonochrome(assetToken: assetToken)
        _baselineGrade = State(initialValue: existing)
        _baselineMonochrome = State(initialValue: existingMono)
        _baselineApplyToGroup = State(initialValue: defaultApplyToGroup)
        _draftGrade = State(initialValue: existing ?? .neutral)
        _draftMonochrome = State(initialValue: existingMono)
        _applyToWholeGroup = State(initialValue: defaultApplyToGroup)
    }

    private var hasRealUnsavedChanges: Bool {
        let otherTargetCount = cachedPlan?.targets.count ?? max(0, store.snapshot.eligibleFrames.count - 1)
        return DarkroomDirtyStateEvaluator.hasUnsavedChanges(
            baselineGrade: baselineGrade,
            baselineMonochrome: baselineMonochrome,
            baselineApplyToGroup: baselineApplyToGroup,
            draftGrade: draftGrade,
            draftMonochrome: draftMonochrome,
            draftApplyToGroup: applyToWholeGroup,
            groupHasOtherEligibleTargets: otherTargetCount > 0
        )
    }

    private func requestCloseOrDiscard(switchingTo nextToken: String? = nil) {
        if hasRealUnsavedChanges && !didCommitAnyChange {
            pendingSwitchToken = nextToken
            showDiscardConfirm = true
        } else if let nextToken {
            onSwitchToFrame?(nextToken)
        } else {
            dismiss()
        }
    }

    private var stageBg: Color { palette.studioStageBg }
    private var deckSurface: Color { palette.studioDeckSurface }
    private var deckHairline: Color { palette.studioDeckHairline }
    private var deckInk: Color { palette.studioPrimaryInk }
    private var deckSecondary: Color { palette.studioSecondaryInk }
    private var copperInk: Color { palette.studioCopperInk }

    private var framePositionLabel: String {
        let eligible = store.snapshot.eligibleFrames
        let idx = (eligible.firstIndex(where: { $0.assetToken == assetToken }) ?? 0) + 1
        return String(format: "%02d / %02d", idx, max(1, eligible.count))
    }

    private var isShowingOriginal: Bool {
        isLongPressingOriginal || manualShowOriginal
    }

    private var isEffectivelyUngraded: Bool {
        draftGrade.isNeutral && !draftMonochrome
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let safeHeight = rootGeo.size.height
            let isCompactHeight = safeHeight < 704
            let controlDeckHeight: CGFloat = isCompactHeight ? 296 : 344
            let photoHeight = max(220, safeHeight - controlDeckHeight - FolioChromeLayout.topBarHeight - 8)

            ZStack(alignment: .bottom) {
                stageBg
                    .opacity(max(0.35, 1.0 - Double(pullDownOffsetY) / Double(max(240, safeHeight * 0.65))))
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    darkroomTopBar
                        .frame(height: FolioChromeLayout.topBarHeight)
                        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                        .padding(.bottom, 8)

                    // Full-bleed edge-to-edge photo comparison viewport (zero corner radius, zero vignette)
                    comparisonViewport
                        .frame(maxWidth: .infinity)
                        .frame(height: photoHeight)
                        .background(
                            FolioPullDownPanSurface(
                                isEnabled: !isDraggingDial && !isLongPressingOriginal && splitDragStartFraction == nil,
                                availableHeight: safeHeight,
                                onOffsetChanged: { dy in
                                    // If dirty, only hint gently up to 36pt and trigger confirmation on release
                                    pullDownOffsetY = hasRealUnsavedChanges ? min(36, dy * 0.35) : dy
                                },
                                onCancelled: {
                                    withAnimation(.easeOut(duration: 0.22)) {
                                        pullDownOffsetY = 0
                                    }
                                },
                                onCommit: {
                                    if hasRealUnsavedChanges && !didCommitAnyChange {
                                        withAnimation(.easeOut(duration: 0.20)) {
                                            pullDownOffsetY = 0
                                        }
                                        showDiscardConfirm = true
                                    } else {
                                        FolioHaptics.trigger(.detent)
                                        dismiss()
                                    }
                                }
                            )
                        )

                    // Fixed bottom control deck (streamlined Layer 2 Fine-Tune)
                    VStack(spacing: 0) {
                        viewportToolbar(compact: isCompactHeight)
                            .frame(height: 44)
                            .padding(.horizontal, 16)

                        Rectangle().fill(deckHairline).frame(height: 0.5)

                        groupApplyToggleRow
                            .frame(height: isCompactHeight ? 42 : 46)
                            .padding(.horizontal, 16)

                        Rectangle().fill(deckHairline).frame(height: 0.5)

                        presetStrip
                            .frame(height: isCompactHeight ? 44 : 48)

                        vernierReadoutRow
                            .frame(height: 42)
                            .padding(.horizontal, 16)

                        vernierRulerView
                            .frame(height: 58)

                        channelTabBar
                            .frame(height: 48)
                            .padding(.horizontal, 16)
                    }
                    .background(deckSurface)
                }
                .offset(y: pullDownOffsetY)
                .scaleEffect(max(0.92, 1.0 - (pullDownOffsetY / max(600, safeHeight)) * 0.08))
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityAction(.escape) {
            requestCloseOrDiscard()
        }
        .confirmationDialog(
            "有尚未保存的调色改动",
            isPresented: $showDiscardConfirm,
            titleVisibility: .visible
        ) {
            Button("放弃修改", role: .destructive) {
                FolioHaptics.trigger(.detent)
                let next = pendingSwitchToken
                pendingSwitchToken = nil
                if let next {
                    onSwitchToFrame?(next)
                } else {
                    dismiss()
                }
            }
            Button("继续编辑", role: .cancel) {
                pendingSwitchToken = nil
            }
        } message: {
            Text("离开后本次微调不会被保存。")
        }
        .onAppear {
            haptics.prepare()
            loadInitialImagesAndPresets()
            recomputeDebouncedPlan(immediate: true)
        }
        .onDisappear {
            planDebounceTask?.cancel()
            renderCoordinator.cancelPending()
            haptics.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                haptics.prepare()
            } else {
                haptics.stop()
            }
        }
    }

    // MARK: - Top Bar (52pt Symmetrical: Cancel/Close | 01 / 04 | Copper Done)

    private var darkroomTopBar: some View {
        let studioDark = DarkroomPalette(isDark: true)
        return ZStack {
            // Optically centered monospaced position readout + current stock/state tag
            VStack(spacing: 2) {
                Text(framePositionLabel)
                    .font(FolioType.labelMono)
                    .tracking(1.0)
                    .monospacedDigit()
                    .foregroundStyle(deckInk)
                if let badge = activePresetOrCustomLabel {
                    Text(badge)
                        .font(FolioType.micro)
                        .tracking(0.6)
                        .foregroundStyle(deckSecondary)
                        .lineLimit(1)
                }
            }

            HStack {
                Button {
                    FolioHaptics.trigger(.detent)
                    requestCloseOrDiscard()
                } label: {
                    Text(didCommitAnyChange ? "关闭" : "取消")
                        .font(FolioType.body)
                        .foregroundStyle(palette.studioSoftInk)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(studioDark.surface.opacity(0.90))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(deckHairline, lineWidth: 0.75)
                        )
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("darkroom_topbar_cancel")

                Spacer()

                Button {
                    commitAndDismiss()
                } label: {
                    Text("好了")
                        .font(FolioType.bodySemibold)
                        .foregroundStyle(copperInk)
                        .padding(.horizontal, 15)
                        .frame(height: 34)
                        .background(studioDark.copperFill)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(studioDark.copperStroke, lineWidth: 1.0)
                        )
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("darkroom_topbar_done")
            }
        }
    }

    private var activePresetOrCustomLabel: String? {
        if let preset = draftGrade.matchedPreset(isMonochrome: draftMonochrome) {
            return preset == .original && !hasModifiedDraft && baselineGrade == nil ? "原图" : preset.displayName
        }
        if draftMonochrome {
            return "黑白 · 微调"
        }
        return "已微调"
    }

    // MARK: - Comparison Viewport (Same Coordinate System Split Wipe + True Long Press)

    private var comparisonViewport: some View {
        GeometryReader { geo in
            let containerSize = geo.size
            let imageRect = computedDisplayRect(in: containerSize)
            let showSplit = splitEnabled && !isShowingOriginal && originalImage != nil && gradedImage != nil

            let longPressCompare = LongPressGesture(minimumDuration: 0.28, maximumDistance: 10)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating($isLongPressingOriginal) { value, state, _ in
                    switch value {
                    case .first(true):
                        state = false
                    case .second(true, _):
                        state = true
                    default:
                        state = false
                    }
                }

            ZStack {
                stageBg

                if let orig = originalImage {
                    let displayGraded = gradedImage ?? orig

                    ZStack(alignment: .leading) {
                        Image(uiImage: orig)
                            .resizable()
                            .frame(width: imageRect.width, height: imageRect.height)

                        Image(uiImage: displayGraded)
                            .resizable()
                            .frame(width: imageRect.width, height: imageRect.height)
                            .mask(alignment: .trailing) {
                                Rectangle()
                                    .frame(width: showSplit ? imageRect.width * max(0, min(1, 1 - splitFraction)) : imageRect.width)
                            }
                            .opacity(isShowingOriginal ? 0 : 1)
                    }
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(isDraggingDial ? nil : longPressCompare)

                    // Labels pinned to imageRect top corners
                    if isShowingOriginal {
                        Text(isLongPressingOriginal ? "原图 · 松手恢复" : "原图")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.68))
                            .foregroundStyle(deckInk)
                            .clipShape(Capsule())
                            .position(x: imageRect.midX, y: max(22, imageRect.minY + 20))
                            .allowsHitTesting(false)
                    } else if showSplit {
                        // Left "原图" & Right "调整后" labels
                        Group {
                            if splitFraction > 0.16 {
                                Text("原图")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.60))
                                    .foregroundStyle(deckInk)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .position(x: imageRect.minX + 30, y: max(22, imageRect.minY + 20))
                            }
                            if splitFraction < 0.84 {
                                Text("调整后")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.60))
                                    .foregroundStyle(copperInk)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .position(x: imageRect.maxX - 36, y: max(22, imageRect.minY + 20))
                            }
                        }
                        .allowsHitTesting(false)

                        // Split divider line (1pt white + 1px black side edge) + 30pt handle (48pt hit strip)
                        let lineX = imageRect.minX + imageRect.width * splitFraction
                        let clampedHandleX = min(
                            max(imageRect.minX + 24, lineX),
                            max(imageRect.minX + 24, imageRect.maxX - 24)
                        )

                        ZStack {
                            Rectangle()
                                .fill(Color.black.opacity(0.55))
                                .frame(width: 2.5, height: imageRect.height)
                            Rectangle()
                                .fill(Color.white)
                                .frame(width: 1.0, height: imageRect.height)
                        }
                        .position(x: lineX, y: imageRect.midY)
                        .allowsHitTesting(false)

                        ZStack {
                            Color.clear
                                .frame(width: 48, height: imageRect.height)

                            Circle()
                                .fill(Color.black.opacity(0.72))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Color.white, lineWidth: 1.25))
                                .overlay {
                                    Image(systemName: "arrow.left.and.right")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.white)
                                }
                        }
                        .position(x: clampedHandleX, y: imageRect.midY)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("darkroom_viewport"))
                                .onChanged { value in
                                    guard imageRect.width > 1 else { return }
                                    if splitDragStartFraction == nil {
                                        splitDragStartFraction = splitFraction
                                        crossedSplitCenter = abs(splitFraction - 0.5) < 0.015
                                    }
                                    let base = splitDragStartFraction ?? splitFraction
                                    let next = max(0.0, min(1.0, base + value.translation.width / imageRect.width))
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        splitFraction = next
                                    }
                                    let nowNearCenter = abs(next - 0.5) < 0.015
                                    if nowNearCenter && !crossedSplitCenter {
                                        FolioHaptics.lightImpact()
                                        crossedSplitCenter = true
                                    } else if !nowNearCenter {
                                        crossedSplitCenter = false
                                    }
                                }
                                .onEnded { _ in
                                    splitDragStartFraction = nil
                                }
                        )
                        .accessibilityLabel("前后对比分屏滑块")
                        .accessibilityValue("\(Int((splitFraction * 100).rounded()))% 原图")
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment:
                                splitFraction = min(1.0, splitFraction + 0.05)
                            case .decrement:
                                splitFraction = max(0.0, splitFraction - 0.05)
                            @unknown default:
                                break
                            }
                        }
                    }
                } else {
                    ProgressView()
                        .tint(deckSecondary)
                }
            }
            .coordinateSpace(name: "darkroom_viewport")
            .clipped()
        }
    }

    private func computedDisplayRect(in container: CGSize) -> CGRect {
        guard container.width > 1, container.height > 1 else { return .zero }
        guard let img = originalImage, img.size.width > 0, img.size.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        if fillViewport {
            let scale = max(container.width / img.size.width, container.height / img.size.height)
            let w = img.size.width * scale
            let h = img.size.height * scale
            return CGRect(x: (container.width - w) * 0.5, y: (container.height - h) * 0.5, width: w, height: h)
        } else {
            let scale = min(container.width / img.size.width, container.height / img.size.height)
            let w = img.size.width * scale
            let h = img.size.height * scale
            return CGRect(x: (container.width - w) * 0.5, y: (container.height - h) * 0.5, width: w, height: h)
        }
    }

    // MARK: - Viewport Toolbar ([分屏] | 按住/切换原图 | [铺满])

    private func viewportToolbar(compact: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                FolioHaptics.selection()
                manualShowOriginal = false
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)) {
                    splitEnabled.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 13, weight: .semibold))
                    Text("分屏")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(splitEnabled ? copperInk : deckInk)
                .frame(minWidth: 52, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(originalImage == nil)
            .opacity(originalImage == nil ? 0.4 : 1.0)
            .accessibilityLabel(splitEnabled ? "关闭分屏对比" : "开启分屏对比")

            Spacer()

            // Accessible toggle + hint for hold-to-compare
            Button {
                FolioHaptics.selection()
                manualShowOriginal.toggle()
            } label: {
                Text(manualShowOriginal ? "当前显示原图 · 点按切回" : (compact ? "原图对比" : "按住照片看原图"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(manualShowOriginal ? copperInk : deckSecondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(manualShowOriginal ? "切回调整后画面" : "查看原图")

            Spacer()

            Button {
                FolioHaptics.selection()
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.2)) {
                    fillViewport.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: fillViewport ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                    Text(fillViewport ? "适应" : "铺满")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(fillViewport ? copperInk : deckInk)
                .frame(minWidth: 52, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Streamlined Whole-Group Toggle (Replaces Complex Upward Sync Drawer)

    private var groupApplyToggleRow: some View {
        Toggle(isOn: $applyToWholeGroup) {
            Text("同时应用到整组（自动护人像和夜景）")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(deckInk)
                .lineLimit(1)
        }
        .tint(copperInk)
        .accessibilityLabel("同时应用到整组，自动护住人像肤色和夜景暖光")
    }

    // MARK: - Film Preset Strip (5 Curated Presets with Live Same-Photo Thumbs)

    private var presetStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DarkroomPreset.allCases) { preset in
                        let isSelected = draftGrade.matchedPreset(isMonochrome: draftMonochrome) == preset
                        Button {
                            FolioHaptics.selection()
                            applyPreset(preset)
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(preset.id, anchor: .center)
                            }
                        } label: {
                            HStack(spacing: 7) {
                                if let thumb = presetThumbnails[preset] {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 24, height: 24)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                } else {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(Color.white.opacity(0.10))
                                        .frame(width: 24, height: 24)
                                }

                                Text(preset.displayName)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? deckInk : deckSecondary)
                                    .lineLimit(1)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(copperInk)
                                }
                            }
                            .padding(.leading, 6)
                            .padding(.trailing, 10)
                            .frame(height: 36)
                            .background(isSelected ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isSelected ? copperInk : deckHairline, lineWidth: isSelected ? 1.1 : 0.6)
                            )
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(preset.id)
                        .accessibilityLabel("预设 \(preset.displayName)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Vernier Readout Row (Intuitive Position Bar + Warm/Cool Cue; Long Press Reveals Exact Value, Zero Kelvin)

    private var vernierReadoutRow: some View {
        let revealNumberGesture = LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($isRevealingNumericReadout) { value, state, _ in
                switch value {
                case .second(true, _):
                    state = true
                default:
                    state = false
                }
            }

        return HStack(alignment: .center, spacing: 8) {
            Text(activeChannel.rawValue)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(deckSecondary)
                .frame(minWidth: 52, alignment: .leading)

            Spacer()

            // Center intuitive position bar + warm/cool hint; long-press reveals exact step readout without "K"
            Group {
                if isRevealingNumericReadout {
                    Text(longPressNumericReadout)
                        .font(.system(size: 18, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isChannelNeutral ? deckInk : copperInk)
                } else {
                    HStack(spacing: 8) {
                        if activeChannel == .temperature {
                            Text("冷")
                                .font(FolioType.mono)
                                .foregroundStyle(palette.studioCoolHint.opacity(0.85))
                        }

                        intuitivePositionBar
                            .frame(width: 84, height: 6)

                        if activeChannel == .temperature {
                            Text("暖")
                                .font(FolioType.mono)
                                .foregroundStyle(palette.studioWarmHint.opacity(0.85))
                        }

                        Text(intuitiveDirectionCue)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isChannelNeutral ? deckSecondary : copperInk)
                            .frame(minWidth: 36, alignment: .leading)
                    }
                }
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                resetCurrentChannel()
            }
            .gesture(revealNumberGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(activeChannel.rawValue)调节读数")
            .accessibilityValue(voiceOverReadout)
            .accessibilityHint("长按可查看数值，双击还原当前项")

            Spacer()

            HStack(spacing: 4) {
                Button("还原") {
                    resetCurrentChannel()
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isChannelNeutral ? deckSecondary.opacity(0.45) : deckInk)
                .disabled(isChannelNeutral)
                .frame(minWidth: 40, minHeight: 44, alignment: .trailing)

                Menu {
                    Button("还原当前项（\(activeChannel.rawValue)）") {
                        resetCurrentChannel()
                    }
                    Button("全部还原到原图") {
                        applyPreset(.original)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(deckSecondary)
                        .frame(width: 28, height: 44)
                }
                .accessibilityLabel("更多还原选项")
            }
        }
    }

    private var intuitivePositionBar: some View {
        let minS = Double(activeChannel.minStep)
        let maxS = Double(activeChannel.maxStep)
        let cur = currentChannelStepFloat()
        let fraction = max(0.0, min(1.0, (cur - minS) / max(1.0, maxS - minS)))

        return GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            ZStack(alignment: .leading) {
                if activeChannel == .temperature {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    palette.studioCoolHint.opacity(0.45),
                                    Color.white.opacity(0.16),
                                    palette.studioWarmHint.opacity(0.45),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 3)
                } else {
                    Capsule()
                        .fill(Color.white.opacity(0.16))
                        .frame(height: 3)
                }

                if activeChannel.isBipolar {
                    Rectangle()
                        .fill(Color.white.opacity(0.45))
                        .frame(width: 1, height: h)
                        .offset(x: w * 0.5 - 0.5)
                }

                Circle()
                    .fill(isChannelNeutral ? deckInk : copperInk)
                    .frame(width: 8, height: 8)
                    .offset(x: max(0, min(w - 8, w * CGFloat(fraction) - 4)))
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var intuitiveDirectionCue: String {
        switch activeChannel {
        case .temperature:
            if draftGrade.tempDeltaK < 0 { return "偏冷" }
            if draftGrade.tempDeltaK > 0 { return "偏暖" }
            return "原色"
        case .exposure:
            let ev = draftGrade.exposureEv ?? 0
            if ev > 0.01 { return "偏亮" }
            if ev < -0.01 { return "偏暗" }
            return "原图"
        case .contrast:
            if draftGrade.contrast > 0.005 { return "更通透" }
            if draftGrade.contrast < -0.005 { return "更柔" }
            return "原图"
        case .fade:
            if draftGrade.fade > 0.16 { return "柔雾" }
            if draftGrade.fade > 0.005 { return "微柔" }
            return "无"
        case .grain:
            if draftGrade.grain > 0.25 { return "明显" }
            if draftGrade.grain > 0.005 { return "细腻" }
            return "无"
        }
    }

    private var longPressNumericReadout: String {
        switch activeChannel {
        case .temperature:
            let steps = Int((Double(draftGrade.tempDeltaK) / 50.0).rounded())
            if steps > 0 { return "偏暖 +\(steps)" }
            if steps < 0 { return "偏冷 −\(abs(steps))" }
            return "0"
        case .exposure:
            let ev = draftGrade.exposureEv ?? 0
            if ev > 0.005 { return String(format: "+%.2f", ev) }
            if ev < -0.005 { return String(format: "−%.2f", abs(ev)) }
            return "0.00"
        case .contrast:
            let pct = Int((draftGrade.contrast * 100).rounded())
            if pct > 0 { return "+\(pct)" }
            if pct < 0 { return "−\(abs(pct))" }
            return "0"
        case .fade:
            return String(format: "%.0f%%", draftGrade.fade * 100)
        case .grain:
            return String(format: "%.0f%%", draftGrade.grain * 100)
        }
    }

    // MARK: - Unified Physical-Step Vernier Ruler (Shared VernierRuler Component)

    private var vernierRulerView: some View {
        VernierRuler(
            minStep: activeChannel.minStep,
            maxStep: activeChannel.maxStep,
            currentStep: currentChannelStepFloat(),
            pitch: activeChannel.pitch,
            isBipolar: activeChannel.isBipolar,
            tintMode: activeChannel == .temperature ? .temperature : .monochrome,
            inkColor: deckInk,
            needleColor: copperInk,
            coolColor: palette.studioCoolHint,
            warmColor: palette.studioWarmHint,
            accessibilityLabelText: "\(activeChannel.rawValue)游标尺",
            accessibilityValueText: voiceOverReadout,
            haptics: haptics,
            onDragStart: {
                isDraggingDial = true
                justSyncedCount = nil
            },
            onStepChange: { discreteStep in
                applyDiscreteStep(discreteStep)
                schedulePreviewRender(tier: .analysis)
            },
            onDragEnd: { _ in
                isDraggingDial = false
                schedulePreviewRender(tier: .display)
                recomputeDebouncedPlan(immediate: false)
            }
        )
    }

    // MARK: - 5 Channel Tabs with Shared 20x2 Copper Underline & Non-Neutral Dot

    private var channelTabBar: some View {
        HStack(spacing: 0) {
            ForEach(DialChannel.allCases) { channel in
                let isSelected = activeChannel == channel
                let nonNeutral = isChannelNonNeutral(channel)
                Button {
                    guard activeChannel != channel else { return }
                    isDraggingDial = false
                    haptics.endDrag()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.10) : .easeOut(duration: 0.18)) {
                        activeChannel = channel
                    }
                } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 4) {
                            Text(channel.rawValue)
                                .font(isSelected ? FolioType.labelSemibold : FolioType.label)
                                .foregroundStyle(isSelected ? deckInk : deckSecondary)
                            if nonNeutral {
                                Circle()
                                    .fill(copperInk)
                                    .frame(width: 4, height: 4)
                            }
                        }

                        if isSelected {
                            Rectangle()
                                .fill(copperInk)
                                .frame(width: 20, height: 2)
                                .matchedGeometryEffect(id: "channel_underline", in: channelIndicatorNamespace)
                        } else {
                            Color.clear.frame(width: 20, height: 2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Actions & Channel Math

    private func currentChannelStepFloat() -> Double {
        switch activeChannel {
        case .temperature:
            return Double(draftGrade.tempDeltaK) / 50.0
        case .exposure:
            return (draftGrade.exposureEv ?? 0) / 0.05
        case .contrast:
            return draftGrade.contrast * 100.0
        case .fade:
            return draftGrade.fade * 100.0
        case .grain:
            return draftGrade.grain * 100.0
        }
    }

    private func currentChannelDiscreteStep() -> Int {
        Int(currentChannelStepFloat().rounded())
    }

    private func applyDiscreteStep(_ step: Int) {
        let clamped = min(activeChannel.maxStep, max(activeChannel.minStep, step))
        hasModifiedDraft = true
        justSyncedCount = nil
        switch activeChannel {
        case .temperature:
            draftGrade.tempDeltaK = clamped * 50
        case .exposure:
            let ev = GradingEngine.roundTo(Double(clamped) * 0.05, decimals: 2)
            draftGrade.exposureEv = abs(ev) < 0.005 ? nil : ev
        case .contrast:
            draftGrade.contrast = GradingEngine.roundTo(Double(clamped) / 100.0, decimals: 2)
        case .fade:
            draftGrade.fade = GradingEngine.roundTo(Double(clamped) / 100.0, decimals: 2)
        case .grain:
            draftGrade.grain = GradingEngine.roundTo(Double(clamped) / 100.0, decimals: 2)
        }
    }

    private func applyPreset(_ preset: DarkroomPreset) {
        hasModifiedDraft = true
        justSyncedCount = nil
        draftGrade = preset.applying(preservingExposureFrom: draftGrade)
        draftMonochrome = preset.isMonochrome
        schedulePreviewRender(tier: .display)
        recomputeDebouncedPlan(immediate: true)
    }

    private func resetCurrentChannel() {
        FolioHaptics.trigger(.detent)
        hasModifiedDraft = true
        justSyncedCount = nil
        switch activeChannel {
        case .temperature: draftGrade.tempDeltaK = 0
        case .exposure: draftGrade.exposureEv = nil
        case .contrast: draftGrade.contrast = 0
        case .fade: draftGrade.fade = 0
        case .grain: draftGrade.grain = 0
        }
        schedulePreviewRender(tier: .display)
        recomputeDebouncedPlan(immediate: true)
    }

    private func commitAndDismiss() {
        guard !didCommitAnyChange else {
            dismiss()
            return
        }
        if hasRealUnsavedChanges {
            if applyToWholeGroup {
                if let matchedPreset = draftGrade.matchedPreset(isMonochrome: draftMonochrome) {
                    _ = store.applyOneTapStylePreset(matchedPreset)
                } else {
                    _ = store.commitDarkroomGradeAndSync(
                        referenceToken: assetToken,
                        grade: draftGrade,
                        isMonochrome: draftMonochrome,
                        excludedTargetTokens: disabledSyncTargets
                    )
                }
            } else {
                let finalGrade: ManualGrade? = isEffectivelyUngraded ? nil : draftGrade
                store.commitDarkroomGrade(
                    for: assetToken,
                    grade: finalGrade,
                    isMonochrome: draftMonochrome
                )
            }
            didCommitAnyChange = true
        }
        dismiss()
    }

    // MARK: - Preview & Thumbnail Loading

    private func loadInitialImagesAndPresets() {
        let token = assetToken
        let initialGrade = draftGrade
        let initialMono = draftMonochrome
        let hasInitialEffect = !initialGrade.isNeutral || initialMono

        DispatchQueue.global(qos: .userInitiated).async {
            let orig = LocalAssetStore.shared.loadDisplayUIImage(for: token, tier: .display)
            let graded: UIImage? = hasInitialEffect
                ? DarkroomRenderer.shared.renderGradedUIImage(
                    for: token,
                    grade: initialGrade,
                    isMonochrome: initialMono,
                    tier: .display
                )
                : orig

            Task { @MainActor in
                self.originalImage = orig
                self.gradedImage = graded
            }

            // Generate same-photo low-res preset thumbnails asynchronously
            if let sourceCG = LocalAssetStore.shared.loadDownsampledCGImage(for: token, tier: .analysis) {
                var thumbs: [DarkroomPreset: UIImage] = [:]
                for preset in DarkroomPreset.allCases {
                    let rendered = DarkroomRenderer.shared.renderGradedCGImage(
                        source: sourceCG,
                        grade: preset == .original ? nil : preset.baseGrade,
                        isMonochrome: preset.isMonochrome
                    )
                    thumbs[preset] = UIImage(cgImage: rendered)
                }
                Task { @MainActor in
                    self.presetThumbnails = thumbs
                }
            }
        }
    }

    private func schedulePreviewRender(tier: AssetRenderTier) {
        if isEffectivelyUngraded, let originalImage {
            renderCoordinator.cancelPending()
            gradedImage = originalImage
            return
        }
        let gradeToRender = draftGrade
        let monoToRender = draftMonochrome
        let token = assetToken
        activeRenderId = renderCoordinator.render(
            token: token,
            grade: gradeToRender,
            isMonochrome: monoToRender,
            tier: tier
        ) { reqId, img in
            guard reqId == self.activeRenderId, let img else { return }
            self.gradedImage = img
        }
    }

    private func recomputeDebouncedPlan(immediate: Bool) {
        planDebounceTask?.cancel()
        let gradeSnapshot = draftGrade
        let frames = store.snapshot.frames
        let token = assetToken
        let ungraded = isEffectivelyUngraded && baselineGrade == nil

        planDebounceTask = Task { @MainActor in
            if !immediate {
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
            }
            guard !ungraded else {
                cachedPlan = nil
                return
            }
            cachedPlan = try? GradingEngine.computeGroupGradePlan(
                frames: frames,
                referenceAssetToken: token,
                options: .init(referenceGrade: gradeSnapshot)
            )
        }
    }

    // MARK: - Formatting & Accessibility

    private var isChannelNeutral: Bool {
        !isChannelNonNeutral(activeChannel)
    }

    private func isChannelNonNeutral(_ ch: DialChannel) -> Bool {
        switch ch {
        case .temperature: return draftGrade.tempDeltaK != 0
        case .exposure: return abs(draftGrade.exposureEv ?? 0) > 0.005
        case .contrast: return abs(draftGrade.contrast) > 0.001
        case .fade: return draftGrade.fade > 0.001
        case .grain: return draftGrade.grain > 0.001
        }
    }

    private var voiceOverReadout: String {
        switch activeChannel {
        case .temperature:
            let steps = Int((Double(draftGrade.tempDeltaK) / 50.0).rounded())
            if steps < 0 { return "冷暖，偏冷 \(abs(steps)) 档" }
            if steps > 0 { return "冷暖，偏暖 \(steps) 档" }
            return "冷暖，原色中性"
        case .exposure:
            let ev = draftGrade.exposureEv ?? 0
            if ev > 0.005 { return String(format: "明暗，提亮 %.2f", ev) }
            if ev < -0.005 { return String(format: "明暗，压暗 %.2f", abs(ev)) }
            return "明暗，原图"
        case .contrast:
            let pct = Int((draftGrade.contrast * 100).rounded())
            if pct > 0 { return "对比，加 \(pct)" }
            if pct < 0 { return "对比，减 \(abs(pct))" }
            return "对比，原图"
        case .fade:
            return String(format: "柔和，%.0f%%", draftGrade.fade * 100)
        case .grain:
            return String(format: "颗粒感，%.0f%%", draftGrade.grain * 100)
        }
    }
}
#endif
