import SoundcoreKit
import SwiftUI
import UniformTypeIdentifiers

enum 工作台配色 {
    static let 主区 = Color(red: 22 / 255, green: 24 / 255, blue: 39 / 255)
    static let 导航 = Color(red: 28 / 255, green: 32 / 255, blue: 50 / 255)
    static let 控件 = Color(red: 35 / 255, green: 40 / 255, blue: 62 / 255)
    static let 边线 = Color(red: 55 / 255, green: 61 / 255, blue: 85 / 255)
    static let 选中 = Color(red: 42 / 255, green: 52 / 255, blue: 80 / 255)
    static let 正文 = Color(red: 240 / 255, green: 242 / 255, blue: 251 / 255)
    static let 次级正文 = Color(red: 199 / 255, green: 204 / 255, blue: 224 / 255)
    static let 次要文字 = Color(red: 173 / 255, green: 180 / 255, blue: 204 / 255)
    static let 辅助操作 = Color(red: 191 / 255, green: 201 / 255, blue: 1)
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
            case .待处理: .录音匣
            case .待整理: .待整理
            case .已整理: .已整理
            case .已删除: .回收站
            case .加星: .星形
            }
        }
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
        case 标签选择(整理控制器.标签键), 全部标签, 设备(录音豆状态卡.入口), 设置, 恢复
        case 搜索, 确认回收(UInt32), 摘要图(String)

        var 需要背景虚化: Bool {
            if case .摘要图 = self { return false }
            return true
        }
    }

    private struct 转录设置入口 {
        let 编号: UInt32
        let 从列表: Bool
    }

    @State private var 当前弹窗: 弹窗?
    @State private var 恢复摘要图入口: (() -> Void)?
    @State private var 转录设置来源: 转录设置入口?
    @State private var 从转录打开编号: UInt32?
    private var 编辑标签键: 整理控制器.标签键? {
        if case .标签选择(let 键) = 当前弹窗 { return 键 }
        return nil
    }
    @State private var 当前范围: 范围 = .全部
    @State private var 排序: 列表顺序 = .录制时间
    @State private var 选择导入文件 = false
    @State private var 正在导入 = false
    @State private var 导入反馈: (说明: String, 失败: Bool)?
    @State private var 当前标签: String?
    @State private var 标签筛选: 整理控制器.标签类型?
    @State private var 标签定位 = 0
    @State private var 选中结果: 整理控制器.标签键?
    @State private var 从搜索打开 = false
    @State private var 队列已展开 = false
    @FocusState private var 搜索入口聚焦: Bool
    @State private var 详情命中: 搜索定位?
    @State private var 回收错误: String?
    @State private var 悬停录音: UInt32?
    @State private var 定位序号 = 0
    @State private var 选中: UInt32?
    @State private var 回听记录 = 回听位置记录()
    @State private var 继续回听进度: 本机录音库.回听进度?
    private enum 列表焦点: Hashable {
        case 标题, 返回, 队列, 移入回收站, 录音(UInt32), 转录操作(UInt32), 标签结果(整理控制器.标签键)
        case 标签筛选(整理控制器.标签类型?)
    }

    @FocusState private var 焦点: 列表焦点?
    @FocusState private var 范围标题聚焦: Bool
    @FocusState private var 全部标签聚焦: Bool
    @FocusState private var 设置入口聚焦: Bool
    @FocusState private var 回收取消聚焦: Bool
    @FocusState private var 设备入口聚焦: 录音豆状态卡.入口?
    @State private var 返回焦点: 列表焦点?
    @State private var 列表位置 = ScrollPosition()
    @State private var 返回偏移: CGFloat = 0
    @State private var 当前滚动 = 列表滚动记录()

    private final class 列表滚动记录 {
        var 偏移: CGFloat = 0
    }
    @State private var 错误: String?

    private struct 搜索定位 {
        let 命中: 全局搜索.命中
        let 搜索: String
        let 序号: Int
    }

    private let 正文色 = 工作台配色.正文
    private let 次要色 = 工作台配色.次要文字
    private let 边线色 = 工作台配色.边线
    private let 侧栏底色 = 工作台配色.导航
    private let 选中行色 = 工作台配色.选中
    private let 待整理色 = Color(red: 243 / 255, green: 211 / 255, blue: 129 / 255)
    private let 强调色 = 工作台配色.强调

    private var 范围名称: String {
        当前标签 ?? (当前范围.是库内筛选 ? 范围.全部.rawValue : 当前范围.rawValue)
    }
    private var 详情编号: UInt32? { 选中结果?.编号 ?? 选中 }
    private var 显示库内页签: Bool { 当前标签 == nil && (当前范围 == .全部 || 当前范围.是库内筛选) }
    private var 显示排序: Bool { 显示库内页签 || (当前标签 == nil && (当前范围 == .待处理 || 当前范围 == .加星)) }
    private var 按时长: Bool { 当前标签 == nil && 排序 == .时长 }

    var body: some View {
        let 录音状态 = 控制器.所有录音.reduce(into: [UInt32: 范围]()) {
            $0[$1.编号] = 主状态($1)
        }
        let 状态计数 = 录音状态.values.reduce(into: [范围: Int]()) { $0[$1, default: 0] += 1 }
        let 可见录音编号 = Set(录音状态.keys)
        let 标签计数 = 整理.标签关联计数(录音编号: 可见录音编号, 文字稿: 转录.文字稿列表)
        let 标签目录 = 整理.标签目录
            .map { (名称: $0, 数量: 标签计数[整理.标签标识($0), default: 0]) }
            .sorted { $0.数量 > $1.数量 }
            .map(\.名称)
        let 仅加星 = 当前范围 == .加星
        let 包含: (本机录音库.条目) -> Bool = { 当前范围.包含(录音状态[$0.编号]) }
        let 回收站 = 当前范围 == .已删除
        let 分组 = 按时长 ? [] : 控制器.分组(搜索: "", 仅加星: 仅加星, 已删除: 回收站, 包含: 包含)
        let 列表 = 按时长
            ? 控制器.按时长排序(搜索: "", 仅加星: 仅加星, 已删除: 回收站, 包含: 包含)
            : 分组.flatMap(\.录音)
        let 标签结果 = 当前标签.map { 标签 in
            let 标识 = 整理.标签标识(标签)
            return 列表.flatMap { 录音 in
                整理控制器.标签类型.allCases.compactMap { 类型 -> 标签内容? in
                    let 键 = 整理控制器.标签键(录音.编号, 类型)
                    guard 整理.有效内容标签(键, 稿: 转录.文字稿列表[录音.编号]).contains(where: { 整理.标签标识($0) == 标识 }) else { return nil }
                    return 标签内容(录音: 录音, 键: 键)
                }
            }
        }
        let 标签类型 = Set(标签结果?.map(\.键.类型) ?? [])
        let 有效筛选 = 标签筛选.flatMap { 标签类型.contains($0) ? $0 : nil }
        let 已筛选标签结果 = 标签结果?.filter { 有效筛选 == nil || $0.键.类型 == 有效筛选 }
        let 当前条目编号 = Set(已筛选标签结果?.map(\.录音.编号) ?? 列表.map(\.编号))
        let 来源 = 回收站 && !从搜索打开 ? 控制器.回收站 : 控制器.所有录音
        let 条目 = 详情编号.flatMap { 编号 in 来源.first { $0.编号 == 编号 } }
        let 在详情 = 条目 != nil
        let 待处理详情 = 当前范围 == .待处理 && 当前标签 == nil && !从搜索打开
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
                    顶栏(宽度: 主区宽度, 边距: min(36, max(14, 几何.size.width * 0.03)))
                    Group {
                        if let 条目 {
                            let 下一条 = 详情下一条(条目, 列表: 列表, 当前条目编号: 当前条目编号, 待处理详情: 待处理详情)
                            详情(条目, 标签页: 选中结果?.类型, 下一条: 下一条,
                               待处理队列: 待处理详情 ? 列表 : nil,
                               窗口宽度: 几何.size.width, 主区宽度: 主区宽度, 边距: 边距)
                        } else {
                            列表页面(列表, 分组: 分组, 标签结果: 已筛选标签结果, 标签总数: 标签结果?.count,
                                 标签类型: 标签类型, 有效筛选: 有效筛选, 状态: 录音状态, 计数: 状态计数,
                                 窗口宽度: 几何.size.width, 主区宽度: 主区宽度)
                        }
                    }
                    .task(id: 详情编号) {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        if 在详情 {
                            if 详情命中?.命中.事项 == nil { 焦点 = .返回 }
                        } else if let 返回焦点 {
                            switch 返回焦点 {
                            case .录音(let 编号):
                                焦点 = 当前条目编号.contains(编号) ? 返回焦点 : .标题
                            case .标签结果(let 键):
                                焦点 = 已筛选标签结果?.contains(where: { $0.键 == 键 }) == true ? 返回焦点 : .标题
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
            .blur(radius: 当前弹窗?.需要背景虚化 == true ? 3 : 0)
            .disabled(工作台锁定)
            .allowsHitTesting(!工作台锁定)
            .accessibilityHidden(工作台锁定)
            .overlay {
                if let 当前弹窗 {
                    录音匣弹窗层(
                        顶部居中: 当前弹窗 == .搜索,
                        点击背景: 当前弹窗 == .设置 ? { self.当前弹窗 = nil } : nil
                    ) { 可用高度 in
                        弹窗内容(当前弹窗, 标签条目: 编辑标签条目, 标签目录: 标签目录, 标签计数: 标签计数,
                              宽度: 几何.size.width, 高度: 可用高度)
                    }
                    .id(当前弹窗 == .恢复 ? 弹窗.设置 : 当前弹窗)
                }
            }
        }
        .fileImporter(isPresented: $选择导入文件, allowedContentTypes: Self.导入文件类型, onCompletion: 导入所选音频)
        .onChange(of: 备份.库版本) { _, _ in
            回听记录.清除()
            当前范围 = .全部
            当前标签 = nil
            选中结果 = nil
            if 当前弹窗 == .搜索 { 当前弹窗 = nil }
            重置范围()
        }
        .onDisappear {
            if case .设备 = 当前弹窗 { 设备.关闭设备管理() }
        }
        .onChange(of: 编辑标签条目?.编号) { _, 编号 in
            if 编号 == nil, case .标签选择 = 当前弹窗 { 当前弹窗 = nil }
        }
        .onChange(of: 当前弹窗) { 原弹窗, 新弹窗 in
            if let 原弹窗, 原弹窗 != .搜索, 新弹窗 == nil { 恢复弹窗入口焦点(原弹窗) }
        }
        .onChange(of: 标签类型) { _, 类型 in
            if let 标签筛选, !类型.contains(标签筛选) {
                self.标签筛选 = nil
                if 焦点 == .标签筛选(标签筛选) { 焦点 = .标签筛选(nil) }
            }
        }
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
                录音标签选择器(整理: 整理, 转录: 转录, 键: 键, 录音名: 标签条目.标题,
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
                            重置范围()
                        }
                    })
        case .设备:
            录音豆管理弹窗(设备: 设备, 列表高度: min(240, 高度 * 0.45)) {
                设备.关闭设备管理()
                当前弹窗 = nil
            }
            .frame(maxWidth: 430)
        case .设置, .恢复:
            工作台设置(恢复中: 类型 == .恢复, 高度: 高度)
        case .搜索:
            录音搜索框(控制器: 控制器, 转录: 转录, 整理: 整理,
                   高度: 高度, 关闭: 关闭搜索, 打开: 打开搜索结果)
        case .确认回收(let 编号):
            if let 录音 = 控制器.所有录音.first(where: { $0.编号 == 编号 }) {
                回收确认(录音)
            }
        case .摘要图(let 图块):
            摘要图预览(图块: 图块, 可用尺寸: CGSize(width: 宽度, height: 高度), 关闭: { 当前弹窗 = nil })
        }
    }

    private func 工作台设置(恢复中: Bool, 高度: CGFloat) -> some View {
        let 保存密钥: (() -> Void)? = 转录设置来源 == nil ? nil : { 保存转录设置() }
        return 设置与备份弹窗(设备: 设备, 转录: 转录, 整理: 整理, 备份: 备份, 可用高度: 高度,
                           恢复中: 恢复中, 关闭: { 当前弹窗 = nil },
                           打开恢复: { 当前弹窗 = .恢复 }, 关闭恢复: { 当前弹窗 = .设置 },
                           保存转录密钥: 保存密钥)
            .tint(设置配色.主按钮)
    }

    private func 恢复弹窗入口焦点(_ 原弹窗: 弹窗) {
        let 转录入口 = 转录设置来源
        let 摘要图入口 = 恢复摘要图入口
        转录设置来源 = nil
        恢复摘要图入口 = nil
        DispatchQueue.main.async {
            guard 当前弹窗 == nil, !备份.恢复锁定 else { return }
            switch 原弹窗 {
            case .标签选择(let 键):
                // 标签栏仍在详情中时，由原标签按钮恢复焦点。
                if 详情编号 != 键.编号 || !整理.可编辑标签(键, 稿: 转录.文字稿列表[键.编号]) ||
                    !控制器.所有录音.contains(where: { $0.编号 == 键.编号 && $0.删除 == nil }) {
                    范围标题聚焦 = true
                }
            case .全部标签: 全部标签聚焦 = true
            case .设备(let 入口): 设备入口聚焦 = 入口
            case .设置, .恢复:
                if let 转录入口 {
                    if 转录入口.从列表, 详情编号 == nil {
                        焦点 = .转录操作(转录入口.编号)
                    }
                } else {
                    设置入口聚焦 = true
                }
            case .搜索:
                搜索入口聚焦 = true
            case .确认回收:
                if 详情编号 != nil { 焦点 = .移入回收站 }
            case .摘要图:
                摘要图入口?()
            }
        }
    }

    private func 显示标签选择器(_ 键: 整理控制器.标签键?) {
        当前弹窗 = 键.map(弹窗.标签选择)
    }

    private func 主状态(_ 条目: 本机录音库.条目) -> 范围 {
        if 条目.删除 != nil { return .已删除 }
        guard 转录.文字稿列表[条目.编号]?.有文字 == true else { return .未转录 }
        return 待整理项(条目.编号).isEmpty ? .已整理 : .待整理
    }

    private func 执行录音操作(_ 操作: () throws -> Void) {
        do {
            try 操作()
            错误 = nil
        } catch { self.错误 = String(describing: error) }
    }

    private func 待整理项(_ 编号: UInt32) -> [整理控制器.类型] {
        整理.待整理(编号, 转录.文字稿列表[编号])
    }

    private func 整理缺项说明(_ 编号: UInt32) -> String {
        待整理项(编号).map { 类型 in
            let 键 = 整理控制器.键(编号, 类型)
            return 整理.已有(键) ? "\(类型.显示名称)待更新" : "缺\(类型.显示名称)"
        }.joined(separator: " · ")
    }

    private func 队列行说明(_ 编号: UInt32) -> String {
        if 转录.状态列表[编号] == .转录中 { return "转录中…" }
        if 整理.处理中.contains(where: { $0.编号 == 编号 }) { return "处理中…" }
        if case .失败 = 转录.状态列表[编号], 转录.文字稿列表[编号]?.有文字 != true { return "转录失败" }
        if 转录.文字稿列表[编号]?.有文字 != true { return "待转录" }
        return 整理缺项说明(编号)
    }

    private func 顶栏(宽度: CGFloat, 边距: CGFloat) -> some View {
        HStack(spacing: 8) {
            Text(范围名称)
                .font(字体(14, .bold))
                .foregroundStyle(工作台配色.次级正文)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .focusable()
                .focused($范围标题聚焦)
            版本更新按钮()
            Spacer(minLength: 4)
            Button {
                当前弹窗 = .搜索
            } label: {
                HStack(spacing: 9) {
                    界面图标.搜索.图像()
                    Text("搜索全部内容").font(字体(14)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("⌘ K").font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 4))
                        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(边线色, lineWidth: 1) }
                        .accessibilityHidden(true)
                }
                .foregroundStyle(工作台配色.次级正文)
                .padding(.horizontal, 9)
                .frame(width: min(328, (宽度 - 2 * 边距) * 0.62), height: 36)
                .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线色).allowsHitTesting(false) }
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($搜索入口聚焦)
            .keyboardShortcut("k", modifiers: .command)
        }
        .padding(.horizontal, 边距)
        .frame(height: 58)
        .background(侧栏底色)
        .overlay(alignment: .bottom) { 横线 }
    }

    private func 左栏(状态计数: [范围: Int], 标签目录: [String], 标签计数: [String: Int]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 11) {
                界面图标.波形.图像(21)
                    .foregroundStyle(工作台配色.强调前景)
                    .frame(width: 33, height: 33)
                    .background(强调色, in: RoundedRectangle(cornerRadius: 10))
                Text("声笺").font(字体(20, .bold))
            }
            .padding(.leading, 9)
            .padding(.bottom, 16)
            范围按钮(.全部)
            范围按钮(.待处理, 数量: 状态计数[.未转录, default: 0] + 状态计数[.待整理, default: 0])
            范围按钮(.加星)
            范围按钮(.已删除)
            HStack {
                Text("标签").font(字体(11, .bold)).foregroundStyle(次要色)
                Spacer()
                let 打开 = { 当前弹窗 = .全部标签 }
                Button(action: 打开) {
                    Image(systemName: "slider.horizontal.3")
                        .font(字体(15))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(工作台配色.次级正文)
                .accessibilityLabel("管理标签")
                .help("管理标签")
                .弹窗键盘按钮(执行: 打开)
                .focused($全部标签聚焦)
                .弹窗焦点边线(全部标签聚焦)
            }
            .padding(.top, 12)
            .padding(.leading, 10)
            .padding(.trailing, 4)
            侧栏标签(目录: 标签目录, 计数: 标签计数)
            录音豆状态卡(设备: 设备, 焦点: $设备入口聚焦, 入口已消失: { 范围标题聚焦 = true }) { 入口 in
                guard 当前弹窗 == nil, 设备.打开设备管理() else { return }
                当前弹窗 = .设备(入口)
            }
            Button(action: 打开设置) {
                Label("设置与备份", systemImage: "slider.horizontal.3")
                    .font(字体(14))
                    .foregroundStyle(工作台配色.次级正文)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    .padding(.leading, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .弹窗键盘按钮(执行: 打开设置)
            .focused($设置入口聚焦)
        }
        .padding(.horizontal, 12)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .background(侧栏底色)
    }

    private func 侧栏标签(目录: [String], 计数: [String: Int]) -> some View {
        let 行高: CGFloat = 38
        let 行距: CGFloat = 4
        return GeometryReader { 几何 in
            let 容量 = max(0, Int((几何.size.height + 行距) / (行高 + 行距)))
            let 可见标签 = 侧栏可见标签(目录: 目录, 容量: 容量)
            VStack(spacing: 行距) {
                ForEach(可见标签, id: \.self) { 标签 in
                    Button { 打开标签(标签) } label: {
                        HStack(spacing: 11) {
                            界面图标.标签.图像(16)
                            Text(标签).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(计数[整理.标签标识(标签), default: 0], format: .number)
                                .monospacedDigit().foregroundStyle(次要色)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 行高)
                        .foregroundStyle(工作台配色.次级正文)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(当前标签 == 标签 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityAddTraits(当前标签 == 标签 ? .isSelected : [])
                }
            }
            .font(字体(14))
        }
    }

    private func 侧栏可见标签(目录: [String], 容量: Int) -> [String] {
        var 可见 = Array(目录.prefix(容量))
        if !可见.isEmpty, let 当前标签, !可见.contains(当前标签), 目录.contains(当前标签) {
            可见[可见.count - 1] = 当前标签
        }
        return 可见
    }

    private func 打开设置() {
        设置入口聚焦 = false
        当前弹窗 = .设置
    }

    private func 开始转录(_ 录音: 本机录音库.条目, 从列表: Bool) {
        guard 当前弹窗 == nil, !备份.恢复锁定, 转录.状态列表[录音.id] != .转录中 else { return }
        转录.刷新密钥状态()
        guard 转录.已配置密钥 else {
            转录设置来源 = 转录设置入口(编号: 录音.id, 从列表: 从列表)
            打开设置()
            return
        }
        转录.开始(编号: 录音.id, 音频: 控制器.回听文件(编号: 录音.id))
        if 从列表 { 从列表打开文字稿(录音) }
    }

    private func 保存转录设置() {
        if let 来源 = 转录设置来源, 来源.从列表,
           let 录音 = 控制器.所有录音.first(where: { $0.id == 来源.编号 && $0.删除 == nil }) {
            从列表打开文字稿(录音)
        }
        当前弹窗 = nil
    }

    private func 从列表打开文字稿(_ 录音: 本机录音库.条目) {
        从列表打开(录音)
        从转录打开编号 = 录音.id
    }

    private func 范围按钮(_ 范围: 范围, 数量: Int? = nil) -> some View {
        let 已选 = 当前标签 == nil && (当前范围 == 范围 || (范围 == .全部 && 当前范围.是库内筛选))
        return Button {
            if 当前标签 == nil, 当前范围 == 范围, 详情编号 != nil {
                关闭详情()
            } else if 当前标签 != nil || 当前范围 != 范围 {
                当前标签 = nil
                当前范围 = 范围
                重置范围()
            }
        } label: {
            HStack(spacing: 11) {
                if 范围 == .全部 {
                    界面图标.录音库.图像(16)
                } else {
                    范围.图标.图像(16, 作为模板: true)
                }
                Text(范围.rawValue)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let 数量 {
                    Text(数量, format: .number).monospacedDigit().foregroundStyle(次要色)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(字体(14, 已选 ? .bold : .regular))
        .foregroundStyle(已选 ? 正文色 : 工作台配色.次级正文)
        .background(已选 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityAddTraits(已选 ? .isSelected : [])
    }

    private func 列表工具栏(状态计数: [范围: Int], 总数: Int) -> some View {
        Group {
            if 显示库内页签 {
                VStack(alignment: .trailing, spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 9) {
                            库内筛选与排序(状态计数: 状态计数, 总数: 总数)
                            导入按钮
                        }
                        VStack(alignment: .trailing, spacing: 6) {
                            ViewThatFits(in: .horizontal) {
                                库内筛选与排序(状态计数: 状态计数, 总数: 总数)
                                VStack(alignment: .leading, spacing: 6) {
                                    录音库页签(状态计数: 状态计数, 总数: 总数)
                                    排序控件.frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
                            导入按钮
                        }
                    }
                    if let 导入反馈 {
                        Text(导入反馈.说明)
                            .font(字体(12))
                            .foregroundStyle(导入反馈.失败 ? Color.red : 工作台配色.辅助操作)
                            .multilineTextAlignment(.trailing)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
            } else {
                排序控件.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private static let 导入文件类型: [UTType] = [
        .mp3, .wav, UTType(filenameExtension: "ogg", conformingTo: .audio) ?? UTType(importedAs: "org.xiph.ogg")
    ]

    private func 库内筛选与排序(状态计数: [范围: Int], 总数: Int) -> some View {
        HStack(spacing: 12) {
            录音库页签(状态计数: 状态计数, 总数: 总数)
            Spacer(minLength: 0)
            排序控件
        }
    }

    private var 导入按钮: some View {
        Button {
            选择导入文件 = true
        } label: {
            Text(正在导入 ? "正在导入…" : "导入外部录音文件…")
                .font(字体(12, .semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线色) }
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(正在导入)
    }

    private func 导入所选音频(_ 结果: Result<URL, Error>) {
        guard !正在导入 else { return }
        正在导入 = true
        导入反馈 = nil
        Task { @MainActor in
            defer { 正在导入 = false }
            do {
                let 文件 = try 结果.get()
                let 编号 = try await 控制器.导入音频(文件)
                if 显示库内页签 && 详情编号 == nil {
                    if 当前范围 != .全部 && 当前范围 != .未转录 { 当前范围 = .全部 }
                    重置列表位置()
                    if 按时长 { 列表位置.scrollTo(id: 编号, anchor: .center) }
                }
                let 标题 = 控制器.所有录音.first { $0.id == 编号 }?.标题 ?? 文件.lastPathComponent
                导入反馈 = ("已添加「\(标题)」", false)
            } catch {
                let 说明 = (error as? 录音库错误)?.说明 ?? error.localizedDescription
                导入反馈 = ("无法导入录音。\(说明)", true)
            }
        }
    }

    private func 录音库页签(状态计数: [范围: Int], 总数: Int) -> some View {
        HStack(spacing: 6) {
            ForEach([范围.全部, .已整理, .待整理, .未转录], id: \.self) { 范围 in
                let 已选 = 当前范围 == 范围
                let 名称 = 范围 == .全部 ? "全部" : 范围.rawValue
                let 数量 = 范围 == .全部 ? 总数 : 状态计数[范围, default: 0]
                Button {
                    guard !已选 else { return }
                    当前范围 = 范围
                    关闭详情()
                    重置列表位置()
                } label: {
                    HStack(spacing: 4) {
                        Text(名称)
                        Text(数量, format: .number).monospacedDigit()
                            .foregroundStyle(次要色)
                    }
                    .font(字体(12, 已选 ? .bold : .regular))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(已选 ? 工作台配色.辅助操作 : 正文色)
                .background(已选 ? 选中行色 : .clear, in: Capsule())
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
                .foregroundStyle(已选 ? 工作台配色.辅助操作 : 工作台配色.次级正文)
                .background(已选 ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 6))
                .focusable()
                .accessibilityLabel("按\(选项.rawValue)排序")
                .accessibilityAddTraits(已选 ? .isSelected : [])
            }
        }
        .font(字体(12))
        .padding(2)
        .background(工作台配色.导航, in: RoundedRectangle(cornerRadius: 8))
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
        重置范围()
    }

    private struct 标签内容: Identifiable {
        let 录音: 本机录音库.条目
        let 键: 整理控制器.标签键
        var id: 整理控制器.标签键 { 键 }
    }

    private func 标签筛选栏(_ 类型: Set<整理控制器.标签类型>, 选中: 整理控制器.标签类型?) -> some View {
        HStack(spacing: 6) {
            标签筛选按钮(nil, 选中: 选中)
            ForEach(整理控制器.标签类型.allCases.filter { 类型.contains($0) }, id: \.self) {
                标签筛选按钮($0, 选中: 选中)
            }
            Spacer()
        }
        .padding(.bottom, 10)
    }

    private func 标签筛选按钮(_ 类型: 整理控制器.标签类型?, 选中: 整理控制器.标签类型?) -> some View {
        let 已选 = 选中 == 类型
        let 执行 = {
            标签筛选 = 类型
            重置范围()
        }
        return Button(action: 执行) {
            Text(类型?.rawValue ?? "全部")
                .font(字体(12, 已选 ? .bold : .regular))
                .foregroundStyle(已选 ? 工作台配色.辅助操作 : 工作台配色.次级正文)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(已选 ? 选中行色 : .clear, in: Capsule())
        .弹窗键盘按钮(执行: 执行)
        .focused($焦点, equals: .标签筛选(类型))
        .弹窗焦点边线(焦点 == .标签筛选(类型), 圆角: 20)
        .accessibilityAddTraits(已选 ? .isSelected : [])
    }

    private func 标签结果行(_ 录音: 本机录音库.条目, 键: 整理控制器.标签键) -> some View {
        let 结果 = 整理.结果列表[录音.编号]
        let 预览: String
        switch 键.类型 {
        case .摘要:
            预览 = 结果?.摘要.map { String($0.prefix(while: { !$0.isNewline })) } ?? ""
        case .待办:
            预览 = "\(结果?.待办列表?.count ?? 0) 项关键事项"
        case .文字稿:
            预览 = 转录.文字稿列表[录音.编号]?.段落列表.lazy.compactMap(\.文字)
                .flatMap { $0.split(whereSeparator: \.isNewline) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.first.map { String($0.prefix(120)) } ?? ""
        }
        return Button {
            选中结果 = 键
            返回偏移 = 当前滚动.偏移
            返回焦点 = .标签结果(键)
            标签定位 += 1
        } label: {
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(录音.标题).font(字体(14, .semibold)).lineLimit(1)
                    HStack(spacing: 7) {
                        Text(键.类型.rawValue).fontWeight(.semibold)
                            .foregroundStyle(工作台配色.辅助操作).fixedSize()
                        Text(预览).lineLimit(1)
                    }
                    .font(字体(12)).foregroundStyle(次要色)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let 时间 = 录音.录制时间 {
                    Text(时间.formatted(.dateTime.month().day().hour().minute()))
                        .font(字体(11)).foregroundStyle(次要色)
                        .fixedSize()
                }
            }
            .padding(8).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(返回焦点 == .标签结果(键) ? 选中行色 : .clear, in: RoundedRectangle(cornerRadius: 7))
        .focusable()
        .focused($焦点, equals: .标签结果(键))
    }

    private struct 表格列宽 {
        let 标签: CGFloat?
        let 状态: CGFloat
        let 时长: CGFloat
        let 操作: CGFloat
    }

    private func 列表页面(
        _ 列表: [本机录音库.条目], 分组: [(日期: 录音匣控制器.日期组, 录音: [本机录音库.条目])],
        标签结果: [标签内容]?, 标签总数: Int?, 标签类型: Set<整理控制器.标签类型>, 有效筛选: 整理控制器.标签类型?,
        状态: [UInt32: 范围], 计数: [范围: Int],
        窗口宽度: CGFloat, 主区宽度: CGFloat
    ) -> some View {
        let 边距 = 窗口宽度 <= 840 ? CGFloat(22) : min(52, 窗口宽度 * 0.04)
        let 待处理 = 当前范围 == .待处理
        let 宽表 = 窗口宽度 > 840
        let 时长宽度: CGFloat = 待处理 ? 46 : (宽表 ? 66 : 54)
        let 操作宽度: CGFloat = 待处理 ? 88 : (宽表 ? 35 : 30)
        let 可分配宽度 = min(1090, 主区宽度) - 2 * 边距 - 26 - 40 - 时长宽度 - 操作宽度
        let 标签宽度 = 待处理 ? max(80, (可分配宽度 - 76) * 0.4 / 1.4)
            : max(90, 可分配宽度 * 0.43 / 1.77)
        let 状态宽度: CGFloat = 待处理 ? 76
            : (宽表 ? max(76, (可分配宽度 - 标签宽度) * 0.34 / 1.34) : 82)
        let 列宽 = 表格列宽(标签: 宽表 ? 标签宽度 : nil, 状态: 状态宽度, 时长: 时长宽度, 操作: 操作宽度)
        let 末条 = 列表.last?.id
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(范围名称)
                        .font(字体(min(43, max(28, 窗口宽度 * 0.04)), .bold))
                        .accessibilityAddTraits(.isHeader)
                        .focusable()
                        .focused($焦点, equals: .标题)
                    Text(列表条数(标签总数: 标签总数, 录音数: 列表.count, 待转录: 计数[.未转录, default: 0]))
                        .font(字体(13))
                        .foregroundStyle(次要色)
                }
                .padding(.bottom, 20)
                if let 标签结果 {
                    标签筛选栏(标签类型, 选中: 有效筛选)
                    if 标签结果.isEmpty {
                        空列表("没有关联内容", 高度: 88)
                    } else {
                        LazyVStack(spacing: 3) {
                            ForEach(标签结果) { 内容 in
                                标签结果行(内容.录音, 键: 内容.键)
                            }
                        }
                        .padding(6)
                        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(边线色).allowsHitTesting(false) }
                    }
                } else {
                    if 当前范围 == .全部, 当前标签 == nil, let 回听 = 控制器.最近回听(列表) {
                        继续回听卡片(回听.录音, 进度: 回听.进度, 窗口宽度: 窗口宽度)
                            .padding(.bottom, 21)
                    }
                    if 显示排序 {
                        列表工具栏(状态计数: 计数, 总数: 状态.count)
                            .padding(.bottom, 10)
                    }
                    if 列表.isEmpty {
                        空列表(待处理 ? "待处理录音已清空" : "这里暂无录音",
                             高度: 当前范围 == .全部 || 待处理 || 当前范围 == .加星 || 当前范围 == .已删除 ? 86 : 74)
                    } else {
                        表头(列宽)
                        if 按时长 {
                            ForEach(列表) { 录音 in
                                录音表格行(录音, 状态: 状态[录音.编号] ?? .已删除, 列宽: 列宽, 末行: 录音.id == 末条)
                            }
                        } else {
                            ForEach(分组, id: \.日期) { 组 in
                                Section {
                                    ForEach(组.录音) { 录音 in
                                        录音表格行(录音, 状态: 状态[录音.编号] ?? .已删除, 列宽: 列宽, 末行: 录音.id == 末条)
                                    }
                                } header: {
                                    日期组头(组.日期, 数量: 组.录音.count)
                                }
                            }
                        }
                    }
                }
            }
            .scrollTargetLayout(isEnabled: 按时长)
            .padding(.horizontal, 边距)
            .frame(maxWidth: 1090)
            .padding(.top, 30)
            .padding(.bottom, 25)
            .frame(maxWidth: .infinity)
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
        .overlay(alignment: .bottom) {
            if let 错误 {
                异常提示(错误) { Button("关闭") { self.错误 = nil } }
                    .padding(.horizontal, 边距)
            }
        }
    }

    private func 继续回听卡片(_ 录音: 本机录音库.条目, 进度: 本机录音库.回听进度, 窗口宽度: CGFloat) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("继续回听")
                    .font(字体(12, .semibold))
                    .foregroundStyle(次要色)
                Text(录音.标题)
                    .font(字体(min(26, max(18, 窗口宽度 * 0.025)), .bold))
                    .lineLimit(2)
                    .help(录音.标题)
                Text("\(回听时间(进度.位置, 总时长: 进度.位置)) / \(回听时间(进度.时长, 总时长: 进度.时长))")
                    .font(字体(12).monospacedDigit())
                    .foregroundStyle(次要色)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                从列表打开(录音)
                继续回听进度 = 进度
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play")
                        .font(.system(size: 15, weight: .medium))
                        .accessibilityHidden(true)
                    Text("回听")
                }
                .font(字体(12, .semibold))
                .padding(.horizontal, 12)
                .frame(minWidth: 74, minHeight: 35)
                .foregroundStyle(工作台配色.强调前景)
                .background(强调色, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("回听")
            .accessibilityHint("从上次播放的位置继续")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(minHeight: 132)
        .background { 回听装饰波形 }
        .background(选中行色, in: RoundedRectangle(cornerRadius: 15))
    }

    private var 回听装饰波形: some View {
        Canvas { 绘制, 尺寸 in
            let 起点 = 尺寸.width * 0.37
            let 间隔 = (尺寸.width - 起点) / 46
            let 宽: CGFloat = min(5, 间隔 * 0.62)
            let 亮色 = Color(red: 140.0 / 255, green: 158.0 / 255, blue: 233.0 / 255)
            let 暗色 = Color(red: 113.0 / 255, green: 133.0 / 255, blue: 205.0 / 255)
            for 索引 in 0..<46 {
                let 振幅 = (索引 * 29 + 索引 * 索引 * 7) % 61
                let 高 = CGFloat(10 + 振幅) * 0.7
                let 左 = 起点 + CGFloat(索引) * 间隔
                let 矩形 = CGRect(x: 左, y: (尺寸.height - 高) / 2, width: 宽, height: 高)
                let 颜色 = 索引 < 23 ? 亮色 : 暗色
                绘制.fill(Path(roundedRect: 矩形, cornerRadius: 宽 / 2), with: .color(颜色.opacity(0.42)))
            }
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0.37), .init(color: .black, location: 0.49),
                                   .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func 列表条数(标签总数: Int?, 录音数: Int, 待转录: Int) -> String {
        if let 标签总数 { return "\(标签总数) 份关联内容" }
        if 显示库内页签 && 当前范围 == .全部 { return "\(录音数) 条录音 · \(待转录) 条待转录" }
        return "\(录音数) 条录音"
    }

    private func 空列表(_ 文案: String, 高度: CGFloat = 74) -> some View {
        Text(文案)
            .foregroundStyle(次要色)
            .frame(maxWidth: .infinity, minHeight: 高度)
    }

    private func 表格行<录音列: View, 标签列: View, 状态列: View, 时长列: View, 操作列: View>(
        _ 列宽: 表格列宽, @ViewBuilder 录音列: () -> 录音列, @ViewBuilder 标签列: () -> 标签列,
        @ViewBuilder 状态列: () -> 状态列, @ViewBuilder 时长列: () -> 时长列,
        @ViewBuilder 操作列: () -> 操作列
    ) -> some View {
        HStack(spacing: 10) {
            录音列().frame(maxWidth: .infinity, alignment: .leading)
            if let 宽度 = 列宽.标签 { 标签列().frame(width: 宽度, alignment: .leading) }
            状态列().frame(width: 列宽.状态, alignment: .leading)
            时长列().frame(width: 列宽.时长, alignment: .leading)
            操作列().frame(width: 列宽.操作, alignment: .leading)
        }
        .padding(.horizontal, 13)
    }

    private func 表头(_ 列宽: 表格列宽) -> some View {
        表格行(列宽) {
            Text("录音")
        } 标签列: {
            Text("标签")
        } 状态列: {
            Text("状态")
        } 时长列: {
            Text("时长")
        } 操作列: {
            Text(当前范围 == .待处理 ? "操作" : "")
        }
        .font(字体(11, .bold))
        .foregroundStyle(次要色)
        .padding(.vertical, 7)
        .background(工作台配色.导航, in: .rect(topLeadingRadius: 12, topTrailingRadius: 12))
        .overlay {
            UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12)
                .strokeBorder(边线色)
                .padding(.bottom, -1)
                .clipped()
                .allowsHitTesting(false)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func 日期组头(_ 日期: 录音匣控制器.日期组, 数量: Int) -> some View {
        HStack(spacing: 8) {
            Text(日期.rawValue).fontWeight(.bold)
            Text("\(数量) 条").monospacedDigit()
        }
        .font(字体(11))
        .foregroundStyle(次要色)
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(工作台配色.导航)
        .overlay(alignment: .leading) { 竖线 }
        .overlay(alignment: .trailing) { 竖线 }
        .overlay(alignment: .top) { 横线 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func 录音表格行(_ 录音: 本机录音库.条目, 状态: 范围, 列宽: 表格列宽, 末行: Bool) -> some View {
        let 已选 = 返回焦点 == .录音(录音.id)
        let 高亮 = 已选 || 焦点 == .录音(录音.id) || 悬停录音 == 录音.id
        let 时刻 = 录音.录制时间?.formatted(.verbatim(
            "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: 录音匣控制器.录音列表时区,
            calendar: Calendar(identifier: .gregorian)
        ))
        return Button {
            从列表打开(录音)
        } label: {
            表格行(列宽) {
                HStack(spacing: 10) {
                    界面图标.波形.图像(16)
                        .foregroundStyle(状态 == .已删除 ? 工作台配色.辅助操作 : 强调色)
                        .frame(width: 30, height: 30)
                        .background(工作台配色.导航, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(录音.标题).font(字体(14, .semibold))
                        let 来源 = 录音.本地导入 == true ? "本地导入" : "录音豆"
                        Text(时刻.map { "\($0) · \(来源)" } ?? 来源)
                            .font(字体(11)).foregroundStyle(次要色)
                    }
                    .lineLimit(1)
                }
            } 标签列: {
                let 标签 = 录音搜索框.录音标签(录音.id, 整理: 整理, 稿: 转录.文字稿列表[录音.id])
                Text(标签.isEmpty ? "—" : 标签.joined(separator: " · "))
                    .font(字体(11)).foregroundStyle(次要色).lineLimit(1)
            } 状态列: {
                状态栏(录音, 状态: 状态)
            } 时长列: {
                Text(时长(录音)).font(字体(11)).foregroundStyle(次要色).monospacedDigit().lineLimit(1)
            } 操作列: {
                Color.clear.frame(height: 0).accessibilityHidden(true)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($焦点, equals: .录音(录音.id))
        .focusEffectDisabled()
        .onKeyPress(.space) {
            从列表打开(录音)
            return .handled
        }
        .accessibilityAddTraits(已选 ? .isSelected : [])
        .overlay(alignment: .trailing) {
            行操作(录音, 状态: 状态)
                .frame(width: 列宽.操作, alignment: .leading)
                .padding(.trailing, 13)
        }
        .background(高亮 ? 选中行色 : 工作台配色.控件,
                    in: .rect(bottomLeadingRadius: 末行 ? 12 : 0, bottomTrailingRadius: 末行 ? 12 : 0))
        .overlay {
            UnevenRoundedRectangle(bottomLeadingRadius: 末行 ? 12 : 0, bottomTrailingRadius: 末行 ? 12 : 0)
                .strokeBorder(边线色)
                .padding(.bottom, 末行 ? 0 : -1)
                .clipped()
                .allowsHitTesting(false)
        }
        .onHover { 悬停 in
            if 悬停 { 悬停录音 = 录音.id }
            else if 悬停录音 == 录音.id { 悬停录音 = nil }
        }
    }

    private func 状态栏(_ 录音: 本机录音库.条目, 状态: 范围) -> some View {
        let 转录状态 = 转录.状态列表[录音.id]
        let 整理中 = 整理.处理中.contains { $0.编号 == 录音.id }
        let 文案: String
        let 颜色: Color
        if 状态 == .已删除 {
            文案 = "已删除"
            颜色 = 次要色
        } else if 转录状态 == .转录中 || 整理中 {
            文案 = "处理中"
            颜色 = 待整理色
        } else if case .失败 = 转录状态 {
            文案 = "转录失败"
            颜色 = 工作台配色.错误
        } else {
            文案 = 状态.rawValue
            颜色 = 状态 == .已整理 ? Color(red: 164 / 255, green: 224 / 255, blue: 172 / 255)
                : 状态 == .待整理 ? 待整理色 : 次要色
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(颜色).frame(width: 6, height: 6).accessibilityHidden(true)
                Text(文案).font(字体(11)).foregroundStyle(颜色).lineLimit(1)
            }
            if 当前范围 == .待处理, 状态 == .待整理, !整理中, 转录状态 != .转录中 {
                Text(整理缺项说明(录音.编号))
                .font(字体(10))
                .foregroundStyle(次要色)
                .padding(.leading, 12)
                .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private func 行操作(_ 录音: 本机录音库.条目, 状态: 范围) -> some View {
        if 状态 == .已删除 {
            Button {
                执行录音操作 {
                    try 控制器.恢复([录音.id])
                    焦点 = .标题
                }
            } label: {
                界面图标.重试.图像().frame(width: 30, height: 33)
            }
            .buttonStyle(.plain)
            .focusable()
            .disabled(录音.删除 == .清理中)
            .accessibilityLabel("恢复录音：\(录音.标题)")
            .help("恢复录音")
        } else if 当前范围 == .待处理 {
            let 转录状态 = 转录.状态列表[录音.id]
            let 转录中 = 转录状态 == .转录中
            let 整理中 = 整理.处理中.contains { $0.编号 == 录音.id }
            let 文案: String = {
                if 转录中 { return "转录中…" }
                if 整理中 { return "处理中…" }
                if case .失败 = 转录状态 { return "重试转录" }
                if 状态 == .待整理 { return "继续整理" }
                return "开始转录"
            }()
            Button {
                if case .失败 = 转录状态 {
                    开始转录(录音, 从列表: true)
                } else if 状态 == .待整理 {
                    从列表打开(录音)
                } else {
                    开始转录(录音, 从列表: true)
                }
            } label: {
                Text(文案).font(字体(12, .semibold)).padding(.horizontal, 6).padding(.vertical, 7)
                    .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线色).allowsHitTesting(false) }
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($焦点, equals: .转录操作(录音.id))
            .disabled(转录中 || 整理中)
            .accessibilityLabel("\(文案)：\(录音.标题)")
        } else {
            let 已加星 = 录音.已加星 == true
            Button {
                执行录音操作 {
                    try 控制器.切换加星(录音)
                    if 当前范围 == .加星 && 已加星 { 焦点 = .标题 }
                }
            } label: {
                (已加星 ? 界面图标.实心星 : .星形).图像()
                    .foregroundStyle(已加星 ? 待整理色 : 次要色)
                    .frame(width: 30, height: 33)
            }
            .buttonStyle(.plain)
            .focusable()
            .accessibilityLabel("\(已加星 ? "取消加星" : "加星")：\(录音.标题)")
            .accessibilityAddTraits(已加星 ? .isSelected : [])
            .help(已加星 ? "取消加星" : "加星")
        }
    }

    private func 回收确认(_ 录音: 本机录音库.条目) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("移入回收站？")
                    .font(字体(17, .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { 当前弹窗 = nil } label: {
                    Image(systemName: "xmark")
                        .font(字体(13, .semibold))
                        .frame(width: 33, height: 33)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .弹窗键盘按钮 { 当前弹窗 = nil }
                .modifier(设置焦点线())
                .accessibilityLabel("关闭")
            }
            Text("「\(录音.标题)」将从录音库移除，可在回收站恢复。")
                .font(字体(14))
                .fixedSize(horizontal: false, vertical: true)
            if let 回收错误 { 异常提示(回收错误) }
            HStack(spacing: 7) {
                Spacer()
                Button("取消") { 当前弹窗 = nil }
                    .buttonStyle(回收确认按钮样式())
                    .弹窗键盘按钮 { 当前弹窗 = nil }
                    .modifier(设置焦点线(焦点: $回收取消聚焦))
                    .keyboardShortcut(.cancelAction)
                Button("移入回收站", role: .destructive) { 确认移入回收站(录音) }
                    .buttonStyle(回收确认按钮样式(主要: true))
                    .弹窗键盘按钮 { 确认移入回收站(录音) }
                    .modifier(设置焦点线())
            }
            .padding(.top, 14)
        }
        .padding(18)
        .frame(maxWidth: 540, alignment: .leading)
        .background(工作台配色.主区, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(边线色).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.28), radius: 30, y: 12)
        .padding(.horizontal, 14)
        .onExitCommand { 当前弹窗 = nil }
        .task { 回收取消聚焦 = true }
    }

    private struct 回收确认按钮样式: ButtonStyle {
        var 主要 = false

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(主要 ? 工作台配色.强调前景 : 工作台配色.正文)
                .padding(.horizontal, 11)
                .frame(minHeight: 35)
                .background(主要 ? 工作台配色.强调 : 工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(主要 ? .clear : 工作台配色.边线)
                        .allowsHitTesting(false)
                }
                .opacity(configuration.isPressed ? 0.8 : 1)
        }
    }

    private func 确认移入回收站(_ 录音: 本机录音库.条目) {
        do {
            try 控制器.移入回收站([录音.id])
            当前弹窗 = nil
            关闭详情()
        } catch {
            回收错误 = "移入回收站失败 · \(String(describing: error))"
        }
    }

    private func 从列表打开(_ 录音: 本机录音库.条目) {
        返回偏移 = 当前滚动.偏移
        返回焦点 = .录音(录音.id)
        队列已展开 = false
        打开录音(录音)
    }

    private func 打开录音(_ 录音: 本机录音库.条目) {
        继续回听进度 = nil
        选中 = 录音.id
        从转录打开编号 = nil
        详情命中 = nil
    }

    private func 关闭搜索() {
        guard 当前弹窗 == .搜索 else { return }
        当前弹窗 = nil
        恢复弹窗入口焦点(.搜索)
    }

    private func 打开搜索结果(_ 结果: 全局搜索.命中, 关键词: String) {
        guard 控制器.所有录音.contains(where: { $0.编号 == 结果.编号 }) else { return }
        if 详情编号 == nil {
            返回偏移 = 当前滚动.偏移
            返回焦点 = nil
        }
        选中结果 = nil
        继续回听进度 = nil
        选中 = 结果.编号
        从转录打开编号 = nil
        从搜索打开 = true
        队列已展开 = false
        定位序号 += 1
        详情命中 = 搜索定位(命中: 结果, 搜索: 关键词, 序号: 定位序号)
        当前弹窗 = nil
        if 结果.事项 == nil { 焦点 = .返回 }
    }

    private func 关闭详情() {
        if 详情编号 != nil {
            列表位置 = ScrollPosition()
            if 从搜索打开 && 返回焦点 == nil { 搜索入口聚焦 = true }
        }
        选中 = nil
        从转录打开编号 = nil
        继续回听进度 = nil
        选中结果 = nil
        详情命中 = nil
        从搜索打开 = false
        队列已展开 = false
    }

    private func 重置范围() {
        关闭详情()
        重置列表位置()
    }

    private func 重置列表位置() {
        返回焦点 = nil
        返回偏移 = 0
        当前滚动.偏移 = 0
        列表位置 = ScrollPosition()
        列表位置.scrollTo(edge: .top)
    }

    private func 详情下一条(_ 条目: 本机录音库.条目, 列表: [本机录音库.条目], 当前条目编号: Set<UInt32>,
                       待处理详情: Bool) -> 本机录音库.条目? {
        guard !从搜索打开, !当前条目编号.contains(条目.id) else { return nil }
        if 待处理详情 {
            return 控制器.下一条待处理(当前: 条目.id, 按时长: 按时长, 待处理编号: 当前条目编号)
        }
        return 当前范围 == .未转录 || 当前范围 == .待整理 ? 列表.first : nil
    }

    private func 详情(_ 条目: 本机录音库.条目, 标签页: 整理控制器.标签类型?, 下一条: 本机录音库.条目?,
                    待处理队列: [本机录音库.条目]?,
                    窗口宽度: CGFloat, 主区宽度: CGFloat, 边距: CGFloat) -> some View {
        let 只读 = 条目.删除 != nil
        let 正文边距 = min(42, max(16, 窗口宽度 * 0.03))
        return VStack(spacing: 0) {
            栏头(高度: 36, 内距: 正文边距, 底线: false) {
                Button(action: 关闭详情) {
                    Label {
                        Text("返回\(范围名称)")
                    } icon: {
                        界面图标.向左箭头.图像(19)
                    }
                        .font(字体(14))
                        .foregroundStyle(工作台配色.辅助操作)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .focusable()
                .focused($焦点, equals: .返回)
                Spacer(minLength: 4)
                if 只读 {
                    Button("恢复录音") {
                        执行录音操作 {
                            try 控制器.恢复([条目.id])
                            关闭详情()
                        }
                    }
                    .buttonStyle(回收站恢复按钮样式())
                    .disabled(条目.删除 == .清理中)
                } else {
                    if 待处理队列 != nil {
                        let 切换 = { 队列已展开.toggle() }
                        Button(队列已展开 ? "收起队列" : "展开队列", action: 切换)
                            .buttonStyle(备份面板按钮样式())
                            .弹窗键盘按钮(执行: 切换)
                            .focused($焦点, equals: .队列)
                            .弹窗焦点边线(焦点 == .队列)
                    }
                    Button {
                        do { try 控制器.切换加星(条目) }
                        catch { self.错误 = String(describing: error) }
                    } label: {
                        let 已加星 = 条目.已加星 == true
                        (已加星 ? 界面图标.实心星 : .星形).图像()
                            .foregroundStyle(已加星 ? 待整理色 : 正文色)
                            .frame(width: 33, height: 33)
                            .background(已加星 ? 工作台配色.选中 : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(条目.已加星 == true ? "取消加星" : "加星")
                    .help(条目.已加星 == true ? "取消加星" : "加星")
                    Button {
                        回收错误 = nil
                        当前弹窗 = .确认回收(条目.id)
                    } label: {
                        界面图标.回收站.图像()
                            .foregroundStyle(工作台配色.错误)
                            .frame(width: 30, height: 33)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("移入回收站")
                    .help("移入回收站")
                    .focusable()
                    .focused($焦点, equals: .移入回收站)
                }
            }
            .padding(.top, 21)
            .padding(.bottom, 只读 ? 16 : 14)
            if let 错误 {
                异常提示(错误) {
                    Button("关闭") { self.错误 = nil }
                }
                .padding(.horizontal, 边距)
            }
            let 定位 = 详情命中.flatMap { $0.命中.编号 == 条目.编号 ? $0 : nil }
            let 详情时长 = 回听时间(条目.时长, 总时长: 条目.时长)
            let 录制日期 = 条目.录制时间.map { 日期 in
                日期.formatted(.verbatim(
                    "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                    locale: Locale(identifier: "en_US_POSIX"), timeZone: 录音匣控制器.录音列表时区,
                    calendar: Calendar(identifier: .gregorian)
                ))
            } ?? "日期未知"
            let 队列 = 队列已展开 ? 待处理队列?.map { 录音 in
                录音整理队列.条目(录音: 录音, 说明: 队列行说明(录音.id))
            } : nil
            录音回听(
                标题: 条目.标题,
                保存标题: { try 控制器.保存标题($0, 编号: 条目.编号) },
                只读: 只读,
                录音时长: 条目.时长,
                窗口宽度: 窗口宽度,
                内容宽度: 主区宽度 - 2 * 正文边距,
                边距: 正文边距,
                处理下一条: 下一条.map { 下一条 in
                    {
                        guard 待处理队列 == nil || 主状态(条目) == .已整理 else { return }
                        打开录音(下一条)
                    }
                },
                来自待处理: 待处理队列 != nil, 队列: 队列, 打开队列录音: 打开录音,
                录制信息: "\(录制日期)   \(详情时长)",
                录音状态: 只读 ? "已删除" : 主状态(条目).rawValue,
                文件: 控制器.回听文件(编号: 条目.编号),
                标记: 条目.标记,
                次要色: 次要色,
                边线色: 边线色,
                编号: 条目.编号, 转录: 转录, 整理: 整理, 搜索: 定位?.搜索 ?? "",
                初始整理页: (当前范围 == .待整理 || 当前范围 == .待处理) && 转录.文字稿列表[条目.编号]?.有文字 == true
                    ? 待整理项(条目.编号).first : nil,
                初始文字稿: 从转录打开编号 == 条目.编号
                    || (待处理队列 != nil && 转录.文字稿列表[条目.编号]?.有文字 != true),
                正在配置转录: 转录设置来源?.编号 == 条目.编号 && 转录设置来源?.从列表 == false,
                转录操作: { 开始转录(条目, 从列表: false) },
                标签页: 标签页, 标签定位: 标签定位, 打开标签: 打开标签,
                编辑标签键: 编辑标签键, 编辑标签: 显示标签选择器,
                标签入口已消失: { 范围标题聚焦 = true },
                命中帧: 定位?.命中.帧, 命中页: 定位?.命中.页面, 命中事项: 定位?.命中.事项,
                搜索定位序号: 定位?.序号,
                备份: 备份, 库版本: 备份.库版本, 位置记录: 回听记录, 录音匣控制: 控制器,
                继续回听: 继续回听进度, 显示回听错误: { 错误 = $0 },
                打开摘要图: { 图块, 恢复焦点 in
                    guard 当前弹窗 == nil, !备份.恢复锁定 else { return }
                    恢复摘要图入口 = 恢复焦点
                    当前弹窗 = .摘要图(图块)
                }
            )
            .id([Int(条目.编号), 备份.库版本, 条目.删除 == nil ? 0 : 1])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct 回收站恢复按钮样式: ButtonStyle {
        @Environment(\.isEnabled) private var 可用
        @State private var 悬停 = false

        func makeBody(configuration: Configuration) -> some View {
            let 边框 = RoundedRectangle(cornerRadius: 8)
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(工作台配色.正文)
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(悬停 || configuration.isPressed ? 工作台配色.选中 : 工作台配色.控件, in: 边框)
                .overlay { 边框.strokeBorder(工作台配色.边线).allowsHitTesting(false) }
                .opacity(可用 ? 1 : 0.5)
                .onHover { 悬停 = $0 }
        }
    }

    private func 栏头<内容: View>(高度: CGFloat = 50, 内距: CGFloat = 13, 底线: Bool = true,
                               @ViewBuilder _ 内容: () -> 内容) -> some View {
        HStack(spacing: 9, content: 内容)
            .padding(.horizontal, 内距)
            .frame(height: 高度)
            .overlay(alignment: .bottom) { if 底线 { 横线 } }
    }

    private var 横线: some View { 边线色.frame(height: 1).allowsHitTesting(false) }
    private var 竖线: some View { 边线色.frame(width: 1).allowsHitTesting(false) }

    private func 字体(_ 大小: CGFloat, _ 字重: Font.Weight = .regular) -> Font {
        .system(size: 大小, weight: 字重)
    }

    private func 时长(_ 录音: 本机录音库.条目) -> String {
        回听时间(录音.时长, 总时长: 录音.时长)
    }

}
