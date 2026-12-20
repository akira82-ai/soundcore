import AppKit
import SoundcoreKit
import SwiftUI

struct 录音标题栏: View {
    let 标题: String
    let 编号: UInt32
    let 稿: 转录控制器.文字稿?
    let 整理: 整理控制器
    let 窄详情: Bool
    let 保存: (String) throws -> Void
    @State private var 草稿: String?
    @State private var 保存错误: String?
    @State private var 退出编辑序号 = 0

    private var 标题输入: Binding<String> {
        Binding(get: { 草稿 ?? 标题 }, set: { 草稿 = $0; 保存错误 = nil })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let 布局 = 窄详情 ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            布局 {
                输入框.frame(maxWidth: 486, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                操作.fixedSize()
            }
            if let 保存错误 { 异常提示("标题保存失败 · \(保存错误)") }
            if let 状态 = 整理.标题建议列表[编号] {
                HStack(spacing: 8) {
                    Group {
                        switch 状态 {
                        case .生成中:
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityHidden(true)
                                Text("正在生成标题…")
                            }
                        case let .候选(候选标题):
                            Text(候选标题)
                                .fontWeight(.semibold)
                                .accessibilityLabel("AI 建议标题：\(候选标题)")
                        case let .失败(说明):
                            Text("生成失败，已保留原标题")
                                .foregroundStyle(.red)
                                .help(说明)
                        }
                    }
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 4) {
                        if case let .候选(标题) = 状态 {
                            Button("采用") {
                                if 提交(标题) { 整理.取消标题建议(编号: 编号) }
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityLabel("采用建议标题")
                        } else if case .失败 = 状态 {
                            Button("重试") { 整理.生成标题(编号: 编号, 稿: 稿) }
                                .buttonStyle(.bordered)
                        }
                        Button("取消") { 整理.取消标题建议(编号: 编号) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(minHeight: 36)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary))
            }
        }
    }

    private var 输入框: some View {
        let 序号 = 退出编辑序号
        return 录音标题输入框(输入: 标题输入, 退出编辑序号: 序号, 提交: { 文字, 离开 in
            // 同一个点击可能既触发失焦，又触发保存按钮。已提交的草稿无需再保存。
            guard 序号 == 退出编辑序号 else { return }
            提交(文字, 离开: 离开)
        }, 恢复: 恢复标题)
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
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(.tint)
                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.tint.opacity(0.25)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("保存标题")
                .help("保存标题（回车）")
                .opacity(显示勾选 ? 1 : 0)
                .disabled(!显示勾选)
                .allowsHitTesting(显示勾选)
                .accessibilityHidden(!显示勾选)
            }
            if 稿?.有文字 == true {
                Button("AI 生成", systemImage: "sparkle") { 整理.生成标题(编号: 编号, 稿: 稿) }
                    .foregroundStyle(.tint)
                    .fixedSize()
                    .disabled(整理.标题建议列表[编号] != nil)
                    .accessibilityLabel("AI 生成标题")
            }
        }
    }

    @discardableResult
    private func 提交(_ 文字: String, 离开: Bool = false) -> Bool {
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
    @Binding var 输入: String
    let 退出编辑序号: Int
    let 提交: (String, Bool) -> Void
    let 恢复: () -> String

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField()
        输入框.font = NSFont(name: "PingFangSC-Semibold", size: 27) ?? .boldSystemFont(ofSize: 27)
        输入框.setAccessibilityLabel("录音标题")
        输入框.placeholderString = "输入标题"
        输入框.isBordered = false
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
        let 字体 = nsView.font ?? NSFont.boldSystemFont(ofSize: 27)
        return CGSize(width: 宽度, height: context.coordinator.测量高度(文字, 宽度: 宽度, 字体: 字体))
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
        private let 换行样式: NSParagraphStyle = {
            let 样式 = NSMutableParagraphStyle()
            样式.lineBreakMode = .byWordWrapping
            return 样式
        }()

        init(_ 视图: 录音标题输入框) { self.视图 = 视图 }

        func 测量高度(_ 文字: String, 宽度: CGFloat, 字体: NSFont) -> CGFloat {
            if 测量字体 != 字体 || !测量文字.utf16.elementsEqual(文字.utf16) {
                测量文字 = 文字
                测量字体 = 字体
                标题高度.removeAll(keepingCapacity: true)
            }
            if let 高度 = 标题高度[宽度] { return 高度 }

            let 文字高度 = (文字 as NSString).boundingRect(
                with: CGSize(width: max(1, 宽度 - 4), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: 字体, .paragraphStyle: 换行样式]
            ).height
            let 高度 = max(34, ceil(文字高度) + 4)
            // 拖动时可重复请求同一宽度；限制长期累积的尺寸数量。
            if 标题高度.count >= 512 { 标题高度.removeAll(keepingCapacity: true) }
            标题高度[宽度] = 高度
            return 高度
        }

        func controlTextDidBeginEditing(_ 通知: Notification) {
            已处理离开 = false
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
