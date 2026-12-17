import SoundcoreKit
import SwiftUI

struct 录音标签栏: View {
    let 整理: 整理控制器
    let 键: 整理控制器.键
    let 打开标签: (String) -> Void
    @State private var 显示选择器 = false

    var body: some View {
        let 标签 = 整理.标签(键)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { 标签按钮(标签) }.fixedSize()
            VStack(alignment: .leading, spacing: 5) { 标签按钮(标签) }
        }
        .popover(isPresented: $显示选择器, arrowEdge: .bottom) {
            录音标签选择器(整理: 整理, 键: 键)
        }
        .onChange(of: 键) { 显示选择器 = false }
    }

    @ViewBuilder
    private func 标签按钮(_ 标签: [String]) -> some View {
        ForEach(Array(标签.prefix(3)), id: \.self) { 名称 in
            Button(名称) { 打开标签(名称) }
                .buttonStyle(标签按钮样式(是标签: true))
        }
        if 标签.count > 3 {
            Button("+\(标签.count - 3)") { 显示选择器 = true }
                .buttonStyle(标签按钮样式())
                .accessibilityLabel("查看全部 \(标签.count) 个标签")
        }
        Button(标签.isEmpty ? "＋ 添加标签" : "＋") { 显示选择器 = true }
            .buttonStyle(标签按钮样式())
            .accessibilityLabel("添加或管理标签")
    }

    private struct 标签按钮样式: ButtonStyle {
        var 是标签 = false

        func makeBody(configuration: Configuration) -> some View {
            let 圆角 = RoundedRectangle(cornerRadius: 6)
            let 文字色 = 是标签 ? Color(red: 25 / 255, green: 74 / 255, blue: 148 / 255)
                : Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255)
            let 底色 = 是标签 ? Color(red: 237 / 255, green: 244 / 255, blue: 1) : .white
            let 边框色 = 是标签 ? Color(red: 224 / 255, green: 235 / 255, blue: 253 / 255)
                : Color(red: 224 / 255, green: 229 / 255, blue: 237 / 255)

            configuration.label
                .font(.system(size: 12))
                .foregroundStyle(文字色)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(底色.opacity(configuration.isPressed ? 0.6 : 1), in: 圆角)
                .overlay { 圆角.strokeBorder(边框色) }
                .contentShape(圆角)
        }
    }
}
