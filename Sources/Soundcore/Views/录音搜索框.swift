import AppKit
import SoundcoreKit
import SwiftUI

struct 录音搜索框: View {
    private static let 结果行高度: CGFloat = 56

    private struct 查询: Equatable {
        let 关键词: String
        let 录音: [本机录音库.条目]
        let 整理版本: Int
        let 文字稿版本: Int
    }

    let 控制器: 录音匣控制器
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 高度: CGFloat
    let 关闭: () -> Void
    let 打开: (全局搜索.命中, String) -> Void

    @State private var 输入 = ""
    @State private var 已提交 = ""
    @State private var 已返回: 查询?
    @State private var 等待: 查询?
    @State private var 结果: [全局搜索.命中] = []
    @State private var 当前项: Int?
    @State private var 搜索聚焦 = false

    private var 当前查询: 查询 {
        let 录音 = 控制器.所有录音
        return 查询(关键词: 已提交, 录音: 已提交.isEmpty ? Array(录音.prefix(20)) : 录音,
                  整理版本: 已提交.isEmpty ? 0 : 整理.搜索版本,
                  文字稿版本: 已提交.isEmpty ? 0 : 转录.搜索版本)
    }

    var body: some View {
        let 查询 = 当前查询
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("搜索全部内容").font(.system(size: 17, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: 关闭) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .弹窗键盘按钮(执行: 关闭)
                    .modifier(设置焦点线(圆角: 4))
                    .accessibilityLabel("关闭搜索")
            }
            .frame(height: 26)
            .padding(.bottom, 3)
            HStack(spacing: 6) {
                全局搜索输入框(输入: $输入, 已聚焦: $搜索聚焦, 提交: 提交, 移动: 移动, 取消: 关闭)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                if 等待 == 查询 && 已返回 != 查询 {
                    ProgressView().controlSize(.small).accessibilityLabel("正在搜索")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 8))
            .弹窗焦点边线(搜索聚焦, 圆角: 8, 边框: 工作台配色.边线)

            if !结果.isEmpty {
                ScrollViewReader { 滚动 in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(结果.enumerated()), id: \.offset) { 索引, 条目 in
                                搜索结果行(条目, 索引: 索引, 关键词: 已返回?.关键词 ?? "").id(索引)
                            }
                        }
                    }
                    .frame(height: min(CGFloat(结果.count) * Self.结果行高度, 高度 * 0.55, 490))
                    .disabled(已返回 != 查询)
                    .onChange(of: 已返回) { 滚动.scrollTo(0, anchor: .top) }
                    .onChange(of: 当前项) { _, 索引 in
                        if let 索引 { 滚动.scrollTo(索引) }
                    }
                }
            } else if 已返回 == 查询 && !查询.关键词.isEmpty {
                Text("没有找到匹配内容")
                    .font(.system(size: 14))
                    .foregroundStyle(工作台配色.次要文字)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 15)
                    .frame(maxWidth: .infinity, minHeight: 90)
            }
        }
        .padding(18)
        .frame(maxWidth: 540, alignment: .leading)
        .foregroundStyle(工作台配色.正文)
        .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(工作台配色.边线).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.30), radius: 24, y: 12)
        .padding(.horizontal, 14)
        .onChange(of: 输入) {
            if 输入.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !已提交.isEmpty {
                已提交 = ""
                结果 = []
                已返回 = nil
                等待 = nil
            }
        }
        .onExitCommand(perform: 关闭)
        .task(id: 查询) { await 搜索(查询) }
    }

    private func 搜索结果行(_ 条目: 全局搜索.命中, 索引: Int, 关键词: String) -> some View {
        let 片段: String
        let 显示录音标签 = 条目.位置 == .最近录音 || 条目.位置 == .标题
        if 显示录音标签 {
            let 标签 = Self.录音标签(条目.编号, 整理: 整理, 稿: 转录.文字稿列表[条目.编号])
            片段 = 标签.isEmpty ? "录音" : 标签.joined(separator: " · ")
        } else {
            片段 = 条目.片段
        }
        return Button {
            前往(索引)
        } label: {
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(高亮(条目.标题, 搜索: 条目.位置 == .标题 ? 关键词 : "")).font(.system(size: 14, weight: .semibold))
                    Text(高亮(片段, 搜索: 显示录音标签 ? "" : 关键词)).font(.system(size: 12))
                        .foregroundStyle(工作台配色.次级正文)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(类别(条目))
                    .font(.system(size: 11))
                    .foregroundStyle(工作台配色.次级正文)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: Self.结果行高度)
            .background(当前项 == 索引 ? 工作台配色.选中 : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮 { 前往(索引) }
        .modifier(设置焦点线())
        .accessibilityAddTraits(当前项 == 索引 ? .isSelected : [])
    }

    private func 类别(_ 命中: 全局搜索.命中) -> String {
        switch 命中.位置 {
        case .最近录音: "录音"
        case .标题: "标题"
        case .标签(let 类型, _): "标签 · \(类型.rawValue)"
        case .摘要: "摘要"
        case .关键事项: "关键事项"
        case .文字稿:
            if let 秒 = 命中.秒数 { "文字稿 · \(回听时间(秒, 总时长: 秒))" } else { "文字稿" }
        }
    }

    private func 提交(_ 文本: String) {
        let 关键词 = 文本.trimmingCharacters(in: .whitespacesAndNewlines)
        if 已提交 != 关键词 {
            if !关键词.isEmpty { 已提交 = 关键词 }
        } else if let 当前项 {
            前往(当前项)
        }
    }

    private func 前往(_ 索引: Int) {
        guard let 已返回, 已返回 == 当前查询, 结果.indices.contains(索引) else { return }
        打开(结果[索引], 已返回.关键词)
    }

    private func 移动(_ 方向: Int) -> Bool {
        guard 已返回 == 当前查询, !结果.isEmpty,
              输入.trimmingCharacters(in: .whitespacesAndNewlines) == 已提交 else { return false }
        let 起点 = 当前项 ?? (方向 > 0 ? -1 : 0)
        当前项 = (起点 + 方向 + 结果.count) % 结果.count
        return true
    }

    private func 搜索(_ 查询: 查询) async {
        guard !Task.isCancelled, 查询 == 当前查询 else { return }
        等待 = nil
        let 延时反馈 = Task { @MainActor in
            try await Task.sleep(for: .milliseconds(150))
            if 查询 == 当前查询, 已返回 != 查询 { 等待 = 查询 }
        }
        defer { 延时反馈.cancel() }

        let 只看录音 = 查询.关键词.isEmpty
        let 资料 = 查询.录音.map { 录音 in
            let 内容 = 只看录音 ? nil : 整理.结果列表[录音.id]
            let 稿 = 只看录音 ? nil : 转录.文字稿列表[录音.id]
            let 标签 = 只看录音 ? [] : 整理控制器.标签类型.allCases.flatMap { 类型 in
                整理.有效内容标签(.init(录音.id, 类型), 稿: 稿).map { (类型, $0) }
            }
            return 全局搜索.资料(编号: 录音.id, 标题: 录音.标题, 标签: 标签, 摘要: 内容?.摘要,
                            事项: 内容?.待办列表?.map { ($0.id, $0.正文) } ?? [],
                            文字稿: 稿)
        }
        let 关键词 = 查询.关键词
        let 任务 = Task.detached(priority: .userInitiated) { 全局搜索.查找(资料, 关键词: 关键词) }
        let 命中 = await withTaskCancellationHandler { await 任务.value } onCancel: { 任务.cancel() }
        guard !Task.isCancelled, 查询 == 当前查询 else { return }
        结果 = 命中
        当前项 = 只看录音 || 命中.isEmpty ? nil : 0
        已返回 = 查询
        等待 = nil
    }

    static func 录音标签(_ 编号: UInt32, 整理: 整理控制器, 稿: 转录控制器.文字稿?) -> [String] {
        var 已加入: Set<String> = []
        return 整理控制器.标签类型.allCases.flatMap { 整理.有效内容标签(.init(编号, $0), 稿: 稿) }
            .filter { 已加入.insert(整理.标签标识($0)).inserted }
    }
}
