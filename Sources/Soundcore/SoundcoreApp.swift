import AppKit
import SoundcoreKit
import SwiftUI

// 最小的 App 入口，还没有功能。
// 从命令行直接启动时窗口不会自己到前台，出现后手动激活一次。
@main
struct 应用入口: App {
    init() {
        // 日志是排查问题的唯一凭据。目录配不好就没有悄悄继续的道理，带着原因直接崩。
        do { try 日志器.共享.配置(目录: nil) }
        catch { fatalError("日志目录配置失败：\(error)") }
        日志器.共享.取名("App").用户("打开 App")
    }

    var body: some Scene {
        WindowGroup {
            Text("soundcore")
                .onAppear { MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) } }
        }
    }
}
