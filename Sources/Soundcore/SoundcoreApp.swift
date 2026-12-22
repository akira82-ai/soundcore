import AppKit
import SoundcoreKit
import SwiftUI

// App 入口。录音匣和设备验收窗口使用同一个设备控制器。
// 从命令行直接启动时窗口不会自己到前台，出现后手动激活一次。
@main
struct 应用入口: App {
    @NSApplicationDelegateAdaptor(版本更新控制器.self) private var 更新
    @State private var 设备: 设备控制器
    private let 备份: 备份控制器
    private let 录音目录: URL
    private let 整理: 整理控制器
    private let 转录: 转录控制器
    private let 录音匣控制器: 录音匣控制器
    @Environment(\.openWindow) private var 打开窗口

    init() {
        // 日志是排查问题的唯一凭据。目录配不好就没有悄悄继续的道理，带着原因直接崩。
        do { try 日志器.共享.配置(目录: nil) }
        catch { fatalError("日志目录配置失败：\(error)") }
        日志器.共享.取名("App").用户("打开 App")

        // 录音和设备台账放在应用支持目录下
        let 应用目录 = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Soundcore", isDirectory: true)
        let 录音目录 = 应用目录.appendingPathComponent("录音", isDirectory: true)
        let 设备: 设备控制器
        do {
            try 备份控制器.处理上次恢复(应用目录: 应用目录)
            let 录音库 = try 本机录音库(目录: 录音目录)
            self.转录 = try .init(目录: 应用目录.appendingPathComponent("文字稿", isDirectory: true))
            self.整理 = try .init(目录: 应用目录.appendingPathComponent("整理", isDirectory: true))
            self.备份 = .init(录音库: 录音库, 应用目录: 应用目录)
            self.录音匣控制器 = .init(录音库: 录音库)
            设备 = try 设备控制器(蓝牙: 系统蓝牙(), 录音库: 录音库,
                                 台账文件: 应用目录.appendingPathComponent("设备台账.json"),
                                 同步偏好: .standard)
        } catch {
            // 录音库、设备台账打不开就没法工作。和日志一样带着原因直接崩，不拿着旧数据悄悄往下走
            fatalError("录音库或设备台账打不开：\(error)")
        }
        _设备 = State(initialValue: 设备)
        self.录音目录 = 录音目录
        设备.启动()
        备份.启动调度()
    }

    var body: some Scene {
        WindowGroup("录音匣") {
            录音匣(控制器: 录音匣控制器, 设备: 设备, 转录: 转录, 整理: 整理, 备份: 备份)
                .environmentObject(更新)
                .frame(minWidth: 680, minHeight: 520)
                .onAppear {
                    转录.刷新密钥状态()
                    MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) }
                }
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("转录设置…") { 打开窗口(id: "转录设置") }
            }
            CommandGroup(after: .windowArrangement) {
                Button("打开设备验收页") { 打开窗口(id: "设备验收") }
            }
        }
        Settings {
            应用设置(设备: 设备, 转录: 转录).environmentObject(更新)
        }
        Window("转录设置", id: "转录设置") {
            转录设置窗口(转录: 转录)
        }
        .windowResizability(.contentSize)
        Window("设备验收", id: "设备验收") {
            设备页(设备: 设备, 录音目录: 录音目录)
                .frame(minWidth: 680, minHeight: 520)
                .onAppear { MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) } }
        }
    }
}

extension Bundle {
    static let 录音匣资源: Bundle = {
        if let 地址 = main.url(forResource: "Soundcore_Soundcore", withExtension: "bundle"),
           let 资源包 = Bundle(url: 地址) {
            return 资源包
        }
        return .module
    }()
}
