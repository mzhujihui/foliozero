import Foundation

#if canImport(UIKit)
import UIKit
#endif

/// Recoverable interruption thrown when a heavy GPU-backed export is attempted or continues after
/// the app leaves foreground-active state, preventing iOS `gpus_ReturnNotPermittedKillClient` termination.
public enum FolioBackgroundGPUError: LocalizedError, Equatable, Sendable {
    case backgroundInterrupted(String)

    public var errorDescription: String? {
        switch self {
        case .backgroundInterrupted(let stage):
            return "应用切到后台时已暂停「\(stage)」的显卡渲染以防闪退，回到前台点击重试即可继续。"
        }
    }
}

/// Process-wide Metal / CoreImage GPU background gate shared across all renderers and exporters in `FolioZeroKit`.
public final class FolioGPUBackgroundGate: @unchecked Sendable {
    public static let shared = FolioGPUBackgroundGate()

    private let lock = NSLock()
    private var _isBackgrounded: Bool = false
    private var _testingBackgroundOverride: Bool? = nil
    private var _metalSubmissionCount: Int = 0

    private init() {
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.setBackgrounded(true)
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.setBackgrounded(true)
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.setBackgrounded(false)
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.setBackgrounded(false)
        }
        #endif
    }

    public var isBackgrounded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _testingBackgroundOverride ?? _isBackgrounded
    }

    /// True ONLY when foreground-active and safe to submit Metal GPU command buffers.
    public var canSubmitMetalWork: Bool {
        !isBackgrounded
    }

    public func setBackgrounded(_ value: Bool) {
        lock.lock()
        _isBackgrounded = value
        lock.unlock()
    }

    public func setSceneActive(_ isActive: Bool) {
        setBackgrounded(!isActive)
    }

    /// Injects a deterministic background state for headless unit tests. Pass `nil` to clear override.
    public func simulateBackgroundStateForTesting(_ backgrounded: Bool?) {
        lock.lock()
        _testingBackgroundOverride = backgrounded
        lock.unlock()
    }

    public func recordMetalSubmission() {
        lock.lock()
        _metalSubmissionCount &+= 1
        lock.unlock()
    }

    public var metalSubmissionCountForTesting: Int {
        lock.lock()
        defer { lock.unlock() }
        return _metalSubmissionCount
    }

    public func resetTestingCounters() {
        lock.lock()
        _metalSubmissionCount = 0
        lock.unlock()
    }

    private var testingBackgroundOverride: Bool? {
        lock.lock()
        defer { lock.unlock() }
        return _testingBackgroundOverride
    }

    public func syncFromMainActor() async -> Bool {
        if let override = testingBackgroundOverride {
            return override
        }
        #if canImport(UIKit)
        let bg = await MainActor.run {
            UIApplication.shared.applicationState == .background
        }
        setBackgrounded(bg)
        return bg
        #else
        return isBackgrounded
        #endif
    }

    public func requireForegroundForMetalExport(stage: String) throws {
        if !canSubmitMetalWork {
            throw FolioBackgroundGPUError.backgroundInterrupted(stage)
        }
    }
}

public extension Notification.Name {
    /// Cross-platform memory-pressure notification observed alongside `UIApplication.didReceiveMemoryWarningNotification`
    /// so cache eviction pipelines are identically verifiable in headless `swift test` and on real iOS hardware.
    static let folioZeroMemoryWarning = Notification.Name("dev.foliozero.memoryWarning")
}

/// Dispatches memory pressure notifications across iOS (`UIApplication.didReceiveMemoryWarningNotification`)
/// and cross-platform SwiftPM tests (`.folioZeroMemoryWarning`).
public enum FolioMemoryPressureCenter {
    public static func postMemoryWarning() {
        #if canImport(UIKit)
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        #else
        NotificationCenter.default.post(name: .folioZeroMemoryWarning, object: nil)
        #endif
    }
}
