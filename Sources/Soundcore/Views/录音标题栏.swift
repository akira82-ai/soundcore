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
                VStack(alignment: .leading, spacing: 6) {
                    switch 状态 {
                    case .生成中:
                        ProgressView("正在生成标题…").controlSize(.small)
                    case let .候选(标题):
                        Text("AI 建议标题").font(.headline)
                        Text(标题).fixedSize(horizontal: false, vertical: true)
                    case let .失败(说明):
                        Text("标题生成失败 · \(说明)").fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        if case let .候选(标题) = 状态 {
                            Button("使用此标题") { 提交(标题) }
                        }
                        if case .失败 = 状态 {
                            Button("重试") { 整理.生成标题(编号: 编号, 稿: 稿) }
                        }
                        Button("取消") { 整理.取消标题建议(编号: 编号) }
                    }
                }
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var 输入框: some View {
        录音标题输入框(输入: 标题输入, 提交: { 提交(标题输入.wrappedValue) }, 恢复: {
            草稿 = nil
            保存错误 = nil
            return 标题
        })
    }

    private var 操作: some View {
        HStack(spacing: 6) {
            if let 草稿, 规范化(草稿) != 标题 {
                Button { 提交(草稿) } label: {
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

    private func 提交(_ 文字: String) {
        let 新标题 = 规范化(文字)
        guard 新标题 != 标题 else { 草稿 = nil; return }
        do {
            try 保存(新标题)
            草稿 = nil
            保存错误 = nil
            整理.取消标题建议(编号: 编号)
        } catch { 保存错误 = String(describing: error) }
    }

    private func 规范化(_ 文字: String) -> String {
        文字.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private struct 录音标题输入框: NSViewRepresentable {
    @Binding var 输入: String
    let 提交: () -> Void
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
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        context.coordinator.视图 = self
        let 编辑器 = 输入框.currentEditor() as? NSTextView
        guard 编辑器?.hasMarkedText() != true, 输入框.stringValue != 输入 else { return }
        输入框.stringValue = 输入
        if let 编辑器, 编辑器.string != 输入 { 编辑器.string = 输入 }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        let 宽度 = min(486, max(1, proposal.width ?? 486))
        let 文字 = 输入.isEmpty ? "输入标题" : 输入
        let 样式 = NSMutableParagraphStyle()
        样式.lineBreakMode = .byWordWrapping
        let 高度 = (文字 as NSString).boundingRect(
            with: CGSize(width: max(1, 宽度 - 4), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: nsView.font ?? NSFont.boldSystemFont(ofSize: 27), .paragraphStyle: 样式]
        ).height
        return CGSize(width: 宽度, height: max(34, ceil(高度) + 4))
    }

    func makeCoordinator() -> 协调器 { 协调器(self) }

    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 录音标题输入框

        init(_ 视图: 录音标题输入框) { self.视图 = 视图 }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  (输入框.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            视图.输入 = 输入框.stringValue
        }

        func control(_ 控件: NSControl, textView: NSTextView, doCommandBy 指令: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch 指令 {
            case #selector(NSResponder.insertNewline(_:)):
                视图.输入 = textView.string
                视图.提交()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                let 原标题 = 视图.恢复()
                textView.string = 原标题
                控件.stringValue = 原标题
                return true
            default:
                return false
            }
        }
    }
}
