import SwiftUI

#if canImport(UIKit)
import CoreHaptics
import UIKit

/// Tactile Halide-inspired CoreHaptics ratchet feedback for vernier dial ticks.
@MainActor
private final class DarkroomHapticsEngine {
    private var engine: CHHapticEngine?
    private let fallbackSelection = UISelectionFeedbackGenerator()
    private var lastTickStep: Int?

    init() {
        fallbackSelection.prepare()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if let eng = try? CHHapticEngine() {
            eng.playsHapticsOnly = true
            try? eng.start()
            self.engine = eng
        }
    }

    func triggerRatchetTickIfNeeded(step: Int) {
        guard step != lastTickStep else { return }
        lastTickStep = step

        guard let engine, CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallbackSelection.selectionChanged()
            return
        }

        let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.55)
        let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.85)
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: [intensity, sharpness], relativeTime: 0)
        if let pattern = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? engine.makePlayer(with: pattern)
        {
            try? engine.start()
            try? player.start(atTime: 0)
        } else {
            fallbackSelection.selectionChanged()
        }
    }

    func resetStep() {
        lastTickStep = nil
    }
}

/// Host Chrome: 60fps Metal CoreImage Darkroom Grading Deck with Halide Vernier Dial & Strategy Suggestion Bar.
/// Never exposed to the A2UI model catalog.
public struct DarkroomGradingDeckView: View {
    public enum DialChannel: String, CaseIterable, Identifiable {
        case temperature = "色温"
        case contrast = "对比度"
        case fade = "褪色"
        case grain = "胶片颗粒"

        public var id: String { rawValue }

        public var englishLabel: String {
            switch self {
            case .temperature: return "TEMPERATURE · 触觉刻度"
            case .contrast: return "CONTRAST · 触觉刻度"
            case .fade: return "FILM FADE · 触觉刻度"
            case .grain: return "35MM GRAIN · 触觉刻度"
            }
        }
    }

    @ObservedObject public var store: SurfaceStore
    public let assetToken: String
    public let palette: DarkroomPalette
    @Environment(\.dismiss) private var dismiss

    @State private var draftGrade: ManualGrade
    @State private var activeChannel: DialChannel = .temperature
    @State private var isComparingOriginal: Bool = false
    @State private var haptics = DarkroomHapticsEngine()
    @State private var dragStartNormalized: Double?

    public init(store: SurfaceStore, assetToken: String, palette: DarkroomPalette) {
        self.store = store
        self.assetToken = assetToken
        self.palette = palette
        let existing = store.snapshot.frames.first(where: { $0.assetToken == assetToken })?.manualGrade
            ?? ManualGrade.portraCool
        _draftGrade = State(initialValue: existing)
    }

    private var livePlan: GroupGradePlan? {
        try? GradingEngine.computeGroupGradePlan(
            frames: store.snapshot.frames,
            referenceAssetToken: assetToken,
            options: .init(referenceGrade: draftGrade)
        )
    }

    public var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    topBar
                    liveGradingViewport
                    strategySuggestionBar
                    vernierDialDeck
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
        }
        .onAppear {
            store.updateManualGrade(for: assetToken, grade: draftGrade)
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            Text("DARKROOM")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(2.2)
                .foregroundStyle(palette.brandWord)

            Spacer()

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(palette.emeraldDot)
                        .frame(width: 6, height: 6)
                    Text("60fps 本地")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.emeraldText)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(palette.emeraldFill)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(palette.emeraldStroke, lineWidth: 0.75))

                Button("完成") {
                    store.updateManualGrade(for: assetToken, grade: draftGrade)
                    dismiss()
                }
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(palette.primaryButtonBg)
                .foregroundStyle(palette.primaryButtonFg)
                .clipShape(Capsule())
            }
        }
    }

    // MARK: - 60fps Live CoreImage Viewport (Press & Hold to Compare Original)

    private var liveGradingViewport: some View {
        ZStack {
            GradedPhotoView(
                assetToken: assetToken,
                grade: draftGrade,
                tier: .display,
                bypassGrade: isComparingOriginal
            )
            .frame(maxWidth: .infinity)
            .frame(height: 292)
            .clipped()

            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.40), location: 0.0),
                    .init(color: .clear, location: 0.32),
                    .init(color: .clear, location: 0.65),
                    .init(color: Color.black.opacity(0.55), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack {
                HStack {
                    Text(isComparingOriginal ? "原图对比中 · 松手恢复调色" : "主图实时预览 · 长按对比原图")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.58))
                        .foregroundStyle(isComparingOriginal ? palette.warningAmber : Color.white.opacity(0.92))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.7))

                    Spacer()

                    Text(DarkroomRenderer.shared.usesMetal ? "Metal CI" : "CoreImage")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.58))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.7))
                }

                Spacer()

                HStack {
                    Text(isComparingOriginal ? "RAW ORIGINAL" : draftGrade.presetBadge)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.92))
                    Spacer()
                    Text("0ms NETWORK")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(hex: "#6EE7B7"))
                }
            }
            .padding(12)
            .allowsHitTesting(false)
        }
        .frame(height: 292)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(palette.strongBorder, lineWidth: 0.8)
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isComparingOriginal {
                        isComparingOriginal = true
                    }
                }
                .onEnded { _ in
                    isComparingOriginal = false
                }
        )
    }

    // MARK: - Floating AG-UI Strategy Suggestion Card (Host Chrome: StrategySuggestionBar)

    private var strategySuggestionBar: some View {
        let plan = livePlan
        let eligibleFrames = store.snapshot.eligibleFrames
        let targetTokens = Set(plan?.targets.map(\.assetToken) ?? [])
        let excludedMap = Dictionary(uniqueKeysWithValues: (plan?.excluded ?? []).map { ($0.assetToken, $0) })
        let nightCount = (plan?.excluded ?? []).filter { $0.reasonCode == .autoExcludedNightScene }.count
        let targetCount = plan?.targets.count ?? 0

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("✦ AG-UI 色调对齐策略")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("仅发 \(store.lastAuditReport.formattedPayloadSize) 摘要")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.emeraldText)
            }

            Text(
                "将其余 \(targetCount) 张日景平滑对齐 \(draftGrade.formattedTemp) 胶片色调？"
                + (nightCount > 0 ? "已自动排除 \(nightCount) 张暖色夜景，保护暗部氛围。" : "自动保护人像肤色与夜景高光。")
            )
            .font(.system(size: 11.5))
            .foregroundStyle(palette.secondaryText)
            .lineSpacing(3)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(eligibleFrames.prefix(4)) { frame in
                    let isRef = frame.assetToken == assetToken
                    let isSync = targetTokens.contains(frame.assetToken)
                    let excludedItem = excludedMap[frame.assetToken]
                    let previewGrade: ManualGrade? = isRef
                        ? draftGrade
                        : (isSync ? plan?.targets.first(where: { $0.assetToken == frame.assetToken })?.appliedGrade : frame.manualGrade)

                    ZStack(alignment: .bottomTrailing) {
                        GradedPhotoView(
                            assetToken: frame.assetToken,
                            grade: previewGrade,
                            tier: .display
                        )
                        .frame(height: 48)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(
                                    excludedItem != nil ? palette.warningAmber.opacity(0.85) : palette.border,
                                    lineWidth: excludedItem != nil ? 1.25 : 0.75
                                )
                        )

                        Text(isRef ? "主图" : (isSync ? "同步" : (excludedItem?.reasonCode.shortBadge ?? "保持")))
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.76))
                            .foregroundStyle(excludedItem != nil ? palette.warningAmber : palette.emeraldText)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .padding(3)
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    store.updateManualGrade(for: assetToken, grade: draftGrade)
                    _ = store.applyGroupGradeStrategy()
                } label: {
                    Text(targetCount > 0 ? "应用到 \(targetCount) 张日景" : "暂无可同步日景")
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(targetCount == 0)

                Button {
                    _ = store.undoLastGradeSync()
                } label: {
                    Text("撤销")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.ghostButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .opacity(store.canUndoGrade ? 1.0 : 0.45)
                .disabled(!store.canUndoGrade)
            }
        }
        .padding(13)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.emeraldStroke, lineWidth: 0.9)
        )
    }

    // MARK: - Halide Precision Vernier Dial + CoreHaptics

    private var vernierDialDeck: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(activeChannel.englishLabel)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(palette.secondaryText)

                Spacer()

                HStack(spacing: 10) {
                    Text(formattedChannelValue)
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.dialReadout)

                    if !draftGrade.isNeutral {
                        Button("归零") {
                            draftGrade = .neutral
                            store.updateManualGrade(for: assetToken, grade: draftGrade)
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    }
                }
            }

            // Precision Vernier Ruler with Haptic Ratchet Drag
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let normalized = currentNormalizedValue
                let needleX = min(max(normalized * width, 6), width - 6)

                ZStack(alignment: .leading) {
                    Canvas { ctx, size in
                        let tickCount = 48
                        let step = size.width / CGFloat(tickCount)
                        for i in 0...tickCount {
                            let x = CGFloat(i) * step
                            let isMajor = i % 6 == 0
                            let isCenter = i == tickCount / 2
                            let tickHeight: CGFloat = isCenter ? 22 : (isMajor ? 16 : 10)
                            let y = (size.height - tickHeight) / 2
                            let rect = CGRect(x: x - 0.6, y: y, width: isCenter ? 1.5 : 1.1, height: tickHeight)
                            let color = isCenter
                                ? palette.primaryText.opacity(0.65)
                                : palette.primaryText.opacity(isMajor ? 0.34 : 0.18)
                            ctx.fill(Path(rect), with: .color(color))
                        }
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.14),
                                .init(color: .black, location: 0.86),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                    RoundedRectangle(cornerRadius: 2)
                        .fill(palette.dialCyan)
                        .frame(width: 3, height: 30)
                        .shadow(color: palette.dialCyan.opacity(0.85), radius: 7)
                        .offset(x: needleX - 1.5)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragStartNormalized == nil {
                                dragStartNormalized = currentNormalizedValue
                            }
                            let base = dragStartNormalized ?? currentNormalizedValue
                            let delta = Double(value.translation.width / width)
                            let nextNorm = min(1.0, max(0.0, base + delta))
                            applyNormalizedValue(nextNorm)
                            let tickBucket = Int((nextNorm * 40.0).rounded())
                            haptics.triggerRatchetTickIfNeeded(step: tickBucket)
                        }
                        .onEnded { _ in
                            dragStartNormalized = nil
                            haptics.resetStep()
                            store.updateManualGrade(for: assetToken, grade: draftGrade)
                        }
                )
            }
            .frame(height: 36)

            // 4 Dial Channel Tabs
            HStack(spacing: 0) {
                ForEach(DialChannel.allCases) { channel in
                    Button {
                        activeChannel = channel
                    } label: {
                        Text(channel.rawValue)
                            .font(.system(size: 12, weight: activeChannel == channel ? .bold : .medium))
                            .foregroundStyle(activeChannel == channel ? palette.primaryText : palette.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                activeChannel == channel
                                    ? palette.ghostButtonBg
                                    : Color.clear
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .padding(14)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
    }

    // MARK: - Normalized Channel Mapping

    private var currentNormalizedValue: Double {
        switch activeChannel {
        case .temperature:
            return (Double(draftGrade.tempDeltaK) + 2000.0) / 4000.0
        case .contrast:
            return (draftGrade.contrast + 1.0) / 2.0
        case .fade:
            return draftGrade.fade
        case .grain:
            return draftGrade.grain
        }
    }

    private func applyNormalizedValue(_ norm: Double) {
        let clamped = min(1.0, max(0.0, norm))
        switch activeChannel {
        case .temperature:
            let rawK = (clamped * 4000.0) - 2000.0
            let snapped = Int((rawK / 50.0).rounded()) * 50
            draftGrade.tempDeltaK = max(-2000, min(2000, snapped))
        case .contrast:
            draftGrade.contrast = GradingEngine.roundTo((clamped * 2.0) - 1.0, decimals: 2)
        case .fade:
            draftGrade.fade = GradingEngine.roundTo(clamped, decimals: 2)
        case .grain:
            draftGrade.grain = GradingEngine.roundTo(clamped, decimals: 2)
        }
    }

    private var formattedChannelValue: String {
        switch activeChannel {
        case .temperature:
            return draftGrade.formattedTemp
        case .contrast:
            return String(format: "%+.2f", draftGrade.contrast)
        case .fade:
            return String(format: "%.0f%%", draftGrade.fade * 100)
        case .grain:
            return String(format: "%.0f%%", draftGrade.grain * 100)
        }
    }
}
#endif
