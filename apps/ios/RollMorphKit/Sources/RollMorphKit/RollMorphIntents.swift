import Foundation
import AppIntents

public enum RollMorphLaunchMode: String, AppEnum, CaseIterable, Sendable {
    case compareHotels = "compare_hotels"
    case cullBurstPhotos = "cull_burst_photos"
    case privacyXRay = "privacy_xray"

    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "RollMorph 场景")
    }

    public static var caseDisplayRepresentations: [RollMorphLaunchMode: DisplayRepresentation] {
        [
            .compareHotels: DisplayRepresentation(title: "截屏比价决策台"),
            .cullBurstPhotos: DisplayRepresentation(title: "连拍废片淘汰"),
            .privacyXRay: DisplayRepresentation(title: "隐私 X 光核验")
        ]
    }
}

public extension Notification.Name {
    static let rollMorphOpenModeRequested = Notification.Name("dev.rollmorph.openModeRequested")
}

/// AppIntent：支持绑定 iPhone 操作按钮、控制中心或快捷指令，一键拉起前台 RollMorph 主界面。
public struct OpenRollMorphIntent: AppIntent {
    public static var title: LocalizedStringResource = "打开 RollMorph 决策台"
    public static var description = IntentDescription(
        "一键拉起 RollMorph 前台原生决策台，0 字节原图出手机。"
    )
    public static var openAppWhenRun: Bool = true

    @Parameter(title: "直达场景", default: .compareHotels)
    public var mode: RollMorphLaunchMode

    public init() {
        self.mode = .compareHotels
    }

    public init(mode: RollMorphLaunchMode) {
        self.mode = mode
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        NotificationCenter.default.post(
            name: .rollMorphOpenModeRequested,
            object: nil,
            userInfo: ["mode": mode.rawValue]
        )
        return .result(dialog: "已打开 RollMorph：\(modeLabel(mode))")
    }

    private func modeLabel(_ mode: RollMorphLaunchMode) -> String {
        switch mode {
        case .compareHotels: return "截屏比价决策台"
        case .cullBurstPhotos: return "连拍废片淘汰"
        case .privacyXRay: return "隐私 X 光核验"
        }
    }
}

public struct RollMorphShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenRollMorphIntent(),
            phrases: [
                "用 \(.applicationName) 对比截图",
                "打开 \(.applicationName) 决策台",
                "用 \(.applicationName) 筛连拍"
            ],
            shortTitle: "打开 RollMorph",
            systemImageName: "sparkles.rectangle.stack"
        )
    }
}
