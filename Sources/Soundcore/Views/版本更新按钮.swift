import SwiftUI

struct 版本更新按钮: View {
    @EnvironmentObject private var 更新: 版本更新控制器
    var 在设置中 = false

    var body: some View {
        if let 版本号 = 更新.版本号, 在设置中 {
            Button(action: 更新.执行当前操作) {
                Text(标题(版本号))
                    .overlay(alignment: .bottom) { 下载进度.padding(.top, 9) }
            }
            .buttonStyle(备份面板按钮样式())
            .弹窗键盘按钮(执行: 更新.执行当前操作)
            .modifier(设置焦点线())
            .disabled(!更新.可检查 || 正在处理)
            .help(提示(版本号))
            .accessibilityLabel(提示(版本号))
        } else if let 版本号 = 更新.版本号 {
            Button(action: 更新.执行当前操作) {
                Text(标题(版本号))
                    .lineLimit(1)
                    .monospacedDigit()
                    .font(.system(size: 11))
                    .foregroundStyle(文字色)
                    .padding(.horizontal, 4)
                    .frame(width: 更新.可检查 ? 94 : nil, height: 27, alignment: .leading)
                    .overlay(alignment: .bottom) {
                        下载进度.padding(.horizontal, 4).offset(y: 2)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!更新.可检查 || 正在处理)
            .help(提示(版本号))
            .accessibilityLabel(提示(版本号))
        }
    }

    @ViewBuilder private var 下载进度: some View {
        if 更新.当前状态 == .下载中 {
            Group {
                if let 百分比 = 更新.下载百分比 {
                    ProgressView(value: Double(百分比), total: 100)
                        .accessibilityLabel("下载进度")
                } else {
                    ProgressView().progressViewStyle(.linear)
                        .accessibilityLabel("正在下载")
                }
            }
            .controlSize(.small)
        }
    }

    private var 文字色: Color {
        switch 更新.当前状态 {
        case .发现新版, .下载中, .待安装: .accentColor
        case .失败: .red
        default: .secondary
        }
    }

    private var 正在处理: Bool {
        switch 更新.当前状态 {
        case .检查中, .下载中, .校验中, .安装中: true
        default: false
        }
    }

    private func 标题(_ 版本号: String) -> String {
        switch 更新.当前状态 {
        case .当前版本: 在设置中 ? "检查更新" : "v\(版本号)"
        case .检查中: 在设置中 ? "检查更新" : "检查中…"
        case .已是最新版: 在设置中 ? "检查更新" : "已是最新版"
        case .发现新版(let 新版): 在设置中 ? "下载 v\(新版)" : "新版 v\(新版)"
        case .下载中: 更新.下载百分比.map { "下载中 \($0)%" } ?? "下载中…"
        case .校验中: "正在校验…"
        case .待安装: "安装并重启"
        case .安装中: "安装中…"
        case .失败: "失败 · 重试"
        }
    }

    private func 提示(_ 版本号: String) -> String {
        if !更新.可检查 { return "当前版本 v\(版本号)，未配置更新源" }
        switch 更新.当前状态 {
        case .当前版本: return "检查更新，当前版本 v\(版本号)"
        case .已是最新版 where 在设置中: return "检查更新，已是最新版"
        case .发现新版(let 新版): return "下载新版 v\(新版)"
        case .失败(let 原因): return "\(原因) 点击重试。"
        default: return 标题(版本号)
        }
    }
}
