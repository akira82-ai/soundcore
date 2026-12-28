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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { 标签按钮 }.fixedSize()
            VStack(alignment: .leading, spacing: 5) { 标签按钮 }
        }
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
                .foregroundStyle(编辑入口 ? 工作台配色.正文 : 工作台配色.辅助操作)
                .lineLimit(1)
                .padding(.horizontal, 编辑入口 ? 11 : 10)
                .frame(height: 编辑入口 ? 34 : 29)
                .background(背景.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
                .overlay { Capsule().strokeBorder(编辑入口 ? 工作台配色.边线 : .clear) }
                .contentShape(Capsule())
        }
    }
}
