import SwiftUI

struct 录音匣弹窗层<内容: View>: View {
    var 备份锚点: Anchor<CGRect>?
    var 顶部居中 = false
    var 点击背景: (() -> Void)?
    @ViewBuilder var 内容视图: (CGFloat) -> 内容

    @Environment(\.accessibilityReduceMotion) private var 减少动态效果
    @State private var 已进入 = false

    var body: some View {
        GeometryReader { 几何 in
            let 锚点 = 备份锚点.map { 几何[$0] }
            let 顶部 = 锚点.map { $0.maxY + 8 } ?? min(72, max(12, 几何.size.height * 0.09))
            let 可用高度 = max(0, 几何.size.height - (锚点 != nil || 顶部居中 ? 顶部 : 12) - 12)
            let 对齐: Alignment = 锚点 != nil ? .topTrailing : (顶部居中 ? .top : .center)
            ZStack(alignment: 对齐) {
                Color(red: 8 / 255, green: 10 / 255, blue: 21 / 255)
                    .opacity(0.5)
                    .ignoresSafeArea()
                    .onTapGesture { 点击背景?() }
                    .accessibilityHidden(true)

                内容视图(可用高度)
                    .environment(\.colorScheme, .light)
                    .tint(备份配色.蓝色)
                    .focusSection()
                    .accessibilityAddTraits(.isModal)
                    .opacity(减少动态效果 || 已进入 ? 1 : 0.6)
                    .offset(y: 减少动态效果 || 已进入 ? 0 : 4)
                    .padding(.top, 锚点 != nil || 顶部居中 ? 顶部 : 0)
                    .padding(.trailing, 锚点.map { 几何.size.width - $0.maxX } ?? 0)
            }
        }
        .task {
            guard !已进入 else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(减少动态效果 ? nil : .easeOut(duration: 0.2)) {
                已进入 = true
            }
        }
    }
}

extension View {
    func 弹窗键盘按钮(执行: @escaping () -> Void) -> some View {
        modifier(弹窗键盘激活(执行: 执行))
    }
}

private struct 弹窗键盘激活: ViewModifier {
    @Environment(\.isEnabled) private var 可操作
    let 执行: () -> Void

    func body(content: Content) -> some View {
        content
            .focusable(可操作)
            .onKeyPress(.space, phases: .down) { _ in
                guard 可操作 else { return .ignored }
                执行()
                return .handled
            }
    }
}
