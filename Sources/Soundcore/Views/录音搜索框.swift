import AppKit
import SwiftUI

struct 录音搜索框: NSViewRepresentable {
    @Binding var 输入: String
    let 提交: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField()
        let 提示 = "搜索录音和文字稿，按回车提交"
        输入框.placeholderAttributedString = NSAttributedString(
            string: 提示, attributes: [.foregroundColor: NSColor(工作台配色.次要文字)]
        )
        输入框.setAccessibilityLabel(提示)
        输入框.isBordered = false
        输入框.drawsBackground = false
        输入框.focusRingType = .default
        输入框.delegate = context.coordinator
        输入框.lineBreakMode = .byTruncatingTail
        输入框.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        context.coordinator.视图 = self
        输入框.isEnabled = context.environment.isEnabled
        if 输入框.stringValue != 输入,
           (输入框.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            输入框.stringValue = 输入
        }
    }

    func makeCoordinator() -> 协调器 { 协调器(self) }

    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 录音搜索框

        init(_ 视图: 录音搜索框) { self.视图 = 视图 }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  (输入框.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            视图.输入 = 输入框.stringValue
        }

        func control(_ 控件: NSControl, textView: NSTextView, doCommandBy 指令: Selector) -> Bool {
            guard 指令 == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() else { return false }
            视图.输入 = textView.string
            视图.提交()
            return true
        }
    }
}
