import SoundcoreKit
import SwiftUI

struct 录音回听: View {
    private enum 页签: String, CaseIterable {
        case 摘要, 待办, 文字稿

        var 空状态: String {
            switch self {
            case .摘要: "还没有摘要"
            case .待办: "尚未提取待办"
            case .文字稿: "还没有文字稿"
            }
        }
    }

    let 文件: URL
    let 标记: [TimeInterval]
    let 次要色: Color
    let 边线色: Color
    let 编号: UInt32
    let 转录: 转录控制器
    let 搜索: String
    let 命中帧: Int64?
    @State private var 显示转录设置 = false
    @State private var 编辑索引: Int?
    @State private var 编辑文字 = ""
    @State private var 编辑错误: String?

    @State private var 回听 = 回听控制器()
    @State private var 当前页签: 页签 = .文字稿

    private var 时长: TimeInterval { 回听.时长 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) {
                    播放按钮
                    进度条.frame(minWidth: 120)
                    时间显示
                }
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 9) {
                        播放按钮
                        进度条
                    }
                    时间显示
                }
            }
            .disabled(!回听.已就绪)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 240 / 255, green: 245 / 255, blue: 252 / 255)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(red: 225 / 255, green: 233 / 255, blue: 246 / 255)))
            .padding(.top, 7)

            if let 错误 = 回听.错误 {
                异常提示(错误)
            }

            HStack(spacing: 14) {
                ForEach(页签.allCases, id: \.self) { 页 in
                    Button {
                        当前页签 = 页
                    } label: {
                        VStack(spacing: 6) {
                            Text(页.rawValue)
                                .fontWeight(当前页签 == 页 ? .semibold : .regular)
                                .foregroundStyle(当前页签 == 页 ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                                .padding(.horizontal, 5)
                            Rectangle()
                                .fill(当前页签 == 页 ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
                                .frame(height: 2)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(当前页签 == 页 ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { 边线色.frame(height: 1) }
            if 当前页签 == .文字稿 { 文字稿内容 }
            else { Text(当前页签.空状态).font(.footnote).foregroundStyle(次要色) }
        }
        .onAppear { 回听.打开(文件); 定位命中() }
        .onChange(of: 命中帧) { 定位命中() }
        .onChange(of: 搜索) { 定位命中() }
        .sheet(isPresented: Binding(get: { 编辑索引 != nil }, set: { if !$0 { 编辑索引 = nil } })) {
            VStack(alignment: .leading, spacing: 12) {
                Text("编辑文字稿").font(.headline)
                TextEditor(text: $编辑文字).frame(minHeight: 100)
                if let 编辑错误 { 异常提示(编辑错误) }
                HStack {
                    Spacer()
                    Button("取消") { 编辑索引 = nil }.keyboardShortcut(.cancelAction)
                    Button("保存") {
                        guard let 编辑索引 else { return }
                        do {
                            try 转录.编辑(编号: 编号, 段落: 编辑索引, 文字: 编辑文字)
                            self.编辑索引 = nil
                        } catch { 编辑错误 = error.localizedDescription }
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding().frame(width: 400)
        }
        .onDisappear { 回听.暂停() }
        .task(id: 回听.正在播放) { await 回听.更新播放进度() }
    }

    private func 定位命中() {
        guard let 命中帧, let 稿 = 转录.文字稿列表[编号] else { return }
        当前页签 = .文字稿
        回听.定位标记(Double(命中帧) / 稿.采样率)
    }

    private var 文字稿内容: some View {
        let 稿 = 转录.文字稿列表[编号]
        let 工作 = 转录.任务列表[编号]
        return VStack(alignment: .leading, spacing: 10) {
            if case let .失败(原因) = 转录.状态列表[编号] {
                异常提示("转录失败 · \(原因)") { 转录按钮("重试转录") }
            } else if !转录.已配置密钥 {
                异常提示("尚未配置转录") { 转录按钮("配置转录") }
            } else if let 稿, !稿.有文字, 转录.状态列表[编号] == nil {
                异常提示("未识别到文字") { 转录按钮("重新转录") }
            } else {
                转录状态栏(稿: 稿, 工作: 工作)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("转录请求过程").font(.footnote.weight(.semibold))
                if let 过程 = 转录.请求过程[编号] {
                    ForEach(过程.indices, id: \.self) { 索引 in
                        Text(过程[索引])
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("本次启动尚无请求记录").font(.caption).foregroundStyle(次要色)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))

            if let 稿, 稿.有文字 {
                ForEach(稿.段落列表.indices, id: \.self) { 索引 in
                    let 段 = 稿.段落列表[索引]
                    let 秒 = Double(段.开始帧) / 稿.采样率
                    HStack {
                        Button(时间(秒)) { 回听.定位标记(秒) }
                        Spacer()
                        Button("编辑") {
                            编辑错误 = nil
                            编辑文字 = 段.文字 ?? ""
                            编辑索引 = 索引
                        }
                        .disabled(工作 != nil || 转录.状态列表[编号] == .转录中)
                    }
                    .id(段.开始帧)
                    if let 文字 = 段.文字, !文字.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(高亮(文字, 搜索: 搜索)).textSelection(.enabled)
                    } else {
                        Text("本段未识别到文字").font(.footnote).foregroundStyle(次要色)
                    }
                }
            }
        }
    }

    private func 转录状态栏(稿: 转录控制器.文字稿?, 工作: 转录控制器.文字稿?) -> some View {
        HStack {
            switch 转录.状态列表[编号] {
            case .转录中:
                Text("正在转录")
                ProgressView(value: 工作?.进度 ?? 0)
                Text((工作?.进度 ?? 0).formatted(.percent.precision(.fractionLength(0))))
                Button("暂停") { 转录.暂停(编号: 编号) }
            case .暂停:
                Text("转录已暂停")
                Spacer()
                转录按钮("继续转录")
            case .失败: EmptyView()
            case nil:
                if 稿 == nil { Text("还没有文字稿") }
                Spacer()
                转录按钮(稿 == nil ? "开始转录" : "重新转录")
            }
        }
        .font(.footnote)
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }

    private func 转录按钮(_ 标题: String) -> some View {
        Button(转录.已配置密钥 ? 标题 : "配置转录") {
            if 转录.已配置密钥 {
                转录.开始(编号: 编号, 音频: 文件)
            } else {
                显示转录设置 = true
            }
        }
        .popover(isPresented: $显示转录设置, arrowEdge: .top) {
            转录设置表单(转录: 转录) { 显示转录设置 = false }
        }
    }

    private var 播放按钮: some View {
        Button {
            回听.切换播放()
        } label: {
            Image(systemName: 回听.正在播放 ? "pause.fill" : "play.fill")
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.tint, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(回听.正在播放 ? "暂停" : "播放")
    }

    private var 进度条: some View {
        let 有效范围 = 0...(时长 > 0 ? 时长 : 1)
        let 有效标记 = 标记.indices.filter { 有效范围.contains(标记[$0]) }
        let 末端留白: CGFloat = 6

        return VStack(spacing: 0) {
            GeometryReader { 几何 in
                let 轨道宽 = max(1, 几何.size.width - 2 * 末端留白)
                let 进度宽 = 轨道宽 * (回听.位置 / 有效范围.upperBound)

                ZStack(alignment: .leading) {
                    Capsule().fill(Color(red: 203 / 255, green: 215 / 255, blue: 232 / 255))
                        .frame(width: 轨道宽, height: 5)
                        .offset(x: 末端留白)
                    Capsule().fill(.tint)
                        .frame(width: 进度宽, height: 5)
                        .offset(x: 末端留白)
                    Circle().fill(.tint)
                        .frame(width: 12, height: 12)
                        .offset(x: 进度宽)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { 拖动 in
                    回听.定位((拖动.location.x - 末端留白) / 轨道宽 * 时长)
                })
            }
            .frame(height: 16)
            .accessibilityRepresentation {
                Slider(value: Binding(get: { 回听.位置 }, set: { 回听.定位($0) }), in: 有效范围) {
                    Text("回听位置")
                }
                .accessibilityValue(时间(回听.位置))
            }

            if 回听.已就绪 && !有效标记.isEmpty {
                GeometryReader { 几何 in
                    let 轨道宽 = max(1, 几何.size.width - 2 * 末端留白)
                    ForEach(有效标记, id: \.self) { 索引 in
                        let 秒数 = 标记[索引]
                        let 已选 = 回听.位置 == 秒数
                        Button {
                            回听.定位标记(秒数)
                        } label: {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(已选 ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(red: 162 / 255, green: 169 / 255, blue: 179 / 255)))
                                .offset(x: 3)
                                .frame(width: 18, height: 14)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(时间(秒数))
                        .accessibilityLabel("重点标记 \(索引 + 1)，\(时间(秒数))")
                        .accessibilityAddTraits(已选 ? .isSelected : [])
                        .position(x: 末端留白 + 轨道宽 * (秒数 / 时长), y: 7)
                    }
                }
                .frame(height: 14)
            }
        }
    }

    private var 时间显示: some View {
        Text("\(时间(回听.位置)) / \(时间(时长))")
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(次要色)
            .fixedSize()
    }

    private func 时间(_ 秒数: TimeInterval) -> String {
        let 秒 = Int(秒数)
        if 时长 >= 3600 {
            return String(format: "%d:%02d:%02d", 秒 / 3600, 秒 / 60 % 60, 秒 % 60)
        }
        return String(format: "%02d:%02d", 秒 / 60, 秒 % 60)
    }
}


func 高亮(_ 正文: String, 搜索: String) -> AttributedString {
    var 结果 = AttributedString(正文)
    let 词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
    if !词.isEmpty, let 命中 = 正文.range(of: 词, options: [.caseInsensitive, .diacriticInsensitive]),
       let 开始 = AttributedString.Index(命中.lowerBound, within: 结果),
       let 结束 = AttributedString.Index(命中.upperBound, within: 结果) {
        结果[开始..<结束].backgroundColor = .yellow.opacity(0.38)
    }
    return 结果
}
