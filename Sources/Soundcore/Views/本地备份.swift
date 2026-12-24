import AppKit
import SoundcoreKit
import SwiftUI

struct 备份按钮位置: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let 新位置 = nextValue() { value = 新位置 }
    }
}

enum 备份配色 {
    static let 正文 = Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255)
    static let 次要文字 = Color(red: 89 / 255, green: 103 / 255, blue: 122 / 255)
    static let 边框 = Color(red: 224 / 255, green: 229 / 255, blue: 237 / 255)
    static let 蓝色 = Color(red: 24 / 255, green: 90 / 255, blue: 202 / 255)
    static let 状态底色 = Color(red: 242 / 255, green: 246 / 255, blue: 252 / 255)
    static let 警示文字 = Color(red: 156 / 255, green: 52 / 255, blue: 64 / 255)
    static let 警示底色 = Color(red: 1, green: 242 / 255, blue: 242 / 255)
}

struct 本地备份按钮: View {
    let 备份: 备份控制器
    let 仅图标: Bool
    let 展开: Bool
    let 已聚焦: FocusState<Bool>.Binding
    let 打开: () -> Void
    @Environment(\.accessibilityReduceMotion) private var 减少动态效果
    @State private var 悬停 = false

    var body: some View {
        Button(action: 打开) {
            HStack(spacing: 6) {
                图标
                    .frame(width: 17, height: 17)
                    .accessibilityHidden(true)
                if !仅图标 {
                    Text(标题).font(.system(size: 12)).fixedSize()
                }
            }
            .foregroundStyle(颜色)
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(悬停 || 展开 ? 工作台配色.选中 : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮(执行: 打开)
        .focused(已聚焦)
        .anchorPreference(key: 备份按钮位置.self, value: .bounds) { $0 }
        .onHover { 悬停 = $0 }
        .accessibilityLabel(标题 == "备份" ? 标题 : "备份，\(标题)")
        .help("\(标题) · \(上次备份说明(备份.上次成功))")
    }

    @ViewBuilder private var 图标: some View {
        switch 备份.当前状态 {
        case .空闲: Image(systemName: "internaldrive").font(.system(size: 15))
        case .进行中:
            if 减少动态效果 {
                界面图标.重试.图像(17)
            } else {
                TimelineView(.animation) { 时间 in
                    let 轮转 = 时间.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.95)
                    界面图标.重试.图像(17).rotationEffect(.degrees(轮转 / 0.95 * 360))
                }
            }
        case .成功: 界面图标.已整理.图像(17)
        case .失败: Image(systemName: "exclamationmark.triangle").font(.system(size: 15))
        }
    }

    private var 标题: String {
        switch 备份.当前状态 {
        case .空闲: "备份"
        case .进行中: "备份中"
        case .成功: "已备份"
        case .失败: "备份失败"
        }
    }

    private var 颜色: Color {
        switch 备份.当前状态 {
        case .空闲: 工作台配色.次要文字
        case .进行中, .成功: 工作台配色.强调
        case .失败: 工作台配色.错误
        }
    }
}

struct 本地备份面板: View {
    let 备份: 备份控制器
    let 可用高度: CGFloat
    let 关闭: () -> Void
    let 打开恢复: () -> Void
    @State private var 草稿: 备份控制器.配置
    @State private var 时间输入: String
    @State private var 份数输入: String
    @FocusState private var 焦点: 输入项?
    @State private var 配置反馈: String?
    @State private var 配置失败 = false
    @State private var 表单高度: CGFloat?

    private enum 输入项: Hashable { case 关闭, 目录, 时间, 份数 }

    init(备份: 备份控制器, 可用高度: CGFloat, 关闭: @escaping () -> Void, 打开恢复: @escaping () -> Void) {
        self.备份 = 备份
        self.可用高度 = 可用高度
        self.关闭 = 关闭
        self.打开恢复 = 打开恢复
        let 配置 = 备份.当前配置
        _草稿 = State(initialValue: 配置)
        _时间输入 = State(initialValue: Self.格式化时间(配置))
        _份数输入 = State(initialValue: 配置.保留份数.map(String.init) ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("本地备份").font(.system(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("关闭", action: 关闭)
                    .buttonStyle(备份面板按钮样式())
                    .弹窗键盘按钮(执行: 关闭)
                    .focused($焦点, equals: .关闭)
                    .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    状态卡.padding(.vertical, 12)
                    表单
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { 表单高度 = $0 }
            }
            .frame(height: min(表单高度 ?? .infinity, max(0, 可用高度 - 100)))
            操作栏.padding(.top, 8)
        }
        .font(.system(size: 14))
        .foregroundStyle(备份配色.正文)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(width: 326)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(.white)
                .shadow(color: Color(red: 37 / 255, green: 61 / 255, blue: 100 / 255, opacity: 0.16), radius: 14, y: 8)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(备份配色.边框).allowsHitTesting(false)
        }
        .environment(\.colorScheme, .light)
        .onAppear { DispatchQueue.main.async { 焦点 = .关闭 } }
        .onChange(of: 草稿) { _, _ in 清除已过时反馈() }
        .onChange(of: 时间输入) { _, _ in 清除已过时反馈() }
        .onChange(of: 份数输入) { _, _ in 清除已过时反馈() }
        .onChange(of: 备份.正在备份) { _, _ in 清除已过时反馈() }
    }

    private var 表单: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("本地备份文件夹").frame(minHeight: 22, alignment: .leading)
                HStack(spacing: 6) {
                    TextField("本地备份文件夹", text: $草稿.目录,
                              prompt: Text("例如 ~/Documents/声笺备份").foregroundStyle(备份配色.次要文字))
                        .focused($焦点, equals: .目录)
                        .modifier(备份输入框样式(已聚焦: 焦点 == .目录))
                    Button("选择目录…", action: 选择目录)
                        .buttonStyle(备份面板按钮样式(水平内距: 7, 高度: 32))
                        .弹窗键盘按钮(执行: 选择目录)
                }
            }
            Toggle(isOn: $草稿.自动) { Text("自动备份") }
                .toggleStyle(备份复选框样式())
                .frame(minHeight: 32)
            HStack(spacing: 10) {
                Text("每日备份时间")
                Spacer(minLength: 0)
                TextField("每日备份时间，小时和分钟", text: $时间输入, prompt: Text("02:00"))
                    .monospacedDigit()
                    .focused($焦点, equals: .时间)
                    .modifier(备份输入框样式(已聚焦: 焦点 == .时间))
                    .frame(width: 79)
                    .opacity(草稿.自动 ? 1 : 0.48)
                    .disabled(!草稿.自动)
                    .onSubmit(保存)
            }
            .frame(minHeight: 32)
            HStack(spacing: 10) {
                Text("保留份数")
                Spacer(minLength: 0)
                TextField("保留份数", text: $份数输入, prompt: Text("全部保留").foregroundStyle(备份配色.次要文字))
                    .monospacedDigit()
                    .focused($焦点, equals: .份数)
                    .modifier(备份输入框样式(已聚焦: 焦点 == .份数))
                    .frame(width: 104)
                    .onSubmit(保存)
            }
            .frame(minHeight: 32)
            Toggle(isOn: $草稿.不备份原始音频) { Text("不备份原始音频") }
                .toggleStyle(备份复选框样式())
                .frame(minHeight: 32)
        }
    }

    private var 操作栏: some View {
        HStack(spacing: 6) {
            Button("从备份恢复…", action: 打开恢复)
                .buttonStyle(备份面板按钮样式())
                .弹窗键盘按钮(执行: 打开恢复)
                .disabled(备份.正在备份 || 备份.恢复锁定)
            Spacer(minLength: 0)
            Button(失败 ? "重试备份" : "立即备份", action: 手动备份)
            .buttonStyle(备份面板按钮样式())
            .弹窗键盘按钮(执行: 手动备份)
            .disabled(备份.正在备份 || 备份.恢复锁定 || 备份.当前配置.目录.isEmpty)
            Button("保存配置", action: 保存)
                .buttonStyle(备份面板按钮样式(主要: true))
                .弹窗键盘按钮(执行: 保存)
                .disabled(草稿.目录.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
                    .foregroundStyle(备份配色.警示文字)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(上次备份说明(备份.上次成功))
            if case .进行中(_, let 进度) = 备份.当前状态 {
                GeometryReader { 尺寸 in
                    Capsule().fill(备份配色.边框)
                    Capsule().fill(备份配色.蓝色).frame(width: 尺寸.size.width * 进度)
                }
                .frame(height: 5)
                .padding(.top, 5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("备份进度")
                .accessibilityValue(进度.formatted(.percent.precision(.fractionLength(0))))
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(警示 ? 备份配色.警示文字 : 备份配色.次要文字)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(警示 ? 备份配色.警示底色 : 备份配色.状态底色, in: RoundedRectangle(cornerRadius: 7))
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
        if 配置.自动 {
            let 分段 = 时间输入.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "：", with: ":").split(separator: ":", omittingEmptySubsequences: false)
            guard 分段.count == 2, (1...2).contains(分段[0].count), 分段[1].count == 2,
                  let 小时 = Int(分段[0]), let 分钟 = Int(分段[1]),
                  (0...23).contains(小时), (0...59).contains(分钟) else {
                配置反馈 = "请输入有效的每日备份时间，例如 02:00。"
                配置失败 = true
                焦点 = .时间
                return
            }
            配置.小时 = 小时
            配置.分钟 = 分钟
        }
        do {
            try 备份.保存(配置)
            配置反馈 = 配置.自动 ? "已保存 · 每日 \(Self.格式化时间(配置)) 自动备份" : "已保存 · 自动备份关闭"
            配置失败 = false
        } catch {
            配置反馈 = error.localizedDescription
            配置失败 = true
        }
    }
}

struct 备份面板按钮样式: ButtonStyle {
    var 主要 = false
    var 水平内距: CGFloat = 9
    var 高度: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        外观(内容: configuration.label, 主要: 主要, 水平内距: 水平内距, 高度: 高度, 按下: configuration.isPressed)
    }

    private struct 外观<内容视图: View>: View {
        let 内容: 内容视图
        let 主要: Bool
        let 水平内距: CGFloat
        let 高度: CGFloat
        let 按下: Bool
        @Environment(\.isEnabled) private var 可用
        @State private var 悬停 = false

        var body: some View {
            let 高亮 = 可用 && (悬停 || 按下)
            let 底色 = 主要
                ? (高亮 ? Color(red: 20 / 255, green: 77 / 255, blue: 172 / 255) : 备份配色.蓝色)
                : (高亮 ? Color(red: 244 / 255, green: 247 / 255, blue: 252 / 255) : .white)
            内容
                .font(.system(size: 12))
                .foregroundStyle(主要 ? .white : 备份配色.正文)
                .fixedSize()
                .padding(.horizontal, 水平内距)
                .frame(height: 高度)
                .background(底色, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    if !主要 {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(备份配色.边框).allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .opacity(可用 ? 1 : 0.48)
                .onHover { 悬停 = $0 }
        }
    }
}

private struct 备份输入框样式: ViewModifier {
    let 已聚焦: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 7)
            .frame(height: 32)
            .background(.white, in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(已聚焦 ? 备份配色.蓝色 : 备份配色.边框, lineWidth: 已聚焦 ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct 备份复选框样式: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                configuration.label
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 3)
                    .fill(configuration.isOn ? 备份配色.蓝色 : .white)
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                        } else {
                            RoundedRectangle(cornerRadius: 3).strokeBorder(备份配色.次要文字)
                        }
                    }
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮 { configuration.isOn.toggle() }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}

private func 上次备份说明(_ 时间: Date?) -> String {
    "上次成功　" + (时间?.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()) ?? "从未备份")
}
