import SoundcoreKit
import SwiftUI

struct 转录设置表单: View {
    let 转录: 转录控制器
    var 在工作台设置 = false
    var 回车保存 = false
    var 保存完成: (() -> Void)?
    let 关闭: () -> Void
    @State private var 输入 = ""
    @State private var 保存错误: String?
    @FocusState private var 输入聚焦: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 在工作台设置 ? 8 : 10) {
            Text("DeepSeek 转录设置").font(.headline)
            HStack {
                Text("API Key")
                if 转录.已配置密钥 {
                    Text("已配置").font(.caption).foregroundStyle(.secondary)
                }
            }
            if 在工作台设置 {
                密钥输入框
                    .font(.system(size: 12))
                    .modifier(备份输入框样式(已聚焦: 输入聚焦))
            } else {
                密钥输入框.textFieldStyle(.roundedBorder)
            }
            if let 错误 = 保存错误 ?? 转录.密钥状态错误 {
                异常提示(错误)
            } else {
                Text("保存在 macOS 钥匙串").font(.caption).foregroundStyle(.secondary)
            }
            操作栏
        }
        .padding(在工作台设置 ? 0 : 16)
        .frame(width: 320)
        .onExitCommand(perform: 退出操作)
        .onAppear {
            转录.刷新密钥状态()
            DispatchQueue.main.async { 输入聚焦 = true }
        }
        .onDisappear {
            输入 = ""
            保存错误 = nil
        }
    }

    private var 操作栏: some View {
        HStack {
            Spacer()
            if 在工作台设置 {
                Button("取消", action: 取消)
                    .buttonStyle(备份面板按钮样式())
                    .弹窗键盘按钮(执行: 取消)
                    .modifier(设置焦点线())
                Button(保存标题, action: 保存)
                    .buttonStyle(备份面板按钮样式(主要: true))
                    .弹窗键盘按钮(执行: 保存)
                    .modifier(设置焦点线())
                    .keyboardShortcut(回车保存 ? .defaultAction : nil)
                    .disabled(!可保存)
            } else {
                Button("取消", action: 取消).keyboardShortcut(.cancelAction)
                Button(保存标题, action: 保存)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!可保存)
            }
        }
    }

    private var 退出操作: (() -> Void)? { 在工作台设置 ? { 取消() } : nil }

    private var 密钥输入框: some View {
        SecureField(转录.已配置密钥 ? "输入新的 API Key" : "输入 API Key", text: $输入)
            .accessibilityLabel("DeepSeek API Key")
            .focused($输入聚焦)
    }

    private var 保存标题: String { 转录.已配置密钥 ? "保存新密钥" : "保存" }
    private var 可保存: Bool { !输入.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func 取消() {
        输入 = ""
        关闭()
    }

    private func 保存() {
        do {
            try 转录.保存密钥(输入)
            输入 = ""
            (保存完成 ?? 关闭)()
        } catch {
            保存错误 = error.localizedDescription
        }
    }
}

struct 转录设置窗口: View {
    let 转录: 转录控制器
    @Environment(\.dismiss) private var 关闭

    var body: some View {
        转录设置表单(转录: 转录) { 关闭() }
    }
}
