import SoundcoreKit
import SwiftUI

struct 应用设置: View {
    static let 转录密钥位置 = "DeepSeek 转录密钥"
    @EnvironmentObject private var 更新: 版本更新控制器
    let 设备: 设备控制器
    let 转录: 转录控制器
    var 备份选项: 本地备份设置?
    @State private var 更换转录密钥 = false
    @State private var 编辑接口 = false
    @State private var 已配置接口: (地址: String, 模型: String)?
    @State private var 地址 = ""
    @State private var 模型 = ""
    @State private var 密钥 = ""
    @State private var 设置错误: String?
    @FocusState private var 地址聚焦: Bool
    var 恢复中 = false
    var 保存转录密钥: (() -> Void)?
    var 取消转录密钥: (() -> Void)?
    var 滚动至表单: ((String) -> Void)?

    private static let 文本接口位置 = "文本生成接口"

    private var 在工作台: Bool { 备份选项 != nil }

    var body: some View {
        Group {
            if let 备份选项 {
                VStack(alignment: .leading, spacing: 12) {
                    设置分区("版本与更新", 首个: true) {
                        if let 版本号 = 更新.版本号 {
                            设置行("当前版本") {
                                Text("v\(版本号)").monospacedDigit()
                                if let 提示 = 检查更新提示 {
                                    Text(提示)
                                        .font(.system(size: 11))
                                        .foregroundStyle(设置配色.次要文字)
                                }
                                Spacer(minLength: 0)
                                if 更新.可检查 {
                                    版本更新按钮(在设置中: true)
                                } else if case .失败 = 更新.当前状态 {
                                    Text("更新不可用").foregroundStyle(设置配色.警示文字)
                                } else {
                                    Text("未配置更新源").foregroundStyle(设置配色.次要文字)
                                }
                            }
                            if case .失败(let 原因) = 更新.当前状态 {
                                Text(原因)
                                    .font(.system(size: 11))
                                    .foregroundStyle(设置配色.警示文字)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 114)
                            }
                        }
                        版本与同步选项
                    }
                    .disabled(恢复中)
                    设置分区("本地备份") { 备份选项 }
                    设置分区("DeepSeek") { 文本服务选项 }
                        .disabled(恢复中)
                }
            } else {
                Form {
                    版本与同步选项
                    文本服务选项
                }
                .formStyle(.grouped)
                .frame(width: 490)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            转录.刷新密钥状态()
            读取配置()
        }
        .onDisappear { 结束编辑() }
    }

    private var 检查更新提示: String? {
        switch 更新.当前状态 {
        case .检查中: "正在检查更新…"
        case .已是最新版: "已是最新版"
        default: nil
        }
    }

    private func 设置分区<内容: View>(_ 标题: String, 首个: Bool = false, @ViewBuilder 内容视图: () -> 内容) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !首个 { 设置配色.边框.frame(height: 1).padding(.bottom, 12) }
            Text(标题)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(设置配色.色(0xBFC9FF))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
            内容视图()
        }
    }

    @ViewBuilder private var 版本与同步选项: some View {
        if 更新.可检查 {
            同步开关("自动检查更新", 绑定: Binding(get: { 更新.自动检查 }, set: { 更新.设置自动检查($0) }))
        }
        同步开关("自动同步", 绑定: Binding(get: { 设备.自动同步开启 }, set: { 设备.设置自动同步($0) }))
    }

    @ViewBuilder private func 同步开关(_ 标题: String, 绑定: Binding<Bool>) -> some View {
        if 在工作台 {
            设置行(标题, 隐藏标签: true) {
                Spacer(minLength: 0)
                Toggle(标题, isOn: 绑定).toggleStyle(设置开关样式(标题: 标题))
            }
        } else {
            Toggle(标题, isOn: 绑定)
        }
    }

    @ViewBuilder private var 文本服务选项: some View {
        if 保存转录密钥 == nil {
            服务行("DeepSeek 转录", 状态: 转录.已配置密钥 ? "已配置" : "未配置",
                按钮: 转录.已配置密钥 ? "更换密钥" : "配置密钥") {
                更换转录密钥.toggle()
            }
        }
        if 保存转录密钥 != nil || 更换转录密钥 {
            转录设置表单(转录: 转录, 在工作台设置: 在工作台, 回车保存: 保存转录密钥 != nil,
                        保存完成: 保存转录密钥) {
                更换转录密钥 = false
                取消转录密钥?()
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .id(Self.转录密钥位置)
            .task {
                guard 保存转录密钥 == nil else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                滚动至表单?(Self.转录密钥位置)
            }
        }
        服务行("文本生成", 状态: 已配置接口 == nil ? "沿用 DeepSeek" : "自定义接口",
            按钮: 已配置接口 == nil ? "配置接口" : "编辑接口") {
            if 编辑接口 {
                结束编辑()
            } else {
                地址 = 已配置接口?.地址 ?? ""
                模型 = 已配置接口?.模型 ?? ""
                编辑接口 = true
            }
        }
        if 编辑接口 {
            if 在工作台 {
                VStack(spacing: 6) { 文本接口表单 }
                    .padding(.leading, 114)
                    .padding(.vertical, 4)
                    .font(.system(size: 12))
                    .onExitCommand(perform: 结束编辑)
                    .id(Self.文本接口位置)
                    .task {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        滚动至表单?(Self.文本接口位置)
                    }
            } else {
                文本接口表单
            }
        }
        if let 设置错误 { 异常提示(设置错误) }
    }

    @ViewBuilder private func 服务行(_ 标题: String, 状态: String, 按钮: String, 操作: @escaping () -> Void) -> some View {
        if 在工作台 {
            设置行(标题) {
                Text(状态).foregroundStyle(设置配色.次要文字)
                Spacer(minLength: 0)
                设置操作按钮(按钮, 操作: 操作)
            }
        } else {
            LabeledContent(标题) {
                Text(状态).foregroundStyle(.secondary)
                Button(按钮, action: 操作)
            }
        }
    }

    private var 文本接口表单: some View {
        Group {
            接口输入框(TextField("接口地址", text: $地址, prompt: Text("https://example.com/v1"))
                .accessibilityLabel("接口地址"), 地址框: true)
            接口输入框(TextField("模型名称", text: $模型).accessibilityLabel("模型名称"))
            接口输入框(SecureField("输入 API 密钥", text: $密钥).accessibilityLabel("API 密钥"))
            HStack {
                if 已配置接口 != nil {
                    设置操作按钮("恢复 DeepSeek") { 变更配置 { try 文本接口设置.恢复DeepSeek() } }
                }
                Spacer()
                设置操作按钮("取消", 操作: 结束编辑)
                设置操作按钮("保存", 主要: true) {
                    变更配置 { try 文本接口设置.保存(地址: 地址, 模型: 模型, 密钥: 密钥) }
                }
                .disabled([地址, 模型, 密钥].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
        }
    }

    @ViewBuilder private func 接口输入框<内容: View>(_ 输入框: 内容, 地址框: Bool = false) -> some View {
        if 在工作台 {
            if 地址框 {
                输入框.focused($地址聚焦)
                    .modifier(备份输入框样式(已聚焦: 地址聚焦))
                    .onAppear { DispatchQueue.main.async { 地址聚焦 = true } }
            } else {
                输入框.modifier(备份输入框样式()).modifier(设置焦点线())
            }
        } else if 地址框 {
            输入框.focused($地址聚焦).onAppear { 地址聚焦 = true }
        } else {
            输入框
        }
    }

    @ViewBuilder private func 设置操作按钮(_ 标题: String, 主要: Bool = false, 操作: @escaping () -> Void) -> some View {
        if 在工作台 {
            Button(标题, action: 操作)
                .buttonStyle(备份面板按钮样式(主要: 主要))
                .弹窗键盘按钮(执行: 操作)
                .modifier(设置焦点线())
        } else {
            Button(标题, action: 操作)
        }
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

struct 设置与备份弹窗: View {
    let 设备: 设备控制器
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 备份: 备份控制器
    let 可用高度: CGFloat
    let 恢复中: Bool
    let 关闭: () -> Void
    let 打开恢复: () -> Void
    let 关闭恢复: () -> Void
    var 保存转录密钥: (() -> Void)?

    @FocusState private var 关闭聚焦: Bool
    @State private var 内容高度: CGFloat?
    @State private var 已定位转录密钥 = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("设置与备份")
                    .font(.system(size: 16, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: 关闭) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(设置配色.次要文字)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("关闭")
                .buttonStyle(.plain)
                .弹窗键盘按钮(执行: 关闭)
                .focusEffectDisabled()
                .focused($关闭聚焦)
                .overlay {
                    if 关闭聚焦 {
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(设置配色.焦点绿)
                            .allowsHitTesting(false)
                    }
                }
                .disabled(恢复中)
            }
            ScrollViewReader { 滚动 in
                ScrollView {
                    应用设置(设备: 设备, 转录: 转录,
                         备份选项: 本地备份设置(备份: 备份, 恢复中: 恢复中,
                            恢复区: 本地备份恢复(备份: 备份, 转录: 转录, 整理: 整理, 设备: 设备,
                                         列表高度: min(304, max(76, 可用高度 - 268)), 关闭: 关闭恢复,
                                         显示覆盖警示: { 滚动.scrollTo(本地备份恢复.覆盖警示位置) }),
                            打开恢复: 打开恢复),
                         恢复中: 恢复中, 保存转录密钥: 保存转录密钥,
                         取消转录密钥: 保存转录密钥 == nil ? nil : 关闭,
                         滚动至表单: { 滚动.scrollTo($0, anchor: .bottom) })
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { 内容高度 = $0 }
                }
                .onChange(of: 内容高度) { _, 高度 in
                    guard 保存转录密钥 != nil, !已定位转录密钥, let 高度, 高度 > 0 else { return }
                    已定位转录密钥 = true
                    滚动.scrollTo(应用设置.转录密钥位置, anchor: .bottom)
                }
            }
            .frame(height: min(内容高度 ?? .infinity, max(0, 可用高度 - 76)))
        }
        .padding(17)
        .frame(width: 476)
        .font(.system(size: 13))
        .foregroundStyle(设置配色.正文)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(设置配色.底色)
                .shadow(color: .black.opacity(0.3), radius: 14, y: 8)
        }
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(设置配色.边框).allowsHitTesting(false) }
        .onAppear {
            if 保存转录密钥 == nil { DispatchQueue.main.async { 关闭聚焦 = true } }
        }
        .onExitCommand(perform: 恢复中 ? nil : 关闭)
    }
}
