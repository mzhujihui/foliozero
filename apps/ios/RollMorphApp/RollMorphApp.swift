import SwiftUI
import AppIntents
import RollMorphKit

@main
struct RollMorphApp: App {
    var body: some Scene {
        WindowGroup {
            RollMorphRootView()
        }
    }
}

struct RollMorphAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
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
