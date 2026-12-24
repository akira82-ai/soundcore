import SoundcoreKit
import SwiftUI

enum 工作台配色 {
    static let 主区 = Color(red: 22 / 255, green: 24 / 255, blue: 39 / 255)
    static let 导航 = Color(red: 28 / 255, green: 32 / 255, blue: 50 / 255)
    static let 控件 = Color(red: 35 / 255, green: 40 / 255, blue: 62 / 255)
    static let 边线 = Color(red: 55 / 255, green: 61 / 255, blue: 85 / 255)
    static let 选中 = Color(red: 42 / 255, green: 52 / 255, blue: 80 / 255)
    static let 正文 = Color(red: 240 / 255, green: 242 / 255, blue: 251 / 255)
    static let 次要文字 = Color(red: 173 / 255, green: 180 / 255, blue: 204 / 255)
    static let 强调 = Color(red: 212 / 255, green: 251 / 255, blue: 140 / 255)
    static let 强调前景 = Color(red: 26 / 255, green: 36 / 255, blue: 48 / 255)
    static let 错误 = Color(red: 1, green: 171 / 255, blue: 169 / 255)
}

struct 录音匣: View {
    private enum 范围: String {
        case 全部 = "录音库"
        case 待处理, 未转录, 待整理, 已整理, 加星
        case 已删除 = "回收站"

        var 是库内筛选: Bool { self == .未转录 || self == .待整理 || self == .已整理 }

        func 包含(_ 状态: 范围?) -> Bool {
            if self == .待处理 { return 状态 == .未转录 || 状态 == .待整理 }
            return !是库内筛选 || self == 状态
        }

        var 图标: 界面图标 {
            switch self {
            case .全部: .录音匣
            case .未转录: .波形
            case .待处理, .待整理: .待整理
            case .已整理: .已整理
            case .已删除: .回收站
            case .加星: .实心星
            }
        }
    }

    private struct 折叠范围: Hashable {
        let 范围: 范围
        let 搜索中: Bool
    }

    private enum 列表顺序: String, CaseIterable {
        case 录制时间, 时长
    }

    let 控制器: 录音匣控制器
    let 设备: 设备控制器
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 备份: 备份控制器
    private enum 弹窗: Hashable {
        case 标签选择(整理控制器.键), 全部标签, 设备(录音豆状态卡.入口), 备份, 恢复
    }

    @State private var 当前弹窗: 弹窗?
    private var 编辑标签键: 整理控制器.键? {
        if case .标签选择(let 键) = 当前弹窗 { return 键 }
        return nil
    }
    @State private var 当前范围: 范围 = .全部
    @State private var 排序: 列表顺序 = .录制时间
    @State private var 当前标签: String?
    @State private var 标签筛选: 整理控制器.类型?
    @State private var 标签定位 = 0
    @State private var 选中结果: 整理控制器.键?
    @State private var 搜索输入 = ""
    @State private var 搜索 = ""
    @State private var 正在搜索 = false
    @State private var 查询任务: Task<Void, Never>?
    @State private var 等待任务: Task<Void, Never>?
    @State private var 段落命中: [UInt32: 转录控制器.段落] = [:]
    @State private var 详情命中: 搜索定位?
    @State private var 定位序号 = 0
    @State private var 选中: UInt32?
    @State private var 收起分组: [折叠范围: Set<录音匣控制器.日期组>] = [:]
    @State private var 悬停分组: 录音匣控制器.日期组?
    private enum 列表焦点: Hashable {
        case 标题, 返回, 录音(UInt32), 标签结果(整理控制器.键)
    }

    @FocusState private var 焦点: 列表焦点?
    @FocusState private var 范围标题聚焦: Bool
    @FocusState private var 全部标签聚焦: Bool
    @FocusState private var 备份入口聚焦: Bool
    @FocusState private var 设备入口聚焦: 录音豆状态卡.入口?
    @State private var 返回焦点: 列表焦点?
    @State private var 列表位置 = ScrollPosition()
    @State private var 返回偏移: CGFloat = 0
    @State private var 当前滚动 = 列表滚动记录()

    private final class 列表滚动记录 {
        var 偏移: CGFloat = 0
    }
    @Environment(\.accessibilityReduceMotion) private var 减少动态效果
    @State private var 多选中 = false
    @State private var 勾选: Set<UInt32> = []
    @State private var 待彻底删除: Set<UInt32>?
    @State private var 错误: String?

    private struct 搜索定位: Equatable {
        let 编号: UInt32
        let 搜索: String
        let 帧: Int64
        let 序号: Int
    }

    private let 正文色 = 工作台配色.正文
    private let 次要色 = 工作台配色.次要文字
    private let 边线色 = 工作台配色.边线
    private let 侧栏底色 = 工作台配色.导航
    private let 选中行色 = 工作台配色.选中
    private let 强调色 = 工作台配色.强调

    private var 范围名称: String {
        当前标签 ?? (当前范围.是库内筛选 ? 范围.全部.rawValue : 当前范围.rawValue)
    }
    private var 详情编号: UInt32? { 选中结果?.编号 ?? 选中 }
    private var 显示库内页签: Bool { 当前标签 == nil && (当前范围 == .全部 || 当前范围.是库内筛选) }
    private var 显示排序: Bool { 显示库内页签 || (当前标签 == nil && (当前范围 == .待处理 || 当前范围 == .加星)) }
    private var 按时长: Bool { 显示排序 && 排序 == .时长 }

    var body: some View {
        let 当前折叠范围 = 折叠范围(范围: 当前范围, 搜索中: !搜索.isEmpty)
        let 已收起 = 收起分组[当前折叠范围, default: []]
        let 录音状态 = 控制器.所有录音.reduce(into: [UInt32: 范围]()) {
            $0[$1.编号] = 主状态($1)
        }
        let 状态计数 = 录音状态.values.reduce(into: [范围: Int]()) { $0[$1, default: 0] += 1 }
        let 可见录音编号 = Set(录音状态.keys)
        let 标签计数 = 整理.标签关联计数(录音编号: 可见录音编号)
        let 标签目录 = 整理.标签目录
        let 仅加星 = 当前范围 == .加星
        let 包含: (本机录音库.条目) -> Bool = { 当前范围.包含(录音状态[$0.编号]) }
        let 补充匹配: (本机录音库.条目) -> Bool = { 录音 in
            if 当前标签 == nil { return 命中(录音) != nil }
            return 整理控制器.类型.allCases.contains { 标签搜索匹配(录音, 类型: $0) }
        }
        let 分组 = 按时长 ? [] : 控制器.分组(搜索: 搜索, 仅加星: 仅加星, 已删除: 当前范围 == .已删除,
                                          包含: 包含, 补充匹配: 补充匹配)
        let 列表 = 按时长
            ? 控制器.按时长排序(搜索: 搜索, 仅加星: 仅加星, 包含: 包含, 补充匹配: 补充匹配)
            : 分组.flatMap(\.录音)
        let 标签结果 = 当前标签.map { 标签 in
            列表.flatMap { 录音 in
                整理控制器.类型.allCases.compactMap { 类型 -> 整理控制器.键? in
                    let 键 = 整理控制器.键(录音.编号, 类型)
                    return (标签筛选 == nil || 标签筛选 == 类型) && 整理.标签(键).contains { 整理.标签标识($0) == 整理.标签标识(标签) } && 标签搜索匹配(录音, 类型: 类型) ? 键 : nil
                }
            }
        }
        let 当前可选 = Set(标签结果?.map(\.编号) ?? 列表.map(\.编号))
        let 来源 = 当前范围 == .已删除 ? 控制器.回收站 : 控制器.所有录音
        let 条目 = 详情编号.flatMap { 编号 in 来源.first { $0.编号 == 编号 } }
        let 在详情 = 条目 != nil
        let 下一条 = 当前范围 == .待处理 || 当前范围 == .未转录 || 当前范围 == .待整理
            ? 列表.first
            : nil
        let 编辑标签条目 = 编辑标签键.flatMap { 键 in
            控制器.所有录音.first { $0.编号 == 键.编号 && $0.删除 == nil }
        }
        let 工作台锁定 = 当前弹窗 != nil || 备份.恢复锁定

        GeometryReader { 几何 in
            let 左栏宽度: CGFloat = 几何.size.width <= 840 ? 154 : 210
            let 主区宽度 = 几何.size.width - 左栏宽度
            let 边距 = min(42, max(16, 主区宽度 * 0.035))
            HStack(spacing: 0) {
                左栏(状态计数: 状态计数, 标签目录: 标签目录, 标签计数: 标签计数)
                    .frame(width: 左栏宽度)
                    .overlay(alignment: .trailing) { 竖线 }
                VStack(spacing: 0) {
                    顶栏(宽度: 主区宽度)
                    Group {
                        if let 条目 {
                            let 可处理下一条 = 搜索.isEmpty && 下一条?.编号 != 条目.编号 && !当前可选.contains(条目.编号)
                            详情(条目, 标签页: 选中结果?.类型, 下一条: 可处理下一条 ? 下一条 : nil,
                               边距: 边距, 窄详情: 主区宽度 - 2 * 边距 <= 500)
                        } else {
                            VStack(spacing: 0) {
                                栏头 {
                                    Text(范围名称).font(字体(20, .semibold))
                                        .lineLimit(1)
                                        .accessibilityAddTraits(.isHeader)
                                        .focusable()
                                        .focused($焦点, equals: .标题)
                                    Spacer()
                                    Button {
                                        withAnimation(减少动态效果 ? nil : .easeInOut(duration: 0.18)) {
                                            if 多选中 { 清空勾选() } else { 多选中 = true }
                                        }
                                    } label: {
                                        if 多选中 {
                                            Text("退出")
                                        } else {
                                            界面图标.多选.图像()
                                        }
                                    }
                                    .font(字体(12))
                                    .accessibilityLabel(多选中 ? "退出选择模式" : "选择录音")
                                    .help(多选中 ? "退出选择模式" : "选择录音")
                                }
                                if 当前标签 != nil { 标签筛选栏 }
                                else if 显示排序 { 列表工具栏(状态计数: 状态计数, 总数: 录音状态.count) }
                                if 多选中 {
                                    批量栏(当前可选)
                                        .transition(.offset(y: -5).combined(with: .opacity))
                                }
                                ScrollView {
                                    LazyVStack(spacing: 0, pinnedViews: 显示排序 ? .sectionHeaders : []) {
                                        if let 标签结果 {
                                            if 多选中 {
                                                ForEach(列表.filter { 当前可选.contains($0.编号) }) { 录音 in
                                                    录音行(录音)
                                                }
                                            } else {
                                                ForEach(标签结果, id: \.self) { 键 in
                                                    if let 录音 = 列表.first(where: { $0.编号 == 键.编号 }) {
                                                        标签结果行(录音, 键: 键)
                                                    }
                                                }
                                            }
                                        } else if 按时长 {
                                            ForEach(列表) { 录音 in
                                                录音行(录音)
                                            }
                                        } else {
                                            ForEach(分组, id: \.日期) { 组 in
                                                let 收起 = 已收起.contains(组.日期)
                                                Section {
                                                    if !收起 {
                                                        ForEach(组.录音) { 录音 in
                                                            录音行(录音, 分组: 组.日期)
                                                        }
                                                    }
                                                } header: {
                                                    日期栏(组.日期, 录音: 组.录音, 收起: 收起) {
                                                        if 收起 { 收起分组[当前折叠范围, default: []].remove(组.日期) }
                                                        else { 收起分组[当前折叠范围, default: []].insert(组.日期) }
                                                    }
                                                    .background(工作台配色.主区)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 边距)
                                    .padding(.vertical, 8)
                                }
                                .scrollPosition($列表位置)
                                .onScrollGeometryChange(for: CGFloat.self) { 几何 in
                                    max(0, 几何.contentOffset.y + 几何.contentInsets.top)
                                } action: { _, 偏移 in
                                    当前滚动.偏移 = 偏移
                                }
                                .id(当前标签)
                                .id(当前范围)
                                .onAppear {
                                    if 返回偏移 > 0 { 列表位置.scrollTo(y: 返回偏移) }
                                }
                                .overlay {
                                    if (标签结果?.count ?? 列表.count) == 0 {
                                        Text(当前标签 != nil ? "没有匹配的内容" : !搜索.isEmpty ? "没有匹配的录音或文字稿" : 当前范围 == .待处理 ? "没有待处理的录音" : "没有录音")
                                            .foregroundStyle(次要色)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(alignment: .bottom) {
                                if let 错误 {
                                    异常提示(错误) {
                                        Button("关闭") { self.错误 = nil }
                                    }
                                    .padding(.horizontal, 边距)
                                }
                            }
                        }
                    }
                    .task(id: 详情编号) {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        if 在详情 {
                            焦点 = .返回
                        } else if let 返回焦点 {
                            switch 返回焦点 {
                            case .录音(let 编号):
                                let 仍可见 = 按时长 ? 当前可选.contains(编号) : 分组.contains {
                                    !已收起.contains($0.日期) && $0.录音.contains { $0.编号 == 编号 }
                                }
                                焦点 = 仍可见 ? 返回焦点 : .标题
                            case .标签结果(let 键):
                                焦点 = 标签结果?.contains(键) == true ? 返回焦点 : .标题
                            default:
                                焦点 = 返回焦点
                            }
                        }
                    }
                    .onChange(of: 在详情) { _, 已打开 in
                        if !已打开 { 关闭详情() }
                    }
                }
            }
            .foregroundStyle(正文色)
            .background(工作台配色.主区)
            .blur(radius: 当前弹窗 == nil ? 0 : 3)
            .disabled(工作台锁定)
            .allowsHitTesting(!工作台锁定)
            .accessibilityHidden(工作台锁定)
            .overlayPreferenceValue(备份按钮位置.self) { 位置 in
                if let 当前弹窗 {
                    录音匣弹窗层(
                        备份锚点: 当前弹窗 == .备份 ? 位置 : nil,
                        点击背景: 当前弹窗 == .备份 ? { self.当前弹窗 = nil } : nil
                    ) { 可用高度 in
                        弹窗内容(当前弹窗, 标签条目: 编辑标签条目, 标签目录: 标签目录, 标签计数: 标签计数,
                              宽度: 几何.size.width, 高度: 可用高度)
                    }
                    .id(当前弹窗)
                }
            }
        }
        .onChange(of: 备份.库版本) { _, _ in
            当前范围 = .全部
            当前标签 = nil
            选中结果 = nil
            多选中 = false
            勾选 = []
            重置范围搜索()
        }
        .onDisappear {
            if case .设备 = 当前弹窗 { 设备.关闭设备管理() }
        }
        .onChange(of: 编辑标签条目?.编号) { _, 编号 in
            if 编号 == nil, case .标签选择 = 当前弹窗 { 当前弹窗 = nil }
        }
        .onChange(of: 当前弹窗) { 原弹窗, 新弹窗 in
            if let 原弹窗, 新弹窗 == nil { 恢复弹窗入口焦点(原弹窗) }
        }
        .onChange(of: 当前可选) { _, 当前 in 勾选.formIntersection(当前) }
        .confirmationDialog("彻底删除 \(待彻底删除?.count ?? 0) 条录音？", isPresented: Binding(
            get: { 待彻底删除 != nil }, set: { if !$0 { 待彻底删除 = nil } }
        ), titleVisibility: .visible, presenting: 待彻底删除) { 编号 in
            Button("彻底删除", role: .destructive) {
                执行录音操作 { try 控制器.彻底删除(编号, 转录: 转录, 整理: 整理) }
            }
        } message: { _ in
            Text("此操作无法撤销。")
        }
        .onChange(of: 转录.文字稿列表) {
            if !搜索.isEmpty, 查询任务 == nil { 查询(搜索, 更新关键词: false) }
        }
        .onDisappear { 停止搜索() }
        .background(工作台配色.主区)
        .font(字体(14))
        .tint(强调色)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func 弹窗内容(_ 类型: 弹窗, 标签条目: 本机录音库.条目?, 标签目录: [String],
                      标签计数: [String: Int], 宽度: CGFloat, 高度: CGFloat) -> some View {
        switch 类型 {
        case .标签选择(let 键):
            if let 标签条目 {
                录音标签选择器(整理: 整理, 键: 键, 录音名: 标签条目.标题,
                          可用尺寸: CGSize(width: 宽度, height: 高度), 关闭: { 当前弹窗 = nil })
            }
        case .全部标签:
            全部录音标签(整理: 整理, 标签: 标签目录, 计数: 标签计数,
                    列表高度: min(288, max(36, 高度 - 176)),
                    关闭: { 当前弹窗 = nil },
                    查看: { 名称 in 当前弹窗 = nil; 打开标签(名称) },
                    删除完成: { 名称 in
                        if let 当前标签, 名称.contains(当前标签) {
                            self.当前标签 = nil
                            当前范围 = .全部
                            重置范围搜索()
                        }
                    })
        case .设备:
            录音豆管理弹窗(设备: 设备, 列表高度: min(240, 高度 * 0.45)) {
                设备.关闭设备管理()
                当前弹窗 = nil
            }
            .frame(maxWidth: 430)
        case .备份:
            本地备份面板(备份: 备份, 可用高度: 高度, 关闭: { 当前弹窗 = nil },
                    打开恢复: { 当前弹窗 = .恢复 })
        case .恢复:
            恢复录音库弹窗(备份: 备份, 转录: 转录, 整理: 整理, 设备: 设备,
                      列表高度: min(304, max(76, 高度 - 268)),
                      关闭: { 当前弹窗 = nil })
        }
    }

    private func 恢复弹窗入口焦点(_ 原弹窗: 弹窗) {
        DispatchQueue.main.async {
            guard 当前弹窗 == nil, !备份.恢复锁定 else { return }
            switch 原弹窗 {
            case .标签选择(let 键):
                // 标签栏仍在详情中时，由原标签按钮恢复焦点。
                if 详情编号 != 键.编号 || !整理.已有(键) ||
                    !控制器.所有录音.contains(where: { $0.编号 == 键.编号 && $0.删除 == nil }) {
                    范围标题聚焦 = true
                }
            case .全部标签: 全部标签聚焦 = true
            case .设备(let 入口): 设备入口聚焦 = 入口
            case .备份, .恢复: 备份入口聚焦 = true
            }
        }
    }

    private func 显示标签选择器(_ 键: 整理控制器.键?) {
        当前弹窗 = 键.map(弹窗.标签选择)
    }

    private func 主状态(_ 条目: 本机录音库.条目) -> 范围 {
        if 条目.删除 != nil { return .已删除 }
        guard 转录.文字稿列表[条目.编号]?.有文字 == true else { return .未转录 }
        return 待整理项(条目.编号).isEmpty ? .已整理 : .待整理
    }

    private func 清空勾选() {
        多选中 = false
        勾选 = []
    }

    private func 切换勾选(_ 编号: Set<UInt32>) {
        if 编号.isSubset(of: 勾选) { 勾选.subtract(编号) }
        else { 勾选.formUnion(编号) }
    }

    private func 执行录音操作(_ 操作: () throws -> Void) {
        do {
            try 操作()
            清空勾选()
            关闭详情()
            错误 = nil
        } catch { self.错误 = String(describing: error) }
    }

    private func 复选框(_ 标题: String, 编号: Set<UInt32>, 显示标题: Bool = false) -> some View {
        let 全选 = !编号.isEmpty && 编号.isSubset(of: 勾选)
        let 半选 = !全选 && !编号.isDisjoint(with: 勾选)
        return Button { 切换勾选(编号) } label: {
            HStack(spacing: 5) {
                Image(systemName: 全选 ? "checkmark.square.fill" : 半选 ? "minus.square.fill" : "square")
                if 显示标题 { Text(标题) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(编号.isEmpty)
        .accessibilityLabel(标题)
        .accessibilityValue(全选 ? "已选中" : 半选 ? "部分选中" : "未选中")
    }

    private func 批量栏(_ 当前可选: Set<UInt32>) -> some View {
        let 编号 = 勾选.intersection(当前可选)
        return HStack(spacing: 5) {
            复选框("全选", 编号: 当前可选, 显示标题: true)
            Spacer(minLength: 4)
            if 当前范围 == .已删除 {
                Button("恢复") { 执行录音操作 { try 控制器.恢复(编号) } }
                    .disabled(编号.isEmpty)
                Button("彻底删除") { 待彻底删除 = 编号 }
                    .disabled(编号.isEmpty)
            } else {
                Button("删除 \(编号.count) 条") { 执行录音操作 { try 控制器.移入回收站(编号) } }
                    .disabled(编号.isEmpty)
            }
        }
        .font(字体(12))
        .padding(6)
        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(边线色))
        .padding(.horizontal, 8)
        .padding(.top, 6)
    }

    private func 待整理项(_ 编号: UInt32) -> [整理控制器.类型] {
        整理.待整理(编号, 转录.文字稿列表[编号])
    }

    private func 顶栏(宽度: CGFloat) -> some View {
        HStack(spacing: 8) {
            Text(范围名称)
                .font(字体(13, .semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .focusable()
                .focused($范围标题聚焦)
            版本更新按钮()
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                界面图标.搜索.图像()
                    .foregroundStyle(次要色)
                录音搜索框(输入: Binding(get: { 搜索输入 }, set: { 输入 in 更新搜索输入(输入) })) { 提交搜索() }
                if 正在搜索 {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("正在搜索")
                }
                if !搜索输入.isEmpty {
                    Button { 更新搜索输入("") } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空搜索")
                }
            }
            .padding(.horizontal, 10)
            .frame(width: min(365, 宽度 * 0.49), height: 36)
            .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(边线色)
                    .allowsHitTesting(false)
            }
            本地备份按钮(备份: 备份, 仅图标: 宽度 < 630, 展开: 当前弹窗 == .备份,
                     已聚焦: $备份入口聚焦) { 当前弹窗 = .备份 }
        }
        .padding(.horizontal, 14)
        .frame(height: 58)
        .background(侧栏底色)
        .overlay(alignment: .bottom) { 横线 }
    }

    private func 左栏(状态计数: [范围: Int], 标签目录: [String], 标签计数: [String: Int]) -> some View {
        let 排序 = 标签目录.filter { 标签计数[整理.标签标识($0)] != nil }
            + 标签目录.filter { 标签计数[整理.标签标识($0)] == nil }
        var 可见标签 = Array(排序.prefix(6))
        if let 当前标签, 排序.contains(当前标签), !可见标签.contains(当前标签) {
            可见标签[可见标签.count - 1] = 当前标签
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                界面图标.品牌图像.accessibilityHidden(true)
                Text("声笺").font(字体(20, .bold))
            }
            .padding(.leading, 7)
            .padding(.bottom, 12)
            范围按钮(.全部)
            范围按钮(.待处理, 数量: 状态计数[.未转录, default: 0] + 状态计数[.待整理, default: 0])
            范围按钮(.加星)
            范围按钮(.已删除)
            横线.padding(.top, 2).accessibilityHidden(true)
            Text("标签").font(字体(14, .semibold)).foregroundStyle(次要色)
                .padding(.leading, 9)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(可见标签, id: \.self) { 标签 in
                        Button { 打开标签(标签) } label: {
                            HStack {
                                Text(标签).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(标签计数[整理.标签标识(标签), default: 0], format: .number)
                                    .monospacedDigit().foregroundStyle(次要色)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(当前标签 == 标签 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .accessibilityAddTraits(当前标签 == 标签 ? .isSelected : [])
                    }
                    Button {
                        当前弹窗 = .全部标签
                    } label: {
                        Text("查看全部").foregroundStyle(强调色).padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .弹窗键盘按钮 { 当前弹窗 = .全部标签 }
                    .focused($全部标签聚焦)
                }
                .font(字体(12))
            }
            录音豆状态卡(设备: 设备, 焦点: $设备入口聚焦, 入口已消失: { 范围标题聚焦 = true }) { 入口 in
                guard 当前弹窗 == nil, 设备.打开设备管理() else { return }
                当前弹窗 = .设备(入口)
            }
            SettingsLink {
                Label("设置", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .padding(.leading, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 9)
        }
        .padding(.horizontal, 9)
        .padding(.top, 18)
        .background(侧栏底色)
    }

    private func 范围按钮(_ 范围: 范围, 数量: Int? = nil) -> some View {
        let 已选 = 当前标签 == nil && (当前范围 == 范围 || (范围 == .全部 && 当前范围.是库内筛选))
        return Button {
            if 当前标签 == nil, 当前范围 == 范围, 详情编号 != nil {
                关闭详情()
            } else if 当前标签 != nil || 当前范围 != 范围 {
                当前标签 = nil
                当前范围 = 范围
                重置范围搜索()
            }
        } label: {
            HStack(spacing: 8) {
                范围.图标.图像(15)
                    .foregroundStyle(范围 == .加星 ? Color.yellow : 正文色)
                Text(范围.rawValue)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let 数量 {
                    Text(数量, format: .number).monospacedDigit().foregroundStyle(次要色)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(字体(13, 已选 ? .semibold : .regular))
        .background(已选 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityAddTraits(已选 ? .isSelected : [])
    }

    private func 列表工具栏(状态计数: [范围: Int], 总数: Int) -> some View {
        Group {
            if 显示库内页签 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        录音库页签(状态计数: 状态计数, 总数: 总数)
                        Spacer(minLength: 0)
                        排序控件
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        录音库页签(状态计数: 状态计数, 总数: 总数)
                        排序控件.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else {
                排序控件.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(8)
        .overlay(alignment: .bottom) { 横线 }
    }

    private func 录音库页签(状态计数: [范围: Int], 总数: Int) -> some View {
        HStack(spacing: 6) {
            ForEach([范围.全部, .未转录, .待整理, .已整理], id: \.self) { 范围 in
                let 已选 = 当前范围 == 范围
                let 名称 = 范围 == .全部 ? "全部" : 范围.rawValue
                let 数量 = 范围 == .全部 ? 总数 : 状态计数[范围, default: 0]
                Button {
                    guard !已选 else { return }
                    当前范围 = 范围
                    关闭详情()
                    清空勾选()
                    重置列表位置()
                } label: {
                    HStack(spacing: 4) {
                        Text(名称)
                        Text(数量, format: .number).monospacedDigit()
                            .foregroundStyle(已选 ? 强调色 : 次要色)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(已选 ? 强调色 : 正文色)
                .background(已选 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 6))
                .focusable()
                .accessibilityLabel("\(名称)，\(数量) 条")
                .accessibilityAddTraits(已选 ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var 排序控件: some View {
        HStack(spacing: 2) {
            ForEach(列表顺序.allCases, id: \.self) { 选项 in
                let 已选 = 排序 == 选项
                Button {
                    guard !已选 else { return }
                    排序 = 选项
                    重置列表位置()
                } label: {
                    Text(选项.rawValue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(已选 ? 强调色 : 次要色)
                .background(已选 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 6))
                .focusable()
                .accessibilityLabel("按\(选项.rawValue)排序")
                .accessibilityAddTraits(已选 ? .isSelected : [])
            }
        }
        .font(字体(12))
        .padding(2)
        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线色).allowsHitTesting(false) }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func 打开标签(_ 标签: String) {
        if 当前标签 == 标签 {
            if 详情编号 != nil { 关闭详情() }
            return
        }
        当前范围 = .全部
        当前标签 = 标签
        标签筛选 = nil
        选中结果 = nil
        重置范围搜索()
    }

    private var 标签筛选栏: some View {
        HStack {
            标签筛选按钮(nil, 标题: "全部")
            标签筛选按钮(.摘要, 标题: "摘要")
            标签筛选按钮(.待办, 标题: "关键事项")
            Spacer()
        }
        .padding(8)
        .overlay(alignment: .bottom) { 横线 }
    }

    private func 标签筛选按钮(_ 类型: 整理控制器.类型?, 标题: String) -> some View {
        Button { 标签筛选 = 类型; 选中结果 = nil; 重置范围搜索() } label: {
            Text(标题).padding(.horizontal, 7).padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .background(标签筛选 == 类型 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityAddTraits(标签筛选 == 类型 ? .isSelected : [])
    }

    private func 标签搜索匹配(_ 录音: 本机录音库.条目, 类型: 整理控制器.类型) -> Bool {
        let 词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
        if 词.isEmpty || 录音.标题.localizedStandardContains(词) { return true }
        let 结果 = 整理.结果列表[录音.编号]
        if 类型 == .摘要 { return 结果?.摘要?.localizedStandardContains(词) == true }
        return 结果?.待办列表?.contains { $0.正文.localizedStandardContains(词) } == true
    }

    private func 标签结果行(_ 录音: 本机录音库.条目, 键: 整理控制器.键) -> some View {
        let 结果 = 整理.结果列表[录音.编号]
        let 预览 = 键.类型 == .摘要 ? 结果?.摘要 : "\(结果?.待办列表?.count ?? 0) 项关键事项"
        return Button {
            选中结果 = 键
            返回偏移 = 当前滚动.偏移
            返回焦点 = .标签结果(键)
            标签定位 += 1
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(高亮(录音.标题, 搜索: 搜索)).font(字体(14, .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let 时间 = 录音.录制时间 {
                        Text(时间.formatted(.dateTime.month().day().hour().minute()))
                            .font(字体(11)).foregroundStyle(次要色)
                    }
                }
                HStack(spacing: 5) {
                    Text(键.类型.显示名称).padding(.horizontal, 4)
                        .background(侧栏底色, in: RoundedRectangle(cornerRadius: 4))
                    Text(预览 ?? "").lineLimit(1)
                }
                .font(字体(12)).foregroundStyle(次要色)
            }
            .padding(8).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(返回焦点 == .标签结果(键) ? 选中行色 : 工作台配色.控件, in: RoundedRectangle(cornerRadius: 7))
        .focusable()
        .focused($焦点, equals: .标签结果(键))
    }

    private func 日期栏(_ 日期: 录音匣控制器.日期组, 录音: [本机录音库.条目],
                       收起: Bool, 切换折叠: @escaping () -> Void) -> some View {
        let 间距: CGFloat = 6
        let 箭头宽度: CGFloat = 8
        let 复选框宽度: CGFloat = 13
        return Button(action: 切换折叠) {
            HStack(spacing: 间距) {
                Text(收起 ? "▸" : "▾")
                    .frame(width: 箭头宽度)
                    .accessibilityHidden(true)
                if 多选中 {
                    Color.clear.frame(width: 复选框宽度, height: 1)
                        .accessibilityHidden(true)
                }
                Text(日期.rawValue)
                Spacer(minLength: 0)
                Text("\(录音.count) 条").monospacedDigit()
            }
            .frame(minHeight: 27)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable()
        .accessibilityLabel("\(收起 ? "展开" : "折叠")\(日期.rawValue)，\(录音.count) 条")
        .overlay(alignment: .leading) {
            if 多选中 {
                复选框("全选\(日期.rawValue)", 编号: Set(录音.map(\.编号)))
                    .focusable()
                    .frame(width: 复选框宽度)
                    .padding(.leading, 8 + 箭头宽度 + 间距)
                    .transition(.opacity)
            }
        }
        .font(字体(12))
        .foregroundStyle(次要色)
        .background {
            if 悬停分组 == 日期 {
                RoundedRectangle(cornerRadius: 6)
                    .fill(工作台配色.控件)
            }
        }
        .onHover { 悬停 in
            if 悬停 { 悬停分组 = 日期 }
            else if 悬停分组 == 日期 { 悬停分组 = nil }
        }
        .padding(.top, 6)
    }

    private func 录音行(_ 录音: 本机录音库.条目, 分组: 录音匣控制器.日期组? = nil) -> some View {
        let 高亮行 = 多选中 ? 勾选.contains(录音.id) : 返回焦点 == .录音(录音.id)
        return Button {
            if 多选中 { 切换勾选([录音.id]); return }
            返回偏移 = 当前滚动.偏移
            返回焦点 = .录音(录音.id)
            打开录音(录音)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    if 多选中 {
                        Image(systemName: 勾选.contains(录音.id) ? "checkmark.square.fill" : "square")
                            .accessibilityHidden(true)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                    Text(高亮(录音.标题, 搜索: 搜索)).font(字体(14, .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if 显示排序 {
                        HStack(spacing: 8) {
                            if let 时间 = 录音.录制时间 {
                                Text(行内时间(时间, 分组: 分组))
                            } else if 按时长 {
                                Text("日期未知")
                            }
                            Text(时长(录音)).monospacedDigit()
                        }
                        .font(字体(12)).foregroundStyle(次要色)
                        .fixedSize()
                    } else if let 时间 = 录音.录制时间 {
                        Text(行内时间(时间, 分组: 分组))
                            .font(字体(12)).foregroundStyle(次要色)
                            .fixedSize()
                    }
                }
                if let 段 = 命中(录音), let 稿 = 转录.文字稿列表[录音.编号] {
                    let 秒 = Int(Double(段.开始帧) / 稿.采样率)
                    Text("\(秒 / 60):\(String(format: "%02d", 秒 % 60)) · ") +
                        Text(高亮(段.文字 ?? "", 搜索: 搜索))
                } else if 当前范围 == .待处理 && 主状态(录音) == .未转录 {
                    Text(显示排序 ? "未转录" : "未转录 · \(时长(录音))").font(字体(12)).foregroundStyle(次要色)
                } else if 当前范围 == .待整理 || 当前范围 == .待处理 {
                    Text(待整理项(录音.编号).map { 类型 in
                        let 键 = 整理控制器.键(录音.编号, 类型)
                        return 整理.已有(键) ? "\(类型.显示名称)待更新" : (类型 == .摘要 ? "缺摘要" : "待生成关键事项")
                    }.joined(separator: " · ")).font(字体(12)).foregroundStyle(次要色).lineLimit(1)
                } else {
                    Text(显示排序 ? "录音豆" : "录音豆 · \(时长(录音))")
                        .font(字体(12)).foregroundStyle(次要色).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(高亮行 ? 选中行色 : 工作台配色.控件, in: RoundedRectangle(cornerRadius: 7))
        .overlay(alignment: .bottom) {
            if !高亮行 { 横线.opacity(0.55) }
        }
        .padding(.vertical, 2)
        .focusable()
        .focused($焦点, equals: .录音(录音.id))
        .accessibilityAddTraits(高亮行 ? .isSelected : [])
    }

    private func 命中(_ 录音: 本机录音库.条目) -> 转录控制器.段落? {
        段落命中[录音.编号]
    }

    private func 打开录音(_ 录音: 本机录音库.条目) {
        选中 = 录音.id
        定位序号 += 1
        详情命中 = 命中(录音).map {
            搜索定位(编号: 录音.id, 搜索: 搜索, 帧: $0.开始帧, 序号: 定位序号)
        }
    }

    private func 关闭详情() {
        if 详情编号 != nil { 列表位置 = ScrollPosition() }
        选中 = nil
        选中结果 = nil
        详情命中 = nil
    }

    private func 更新搜索输入(_ 输入: String) {
        guard 输入 != 搜索输入 else { return }
        搜索输入 = 输入
        停止搜索()
        if 输入.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            清空结果()
        }
    }

    private func 提交搜索() {
        let 关键词 = 搜索输入.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !关键词.isEmpty else { return }
        if 详情编号 != nil {
            关闭详情()
        }
        查询(关键词, 更新关键词: true)
    }

    private func 查询(_ 关键词: String, 更新关键词: Bool) {
        停止搜索()
        if 更新关键词 {
            等待任务 = Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                正在搜索 = true
            }
        }
        let 文字稿 = 转录.文字稿列表
        查询任务 = Task {
            let 工作 = Task.detached(priority: .userInitiated) {
                录音匣控制器.搜索文字稿(文字稿, 关键词: 关键词)
            }
            let 结果 = await withTaskCancellationHandler {
                await 工作.value
            } onCancel: {
                工作.cancel()
            }
            guard !Task.isCancelled else { return }
            if 文字稿 != 转录.文字稿列表 {
                查询(关键词, 更新关键词: 更新关键词)
                return
            }
            if 搜索 != 关键词 {
                清空勾选()
                重置列表位置()
            }
            搜索 = 关键词
            段落命中 = 结果
            停止搜索()
        }
    }

    private func 停止搜索() {
        查询任务?.cancel()
        查询任务 = nil
        等待任务?.cancel()
        等待任务 = nil
        正在搜索 = false
    }

    private func 清空结果() {
        停止搜索()
        if !搜索.isEmpty {
            清空勾选()
            重置列表位置()
        }
        搜索 = ""
        段落命中 = [:]
    }

    private func 重置范围搜索() {
        清空勾选()
        关闭详情()
        重置列表位置()
        搜索输入 = ""
        清空结果()
    }

    private func 重置列表位置() {
        返回焦点 = nil
        返回偏移 = 0
        当前滚动.偏移 = 0
        列表位置 = ScrollPosition()
        列表位置.scrollTo(edge: .top)
    }

    private func 详情(_ 条目: 本机录音库.条目, 标签页: 整理控制器.类型?, 下一条: 本机录音库.条目?,
                    边距: CGFloat, 窄详情: Bool) -> some View {
        VStack(spacing: 0) {
            栏头(高度: 50) {
                Button(action: 关闭详情) {
                    Label("返回\(范围名称)", systemImage: "chevron.left").lineLimit(1)
                }
                .buttonStyle(.plain)
                .focusable()
                .focused($焦点, equals: .返回)
                Spacer(minLength: 4)
                if 条目.删除 != nil {
                    Button("恢复") { 执行录音操作 { try 控制器.恢复([条目.id]) } }
                        .disabled(条目.删除 == .清理中)
                    Button("彻底删除") { 待彻底删除 = [条目.id] }
                } else {
                    Button("删除录音") { 执行录音操作 { try 控制器.移入回收站([条目.id]) } }
                    Button {
                        do { try 控制器.切换加星(条目) }
                        catch { self.错误 = String(describing: error) }
                    } label: {
                        HStack(spacing: 4) {
                            (条目.已加星 == true ? 界面图标.实心星 : .星形).图像()
                            Text(条目.已加星 == true ? "已加星" : "加星")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(条目.已加星 == true ? Color.yellow : 正文色)
                    .accessibilityLabel(条目.已加星 == true ? "取消加星" : "加星")
                }
            }
            if let 错误 {
                异常提示(错误) {
                    Button("关闭") { self.错误 = nil }
                }
                .padding(.horizontal, 边距)
            }
            if 条目.删除 != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text(条目.标题).font(字体(24, .semibold))
                    Text("\(条目.录制时间?.formatted() ?? "日期未知") · \(时长(条目))").foregroundStyle(次要色)
                }
                .padding(边距)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                let 定位 = 详情命中.flatMap { $0.编号 == 条目.编号 ? $0 : nil }
                VStack(alignment: .leading, spacing: 8) {
                    录音回听(
                        标题: 条目.标题,
                        保存标题: { try 控制器.保存标题($0, 编号: 条目.编号) },
                        窄详情: 窄详情,
                        录制信息: "\(条目.录制时间?.formatted() ?? "日期未知") · 时长：\(时长(条目))",
                        文件: 控制器.回听文件(编号: 条目.编号),
                        标记: 条目.标记,
                        次要色: 次要色,
                        边线色: 边线色,
                        编号: 条目.编号, 转录: 转录, 整理: 整理, 搜索: 定位?.搜索 ?? "",
                        初始整理页: 标签页 ?? ((当前范围 == .待整理 || 当前范围 == .待处理) && 转录.文字稿列表[条目.编号]?.有文字 == true
                            ? 待整理项(条目.编号).first : nil),
                        标签页: 标签页, 标签定位: 标签定位, 打开标签: 打开标签,
                        编辑标签键: 编辑标签键, 编辑标签: 显示标签选择器,
                        标签入口已消失: { 范围标题聚焦 = true },
                        命中帧: 定位?.帧, 搜索定位序号: 定位?.序号,
                        备份: 备份, 库版本: 备份.库版本
                    )
                    .id([Int(条目.编号), 备份.库版本])
                    if let 下一条 {
                        Button("处理下一条 →") { 打开录音(下一条) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 边距)
                .padding(.vertical, 22)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func 栏头<内容: View>(高度: CGFloat = 50, @ViewBuilder _ 内容: () -> 内容) -> some View {
        HStack(spacing: 9, content: 内容)
            .padding(.horizontal, 13)
            .frame(height: 高度)
            .overlay(alignment: .bottom) { 横线 }
    }

    private var 横线: some View { 边线色.frame(height: 1).allowsHitTesting(false) }
    private var 竖线: some View { 边线色.frame(width: 1).allowsHitTesting(false) }

    private func 字体(_ 大小: CGFloat, _ 字重: Font.Weight = .regular) -> Font {
        .system(size: 大小, weight: 字重)
    }

    private func 时长(_ 录音: 本机录音库.条目) -> String {
        Duration.seconds(录音.时长).formatted(.time(pattern: .minuteSecond))
    }

    private func 行内时间(_ 时间: Date, 分组: 录音匣控制器.日期组?) -> String {
        if 分组 == nil && !按时长 { return 时间.formatted(.dateTime.hour().minute()) }
        let 仅时间 = !按时长 && (多选中 || 分组 == .今天 || 分组 == .昨天)
        let 格式: Date.FormatString = 仅时间
            ? "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)"
            : "\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)"
        return 时间.formatted(.verbatim(格式, locale: Locale(identifier: "en_US_POSIX"),
                                      timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }
}
