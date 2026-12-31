import Foundation

#if canImport(UIKit)
import UIKit
#endif

/// Semantic tactile events emitted by `FolioHapticsEngine` (platform-independent for deterministic unit testing).
public enum FolioHapticSignal: String, Equatable, Sendable {
    /// Crisp mechanical detent every 5% step along the film concentration Vernier scale.
    case vernierMinorTick
    /// Slightly heavier anchor detent (`.medium`) at 0%, 50%, and 100% calibration stops.
    case vernierAnchorDetent
    /// Subtle mechanical snap when switching across the 4 proprietary FolioZero editions.
    case editionSwitch
    /// Crisp selection tick when switching publish modes (Poster / Multi-Page / Grid / Long-Form).
    case publishModeSwitch
    /// Soft paper-turn tactile beat on each page advance in full-screen seamless flip preview.
    case pageFlip
    /// Restrained confirmation beat when a 2.5D foreground subject depth cover locks in.
    case depthCoverLock
    /// Satisfying completion haptic when an export or Photos save genuinely succeeds.
    case exportSuccess
    /// Error notification feedback on failure or blocked action.
    case error
}

/// Pure, platform-independent 5% Vernier scale quantizer with 0/50/100 anchor promotion,
/// hysteresis anti-chatter on the same tick boundary, and high-frequency drag debouncing.
public struct FolioVernierTickQuantizer: Equatable, Sendable {
    public static let defaultStepPercent: Int = 5
    public static let defaultAnchors: Set<Int> = [0, 50, 100]
    public static let defaultMinIntervalSeconds: TimeInterval = 0.028

    public let stepPercent: Int
    public let anchorValues: Set<Int>
    public let minIntervalSeconds: TimeInterval

    public private(set) var lastPercent: Int?
    public private(set) var lastFiredTick: Int?
    public private(set) var lastFireTimestamp: TimeInterval?

    public init(
        stepPercent: Int = defaultStepPercent,
        anchorValues: Set<Int> = defaultAnchors,
        minIntervalSeconds: TimeInterval = defaultMinIntervalSeconds
    ) {
        self.stepPercent = max(1, stepPercent)
        self.anchorValues = anchorValues
        self.minIntervalSeconds = max(0, minIntervalSeconds)
    }

    /// Initializes a drag session at `initialPercent` without firing a spurious tick on finger-down.
    public mutating func beginSession(initialPercent: Int) {
        let clamped = min(100, max(0, initialPercent))
        lastPercent = clamped
        lastFiredTick = (clamped % stepPercent == 0) ? clamped : nil
        lastFireTimestamp = nil
    }

    /// Ends the current drag session and clears transient hysteresis state.
    public mutating func endSession() {
        lastPercent = nil
        lastFiredTick = nil
        lastFireTimestamp = nil
    }

    /// Evaluates a percentage update along `0...100` and returns the semantic haptic signal (if any).
    /// - Parameters:
    ///   - percent: Current film concentration (`0...100`).
    ///   - timestamp: Monotonic timestamp in seconds for deterministic debounce testing.
    ///   - suppressMinorTicks: When `true` (e.g. Low Power Mode or Reduce Motion), suppresses rapid minor ticks
    ///     while preserving 0/50/100 anchor calibration stops.
    public mutating func evaluate(
        percent: Int,
        timestamp: TimeInterval,
        suppressMinorTicks: Bool = false
    ) -> FolioHapticSignal? {
        let clamped = min(100, max(0, percent))
        guard let previous = lastPercent else {
            lastPercent = clamped
            lastFiredTick = (clamped % stepPercent == 0) ? clamped : nil
            return nil
        }
        guard clamped != previous else {
            return nil
        }
        lastPercent = clamped

        let crossed = crossedTicks(from: previous, to: clamped)
        guard !crossed.isEmpty else {
            return nil
        }

        // Priority 1: Anchor stops (0% / 50% / 100%) always promote to `.vernierAnchorDetent`
        // and bypass minor-tick rate limiting so key calibration points never get dropped.
        if let anchor = crossed.last(where: { anchorValues.contains($0) }) {
            guard anchor != lastFiredTick else { return nil }
            lastFiredTick = anchor
            lastFireTimestamp = timestamp
            return .vernierAnchorDetent
        }

        // Priority 2: Standard 5% mechanical tick with same-tick hysteresis and rapid-flick debounce.
        guard !suppressMinorTicks, let latestTick = crossed.last else {
            return nil
        }
        guard latestTick != lastFiredTick else {
            return nil
        }
        if let lastTime = lastFireTimestamp, timestamp >= lastTime, (timestamp - lastTime) < minIntervalSeconds {
            return nil
        }
        lastFiredTick = latestTick
        lastFireTimestamp = timestamp
        return .vernierMinorTick
    }

    /// Computes an immediate discrete signal for direct jumps (e.g. double-tap reset or VoiceOver step).
    public static func signalForDirectTarget(
        percent: Int,
        anchorValues: Set<Int> = defaultAnchors
    ) -> FolioHapticSignal {
        let clamped = min(100, max(0, percent))
        return anchorValues.contains(clamped) ? .vernierAnchorDetent : .vernierMinorTick
    }

    private func crossedTicks(from previous: Int, to current: Int) -> [Int] {
        guard previous != current else { return [] }
        if current > previous {
            var result: [Int] = []
            let firstMultiple = ((previous / stepPercent) + 1) * stepPercent
            if firstMultiple <= current {
                var tick = firstMultiple
                while tick <= current {
                    result.append(tick)
                    tick += stepPercent
                }
            }
            return result
        } else {
            var result: [Int] = []
            let firstMultiple = ((previous - 1) / stepPercent) * stepPercent
            if firstMultiple >= current {
                var tick = firstMultiple
                while tick >= current {
                    result.append(tick)
                    tick -= stepPercent
                }
            }
            return result
        }
    }
}

/// Environment hints used by `FolioHapticsEngine` to degrade gracefully under Low Power Mode or Reduce Motion.
public struct FolioHapticsEnvironment: Equatable, Sendable {
    public let isLowPowerMode: Bool
    public let isReduceMotionEnabled: Bool

    public init(isLowPowerMode: Bool = false, isReduceMotionEnabled: Bool = false) {
        self.isLowPowerMode = isLowPowerMode
        self.isReduceMotionEnabled = isReduceMotionEnabled
    }

    public var shouldSuppressHighFrequencyMinorTicks: Bool {
        isLowPowerMode || isReduceMotionEnabled
    }

    @MainActor
    public static func currentSystem() -> FolioHapticsEnvironment {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        #if canImport(UIKit)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        #else
        let reduceMotion = false
        #endif
        return FolioHapticsEnvironment(
            isLowPowerMode: lowPower,
            isReduceMotionEnabled: reduceMotion
        )
    }
}

/// Native, lightweight, zero-permission precision rangefinder-inspired mechanical dial haptics engine.
/// Built purely on `UIImpactFeedbackGenerator`, `UISelectionFeedbackGenerator`, and `UINotificationFeedbackGenerator`,
/// with deterministic state machines and test-injectable sinks.
@MainActor
public final class FolioHapticsEngine {
    public static let shared = FolioHapticsEngine()

    public private(set) var vernierQuantizer: FolioVernierTickQuantizer
    private var lastDepthCoverSignature: String?
    private let environmentProvider: () -> FolioHapticsEnvironment
    private let clockProvider: () -> TimeInterval
    private let signalSink: ((FolioHapticSignal) -> Void)?

    #if canImport(UIKit)
    private lazy var lightImpact = UIImpactFeedbackGenerator(style: .light)
    private lazy var mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private lazy var rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private lazy var softImpact = UIImpactFeedbackGenerator(style: .soft)
    private lazy var selectionGenerator = UISelectionFeedbackGenerator()
    private lazy var notificationGenerator = UINotificationFeedbackGenerator()
    #endif

    public init(
        quantizer: FolioVernierTickQuantizer = FolioVernierTickQuantizer(),
        environmentProvider: (() -> FolioHapticsEnvironment)? = nil,
        clockProvider: (() -> TimeInterval)? = nil,
        signalSink: ((FolioHapticSignal) -> Void)? = nil
    ) {
        self.vernierQuantizer = quantizer
        self.environmentProvider = environmentProvider ?? { FolioHapticsEnvironment.currentSystem() }
        self.clockProvider = clockProvider ?? { Date().timeIntervalSinceReferenceDate }
        self.signalSink = signalSink
    }

    /// Pre-warms native feedback generators before an active drag gesture to eliminate first-tick latency.
    public func prepareForDialInteraction() {
        #if canImport(UIKit)
        guard !environmentProvider().isLowPowerMode else { return }
        lightImpact.prepare()
        mediumImpact.prepare()
        #endif
    }

    /// Starts a film concentration Vernier drag session at `initialPercent`.
    public func beginVernierSession(initialPercent: Int) {
        vernierQuantizer.beginSession(initialPercent: initialPercent)
        prepareForDialInteraction()
    }

    /// Processes a continuous Vernier concentration update (`0...100`), firing crisp 5% clicks
    /// and `.medium` calibration detents at `0% / 50% / 100%`.
    @discardableResult
    public func stepVernier(percent: Int, timestamp: TimeInterval? = nil) -> FolioHapticSignal? {
        let env = environmentProvider()
        let now = timestamp ?? clockProvider()
        guard let signal = vernierQuantizer.evaluate(
            percent: percent,
            timestamp: now,
            suppressMinorTicks: env.shouldSuppressHighFrequencyMinorTicks
        ) else {
            return nil
        }
        emit(signal)
        return signal
    }

    /// Fires an immediate Vernier detent for discrete actions such as double-tap reset or VoiceOver step.
    @discardableResult
    public func triggerVernierDirectJump(toPercent percent: Int) -> FolioHapticSignal {
        let signal = FolioVernierTickQuantizer.signalForDirectTarget(
            percent: percent,
            anchorValues: vernierQuantizer.anchorValues
        )
        vernierQuantizer.beginSession(initialPercent: percent)
        emit(signal)
        return signal
    }

    /// Ends the active Vernier drag session.
    public func endVernierSession() {
        vernierQuantizer.endSession()
    }

    /// Subtle mechanical snap when switching between the 4 FolioZero editions.
    public func triggerEditionSwitch() {
        emit(.editionSwitch)
    }

    /// Crisp selection feedback when switching publish modes.
    public func triggerPublishModeSwitch() {
        emit(.publishModeSwitch)
    }

    /// Soft physical page-turn beat on every page advance during seamless flip preview.
    public func triggerPageFlip() {
        emit(.pageFlip)
    }

    /// Confirms when a 2.5D foreground subject depth cover locks onto the stage (deduplicated per cover signature).
    @discardableResult
    public func triggerDepthCoverConfirmed(signature: String) -> Bool {
        let normalized = signature.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized != lastDepthCoverSignature else {
            return false
        }
        lastDepthCoverSignature = normalized
        emit(.depthCoverLock)
        return true
    }

    /// Resets the deduplicated 2.5D cover signature (e.g. when switching projects).
    public func resetDepthCoverLockTracking() {
        lastDepthCoverSignature = nil
    }

    /// Satisfying completion feedback on confirmed save or export success.
    public func triggerExportSuccess() {
        emit(.exportSuccess)
    }

    /// Error notification feedback on export failure or blocked action.
    public func triggerError() {
        emit(.error)
    }

    private func emit(_ signal: FolioHapticSignal) {
        if let signalSink {
            signalSink(signal)
            return
        }
        dispatchNativeFeedback(signal)
    }

    private func dispatchNativeFeedback(_ signal: FolioHapticSignal) {
        #if canImport(UIKit)
        let env = environmentProvider()
        switch signal {
        case .vernierMinorTick:
            guard !env.shouldSuppressHighFrequencyMinorTicks else { return }
            lightImpact.impactOccurred(intensity: 0.56)
            lightImpact.prepare()
        case .vernierAnchorDetent:
            mediumImpact.impactOccurred(intensity: env.isLowPowerMode ? 0.65 : 0.86)
            mediumImpact.prepare()
        case .editionSwitch:
            lightImpact.impactOccurred(intensity: 0.72)
        case .publishModeSwitch:
            selectionGenerator.selectionChanged()
        case .pageFlip:
            guard !env.isLowPowerMode else { return }
            lightImpact.impactOccurred(intensity: 0.62)
        case .depthCoverLock:
            softImpact.impactOccurred(intensity: 0.76)
        case .exportSuccess:
            if env.isLowPowerMode || env.isReduceMotionEnabled {
                notificationGenerator.notificationOccurred(.success)
            } else {
                rigidImpact.prepare()
                rigidImpact.impactOccurred(intensity: 0.78)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 75_000_000)
                    self?.softImpact.impactOccurred(intensity: 0.42)
                }
            }
        case .error:
            notificationGenerator.notificationOccurred(.error)
        }
        #else
        _ = signal
        #endif
    }
}
