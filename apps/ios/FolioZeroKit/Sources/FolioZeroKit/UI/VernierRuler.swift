import SwiftUI

/// Pure step & double-tap reset / boundary haptic policy for `VernierRuler` (platform-independent for unit testing).
public enum VernierRulerPolicy {
    /// Computes the double-tap reset target for the film concentration ruler (`defaultPct <-> 0`).
    public static func filmDoubleTapTargetPercent(currentPercent: Int, defaultPercent: Int) -> Int {
        let clampedDefault = min(100, max(1, defaultPercent))
        return currentPercent == clampedDefault ? 0 : clampedDefault
    }

    /// Evaluates whether a raw continuous ruler position hits either bound and returns `-1` (min), `+1` (max), or `nil`.
    public static func boundaryEdge(rawStep: Double, minStep: Int, maxStep: Int) -> Int? {
        if rawStep <= Double(minStep) + 0.001 { return -1 }
        if rawStep >= Double(maxStep) - 0.001 { return 1 }
        return nil
    }
}

#if canImport(UIKit)
import UIKit

/// Shared precision physical-step Vernier Ruler with fixed center Developing Copper needle,
/// faded edges, CoreHaptics ratchet feedback, double-tap reset, boundary light detent, and VoiceOver adjustable support.
/// Reused by both the main-screen Film Concentration dial (`0–100`) and full-screen Darkroom fine-tuning.
public struct VernierRuler: View {
    public let minStep: Int
    public let maxStep: Int
    public let currentStep: Double
    public let pitch: CGFloat
    public let isBipolar: Bool
    public let tintMode: TintMode
    public let inkColor: Color
    public let needleColor: Color
    public let coolColor: Color
    public let warmColor: Color
    public let accessibilityLabelText: String
    public let accessibilityValueText: String
    public let haptics: FolioRatchetHapticsEngine
    public let onDragStart: (() -> Void)?
    public let onStepChange: (Int) -> Void
    public let onDragEnd: (Int) -> Void
    public let onDoubleTapReset: (() -> Void)?

    public enum TintMode: Equatable, Sendable {
        case monochrome
        case temperature
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragStartStepFloat: Double?
    @State private var liveVisualStepFloat: Double?
    @State private var isZeroSnapped: Bool = false
    @State private var lastEmittedStep: Int?
    @State private var latchedBoundaryEdge: Int?

    public init(
        minStep: Int,
        maxStep: Int,
        currentStep: Double,
        pitch: CGFloat = 7.0,
        isBipolar: Bool = false,
        tintMode: TintMode = .monochrome,
        inkColor: Color,
        needleColor: Color,
        coolColor: Color = .clear,
        warmColor: Color = .clear,
        accessibilityLabelText: String,
        accessibilityValueText: String,
        haptics: FolioRatchetHapticsEngine = .shared,
        onDragStart: (() -> Void)? = nil,
        onStepChange: @escaping (Int) -> Void,
        onDragEnd: @escaping (Int) -> Void,
        onDoubleTapReset: (() -> Void)? = nil
    ) {
        self.minStep = minStep
        self.maxStep = maxStep
        self.currentStep = currentStep
        self.pitch = pitch
        self.isBipolar = isBipolar
        self.tintMode = tintMode
        self.inkColor = inkColor
        self.needleColor = needleColor
        self.coolColor = coolColor
        self.warmColor = warmColor
        self.accessibilityLabelText = accessibilityLabelText
        self.accessibilityValueText = accessibilityValueText
        self.haptics = haptics
        self.onDragStart = onDragStart
        self.onStepChange = onStepChange
        self.onDragEnd = onDragEnd
        self.onDoubleTapReset = onDoubleTapReset
    }

    public var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let midX = width * 0.5
            let currentQ = liveVisualStepFloat ?? currentStep

            ZStack {
                Canvas { ctx, size in
                    let centerY = size.height * 0.5
                    let visibleHalfSteps = Int(ceil(size.width * 0.5 / pitch)) + 2
                    let centerIdx = Int(currentQ.rounded())
                    let startIdx = max(minStep, centerIdx - visibleHalfSteps)
                    let endIdx = min(maxStep, centerIdx + visibleHalfSteps)

                    guard startIdx <= endIdx else { return }
                    for i in startIdx...endIdx {
                        let x = midX + (CGFloat(Double(i) - currentQ)) * pitch
                        guard x >= -4, x <= size.width + 4 else { continue }

                        let isZero = (i == 0)
                        let isTen = (i % 10 == 0)
                        let isFive = (i % 5 == 0)
                        let tickH: CGFloat = isTen ? 18 : (isFive ? 12 : 7)
                        let tickW: CGFloat = isZero ? 1.5 : (isFive ? 1.0 : 0.75)

                        let tickColor: Color
                        if isZero {
                            tickColor = inkColor.opacity(0.90)
                        } else if tintMode == .temperature && i < 0 {
                            tickColor = coolColor.opacity(isFive ? 0.65 : 0.34)
                        } else if tintMode == .temperature && i > 0 {
                            tickColor = warmColor.opacity(isFive ? 0.65 : 0.34)
                        } else {
                            tickColor = inkColor.opacity(isFive ? 0.52 : 0.24)
                        }

                        let rect = CGRect(
                            x: x - tickW * 0.5,
                            y: centerY - tickH * 0.5,
                            width: tickW,
                            height: tickH
                        )
                        ctx.fill(Path(rect), with: .color(tickColor))

                        if isZero {
                            let dot = CGRect(x: x - 2.0, y: centerY + tickH * 0.5 + 3, width: 4, height: 4)
                            ctx.fill(Path(ellipseIn: dot), with: .color(needleColor))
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

                // Fixed center copper needle (2x30, solid, restrained)
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(needleColor)
                    .frame(width: 2, height: 30)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard let onDoubleTapReset, dragStartStepFloat == nil else { return }
                if usesFivePercentMechanicalEngine {
                    _ = FolioHapticsEngine.shared.triggerVernierDirectJump(toPercent: 0)
                } else {
                    haptics.fireImmediate(isZero: true, isMajor: false)
                }
                liveVisualStepFloat = nil
                latchedBoundaryEdge = nil
                onDoubleTapReset()
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        let minS = Double(minStep)
                        let maxS = Double(maxStep)

                        if dragStartStepFloat == nil {
                            let startFloat = currentStep
                            dragStartStepFloat = startFloat
                            isZeroSnapped = isBipolar && abs(startFloat) < 0.001
                            let initialDiscrete = Int(startFloat.rounded())
                            lastEmittedStep = initialDiscrete
                            latchedBoundaryEdge = VernierRulerPolicy.boundaryEdge(
                                rawStep: startFloat,
                                minStep: minStep,
                                maxStep: maxStep
                            )
                            if usesFivePercentMechanicalEngine {
                                FolioHapticsEngine.shared.beginVernierSession(initialPercent: initialDiscrete)
                            } else {
                                haptics.beginDrag(atStep: initialDiscrete)
                            }
                            onDragStart?()
                        }

                        guard let base = dragStartStepFloat else { return }
                        let rawQ = base - Double(value.translation.width / pitch)
                        let clampedQ = min(maxS, max(minS, rawQ))

                        if rawQ < minS || rawQ > maxS {
                            dragStartStepFloat = clampedQ + Double(value.translation.width / pitch)
                        }

                        // Subtle boundary detent when reaching either physical end stop (fires once per contact)
                        if let edge = VernierRulerPolicy.boundaryEdge(rawStep: rawQ, minStep: minStep, maxStep: maxStep) {
                            if latchedBoundaryEdge != edge {
                                latchedBoundaryEdge = edge
                                if !usesFivePercentMechanicalEngine {
                                    FolioHaptics.trigger(.detent)
                                }
                            }
                        } else if rawQ > minS + 0.5 && rawQ < maxS - 0.5 {
                            latchedBoundaryEdge = nil
                        }

                        let effectiveQ: Double
                        if isBipolar {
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
                        let discreteStep = min(maxStep, max(minStep, Int(effectiveQ.rounded())))
                        if discreteStep != lastEmittedStep {
                            lastEmittedStep = discreteStep
                            if usesFivePercentMechanicalEngine {
                                _ = FolioHapticsEngine.shared.stepVernier(percent: discreteStep)
                            } else {
                                haptics.tick(
                                    step: discreteStep,
                                    isZero: discreteStep == 0,
                                    isMajor: discreteStep % 5 == 0
                                )
                            }
                            onStepChange(discreteStep)
                        }
                    }
                    .onEnded { _ in
                        let finalStep = lastEmittedStep ?? min(maxStep, max(minStep, Int(currentStep.rounded())))
                        dragStartStepFloat = nil
                        lastEmittedStep = nil
                        latchedBoundaryEdge = nil
                        if usesFivePercentMechanicalEngine {
                            FolioHapticsEngine.shared.endVernierSession()
                        } else {
                            haptics.endDrag()
                        }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.11)) {
                            liveVisualStepFloat = nil
                        }
                        onDragEnd(finalStep)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(accessibilityLabelText)
            .accessibilityValue(accessibilityValueText)
            .accessibilityAdjustableAction { direction in
                let cur = min(maxStep, max(minStep, Int(currentStep.rounded())))
                let next: Int
                switch direction {
                case .increment:
                    next = min(maxStep, cur + (isBipolar ? 1 : 5))
                case .decrement:
                    next = max(minStep, cur - (isBipolar ? 1 : 5))
                @unknown default:
                    return
                }
                if usesFivePercentMechanicalEngine {
                    _ = FolioHapticsEngine.shared.triggerVernierDirectJump(toPercent: next)
                } else {
                    haptics.fireImmediate(isZero: next == 0, isMajor: next % 5 == 0)
                }
                onStepChange(next)
                onDragEnd(next)
            }
        }
    }

    private var usesFivePercentMechanicalEngine: Bool {
        !isBipolar && minStep == 0 && maxStep == 100
    }
}
#endif
