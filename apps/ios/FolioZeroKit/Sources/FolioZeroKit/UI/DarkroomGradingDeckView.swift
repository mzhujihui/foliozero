import SwiftUI

#if canImport(UIKit)
import CoreHaptics
import UIKit

// MARK: - CoreHaptics Ratchet Engine (Pre-warmed, 3-Tier Transients, Lifecycle Resilient)

@MainActor
private final class DarkroomHapticsEngine {
    private var engine: CHHapticEngine?
    private var normalPlayer: CHHapticPatternPlayer?
    private var majorPlayer: CHHapticPatternPlayer?
    private var zeroPlayer: CHHapticPatternPlayer?
    private let fallbackSelection = UISelectionFeedbackGenerator()
    private var lastTickStep: Int?
    private var lastNormalFireTime: CFTimeInterval = 0
    private var needsRestart = false

    init() {
        fallbackSelection.prepare()
    }

    func prepare() {
        fallbackSelection.prepare()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            buildEngine()
        } else if needsRestart {
            try? engine?.start()
            needsRestart = false
            rebuildPlayers()
        }
    }

    private func buildEngine() {
        guard let eng = try? CHHapticEngine() else { return }
        eng.playsHapticsOnly = true
        eng.isAutoShutdownEnabled = true
        eng.stoppedHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.needsRestart = true
            }
        }
        eng.resetHandler = { [weak self] in
            Task { @MainActor [weak self] in
                self?.needsRestart = true
                self?.prepare()
            }
        }
        do {
            try eng.start()
            self.engine = eng
            self.needsRestart = false
            rebuildPlayers()
        } catch {
            self.engine = nil
        }
    }

    private func rebuildPlayers() {
        guard let engine else { return }
        normalPlayer = makeTransientPlayer(engine: engine, intensity: 0.17, sharpness: 0.55)
        majorPlayer = makeTransientPlayer(engine: engine, intensity: 0.30, sharpness: 0.68)
        zeroPlayer = makeTransientPlayer(engine: engine, intensity: 0.49, sharpness: 0.82)
    }

    private func makeTransientPlayer(engine: CHHapticEngine, intensity: Float, sharpness: Float) -> CHHapticPatternPlayer? {
        let p1 = CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity)
        let p2 = CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        let ev = CHHapticEvent(eventType: .hapticTransient, parameters: [p1, p2], relativeTime: 0)
        guard let pattern = try? CHHapticPattern(events: [ev], parameters: []) else { return nil }
        return try? engine.makePlayer(with: pattern)
    }

    func beginDrag(atStep step: Int) {
        prepare()
        lastTickStep = step
    }

    func tick(step: Int, isZero: Bool, isMajor: Bool) {
        guard step != lastTickStep else { return }
        lastTickStep = step

        let now = CACurrentMediaTime()
        if !isZero && !isMajor && (now - lastNormalFireTime) < 0.04 {
            return
        }
        if !isZero && !isMajor {
            lastNormalFireTime = now
        }

        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallbackSelection.selectionChanged()
            return
        }

        if engine == nil || needsRestart {
            prepare()
        }

        let targetPlayer = isZero ? zeroPlayer : (isMajor ? majorPlayer : normalPlayer)
        if let player = targetPlayer {
            do {
                try player.start(atTime: 0)
                return
            } catch {
                needsRestart = true
            }
        }
        fallbackSelection.selectionChanged()
    }

    func endDrag() {
        lastTickStep = nil
    }

    func stop() {
        lastTickStep = nil
        engine?.stop(completionHandler: nil)
        needsRestart = true
    }
}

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
    @State private var draftGrade: ManualGrade
    @State private var draftMonochrome: Bool
    @State private var hasModifiedDraft: Bool = false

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
    @State private var dragStartStepFloat: Double?
    @State private var liveVisualStepFloat: Double?
    @State private var isZeroSnapped: Bool = false
    @State private var haptics = DarkroomHapticsEngine()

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
        _draftGrade = State(initialValue: existing ?? .neutral)
        _draftMonochrome = State(initialValue: existingMono)
    }

    private var stageBg: Color { Color(hex: "#0A0A0B") }
    private var deckSurface: Color { Color(hex: "#121214") }
    private var deckHairline: Color { Color(hex: "#2C2C30") }
    private var deckInk: Color { Color(hex: "#F4F2ED") }
    private var deckSecondary: Color { Color(hex: "#9E9B95") }
    private var copperInk: Color { Color(hex: "#F6C383") }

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
            let photoHeight = max(220, safeHeight - controlDeckHeight - 48)

            ZStack(alignment: .bottom) {
                stageBg.ignoresSafeArea()

                VStack(spacing: 0) {
                    darkroomTopBar
                        .frame(height: 48)
                        .padding(.horizontal, 16)

                    // Full-bleed edge-to-edge photo comparison viewport (zero corner radius, zero vignette)
                    ZStack(alignment: .bottom) {
                        comparisonViewport
                            .frame(maxWidth: .infinity)
                            .frame(height: photoHeight)

                        if isStrategyExpanded {
                            strategyExpandedOverlay
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(height: photoHeight)

                    // Fixed bottom control deck
                    VStack(spacing: 0) {
                        viewportToolbar(compact: isCompactHeight)
                            .frame(height: 44)
                            .padding(.horizontal, 16)

                        Rectangle().fill(deckHairline).frame(height: 0.5)

                        strategyCollapsedRow
                            .frame(height: isCompactHeight ? 44 : 52)
                            .padding(.horizontal, 16)

                        Rectangle().fill(deckHairline).frame(height: 0.5)

                        presetStrip
                            .frame(height: isCompactHeight ? 46 : 52)

                        vernierReadoutRow
                            .frame(height: 44)
                            .padding(.horizontal, 16)

                        vernierRulerView
                            .frame(height: 60)

                        channelTabBar
                            .frame(height: 48)
                            .padding(.horizontal, 16)
                    }
                    .background(deckSurface)
                }
            }
        }
        .preferredColorScheme(.dark)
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

    // MARK: - Top Bar (Cancel | 01 / 04 | Done)

    private var darkroomTopBar: some View {
        HStack {
            Button("取消") {
                FolioHaptics.selection()
                dismiss()
            }
            .font(.system(size: 15, weight: .regular))
            .foregroundStyle(deckSecondary)
            .frame(minWidth: 44, minHeight: 44, alignment: .leading)

            Spacer()

            VStack(spacing: 1) {
                Text(framePositionLabel)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(deckInk)
                if let badge = activePresetOrCustomLabel {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(deckSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button("完成") {
                commitSingleAndDismiss()
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(copperInk)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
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
                            .font(.system(size: 11.5, weight: .semibold))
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

    // MARK: - Strategy Suggestion Bar (Collapsed Row & Upward Expanded Drawer)

    private var strategyCollapsedRow: some View {
        let activeTargets = (cachedPlan?.targets ?? []).filter { !disabledSyncTargets.contains($0.assetToken) }
        let portraitCount = (cachedPlan?.excluded ?? []).filter { ex in
            ex.reasonCode == .autoExcludedPortrait
                && !(store.snapshot.frames.first(where: { f in f.assetToken == ex.assetToken })?.isCulled ?? true)
        }.count
        let nightCount = (cachedPlan?.excluded ?? []).filter { ex in
            ex.reasonCode == .autoExcludedNightScene
                && !(store.snapshot.frames.first(where: { f in f.assetToken == ex.assetToken })?.isCulled ?? true)
        }.count
        let slots = currentStrategySlots

        let protectionSummary: String = {
            if portraitCount > 0 && nightCount > 0 { return " · 人像/夜景原样" }
            if portraitCount > 0 { return " · 人像原样" }
            if nightCount > 0 { return " · 夜景原样" }
            return ""
        }()

        return Button {
            FolioHaptics.selection()
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.86)) {
                isStrategyExpanded.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if isEffectivelyUngraded && baselineGrade == nil {
                        Text("调好这张后，可以一键统一整组颜色")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(deckSecondary)
                            .lineLimit(1)
                    } else if activeTargets.isEmpty {
                        Text(protectionSummary.isEmpty ? "没有其他可统一的照片" : "其余照片保持原样\(protectionSummary)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(deckSecondary)
                            .lineLimit(1)
                    } else {
                        Text("统一 \(activeTargets.count) 张\(protectionSummary)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(deckInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                // Up to 4 mini 24x30 preview thumbnails
                if !slots.isEmpty && !(isEffectivelyUngraded && baselineGrade == nil) {
                    HStack(spacing: 4) {
                        ForEach(slots.prefix(4)) { slot in
                            let isProtected = slot.isNightProtected || slot.isPortraitProtected
                            GradedPhotoView(
                                assetToken: slot.frame.assetToken,
                                grade: slot.previewGrade,
                                isMonochrome: slot.previewMonochrome,
                                tier: .analysis,
                                saliencyBox: slot.frame.saliencyBox
                            )
                            .frame(width: 24, height: 30)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .stroke(isProtected ? copperInk : deckHairline, lineWidth: isProtected ? 1.2 : 0.5)
                            )
                        }
                    }
                }

                Image(systemName: isStrategyExpanded ? "chevron.down" : "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(deckSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开或收起统一颜色预览")
    }

    private var strategyExpandedOverlay: some View {
        let activeTargets = (cachedPlan?.targets ?? []).filter { !disabledSyncTargets.contains($0.assetToken) }
        let portraitCount = (cachedPlan?.excluded ?? []).filter { ex in
            ex.reasonCode == .autoExcludedPortrait
                && !(store.snapshot.frames.first(where: { f in f.assetToken == ex.assetToken })?.isCulled ?? true)
        }.count
        let nightCount = (cachedPlan?.excluded ?? []).filter { ex in
            ex.reasonCode == .autoExcludedNightScene
                && !(store.snapshot.frames.first(where: { f in f.assetToken == ex.assetToken })?.isCulled ?? true)
        }.count
        let slots = currentStrategySlots

        let detailLine: String = {
            if isEffectivelyUngraded && baselineGrade == nil {
                return "先调好当前这张，再一键统一整组颜色"
            }
            var lines: [String] = []
            if portraitCount > 0 {
                lines.append("有人像的照片先保持原样，避免肤色变奇怪")
            }
            if nightCount > 0 {
                lines.append("夜景照片先保持原样，保留原本暖光")
            }
            if lines.isEmpty {
                return "可将 \(activeTargets.count) 张光线接近的照片统一成这个风格"
            }
            return lines.joined(separator: "；") + "（点缩略图可单独微调）"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("统一颜色")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(deckInk)
                    Text(detailLine)
                        .font(.system(size: 12))
                        .foregroundStyle(deckSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { isStrategyExpanded = false }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(deckSecondary)
                        .frame(width: 32, height: 32)
                }
            }

            if !slots.isEmpty {
                StrategyPreviewRow(slots: slots, palette: DarkroomPalette(isDark: true)) { slot in
                    if slot.isTarget {
                        FolioHaptics.selection()
                        if disabledSyncTargets.contains(slot.frame.assetToken) {
                            disabledSyncTargets.remove(slot.frame.assetToken)
                        } else {
                            disabledSyncTargets.insert(slot.frame.assetToken)
                        }
                    } else if (slot.isPortraitProtected || slot.isNightProtected),
                              let onSwitchToFrame
                    {
                        FolioHaptics.selection()
                        if hasModifiedDraft {
                            let finalGrade: ManualGrade? = isEffectivelyUngraded ? nil : draftGrade
                            store.commitDarkroomGrade(
                                for: assetToken,
                                grade: finalGrade,
                                isMonochrome: draftMonochrome
                            )
                        }
                        onSwitchToFrame(slot.frame.assetToken)
                    }
                }
            }

            HStack(spacing: 10) {
                if let syncedCount = justSyncedCount, store.canUndoGrade {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color(hex: "#6EE7B7"))
                        Text("已统一 \(syncedCount) 张")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(deckInk)
                        Spacer()
                        Button("撤回") {
                            FolioHaptics.selection()
                            if store.undoLastGradeSync(keepingReferenceToken: assetToken) {
                                justSyncedCount = nil
                                recomputeDebouncedPlan(immediate: true)
                            }
                        }
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(copperInk)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Button {
                        performCommitAndSync()
                    } label: {
                        Text(activeTargets.isEmpty ? "当前没有可统一的照片" : "保存并统一颜色（\(activeTargets.count) 张）")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(activeTargets.isEmpty || isDraggingDial ? Color.white.opacity(0.10) : deckInk)
                            .foregroundStyle(activeTargets.isEmpty || isDraggingDial ? deckSecondary : stageBg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(activeTargets.isEmpty || isDraggingDial || (isEffectivelyUngraded && baselineGrade == nil))
                }
            }
        }
        .padding(14)
        .background(Color(hex: "#18181C").opacity(0.96))
        .overlay(alignment: .top) {
            Rectangle().fill(deckHairline).frame(height: 0.75)
        }
    }

    private var currentStrategySlots: [StrategyPreviewRow.Slot] {
        StrategyPreviewRow.buildSlots(
            frames: store.snapshot.frames,
            plan: cachedPlan,
            referenceToken: assetToken,
            referenceGrade: draftGrade,
            referenceMonochrome: draftMonochrome,
            monochromeAssets: store.snapshot.monochromeAssets,
            disabledTargetTokens: disabledSyncTargets
        )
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
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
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
                .font(.system(size: 13.5, weight: .medium))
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
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color(hex: "#89B6DC").opacity(0.85))
                        }

                        intuitivePositionBar
                            .frame(width: 84, height: 6)

                        if activeChannel == .temperature {
                            Text("暖")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color(hex: "#E5AB73").opacity(0.85))
                        }

                        Text(intuitiveDirectionCue)
                            .font(.system(size: 12.5, weight: .medium))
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
        let cur = liveVisualStepFloat ?? currentChannelStepFloat()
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
                                    Color(hex: "#89B6DC").opacity(0.45),
                                    Color.white.opacity(0.16),
                                    Color(hex: "#E5AB73").opacity(0.45),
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

    // MARK: - Unified Physical-Step Vernier Ruler (Fixed Center Copper Needle, Zero Glow)

    private var vernierRulerView: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let midX = width * 0.5
            let pitch = activeChannel.pitch
            let currentQ = liveVisualStepFloat ?? currentChannelStepFloat()

            ZStack {
                Canvas { ctx, size in
                    let centerY = size.height * 0.5
                    let visibleHalfSteps = Int(ceil(size.width * 0.5 / pitch)) + 2
                    let centerIdx = Int(currentQ.rounded())
                    let startIdx = max(activeChannel.minStep, centerIdx - visibleHalfSteps)
                    let endIdx = min(activeChannel.maxStep, centerIdx + visibleHalfSteps)

                    for i in startIdx...endIdx {
                        let x = midX + (CGFloat(Double(i) - currentQ)) * pitch
                        guard x >= -4, x <= size.width + 4 else { continue }

                        let isZero = (i == 0)
                        let isTen = (i % 10 == 0)
                        let isFive = (i % 5 == 0)
                        let tickH: CGFloat = isTen ? 20 : (isFive ? 14 : 8)
                        let tickW: CGFloat = isZero ? 1.5 : (isFive ? 1.0 : 0.75)

                        let tickColor: Color
                        if isZero {
                            tickColor = deckInk.opacity(0.90)
                        } else if activeChannel == .temperature && i < 0 {
                            tickColor = Color(hex: "#89B6DC").opacity(isFive ? 0.65 : 0.34)
                        } else if activeChannel == .temperature && i > 0 {
                            tickColor = Color(hex: "#E5AB73").opacity(isFive ? 0.65 : 0.34)
                        } else {
                            tickColor = deckInk.opacity(isFive ? 0.52 : 0.24)
                        }

                        let rect = CGRect(x: x - tickW * 0.5, y: centerY - tickH * 0.5, width: tickW, height: tickH)
                        ctx.fill(Path(rect), with: .color(tickColor))

                        if isZero {
                            let dot = CGRect(x: x - 2.0, y: centerY + tickH * 0.5 + 4, width: 4, height: 4)
                            ctx.fill(Path(ellipseIn: dot), with: .color(copperInk))
                        }
                    }
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.12),
                            .init(color: .black, location: 0.88),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

                // Fixed center copper needle (2x34, solid, zero neon glow)
                RoundedRectangle(cornerRadius: 1)
                    .fill(copperInk)
                    .frame(width: 2, height: 34)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        let minS = Double(activeChannel.minStep)
                        let maxS = Double(activeChannel.maxStep)

                        if dragStartStepFloat == nil {
                            let startFloat = currentChannelStepFloat()
                            dragStartStepFloat = startFloat
                            isZeroSnapped = activeChannel.isBipolar && abs(startFloat) < 0.001
                            isDraggingDial = true
                            justSyncedCount = nil
                            haptics.beginDrag(atStep: Int(startFloat.rounded()))
                        }

                        guard let base = dragStartStepFloat else { return }
                        // Dragging finger left increases value (standard Halide / Photos vernier feel)
                        let rawQ = base - Double(value.translation.width / pitch)
                        let clampedQ = min(maxS, max(minS, rawQ))

                        // Re-anchor drag origin if dragging past hard bounds so reverse motion responds immediately
                        if rawQ < minS || rawQ > maxS {
                            dragStartStepFloat = clampedQ + Double(value.translation.width / pitch)
                        }

                        // Bipolar zero magnetic detent (|q| <= 0.35 snaps to 0; |q| >= 0.8 unlocks)
                        let effectiveQ: Double
                        if activeChannel.isBipolar {
                            if isZeroSnapped {
                                if abs(clampedQ) >= 0.8 {
                                    isZeroSnapped = false
                                    effectiveQ = clampedQ
                                } else {
                                    effectiveQ = 0
                                }
                            } else if abs(clampedQ) <= 0.35 {
                                isZeroSnapped = true
                                effectiveQ = 0
                            } else {
                                effectiveQ = clampedQ
                            }
                        } else {
                            effectiveQ = clampedQ
                        }

                        liveVisualStepFloat = effectiveQ
                        let discreteStep = Int(effectiveQ.rounded())
                        let prevStep = currentChannelDiscreteStep()
                        if discreteStep != prevStep {
                            applyDiscreteStep(discreteStep)
                            haptics.tick(
                                step: discreteStep,
                                isZero: discreteStep == 0,
                                isMajor: discreteStep % 5 == 0
                            )
                            schedulePreviewRender(tier: .analysis)
                        }
                    }
                    .onEnded { _ in
                        isDraggingDial = false
                        dragStartStepFloat = nil
                        haptics.endDrag()
                        let snapped = Double(currentChannelDiscreteStep())
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.11)) {
                            liveVisualStepFloat = nil
                        }
                        _ = snapped
                        schedulePreviewRender(tier: .display)
                        recomputeDebouncedPlan(immediate: false)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("\(activeChannel.rawValue)游标尺")
            .accessibilityValue(voiceOverReadout)
            .accessibilityAdjustableAction { direction in
                let cur = currentChannelDiscreteStep()
                let next: Int
                switch direction {
                case .increment:
                    next = min(activeChannel.maxStep, cur + 1)
                case .decrement:
                    next = max(activeChannel.minStep, cur - 1)
                @unknown default:
                    return
                }
                applyDiscreteStep(next)
                haptics.tick(step: next, isZero: next == 0, isMajor: next % 5 == 0)
                schedulePreviewRender(tier: .display)
                recomputeDebouncedPlan(immediate: false)
            }
        }
    }

    // MARK: - 4 Channel Tabs with Shared 20x2 Copper Underline & Non-Neutral Dot

    private var channelTabBar: some View {
        HStack(spacing: 0) {
            ForEach(DialChannel.allCases) { channel in
                let isSelected = activeChannel == channel
                let nonNeutral = isChannelNonNeutral(channel)
                Button {
                    guard activeChannel != channel else { return }
                    FolioHaptics.selection()
                    dragStartStepFloat = nil
                    liveVisualStepFloat = nil
                    isDraggingDial = false
                    haptics.endDrag()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.10) : .easeOut(duration: 0.18)) {
                        activeChannel = channel
                    }
                } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 4) {
                            Text(channel.rawValue)
                                .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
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
        liveVisualStepFloat = nil
        schedulePreviewRender(tier: .display)
        recomputeDebouncedPlan(immediate: true)
    }

    private func resetCurrentChannel() {
        FolioHaptics.selection()
        hasModifiedDraft = true
        justSyncedCount = nil
        switch activeChannel {
        case .temperature: draftGrade.tempDeltaK = 0
        case .exposure: draftGrade.exposureEv = nil
        case .contrast: draftGrade.contrast = 0
        case .fade: draftGrade.fade = 0
        case .grain: draftGrade.grain = 0
        }
        liveVisualStepFloat = nil
        schedulePreviewRender(tier: .display)
        recomputeDebouncedPlan(immediate: true)
    }

    private func commitSingleAndDismiss() {
        FolioHaptics.selection()
        if hasModifiedDraft {
            let finalGrade: ManualGrade? = isEffectivelyUngraded ? nil : draftGrade
            store.commitDarkroomGrade(
                for: assetToken,
                grade: finalGrade,
                isMonochrome: draftMonochrome
            )
        }
        dismiss()
    }

    private func performCommitAndSync() {
        let count = store.commitDarkroomGradeAndSync(
            referenceToken: assetToken,
            grade: draftGrade,
            isMonochrome: draftMonochrome,
            excludedTargetTokens: disabledSyncTargets
        )
        if count > 0 {
            FolioHaptics.notifySuccess()
            baselineGrade = draftGrade
            baselineMonochrome = draftMonochrome
            hasModifiedDraft = false
            justSyncedCount = count
            recomputeDebouncedPlan(immediate: true)
        }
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
