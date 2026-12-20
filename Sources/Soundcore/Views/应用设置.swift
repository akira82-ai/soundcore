import SoundcoreKit
import SwiftUI

struct 应用设置: View {
    @EnvironmentObject private var 更新: 版本更新控制器
    let 设备: 设备控制器
    let 转录: 转录控制器
    @State private var 更换转录密钥 = false
    @State private var 编辑接口 = false
    @State private var 已配置接口: (地址: String, 模型: String)?
    @State private var 地址 = ""
    @State private var 模型 = ""
    @State private var 密钥 = ""
    @State private var 设置错误: String?
    @FocusState private var 地址聚焦: Bool

    var body: some View {
        Form {
            if 更新.可检查 {
                Toggle("自动检查更新", isOn: Binding(get: { 更新.自动检查 }, set: { 更新.设置自动检查($0) }))
            }
            Toggle("自动同步", isOn: Binding(get: { 设备.自动同步开启 }, set: { 设备.设置自动同步($0) }))
            LabeledContent("DeepSeek 转录") {
                Text(转录.已配置密钥 ? "已配置" : "未配置").foregroundStyle(.secondary)
                Button(转录.已配置密钥 ? "更换密钥" : "配置密钥") { 更换转录密钥.toggle() }
            }
            if 更换转录密钥 {
                转录设置表单(转录: 转录) { 更换转录密钥 = false }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            LabeledContent("文本生成") {
                Text(已配置接口 == nil ? "沿用 DeepSeek" : "自定义接口").foregroundStyle(.secondary)
                Button(已配置接口 == nil ? "配置接口" : "编辑接口") {
                    if 编辑接口 {
                        结束编辑()
                    } else {
                        地址 = 已配置接口?.地址 ?? ""
                        模型 = 已配置接口?.模型 ?? ""
                        编辑接口 = true
                    }
                }
            }
            if 编辑接口 {
                TextField("接口地址", text: $地址, prompt: Text("https://example.com/v1"))
                    .focused($地址聚焦)
                    .onAppear { 地址聚焦 = true }
                TextField("模型名称", text: $模型)
                SecureField("API 密钥", text: $密钥)
                HStack {
                    if 已配置接口 != nil {
                        Button("恢复 DeepSeek") {
                            变更配置 { try 文本接口设置.恢复DeepSeek() }
                        }
                    }
                    Spacer()
                    Button("取消") { 结束编辑() }
                    Button("保存") {
                        变更配置 { try 文本接口设置.保存(地址: 地址, 模型: 模型, 密钥: 密钥) }
                    }
                    .disabled([地址, 模型, 密钥].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }
            if let 设置错误 {
                异常提示(设置错误)
            }
        }
        .formStyle(.grouped)
        .frame(width: 490)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            转录.刷新密钥状态()
            读取配置()
        }
        .onDisappear { 结束编辑() }
    }

    private func 读取配置() {
        do {
            已配置接口 = try 文本接口设置.当前自定义配置()
        } catch {
            设置错误 = "无法读取文本接口配置：\(error.localizedDescription)"
        }
    }

    private func 变更配置(_ 操作: () throws -> Void) {
        do {
            try 操作()
            结束编辑()
            读取配置()
        } catch {
            设置错误 = error.localizedDescription
        }
    }

    private func 结束编辑() {
        编辑接口 = false
        密钥 = ""
        设置错误 = nil
    }
}
