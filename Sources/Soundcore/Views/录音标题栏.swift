import AppKit
import SoundcoreKit
import SwiftUI

struct 录音标题栏: View {
    let 标题: String
    let 编号: UInt32
    let 稿: 转录控制器.文字稿?
    let 整理: 整理控制器
    let 内容宽度: CGFloat
    let 标题字号: CGFloat
    let 录制信息: String
    let 录音状态: String
    let 保存: ((String) throws -> Void)?
    @State private var 草稿: String?
    @State private var 保存错误: String?
    @State private var 退出编辑序号 = 0
    @State private var 标题单行 = true
    @State private var 正在编辑标题 = false
    @Environment(\.accessibilityReduceMotion) private var 减少动态效果

    private static let 状态条底色 = Color(red: 248 / 255, green: 250 / 255, blue: 253 / 255)
    private static let 状态条边线色 = Color(red: 224 / 255, green: 229 / 255, blue: 237 / 255)
    private static let 状态条文字色 = Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255)
    private static let 状态条蓝色 = Color(red: 24 / 255, green: 90 / 255, blue: 202 / 255)
    private static let 元信息字号: CGFloat = 12
    private var 标题字体: NSFont {
        NSFont(name: "PingFangSC-Semibold", size: 标题字号) ?? .boldSystemFont(ofSize: 标题字号)
    }

    private var 同排元信息底部留白: CGFloat {
        max(0, 3 + NSFont.systemFont(ofSize: Self.元信息字号).descender - 标题字体.descender)
    }

    private var 标题输入: Binding<String> {
        Binding(get: { 草稿 ?? 标题 }, set: { 草稿 = $0; 保存错误 = nil })
    }

    private var 窄详情: Bool {
        let 标题宽 = (标题 as NSString).size(withAttributes: [.font: 标题字体]).width
        let 信息宽 = ("\(录制信息) · \(录音状态)" as NSString)
            .size(withAttributes: [.font: NSFont.systemFont(ofSize: Self.元信息字号)]).width
        let 操作宽度 = 保存 != nil && 稿?.有文字 == true ? 120 : 0
        return min(标题宽 + 4, 378) + max(信息宽 + 8, CGFloat(操作宽度)) + 14 > 内容宽度
    }

    var body: some View {
        let 单行高度 = 录音标题输入框.测量高度("输入标题", 宽度: 486, 字体: 标题字体)
        VStack(alignment: .leading, spacing: 6) {
            let 布局 = 窄详情 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .bottom, spacing: 14))
            布局 {
                Group {
                    if 保存 != nil {
                        输入框
                            .overlay {
                                if 正在编辑标题 {
                                    RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(工作台配色.强调, lineWidth: 2)
                                        .padding(-2)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                            }
                            .onGeometryChange(for: Bool.self) { 几何 in
                                几何.size.height <= 单行高度 + 1
                            } action: { 标题单行 = $0 }
                    } else {
                        Text(标题).font(.custom("PingFangSC-Semibold", fixedSize: 标题字号))
                            .tracking(-标题字号 * 0.055)
                            .fixedSize(horizontal: false, vertical: true)
                            // 对齐原型标题行框，去掉 SwiftUI 字体行框多出的上下留白。
                            .padding(.vertical, -4)
                            .accessibilityAddTraits(.isHeader)
                            .textSelection(.enabled)
                    }
                }
                    .frame(maxWidth: 保存 == nil ? .infinity : 486, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if 窄详情 {
                    HStack(spacing: 8) {
                        元信息.frame(maxWidth: .infinity, alignment: .leading)
                        if 保存 != nil { 操作.fixedSize() }
                    }
                } else {
                    VStack(alignment: .trailing, spacing: 3) {
                        if 保存 != nil { 操作 }
                        元信息
                    }
                    .fixedSize()
                    // 标题是 AppKit 输入框，需补偿两种字体在末行下方保留的空间差。
                    .padding(.bottom, 保存 == nil ? 2 : max(0, 同排元信息底部留白 - (标题单行 ? 1.5 : 0)))
                }
            }
            if let 保存错误 { 异常提示("标题保存失败 · \(保存错误)") }
            if 保存 != nil, let 状态 = 整理.标题建议列表[编号] {
                HStack(spacing: 8) {
                    Group {
                        switch 状态 {
                        case .生成中:
                            HStack(spacing: 6) {
                                TimelineView(.animation(paused: 减少动态效果)) { 时钟 in
                                    let 角度 = 时钟.date.timeIntervalSinceReferenceDate
                                        .truncatingRemainder(dividingBy: 0.8) / 0.8 * 360
                                    Circle().strokeBorder(Self.状态条边线色, lineWidth: 2)
                                        .overlay {
                                            Circle().inset(by: 1).trim(from: 0, to: 0.25)
                                                .stroke(Self.状态条蓝色, lineWidth: 2)
                                                .rotationEffect(.degrees(减少动态效果 ? -135 : 角度))
                                        }
                                }
                                    .frame(width: 12, height: 12)
                                    .accessibilityHidden(true)
                                Text("正在生成标题…")
                            }
                        case let .候选(候选标题):
                            Text(候选标题)
                                .fontWeight(.semibold)
                                .accessibilityLabel("AI 建议标题：\(候选标题)")
                        case let .失败(说明):
                            Text("生成失败，已保留原标题")
                                .foregroundStyle(Color(red: 150 / 255, green: 47 / 255, blue: 35 / 255))
                                .help(说明)
                        }
                    }
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .foregroundStyle(Self.状态条文字色)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 4) {
                        if case let .候选(标题) = 状态 {
                            Button("采用") {
                                if 提交(标题) { 整理.取消标题建议(编号: 编号) }
                            }
                            .buttonStyle(标题状态按钮样式(.采用))
                            .accessibilityLabel("采用建议标题")
                        } else if case .失败 = 状态 {
                            Button("重试") { 整理.生成标题(编号: 编号, 稿: 稿) }
                                .buttonStyle(标题状态按钮样式(.重试))
                        }
                        Button("取消") { 整理.取消标题建议(编号: 编号) }
                            .buttonStyle(标题状态按钮样式(.取消))
                    }
                    .fixedSize()
                }
                .padding(.leading, 10)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
                .background(Self.状态条底色, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7).strokeBorder(Self.状态条边线色)
                }
            }
        }
    }

    private var 元信息: some View {
        let 状态色 = switch 录音状态 {
        case "已整理": Color(red: 164 / 255, green: 224 / 255, blue: 172 / 255)
        case "待整理": Color(red: 243 / 255, green: 211 / 255, blue: 129 / 255)
        case "转录失败": 工作台配色.错误
        default: 工作台配色.次要文字
        }
        return (Text(录制信息) + Text("  • \(录音状态)").foregroundStyle(状态色))
            .font(.system(size: Self.元信息字号))
            .foregroundStyle(工作台配色.次要文字)
            .fixedSize(horizontal: false, vertical: true)
    }

    private struct 标题状态按钮样式: ButtonStyle {
        enum 类型 { case 采用, 重试, 取消 }

        let 类型值: 类型
        init(_ 类型值: 类型) { self.类型值 = 类型值 }

        func makeBody(configuration: Configuration) -> some View {
            按钮外观(类型值: 类型值, 配置: configuration)
        }

        private struct 按钮外观: View {
            let 类型值: 类型
            let 配置: Configuration
            @Environment(\.isEnabled) private var 可用
            @State private var 悬停 = false

            var body: some View {
                let 圆角 = RoundedRectangle(cornerRadius: 7)
                配置.label
                    .font(.system(size: 13))
                    .foregroundStyle(文字色)
                    .padding(.horizontal, 类型值 == .采用 ? 7 : 8)
                    .frame(minHeight: 28)
                    .background(底色, in: 圆角)
                    .overlay {
                        if 类型值 == .重试 { 圆角.strokeBorder(状态条边线色) }
                    }
                    .contentShape(圆角)
                    .opacity(可用 ? 1 : 0.5)
                    .onHover { 悬停 = $0 }
            }

            private var 文字色: Color {
                switch 类型值 {
                case .采用: .white
                case .重试: 状态条文字色
                case .取消: 悬停 || 配置.isPressed
                    ? 状态条文字色 : Color(red: 89 / 255, green: 103 / 255, blue: 122 / 255)
                }
            }

            private var 底色: Color {
                let 高亮 = 悬停 || 配置.isPressed
                switch 类型值 {
                case .采用: return 高亮 ? Color(red: 20 / 255, green: 77 / 255, blue: 172 / 255) : 状态条蓝色
                case .重试: return 高亮 ? Color(red: 244 / 255, green: 247 / 255, blue: 252 / 255) : .white
                case .取消: return 高亮 ? Color(red: 232 / 255, green: 241 / 255, blue: 255 / 255) : .clear
                }
            }
        }
    }

    private var 输入框: some View {
        let 序号 = 退出编辑序号
        return 录音标题输入框(输入: 标题输入, 字体: 标题字体, 退出编辑序号: 序号, 提交: { 文字, 离开 in
            // 同一个点击可能既触发失焦，又触发保存按钮。已提交的草稿无需再保存。
            guard 序号 == 退出编辑序号 else { return }
            提交(文字, 离开: 离开)
        }, 恢复: 恢复标题, 编辑状态变化: { 正在编辑标题 = $0 })
    }

    private func 恢复标题() -> String {
        草稿 = nil
        保存错误 = nil
        return 标题
    }

    private var 操作: some View {
        HStack(spacing: 6) {
            let 显示勾选 = 草稿.map { 规范化($0) != 标题 } ?? false
            if 显示勾选 || 稿?.有文字 == true {
                Button {
                    if let 草稿 { 提交(草稿) }
                } label: {
                    界面图标.勾选.图像()
                        .frame(width: 30, height: 30)
                        .foregroundStyle(工作台配色.强调)
                        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(工作台配色.边线))
                        .opacity(显示勾选 ? 1 : 0.5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("保存标题")
                .help("保存标题（回车）")
                .disabled(!显示勾选)
                .allowsHitTesting(显示勾选)
                .accessibilityHidden(!显示勾选)
            }
            if 稿?.有文字 == true {
                Button { 整理.生成标题(编号: 编号, 稿: 稿) } label: {
                    HStack(spacing: 6) {
                        界面图标.闪光.图像()
                        Text("AI 生成")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(工作台配色.强调)
                .opacity(整理.标题建议列表[编号] == nil ? 1 : 0.5)
                .fixedSize()
                .disabled(整理.标题建议列表[编号] != nil)
                .accessibilityLabel("AI 生成标题")
            }
        }
    }

    @discardableResult
    private func 提交(_ 文字: String, 离开: Bool = false) -> Bool {
        guard let 保存 else { return false }
        let 新标题 = 规范化(文字)
        do {
            if 新标题 != 标题 && !(离开 && 新标题.isEmpty) { try 保存(新标题) }
            _ = 恢复标题()
            if !离开 { 退出编辑序号 += 1 }
            return true
        } catch {
            草稿 = 文字
            保存错误 = String(describing: error)
            return false
        }
    }

    private func 规范化(_ 文字: String) -> String {
        文字.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private struct 录音标题输入框: NSViewRepresentable {
    private static let 换行样式: NSParagraphStyle = {
        let 样式 = NSMutableParagraphStyle()
        样式.lineBreakMode = .byWordWrapping
        return 样式
    }()
    @Binding var 输入: String
    let 字体: NSFont
    let 退出编辑序号: Int
    let 提交: (String, Bool) -> Void
    let 恢复: () -> String
    let 编辑状态变化: (Bool) -> Void

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField()
        输入框.font = 字体
        输入框.setAccessibilityLabel("录音标题")
        输入框.placeholderString = "输入标题"
        输入框.isBordered = false
        输入框.focusRingType = .none
        输入框.drawsBackground = false
        输入框.cell?.wraps = true
        输入框.cell?.isScrollable = false
        输入框.lineBreakMode = .byWordWrapping
        输入框.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        输入框.delegate = context.coordinator
        输入框.stringValue = 输入
        context.coordinator.监听标题外点击(输入框)
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        let 协调 = context.coordinator
        let 退出编辑 = 协调.视图.退出编辑序号 != 退出编辑序号
        协调.视图 = self
        输入框.isEnabled = context.environment.isEnabled
        if 输入框.font != 字体 { 输入框.font = 字体 }
        let 编辑器 = 输入框.currentEditor() as? NSTextView
        if 退出编辑, let 编辑器 {
            // 等本轮视图更新结束，再结束 AppKit 的编辑会话。
            DispatchQueue.main.async { [weak 输入框, weak 编辑器] in
                guard let 输入框, let 编辑器, 输入框.currentEditor() === 编辑器 else { return }
                协调.退出编辑(输入框)
            }
        }
        guard 编辑器?.hasMarkedText() != true, 输入框.stringValue != 输入 else { return }
        输入框.stringValue = 输入
        if let 编辑器, 编辑器.string != 输入 { 编辑器.string = 输入 }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        let 宽度 = min(486, max(1, proposal.width ?? 486))
        let 文字 = 输入.isEmpty ? "输入标题" : 输入
        return CGSize(width: 宽度, height: context.coordinator.测量高度(文字, 宽度: 宽度, 字体: 字体))
    }

    fileprivate static func 测量高度(_ 文字: String, 宽度: CGFloat, 字体: NSFont) -> CGFloat {
        let 文字高度 = (文字 as NSString).boundingRect(
            with: CGSize(width: max(1, 宽度 - 4), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: 字体, .paragraphStyle: 换行样式]
        ).height
        return max(34, ceil(文字高度) + 4)
    }

    func makeCoordinator() -> 协调器 { 协调器(self) }

    static func dismantleNSView(_ 输入框: NSTextField, coordinator: 协调器) {
        if let 监听 = coordinator.鼠标监听 { NSEvent.removeMonitor(监听) }
        // 切换录音时，详情可能先被 SwiftUI 移除。
        if let 编辑器 = 输入框.currentEditor() { coordinator.离开时保存(编辑器.string) }
    }

    @MainActor
    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 录音标题输入框
        var 鼠标监听: Any?
        private var 主动退出 = false
        private var 已处理离开 = false
        private var 测量文字 = ""
        private var 测量字体: NSFont?
        private var 标题高度: [CGFloat: CGFloat] = [:]

        init(_ 视图: 录音标题输入框) { self.视图 = 视图 }

        func 测量高度(_ 文字: String, 宽度: CGFloat, 字体: NSFont) -> CGFloat {
            if 测量字体 != 字体 || !测量文字.utf16.elementsEqual(文字.utf16) {
                测量文字 = 文字
                测量字体 = 字体
                标题高度.removeAll(keepingCapacity: true)
            }
            if let 高度 = 标题高度[宽度] { return 高度 }

            let 高度 = 录音标题输入框.测量高度(文字, 宽度: 宽度, 字体: 字体)
            // 拖动时可重复请求同一宽度；限制长期累积的尺寸数量。
            if 标题高度.count >= 512 { 标题高度.removeAll(keepingCapacity: true) }
            标题高度[宽度] = 高度
            return 高度
        }

        func controlTextDidBeginEditing(_ 通知: Notification) {
            已处理离开 = false
            视图.编辑状态变化(true)
        }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  (输入框.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            视图.输入 = 输入框.stringValue
        }

        func 监听标题外点击(_ 输入框: NSTextField) {
            鼠标监听 = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak 输入框] 事件 in
                let 窗口编号 = 事件.windowNumber
                let 点击 = 事件.locationInWindow
                MainActor.assumeIsolated {
                    guard let 输入框, let 窗口 = 输入框.window, 窗口编号 == 窗口.windowNumber,
                          let 编辑器 = 输入框.currentEditor(), 窗口.firstResponder === 编辑器,
                          !输入框.bounds.contains(输入框.convert(点击, from: nil))
                    else { return }
                    // 空白和部分 SwiftUI 按钮不接管焦点。先让原点击完成。
                    DispatchQueue.main.async { [weak 输入框, weak 编辑器] in
                        guard let 输入框, let 编辑器, 输入框.currentEditor() === 编辑器,
                              输入框.window?.firstResponder === 编辑器 else { return }
                        输入框.window?.makeFirstResponder(nil)
                    }
                }
                return 事件
            }
        }

        func 退出编辑(_ 输入框: NSTextField) {
            主动退出 = true
            输入框.window?.makeFirstResponder(nil)
            主动退出 = false
        }

        func 离开时保存(_ 文字: String) {
            guard !已处理离开 else { return }
            已处理离开 = true
            let 提交 = 视图.提交
            DispatchQueue.main.async { 提交(文字, true) }
        }

        func controlTextDidEndEditing(_ 通知: Notification) {
            视图.编辑状态变化(false)
            guard !主动退出, let 输入框 = 通知.object as? NSTextField else { return }
            离开时保存(输入框.stringValue)
        }

        func control(_ 控件: NSControl, textView: NSTextView, doCommandBy 指令: Selector) -> Bool {
            guard let 输入框 = 控件 as? NSTextField, !textView.hasMarkedText() else { return false }
            switch 指令 {
            case #selector(NSResponder.insertNewline(_:)):
                视图.提交(textView.string, false)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                let 原标题 = 视图.恢复()
                textView.string = 原标题
                控件.stringValue = 原标题
                退出编辑(输入框)
                return true
            default:
                return false
            }
        }
    }
}
