import AppKit
import SoundcoreKit
import SwiftUI

private enum 关键事项焦点: Hashable {
    case 页签(String), 事项(UUID), 编辑(UUID), 删除(UUID)
}

@MainActor
final class 回听位置记录 {
    private var 最近录音: UInt32?
    private var 库版本: Int?
    private var 详情标识: UUID?
    private var 位置: TimeInterval = 0

    func 进入(_ 录音: UInt32, 库版本: Int, 详情标识: UUID) -> TimeInterval {
        if 最近录音 != 录音 || self.库版本 != 库版本 { 位置 = 0 }
        最近录音 = 录音
        self.库版本 = 库版本
        self.详情标识 = 详情标识
        return 位置
    }

    func 离开(_ 详情标识: UUID, 位置: TimeInterval) {
        guard self.详情标识 == 详情标识 else { return }
        self.位置 = 位置
        self.详情标识 = nil
    }

    func 清除() {
        最近录音 = nil
        详情标识 = nil
        位置 = 0
    }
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
    private struct 原文命中: Hashable, TextAttribute {
        let 帧: Int64
        let 段内序号: Int
    }
    private struct 切片定位: Hashable { let 帧: Int64 }
    private struct 阅读块坐标: Hashable { let 帧: Int64 }
    private struct 文字稿跳转 {
        enum 目标 { case 切片(Int64), 段落(Int64), 原文(原文命中) }
        let id = UUID()
        let 目标: 目标
    }

    let 标题: String
    let 保存标题: (String) throws -> Void
    let 只读: Bool
    let 录音时长: TimeInterval
    let 窗口宽度: CGFloat
    let 内容宽度: CGFloat
    let 边距: CGFloat
    let 处理下一条: (() -> Void)?
    let 来自待处理: Bool
    let 队列: [录音整理队列.条目]?
    let 打开队列录音: (本机录音库.条目) -> Void
    let 录制信息: String
    let 录音状态: String
    let 文件: URL
    let 标记: [TimeInterval]
    let 次要色: Color
    let 边线色: Color
    let 编号: UInt32
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 搜索: String
    let 初始整理页: 整理控制器.类型?
    let 初始文字稿: Bool
    let 正在配置转录: Bool
    let 转录操作: () -> Void
    let 标签页: 整理控制器.类型?
    let 标签定位: Int
    let 打开标签: (String) -> Void
    let 编辑标签键: 整理控制器.键?
    let 编辑标签: (整理控制器.键) -> Void
    let 标签入口已消失: () -> Void
    let 命中帧: Int64?
    let 命中页: 整理控制器.类型?
    let 命中事项: UUID?
    let 搜索定位序号: Int?
    let 备份: 备份控制器
    let 库版本: Int
    let 位置记录: 回听位置记录
    let 录音匣控制: 录音匣控制器
    let 继续回听: 本机录音库.回听进度?
    let 显示回听错误: (String) -> Void
    let 打开摘要图: (String, @escaping () -> Void) -> Void
    @State private var 实播音频: 本机录音库.回听进度.音频标识?
    @State private var 已保存回听时间: Date?
    @State private var 详情标识 = UUID()
    @FocusState private var 转录入口聚焦: Bool
    @State private var 显示转录完成 = false
    @State private var 当前段落帧: Int64?
    @State private var 待跳转: 文字稿跳转?
    @State private var 段落居顶 = false
    @State private var 原文查询 = ""
    @FocusState private var 原文搜索聚焦: Bool
    @State private var 原文命中列表: [原文命中] = []
    @State private var 原文命中序号: Int?
    @State private var 待定位原文: 原文命中?
    @Environment(\.accessibilityReduceMotion) private var 减少动态效果
    @FocusState private var 整理流转聚焦: Bool
    @State private var 编辑索引: Int?
    @State private var 编辑文字 = ""
    @State private var 展开切片: Int?
    @State private var 待滚动切片: 切片定位?
    @State private var 滚动请求 = UUID()
    @State private var 所选变更: Set<UUID> = []
    @State private var 待确认删除: UUID?
    @State private var 删除事项错误: String?
    @State private var 编辑事项: UUID?
    @State private var 事项正文 = ""
    @State private var 事项保存错误: String?
    @FocusState private var 事项焦点: 关键事项焦点?
    @State private var 编辑错误: String?
    @FocusState private var 聚焦段落: Int?
    @State private var 摘要草稿: String?
    @State private var 展开手写摘要 = false
    @State private var 摘要来源稿: 转录控制器.文字稿?
    @State private var 摘要保存错误: String?

    @State private var 回听 = 回听控制器()
    @State private var 当前页签: 页签 = .文字稿

    private var 页内关键词: String { 原文查询.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var 文字稿高亮词: String {
        if 命中帧 != nil { return 页内关键词 }
        return 页内关键词.isEmpty ? 搜索 : 页内关键词
    }
    private var 当前原文命中: 原文命中? {
        原文命中序号.map { 原文命中列表[$0] }
    }

    var body: some View {
        let 标题状态 = if !只读, 转录.文字稿列表[编号]?.有文字 != true, case .失败 = 转录.状态列表[编号] {
            "转录失败"
        } else {
            录音状态
        }
        VStack(alignment: .leading, spacing: 只读 ? 0 : 12) {
            录音标题栏(标题: 标题, 编号: 编号, 稿: 转录.文字稿列表[编号], 整理: 整理,
                     内容宽度: 内容宽度, 只读标题字号: min(42, max(28, 窗口宽度 * 0.038)),
                     录制信息: 录制信息, 录音状态: 标题状态, 保存: 只读 ? nil : 保存标题)
                .padding(.horizontal, 边距)
                .padding(.top, 只读 ? 0 : 22)

            HStack(spacing: 只读 ? 20 : 14) {
                ForEach(页签.allCases, id: \.self) { 页 in
                    let 选中 = 当前页签 == 页
                    let 强调 = 只读 ? 工作台配色.辅助操作 : 工作台配色.强调
                    Button {
                        guard 当前页签 != .待办 || 页 == .待办 || 保存事项正文() else { return }
                        guard 当前页签 != .文字稿 || 页 == .文字稿 || 自动保存正文() else { return }
                        当前页签 = 页
                    } label: {
                        VStack(spacing: 只读 ? 0 : 6) {
                            HStack(spacing: 4) {
                                Text(页.rawValue)
                                if 页 == .待办, let 事项 = 整理.结果列表[编号]?.待办列表 {
                                    Text(事项.count, format: .number)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                                .font(只读 ? .system(size: 14, weight: 选中 ? .bold : .regular) : nil)
                                .fontWeight(选中 ? (只读 ? .bold : .semibold) : .regular)
                                .foregroundStyle(选中 ? 强调 : 只读 ? 工作台配色.次级正文 : 工作台配色.正文)
                                .padding(.horizontal, 只读 ? 0 : 5)
                                .frame(height: 只读 ? 41 : nil)
                            Rectangle()
                                .fill(选中 ? 强调 : .clear)
                                .frame(height: 2)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .focused($事项焦点, equals: .页签(页.rawValue))
                    .accessibilityAddTraits(选中 ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { 边线色.frame(height: 1) }
            .padding(.horizontal, 边距)
            .padding(.top, 只读 ? 8 : 0)
            正文与队列
                .padding(.top, 只读 ? (当前页签 == .文字稿 ? 23 : 14) : 0)
            if !只读, !来自待处理, let 处理下一条 {
                Button("处理下一条 →", action: 处理下一条)
                    .padding(.horizontal, 边距)
            }
            if !只读 {
                回听播放器(回听: 回听, 标题: 标题, 窗口宽度: 窗口宽度,
                      文件: 文件, 标记: 标记, 边距: 边距, 提交定位: 提交播放定位,
                      可定位文字稿: 转录.文字稿列表[编号]?.有文字 == true,
                      定位文字稿: { 定位文字稿(回听.当前位置) })
            }
        }
        .onAppear { 准备回听() }
        .onChange(of: 回听.正在播放) { _, 播放中 in
            if !播放中 { 保存实播进度() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            回听.暂停()
            保存实播进度()
        }
        .onChange(of: 备份.恢复锁定) { _, 锁定 in
            if 锁定 { 回听.暂停() }
        }
        .onChange(of: 标签页) { 定位标签页() }
        .onChange(of: 标签定位) { 定位标签页() }
        .onChange(of: 转录.文字稿列表[编号]?.有文字 == true) { _, 有文字 in
            显示转录完成 = !只读 && 有文字 && 当前页签 == .文字稿
        }
        .onChange(of: 当前页签) { 旧页, _ in
            if 旧页 == .文字稿 { 显示转录完成 = false }
            if 旧页 == .摘要 { 自动保存摘要() }
            if 旧页 == .待办 { 保存事项正文() }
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
            保存事项正文()
            回听.暂停()
            保存实播进度()
            if 库版本 == 备份.库版本, 回听.已就绪 {
                位置记录.离开(详情标识, 位置: 回听.位置)
            }
        }
        .task(id: 回听.正在播放) { await 回听.更新播放进度() }
    }

    private var 正文与队列: some View {
        let 紧凑 = 窗口宽度 <= 850
        return VStack(alignment: .leading, spacing: 9) {
            if 紧凑, let 队列 {
                录音整理队列(条目列表: 队列, 当前录音: 编号, 紧凑: true, 打开: 切换队列录音)
            }
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if 减少动态效果 {
                        页签正文
                    } else {
                        页签正文.keyframeAnimator(initialValue: 1.0, trigger: 当前页签) { 视图, 进度 in
                            视图.opacity(0.6 + 0.4 * 进度).offset(y: 4 * (1 - 进度))
                        } keyframes: { _ in
                            MoveKeyframe(0)
                            LinearKeyframe(1, duration: 0.20, timingCurve: .easeOut)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if !紧凑, let 队列 {
                    录音整理队列(条目列表: 队列, 当前录音: 编号, 紧凑: false, 打开: 切换队列录音)
                        .frame(width: 200)
                }
            }
        }
        .padding(.horizontal, 边距)
    }

    private var 后续整理页: 页签? {
        let 待整理 = 整理.待整理(编号, 转录.文字稿列表[编号])
        if 当前页签 == .文字稿, 待整理.contains(.摘要) { return .摘要 }
        if 当前页签 != .待办, 待整理.contains(.待办) { return .待办 }
        if 当前页签 == .待办, !待整理.contains(.待办), 待整理.contains(.摘要) { return .摘要 }
        return nil
    }

    @ViewBuilder
    private var 整理流转栏: some View {
        if let 处理下一条 {
            整理流转按钮("处理下一条", 显示箭头: false) {
                guard 保存当前内容() else { return }
                处理下一条()
            }
        } else if let 后续整理页 {
            整理流转按钮("继续整理") {
                guard 保存当前内容() else { return }
                当前页签 = 后续整理页
                事项焦点 = .页签(后续整理页.rawValue)
            }
        }
    }

    private func 整理流转按钮(_ 标题: String, 显示箭头: Bool = true, 执行: @escaping () -> Void) -> some View {
        Button(action: 执行) {
            HStack(spacing: 4) {
                Text(标题)
                if 显示箭头 {
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(状态栏按钮样式(主操作: true))
        .弹窗键盘按钮(执行: 执行)
        .focused($整理流转聚焦)
        .弹窗焦点边线(整理流转聚焦, 圆角: 6)
    }

    private func 保存当前内容() -> Bool {
        switch 当前页签 {
        case .摘要: 自动保存摘要()
        case .待办: 保存事项正文()
        case .文字稿: 自动保存正文()
        }
    }

    private func 切换队列录音(_ 录音: 本机录音库.条目) {
        guard 保存当前内容() else { return }
        if 录音.id == 编号 {
            let 待整理 = 整理.待整理(编号, 转录.文字稿列表[编号])
            当前页签 = 待整理.first.map { $0 == .摘要 ? .摘要 : .待办 } ?? .文字稿
        } else {
            打开队列录音(录音)
        }
    }

    private func 准备回听() {
        if 只读 {
            位置记录.清除()
            当前页签 = 整理.结果列表[编号]?.摘要 == nil ? .文字稿 : .摘要
            return
        }
        let 本次位置 = 位置记录.进入(编号, 库版本: 库版本, 详情标识: 详情标识)
        实播音频 = .init(文件: 文件)
        回听.打开(文件)
        if let 继续回听 {
            当前页签 = .文字稿
            if 继续回听.音频 == 实播音频, 回听.已就绪, 继续回听.位置 < 回听.时长 {
                回听.定位(继续回听.位置)
                定位文字稿(回听.位置)
                回听.切换播放()
                if 回听.正在播放 { return }
            } else if 回听.已就绪 {
                显示回听错误("录音音频已变化，上次进度已失效。")
            }
            do { try 录音匣控制.清除回听进度(继续回听, 编号: 编号) }
            catch { 显示回听错误("清除回听进度失败：\(error.localizedDescription)") }
            return
        }
        if 命中帧 == nil { 回听.定位(本次位置) }
        if 初始文字稿 { 当前页签 = .文字稿 }
        else if let 初始整理页 { 当前页签 = 初始整理页 == .摘要 ? .摘要 : .待办 }
        else if 整理.结果列表[编号]?.摘要 != nil { 当前页签 = .摘要 }
        定位命中()
    }

    private func 保存实播进度() {
        guard 库版本 == 备份.库版本, !备份.恢复锁定, let 实播音频,
              回听.已就绪, let 实播 = 回听.实际播放, 实播.时间 != 已保存回听时间 else { return }
        let 进度 = 本机录音库.回听进度(位置: 实播.位置, 时长: 回听.时长, 播放时间: 实播.时间, 音频: 实播音频)
        do {
            try 录音匣控制.保存回听进度(进度, 编号: 编号)
            已保存回听时间 = 实播.时间
        } catch {
            显示回听错误("保存回听进度失败：\(error.localizedDescription)")
        }
    }

    @ViewBuilder
    private var 页签正文: some View {
        if 当前页签 == .文字稿 {
            文字稿页面
        } else {
            ScrollViewReader { 滚动 in
                ScrollView {
                    整理内容(当前页签 == .摘要 ? .摘要 : .待办)
                        .id(当前页签)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 12)
                }
                .task(id: 搜索定位序号) {
                    guard 当前页签 == .待办, let 命中事项 else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    滚动.scrollTo(命中事项, anchor: .center)
                    事项焦点 = .事项(命中事项)
                }
            }
        }
    }

    @discardableResult
    private func 自动保存摘要() -> Bool {
        if 只读 { return true }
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
            if 只读 {
                if let 摘要 = 整理.结果列表[编号]?.摘要 { 摘要编辑器(正文: 摘要, 打开预览: 打开摘要图) }
            } else {
                摘要编辑器(
                    正文: 摘要草稿 ?? 整理.结果列表[编号]?.摘要 ?? "",
                    编辑: { 文字 in
                        if 摘要草稿 == nil { 摘要来源稿 = 转录.文字稿列表[编号] }
                        摘要草稿 = 文字
                    },
                    失焦: { 自动保存摘要() },
                    打开预览: 打开摘要图
                )
                if let 摘要保存错误 {
                    异常提示("摘要自动保存失败 · \(摘要保存错误)") {
                        Button("重试") { 自动保存摘要() }
                    }
                }
            }
        }
    }

    @discardableResult
    private func 自动保存正文() -> Bool {
        if 只读 { return true }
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
        let 首次生成空态 = !只读 && !已有 && 有文字稿 && !忙 && 错误 == nil && 草稿 == nil
        let 普通零条结果 = 类型 == .待办 && 结果?.待办列表?.isEmpty == true
            && 有文字稿 && !忙 && 错误 == nil && 草稿 == nil && !过期

        func 生成整理() {
            guard 类型 == .摘要 ? 自动保存摘要() : 保存事项正文() else { return }
            所选变更.removeAll()
            Task { await 整理.生成(键, 转录: 转录) }
        }

        return VStack(alignment: .leading, spacing: 10) {
            if 只读 {
                if !已有 {
                    if 类型 == .待办 {
                        关键事项空态(当前页签.空状态, 顶部间距: 49)
                    } else {
                        Text(当前页签.空状态).font(.system(size: 12)).foregroundStyle(次要色)
                    }
                } else {
                    let 标签 = 整理.标签(键)
                    if !标签.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(标签, id: \.self) { 名称 in
                                    Text(名称)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(工作台配色.辅助操作)
                                        .padding(.horizontal, 10)
                                        .frame(height: 29)
                                        .background(工作台配色.选中, in: Capsule())
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .padding(.bottom, 5)
                    }
                }
            } else if 首次生成空态 {
                if 来自待处理 && (后续整理页 != nil || 处理下一条 != nil) {
                    状态栏(显示容器: false) { EmptyView() } 操作: { EmptyView() }
                }
                VStack(spacing: 10) {
                    Text("尚未生成\(内容名)")
                        .font(.system(size: 14))
                        .foregroundStyle(工作台配色.次要文字)
                    Button(首次, action: 生成整理)
                        .buttonStyle(状态栏按钮样式(主操作: true, 高度: 类型 == .待办 ? 34 : 28))
                    if 类型 == .摘要, !展开手写摘要 {
                        Button("手写摘要") { 展开手写摘要 = true }
                            .buttonStyle(状态栏按钮样式())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .padding(.bottom, 24)
            } else {
                状态栏(显示容器: (类型 != .摘要 || !已有) && !普通零条结果) {
                    if 已有 {
                        录音标签栏(标签: 整理.标签(键), 选择器已打开: 编辑标签键 == 键,
                              打开标签: 打开标签, 编辑标签: { 编辑标签(键) }, 入口已消失: 标签入口已消失)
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
                        if 类型 == .摘要 {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 16, height: 16)
                                .accessibilityLabel("处理进度")
                        } else {
                            处理进度()
                        }
                    } else if 有文字稿 {
                        if let 错误 {
                            if 类型 == .待办 {
                                if 草稿 != nil {
                                    状态说明("确认保存失败，当前关键事项和候选均已保留，可再次确认。\(错误)", 出错: true)
                                } else {
                                    状态说明(已有 ? "更新失败，当前\(内容名)仍可用。\(错误)" : 错误, 出错: true)
                                }
                            }
                        } else if 草稿 != nil {
                            if 类型 == .待办 {
                                状态说明("确认后才会应用新版，当前内容仍可查看。")
                            }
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
                                   : "重试生成", action: 生成整理)
                        }
                    }
                }
                .zIndex(1)
                if 类型 == .摘要, !忙 {
                    if let 错误 {
                        Text(草稿 != nil ? "确认摘要失败，当前摘要和新版候选均已保留。\(错误)"
                             : 已有 ? "更新失败，当前摘要仍可用。\(错误)" : 错误)
                            .font(.system(size: 12))
                            .foregroundStyle(状态错误色)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if 草稿 != nil {
                        Text("确认后才会应用新版，当前内容仍可查看。")
                            .font(.system(size: 12))
                            .foregroundStyle(次要色)
                    }
                }
                if !忙, 有文字稿, let 草稿 {
                    整理预览(键, 草稿: 草稿)
                }
            }
            if 类型 == .摘要, 已有 || 展开手写摘要 || (!首次生成空态 && !忙 && 错误 == nil) { 摘要正文 }
            if 类型 == .待办, let 待办 = 结果?.待办列表 {
                if let 删除事项错误 { 异常提示(删除事项错误) }
                if let 事项保存错误 {
                    异常提示(事项保存错误) {
                        Button("重试保存") { 保存事项正文() }
                    }
                }
                if 待办.isEmpty {
                    if 只读 || 普通零条结果 {
                        关键事项空态("未发现关键事项", 顶部间距: 只读 ? 49 : 39)
                    } else {
                        Text("未发现关键事项").foregroundStyle(次要色)
                    }
                }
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
                                .padding(.bottom, 只读 ? 0 : 3)
                                .accessibilityAddTraits(.isHeader)
                                ForEach(同类) { 条 in
                                    关键事项行(
                                        事项: 条,
                                        已确认: 只读 ? nil : Binding(
                                            get: { 条.完成 }, set: { _ in 整理.切换待办(编号, 条.id) }),
                                        搜索命中: 命中事项 == 条.id,
                                        待确认删除: 待确认删除 == 条.id,
                                        编辑正文: 编辑事项 == 条.id ? $事项正文 : nil,
                                        焦点: $事项焦点,
                                        开始编辑: { 开始编辑事项(条) },
                                        结束编辑: { if 编辑事项 == 条.id { 保存事项正文() } },
                                        请求删除: { 操作删除事项(条.id, 待办: 待办) },
                                        取消删除: { 待确认删除 = nil }
                                    )
                                    .id(条.id)
                                    .overlay(alignment: .bottom) {
                                        (只读 ? 工作台配色.边线 : 边线色).frame(height: 1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if !只读 && !来自待处理 && 初始整理页 != nil && 整理.待整理(编号, 稿).contains(其他) {
                Button("去\(其他.显示名称)") {
                    guard 类型 != .待办 || 保存事项正文() else { return }
                    当前页签 = 其他 == .摘要 ? .摘要 : .待办
                }
            }
        }
    }

    private func 关键事项空态(_ 说明: String, 顶部间距: CGFloat) -> some View {
        Text(说明)
            .font(.custom("PingFang SC", fixedSize: 14))
            .foregroundStyle(工作台配色.次要文字)
            .frame(maxWidth: .infinity)
            .padding(.top, 顶部间距)
            .padding(.bottom, 34)
    }

    private func 开始编辑事项(_ 条: 整理控制器.待办) {
        guard 编辑事项 != 条.id, 保存事项正文() else { return }
        待确认删除 = nil
        事项正文 = 条.正文
        编辑事项 = 条.id
    }

    @discardableResult
    private func 保存事项正文() -> Bool {
        if 只读 { return true }
        guard let 编辑事项 else { return true }
        guard 库版本 == 备份.库版本 else { return false }
        do {
            try 整理.编辑待办(编号, 编辑事项, 正文: 事项正文)
            self.编辑事项 = nil
            事项保存错误 = nil
            return true
        } catch {
            事项保存错误 = "保存关键事项失败。\(error.localizedDescription)"
            return false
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
        guard 保存事项正文() else { return }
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
                摘要编辑器(正文: 摘要, 打开预览: 打开摘要图)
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
            guard 键.类型 == .摘要 ? 自动保存摘要() : 保存事项正文() else { return }
            整理.保留(键, 稿: 稿)
        }
        Button {
            guard 键.类型 == .摘要 ? 自动保存摘要() : 保存事项正文() else { return }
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
        guard 搜索定位序号 != nil else { return }
        if let 命中页 { 当前页签 = 命中页 == .摘要 ? .摘要 : .待办 }
        guard let 命中帧, let 稿 = 转录.文字稿列表[编号],
              稿.段落列表.contains(where: { $0.开始帧 == 命中帧 }) else { return }
        更新原文命中(关键词: "")
        原文查询 = ""
        跳至文字稿(命中帧)
        回听.定位标记(Double(命中帧) / 稿.采样率)
    }

    private func 跳至文字稿(_ 帧: Int64, 居顶: Bool = false) {
        待定位原文 = nil
        当前段落帧 = 帧
        当前页签 = .文字稿
        待滚动切片 = nil
        段落居顶 = 居顶
        待跳转 = 文字稿跳转(目标: 居顶 ? .段落(帧) : .切片(帧))
    }

    private func 更新原文查询(_ 查询: String) {
        let 关键词 = 查询.trimmingCharacters(in: .whitespacesAndNewlines)
        if 关键词 != 页内关键词 {
            guard 自动保存正文() else { return }
            更新原文命中(关键词: 关键词)
        }
        原文查询 = 查询
    }

    private func 更新原文命中(关键词: String) {
        原文命中序号 = nil
        待定位原文 = nil
        if let 待跳转, case .原文 = 待跳转.目标 { self.待跳转 = nil }
        guard !关键词.isEmpty, let 稿 = 转录.文字稿列表[编号] else {
            原文命中列表 = []
            return
        }
        原文命中列表 = 稿.段落列表.flatMap { 段 in
            文字匹配范围(段.文字 ?? "", 关键词: 关键词).indices.map {
                原文命中(帧: 段.开始帧, 段内序号: $0)
            }
        }
    }

    private func 切换原文命中(_ 方向: Int) {
        let 数量 = 原文命中列表.count
        guard 数量 > 0, 自动保存正文() else { return }
        let 序号: Int
        if 方向 == 0 { 序号 = 0 }
        else if let 当前 = 原文命中序号 { 序号 = (当前 + 方向 + 数量) % 数量 }
        else { 序号 = 方向 < 0 ? 数量 - 1 : 0 }
        let 命中 = 原文命中列表[序号]
        聚焦段落 = nil
        编辑索引 = nil
        展开切片 = nil
        原文命中序号 = 序号
        当前段落帧 = 命中.帧
        待滚动切片 = nil
        段落居顶 = true
        待跳转 = 文字稿跳转(目标: .原文(命中))
    }

    private func 滚动至切片(_ 帧: Int64, 滚动: ScrollViewProxy) {
        guard let 稿 = 转录.文字稿列表[编号],
              let 索引 = 稿.段落列表.firstIndex(where: { $0.开始帧 == 帧 }) else { return }
        guard let 块 = 稿.阅读块列表.first(where: { $0.切片.contains(索引) }) else { return }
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

    private var 文字稿页面: some View {
        let 稿 = 转录.文字稿列表[编号]
        let 工作 = 转录.任务列表[编号]
        return VStack(alignment: .leading, spacing: 9) {
            if 只读 {
                if 稿?.有文字 != true {
                    Text(页签.文字稿.空状态)
                        .font(.custom("PingFang SC", fixedSize: 14))
                        .foregroundStyle(工作台配色.次要文字)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 34)
                }
            } else {
                if 稿?.有文字 != true, 转录.状态列表[编号] == .转录中 {
                    VStack(spacing: 10) {
                        Text("正在转录录音…")
                            .font(.system(size: 14))
                        转录按钮("转录中…", 高度: 34)
                            .disabled(true)
                        转录进度(工作?.进度 ?? 0)
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(工作台配色.次要文字)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                    .padding(.bottom, 24)
                } else if 稿?.有文字 != true, case let .失败(原因) = 转录.状态列表[编号] {
                    VStack(spacing: 10) {
                        Text("上次转录失败")
                            .font(.system(size: 14))
                        转录按钮("AI 转录", 高度: 34)
                        Text(原因)
                            .font(.system(size: 12))
                            .foregroundStyle(状态错误色)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(工作台配色.次要文字)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                    .padding(.bottom, 24)
                } else if 稿 == nil, 工作 == nil, 转录.状态列表[编号] == nil {
                    VStack(spacing: 10) {
                        Text("这条录音尚未转录")
                            .font(.system(size: 14))
                        转录按钮("AI 转录", 高度: 34)
                        if !转录.已配置密钥 {
                            Text("尚未配置转录")
                                .font(.system(size: 12))
                        }
                    }
                    .foregroundStyle(工作台配色.次要文字)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                    .padding(.bottom, 24)
                } else {
                    转录状态栏(稿: 稿, 工作: 工作)
                }
                if let 错误 = 转录.分组错误[编号] {
                    异常提示("生成段落导航失败 · \(错误)")
                }
            }
            if let 稿, 稿.有文字 {
                let 可编辑 = !只读 && 工作 == nil && 转录.状态列表[编号] != .转录中
                let 阅读块 = 稿.阅读块列表
                let 主题起点 = Dictionary((稿.主题列表 ?? []).map { ($0.start, $0) },
                                      uniquingKeysWith: { 首项, _ in 首项 })
                let 标题 = 阅读块.flatMap { 块 in
                    let 起点 = 块.切片.lowerBound
                    let 名称 = 块.子标题 ?? 主题起点[起点]?.title ?? "第 \(起点 + 1) 段"
                    return repeatElement(名称, count: 块.切片.count)
                }
                GeometryReader { 几何 in
                    let 紧凑 = 窗口宽度 <= 640
                    let 搜索反馈高度: CGFloat = 页内关键词.isEmpty ? 0 : 27
                    let 列表可用高度 = max(0, 几何.size.height - (紧凑 ? 205 : 105) - 搜索反馈高度)
                    let 排列 = 紧凑
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                    let 导航段落 = 阅读块.map(\.切片.lowerBound)
                    let 主题标题 = 主题起点.filter { $0.value.subtopics?.isEmpty == false }.mapValues(\.title)
                    let 所选索引 = 当前段落帧.flatMap { 帧 in 稿.段落列表.firstIndex { $0.开始帧 == 帧 } }
                    let 所选导航 = 所选索引.flatMap { 索引 in
                        阅读块.first { $0.切片.contains(索引) }?.切片.lowerBound
                    }
                    排列 {
                        段落导航(稿, 可见段落: 导航段落, 标题: 标题, 主题标题: 主题标题,
                              所选索引: 所选导航, 列表高限: min(紧凑 ? 92 : 316, 列表可用高度))
                            .frame(width: 紧凑 ? 几何.size.width : min(195, max(138, 几何.size.width - 16)))
                        GeometryReader { 正文几何 in
                            文字稿滚动区(稿, 阅读块: 阅读块, 标题: 标题,
                                  可编辑: 可编辑, 视口高度: 正文几何.size.height)
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: 稿?.段落列表) { 更新原文命中(关键词: 页内关键词) }
    }

    private var 原文搜索栏: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("搜索原文")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(文字稿强调色)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 只读 ? 4 : 0)
            HStack(spacing: 4) {
                TextField("输入关键词", text: Binding(get: { 原文查询 }, set: { 更新原文查询($0) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($原文搜索聚焦)
                    .accessibilityLabel("搜索此录音的原文")
                    .onSubmit { 切换原文命中(0) }
                if !原文查询.isEmpty {
                    Button { 更新原文查询("") } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空原文搜索")
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 只读 ? 33 : 29)
            .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(边线色)
                    .allowsHitTesting(false)
            }
            .overlay {
                if 原文搜索聚焦 {
                    RoundedRectangle(cornerRadius: 12)
                        .inset(by: -3)
                        .strokeBorder(工作台配色.强调, lineWidth: 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            if !页内关键词.isEmpty {
                HStack(spacing: 4) {
                    let 数量 = 原文命中列表.count
                    let 状态 = 数量 == 0 ? "未找到匹配原文" : 原文命中序号.map { "\($0 + 1) / \(数量) 处" } ?? "\(数量) 处"
                    Text(状态)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(次要色)
                        .lineLimit(1)
                        .help(状态)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    原文命中按钮("上一处", 图标: "arrow.up", 方向: -1)
                    原文命中按钮("下一处", 图标: "arrow.down", 方向: 1)
                }
                .disabled(原文命中列表.isEmpty)
            }
        }
    }

    private func 原文命中按钮(_ 标题: String, 图标: String, 方向: Int) -> some View {
        Button { 切换原文命中(方向) } label: {
            Image(systemName: 图标)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(文字稿强调色)
                .frame(width: 22, height: 22, alignment: .center)
                .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(边线色) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(标题)
        .help(标题)
    }

    private func 段落导航(_ 稿: 转录控制器.文字稿, 可见段落: [Int], 标题: [String], 主题标题: [Int: String],
                      所选索引: Int?, 列表高限: CGFloat) -> some View {
        let 行数 = 可见段落.count + 主题标题.count
        let 高度 = min(列表高限, CGFloat(max(0, 32 * 行数 - 4)))
        return VStack(alignment: .leading, spacing: 5) {
            原文搜索栏
            边线色.frame(height: 1).padding(.vertical, 只读 ? 4 : 3).accessibilityHidden(true)
            Text("段落导航")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(文字稿强调色)
                .accessibilityAddTraits(.isHeader)
            if 行数 > 0 {
                ScrollViewReader { 滚动 in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(可见段落, id: \.self) { 索引 in
                                if let 标题 = 主题标题[索引] {
                                    Text(标题)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(次要色)
                                        .lineLimit(1)
                                        .padding(.horizontal, 6)
                                        .frame(height: 28)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                let 段 = 稿.段落列表[索引]
                                let 秒 = Double(段.开始帧) / 稿.采样率
                                let 名称 = 标题[索引]
                                Button {
                                    guard 自动保存正文() else { return }
                                    跳至文字稿(段.开始帧, 居顶: true)
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(名称).font(.system(size: 12)).lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(时间(秒)).font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(文字稿强调色).fixedSize()
                                    }
                                    .padding(.horizontal, 6)
                                    .frame(height: 28)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(段落导航按钮样式(选中: 所选索引 == 索引))
                                .accessibilityLabel("段落导航 · \(时间(秒)) · \(名称)")
                                .accessibilityAddTraits(所选索引 == 索引 ? .isSelected : [])
                                .help(名称)
                                .id(索引)
                            }
                        }
                    }
                    .accessibilityLabel("段落导航列表")
                    .onChange(of: 所选索引, initial: true) { _, 索引 in
                        if let 索引 { 滚动.scrollTo(索引) }
                    }
                }
                .frame(height: 高度)
                .padding(.top, 1)
            }
        }
        .padding(只读 ? 13 : 12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(工作台配色.导航, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(边线色).allowsHitTesting(false) }
    }

    private func 文字稿滚动区(_ 稿: 转录控制器.文字稿, 阅读块: [转录控制器.文字稿.阅读块],
                        标题: [String], 可编辑: Bool, 视口高度: CGFloat) -> some View {
        ScrollViewReader { 滚动 in
            ScrollView {
                文字稿阅读块(稿, 阅读块: 阅读块, 标题: 标题, 可编辑: 可编辑,
                         滚动: 滚动, 视口高度: 视口高度)
            }
            .accessibilityLabel("文字稿正文")
            .task(id: 待跳转?.id) {
                guard let 请求 = 待跳转 else { return }
                await Task.yield()
                guard !Task.isCancelled, 待跳转?.id == 请求.id else { return }
                switch 请求.目标 {
                case let .切片(帧): 滚动至切片(帧, 滚动: 滚动)
                case let .段落(帧): 滚动.scrollTo(帧, anchor: .top)
                case let .原文(命中):
                    if let 索引 = 稿.段落列表.firstIndex(where: { $0.开始帧 == 命中.帧 }),
                       let 块 = 阅读块.first(where: { $0.切片.contains(索引) }) {
                        // 让懒加载先挂载阅读块，再由文字布局定位到实际命中行。
                        滚动.scrollTo(稿.段落列表[块.切片.lowerBound].开始帧, anchor: .top)
                        待定位原文 = 命中
                        滚动请求 = UUID()
                    }
                }
                待跳转 = nil
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func 正文末尾留白(_ 视口高度: CGFloat) -> some View {
        if 段落居顶 {
            // 给末段留足滚动距离，使段首也能对齐视口顶部。
            Color.clear.frame(height: 视口高度)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }

    private func 正文段落标题(_ 标题: String) -> some View {
        Text(标题).font(.system(size: 只读 ? 12 : 13, weight: 只读 ? .bold : .semibold))
            .foregroundStyle(只读 ? 工作台配色.次级正文 : .primary)
            .accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9)
            .padding(.top, 只读 ? 17 : 0)
            .padding(.bottom, 只读 ? 17 : 0)
    }

    private func 文字稿阅读块(_ 稿: 转录控制器.文字稿, 阅读块: [转录控制器.文字稿.阅读块],
                         标题: [String], 可编辑: Bool, 滚动: ScrollViewProxy, 视口高度: CGFloat) -> some View {
        let 主题 = 稿.主题列表 ?? []
        let 主题起点 = Dictionary(主题.enumerated().map { ($0.element.start, $0.offset) },
                                uniquingKeysWith: { 首项, _ in 首项 })
        return LazyVStack(alignment: .leading, spacing: 只读 ? 7 : 4) {
            ForEach(阅读块, id: \.切片.lowerBound) { 块 in
                let 索引 = 块.切片.lowerBound
                let 主题索引 = 主题起点[索引]
                let 只读高亮 = 只读 && 块.切片.contains {
                    稿.段落列表[$0].开始帧 == (当前段落帧 ?? 稿.段落列表.first?.开始帧)
                }
                let 全局命中 = 命中帧 != nil && 命中帧 == 当前段落帧 && 块.切片.contains {
                    稿.段落列表[$0].开始帧 == 命中帧
                }
                VStack(alignment: .leading, spacing: 0) {
                    if let 主题索引 {
                        let 下组起点 = 主题.dropFirst(主题索引 + 1).first?.start ?? 稿.段落列表.count
                        if 下组起点 > 索引, 下组起点 <= 稿.段落列表.count {
                            文字稿主题头(主题[主题索引].title, 首帧: 稿.段落列表[索引].开始帧,
                                      末帧: 稿.段落列表[下组起点 - 1].结束帧, 采样率: 稿.采样率,
                                      分隔: 主题索引 > 0,
                                      居顶: 段落居顶 && 当前段落帧 == 稿.段落列表[索引].开始帧)
                        }
                    }
                    if 主题索引 == nil || 块.子标题 != nil {
                        正文段落标题(标题[索引])
                    }
                    if 块.切片.count == 1 {
                        时间轴段落(稿.段落列表[索引], 索引: 索引, 采样率: 稿.采样率,
                                  可编辑: 可编辑)
                    } else if let 展开切片, 块.切片.contains(展开切片), 可编辑 {
                        ForEach(块.切片, id: \.self) { 切片 in
                            时间轴段落(稿.段落列表[切片], 索引: 切片, 采样率: 稿.采样率,
                                      可编辑: true)
                                .id(切片定位(帧: 稿.段落列表[切片].开始帧))
                        }
                        Button("完成编辑") {
                            guard 自动保存正文() else { return }
                            聚焦段落 = nil
                            编辑索引 = nil
                            self.展开切片 = nil
                        }
                    .padding(.leading, 88)
                        .task(id: 展开切片) {
                            await Task.yield()
                            guard !Task.isCancelled, self.展开切片 == 展开切片 else { return }
                            滚动.scrollTo(切片定位(帧: 稿.段落列表[展开切片].开始帧), anchor: .center)
                            聚焦段落 = 展开切片
                        }
                    } else {
                        合并正文(块, 稿: 稿, 可编辑: 可编辑, 滚动: 滚动, 全局命中: 全局命中)
                    }
                }
                .padding(.top, 只读 || 全局命中 ? 10 : 0)
                .background(只读高亮 || 全局命中 ? 工作台配色.选中 : .clear, in: RoundedRectangle(cornerRadius: 10))
                .coordinateSpace(name: 阅读块坐标(帧: 稿.段落列表[索引].开始帧))
                .id(稿.段落列表[索引].开始帧)
            }
            正文末尾留白(视口高度)
        }
    }

    private func 文字稿主题头(_ 标题: String, 首帧: Int64, 末帧: Int64, 采样率: Double,
                             分隔: Bool, 居顶: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if 分隔 && !居顶 {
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
            .padding(.top, 居顶 ? 0 : 17)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func 合并正文(_ 块: 转录控制器.文字稿.阅读块, 稿: 转录控制器.文字稿,
                          可编辑: Bool, 滚动: ScrollViewProxy, 全局命中: Bool) -> some View {
        let 首片 = 块.切片.lowerBound
        let 段落 = 稿.段落列表
        let 首帧 = 段落[首片].开始帧
        return 时间轴阅读块(段落[首片], 采样率: 稿.采样率, 高亮整行: false, 强调左线: 全局命中) {
            VStack(alignment: .leading, spacing: 5) {
                if let 正文 = 合并文字(块.切片, 段落: 段落) {
                    原文定位层(正文).overlayPreferenceValue(Text.LayoutKey.self) { 布局 in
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
                    .accessibilityActions {
                        if 可编辑 { Button("编辑正文") { 打开切片编辑(首片) } }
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
            let 已定位 = 当前段落帧 == 段.开始帧 && 命中帧 != 段.开始帧
            let 文字片段 = 文字稿文字(文字, 帧: 段.开始帧, 切片: 阅读切片(索引: 索引), 定位: 已定位)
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
                          可编辑: Bool) -> some View {
        时间轴阅读块(段, 采样率: 采样率) {
            VStack(alignment: .leading, spacing: 5) {
                if 可编辑 {
                    let 高亮正文 = 聚焦段落 != 索引 && !文字稿高亮词.isEmpty &&
                        (编辑索引 != 索引 || 编辑错误 == nil) &&
                        段.文字?.range(of: 文字稿高亮词, options: [.caseInsensitive, .diacriticInsensitive],
                                    locale: .current) != nil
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
                        if 高亮正文 { 段落正文(段.文字, 帧: 段.开始帧).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    .overlay {
                        if 聚焦段落 == 索引 {
                            RoundedRectangle(cornerRadius: 4)
                                .inset(by: -3)
                                .strokeBorder(工作台配色.强调, lineWidth: 2)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    if 编辑索引 == 索引, let 编辑错误 {
                        Text("自动保存失败 · \(编辑错误)")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    段落正文(段.文字, 帧: 段.开始帧).textSelection(.enabled)
                }
            }
        }
    }

    private func 时间轴阅读块<内容: View>(_ 段: 转录控制器.段落, 采样率: Double,
                                        高亮整行: Bool = true, 强调左线: Bool = false,
                                        @ViewBuilder 正文: () -> 内容) -> some View {
        let 秒 = Double(段.开始帧) / 采样率
        let 已定位 = 当前段落帧 == 段.开始帧
        let 高亮边线 = 强调左线 || (高亮整行 && (已定位 || (只读 && 当前段落帧 == nil && 段.开始帧 == 转录.文字稿列表[编号]?.段落列表.first?.开始帧)))
        return HStack(alignment: .top, spacing: 8) {
            Color.clear.frame(width: 60, height: 22).accessibilityHidden(true)
            正文()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 只读 ? 13 : 11)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(高亮边线 ? 工作台配色.强调 : 边线色)
                        .frame(width: 2)
                        .allowsHitTesting(false)
                }
        }
        .overlay(alignment: .topLeading) {
            let 时间标签 = Text(时间(秒))
                .font(.system(size: 11).monospacedDigit())
                .fixedSize()
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .frame(minHeight: 只读 ? 25 : nil)
                .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(边线色) }
                .frame(width: 60, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topTrailing)
            if 只读 {
                时间标签.foregroundStyle(文字稿强调色)
            } else {
                Button {
                    guard 回听.已就绪 else { return }
                    回听.定位标记(秒)
                    跳至文字稿(段.开始帧)
                } label: {
                    时间标签.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(文字稿强调色)
                .disabled(!回听.已就绪)
                .accessibilityLabel("定位到 \(时间(秒))")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 10)
        .background(!只读 && 已定位 && 高亮整行 && 命中帧 != 段.开始帧 ? 工作台配色.选中 : .clear,
                    in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func 段落正文(_ 文字: String?, 帧: Int64? = nil) -> some View {
        if let 文字, let 帧, !文字.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            原文定位层(文字稿文字(文字, 帧: 帧))
        } else {
            Text("本段未识别到文字").font(.footnote).foregroundStyle(次要色)
        }
    }

    private func 文字稿文字(_ 文字: String, 帧: Int64, 切片: 阅读切片? = nil, 定位: Bool = false) -> Text {
        func 标注切片(_ 文字: Text) -> Text {
            if let 切片 { return 文字.customAttribute(切片) }
            return 文字
        }
        guard let 命中 = 当前原文命中, 命中.帧 == 帧 else {
            return 标注切片(Text(高亮(文字, 搜索: 文字稿高亮词, 定位: 定位, 全部命中: true)))
        }
        let 范围 = 文字匹配范围(文字, 关键词: 页内关键词)
        guard 范围.indices.contains(命中.段内序号) else { return 标注切片(Text(verbatim: 文字)) }
        let 当前 = 范围[命中.段内序号]
        // 保留原字符串的匹配范围，避免拆分后把跨边界的内容重新识别为命中。
        var 高亮文字 = 高亮(文字, 搜索: 页内关键词, 定位: 定位, 全部命中: true)
        guard let 开始 = AttributedString.Index(当前.lowerBound, within: 高亮文字),
              let 结束 = AttributedString.Index(当前.upperBound, within: 高亮文字) else {
            return 标注切片(Text(高亮文字))
        }
        高亮文字[开始..<结束].backgroundColor = 工作台配色.强调
        高亮文字[开始..<结束].foregroundColor = 工作台配色.强调前景
        let 前文 = 标注切片(Text(AttributedString(高亮文字[..<开始])))
        let 当前词 = 标注切片(Text(AttributedString(高亮文字[开始..<结束])).customAttribute(命中))
        let 后文 = 标注切片(Text(AttributedString(高亮文字[结束...])))
        return Text("\(前文)\(当前词)\(后文)")
    }

    private func 原文定位层(_ 文字: Text) -> some View {
        文字
            .font(只读 ? .custom("PingFang SC", fixedSize: 14) : nil)
            .lineSpacing(只读 ? 4.5 : 0)
            .foregroundStyle(只读 ? 工作台配色.正文 : .primary)
            .overlayPreferenceValue(Text.LayoutKey.self) { 布局 in
            if let 命中 = 待定位原文,
               let 正文布局 = 布局.first,
               let 行 = 正文布局.layout.first(where: { 行 in 行.contains { $0[原文命中.self] == 命中 } }) {
                GeometryReader { 几何 in
                    let 行顶 = 几何[正文布局.origin].y + 行.typographicBounds.rect.minY
                    原文滚动锚点(请求: 滚动请求) {
                        guard 待定位原文 == 命中 else { return false }
                        待定位原文 = nil
                        return true
                    }
                    .frame(width: 1, height: 1)
                    .offset(y: 行顶)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
    }

    private func 转录状态栏(稿: 转录控制器.文字稿?, 工作: 转录控制器.文字稿?) -> some View {
        let 有旧稿 = 稿?.有文字 == true
        let 状态 = 转录.状态列表[编号]
        return 状态栏 {
            switch 状态 {
            case .转录中:
                HStack(spacing: 6) {
                    Text("正在重新转录 ·")
                    转录进度(工作?.进度 ?? 0)
                }
            case let .失败(原因):
                Text(有旧稿 ? "重转未完成，当前文字稿仍可用 · \(原因)" : "转录未完成 · \(原因)")
                    .foregroundStyle(状态错误色)
            case nil:
                if 显示转录完成, 有旧稿 {
                    Text("转录完成")
                } else if !转录.已配置密钥 {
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
                    Text("正在生成段落导航…")
                } else {
                    Button(稿?.主题列表 == nil ? "生成段落导航" : "重新生成段落导航") {
                        guard 自动保存正文() else { return }
                        Task { await 转录.生成主题(编号: 编号) }
                    }
                    .help("将文字稿发送给当前配置的文本服务，用于判断主题与子段")
                }
            }
            switch 状态 {
            case .转录中: EmptyView()
            case .失败: 转录按钮("重试转录")
            case nil: 转录按钮(稿 == nil ? "AI 转录" : "重新转录")
            }
        }
    }

    private var 状态错误色: Color { 工作台配色.错误 }
    private var 文字稿强调色: Color { Color(red: 191 / 255, green: 201 / 255, blue: 1) }

    private func 转录进度(_ 进度: Double) -> some View {
        HStack(spacing: 6) {
            Text(进度.formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit()
            处理进度(进度)
        }
    }

    private func 处理进度(_ 进度: Double? = nil) -> some View {
        ProgressView(value: 进度)
            .progressViewStyle(.linear)
            .controlSize(.small)
            .frame(width: 64)
            .accessibilityLabel("处理进度")
    }

    private func 状态栏<说明: View, 操作组: View>(
        显示容器: Bool = true,
        @ViewBuilder _ 说明视图: () -> 说明, @ViewBuilder 操作: () -> 操作组
    ) -> some View {
        let 说明 = 说明视图().fixedSize(horizontal: false, vertical: true)
        let 按钮 = HStack(spacing: 6) {
            if 来自待处理 { 整理流转栏 }
            操作()
        }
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
        .padding(.vertical, 显示容器 ? 4 : 0)
        .padding(.leading, 显示容器 ? 9 : 0)
        .padding(.trailing, 显示容器 ? 6 : 0)
        .background(显示容器 ? 工作台配色.控件 : .clear, in: 背景)
        .overlay { 背景.strokeBorder(显示容器 ? 工作台配色.边线 : .clear) }
    }

    private struct 状态栏按钮样式: ButtonStyle {
        var 主操作 = false
        var 高度: CGFloat = 28
        @Environment(\.isEnabled) private var 可用

        func makeBody(configuration: Configuration) -> some View {
            let 边框 = RoundedRectangle(cornerRadius: 6)
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(主操作 ? 工作台配色.强调前景 : 工作台配色.正文)
                .padding(.horizontal, 8)
                .frame(minHeight: 高度)
                .background((主操作 ? 工作台配色.强调 : 工作台配色.导航).opacity(configuration.isPressed ? 0.6 : 1), in: 边框)
                .overlay { 边框.strokeBorder(工作台配色.边线) }
                .opacity(可用 ? 1 : 0.5)
        }
    }

    private func 转录按钮(_ 标题: String, 高度: CGFloat = 28) -> some View {
        let 执行 = {
            guard 自动保存正文() else { return }
            转录操作()
        }
        return Button(标题, action: 执行)
            .buttonStyle(状态栏按钮样式(主操作: 标题 != "重新转录", 高度: 高度))
            .help(转录.已配置密钥 ? 标题 : "打开 DeepSeek 转录设置")
            .弹窗键盘按钮(执行: 执行)
            .focused($转录入口聚焦)
            .focusEffectDisabled()
            .弹窗焦点边线(转录入口聚焦, 圆角: 6)
            .onChange(of: 正在配置转录) { _, 配置中 in
                if !配置中 { DispatchQueue.main.async { 转录入口聚焦 = true } }
            }
    }

    private func 提交播放定位(_ 秒数: TimeInterval) {
        guard 回听.已就绪, 秒数.isFinite else { return }
        回听.定位(秒数)
        定位文字稿(回听.位置)
    }

    private func 定位文字稿(_ 秒数: TimeInterval) {
        guard 回听.已就绪, let 帧 = 转录.文字稿列表[编号]?.就近文字段落帧(秒数: 秒数) else { return }
        跳至文字稿(帧)
    }

    private func 时间(_ 秒数: TimeInterval) -> String {
        回听时间(秒数, 总时长: 只读 ? 录音时长 : 回听.时长)
    }

}

func 高亮(_ 正文: String, 搜索: String, 定位: Bool = false, 全部命中: Bool = false) -> AttributedString {
    var 结果 = AttributedString(正文)
    if 定位 { 结果.backgroundColor = Color.accentColor.opacity(0.16) }
    let 词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !词.isEmpty else { return 结果 }
    for 命中 in 文字匹配范围(正文, 关键词: 词, 首个命中: !全部命中) {
        if let 开始 = AttributedString.Index(命中.lowerBound, within: 结果),
           let 结束 = AttributedString.Index(命中.upperBound, within: 结果) {
            结果[开始..<结束].backgroundColor = .yellow.opacity(0.38)
        }
    }
    return 结果
}

private func 文字匹配范围(_ 正文: String, 关键词: String, 首个命中: Bool = false) -> [Range<String.Index>] {
    guard !关键词.isEmpty else { return [] }
    var 范围: [Range<String.Index>] = []
    var 起点 = 正文.startIndex
    while let 命中 = 正文.range(of: 关键词, options: [.caseInsensitive, .diacriticInsensitive],
                             range: 起点..<正文.endIndex, locale: .current), !命中.isEmpty {
        范围.append(命中)
        if 首个命中 { break }
        起点 = 命中.upperBound
    }
    return 范围
}

private struct 段落导航按钮样式: ButtonStyle {
    let 选中: Bool
    @State private var 悬停 = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(选中 ? 工作台配色.正文 : 工作台配色.次要文字)
            .background(选中 || 悬停 || configuration.isPressed ? 工作台配色.选中 : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .onHover { 悬停 = $0 }
    }
}

private struct 关键事项行: View {
    let 事项: 整理控制器.待办
    let 已确认: Binding<Bool>?
    let 搜索命中: Bool
    let 待确认删除: Bool
    let 编辑正文: Binding<String>?
    let 焦点: FocusState<关键事项焦点?>.Binding
    let 开始编辑: () -> Void
    let 结束编辑: () -> Void
    let 请求删除: () -> Void
    let 取消删除: () -> Void
    @State private var 悬停行 = false
    @State private var 悬停按钮 = false

    private var 强调: Bool { 悬停按钮 || 焦点.wrappedValue == .删除(事项.id) }
    private var 只读: Bool { 已确认 == nil }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            HStack(alignment: .top, spacing: 只读 ? 13 : 6) {
                Group {
                    if let 已确认 {
                        Toggle(事项.正文, isOn: 已确认)
                            .toggleStyle(关键事项勾选样式())
                            .focusable()
                            .focused(焦点, equals: .事项(事项.id))
                    } else {
                        关键事项勾选标记(已选: 事项.完成, 只读: true)
                            .accessibilityLabel(事项.完成 ? "已完成" : "未完成")
                    }
                }
                .alignmentGuide(.top) { 尺寸 in 尺寸[VerticalAlignment.center] - (只读 ? 9.5 : 10.5) }
                if let 编辑正文 {
                    关键事项输入框(正文: 编辑正文, 结束编辑: 结束编辑)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(.white).frame(height: 1).allowsHitTesting(false)
                        }
                } else if 已确认 != nil {
                    Button(action: 开始编辑) {
                        正文.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused(焦点, equals: .编辑(事项.id))
                    .accessibilityHint("编辑关键事项正文")
                } else {
                    正文.textSelection(.enabled)
                }
            }
            if 已确认 != nil {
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
                    if 待确认删除 { 确认取消监听(取消: 取消删除) }
                }
            }
        }
        .frame(minHeight: 只读 ? 23 : nil, alignment: .topLeading)
        .padding(.vertical, 只读 ? 11 : 10.5)
        .padding(.leading, 只读 ? 9 : 0)
        .padding(.trailing, 只读 ? 5 : 0)
        .contentShape(Rectangle())
        .onHover { 悬停行 = $0 }
    }

    private var 正文: some View {
        Text(事项.正文)
            .font(.custom("PingFang SC", fixedSize: 14))
            .lineSpacing(1)
            .strikethrough(只读 && 事项.完成)
            .foregroundStyle(只读 ? (事项.完成 ? 工作台配色.次要文字 : 工作台配色.正文) : .primary)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                if 搜索命中 && 焦点.wrappedValue == .事项(事项.id) {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(设置配色.焦点绿)
                        .padding(-2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct 关键事项勾选样式: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            关键事项勾选标记(已选: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}

private struct 关键事项勾选标记: View {
    let 已选: Bool
    var 只读 = false

    var body: some View {
        let 圆角: CGFloat = 只读 ? 2 : 3
        let 尺寸: CGFloat = 只读 ? 13 : 14
        let 未选底色 = 只读 ? Color(white: 0.20) : 工作台配色.控件
        let 未选边色 = 只读 ? Color(white: 0.38) : 工作台配色.次要文字

        RoundedRectangle(cornerRadius: 圆角)
            .fill(已选 ? 工作台配色.强调 : 未选底色)
            .overlay {
                if 已选 {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(工作台配色.强调前景)
                } else {
                    RoundedRectangle(cornerRadius: 圆角)
                        .strokeBorder(未选边色)
                }
            }
            .frame(width: 尺寸, height: 尺寸)
    }
}

private struct 原文滚动锚点: NSViewRepresentable {
    let 请求: UUID
    let 消费请求: () -> Bool

    final class Coordinator {
        var 请求: UUID?
        var 任务: Task<Void, Never>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ 锚点: NSView, context: Context) {
        let 协调器 = context.coordinator
        guard 协调器.请求 != 请求 else { return }
        协调器.请求 = 请求
        协调器.任务?.cancel()
        协调器.任务 = Task { @MainActor [weak 锚点] in
            await Task.yield()
            guard !Task.isCancelled, let 锚点, let 滚动 = 锚点.enclosingScrollView,
                  let 内容 = 滚动.documentView, 消费请求() else { return }
            // 阅读块挂载后，使用命中行在原生滚动内容中的实际位置。
            let 行 = 内容.convert(锚点.bounds, from: 锚点)
            let 视口 = 滚动.contentView
            let 位置 = 内容.isFlipped ? 行.minY - 12 : 行.maxY + 12 - 视口.bounds.height
            视口.scroll(to: 视口.constrainBoundsRect(
                CGRect(origin: CGPoint(x: 视口.bounds.minX, y: 位置), size: 视口.bounds.size)
            ).origin)
            滚动.reflectScrolledClipView(视口)
        }
    }

    static func dismantleNSView(_ 锚点: NSView, coordinator: Coordinator) {
        coordinator.任务?.cancel()
    }
}

private struct 关键事项输入框: NSViewRepresentable {
    @Binding var 正文: String
    let 结束编辑: () -> Void
    private static let 字体 = NSFont(name: "PingFangSC-Regular", size: 14) ?? .systemFont(ofSize: 14)
    private static let 段落样式: NSParagraphStyle = {
        let 样式 = NSMutableParagraphStyle()
        样式.lineSpacing = 1
        样式.lineBreakMode = .byWordWrapping
        return 样式
    }()

    func makeCoordinator() -> 协调器 { 协调器(self) }

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField(string: 正文)
        输入框.font = Self.字体
        输入框.setAccessibilityLabel("编辑关键事项正文")
        输入框.isBordered = false
        输入框.focusRingType = .none
        输入框.drawsBackground = false
        输入框.cell?.wraps = true
        输入框.cell?.isScrollable = false
        输入框.lineBreakMode = .byWordWrapping
        输入框.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        输入框.delegate = context.coordinator
        context.coordinator.监听编辑结束(输入框)
        DispatchQueue.main.async { [weak 输入框] in
            guard let 输入框, 输入框.window?.makeFirstResponder(输入框) == true,
                  let 编辑器 = 输入框.currentEditor() as? NSTextView else { return }
            编辑器.defaultParagraphStyle = Self.段落样式
            编辑器.setSelectedRange(NSRange(location: 编辑器.string.utf16.count, length: 0))
        }
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        context.coordinator.视图 = self
        输入框.isEnabled = context.environment.isEnabled
        if 输入框.currentEditor() == nil, 输入框.stringValue != 正文 { 输入框.stringValue = 正文 }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        guard let 宽度 = proposal.width, 宽度.isFinite else { return nil }
        let 高度 = (正文 as NSString).boundingRect(
            with: CGSize(width: max(1, 宽度 - 4), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: Self.字体, .paragraphStyle: Self.段落样式]
        ).height
        return CGSize(width: 宽度, height: max(21, ceil(高度)))
    }

    static func dismantleNSView(_ 输入框: NSTextField, coordinator: 协调器) {
        if let 监听 = coordinator.监听 { NSEvent.removeMonitor(监听) }
    }

    @MainActor
    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 关键事项输入框
        var 监听: Any?

        init(_ 视图: 关键事项输入框) { self.视图 = 视图 }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  let 编辑器 = 输入框.currentEditor() as? NSTextView, !编辑器.hasMarkedText() else { return }
            视图.正文 = 编辑器.string
        }

        func controlTextDidEndEditing(_ 通知: Notification) {
            let 结束编辑 = 视图.结束编辑
            DispatchQueue.main.async { 结束编辑() }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)),
                  !textView.hasMarkedText() else { return false }
            回车保存(textView)
            return true
        }

        private func 回车保存(_ 编辑器: NSTextView) {
            视图.正文 = 编辑器.string
            let 结束编辑 = 视图.结束编辑
            DispatchQueue.main.async { 结束编辑() }
        }

        func 监听编辑结束(_ 输入框: NSTextField) {
            监听 = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .keyDown]) { [weak self, weak 输入框] 事件 in
                if 事件.type == .keyDown {
                    let 已处理 = MainActor.assumeIsolated {
                        guard [36, 76].contains(事件.keyCode), let self,
                              let 窗口 = 输入框?.window, 事件.windowNumber == 窗口.windowNumber,
                              let 编辑器 = 输入框?.currentEditor() as? NSTextView,
                              窗口.firstResponder === 编辑器, !编辑器.hasMarkedText() else { return false }
                        self.回车保存(编辑器)
                        return true
                    }
                    return 已处理 ? nil : 事件
                }
                MainActor.assumeIsolated {
                    guard let 输入框, let 窗口 = 输入框.window, 事件.windowNumber == 窗口.windowNumber,
                          let 编辑器 = 输入框.currentEditor() as? NSTextView,
                          窗口.firstResponder === 编辑器 else { return }
                    guard !输入框.bounds.contains(输入框.convert(事件.locationInWindow, from: nil)) else { return }
                    DispatchQueue.main.async { [weak 输入框, weak 编辑器] in
                        guard let 输入框, let 编辑器, 输入框.window?.firstResponder === 编辑器 else { return }
                        输入框.window?.makeFirstResponder(nil)
                    }
                }
                return 事件
            }
        }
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

struct 确认取消监听: NSViewRepresentable {
    var 启用 = true
    let 取消: () -> Void

    func makeNSView(context: Context) -> 监听视图 {
        let 视图 = 监听视图()
        视图.取消 = 启用 ? 取消 : nil
        视图.开始()
        return 视图
    }

    func updateNSView(_ nsView: 监听视图, context: Context) {
        nsView.取消 = 启用 ? 取消 : nil
    }

    static func dismantleNSView(_ nsView: 监听视图, coordinator: ()) {
        if let 监听 = nsView.监听 { NSEvent.removeMonitor(监听) }
    }

    final class 监听视图: NSView {
        var 取消: (() -> Void)?
        var 监听: Any?

        func 开始() {
            监听 = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] 事件 in
                guard let self, let window, let 取消 else { return 事件 }
                if 事件.type == .keyDown {
                    guard window.isKeyWindow, 事件.keyCode == 53 else { return 事件 }
                    取消()
                    return nil
                }
                if 事件.window !== window || !bounds.contains(convert(事件.locationInWindow, from: nil)) {
                    取消()
                }
                return 事件
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
