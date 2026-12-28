import SwiftUI

struct 录音标签栏: View {
    let 标签: [String]
    let 选择器已打开: Bool
    let 打开标签: (String) -> Void
    let 编辑标签: () -> Void
    let 入口已消失: () -> Void
    private enum 入口: Hashable { case 添加, 更多 }
    @FocusState private var 聚焦: 入口?
    @State private var 打开的入口: 入口 = .添加

    var body: some View {
        标签换行布局 { 标签按钮 }
        .onChange(of: 选择器已打开) { _, 已打开 in
            if !已打开 {
                DispatchQueue.main.async {
                    if !选择器已打开 {
                        if 打开的入口 == .更多 && 标签.count <= 3 {
                            入口已消失()
                        } else {
                            聚焦 = 打开的入口
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var 标签按钮: some View {
        ForEach(Array(标签.prefix(3)), id: \.self) { 名称 in
            Button(名称) { 打开标签(名称) }
                .buttonStyle(标签按钮样式())
        }
        if 标签.count > 3 {
            Button("+\(标签.count - 3)") {
                打开(.更多)
            }
                .buttonStyle(标签按钮样式())
                .弹窗键盘按钮 { 打开(.更多) }
                .focused($聚焦, equals: .更多)
                .accessibilityLabel("查看全部 \(标签.count) 个标签")
        }
        Button("+ 标签") {
            打开(.添加)
        }
            .buttonStyle(标签按钮样式(编辑入口: true))
            .弹窗键盘按钮 { 打开(.添加) }
            .focused($聚焦, equals: .添加)
            .accessibilityLabel("添加或管理标签")
    }

    private func 打开(_ 入口: 入口) {
        打开的入口 = 入口
        编辑标签()
    }

    private struct 标签按钮样式: ButtonStyle {
        var 编辑入口 = false

        func makeBody(configuration: Configuration) -> some View {
            let 背景 = 编辑入口 ? 工作台配色.控件 : 工作台配色.选中
            configuration.label
                .font(.system(size: 12, weight: 编辑入口 ? .semibold : .bold))
                .foregroundStyle(编辑入口 ? 工作台配色.次级正文 : 工作台配色.辅助操作)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 编辑入口 ? 31 : 29)
                .background(背景.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
                .overlay { Capsule().strokeBorder(编辑入口 ? 工作台配色.边线 : .clear) }
                .contentShape(Capsule())
        }
    }

    private struct 标签换行布局: Layout {
        private let 间距: CGFloat = 6

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let 位置 = 排列(subviews, 宽度: proposal.width ?? .infinity)
            return CGSize(width: 位置.map(\.maxX).max() ?? 0,
                          height: 位置.map(\.maxY).max() ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for (标签, 位置) in zip(subviews, 排列(subviews, 宽度: bounds.width)) {
                标签.place(at: CGPoint(x: bounds.minX + 位置.minX, y: bounds.minY + 位置.minY),
                         anchor: .topLeading, proposal: ProposedViewSize(位置.size))
            }
        }

        private func 排列(_ 标签组: Subviews, 宽度: CGFloat) -> [CGRect] {
            let 尺寸 = 标签组.map { $0.sizeThatFits(.unspecified) }
            let 行高 = 尺寸.map(\.height).max() ?? 0
            var x: CGFloat = 0
            var y: CGFloat = 0
            return 尺寸.map { 大小 in
                if x > 0 && x + 大小.width > 宽度 {
                    x = 0
                    y += 行高 + 间距
                }
                let 位置 = CGRect(x: x, y: y + (行高 - 大小.height) / 2,
                                width: 大小.width, height: 大小.height)
                x += 大小.width + 间距
                return 位置
            }
        }
    }
}
