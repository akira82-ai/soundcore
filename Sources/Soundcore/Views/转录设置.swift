import SoundcoreKit
import SwiftUI

struct 转录设置表单: View {
    let 转录: 转录控制器
    let 关闭: () -> Void
    @State private var 输入 = ""
    @State private var 保存错误: String?
    @FocusState private var 输入聚焦: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DeepSeek 转录设置").font(.headline)
            HStack {
                Text("API Key")
                if 转录.已配置密钥 {
                    Text("已配置").font(.caption).foregroundStyle(.secondary)
                }
            }
            SecureField(转录.已配置密钥 ? "输入新的 API Key" : "输入 API Key", text: $输入)
                .accessibilityLabel("DeepSeek API Key")
                .textFieldStyle(.roundedBorder)
                .focused($输入聚焦)
            if let 错误 = 保存错误 ?? 转录.密钥状态错误 {
                异常提示(错误)
            } else {
                Text("保存在 macOS 钥匙串").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") {
                    输入 = ""
                    关闭()
                }.keyboardShortcut(.cancelAction)
                Button(转录.已配置密钥 ? "保存新密钥" : "保存") {
                    do {
                        try 转录.保存密钥(输入)
                        输入 = ""
                        关闭()
                    } catch {
                        保存错误 = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(输入.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            转录.刷新密钥状态()
            输入聚焦 = true
        }
        .onDisappear {
            输入 = ""
            保存错误 = nil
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
