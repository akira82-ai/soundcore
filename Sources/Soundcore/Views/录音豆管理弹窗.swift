import AppKit
import SoundcoreKit
import SwiftUI

struct 录音豆管理浮层: View {
    let 设备: 设备控制器
    let 关闭: () -> Void

    var body: some View {
        GeometryReader { 几何 in
            ZStack {
                Color(red: 27/255, green: 43/255, blue: 69/255).opacity(64/255)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                录音豆管理弹窗(设备: 设备, 列表高度: min(240, 几何.size.height * 0.45), 关闭: 关闭)
                    .frame(maxWidth: 430)
                    .padding(.horizontal, 16)
            }
        }
    }
}

struct 录音豆管理弹窗: View {
    let 设备: 设备控制器
    let 列表高度: CGFloat
    let 关闭: () -> Void

    @State private var 搜索 = ""
    @State private var 修改设备: String?
    @State private var 备注聚焦 = false
    @State private var 确认移除: String?
    @State private var 刚连接的设备: String?
    @FocusState private var 关闭已聚焦: Bool
    @FocusState private var 备注入口聚焦: String?
    @FocusState private var 移除入口聚焦: String?

    private let 边线 = 工作台配色.边线
    private let 正文色 = 工作台配色.正文
    private let 辅助色 = 工作台配色.次要文字
    private let 辅助操作色 = 工作台配色.辅助操作
    @State private var 悬停名称: String?
    private var 新设备: [找到的设备] { 设备.新发现设备 }
    private var 候选列表: [找到的设备] {
        let 新标识 = Set(新设备.map(\.id))
        return 设备.管理候选.filter { 新标识.contains($0.id) || 设备.管理候选的已连接记录($0) != nil }
    }
    private var 筛选结果: [找到的设备] {
        let 词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
        guard 新设备.count > 6, !词.isEmpty else { return 候选列表 }
        return 候选列表.filter {
            设备.管理候选的已连接记录($0) != nil || 设备.正在切换设备 == $0.管理标识 ||
                "\($0.名字) \($0.识别码) \($0.管理标识)".localizedCaseInsensitiveContains(词)
        }
    }
    private var 重复短码: Set<String> {
        let 短码 = 新设备.map(\.识别码) + 设备.历史设备.map(\.识别码)
        return Set(Dictionary(grouping: 短码, by: { $0 }).filter { $0.value.count > 1 }.keys)
    }

    init(设备: 设备控制器, 列表高度: CGFloat, 关闭: @escaping () -> Void) {
        self.设备 = 设备
        self.列表高度 = 列表高度
        self.关闭 = 关闭
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("管理录音豆").font(.system(size: 17, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                操作按钮("关闭", 宽度: 48, 高度: 35, 焦点: $关闭已聚焦, 操作: 关闭)
            }
            .padding(.bottom, 12)

            列表.frame(height: 列表高度)

            Text(底部提示)
                .font(.system(size: 12))
                .foregroundStyle(辅助色)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 19)
                .help(底部提示)
                .accessibilityHidden(底部提示.isEmpty)
                .padding(.top, 9)

            操作按钮("扫描新设备", 宽度: 84, 高度: 35, 转圈: 设备.正在管理扫描, 转圈文字: "扫描中…") {
                确认移除 = nil
                刚连接的设备 = nil
                设备.管理扫描()
            }
            .disabled(设备.正在管理扫描 || 设备.正在切换设备 != nil)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 9)
        }
        .padding(18)
        .foregroundStyle(正文色)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .circular)
                .fill(工作台配色.主区)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 8)
        }
        .overlay { RoundedRectangle(cornerRadius: 16, style: .circular).strokeBorder(边线).allowsHitTesting(false) }
        .environment(\.colorScheme, .dark)
        .onAppear(perform: 聚焦关闭)
        .onChange(of: 设备.正在切换设备) { 原目标, 当前目标 in
            guard let 原目标, 当前目标 == nil, 设备.当前设备标识 == 原目标 else {
                刚连接的设备 = nil
                return
            }
            刚连接的设备 = 原目标
            DispatchQueue.main.async {
                guard 设备.当前设备标识 == 原目标, 修改设备 == nil else { return }
                备注入口聚焦 = 原目标
            }
        }
        .onChange(of: 设备.当前设备标识) { _, 当前设备 in
            if 刚连接的设备 != 当前设备 { 刚连接的设备 = nil }
        }
        .onKeyPress(.escape) {
            if 修改设备 != nil { 结束备注编辑() }
            else if 确认移除 != nil {
                确认移除 = nil
            }
            else { 关闭() }
            return .handled
        }
        .accessibilityElement(children: .contain)
    }

    private var 底部提示: String {
        if let 确认移除 {
            return 确认移除 == 设备.当前设备标识 ? "移除后，这台录音豆会断开" : "再次点击确认移除连接记录"
        }
        if 设备.正在管理扫描 { return "正在查找附近的录音豆…" }
        if let 刚连接的设备, 刚连接的设备 == 设备.当前设备标识 { return "连接成功" }
        if 设备.在等上次的设备 { return "正在回连上次的录音豆…" }
        if 设备.切换受限 { return "同步结束后可切换设备" }
        if 新设备.count > 6, !搜索.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let 可见数量 = 筛选结果.filter { 设备.管理候选的已连接记录($0) == nil }.count
            return "显示 \(可见数量) 台，共 \(新设备.count) 台新设备"
        }
        if !设备.管理提示.isEmpty { return 设备.管理提示 }
        return ""
    }

    private var 列表: some View {
        VStack(spacing: 8) {
            if 新设备.count > 6 {
                TextField("按名称或识别码搜索新设备", text: $搜索,
                          prompt: Text("按名称或识别码搜索新设备").foregroundStyle(辅助色))
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .modifier(设置焦点线(圆角: 6))
                    .background { RoundedRectangle(cornerRadius: 6).strokeBorder(边线).allowsHitTesting(false) }
                    .onChange(of: 搜索) { _, _ in 确认移除 = nil }
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    if 新设备.isEmpty, 设备.历史设备.isEmpty {
                        Text("还没有连接过的录音豆。").font(.system(size: 14)).foregroundStyle(辅助色)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(筛选结果, id: \.id) { 候选 in
                        if let 历史 = 设备.管理候选的已连接记录(候选) { 历史行(历史) }
                        else { 新设备行(候选) }
                    }
                    ForEach(设备.管理原有历史) { 历史行($0) }
                }
                .padding(3)
            }
        }
    }

    private func 历史行(_ 历史: 录音豆记录) -> some View {
        let 当前 = 设备.当前设备标识 == 历史.id
        let 附近 = 设备.附近设备(历史) != nil
        let 切换中 = 设备.正在切换设备 == 历史.id
        let 识别码 = 重复短码.contains(历史.识别码) ? 历史.id : 历史.识别码
        let 等待确认 = 确认移除 == 历史.id
        let 错误 = 设备.管理连接错误[历史.id]
        let 编辑备注 = {
            确认移除 = nil
            关闭已聚焦 = false
            修改设备 = 历史.id
        }
        return 行(底色: 当前 ? 工作台配色.选中 : .clear) {
            VStack(alignment: .leading, spacing: 0) {
                if 修改设备 == 历史.id {
                    录音豆备注输入框(初值: 历史.备注, 占位: 历史.名称, 标签: "设备备注 \(识别码)", 已聚焦: $备注聚焦) { 备注 in
                        设备.保存备注(备注, 设备: 历史.id)
                        结束备注编辑()
                    } 取消: { 结束备注编辑() }
                    .padding(.trailing, 4)
                    .frame(height: 26)
                    .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 5))
                    .弹窗焦点边线(备注聚焦, 圆角: 5, 边框: 边线)
                } else {
                    Button(action: 编辑备注) {
                        Text(历史.显示名)
                            .lineLimit(1)
                            .underline(悬停名称 == 历史.id)
                            .foregroundStyle(悬停名称 == 历史.id ? 辅助操作色 : 正文色)
                    }
                    .buttonStyle(.plain)
                    .弹窗键盘按钮(执行: 编辑备注)
                    .frame(height: 26)
                    .focused($备注入口聚焦, equals: 历史.id)
                    .弹窗焦点边线(备注入口聚焦 == 历史.id, 圆角: 4)
                    .onHover { 悬停名称 = $0 ? 历史.id : nil }
                    .help("编辑设备备注")
                }
                行状态(识别码, 状态: 切换中 ? "正在连接" : 错误 ?? (当前 ? "已连接" : 附近 ? "附近可连接" : "离线"),
                     失败: 错误 != nil)
            }
            .font(.system(size: 14, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                if (!当前 && 附近) || 切换中 {
                    连接按钮(识别码, 切换中: 切换中, 重试: 错误 != nil) {
                        设备.切换设备(历史)
                    }
                }
                操作按钮("移除", 确认: 等待确认, 移除设备: 历史.id,
                     无障碍名称: 等待确认 ? "确认移除 \(识别码)\(当前 ? "，当前设备将断开" : "")" : "移除 \(识别码)") {
                    // 移除键只经按钮触发，按住回车不会把确认状态当成下一次操作。
                    if let 事件 = NSApp.currentEvent, 事件.type == .keyDown, 事件.isARepeat { return }
                    if 等待确认 {
                        确认移除 = nil
                        if 修改设备 == 历史.id { 修改设备 = nil }
                        设备.移除设备(历史)
                    } else {
                        确认移除 = 历史.id
                        移除入口聚焦 = 历史.id
                    }
                }
                .disabled(设备.正在切换设备 != nil || (当前 && 设备.切换受限))
                .help(等待确认 && 当前 ? "确认移除，当前设备将断开" : 等待确认 ? "确认移除" : "移除")
                .background {
                    确认取消监听(启用: 等待确认) { 确认移除 = nil }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func 结束备注编辑() {
        guard let 原设备 = 修改设备 else { return }
        备注聚焦 = false
        修改设备 = nil
        DispatchQueue.main.async {
            guard 修改设备 == nil else { return }
            备注入口聚焦 = 原设备
        }
    }

    private func 聚焦关闭() {
        DispatchQueue.main.async { 关闭已聚焦 = true }
    }

    private func 新设备行(_ 候选: 找到的设备) -> some View {
        let 识别码 = 重复短码.contains(候选.识别码) ? 候选.管理标识 : 候选.识别码
        let 切换中 = 设备.正在切换设备 == 候选.管理标识
        let 错误 = 设备.管理连接错误[候选.管理标识]
        return 行(底色: .clear) {
            VStack(alignment: .leading, spacing: 0) {
                Text(候选.名字).font(.system(size: 14, weight: .semibold)).lineLimit(1).frame(height: 22)
                行状态(识别码, 状态: 切换中 ? "正在连接" : 错误 ?? "新设备", 失败: 错误 != nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            连接按钮(识别码, 切换中: 切换中, 重试: 错误 != nil) { 设备.连接新设备(候选) }
                .fixedSize()
        }
    }

    private func 行状态(_ 识别码: String, 状态: String, 失败: Bool) -> some View {
        Text("\(识别码) · \(状态)")
            .font(.system(size: 12))
            .foregroundStyle(失败 ? 设置配色.警示文字 : 辅助色)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 18, alignment: .leading)
            .help("\(识别码) · \(状态)")
    }

    private func 连接按钮(_ 识别码: String, 切换中: Bool, 重试: Bool, 操作: @escaping () -> Void) -> some View {
        操作按钮(重试 ? "重试" : "连接", 转圈: 切换中) {
            确认移除 = nil
            操作()
        }
        .disabled(设备.切换受限 || 设备.正在切换设备 != nil || 设备.正在管理扫描 || 设备.连接状态 == .正在连接)
        .accessibilityLabel("\(切换中 ? "正在连接" : 重试 ? "重试连接" : "连接")录音豆 \(识别码)")
    }

    private func 行<内容: View>(底色: Color, @ViewBuilder 内容: () -> 内容) -> some View {
        HStack(spacing: 10) {
            if let 图片 = Bundle.录音匣资源.url(forResource: "录音豆本体", withExtension: "png"),
               let 图 = NSImage(contentsOf: 图片) {
                Image(nsImage: 图).resizable().scaledToFit().frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            }
            内容()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(minHeight: 56)
        .background(底色, in: RoundedRectangle(cornerRadius: 8, style: .circular))
        .background {
            Rectangle().fill(.clear).contentShape(Rectangle())
                .onTapGesture { 确认移除 = nil }
                .accessibilityHidden(true)
        }
        .overlay { RoundedRectangle(cornerRadius: 8, style: .circular).strokeBorder(边线).allowsHitTesting(false) }
    }

    @ViewBuilder
    private func 操作按钮(_ 标题: String, 宽度: CGFloat = 40, 高度: CGFloat = 28, 字号: CGFloat = 12,
                        转圈: Bool = false, 转圈文字: String? = nil, 确认: Bool = false,
                        焦点: FocusState<Bool>.Binding? = nil,
                        移除设备: String? = nil, 无障碍名称: String? = nil,
                        操作: @escaping () -> Void) -> some View {
        let 按钮 = Button(action: 操作) {
            Group {
                if 转圈 {
                    HStack(spacing: 5) {
                        录音豆转圈().accessibilityHidden(true)
                        if let 转圈文字 { Text(转圈文字).font(.system(size: 字号)).fixedSize() }
                    }
                } else if 移除设备 != nil {
                    ZStack {
                        Text(标题).font(.system(size: 字号)).opacity(确认 ? 0 : 1)
                        Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold))
                            .opacity(确认 ? 1 : 0)
                    }
                } else {
                    Text(标题).font(.system(size: 字号))
                }
            }
            .frame(width: 宽度, height: 高度)
        }
        .buttonStyle(录音豆操作样式(确认: 确认))
        .弹窗键盘按钮(执行: 操作)
        .accessibilityLabel(无障碍名称 ?? (转圈 ? (转圈文字 ?? "正在\(标题)") : 标题))
        if let 移除设备 {
            按钮
                .focused($移除入口聚焦, equals: 移除设备)
                .弹窗焦点边线(移除入口聚焦 == 移除设备, 圆角: 7,
                         边框: 确认 ? 设置配色.警示文字 : .clear)
        } else {
            按钮.modifier(设置焦点线(焦点: 焦点))
        }
    }
}

private struct 录音豆操作样式: ButtonStyle {
    let 确认: Bool

    @Environment(\.isEnabled) private var 可操作

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(确认 ? 设置配色.警示文字 : 工作台配色.正文)
            .background {
                按钮底(确认: 确认, 可操作: 可操作, 按下: configuration.isPressed)
            }
            .contentShape(Rectangle())
            .opacity(可操作 ? 1 : 0.55)
    }

    private struct 按钮底: View {
        let 确认: Bool
        let 可操作: Bool
        let 按下: Bool

        @State private var 悬停 = false

        private var 底色: Color {
            let 高亮 = 可操作 && (悬停 || 按下)
            return 高亮 ? 工作台配色.选中 : 工作台配色.控件
        }

        var body: some View {
            let 形状 = RoundedRectangle(cornerRadius: 7, style: .circular)
            形状.fill(底色)
                .overlay { 形状.strokeBorder(确认 ? 设置配色.警示文字 : 工作台配色.边线) }
                .onHover { 悬停 = $0 }
        }
    }
}

private struct 录音豆转圈: View {
    @Environment(\.accessibilityReduceMotion) private var 减少动态效果

    var body: some View {
        TimelineView(.animation(paused: 减少动态效果)) { 时刻 in
            Circle().strokeBorder(工作台配色.边线, lineWidth: 2)
                .overlay {
                    Circle().inset(by: 1).trim(from: 0, to: 0.25)
                        .stroke(工作台配色.强调, lineWidth: 2)
                        .rotationEffect(.degrees(减少动态效果 ? -135 : 时刻.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 0.8) * 450 - 135))
                }
        }
        .frame(width: 12, height: 12)
    }
}

private struct 录音豆备注输入框: NSViewRepresentable {
    let 初值: String
    let 占位: String
    let 标签: String
    @Binding var 已聚焦: Bool
    let 提交: (String) -> Void
    let 取消: () -> Void

    func makeCoordinator() -> 协调器 { 协调器(self) }

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField(string: 初值)
        输入框.placeholderString = 占位
        输入框.setAccessibilityLabel(标签)
        输入框.font = .systemFont(ofSize: 14, weight: .semibold)
        输入框.textColor = NSColor(工作台配色.正文)
        输入框.isBordered = false
        输入框.drawsBackground = false
        输入框.focusRingType = .none
        输入框.usesSingleLineMode = true
        输入框.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        输入框.delegate = context.coordinator
        let 协调器 = context.coordinator
        DispatchQueue.main.async { [weak 输入框, weak 协调器] in
            guard let 输入框, let 窗口 = 输入框.window, 窗口.makeFirstResponder(输入框) else { return }
            let 编辑器 = 输入框.currentEditor()
            编辑器?.selectedRange = NSRange(location: 输入框.stringValue.utf16.count, length: 0)
            协调器?.视图.已聚焦 = 编辑器 != nil
        }
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        context.coordinator.视图 = self
    }

    @MainActor
    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 录音豆备注输入框

        init(_ 视图: 录音豆备注输入框) { self.视图 = 视图 }

        func controlTextDidBeginEditing(_ 通知: Notification) { 视图.已聚焦 = true }

        func controlTextDidEndEditing(_ 通知: Notification) { 视图.已聚焦 = false }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  let 编辑器 = 输入框.currentEditor() as? NSTextView, !编辑器.hasMarkedText() else { return }
            let 文字 = 录音豆记录.限制备注(编辑器.string)
            guard 文字 != 编辑器.string else { return }
            let 光标 = min(编辑器.selectedRange().location, 文字.utf16.count)
            编辑器.string = 文字
            编辑器.setSelectedRange(NSRange(location: 光标, length: 0))
        }

        func control(_ 控件: NSControl, textView: NSTextView, doCommandBy 指令: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch 指令 {
            case #selector(NSResponder.insertNewline(_:)):
                视图.提交(textView.string)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                视图.取消()
                return true
            default:
                return false
            }
        }
    }
}
