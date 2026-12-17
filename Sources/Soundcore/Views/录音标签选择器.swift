import SoundcoreKit
import SwiftUI

struct 录音标签选择器: View {
    let 整理: 整理控制器
    let 键: 整理控制器.键
    @State private var 搜索 = ""
    @State private var 错误: String?
    @State private var 显示建议 = false
    @State private var 建议: [String] = []
    @State private var 建议中 = false
    @State private var 高亮: String?
    @FocusState private var 搜索聚焦: Bool

    private var 输入: String { 搜索.trimmingCharacters(in: .whitespacesAndNewlines) }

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

        VStack(alignment: .leading, spacing: 8) {
            Text("管理\(键.类型.rawValue)标签").font(.headline)
            HStack {
                TextField("搜索或新建标签", text: $搜索)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 8)
                    .frame(height: 34)
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary).allowsHitTesting(false) }
                    .focused($搜索聚焦)
                    .onChange(of: 搜索) { 高亮 = nil }
                    .onSubmit {
                        if let 名称 = 高亮 ?? 同名 ?? (新建 ? 输入 : 选项.first) { 切换(名称) }
                    }
                    .onKeyPress(.downArrow) { 移动(1, 可选); return .handled }
                    .onKeyPress(.upArrow) { 移动(-1, 可选); return .handled }
                Button { 显示建议.toggle() } label: {
                    Text("✦ AI 推荐")
                        .padding(.horizontal, 9)
                        .frame(height: 34)
                        .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary).allowsHitTesting(false) }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            ScrollViewReader { 代理 in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        Color.clear.frame(height: 0).id("标签选择器顶部").accessibilityHidden(true)
                        ForEach(选项, id: \.self) { 名称 in
                            let 已添加 = 已选标识.contains(整理.标签标识(名称))
                            选项行(名称, 标题: 名称, 尾部: 已添加 ? "✓ 已添加" : "添加")
                                .accessibilityAddTraits(已添加 ? .isSelected : [])
                        }
                        if 新建 { 选项行(输入, 标题: "＋ 新建并添加「\(输入)」", 尾部: "").id(输入) }
                    }
                }
                .onChange(of: 高亮) { _, 当前 in
                    if let 当前 { 代理.scrollTo(当前) }
                }
                .onChange(of: 搜索) { 代理.scrollTo("标签选择器顶部", anchor: .top) }
            }
            .frame(maxHeight: 225)
            if 显示建议 {
                Text("AI 建议").font(.caption).foregroundStyle(.secondary)
                if 建议中 { ProgressView().controlSize(.small) }
                else if 可用建议.isEmpty && 错误 == nil { Text("没有待添加的建议").font(.caption) }
                ForEach(可用建议, id: \.self) { 名称 in
                    Button("＋ \(名称)\(目录.contains(名称) ? "" : " · 新建")") {
                        切换(名称)
                    }
                }
            }
            Text(错误 ?? (输入.count > 5 ? "标签名称最多 5 个字" : "已添加 \(已选.count) 个标签"))
                .font(.caption).foregroundStyle(错误 == nil ? Color.secondary : .red)
        }
        .padding(12)
        .frame(width: 300)
        .onAppear { 搜索聚焦 = true }
        .task(id: 显示建议) {
            guard 显示建议 else { return }
            建议中 = true
            建议 = []
            错误 = nil
            defer { 建议中 = false }
            do {
                let 候选 = try await 整理.推荐标签(键)
                if !Task.isCancelled { 建议 = 候选 }
            } catch {
                if !Task.isCancelled { 错误 = "标签推荐失败 · \(error.localizedDescription)" }
            }
        }
    }

    private func 选项行(_ 名称: String, 标题: String, 尾部: String) -> some View {
        Button { 切换(名称) } label: {
            HStack {
                Text(标题)
                Spacer()
                Text(尾部).foregroundStyle(.secondary)
            }
            .padding(5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(高亮 == 名称 ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 4))
    }

    private func 移动(_ 偏移: Int, _ 选项: [String]) {
        guard !选项.isEmpty else { return }
        let 位置 = 高亮.flatMap { 选项.firstIndex(of: $0) } ?? (偏移 > 0 ? -1 : 选项.count)
        高亮 = 选项[(位置 + 偏移 + 选项.count) % 选项.count]
    }

    private func 切换(_ 名称: String) {
        do {
            try 整理.切换标签(名称, 于: 键)
            高亮 = nil
            错误 = nil
        } catch { 错误 = error.localizedDescription }
    }
}
