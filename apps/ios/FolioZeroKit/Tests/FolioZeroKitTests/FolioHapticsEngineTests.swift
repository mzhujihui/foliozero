import XCTest
@testable import FolioZeroKit

final class FolioHapticsEngineTests: XCTestCase {

    // MARK: - 5% Mechanical Step Discretization

    func testVernierQuantizerFiresOnlyOnFivePercentSteps() {
        var q = FolioVernierTickQuantizer(minIntervalSeconds: 0.025)
        q.beginSession(initialPercent: 0)

        var emitted: [(Int, FolioHapticSignal)] = []
        var t: TimeInterval = 1.0
        for pct in 1...25 {
            t += 0.05
            if let sig = q.evaluate(percent: pct, timestamp: t) {
                emitted.append((pct, sig))
            }
        }

        XCTAssertEqual(emitted.map(\.0), [5, 10, 15, 20, 25])
        XCTAssertTrue(emitted.allSatisfy { $0.1 == .vernierMinorTick })
    }

    // MARK: - 0% / 50% / 100% Anchor Detent Promotion

    func testVernierQuantizerPromotesAnchorsZeroFiftyAndHundred() {
        var q = FolioVernierTickQuantizer(minIntervalSeconds: 0.025)
        q.beginSession(initialPercent: 45)

        // Move up into 50% anchor
        XCTAssertNil(q.evaluate(percent: 48, timestamp: 1.05))
        XCTAssertEqual(q.evaluate(percent: 50, timestamp: 1.10), .vernierAnchorDetent)

        // Move up into 100% anchor
        XCTAssertEqual(q.evaluate(percent: 95, timestamp: 1.20), .vernierMinorTick)
        XCTAssertNil(q.evaluate(percent: 99, timestamp: 1.25))
        XCTAssertEqual(q.evaluate(percent: 100, timestamp: 1.30), .vernierAnchorDetent)

        // Move back down to 50% anchor symmetrically
        XCTAssertEqual(q.evaluate(percent: 55, timestamp: 1.40), .vernierMinorTick)
        XCTAssertNil(q.evaluate(percent: 51, timestamp: 1.45))
        XCTAssertEqual(q.evaluate(percent: 50, timestamp: 1.50), .vernierAnchorDetent)

        // Move down into 0% anchor
        XCTAssertEqual(q.evaluate(percent: 5, timestamp: 1.60), .vernierMinorTick)
        XCTAssertNil(q.evaluate(percent: 1, timestamp: 1.65))
        XCTAssertEqual(q.evaluate(percent: 0, timestamp: 1.70), .vernierAnchorDetent)
    }

    // MARK: - Debounce & Anti-Chatter Hysteresis

    func testVernierQuantizerDebouncesRapidMinorTicksButPreservesAnchors() {
        var q = FolioVernierTickQuantizer(minIntervalSeconds: 0.030)
        q.beginSession(initialPercent: 30)

        // First crossing at t=1.00 fires
        XCTAssertEqual(q.evaluate(percent: 35, timestamp: 1.000), .vernierMinorTick)
        // Rapid crossing 10ms later is suppressed
        XCTAssertNil(q.evaluate(percent: 40, timestamp: 1.010))
        // Still within 30ms window -> suppressed
        XCTAssertNil(q.evaluate(percent: 45, timestamp: 1.020))
        // Crossing 50% anchor even within 25ms still fires anchor detent!
        XCTAssertEqual(q.evaluate(percent: 50, timestamp: 1.025), .vernierAnchorDetent)
        // After debounce interval expires, next minor tick fires normally
        XCTAssertEqual(q.evaluate(percent: 55, timestamp: 1.060), .vernierMinorTick)
    }

    func testVernierQuantizerPreventsSameBoundaryChatter() {
        var q = FolioVernierTickQuantizer(minIntervalSeconds: 0.025)
        q.beginSession(initialPercent: 72)

        XCTAssertEqual(q.evaluate(percent: 75, timestamp: 1.0), .vernierMinorTick)
        // Micro-jitter across 74 <-> 75 must not chatter repeatedly
        XCTAssertNil(q.evaluate(percent: 74, timestamp: 1.1))
        XCTAssertNil(q.evaluate(percent: 75, timestamp: 1.2))
        XCTAssertNil(q.evaluate(percent: 74, timestamp: 1.3))
        // Moving to a distinct 5% boundary re-arms and fires
        XCTAssertEqual(q.evaluate(percent: 70, timestamp: 1.4), .vernierMinorTick)
        XCTAssertEqual(q.evaluate(percent: 75, timestamp: 1.5), .vernierMinorTick)
    }

    // MARK: - Low Power / Reduce Motion Graceful Degradation & Engine Signals

    @MainActor
    func testEngineGracefullySuppressesMinorTicksInLowPowerOrReduceMotion() {
        var recorded: [FolioHapticSignal] = []
        let engine = FolioHapticsEngine(
            environmentProvider: {
                FolioHapticsEnvironment(isLowPowerMode: true, isReduceMotionEnabled: false)
            },
            signalSink: { recorded.append($0) }
        )

        engine.beginVernierSession(initialPercent: 40)
        XCTAssertNil(engine.stepVernier(percent: 45, timestamp: 2.0))
        XCTAssertEqual(engine.stepVernier(percent: 50, timestamp: 2.1), .vernierAnchorDetent)
        XCTAssertNil(engine.stepVernier(percent: 55, timestamp: 2.2))
        XCTAssertEqual(engine.stepVernier(percent: 100, timestamp: 2.3), .vernierAnchorDetent)
        engine.endVernierSession()

        XCTAssertEqual(recorded, [.vernierAnchorDetent, .vernierAnchorDetent])
    }

    @MainActor
    func testEngineDispatchesEditionModeFlipDepthCoverAndExportSignals() {
        var recorded: [FolioHapticSignal] = []
        let engine = FolioHapticsEngine(
            environmentProvider: { FolioHapticsEnvironment(isLowPowerMode: false, isReduceMotionEnabled: false) },
            signalSink: { recorded.append($0) }
        )

        engine.triggerEditionSwitch()
        engine.triggerPublishModeSwitch()
        engine.triggerPageFlip()
        XCTAssertTrue(engine.triggerDepthCoverConfirmed(signature: "proj_1|cover_hero|person"))
        // Same depth cover signature must deduplicate
        XCTAssertFalse(engine.triggerDepthCoverConfirmed(signature: "proj_1|cover_hero|person"))
        // Different cover signature fires again
        XCTAssertTrue(engine.triggerDepthCoverConfirmed(signature: "proj_1|cover_other|subject"))
        engine.triggerExportSuccess()
        engine.triggerError()

        XCTAssertEqual(recorded, [
            .editionSwitch,
            .publishModeSwitch,
            .pageFlip,
            .depthCoverLock,
            .depthCoverLock,
            .exportSuccess,
            .error,
        ])
    }

    func testVernierQuantizerHandlesBackwardClockAdjustmentGracefully() {
        var q = FolioVernierTickQuantizer(minIntervalSeconds: 0.030)
        q.beginSession(initialPercent: 20)

        XCTAssertEqual(q.evaluate(percent: 25, timestamp: 100.0), .vernierMinorTick)
        // Simulated NTP/system clock backward jump must not wedge debounce
        XCTAssertEqual(q.evaluate(percent: 30, timestamp: 95.0), .vernierMinorTick)
    }

    func testHapticsEngineAndMockupRendererIntroduceZeroRequiredReasonAPIs() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = packageRoot.appendingPathComponent("Sources/FolioZeroKit", isDirectory: true)
        let inspectedFiles = [
            "FolioHapticsEngine.swift",
            "FolioEditorialMockupRenderer.swift",
        ]
        // Forbidden Apple Required Reason API symbols (ITMS-91053 guard)
        let forbiddenSymbols = [
            "systemUptime",
            "mach_absolute_time",
            "CACurrentMediaTime",
            "UserDefaults",
            "volumeAvailableCapacity",
            "systemFileNumber",
            "activeInputModes",
        ]
        for fileName in inspectedFiles {
            let url = sourcesDir.appendingPathComponent(fileName)
            let contents = try String(contentsOf: url, encoding: .utf8)
            for symbol in forbiddenSymbols {
                XCTAssertFalse(
                    contents.contains(symbol),
                    "\(fileName) must not introduce Required Reason API symbol '\(symbol)'"
                )
            }
        }
    }
}
