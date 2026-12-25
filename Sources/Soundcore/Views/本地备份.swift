import AppKit
import SoundcoreKit
import SwiftUI

enum 备份配色 {
    static let 正文 = Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255)
    static let 次要文字 = Color(red: 89 / 255, green: 103 / 255, blue: 122 / 255)
    static let 边框 = Color(red: 224 / 255, green: 229 / 255, blue: 237 / 255)
    static let 蓝色 = Color(red: 24 / 255, green: 90 / 255, blue: 202 / 255)
    static let 焦点绿 = Color(red: 64 / 255, green: 121 / 255, blue: 89 / 255)
    static let 状态底色 = Color(red: 242 / 255, green: 246 / 255, blue: 252 / 255)
    static let 警示文字 = Color(red: 156 / 255, green: 52 / 255, blue: 64 / 255)
    static let 警示底色 = Color(red: 1, green: 242 / 255, blue: 242 / 255)
}

enum 设置配色 {
    static let 底色 = 色(0x161827)
    static let 控件底色 = 色(0x202337)
    static let 正文 = 色(0xF1F2FC)
    static let 次要文字 = 色(0xB4BAD2)
    static let 边框 = 色(0x373D55)
    static let 焦点绿 = 色(0x91B77B)
    static let 主按钮 = 色(0xD4FB8C)
    static let 主按钮文字 = 色(0x1B2C12)
    static let 警示文字 = 色(0xFFAAA7)

    static func 色(_ 值: UInt32) -> Color {
        Color(red: Double((值 >> 16) & 255) / 255, green: Double((值 >> 8) & 255) / 255, blue: Double(值 & 255) / 255)
    }
}

struct 设置焦点线: ViewModifier {
    var 圆角: CGFloat = 7
    @FocusState private var 已聚焦: Bool

    func body(content: Content) -> some View {
        content
            .focusEffectDisabled()
            .focused($已聚焦)
            .overlay {
                if 已聚焦 {
                    RoundedRectangle(cornerRadius: 圆角)
                        .strokeBorder(设置配色.焦点绿, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
    }
}

struct 设置开关样式: ToggleStyle {
    let 标题: String

    func makeBody(configuration: Configuration) -> some View {
        开关(标题: 标题, 开启: configuration.$isOn)
    }

    private struct 开关: View {
        let 标题: String
        @Binding var 开启: Bool
        @FocusState private var 已聚焦: Bool

        var body: some View {
            Button(action: 切换) {
                Capsule()
                    .fill(开启 ? 设置配色.主按钮 : 设置配色.控件底色)
                    .overlay {
                        Capsule().strokeBorder(开启 ? 设置配色.主按钮 : 设置配色.边框)
                    }
                    .overlay(alignment: 开启 ? .trailing : .leading) {
                        Circle()
                            .fill(开启 ? 设置配色.主按钮文字 : 设置配色.次要文字)
                            .frame(width: 14, height: 14)
                            .padding(.horizontal, 3)
                    }
                    .frame(width: 36, height: 20)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .弹窗键盘按钮(执行: 切换)
            .focusEffectDisabled()
            .focused($已聚焦)
            .overlay {
                if 已聚焦 { Capsule().strokeBorder(设置配色.焦点绿).allowsHitTesting(false) }
            }
            .accessibilityRepresentation {
                Toggle(标题, isOn: $开启)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityLabel(标题)
            }
        }

        private func 切换() {
            开启.toggle()
            已聚焦 = true
        }
    }
}

struct 本地备份设置: View {
    let 备份: 备份控制器
    let 恢复中: Bool
    let 打开恢复: () -> Void
    let 恢复区: 本地备份恢复
    @State private var 草稿: 备份控制器.配置
    @State private var 时间输入: String
    @State private var 份数输入: String
    @FocusState private var 焦点: 输入项?
    @FocusState private var 频次选项焦点: 备份控制器.频次?
    @State private var 展开频次 = false
    @State private var 配置反馈: String?
    @State private var 配置失败 = false

    private enum 输入项: Hashable { case 目录, 频次, 时间, 份数, 恢复 }

    init(备份: 备份控制器, 恢复中: Bool, 恢复区: 本地备份恢复, 打开恢复: @escaping () -> Void) {
        self.备份 = 备份
        self.恢复中 = 恢复中
        self.恢复区 = 恢复区
        self.打开恢复 = 打开恢复
        let 配置 = 备份.当前配置
        _草稿 = State(initialValue: 配置)
        _时间输入 = State(initialValue: Self.格式化时间(配置))
        _份数输入 = State(initialValue: 配置.保留份数.map(String.init) ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            表单.disabled(恢复中)
            if 恢复中 {
                恢复区
            } else {
                操作栏
                状态卡.padding(.top, 2)
            }
        }
        .onChange(of: 恢复中) { _, 已打开 in
            if !已打开 { 焦点 = .恢复 }
        }
        .onChange(of: 草稿) { _, _ in 清除已过时反馈() }
        .onChange(of: 时间输入) { _, _ in 清除已过时反馈() }
        .onChange(of: 份数输入) { _, _ in 清除已过时反馈() }
        .onChange(of: 备份.正在备份) { _, _ in 清除已过时反馈() }
    }

    private var 表单: some View {
        VStack(alignment: .leading, spacing: 0) {
            设置行("备份文件夹") {
                TextField("备份文件夹", text: $草稿.目录,
                          prompt: Text("输入本地目录路径").foregroundStyle(设置配色.次要文字))
                    .accessibilityLabel("备份文件夹")
                    .focused($焦点, equals: .目录)
                    .modifier(备份输入框样式(已聚焦: 焦点 == .目录))
                Button("选择目录…", action: 选择目录)
                    .buttonStyle(备份面板按钮样式())
                    .弹窗键盘按钮(执行: 选择目录)
                    .modifier(设置焦点线())
            }
            设置行("自动备份", 隐藏标签: true) {
                Spacer(minLength: 0)
                Toggle("自动备份", isOn: $草稿.自动)
                    .toggleStyle(设置开关样式(标题: "自动备份"))
            }
            设置行("备份设置") {
                HStack(spacing: 6) {
                    频次选择
                    TextField("备份时间", text: $时间输入, prompt: Text("02:00"))
                        .accessibilityLabel("备份时间")
                        .monospacedDigit()
                        .focused($焦点, equals: .时间)
                        .modifier(备份输入框样式(已聚焦: 焦点 == .时间))
                        .frame(width: 121)
                        .opacity(草稿.自动 ? 1 : 0.55)
                        .disabled(!草稿.自动)
                        .onSubmit(保存)
                    HStack(spacing: 2) {
                        TextField("保留份数", text: $份数输入,
                                  prompt: Text("全部保留").foregroundStyle(设置配色.次要文字))
                            .accessibilityLabel("保留份数")
                            .monospacedDigit()
                            .focused($焦点, equals: .份数)
                            .onSubmit(保存)
                        if !份数输入.isEmpty {
                            Text("份").foregroundStyle(设置配色.次要文字).accessibilityHidden(true)
                        }
                    }
                    .modifier(备份输入框样式(已聚焦: 焦点 == .份数))
                    .frame(width: 97)
                }
            }
            .zIndex(展开频次 ? 1 : 0)
            设置行("排除原始音频", 隐藏标签: true) {
                Spacer(minLength: 0)
                Toggle("排除原始音频", isOn: $草稿.不备份原始音频)
                    .toggleStyle(设置开关样式(标题: "排除原始音频"))
            }
        }
        .font(.system(size: 12))
    }

    private var 频次选择: some View {
        Button { 展开频次 = true } label: {
            HStack(spacing: 4) {
                Text(草稿.频次.标题).fixedSize()
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 9)).accessibilityHidden(true)
            }
            .modifier(备份输入框样式(已聚焦: 焦点 == .频次 || 展开频次))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮 { 展开频次 = true }
        .focusEffectDisabled()
        .focused($焦点, equals: .频次)
        .frame(width: 97)
        .accessibilityLabel("备份频次")
        .accessibilityValue(草稿.频次.标题)
        .opacity(草稿.自动 ? 1 : 0.48)
        .disabled(!草稿.自动)
        .overlay(alignment: .bottomLeading) {
            if 展开频次 {
                频次选项
                    .fixedSize()
                    .offset(y: -35)
            }
        }
        .onChange(of: 草稿.自动) { _, 开启 in
            if !开启 { 展开频次 = false }
        }
    }

    private var 频次选项: some View {
        VStack(spacing: 2) {
            ForEach(备份控制器.频次.allCases, id: \.self) { 频次 in
                let 选择 = {
                    草稿.频次 = 频次
                    展开频次 = false
                    焦点 = .频次
                }
                Button(action: 选择) {
                    HStack {
                        Text(频次.标题)
                        Spacer(minLength: 8)
                        if 草稿.频次 == 频次 { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                    .padding(6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .弹窗键盘按钮(执行: 选择)
                .focusEffectDisabled()
                .focused($频次选项焦点, equals: 频次)
                .overlay {
                    if 频次选项焦点 == 频次 {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(设置配色.焦点绿).allowsHitTesting(false)
                    }
                }
                .accessibilityAddTraits(草稿.频次 == 频次 ? .isSelected : [])
            }
        }
        .frame(width: 96)
        .padding(6)
        .background(设置配色.控件底色, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(设置配色.边框).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
        .onAppear { DispatchQueue.main.async { 频次选项焦点 = 草稿.频次 } }
        .onMoveCommand(perform: 移动频次焦点)
        .onKeyPress(.escape) {
            展开频次 = false
            焦点 = .频次
            return .handled
        }
        .onChange(of: 频次选项焦点) { 旧焦点, 新焦点 in
            if 旧焦点 != nil && 新焦点 == nil && 展开频次 {
                展开频次 = false
            }
        }
    }

    private func 移动频次焦点(_ 方向: MoveCommandDirection) {
        guard 方向 == .up || 方向 == .down else { return }
        let 选项 = 备份控制器.频次.allCases
        guard let 当前 = 选项.firstIndex(of: 频次选项焦点 ?? 草稿.频次) else { return }
        let 下一项 = max(0, min(选项.count - 1, 当前 + (方向 == .up ? -1 : 1)))
        频次选项焦点 = 选项[下一项]
    }

    private var 操作栏: some View {
        设置行("备份操作", 间距: 5) {
            Button(失败 ? "重试备份" : "立即备份", action: 手动备份)
                .buttonStyle(备份面板按钮样式())
                .弹窗键盘按钮(执行: 手动备份)
                .modifier(设置焦点线())
                .disabled(备份.正在备份 || 备份.恢复锁定 || 备份.当前配置.目录.isEmpty)
            Button("恢复备份", action: 打开恢复)
                .buttonStyle(备份面板按钮样式())
                .弹窗键盘按钮(执行: 打开恢复)
                .focusEffectDisabled()
                .focused($焦点, equals: .恢复)
                .overlay {
                    if 焦点 == .恢复 {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(设置配色.焦点绿).allowsHitTesting(false)
                    }
                }
                .disabled(备份.正在备份 || 备份.恢复锁定)
            Button("保存配置", action: 保存)
                .buttonStyle(备份面板按钮样式(主要: true))
                .弹窗键盘按钮(执行: 保存)
                .modifier(设置焦点线())
                .disabled(草稿.目录.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Spacer(minLength: 0)
        }
    }

    private func 手动备份() {
        配置反馈 = nil
        配置失败 = false
        备份.立即备份(不备份原始音频: 草稿.不备份原始音频)
    }

    private var 状态卡: some View {
        let 警示 = 失败 || 配置失败
        return VStack(alignment: .leading, spacing: 2) {
            if let 文案 = 配置反馈 ?? 状态说明 {
                Text(文案).fixedSize(horizontal: false, vertical: true)
            }
            if case .成功(_, _, let 清理提示?) = 备份.当前状态 {
                Text(清理提示)
                    .foregroundStyle(设置配色.警示文字)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(上次备份说明(备份.上次成功))
            if case .进行中(_, let 进度) = 备份.当前状态 {
                GeometryReader { 尺寸 in
                    Capsule().fill(设置配色.边框)
                    Capsule().fill(设置配色.主按钮).frame(width: 尺寸.size.width * 进度)
                }
                .frame(height: 5)
                .padding(.top, 5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("备份进度")
                .accessibilityValue(进度.formatted(.percent.precision(.fractionLength(0))))
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(警示 ? 设置配色.警示文字 : 设置配色.次要文字)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 114)
    }

    private var 失败: Bool {
        if case .失败 = 备份.当前状态 { return true }
        return false
    }

    private var 状态说明: String? {
        switch 备份.当前状态 {
        case .空闲: nil
        case .进行中(let 自动, _): "\(自动 ? "自动" : "手动")备份进行中"
        case .成功(let 自动, let 无原始音频, _): "\(自动 ? "自动" : "手动")备份完成\(无原始音频 ? " · 无原始音频" : "")"
        case .失败(let 说明): 说明
        }
    }

    private static func 格式化时间(_ 配置: 备份控制器.配置) -> String {
        String(format: "%02d:%02d", 配置.小时, 配置.分钟)
    }

    private func 清除已过时反馈() {
        配置反馈 = nil
        配置失败 = false
    }

    private func 选择目录() {
        let 选择器 = NSOpenPanel()
        选择器.title = "选择本地备份文件夹"
        选择器.prompt = "选择目录"
        选择器.canChooseDirectories = true
        选择器.canChooseFiles = false
        选择器.canCreateDirectories = true
        选择器.allowsMultipleSelection = false
        if !草稿.目录.isEmpty {
            选择器.directoryURL = URL(fileURLWithPath: (草稿.目录 as NSString).expandingTildeInPath)
        }
        if 选择器.runModal() == .OK, let 地址 = 选择器.url { 草稿.目录 = 地址.path }
    }

    private func 保存() {
        var 配置 = 草稿
        let 份数文本 = 份数输入.trimmingCharacters(in: .whitespacesAndNewlines)
        if 份数文本.isEmpty {
            配置.保留份数 = nil
        } else {
            guard let 份数 = Int(份数文本), 份数 > 0 else {
                配置反馈 = "请输入大于 0 的保留份数，或留空以保留全部。"
                配置失败 = true
                焦点 = .份数
                return
            }
            配置.保留份数 = 份数
        }
        let 分段 = 时间输入.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":").split(separator: ":", omittingEmptySubsequences: false)
        let 时间有效: Bool
        if 分段.count == 2, (1...2).contains(分段[0].count), 分段[1].count == 2,
           let 小时 = Int(分段[0]), let 分钟 = Int(分段[1]), (0...23).contains(小时), (0...59).contains(分钟) {
            配置.小时 = 小时
            配置.分钟 = 分钟
            时间有效 = true
        } else {
            时间有效 = false
            if 配置.自动 {
                配置反馈 = "请输入有效的备份时间，例如 02:00。"
                配置失败 = true
                焦点 = .时间
                return
            }
        }
        do {
            try 备份.保存(配置)
            草稿 = 备份.当前配置
            时间输入 = Self.格式化时间(草稿)
            份数输入 = 草稿.保留份数.map(String.init) ?? ""
            // 等草稿同步后的变更通知清除旧反馈，再展示这次保存结果。
            let 文案 = 配置.自动 ? "已保存 · \(配置.频次.标题) \(时间输入) 自动备份"
                : (时间有效 ? "已保存 · 自动备份关闭" : "已保存 · 自动备份关闭，保留上次有效时间 \(时间输入)")
            DispatchQueue.main.async {
                配置反馈 = 文案
                配置失败 = false
            }
        } catch {
            配置反馈 = error.localizedDescription
            配置失败 = true
        }
    }
}

struct 设置行<内容: View>: View {
    let 标题: String
    var 隐藏标签 = false
    var 间距: CGFloat = 8
    @ViewBuilder var 内容视图: () -> 内容

    init(_ 标题: String, 隐藏标签: Bool = false, 间距: CGFloat = 8, @ViewBuilder 内容视图: @escaping () -> 内容) {
        self.标题 = 标题
        self.隐藏标签 = 隐藏标签
        self.间距 = 间距
        self.内容视图 = 内容视图
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(标题)
                .frame(width: 106, alignment: .leading)
                .accessibilityHidden(隐藏标签)
            HStack(spacing: 间距, content: 内容视图)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12))
        .frame(minHeight: 38)
    }
}

struct 备份面板按钮样式: ButtonStyle {
    var 主要 = false
    var 水平内距: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        外观(内容: configuration.label, 主要: 主要, 水平内距: 水平内距, 按下: configuration.isPressed)
    }

    private struct 外观<内容视图: View>: View {
        let 内容: 内容视图
        let 主要: Bool
        let 水平内距: CGFloat
        let 按下: Bool
        @Environment(\.isEnabled) private var 可用
        @State private var 悬停 = false

        var body: some View {
            let 高亮 = 可用 && (悬停 || 按下)
            内容
                .font(.system(size: 12, weight: 主要 ? .semibold : .regular))
                .foregroundStyle(主要 ? 设置配色.主按钮文字 : 设置配色.正文)
                .fixedSize()
                .padding(.horizontal, 水平内距)
                .frame(height: 30)
                .background(主要 ? 设置配色.主按钮 : 设置配色.控件底色, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(主要 ? .clear : (高亮 ? 设置配色.次要文字 : 设置配色.边框))
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .opacity(!可用 ? 0.48 : (按下 ? 0.82 : 1))
                .onHover { 悬停 = $0 }
        }
    }
}

struct 备份输入框样式: ViewModifier {
    var 已聚焦 = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focusEffectDisabled()
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(设置配色.控件底色, in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(已聚焦 ? 设置配色.焦点绿 : 设置配色.边框)
                    .allowsHitTesting(false)
            }
    }
}

private func 上次备份说明(_ 时间: Date?) -> String {
    "上次成功　" + (时间?.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()) ?? "从未备份")
}
