import AppKit
import SwiftUI

// 最小的 App 入口，还没有功能。
// 从命令行直接启动时窗口不会自己到前台，出现后手动激活一次。
@main
struct 应用入口: App {
    var body: some Scene {
        WindowGroup {
            Text("soundcore")
                .onAppear { MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) } }
        }
    }
}
