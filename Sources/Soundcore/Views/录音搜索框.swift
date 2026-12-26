import SoundcoreKit
import SwiftUI

struct 录音搜索框: View {
    struct 命中: Sendable {
        let 编号: UInt32
        let 标题: String
        let 片段: String
        let 类别: String
        var 页面: 整理控制器.类型? = nil
        var 帧: Int64? = nil
        var 事项: UUID? = nil
    }

    private struct 搜索资料: Sendable {
        let 编号: UInt32
        let 标题: String
        let 标签: [String]
        let 摘要: String?
        let 事项: [(id: UUID, 正文: String)]
        let 文字稿: 转录控制器.文字稿?
    }

    let 录音: [本机录音库.条目]
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 高度: CGFloat
    let 关闭: () -> Void
    let 打开: (命中, String) -> Void

    @State private var 输入 = ""
    @State private var 已搜索: String?
    @State private var 结果: [命中] = []
    @State private var 当前项 = 0
    @FocusState private var 搜索聚焦: Bool

    private var 关键词: String { 输入.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("搜索全部内容").font(.title3.bold())
                Spacer()
                Button(action: 关闭) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .弹窗键盘按钮(执行: 关闭)
                    .modifier(设置焦点线(圆角: 4))
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("关闭搜索")
            }
            let 提示 = "搜索标题、标签、摘要、关键事项或文字稿"
            TextField(提示, text: $输入, prompt: Text(提示).foregroundStyle(工作台配色.次要文字))
                .textFieldStyle(.plain)
                .padding(.horizontal, 8)
                .frame(height: 34)
                .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 7))
                .弹窗焦点边线(搜索聚焦, 边框: 工作台配色.边线)
                .focused($搜索聚焦)
                .onSubmit { 前往(当前项) }
                .onKeyPress(.downArrow) { 移动(1) }
                .onKeyPress(.upArrow) { 移动(-1) }
            if 已搜索 == 关键词 {
                if 结果.isEmpty {
                    Text("没有找到匹配内容").foregroundStyle(工作台配色.次要文字)
                } else {
                    ScrollViewReader { 滚动 in
                        ScrollView {
                            VStack(spacing: 3) {
                                ForEach(Array(结果.enumerated()), id: \.offset) { 索引, 条目 in
                                    搜索结果行(条目, 索引: 索引).id(索引)
                                }
                            }
                        }
                        .frame(height: min(CGFloat(结果.count) * 51, 高度 * 0.55, 490))
                        .onChange(of: 当前项) { _, 索引 in 滚动.scrollTo(索引) }
                    }
                }
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("正在搜索")
            }
        }
        .padding(16)
        .frame(width: 490, alignment: .leading)
        .foregroundStyle(工作台配色.正文)
        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(工作台配色.边线).allowsHitTesting(false) }
        .onExitCommand(perform: 关闭)
        .task { 搜索聚焦 = true }
        .task(id: 关键词) { await 搜索(关键词) }
    }

    private func 搜索结果行(_ 条目: 命中, 索引: Int) -> some View {
        Button {
            前往(索引)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(条目.标题).font(.system(size: 14, weight: .semibold))
                    Text(高亮(条目.片段, 搜索: 关键词)).font(.system(size: 12))
                        .foregroundStyle(工作台配色.次要文字)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Text(条目.类别)
                    .font(.system(size: 11))
                    .foregroundStyle(工作台配色.次要文字)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 48)
            .background(当前项 == 索引 ? 工作台配色.选中 : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮 { 前往(索引) }
        .modifier(设置焦点线())
        .accessibilityAddTraits(当前项 == 索引 ? .isSelected : [])
    }

    private func 前往(_ 索引: Int) {
        guard 已搜索 == 关键词, 结果.indices.contains(索引) else { return }
        打开(结果[索引], 关键词)
    }

    private func 移动(_ 方向: Int) -> KeyPress.Result {
        guard 已搜索 == 关键词, !结果.isEmpty else { return .ignored }
        当前项 = (当前项 + 方向 + 结果.count) % 结果.count
        return .handled
    }

    private func 搜索(_ 关键词: String) async {
        do {
            if !关键词.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        } catch { return }
        guard !Task.isCancelled else { return }
        let 条目 = 关键词.isEmpty ? Array(录音.prefix(20)) : 录音
        let 资料 = 条目.map { 录音 in
            let 结果 = 整理.结果列表[录音.id]
            return 搜索资料(编号: 录音.id, 标题: 录音.标题, 标签: Self.录音标签(录音.id, 整理: 整理),
                        摘要: 结果?.摘要, 事项: 结果?.待办列表?.map { ($0.id, $0.正文) } ?? [],
                        文字稿: 转录.文字稿列表[录音.id])
        }
        let 任务 = Task.detached(priority: .userInitiated) { Self.查找(资料, 关键词: 关键词) }
        let 命中 = await withTaskCancellationHandler { await 任务.value } onCancel: { 任务.cancel() }
        guard !Task.isCancelled, self.关键词 == 关键词 else { return }
        结果 = 命中
        当前项 = 0
        已搜索 = 关键词
    }

    static func 录音标签(_ 编号: UInt32, 整理: 整理控制器) -> [String] {
        var 已加入: Set<String> = []
        return 整理控制器.类型.allCases.flatMap { 整理.标签(.init(编号, $0)) }
            .filter { 已加入.insert(整理.标签标识($0)).inserted }
    }

    private nonisolated static func 查找(_ 资料: [搜索资料], 关键词: String) -> [命中] {
        var 匹配: [命中] = []
        for 录音 in 资料 {
            guard !Task.isCancelled, 匹配.count < 20 else { break }
            if 关键词.isEmpty || 录音.标题.localizedStandardContains(关键词)
                || 录音.标签.contains(where: { $0.localizedStandardContains(关键词) }) {
                匹配.append(命中(编号: 录音.编号, 标题: 录音.标题,
                             片段: 录音.标签.isEmpty ? "录音" : 录音.标签.joined(separator: " · "), 类别: "录音"))
            }
            guard !关键词.isEmpty else { continue }
            if 匹配.count < 20, let 摘要 = 录音.摘要, 摘要.localizedStandardContains(关键词) {
                匹配.append(命中(编号: 录音.编号, 标题: 录音.标题, 片段: 摘取(摘要, 关键词), 类别: "摘要", 页面: .摘要))
            }
            for 事项 in 录音.事项 {
                guard !Task.isCancelled, 匹配.count < 20 else { break }
                if 事项.正文.localizedStandardContains(关键词) {
                    匹配.append(命中(编号: 录音.编号, 标题: 录音.标题,
                                 片段: 事项.正文, 类别: "关键事项", 页面: .待办, 事项: 事项.id))
                }
            }
            if let 文字稿 = 录音.文字稿 {
                for 段落 in 文字稿.段落列表 {
                    guard !Task.isCancelled, 匹配.count < 20 else { break }
                    if let 文字 = 段落.文字, 文字.localizedStandardContains(关键词) {
                        let 秒 = Double(段落.开始帧) / 文字稿.采样率
                        let 类别 = 秒.isFinite && 秒 >= 0 && 秒 < Double(Int.max)
                            ? "文字稿 · \(回听时间(秒, 总时长: 秒))" : "文字稿"
                        匹配.append(命中(编号: 录音.编号, 标题: 录音.标题,
                                     片段: 摘取(文字, 关键词), 类别: 类别, 帧: 段落.开始帧))
                    }
                }
            }
        }
        return 匹配
    }

    private nonisolated static func 摘取(_ 内容: String, _ 关键词: String) -> String {
        let 文字 = 内容.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let 命中 = 文字.localizedStandardRange(of: 关键词)?.lowerBound ?? 文字.startIndex
        let 开始 = 文字.index(命中, offsetBy: -24, limitedBy: 文字.startIndex) ?? 文字.startIndex
        let 结束 = 文字.index(开始, offsetBy: 100, limitedBy: 文字.endIndex) ?? 文字.endIndex
        return (开始 == 文字.startIndex ? "" : "…") + 文字[开始..<结束] + (结束 == 文字.endIndex ? "" : "…")
    }
}
