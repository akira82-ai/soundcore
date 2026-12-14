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
        .font(.caption)
        .popover(isPresented: $显示选择器, arrowEdge: .bottom) {
            录音标签选择器(整理: 整理, 键: 键)
        }
        .onChange(of: 键) { 显示选择器 = false }
    }

    @ViewBuilder
    private func 标签按钮(_ 标签: [String]) -> some View {
        ForEach(Array(标签.prefix(3)), id: \.self) { 名称 in
            Button("# \(名称)") { 打开标签(名称) }
                .buttonStyle(.bordered).controlSize(.small)
        }
        if 标签.count > 3 {
            Button("+\(标签.count - 3)") { 显示选择器 = true }
                .accessibilityLabel("查看全部 \(标签.count) 个标签")
        }
        Button(标签.isEmpty ? "＋ 添加标签" : "＋") { 显示选择器 = true }
            .accessibilityLabel("添加或管理标签")
    }
}
