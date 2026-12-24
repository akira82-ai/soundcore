import SoundcoreKit
import SwiftUI

struct 全部录音标签: View {
    let 整理: 整理控制器
    let 标签: [String]
    let 计数: [String: Int]
    let 列表高度: CGFloat
    let 关闭: () -> Void
    let 查看: (String) -> Void
    let 删除完成: (Set<String>) -> Void

    @State private var 搜索 = ""
    @State private var 勾选: Set<String> = []
    @State private var 确认删除 = false
    @State private var 错误: String?
    @FocusState private var 搜索聚焦: Bool

    private let 次要色 = Color(red: 89 / 255, green: 103 / 255, blue: 122 / 255)
    private let 边框色 = Color(red: 218 / 255, green: 228 / 255, blue: 244 / 255)

    var body: some View {
        let 关键词 = 整理.标签标识(搜索)
        let 结果 = 标签.filter { 关键词.isEmpty || 整理.标签标识($0).contains(关键词) }
        VStack(spacing: 0) {
            HStack {
                Text("全部标签").font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("关闭", action: 关闭)
                    .buttonStyle(.plain)
                    .frame(width: 48, height: 32)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(边框色).allowsHitTesting(false) }
                    .弹窗键盘按钮(执行: 关闭)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 16))
            TextField("搜索标签", text: $搜索)
                .textFieldStyle(.plain)
                .padding(.horizontal, 8)
                .frame(height: 34)
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(搜索聚焦 ? 备份配色.蓝色 : 边框色, lineWidth: 搜索聚焦 ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .focused($搜索聚焦)
            HStack {
                Text("已选 \(勾选.count) 个").foregroundStyle(次要色)
                Spacer()
                Button("删除标签") { 确认删除 = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(red: 161 / 255, green: 39 / 255, blue: 34 / 255))
                    .opacity(勾选.isEmpty ? 0.5 : 1)
                    .弹窗键盘按钮 { 确认删除 = true }
                    .disabled(勾选.isEmpty)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            ScrollViewReader { 代理 in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("标签列表顶部").accessibilityHidden(true)
                        if 结果.isEmpty {
                            Text("没有匹配的标签").font(.system(size: 13)).foregroundStyle(次要色)
                                .padding(8)
                        }
                        ForEach(结果, id: \.self) { 名称 in 标签行(名称) }
                    }
                    .padding(.horizontal, 10)
                }
                .onChange(of: 搜索) { 代理.scrollTo("标签列表顶部", anchor: .top) }
                .frame(height: 列表高度)
            }
        }
        .padding(.bottom, 10)
        .frame(width: 422)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(边框色).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.22), radius: 30, y: 16)
        .accessibilityElement(children: .contain)
        .onAppear { DispatchQueue.main.async { 搜索聚焦 = true } }
        .alert("删除已选的 \(勾选.count) 个标签？", isPresented: $确认删除) {
            Button("取消", role: .cancel) { }
            Button("删除标签", role: .destructive, action: 删除)
        } message: {
            let 数量 = 整理.含标签的内容数(勾选)
            if 数量 > 0 { Text("将解除与 \(数量) 份内容的标签关联，录音、摘要和关键事项会保留。") }
        }
        .alert("删除标签失败", isPresented: Binding(
            get: { 错误 != nil }, set: { if !$0 { 错误 = nil } }
        )) {
            Button("好") { 错误 = nil }
        } message: {
            Text(错误 ?? "")
        }
    }

    private func 标签行(_ 名称: String) -> some View {
        let 数量 = 计数[整理.标签标识(名称), default: 0]
        let 已选 = Binding(get: { 勾选.contains(名称) },
                         set: { if $0 { 勾选.insert(名称) } else { 勾选.remove(名称) } })
        return HStack(spacing: 8) {
            Toggle(isOn: 已选) {
                Text(名称).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.checkbox)
            .弹窗键盘按钮 { 已选.wrappedValue.toggle() }
            Text(数量, format: .number)
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(次要色)
                .frame(minWidth: 28, alignment: .trailing)
            Button("查看内容") { 查看(名称) }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Color.accentColor)
                .frame(width: 56)
                .opacity(数量 > 0 ? 1 : 0)
                .弹窗键盘按钮 { 查看(名称) }
                .disabled(数量 == 0)
                .accessibilityHidden(数量 == 0)
                .accessibilityLabel("查看\(名称)的关联内容")
        }
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(勾选.contains(名称) ? Color(red: 232 / 255, green: 241 / 255, blue: 1) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
    }

    private func 删除() {
        do {
            try 整理.删除标签(勾选)
            删除完成(勾选)
            勾选.removeAll()
            搜索聚焦 = true
        } catch {
            self.错误 = error.localizedDescription
        }
    }
}
