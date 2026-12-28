import SoundcoreKit
import SwiftUI

struct 录音标签选择器: View {
    let 整理: 整理控制器
    let 键: 整理控制器.键
    let 录音名: String
    let 可用尺寸: CGSize
    let 关闭: () -> Void
    @State private var 搜索 = ""
    @State private var 错误: String?
    @State private var 反馈: String?
    @State private var 显示建议 = false
    @State private var 建议: [String] = []
    @State private var 建议中 = false
    @State private var 高亮: String?
    @State private var 悬停: String?
    @FocusState private var 搜索聚焦: Bool

    private let 次要色 = 工作台配色.次要文字
    private let 辅助操作色 = 工作台配色.辅助操作
    private let 边线色 = 工作台配色.边线
    private var 摘要样式: Bool { 键.类型 == .摘要 }
    private var 行高: CGFloat { 摘要样式 ? 39 : 36 }
    private var 圆角: CGFloat { 摘要样式 ? 16 : 14 }
    private var 输入: String {
        搜索.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping
    }

    var body: some View {
        let 已选 = Set(整理.标签(键))
        let 已选标识 = Set(已选.map(整理.标签标识))
        let 输入标识 = 整理.标签标识(搜索)
        let 目录 = 整理.标签目录
        let 匹配 = 目录.filter { 输入标识.isEmpty || 整理.标签标识($0).contains(输入标识) }
        let 选项 = 匹配.filter { 已选标识.contains(整理.标签标识($0)) }
            + 匹配.filter { !已选标识.contains(整理.标签标识($0)) }
        let 同名 = 目录.first { 整理.标签标识($0) == 输入标识 }
        let 新建 = !输入.isEmpty && 输入.count <= 5 && 同名 == nil
        let 可选 = 选项 + (新建 ? [输入] : [])
        let 可用建议 = 建议.filter { !已选标识.contains(整理.标签标识($0)) }

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("\(键.类型.显示名称)标签 · \(录音名)")
                    .font(.custom("PingFang SC", size: 摘要样式 ? 17 : 16).weight(.semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if 摘要样式 {
                    Button(action: 关闭) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12))
                            .foregroundStyle(工作台配色.次级正文)
                            .frame(width: 33, height: 33)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .弹窗键盘按钮(执行: 关闭)
                    .modifier(设置焦点线())
                    .accessibilityLabel("关闭")
                }
            }
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 16))

            HStack(spacing: 6) {
                TextField("搜索或新建标签", text: Binding(get: { 搜索 }, set: { 新值 in
                    guard 新值 != 搜索 else { return }
                    搜索 = 新值
                    反馈 = nil
                }), prompt: Text("搜索或新建标签").foregroundStyle(次要色))
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 摘要样式 ? 12 : 8)
                    .frame(height: 摘要样式 ? 41 : 34)
                    .弹窗焦点边线(搜索聚焦, 圆角: 摘要样式 ? 8 : 7, 边框: 边线色)
                    .focused($搜索聚焦)
                    .onChange(of: 搜索) { 高亮 = nil }
                    .onSubmit {
                        if let 名称 = 高亮 ?? 同名 ?? (新建 ? 输入 : 选项.first) {
                            切换(名称, 清空搜索: 新建 && 名称 == 输入)
                        }
                    }
                    .onKeyPress(.downArrow) { 移动(1, 可选); return .handled }
                    .onKeyPress(.upArrow) { 移动(-1, 可选); return .handled }
                Button(action: 切换推荐) {
                    HStack(spacing: 7) {
                        if 摘要样式 { 界面图标.闪光.图像(19) }
                        Text(摘要样式 ? "AI 推荐" : "✦ AI 推荐")
                    }
                    .font(摘要样式 ? .system(size: 12, weight: .semibold) : nil)
                    .padding(.horizontal, 摘要样式 ? 11 : 9)
                    .frame(height: 摘要样式 ? 41 : 34)
                    .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线色).allowsHitTesting(false) }
                }
                .buttonStyle(.plain)
                .弹窗键盘按钮(执行: 切换推荐)
                .modifier(设置焦点线())
                .fixedSize()
                .foregroundStyle(摘要样式 ? 工作台配色.正文 : 辅助操作色)
            }
            .padding(.horizontal, 16)
            .padding(.top, 摘要样式 ? 0 : 8)
            .padding(.bottom, 摘要样式 ? 9 : 18)

            ScrollViewReader { 代理 in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("标签选择器顶部").accessibilityHidden(true)
                        if 可选.isEmpty {
                            Text("没有匹配的标签")
                                .font(.system(size: 13))
                                .foregroundStyle(次要色)
                                .padding(8)
                        }
                        ForEach(可选, id: \.self) { 名称 in
                            let 新标签 = 新建 && 名称 == 输入
                            let 已添加 = 已选标识.contains(整理.标签标识(名称))
                            选项行(名称, 标题: 新标签 ? "＋ 新建并添加「\(名称)」" : 名称,
                                已添加: 新标签 ? nil : 已添加)
                        }
                    }
                    .padding(.horizontal, 摘要样式 ? 16 : 10)
                    .padding(.bottom, 摘要样式 ? 0 : 10)
                }
                .onChange(of: 高亮) { _, 当前 in
                    if let 当前 { 代理.scrollTo(当前) }
                }
                .onChange(of: 搜索) { 代理.scrollTo("标签选择器顶部", anchor: .top) }
            }
            .frame(height: min(摘要样式 ? 234 : 225, max(行高, 可用尺寸.height - 230)))

            if 显示建议 {
                边线色.frame(height: 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI 建议").fontWeight(.semibold)
                    if 建议中 {
                        ProgressView().controlSize(.small).accessibilityLabel("正在推荐标签")
                    } else if 可用建议.isEmpty && 错误 == nil {
                        Text("没有待添加的建议").foregroundStyle(次要色)
                    } else {
                        HStack(spacing: 4) {
                            ForEach(可用建议, id: \.self) { 名称 in
                                Button {
                                    切换(名称, 清空搜索: true)
                                } label: {
                                    Text("＋ \(名称)\(目录.contains(名称) ? "" : " · 新建")")
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 7))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 7).strokeBorder(边线色).allowsHitTesting(false)
                                        }
                                }
                                .buttonStyle(.plain)
                                .弹窗键盘按钮 { 切换(名称, 清空搜索: true) }
                                .modifier(设置焦点线())
                                .foregroundStyle(辅助操作色)
                            }
                        }
                    }
                }
                .font(.custom("PingFang SC", size: 12))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .fixedSize(horizontal: false, vertical: true)
            }

            if !摘要样式 {
                边线色.frame(height: 1).accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                Text(错误 ?? 反馈 ?? (输入.count > 5 ? "标签名称最多 5 个字" : "已添加 \(已选.count) 个标签"))
                    .font(.custom("PingFang SC", size: 12))
                    .foregroundStyle(错误 == nil ? 次要色 : 设置配色.警示文字)
                    .frame(minHeight: 19)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: 关闭) {
                    Text("完成")
                        .font(摘要样式 ? .system(size: 12, weight: .semibold) : nil)
                        .foregroundStyle(摘要样式 ? 工作台配色.强调前景 : 工作台配色.正文)
                        .padding(.horizontal, 摘要样式 ? 11 : 9)
                        .frame(height: 摘要样式 ? 34 : 32)
                        .background(摘要样式 ? 工作台配色.强调 : 工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(摘要样式 ? .clear : 边线色)
                                .allowsHitTesting(false)
                        }
                }
                .buttonStyle(.plain)
                .弹窗键盘按钮(执行: 关闭)
                .modifier(设置焦点线())
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.top, 摘要样式 ? 14 : 8)
            .padding(.bottom, 摘要样式 ? 16 : 8)
        }
        .font(.custom("PingFang SC", size: 14))
        .foregroundStyle(工作台配色.正文)
        .padding(1)
        .frame(width: min(摘要样式 ? 540 : 422, max(0, 可用尺寸.width - 28)))
        .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 圆角))
        .overlay { RoundedRectangle(cornerRadius: 圆角).strokeBorder(边线色).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.25), radius: 30, y: 20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(键.类型.显示名称)标签")
        .onKeyPress(.escape) {
            关闭()
            return .handled
        }
        .onAppear {
            DispatchQueue.main.async { 搜索聚焦 = true }
        }
        .task(id: 显示建议) {
            guard 显示建议 else { return }
            建议中 = true
            建议 = []
            错误 = nil
            defer { if !Task.isCancelled { 建议中 = false } }
            do {
                let 候选 = try await 整理.推荐标签(键)
                if !Task.isCancelled { 建议 = 候选 }
            } catch {
                if !Task.isCancelled { 错误 = "标签推荐失败 · \(error.localizedDescription)" }
            }
        }
    }

    private func 选项行(_ 名称: String, 标题: String, 已添加: Bool?) -> some View {
        Button { 切换(名称, 清空搜索: 已添加 == nil) } label: {
            HStack(spacing: 8) {
                Text(标题)
                Spacer()
                if let 已添加 {
                    if 摘要样式 {
                        Image(systemName: 已添加 ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(已添加 ? 工作台配色.强调 : 次要色)
                            .frame(width: 20)
                            .accessibilityHidden(true)
                    } else {
                        Text(已添加 ? "✓ 已添加" : "添加")
                            .font(.custom("PingFang SC", size: 12))
                            .foregroundStyle(已添加 ? 工作台配色.强调 : 次要色)
                    }
                }
            }
            .padding(.horizontal, 摘要样式 ? 1 : 10)
            .frame(height: 行高)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if 摘要样式 {
                    边线色.frame(height: 1).allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮 { 切换(名称, 清空搜索: 已添加 == nil) }
        .background(高亮 == 名称 || 悬停 == 名称
                    ? 工作台配色.选中 : .clear, in: RoundedRectangle(cornerRadius: 7))
        .modifier(设置焦点线())
        .onHover { 正在悬停 in
            if 正在悬停 { 悬停 = 名称 }
            else if 悬停 == 名称 { 悬停 = nil }
        }
        .accessibilityAddTraits(已添加 == true ? .isSelected : [])
    }

    private func 切换推荐() {
        反馈 = nil
        错误 = nil
        显示建议.toggle()
    }

    private func 移动(_ 偏移: Int, _ 选项: [String]) {
        guard !选项.isEmpty else { return }
        let 位置 = 高亮.flatMap { 选项.firstIndex(of: $0) } ?? -1
        let 下一个 = 位置 + 偏移
        if 选项.indices.contains(下一个) { 高亮 = 选项[下一个] }
        else if 下一个 < 0 { 高亮 = nil }
    }

    private func 切换(_ 名称: String, 清空搜索: Bool) {
        do {
            let 标识 = 整理.标签标识(名称)
            let 原先已添加 = 整理.标签(键).contains { 整理.标签标识($0) == 标识 }
            try 整理.切换标签(名称, 于: 键)
            if 清空搜索 { 搜索 = "" }
            高亮 = nil
            错误 = nil
            反馈 = 原先已添加 ? "已移除「\(名称)」" : "已添加「\(名称)」"
        } catch { 错误 = error.localizedDescription }
    }
}
