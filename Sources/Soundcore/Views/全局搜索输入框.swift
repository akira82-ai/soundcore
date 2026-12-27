import AppKit
import SwiftUI

struct 全局搜索输入框: NSViewRepresentable {
    @Binding var 输入: String
    @Binding var 已聚焦: Bool
    let 提交: (String) -> Void
    let 移动: (Int) -> Bool
    let 取消: () -> Void

    func makeCoordinator() -> 协调器 { 协调器(self) }

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField(string: 输入)
        输入框.placeholderString = "搜索标题、标签、摘要、关键事项或文字稿"
        输入框.setAccessibilityLabel("搜索内容，按回车提交")
        输入框.font = .systemFont(ofSize: 13)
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
            协调器?.视图.已聚焦 = 输入框.currentEditor() != nil
        }
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        context.coordinator.视图 = self
    }

    @MainActor
    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 全局搜索输入框

        init(_ 视图: 全局搜索输入框) { self.视图 = 视图 }

        func controlTextDidBeginEditing(_ 通知: Notification) { 视图.已聚焦 = true }
        func controlTextDidEndEditing(_ 通知: Notification) { 视图.已聚焦 = false }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  let 编辑器 = 输入框.currentEditor() as? NSTextView, !编辑器.hasMarkedText() else { return }
            视图.输入 = 编辑器.string
        }

        func control(_ 控件: NSControl, textView: NSTextView, doCommandBy 指令: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch 指令 {
            case #selector(NSResponder.insertNewline(_:)):
                if let 事件 = NSApp.currentEvent, 事件.type == .keyDown, 事件.isARepeat { return true }
                视图.输入 = textView.string
                视图.提交(textView.string)
                return true
            case #selector(NSResponder.moveDown(_:)):
                return 视图.移动(1)
            case #selector(NSResponder.moveUp(_:)):
                return 视图.移动(-1)
            case #selector(NSResponder.cancelOperation(_:)):
                视图.取消()
                return true
            default:
                return false
            }
        }
    }
}
