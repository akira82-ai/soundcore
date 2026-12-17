import SoundcoreKit
import SwiftUI

struct 录音匣: View {
    private enum 范围: String {
        case 全部 = "录音匣"
        case 未转录, 待整理, 已整理, 已删除, 加星
    }

    let 控制器: 录音匣控制器
    let 设备: 设备控制器
    let 转录: 转录控制器
    let 整理: 整理控制器
    @State private var 刚完成: 本机录音库.条目?
    @State private var 当前范围: 范围 = .全部
    @State private var 显示全部标签 = false
    @State private var 当前标签: String?
    @State private var 标签筛选: 整理控制器.类型?
    @State private var 标签定位 = 0
    @State private var 选中结果: 整理控制器.键?
    @State private var 展开 = true
    @State private var 搜索输入 = ""
    @State private var 搜索 = ""
    @State private var 正在搜索 = false
    @State private var 查询任务: Task<Void, Never>?
    @State private var 等待任务: Task<Void, Never>?
    @State private var 段落命中: [UInt32: 转录控制器.段落] = [:]
    @State private var 详情命中: 搜索定位?
    @State private var 定位序号 = 0
    @State private var 选中: UInt32?
    @State private var 收起日期: Set<Date?> = []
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

    private let 正文色 = Color(red: 32 / 255, green: 39 / 255, blue: 53 / 255)
    private let 次要色 = Color(red: 89 / 255, green: 103 / 255, blue: 122 / 255)
    private let 边线色 = Color(red: 224 / 255, green: 229 / 255, blue: 237 / 255)
    private let 侧栏底色 = Color(red: 242 / 255, green: 245 / 255, blue: 250 / 255)
    private let 选中行色 = Color(red: 232 / 255, green: 241 / 255, blue: 1)
    private let 蓝色 = Color(red: 24 / 255, green: 90 / 255, blue: 202 / 255)

    var body: some View {
        let 录音状态 = 控制器.所有录音.reduce(into: [UInt32: 范围]()) {
            $0[$1.编号] = 主状态($1)
        }
        let 状态计数 = Dictionary(grouping: 录音状态.values, by: { $0 }).mapValues(\.count)
        let 可见录音编号 = Set(录音状态.keys.filter { 录音状态[$0] != .已删除 })
        let 标签计数 = 整理.标签关联计数(录音编号: 可见录音编号)
        let 标签目录 = 整理.标签目录
        let 分组 = 控制器.分组(搜索: 搜索, 仅加星: 当前范围 == .加星, 已删除: 当前范围 == .已删除, 包含: {
            当前范围 == .全部 || 当前范围 == .加星 || 当前范围 == .已删除 || 录音状态[$0.编号] == 当前范围
        }, 补充匹配: { 录音 in
            if 当前标签 == nil { return 命中(录音) != nil }
            return 整理控制器.类型.allCases.contains { 标签搜索匹配(录音, 类型: $0) }
        })
        let 列表 = 分组.flatMap(\.录音)
        let 标签结果 = 当前标签.map { 标签 in
            列表.flatMap { 录音 in
                整理控制器.类型.allCases.compactMap { 类型 -> 整理控制器.键? in
                    let 键 = 整理控制器.键(录音.编号, 类型)
                    return (标签筛选 == nil || 标签筛选 == 类型) && 整理.标签(键).contains { 整理.标签标识($0) == 整理.标签标识(标签) } && 标签搜索匹配(录音, 类型: 类型) ? 键 : nil
                }
            }
        }
        let 当前可选 = Set(标签结果?.map(\.编号) ?? 列表.map(\.编号))
        let 当前结果 = 选中结果.flatMap { 标签结果?.contains($0) == true ? $0 : nil }
            ?? (搜索.isEmpty ? 标签结果?.first : nil)
        let 已完成条目 = 刚完成.flatMap { 完成 in 控制器.所有录音.first { $0.编号 == 完成.编号 } }
        let 条目 = 当前标签 == nil ? (已完成条目 ?? 当前录音(列表))
            : 控制器.所有录音.first { $0.编号 == 当前结果?.编号 }

        GeometryReader { 几何 in
            let 窄窗 = 几何.size.width <= 820
            let 左栏宽度: CGFloat = 窄窗 ? 117 : 174
            let 列表宽度: CGFloat = 窄窗 ? 215 : 290
            let 边距 = min(36, max(15, 几何.size.width * 0.03))
            VStack(spacing: 0) {
                顶栏(窄窗: 窄窗)
                HStack(spacing: 0) {
                    左栏(窄窗: 窄窗, 状态计数: 状态计数, 标签目录: 标签目录, 标签计数: 标签计数).frame(width: 左栏宽度 - 1)
                    竖线
                    VStack(spacing: 0) {
                        栏头 {
                            Text(当前标签 ?? 当前范围.rawValue).font(字体(16, .semibold))
                            Spacer()
                            Button {
                                withAnimation(减少动态效果 ? nil : .easeInOut(duration: 0.18)) {
                                    if 多选中 { 清空勾选() } else { 多选中 = true }
                                }
                            } label: {
                                if 多选中 {
                                    Text("退出")
                                } else {
                                    列表选择图标()
                                        .fill(.foreground, style: FillStyle(eoFill: true))
                                        .frame(width: 16, height: 16)
                                }
                            }
                            .font(字体(12))
                            .accessibilityLabel(多选中 ? "退出选择模式" : "选择录音")
                            .help(多选中 ? "退出选择模式" : "选择录音")
                        }
                        if 当前标签 != nil { 标签筛选栏 }
                        if 多选中 {
                            批量栏(当前可选)
                                .transition(.offset(y: -5).combined(with: .opacity))
                        }
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                if let 标签结果 {
                                    if 多选中 {
                                        ForEach(列表.filter { 当前可选.contains($0.编号) }) { 录音 in
                                            录音行(录音, 已选: false)
                                        }
                                    } else {
                                        ForEach(标签结果, id: \.self) { 键 in
                                            if let 录音 = 列表.first(where: { $0.编号 == 键.编号 }) {
                                                标签结果行(录音, 键: 键, 已选: 当前结果 == 键)
                                            }
                                        }
                                    }
                                } else {
                                    ForEach(分组, id: \.日期) { 组 in
                                        日期栏(组.日期, 编号: Set(组.录音.map(\.编号)))
                                        if !收起日期.contains(组.日期) {
                                            ForEach(组.录音) { 录音 in
                                                录音行(录音, 已选: 条目?.id == 录音.id)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                        }
                        .overlay {
                            if (标签结果?.count ?? 列表.count) == 0 {
                                Text(当前标签 != nil ? "没有匹配的内容" : !搜索.isEmpty ? "没有匹配的录音或文字稿" : 当前范围 == .待整理 ? "没有待整理的录音" : "没有录音")
                                    .foregroundStyle(次要色)
                            }
                        }
                    }
                    .frame(width: 列表宽度 - 1)
                    竖线
                    详情(条目, 标签页: 当前结果?.类型, 有下一条: !列表.isEmpty, 边距: 边距,
                       窄详情: 几何.size.width - 左栏宽度 - 列表宽度 - 2 * 边距 <= 330)
                }
            }
            .disabled(显示全部标签)
            .accessibilityHidden(显示全部标签)
            .overlay {
                if 显示全部标签 {
                    ZStack {
                        Color(red: 29 / 255, green: 53 / 255, blue: 86 / 255).opacity(0.17)
                            .ignoresSafeArea()
                            .onTapGesture { }
                            .accessibilityHidden(true)
                        全部录音标签(整理: 整理, 标签: 标签目录, 计数: 标签计数,
                                 列表高度: min(288, max(36, 几何.size.height - 176)),
                                 关闭: { 显示全部标签 = false },
                                 查看: { 名称 in 显示全部标签 = false; 打开标签(名称) },
                                 删除完成: { 名称 in
                            if let 当前标签, 名称.contains(当前标签) {
                                self.当前标签 = nil
                                当前范围 = .全部
                                重置范围搜索()
                            }
                        })
                    }
                }
            }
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
        .onChange(of: 列表.map(\.编号)) { 旧列表, 新列表 in
            guard 搜索.isEmpty, (当前范围 == .未转录 || 当前范围 == .待整理), 刚完成 == nil,
                  let 编号 = 选中 ?? 旧列表.first,
                  !新列表.contains(编号), 转录.文字稿列表[编号] != nil else { return }
            刚完成 = 控制器.所有录音.first { $0.编号 == 编号 }
        }
        .onChange(of: 转录.文字稿列表) {
            if !搜索.isEmpty, 查询任务 == nil { 查询(搜索, 更新关键词: false) }
        }
        .onDisappear { 停止搜索() }
        .background(.white)
        .foregroundStyle(正文色)
        .font(字体(14))
        .tint(蓝色)
        .environment(\.colorScheme, .light)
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
            刚完成 = nil
            详情命中 = nil
            选中结果 = nil
            选中 = nil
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
        .background(Color(red: 241 / 255, green: 245 / 255, blue: 251 / 255), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(边线色))
        .padding(.horizontal, 8)
        .padding(.top, 6)
    }

    private func 待整理项(_ 编号: UInt32) -> [整理控制器.类型] {
        整理.待整理(编号, 转录.文字稿列表[编号])
    }

    private func 顶栏(窄窗: Bool) -> some View {
        HStack(spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Soundcore")
                    .font(.system(size: 20, weight: .bold))
                if let 版本号 = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(verbatim: "v\(版本号)")
                        .font(.system(size: 11))
                        .foregroundStyle(次要色)
                        .accessibilityLabel("版本 \(版本号)")
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Text("⌕").accessibilityHidden(true)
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
            .frame(width: 窄窗 ? 320 : 365, height: 38)
            .background(Color(red: 237 / 255, green: 242 / 255, blue: 249 / 255),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(边线色)
                    .allowsHitTesting(false)
            }
            Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .frame(height: 63)
        .background(Color(red: 248 / 255, green: 250 / 255, blue: 253 / 255))
        .overlay(alignment: .bottom) { 横线 }
    }

    private func 左栏(窄窗: Bool, 状态计数: [范围: Int], 标签目录: [String], 标签计数: [String: Int]) -> some View {
        let 排序 = 标签目录.filter { 标签计数[整理.标签标识($0)] != nil }
            + 标签目录.filter { 标签计数[整理.标签标识($0)] == nil }
        var 可见标签 = Array(排序.prefix(6))
        if let 当前标签, 排序.contains(当前标签), !可见标签.contains(当前标签) {
            可见标签[可见标签.count - 1] = 当前标签
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text("录音")
                .font(字体(14, .semibold))
                .foregroundStyle(次要色)
                .padding(.leading, 9)
                .padding(.top, 11)
            范围按钮(.全部, 图标: "▤", 窄窗: 窄窗)
            if 展开 {
                ForEach([范围.未转录, .待整理, .已整理, .已删除], id: \.self) { 状态 in
                    范围按钮(状态, 图标: 状态 == .未转录 ? "≡" : 状态 == .待整理 ? "◫" : 状态 == .已整理 ? "✓" : "⌫",
                         缩进: 18, 窄窗: 窄窗, 数量: 状态 == .已删除 ? 控制器.回收站.count : 状态计数[状态, default: 0])
                }
            }
            范围按钮(.加星, 图标: "☆")
            Text("标签").font(字体(14, .semibold)).foregroundStyle(次要色)
                .padding(.leading, 9).padding(.top, 11)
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
                        显示全部标签 = true
                    } label: {
                        Text("查看全部").padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .font(字体(12))
            }
            录音豆状态卡(设备: 设备)
                .padding(.bottom, 9)
        }
        .padding(.horizontal, 9)
        .padding(.top, 18)
        .background(侧栏底色)
    }

    private func 范围按钮(_ 范围: 范围, 图标: String, 缩进: CGFloat = 10, 窄窗: Bool = false, 数量: Int? = nil) -> some View {
        Button {
            if 范围 == .全部 && 当前范围 == .全部 && 当前标签 == nil { 展开.toggle() }
            else {
                当前标签 = nil
                当前范围 = 范围
                重置范围搜索()
            }
        } label: {
            HStack(spacing: 窄窗 ? 3 : 8) {
                Text(图标).accessibilityHidden(true)
                Text(范围.rawValue).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                if let 数量 {
                    Text(数量, format: .number).font(字体(12)).monospacedDigit().fixedSize()
                }
                if 范围 == .全部 {
                    Text(控制器.总数, format: .number)
                        .font(字体(12)).monospacedDigit().fixedSize()
                    Text(展开 ? "▾" : "▸").fixedSize().accessibilityHidden(true)
                }
            }
            .padding(.leading, 窄窗 ? 缩进 - 6 : 缩进)
            .padding(.trailing, 窄窗 ? 4 : 7)
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(字体(12, 范围 == .全部 ? .semibold : .regular))
        .foregroundStyle(当前标签 == nil && 当前范围 == 范围 ? Color(red: 20 / 255, green: 76 / 255, blue: 170 / 255) : 正文色)
        .background(当前标签 == nil && 当前范围 == 范围 ? Color(red: 223 / 255, green: 234 / 255, blue: 1) : .clear,
                    in: RoundedRectangle(cornerRadius: 7))
        .accessibilityAddTraits(当前标签 == nil && 当前范围 == 范围 ? .isSelected : [])
    }

    private func 打开标签(_ 标签: String) {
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
            标签筛选按钮(.待办, 标题: "待办")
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

    private func 标签结果行(_ 录音: 本机录音库.条目, 键: 整理控制器.键, 已选: Bool) -> some View {
        let 结果 = 整理.结果列表[录音.编号]
        let 预览 = 键.类型 == .摘要 ? 结果?.摘要 : "\(结果?.待办列表?.count ?? 0) 项待办"
        return Button { 选中结果 = 键; 标签定位 += 1 } label: {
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
                    Text(键.类型.rawValue).padding(.horizontal, 4)
                        .background(侧栏底色, in: RoundedRectangle(cornerRadius: 4))
                    Text(预览 ?? "").lineLimit(1)
                }
                .font(字体(12)).foregroundStyle(次要色)
            }
            .padding(8).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(已选 ? 选中行色 : .white, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityAddTraits(已选 ? .isSelected : [])
    }

    private func 日期栏(_ 日期: Date?, 编号: Set<UInt32>) -> some View {
        HStack(spacing: 6) {
            Button {
                if 收起日期.contains(日期) { 收起日期.remove(日期) }
                else { 收起日期.insert(日期) }
            } label: {
                HStack(spacing: 6) {
                    Text(收起日期.contains(日期) ? "▸" : "▾")
                    if !多选中 { Text(日期标题(日期)) }
                }
                .frame(minHeight: 27)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(收起日期.contains(日期) ? "展开" : "折叠")\(日期标题(日期))")
            if 多选中 {
                复选框(日期标题(日期), 编号: 编号, 显示标题: true)
                    .transition(.opacity)
            }
            Spacer()
            Text(编号.count, format: .number).monospacedDigit()
        }
        .padding(.horizontal, 8)
        .font(字体(12))
        .foregroundStyle(次要色)
        .padding(.top, 6)
    }

    private func 录音行(_ 录音: 本机录音库.条目, 已选: Bool) -> some View {
        let 高亮行 = 多选中 ? 勾选.contains(录音.id) : 已选
        return Button {
            if 多选中 { 切换勾选([录音.id]); return }
            刚完成 = nil
            选中 = 录音.id
            定位序号 += 1
            详情命中 = 命中(录音).map {
                搜索定位(编号: 录音.id, 搜索: 搜索, 帧: $0.开始帧, 序号: 定位序号)
            }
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
                    if let 时间 = 录音.录制时间 {
                        Text(时间.formatted(.dateTime.hour().minute()))
                            .font(字体(12)).foregroundStyle(次要色)
                    }
                }
                if let 段 = 命中(录音), let 稿 = 转录.文字稿列表[录音.编号] {
                    let 秒 = Int(Double(段.开始帧) / 稿.采样率)
                    Text("\(秒 / 60):\(String(format: "%02d", 秒 % 60)) · ") +
                        Text(高亮(段.文字 ?? "", 搜索: 搜索))
                } else if 当前范围 == .待整理 {
                    Text(待整理项(录音.编号).map { 类型 in
                        let 键 = 整理控制器.键(录音.编号, 类型)
                        return 整理.已有(键) ? "\(类型.rawValue)待更新" : (类型 == .摘要 ? "缺摘要" : "待提取待办")
                    }.joined(separator: " · ")).font(字体(12)).foregroundStyle(次要色).lineLimit(1)
                } else {
                    Text("录音豆 · \(时长(录音))").font(字体(12)).foregroundStyle(次要色).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(高亮行 ? 选中行色 : .white, in: RoundedRectangle(cornerRadius: 7))
        .overlay(alignment: .bottom) {
            if !高亮行 { 横线.opacity(0.55) }
        }
        .padding(.vertical, 2)
        .accessibilityAddTraits(高亮行 ? .isSelected : [])
    }

    private func 命中(_ 录音: 本机录音库.条目) -> 转录控制器.段落? {
        段落命中[录音.编号]
    }

    private func 当前录音(_ 列表: [本机录音库.条目]) -> 本机录音库.条目? {
        let 可保留 = 当前范围 == .已删除 ? 控制器.回收站 : 控制器.所有录音
        return 可保留.first { $0.编号 == 选中 } ?? (搜索.isEmpty ? 列表.first : nil)
    }

    private func 保留当前详情() {
        if 当前标签 != nil {
            if 选中结果 == nil {
                let 标签 = 当前标签
                let 筛选 = 标签筛选
                选中结果 = 控制器.分组(搜索: "", 仅加星: false).flatMap(\.录音).lazy.compactMap { 录音 in
                    整理控制器.类型.allCases.first { 类型 in
                        (筛选 == nil || 筛选 == 类型) && 整理.标签(.init(录音.编号, 类型)).contains { 整理.标签标识($0) == 标签.map(整理.标签标识) }
                    }.map { 整理控制器.键(录音.编号, $0) }
                }.first
            }
        } else if 选中 == nil {
            选中 = (刚完成 ?? 控制器.分组(搜索: "", 仅加星: 当前范围 == .加星, 已删除: 当前范围 == .已删除, 包含: {
                switch 当前范围 {
                case .未转录, .待整理, .已整理: 主状态($0) == 当前范围
                default: true
                }
            }).first?.录音.first)?.编号
        }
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
        保留当前详情()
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
            if 搜索 != 关键词 { 清空勾选() }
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
        if !搜索.isEmpty { 清空勾选() }
        搜索 = ""
        段落命中 = [:]
    }

    private func 重置范围搜索() {
        清空勾选()
        刚完成 = nil
        选中 = nil
        详情命中 = nil
        搜索输入 = ""
        清空结果()
    }

    private func 详情(_ 条目: 本机录音库.条目?, 标签页: 整理控制器.类型?, 有下一条: Bool,
                    边距: CGFloat, 窄详情: Bool) -> some View {
        VStack(spacing: 0) {
            栏头(高度: 55) {
                if let 条目, 条目.删除 != nil {
                    Button("恢复") { 执行录音操作 { try 控制器.恢复([条目.id]) } }
                        .disabled(条目.删除 == .清理中)
                    Button("彻底删除") { 待彻底删除 = [条目.id] }
                } else if let 条目 {
                    Button("删除录音") { 执行录音操作 { try 控制器.移入回收站([条目.id]) } }
                    Button {
                        do { try 控制器.切换加星(条目) }
                        catch { self.错误 = String(describing: error) }
                    } label: {
                        Text(条目.已加星 == true ? "★ 已加星" : "☆ 加星")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(条目.已加星 == true ? 蓝色 : 正文色)
                    .accessibilityLabel(条目.已加星 == true ? "取消加星" : "加星")
                }
                Spacer()
            }
            if let 错误 {
                异常提示(错误) {
                    Button("关闭") { self.错误 = nil }
                }
                .padding(.horizontal, 边距)
            }
            if let 条目, 条目.删除 != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text(条目.标题).font(字体(24, .semibold))
                    Text("\(条目.录制时间?.formatted() ?? "日期未知") · \(时长(条目))").foregroundStyle(次要色)
                }
                .padding(边距)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if let 条目 {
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
                        初始整理页: 标签页 ?? (当前范围 == .待整理 ? 待整理项(条目.编号).first : nil),
                        标签页: 标签页, 标签定位: 标签定位, 打开标签: 打开标签,
                        命中帧: 定位?.帧, 搜索定位序号: 定位?.序号
                    )
                    .id(条目.编号)
                    if 刚完成 != nil && 有下一条 {
                        Button("处理下一条 →") { 刚完成 = nil; 选中 = nil; 详情命中 = nil }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 边距)
                .padding(.vertical, 22)
            } else {
                Text("选择一条录音").foregroundStyle(次要色)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .custom("PingFang SC", fixedSize: 大小).weight(字重)
    }

    private func 时长(_ 录音: 本机录音库.条目) -> String {
        Duration.seconds(录音.时长).formatted(.time(pattern: .minuteSecond))
    }

    private func 日期标题(_ 日期: Date?) -> String {
        guard let 日期 else { return "日期未知" }
        if Calendar.current.isDateInToday(日期) { return "今天" }
        if Calendar.current.isDateInYesterday(日期) { return "昨天" }
        return 日期.formatted(date: .abbreviated, time: .omitted)
    }
}


/// ListOutlined 的 24 × 24 坐标，使用奇偶填充挖空两个圆环。
private struct 列表选择图标: Shape {
    func path(in rect: CGRect) -> Path {
        var 图形 = Path()
        for y: CGFloat in [2, 14] {
            图形.addEllipse(in: CGRect(x: 1, y: y, width: 8, height: 8))
            图形.addEllipse(in: CGRect(x: 3, y: y + 2, width: 4, height: 4))
        }
        for y: CGFloat in [5, 17] {
            图形.addRoundedRect(in: CGRect(x: 11, y: y, width: 12, height: 2), cornerSize: CGSize(width: 1, height: 1))
        }
        let 缩放 = CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24)
        return 图形.applying(缩放.concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}
