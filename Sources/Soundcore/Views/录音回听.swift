import AppKit
import SoundcoreKit
import SwiftUI

private enum 关键事项焦点: Hashable {
    case 页签(String), 删除(UUID)
}

struct 录音回听: View {
    private enum 页签: String, CaseIterable {
        case 摘要
        case 待办 = "关键事项"
        case 文字稿

        var 空状态: String {
            switch self {
            case .摘要: "还没有摘要"
            case .待办: "尚未生成关键事项"
            case .文字稿: "还没有文字稿"
            }
        }
    }

    private struct 阅读切片: TextAttribute { let 索引: Int }
    private struct 切片定位: Hashable { let 帧: Int64 }
    private struct 阅读块坐标: Hashable { let 帧: Int64 }

    let 标题: String
    let 保存标题: (String) throws -> Void
    let 窄详情: Bool
    let 录制信息: String
    let 文件: URL
    let 标记: [TimeInterval]
    let 次要色: Color
    let 边线色: Color
    let 编号: UInt32
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 搜索: String
    let 初始整理页: 整理控制器.类型?
    let 标签页: 整理控制器.类型?
    let 标签定位: Int
    let 打开标签: (String) -> Void
    let 编辑标签键: 整理控制器.键?
    let 编辑标签: (整理控制器.键) -> Void
    let 命中帧: Int64?
    let 搜索定位序号: Int?
    let 备份: 备份控制器
    let 库版本: Int
    @State private var 显示转录设置 = false
    @State private var 当前段落帧: Int64?
    @State private var 播放条定位序号: UUID?
    @State private var 悬停播放 = false
    @GestureState private var 拖动预览: TimeInterval?
    @State private var 编辑索引: Int?
    @State private var 编辑文字 = ""
    @State private var 展开切片: Int?
    @State private var 待滚动切片: 切片定位?
    @State private var 滚动请求 = UUID()
    @State private var 所选变更: Set<UUID> = []
    @State private var 待确认删除: UUID?
    @State private var 删除事项错误: String?
    @FocusState private var 事项焦点: 关键事项焦点?
    @State private var 编辑错误: String?
    @FocusState private var 聚焦段落: Int?
    @State private var 摘要草稿: String?
    @State private var 摘要来源稿: 转录控制器.文字稿?
    @State private var 摘要保存错误: String?

    @State private var 回听 = 回听控制器()
    @State private var 当前页签: 页签 = .文字稿

    private var 时长: TimeInterval { 回听.时长 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                录音标题栏(标题: 标题, 编号: 编号, 稿: 转录.文字稿列表[编号], 整理: 整理,
                         窄详情: 窄详情, 保存: 保存标题)
                Text(录制信息).font(.custom("PingFang SC", fixedSize: 12)).foregroundStyle(次要色)
            }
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
                            HStack(spacing: 4) {
                                Text(页.rawValue)
                                if 页 == .待办, let 事项 = 整理.结果列表[编号]?.待办列表 {
                                    Text(事项.count, format: .number)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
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
                    .focused($事项焦点, equals: .页签(页.rawValue))
                    .accessibilityAddTraits(当前页签 == 页 ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { 边线色.frame(height: 1) }
            ScrollViewReader { 滚动 in
                ScrollView {
                    Group {
                        if 当前页签 == .文字稿 { 文字稿内容(滚动: 滚动) }
                        else { 整理内容(当前页签 == .摘要 ? .摘要 : .待办) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .task(id: 搜索定位序号) {
                    guard let 命中帧 else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    滚动至切片(命中帧, 滚动: 滚动)
                }
                .task(id: 播放条定位序号) {
                    guard 播放条定位序号 != nil, let 帧 = 当前段落帧 else { return }
                    await Task.yield()
                    guard !Task.isCancelled, 当前页签 == .文字稿, 当前段落帧 == 帧 else { return }
                    滚动至切片(帧, 滚动: 滚动)
                }
            }
        }
        .onAppear {
            回听.打开(文件)
            if let 初始整理页 { 当前页签 = 初始整理页 == .摘要 ? .摘要 : .待办 }
            else if 转录.文字稿列表[编号]?.有文字 == true { 当前页签 = .摘要 }
            定位命中()
        }
        .onChange(of: 备份.恢复锁定) { _, 锁定 in
            if 锁定 { 回听.暂停() }
        }
        .onChange(of: 标签页) { 定位标签页() }
        .onChange(of: 标签定位) { 定位标签页() }
        .onChange(of: 当前页签) { 旧页, _ in
            if 旧页 == .摘要 { 自动保存摘要() }
            所选变更.removeAll()
            待确认删除 = nil
            删除事项错误 = nil
        }
        .onChange(of: 搜索定位序号) { 定位命中() }
        .onChange(of: 聚焦段落) { _, 新段落 in
            if 编辑索引 != 新段落, 自动保存正文() { 编辑索引 = nil }
        }
        .task(id: 编辑文字) {
            guard 编辑索引 != nil else { return }
            do { try await Task.sleep(for: .milliseconds(600)) }
            catch { return }
            guard !Task.isCancelled else { return }
            自动保存正文()
        }
        .task(id: 摘要草稿) {
            guard 摘要草稿 != nil else { return }
            do { try await Task.sleep(for: .milliseconds(600)) }
            catch { return }
            guard !Task.isCancelled else { return }
            自动保存摘要()
        }
        .onDisappear {
            自动保存正文()
            自动保存摘要()
            回听.暂停()
        }
        .task(id: 回听.正在播放) { await 回听.更新播放进度() }
    }

    @discardableResult
    private func 自动保存摘要() -> Bool {
        guard 库版本 == 备份.库版本, !备份.恢复锁定 else { return false }
        guard let 摘要草稿 else { return true }
        do {
            try 整理.保存摘要(摘要草稿, 编号: 编号, 稿: 摘要来源稿)
            self.摘要草稿 = nil
            摘要来源稿 = nil
            摘要保存错误 = nil
            return true
        } catch {
            摘要保存错误 = error.localizedDescription
            return false
        }
    }

    private var 摘要正文: some View {
        VStack(alignment: .leading, spacing: 6) {
            摘要编辑器(
                正文: 摘要草稿 ?? 整理.结果列表[编号]?.摘要 ?? "",
                编辑: { 文字 in
                    if 摘要草稿 == nil { 摘要来源稿 = 转录.文字稿列表[编号] }
                    摘要草稿 = 文字
                },
                失焦: { 自动保存摘要() }
            )
            if let 摘要保存错误 {
                异常提示("摘要自动保存失败 · \(摘要保存错误)") {
                    Button("重试") { 自动保存摘要() }
                }
            }
        }
    }

    @discardableResult
    private func 自动保存正文() -> Bool {
        guard 库版本 == 备份.库版本, !备份.恢复锁定 else { return false }
        guard let 编辑索引 else { return true }
        let 正文 = 编辑文字.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let 段落 = 转录.文字稿列表[编号]?.段落列表
            if 段落?.indices.contains(编辑索引) != true || 段落?[编辑索引].文字 != 正文 {
                try 转录.编辑(编号: 编号, 段落: 编辑索引, 文字: 正文)
            }
            编辑错误 = nil
            return true
        } catch {
            编辑错误 = error.localizedDescription
            return false
        }
    }

    private func 定位标签页() {
        if let 标签页 { 当前页签 = 标签页 == .摘要 ? .摘要 : .待办 }
    }

    private func 整理内容(_ 类型: 整理控制器.类型) -> some View {
        let 键 = 整理控制器.键(编号, 类型)
        let 稿 = 转录.文字稿列表[编号]
        let 过期 = 整理.已过期(键, 稿)
        let 已有 = 整理.已有(键)
        let 忙 = 整理.处理中.contains(键)
        let 草稿 = 整理.草稿列表[键]
        let 结果 = 整理.结果列表[编号]
        let 其他: 整理控制器.类型 = 类型 == .摘要 ? .待办 : .摘要
        let 首次 = 类型 == .摘要 ? "生成摘要" : "生成关键事项"
        let 内容名 = 类型.显示名称
        let 错误 = 整理.错误[键]
        let 有文字稿 = 稿?.有文字 == true

        return VStack(alignment: .leading, spacing: 10) {
            状态栏 {
                if 已有 {
                    录音标签栏(标签: 整理.标签(键), 选择器已打开: 编辑标签键 == 键,
                          打开标签: 打开标签, 编辑标签: { 编辑标签(键) })
                } else if !忙 && 错误 == nil {
                    if !有文字稿 {
                        Text("转录完成后才能\(首次)")
                    } else {
                        Text(当前页签.空状态)
                    }
                }
            } 操作: {
                if 忙 {
                    Text(已有 ? "正在重新生成…" : "正在\(首次)…")
                    处理进度()
                } else if 有文字稿 {
                    if let 错误 {
                        状态说明(已有 ? "更新失败，当前\(内容名)仍可用。\(错误)" : 错误, 出错: true)
                    } else if 草稿 != nil {
                        状态说明("确认后才会应用新版，当前内容仍可查看。")
                    } else if 过期 {
                        状态说明("此\(内容名)基于旧版文字稿")
                    }
                }
                if !忙 {
                    if !有文字稿 {
                        Button("打开文字稿") { 当前页签 = .文字稿 }
                    } else if let 草稿 {
                        整理确认操作(键, 草稿: 草稿, 稿: 稿)
                    } else {
                        Button(错误 == nil ? (已有 ? "重新生成" : 首次)
                               : "重试生成") {
                            guard 类型 != .摘要 || 自动保存摘要() else { return }
                            所选变更.removeAll()
                            Task { await 整理.生成(键, 转录: 转录) }
                        }
                    }
                }
            }
            .zIndex(1)
            if !忙, 有文字稿, let 草稿 {
                整理预览(键, 草稿: 草稿)
            }
            if 类型 == .摘要 { 摘要正文 }
            if 类型 == .待办, let 待办 = 结果?.待办列表 {
                if let 删除事项错误 { 异常提示(删除事项错误) }
                if 待办.isEmpty { Text("未发现关键事项").foregroundStyle(次要色) }
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(整理控制器.事项类别.allCases, id: \.self) { 类别 in
                        let 同类 = 待办.filter { $0.显示类别 == 类别 }
                        if !同类.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(类别.rawValue)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.primary.opacity(0.84))
                                    Text(同类.count, format: .number)
                                        .foregroundStyle(次要色)
                                }
                                .font(.custom("PingFang SC", fixedSize: 12))
                                .padding(.bottom, 3)
                                .accessibilityAddTraits(.isHeader)
                                ForEach(同类) { 条 in
                                    关键事项行(
                                        事项: 条,
                                        已确认: Binding(get: { 条.完成 }, set: { _ in 整理.切换待办(编号, 条.id) }),
                                        待确认删除: 待确认删除 == 条.id,
                                        焦点: $事项焦点,
                                        请求删除: { 操作删除事项(条.id, 待办: 待办) },
                                        取消删除: { 待确认删除 = nil }
                                    )
                                    .overlay(alignment: .bottom) { 边线色.frame(height: 1) }
                                }
                            }
                        }
                    }
                }
            }
            if 初始整理页 != nil && 整理.待整理(编号, 稿).contains(其他) {
                Button("去\(其他.显示名称)") { 当前页签 = 其他 == .摘要 ? .摘要 : .待办 }
            }
        }
    }

    private func 操作删除事项(_ id: UUID, 待办: [整理控制器.待办]) {
        if let 事件 = NSApp.currentEvent {
            switch 事件.type {
            case .leftMouseDown, .leftMouseUp:
                guard 事件.clickCount <= 1 else { return }
            case .keyDown:
                guard !事件.isARepeat else { return }
            default: break
            }
        }
        guard 待确认删除 == id else {
            待确认删除 = id
            return
        }
        待确认删除 = nil
        do {
            try 整理.删除待办(编号, id)
            所选变更.remove(id)
            删除事项错误 = nil
            if 事项焦点 == .删除(id) {
                let 顺序 = 整理控制器.事项类别.allCases.flatMap { 类别 in
                    待办.filter { $0.显示类别 == 类别 }.map(\.id)
                }
                let 下一条 = 顺序.firstIndex(of: id).flatMap { 索引 in
                    顺序.dropFirst(索引 + 1).first ?? 顺序.prefix(索引).last
                }
                事项焦点 = 下一条.map(关键事项焦点.删除) ?? .页签(页签.待办.rawValue)
            }
        } catch {
            删除事项错误 = "删除事项失败。\(error.localizedDescription)"
        }
    }

    private func 待办变更(_ 键: 整理控制器.键, 草稿: 整理控制器.草稿)
        -> (增: [整理控制器.待办], 减: [整理控制器.待办], 改类: [整理控制器.待办]) {
        let 旧 = 整理.结果列表[键.编号]?.待办列表 ?? []
        let 新 = 草稿.内容.待办列表 ?? []
        return (新.filter { 条 in !旧.contains { $0.id == 条.id } },
                旧.filter { 条 in !新.contains { $0.id == 条.id } },
                新.filter { 条 in 旧.contains { $0.id == 条.id && $0.显示类别 != 条.显示类别 } })
    }

    private func 整理预览(_ 键: 整理控制器.键, 草稿: 整理控制器.草稿) -> some View {
        let (增, 减, 改类) = 待办变更(键, 草稿: 草稿)

        return VStack(alignment: .leading, spacing: 6) {
            if 键.类型 == .摘要, let 摘要 = 草稿.内容.摘要 {
                Text("新版摘要").font(.headline)
                摘要编辑器(正文: 摘要)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("关键事项变更").font(.headline)
                    if !增.isEmpty || !减.isEmpty || !改类.isEmpty {
                        Button("全选") {
                            所选变更 = Set((增 + 减 + 改类).map(\.id))
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("全选关键事项变更")
                    }
                }
                ForEach(增) { 变更选择("新增", $0) }
                ForEach(改类) { 变更选择("归入「\($0.显示类别.rawValue)」", $0) }
                ForEach(减) { 变更选择("移除", $0) }
                if 增.isEmpty && 减.isEmpty && 改类.isEmpty { Text("没有关键事项变更") }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线色) }
        .overlay(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 1)
                .fill(.background)
                .overlay(alignment: .top) { 边线色.frame(height: 1) }
                .overlay(alignment: .leading) { 边线色.frame(width: 1) }
                .frame(width: 8, height: 8)
                .rotationEffect(.degrees(45))
                .padding(.trailing, 6 + 确认按钮宽度 / 2 - 4)
                .offset(y: -4)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }

    private var 确认按钮宽度: CGFloat { 112 }

    private func 状态说明(_ 说明: String, 出错: Bool = false) -> some View {
        状态提示图标(说明: 说明, 颜色: 出错 ? 状态错误色 : Color.accentColor)
    }

    private struct 状态提示图标: View {
        let 说明: String
        let 颜色: Color
        @State private var 悬停 = false
        @FocusState private var 聚焦: Bool

        var body: some View {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 15))
                .foregroundStyle(颜色)
                .frame(width: 20, height: 26)
                .contentShape(Rectangle())
                .accessibilityLabel(说明)
                .focusable()
                .focused($聚焦)
                .onHover { 悬停 = $0 }
                .overlay(alignment: .topTrailing) {
                    if 悬停 || 聚焦 {
                        Text(说明)
                            .font(.system(size: 12))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 5)
                            .padding(.horizontal, 8)
                            .frame(idealWidth: 180, maxWidth: 180, alignment: .leading)
                            .background(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255))
                            }
                            .fixedSize(horizontal: true, vertical: true)
                            .offset(y: 32)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .zIndex(1)
        }
    }

    @ViewBuilder
    private func 整理确认操作(_ 键: 整理控制器.键, 草稿: 整理控制器.草稿,
                          稿: 转录控制器.文字稿?) -> some View {
        let (增, 减, 改类) = 待办变更(键, 草稿: 草稿)
        let 无变更 = 增.isEmpty && 减.isEmpty && 改类.isEmpty
        Button("保留当前结果") {
            guard 键.类型 != .摘要 || 自动保存摘要() else { return }
            整理.保留(键, 稿: 稿)
        }
        Button {
            guard 键.类型 != .摘要 || 自动保存摘要() else { return }
            整理.确认(键, 稿: 稿, 选中: 所选变更)
        } label: {
            Text(键.类型 == .摘要 ? "替换摘要" : 无变更 ? "确认无变更" : "应用所选变更")
                .frame(width: 确认按钮宽度 - 16)
        }
        .buttonStyle(状态栏按钮样式(主操作: true))
        .disabled(键.类型 == .待办 && !无变更 && 所选变更.isEmpty)
    }

    private func 变更选择(_ 动作: String, _ 条: 整理控制器.待办) -> some View {
        Toggle("\(动作) · \(条.正文)", isOn: Binding(get: { 所选变更.contains(条.id) }, set: { 选中 in
            if 选中 { 所选变更.insert(条.id) } else { 所选变更.remove(条.id) }
        }))
        .toggleStyle(.checkbox)
    }

    private func 定位命中() {
        当前段落帧 = 命中帧
        guard let 命中帧, let 稿 = 转录.文字稿列表[编号] else { return }
        当前页签 = .文字稿
        回听.定位标记(Double(命中帧) / 稿.采样率)
    }

    private func 滚动至切片(_ 帧: Int64, 滚动: ScrollViewProxy) {
        guard let 稿 = 转录.文字稿列表[编号],
              let 索引 = 稿.段落列表.firstIndex(where: { $0.开始帧 == 帧 }),
              let 块 = 稿.阅读块列表.first(where: { $0.切片.contains(索引) }) else { return }
        let 定位 = 切片定位(帧: 帧)
        待滚动切片 = nil
        if let 展开切片, 块.切片.contains(展开切片) {
            滚动.scrollTo(定位, anchor: .center)
        } else if 块.切片.count == 1 {
            滚动.scrollTo(帧, anchor: .center)
        } else {
            // 先让懒加载容器显示阅读块，再定位到块内对应的文字行。
            滚动.scrollTo(稿.段落列表[块.切片.lowerBound].开始帧, anchor: .top)
            待滚动切片 = 定位
            滚动请求 = UUID()
        }
    }

    private func 文字稿内容(滚动: ScrollViewProxy) -> some View {
        let 稿 = 转录.文字稿列表[编号]
        let 工作 = 转录.任务列表[编号]
        return VStack(alignment: .leading, spacing: 10) {
            转录状态栏(稿: 稿, 工作: 工作)
            if let 错误 = 转录.分组错误[编号] {
                异常提示("主题分组失败 · \(错误)")
            }

            if let 稿, 稿.有文字 {
                let 主题 = 稿.主题列表 ?? []
                let 主题起点 = Dictionary(主题.enumerated().map { ($0.element.start, $0.offset) },
                                        uniquingKeysWith: { 首项, _ in 首项 })
                let 可编辑 = 工作 == nil && 转录.状态列表[编号] != .转录中
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(稿.阅读块列表, id: \.切片.lowerBound) { 块 in
                        let 索引 = 块.切片.lowerBound
                        VStack(alignment: .leading, spacing: 0) {
                            if let 主题索引 = 主题起点[索引] {
                                let 下组起点 = 主题.dropFirst(主题索引 + 1).first?.start ?? 稿.段落列表.count
                                if 下组起点 > 索引, 下组起点 <= 稿.段落列表.count {
                                    文字稿主题头(主题[主题索引].title, 首帧: 稿.段落列表[索引].开始帧,
                                              末帧: 稿.段落列表[下组起点 - 1].结束帧, 采样率: 稿.采样率,
                                              分隔: 主题索引 > 0)
                                }
                            }
                            if 块.切片.count == 1 {
                                时间轴段落(稿.段落列表[索引], 索引: 索引, 采样率: 稿.采样率,
                                          可编辑: 可编辑, 子标题: 块.子标题)
                            } else if let 展开切片, 块.切片.contains(展开切片), 可编辑 {
                                ForEach(块.切片, id: \.self) { 切片 in
                                    时间轴段落(稿.段落列表[切片], 索引: 切片, 采样率: 稿.采样率,
                                              可编辑: true, 子标题: 切片 == 索引 ? 块.子标题 : nil)
                                        .id(切片定位(帧: 稿.段落列表[切片].开始帧))
                                }
                                Button("完成编辑") {
                                    guard 自动保存正文() else { return }
                                    聚焦段落 = nil
                                    编辑索引 = nil
                                    self.展开切片 = nil
                                }
                                .padding(.leading, 92)
                                .task(id: 展开切片) {
                                    await Task.yield()
                                    guard !Task.isCancelled, self.展开切片 == 展开切片 else { return }
                                    滚动.scrollTo(切片定位(帧: 稿.段落列表[展开切片].开始帧), anchor: .center)
                                    聚焦段落 = 展开切片
                                }
                            } else {
                                合并正文(块, 稿: 稿, 可编辑: 可编辑, 滚动: 滚动)
                            }
                        }
                        .coordinateSpace(name: 阅读块坐标(帧: 稿.段落列表[索引].开始帧))
                        .id(稿.段落列表[索引].开始帧)
                    }
                }
            }
        }
    }

    private func 文字稿主题头(_ 标题: String, 首帧: Int64, 末帧: Int64, 采样率: Double, 分隔: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if 分隔 {
                Rectangle().fill(Color.primary.opacity(0.065)).frame(height: 1)
                    .padding(.top, 12)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(标题).font(.system(size: 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("\(时间(Double(首帧) / 采样率))–\(时间(Double(末帧) / 采样率))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(次要色)
                    .fixedSize()
            }
            .padding(.top, 17)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func 合并正文(_ 块: 转录控制器.文字稿.阅读块, 稿: 转录控制器.文字稿,
                          可编辑: Bool, 滚动: ScrollViewProxy) -> some View {
        let 首片 = 块.切片.lowerBound
        let 段落 = 稿.段落列表
        let 首帧 = 段落[首片].开始帧
        return 时间轴阅读块(段落[首片], 采样率: 稿.采样率, 高亮整行: false) {
            VStack(alignment: .leading, spacing: 5) {
                if let 子标题 = 块.子标题 {
                    Text(子标题).font(.system(size: 13, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                if let 正文 = 合并文字(块.切片, 段落: 段落) {
                    正文.overlayPreferenceValue(Text.LayoutKey.self) { 布局 in
                        if let 正文布局 = 布局.first {
                            GeometryReader { 几何 in
                                let 原点 = 几何[正文布局.origin]
                                if 可编辑 {
                                    Color.clear.contentShape(Rectangle())
                                        .gesture(SpatialTapGesture().onEnded { 点击 in
                                            let 点 = CGPoint(x: 点击.location.x - 原点.x, y: 点击.location.y - 原点.y)
                                            let 命中 = 正文布局.layout.lazy.joined().first {
                                                $0.typographicBounds.rect.contains(点)
                                            }
                                            if let 索引 = 命中?[阅读切片.self]?.索引 { 打开切片编辑(索引) }
                                        })
                                        .accessibilityHidden(true)
                                }
                                if let 定位 = 待滚动切片,
                                   let 块范围 = 几何.bounds(of: .named(阅读块坐标(帧: 首帧))),
                                   let 视口 = 几何.bounds(of: .scrollView(axis: .vertical)),
                                   let 行 = 正文布局.layout.first(where: { 行 in
                                       行.contains { 文字 in
                                           guard let 索引 = 文字[阅读切片.self]?.索引 else { return false }
                                           return 段落[索引].开始帧 == 定位.帧
                                       }
                                   }) {
                                    Color.clear.allowsHitTesting(false).accessibilityHidden(true)
                                        .task(id: 滚动请求) {
                                            await Task.yield()
                                            guard !Task.isCancelled, 待滚动切片 == 定位 else { return }
                                            let 块内行中心 = 原点.y + 行.typographicBounds.rect.midY - 块范围.minY
                                            let 滚动余量 = 块范围.height - 视口.height
                                            // scrollTo 把块和视口中同一比例的位置对齐。
                                            let 比例 = 滚动余量 > 0 ? (块内行中心 - 视口.height / 2) / 滚动余量 : 0.5
                                            滚动.scrollTo(首帧, anchor: UnitPoint(x: 0.5, y: min(1, max(0, 比例))))
                                            待滚动切片 = nil
                                        }
                                }
                            }
                        }
                    }
                    .accessibilityAction(named: Text("编辑正文")) {
                        if 可编辑 { 打开切片编辑(首片) }
                    }
                } else {
                    段落正文(nil)
                        .onTapGesture { if 可编辑 { 打开切片编辑(首片) } }
                }
            }
        }
    }

    private func 合并文字(_ 切片: Range<Int>, 段落: [转录控制器.段落]) -> Text? {
        var 正文: Text?
        var 上一末字: Character?
        for 索引 in 切片 {
            let 段 = 段落[索引]
            guard let 文字 = 段.文字, !文字.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let 已定位 = 当前段落帧 == 段.开始帧
            let 文字片段 = Text(高亮(文字, 搜索: 搜索, 定位: 已定位))
                .customAttribute(阅读切片(索引: 索引))
            if let 已有正文 = 正文 {
                let 间距 = 上一末字?.isASCII == true && 上一末字?.isWhitespace == false &&
                    文字.first?.isASCII == true && 文字.first?.isLetter == true ? " " : ""
                正文 = Text("\(已有正文)\(间距)\(文字片段)")
            } else {
                正文 = 文字片段
            }
            上一末字 = 文字.last
        }
        return 正文
    }

    private func 打开切片编辑(_ 索引: Int) {
        guard 自动保存正文() else { return }
        编辑索引 = nil
        展开切片 = 索引
    }

    private func 时间轴段落(_ 段: 转录控制器.段落, 索引: Int, 采样率: Double,
                          可编辑: Bool, 子标题: String?) -> some View {
        时间轴阅读块(段, 采样率: 采样率) {
            VStack(alignment: .leading, spacing: 5) {
                if let 子标题 {
                    Text(子标题).font(.system(size: 13, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                if 可编辑 {
                    let 高亮正文 = 聚焦段落 != 索引 && !搜索.isEmpty &&
                        段.文字?.range(of: 搜索, options: .caseInsensitive) != nil
                    TextField("段落正文", text: Binding(
                        get: { 编辑索引 == 索引 ? 编辑文字 : 段.文字 ?? "" },
                        set: { 新文字 in
                            if 编辑索引 != 索引 {
                                guard 自动保存正文() else {
                                    聚焦段落 = 编辑索引
                                    return
                                }
                                编辑索引 = 索引
                            }
                            编辑文字 = 新文字
                        }
                    ), prompt: Text("本段未识别到文字"), axis: .vertical)
                    .textFieldStyle(.plain)
                    .focused($聚焦段落, equals: 索引)
                    .foregroundStyle(高亮正文 ? Color.clear : Color.primary)
                    .overlay(alignment: .topLeading) {
                        if 高亮正文 { 段落正文(段.文字).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    if 编辑索引 == 索引, let 编辑错误 {
                        Text("自动保存失败 · \(编辑错误)")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    段落正文(段.文字).textSelection(.enabled)
                }
            }
        }
    }

    private func 时间轴阅读块<内容: View>(_ 段: 转录控制器.段落, 采样率: Double,
                                        高亮整行: Bool = true, @ViewBuilder 正文: () -> 内容) -> some View {
        let 秒 = Double(段.开始帧) / 采样率
        let 已定位 = 当前段落帧 == 段.开始帧
        return HStack(alignment: .top, spacing: 13) {
            Color.clear.frame(width: 79, height: 32).accessibilityHidden(true)
            正文()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 9)
            .padding(.trailing, 8)
        }
        .background(alignment: .leading) {
            Rectangle()
                .fill(边线色)
                .frame(width: 1)
                .padding(.leading, 79)
        }
        .overlay(alignment: .leading) {
            Button {
                当前段落帧 = 段.开始帧
                回听.定位标记(秒)
            } label: {
                Text(时间(秒))
                    .monospacedDigit()
                    .fixedSize()
                    .padding(.top, 11)
                    .padding(.trailing, 11)
                    .frame(width: 79, alignment: .trailing)
                    .frame(maxHeight: .infinity, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Color.accentColor)
            .accessibilityLabel("定位到 \(时间(秒))")
        }
        .overlay(alignment: .topLeading) {
            Circle()
                .fill(已定位 ? Color.accentColor : 边线色)
                .frame(width: 7, height: 7)
                .offset(x: 76, y: 13)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .background(Color.accentColor.opacity(已定位 && 高亮整行 ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder
    private func 段落正文(_ 文字: String?) -> some View {
        if let 文字, !文字.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(高亮(文字, 搜索: 搜索))
        } else {
            Text("本段未识别到文字").font(.footnote).foregroundStyle(次要色)
        }
    }

    private func 转录状态栏(稿: 转录控制器.文字稿?, 工作: 转录控制器.文字稿?) -> some View {
        let 有旧稿 = 稿?.有文字 == true
        let 状态 = 转录.状态列表[编号]
        return 状态栏 {
            switch 状态 {
            case .转录中:
                let 进度 = 工作?.进度 ?? 0
                let 百分比 = 进度.formatted(.percent.precision(.fractionLength(0)))
                HStack(spacing: 6) {
                    Text("\(有旧稿 ? "正在重新转录" : "正在转录") · \(百分比)")
                    处理进度(进度)
                }
            case let .失败(原因):
                Text(有旧稿 ? "重转未完成，当前文字稿仍可用 · \(原因)" : "转录未完成 · \(原因)")
                    .foregroundStyle(状态错误色)
            case nil:
                if !转录.已配置密钥 {
                    Text("尚未配置转录")
                } else if 有旧稿 {
                    Text("已有文字稿，可重新转录")
                } else {
                    Text(稿 == nil ? "还没有文字稿" : "这次转录没有识别出文字")
                }
            }
        } 操作: {
            if 有旧稿, 稿?.已完成 == true, 工作 == nil, 状态 != .转录中 {
                if 转录.正在分组.contains(编号) {
                    Text("正在按主题分组…")
                } else {
                    Button(稿?.主题列表 == nil ? "按主题分组" : "重新分组") {
                        guard 自动保存正文() else { return }
                        Task { await 转录.生成主题(编号: 编号) }
                    }
                    .help("将文字稿发送给当前配置的文本服务，用于判断主题与子段")
                }
            }
            switch 状态 {
            case .转录中: EmptyView()
            case .失败: 转录按钮("重试转录")
            case nil: 转录按钮(稿 == nil ? "开始转录" : "重新转录")
            }
        }
    }

    private var 状态错误色: Color { Color(red: 150 / 255, green: 47 / 255, blue: 35 / 255) }

    private func 处理进度(_ 进度: Double? = nil) -> some View {
        ProgressView(value: 进度)
            .progressViewStyle(.linear)
            .controlSize(.small)
            .frame(width: 64)
            .accessibilityLabel("处理进度")
    }

    private func 状态栏<说明: View, 操作组: View>(
        @ViewBuilder _ 说明视图: () -> 说明, @ViewBuilder 操作: () -> 操作组
    ) -> some View {
        let 说明 = 说明视图().fixedSize(horizontal: false, vertical: true)
        let 按钮 = HStack(spacing: 6, content: 操作)
            .buttonStyle(状态栏按钮样式())
        let 背景 = RoundedRectangle(cornerRadius: 8)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                说明.frame(maxWidth: .infinity, alignment: .leading)
                按钮.fixedSize()
            }
            .frame(minWidth: 285)
            VStack(alignment: .leading, spacing: 4) {
                说明
                按钮.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(次要色)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .padding(.vertical, 4)
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .background(Color(red: 241 / 255, green: 245 / 255, blue: 251 / 255), in: 背景)
        .overlay { 背景.strokeBorder(Color(red: 228 / 255, green: 234 / 255, blue: 243 / 255)) }
    }

    private struct 状态栏按钮样式: ButtonStyle {
        var 主操作 = false
        @Environment(\.isEnabled) private var 可用

        func makeBody(configuration: Configuration) -> some View {
            let 边框 = RoundedRectangle(cornerRadius: 6)
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(主操作 ? Color.white : Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255))
                .padding(.horizontal, 8)
                .frame(minHeight: 28)
                .background((主操作 ? Color.accentColor : Color.white).opacity(configuration.isPressed ? 0.6 : 1), in: 边框)
                .overlay { 边框.strokeBorder(Color(red: 224 / 255, green: 229 / 255, blue: 237 / 255)) }
                .opacity(可用 ? 1 : 0.5)
        }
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
            (回听.正在播放 ? 界面图标.暂停 : .播放).图像(17)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(悬停播放 ? Color(red: 56 / 255, green: 65 / 255, blue: 87 / 255)
                    : Color(red: 39 / 255, green: 43 / 255, blue: 59 / 255), in: Circle())
        }
        .buttonStyle(.plain)
        .onHover { 悬停播放 = $0 }
        .accessibilityLabel(回听.正在播放 ? "暂停" : "播放")
    }

    private func 提交播放定位(_ 秒数: TimeInterval) {
        guard 回听.已就绪, 秒数.isFinite else { return }
        回听.定位(秒数)
        guard let 帧 = 转录.文字稿列表[编号]?.就近文字段落帧(秒数: 回听.位置) else { return }
        当前段落帧 = 帧
        当前页签 = .文字稿
        播放条定位序号 = UUID()
    }

    private var 进度条: some View {
        let 有效范围 = 0...(时长 > 0 ? 时长 : 1)
        let 有效标记 = 标记.indices.filter { 有效范围.contains(标记[$0]) }
        let 末端留白: CGFloat = 6

        return VStack(spacing: 0) {
            GeometryReader { 几何 in
                let 轨道宽 = max(1, 几何.size.width - 2 * 末端留白)
                let 进度宽 = 轨道宽 * ((拖动预览 ?? 回听.位置) / 有效范围.upperBound)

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
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($拖动预览) { 拖动, 预览, _ in
                        let 比例 = min(max(0, (拖动.location.x - 末端留白) / 轨道宽), 1)
                        预览 = 比例 * 时长
                    }
                    .onEnded { 拖动 in
                        提交播放定位((拖动.location.x - 末端留白) / 轨道宽 * 时长)
                    })
            }
            .frame(height: 16)
            .accessibilityRepresentation {
                Slider(value: Binding(get: { 回听.位置 }, set: { 提交播放定位($0) }), in: 有效范围) {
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
                            界面图标.旗形.图像(13)
                                .foregroundStyle(已选 ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(red: 162 / 255, green: 169 / 255, blue: 179 / 255)))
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
        Text("\(时间(拖动预览 ?? 回听.位置)) / \(时间(时长))")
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

func 高亮(_ 正文: String, 搜索: String, 定位: Bool = false) -> AttributedString {
    var 结果 = AttributedString(正文)
    if 定位 { 结果.backgroundColor = Color.accentColor.opacity(0.16) }
    let 词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
    if !词.isEmpty, let 命中 = 正文.localizedStandardRange(of: 词),
       let 开始 = AttributedString.Index(命中.lowerBound, within: 结果),
       let 结束 = AttributedString.Index(命中.upperBound, within: 结果) {
        结果[开始..<结束].backgroundColor = .yellow.opacity(0.38)
    }
    return 结果
}

private struct 关键事项行: View {
    let 事项: 整理控制器.待办
    @Binding var 已确认: Bool
    let 待确认删除: Bool
    let 焦点: FocusState<关键事项焦点?>.Binding
    let 请求删除: () -> Void
    let 取消删除: () -> Void
    @State private var 悬停行 = false
    @State private var 悬停按钮 = false

    private var 强调: Bool { 悬停按钮 || 焦点.wrappedValue == .删除(事项.id) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                Toggle(事项.正文, isOn: $已确认)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .frame(height: 21)
                Text(事项.正文)
                    .font(.custom("PingFang SC", fixedSize: 14))
                    // 苹方 14 pt 在 macOS 上的默认行高为 20 pt。
                    .lineSpacing(1)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { 已确认.toggle() }
                    .accessibilityHidden(true)
            }
            Button(action: 请求删除) {
                (待确认删除 ? 界面图标.勾选 : .回收站).图像()
            }
            .buttonStyle(事项删除样式(待确认: 待确认删除, 强调: 强调))
            .accessibilityLabel("\(待确认删除 ? "确认删除" : "删除")：\(事项.正文)")
            .help(待确认删除 ? "确认删除（Esc 取消）" : "删除事项")
            .focused(焦点, equals: .删除(事项.id))
            .onHover { 悬停按钮 = $0 }
            .opacity(悬停行 || 待确认删除 || 强调 ? 1 : 0)
            .allowsHitTesting(悬停行 || 待确认删除 || 强调)
            .background {
                if 待确认删除 { 事项删除取消监听(取消: 取消删除) }
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onHover { 悬停行 = $0 }
    }
}

private struct 事项删除样式: ButtonStyle {
    let 待确认: Bool
    let 强调: Bool

    func makeBody(configuration: Configuration) -> some View {
        let 底色: Color = switch (待确认, 强调, configuration.isPressed) {
        case (true, _, true): Color(red: 247 / 255, green: 198 / 255, blue: 193 / 255)
        case (true, true, _): Color(red: 250 / 255, green: 215 / 255, blue: 211 / 255)
        case (true, _, _), (_, true, _): Color(red: 252 / 255, green: 232 / 255, blue: 230 / 255)
        default: .clear
        }
        return configuration.label
            .foregroundStyle(待确认 || 强调
                ? Color(red: 161 / 255, green: 39 / 255, blue: 34 / 255)
                : Color(red: 104 / 255, green: 117 / 255, blue: 135 / 255))
            .frame(width: 24, height: 24)
            .background(底色, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
    }
}

private struct 事项删除取消监听: NSViewRepresentable {
    let 取消: () -> Void

    func makeNSView(context: Context) -> 监听视图 {
        let 视图 = 监听视图()
        视图.取消 = 取消
        视图.开始()
        return 视图
    }

    func updateNSView(_ nsView: 监听视图, context: Context) {
        nsView.取消 = 取消
    }

    static func dismantleNSView(_ nsView: 监听视图, coordinator: ()) {
        if let 监听 = nsView.监听 { NSEvent.removeMonitor(监听) }
    }

    final class 监听视图: NSView {
        var 取消: (() -> Void)?
        var 监听: Any?

        func 开始() {
            监听 = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] 事件 in
                guard let self, let window else { return 事件 }
                if 事件.type == .keyDown {
                    guard window.isKeyWindow, 事件.keyCode == 53 else { return 事件 }
                    取消?()
                    return nil
                }
                if 事件.window !== window || !bounds.contains(convert(事件.locationInWindow, from: nil)) {
                    取消?()
                }
                return 事件
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
