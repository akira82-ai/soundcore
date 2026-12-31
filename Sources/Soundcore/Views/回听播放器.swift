import SoundcoreKit
import SwiftUI

struct 回听播放器: View {
    private enum 波形状态 {
        case 未读取, 读取中, 已读取([Float]), 失败
    }

    private static let 波形底色 = Color(red: 32 / 255, green: 37 / 255, blue: 58 / 255)
    private static let 波形网格色 = Color(red: 105 / 255, green: 115 / 255, blue: 146 / 255).opacity(41 / 255)
    private static let 波柱亮色 = Color(red: 140 / 255, green: 158 / 255, blue: 233 / 255)
    private static let 波柱暗色 = Color(red: 113 / 255, green: 133 / 255, blue: 205 / 255)
    private static let 已播放遮罩色 = Color(red: 179 / 255, green: 197 / 255, blue: 251 / 255).opacity(40 / 255)
    private static let 波形播放头色 = Color(red: 220 / 255, green: 244 / 255, blue: 170 / 255)
    private static let 旗形尺寸: CGFloat = 13
    // Lucide flag.svg 的旗杆位于 24 单位画布的 x=4。
    private static let 旗杆距图标左侧 = 旗形尺寸 * 4 / 24

    let 回听: 回听控制器
    let 标题: String
    let 窗口宽度: CGFloat
    let 文件: URL
    let 标记: [TimeInterval]
    let 边距: CGFloat
    let 提交定位: (TimeInterval) -> Void
    let 可定位文字稿: Bool
    let 定位文字稿: () -> Void

    @State private var 波形展开 = false
    @State private var 波形: 波形状态 = .未读取
    @GestureState private var 拖动预览: TimeInterval?

    private let 轨道留白: CGFloat = 8
    private var 时长: TimeInterval { 回听.时长 }
    private var 显示位置: TimeInterval { 拖动预览 ?? 回听.位置 }
    private var 播放比例: Double { 时长 > 0 ? 显示位置 / 时长 : 0 }

    var body: some View {
        VStack(spacing: 0) {
            if let 错误 = 回听.错误 {
                异常提示(错误).padding(.horizontal, 边距).padding(.top, 10)
            }
            if 波形展开 && 回听.已就绪 {
                波形面板.task { await 读取波形() }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    播放按钮
                    if 窗口宽度 > 640 {
                        Text(标题)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: 150, alignment: .leading)
                    }
                    进度与标记.frame(minWidth: 120)
                    时间显示
                    文字稿按钮
                    波形按钮
                }
                .frame(minHeight: 48)
                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 10) {
                        播放按钮
                        进度与标记
                    }
                    HStack(spacing: 10) {
                        时间显示
                        文字稿按钮
                        波形按钮
                    }
                }
            }
            .disabled(!回听.已就绪)
            .opacity(回听.已就绪 ? 1 : 0.5)
            .padding(.horizontal, 边距)
            .padding(.vertical, 10)
            .overlay(alignment: .top) {
                if 波形展开 && 回听.已就绪 {
                    工作台配色.边线.frame(height: 1).allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(工作台配色.导航)
        .overlay(alignment: .top) { 工作台配色.边线.frame(height: 1).allowsHitTesting(false) }
    }

    private var 播放按钮: some View {
        Button {
            回听.切换播放()
        } label: {
            (回听.正在播放 ? 界面图标.暂停 : .播放).图像(17)
                .foregroundStyle(工作台配色.强调前景)
                .frame(width: 38, height: 38)
                .background(工作台配色.强调, in: Circle())
        }
        .buttonStyle(.plain)
        .help(回听.正在播放 ? "暂停" : "播放")
        .accessibilityLabel(回听.正在播放 ? "暂停" : "播放")
    }

    private var 文字稿按钮: some View {
        Button(action: 定位文字稿) {
            界面图标.待整理.图像(16)
                .frame(width: 30, height: 28)
                .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(工作台配色.边线) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("在文字稿中定位")
        .help("在文字稿中定位")
        .disabled(!可定位文字稿)
        .opacity(可定位文字稿 || !回听.已就绪 ? 1 : 0.5)
    }

    private var 波形按钮: some View {
        Button {
            波形展开.toggle()
        } label: {
            Text(波形展开 ? "收起波形" : "展开波形")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 窗口宽度 <= 640 ? 5 : 11)
                .frame(minHeight: 34)
                .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(工作台配色.边线) }
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private var 波形面板: some View {
        VStack(spacing: 5) {
            switch 波形 {
            case .未读取, .读取中:
                Text("正在加载波形…").frame(maxWidth: .infinity, minHeight: 72)
            case .失败:
                Text("无法读取波形").frame(maxWidth: .infinity, minHeight: 72)
            case let .已读取(峰值):
                定位区域("波形播放位置", 高度: 72) { 宽度 in
                    Canvas { 上下文, 大小 in
                        let 步长 = 宽度 / Double(峰值.count)
                        let 柱宽 = max(1, 步长 * 0.62)
                        var 网格 = Path()
                        for 索引 in 1..<10 {
                            let x = 轨道留白 + 宽度 * Double(索引) / 10
                            网格.move(to: CGPoint(x: x, y: 0))
                            网格.addLine(to: CGPoint(x: x, y: 大小.height))
                        }
                        上下文.stroke(网格, with: .color(Self.波形网格色), lineWidth: 1)
                        for (索引, 振幅) in 峰值.enumerated() {
                            let 高度 = max(1, Double(振幅) * (大小.height - 10))
                            let 中心 = 轨道留白 + (Double(索引) + 0.5) * 步长
                            let 区域 = CGRect(x: 中心 - 柱宽 / 2, y: (大小.height - 高度) / 2,
                                            width: 柱宽, height: 高度)
                            let 波柱色 = 索引.isMultiple(of: 3) ? Self.波柱暗色 : Self.波柱亮色
                            上下文.fill(Path(roundedRect: 区域, cornerRadius: 柱宽 / 2), with: .color(波柱色))
                        }
                        if 播放比例 > 0 {
                            let 已播放 = CGRect(x: 0, y: 0, width: 轨道留白 + 宽度 * 播放比例, height: 大小.height)
                            上下文.fill(Path(已播放), with: .color(Self.已播放遮罩色))
                        }
                    }
                    Rectangle()
                        .fill(Self.波形播放头色)
                        .frame(width: 2)
                        .offset(x: 轨道留白 + 宽度 * 播放比例 - 1)
                }
                .background(Self.波形底色)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(工作台配色.边线).allowsHitTesting(false) }
                HStack {
                    ForEach(0...4, id: \.self) { 索引 in
                        if 索引 > 0 { Spacer(minLength: 4) }
                        Text(时间(Double(索引) * 时长 / 4))
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .frame(height: 15)
                .accessibilityHidden(true)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(工作台配色.次要文字)
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 7)
    }

    private func 读取波形() async {
        if case .已读取 = 波形 { return }
        波形 = .读取中
        do {
            let 峰值 = try await 录音波形.读取峰值(文件)
            try Task.checkCancellation()
            波形 = .已读取(峰值)
        } catch {
            if !Task.isCancelled { 波形 = .失败 }
        }
    }

    private var 进度与标记: some View {
        VStack(spacing: 0) {
            定位区域("回听位置", 高度: 16) { 宽度 in
                Capsule().fill(工作台配色.边线)
                    .frame(width: 宽度, height: 5).offset(x: 轨道留白)
                Capsule().fill(工作台配色.强调)
                    .frame(width: 宽度 * 播放比例, height: 5).offset(x: 轨道留白)
                Circle().fill(工作台配色.强调)
                    .frame(width: 12, height: 12).offset(x: 轨道留白 - 6 + 宽度 * 播放比例)
            }
            let 有效标记 = 标记.indices.filter { 标记[$0].isFinite && (0...时长).contains(标记[$0]) }
                .sorted { 标记[$0] < 标记[$1] }
            if 回听.已就绪 && !有效标记.isEmpty {
                GeometryReader { 几何 in
                    let 宽度 = 轨道宽度(几何.size.width)
                    let 位置 = 有效标记.map { 轨道留白 + 宽度 * (标记[$0] / 时长) }
                    ForEach(有效标记.indices, id: \.self) { 顺序 in
                        let 索引 = 有效标记[顺序]
                        let 秒数 = 标记[索引]
                        let 已选 = 回听.位置 == 秒数
                        let 旗杆 = 位置[顺序]
                        // 相邻旗点的点击区以两杆中点为界，避免后绘制的旗点截获点击。
                        let 左半宽 = 顺序 > 0 ? min(8, (旗杆 - 位置[顺序 - 1]) / 2) : 8
                        let 右半宽 = 顺序 + 1 < 位置.count ? min(8, (位置[顺序 + 1] - 旗杆) / 2) : 8
                        Button {
                            回听.定位标记(秒数)
                        } label: {
                            Color.clear.frame(width: 左半宽 + 右半宽, height: 18)
                                .overlay(alignment: .leading) {
                                    界面图标.旗形.图像(Self.旗形尺寸)
                                        .foregroundStyle(已选 ? 工作台配色.强调 : 工作台配色.次要文字)
                                        .offset(x: 左半宽 - Self.旗杆距图标左侧)
                                        .allowsHitTesting(false)
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(时间(秒数))
                        .accessibilityLabel("重点标记 \(索引 + 1)，\(时间(秒数))")
                        .accessibilityAddTraits(已选 ? .isSelected : [])
                        .position(x: 旗杆 + (右半宽 - 左半宽) / 2, y: 9)
                    }
                }
                .frame(height: 18)
            }
        }
    }

    private func 轨道宽度(_ 宽度: CGFloat) -> CGFloat { max(1, 宽度 - 2 * 轨道留白) }

    private func 定位区域<内容: View>(_ 名称: String, 高度: CGFloat,
                                    @ViewBuilder 内容构建: @escaping (CGFloat) -> 内容) -> some View {
        GeometryReader { 几何 in
            let 宽度 = 轨道宽度(几何.size.width)
            ZStack(alignment: .leading) { 内容构建(宽度) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($拖动预览) { 拖动, 预览, _ in
                        预览 = min(1, max(0, (拖动.location.x - 轨道留白) / 宽度)) * 时长
                    }
                    .onEnded { 拖动 in
                        提交定位((拖动.location.x - 轨道留白) / 宽度 * 时长)
                    })
        }
        .frame(height: 高度)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { 回听.位置 }, set: { 提交定位($0) }), in: 0...(时长 > 0 ? 时长 : 1)) {
                Text(名称)
            }
            .accessibilityValue(时间(回听.位置))
        }
    }

    private var 时间显示: some View {
        let 总时长 = 时间(时长)
        return ZStack(alignment: .trailing) {
            Text("\(总时长) / \(总时长)").hidden().accessibilityHidden(true)
            Text("\(时间(显示位置)) / \(总时长)")
        }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(工作台配色.次要文字)
            .fixedSize()
    }

    private func 时间(_ 秒数: TimeInterval) -> String { 回听时间(秒数, 总时长: 秒数) }
}

func 回听时间(_ 秒数: TimeInterval, 总时长: TimeInterval) -> String {
    let 秒 = Int(秒数)
    if 总时长 >= 3600 {
        return String(format: "%d:%02d:%02d", 秒 / 3600, 秒 / 60 % 60, 秒 % 60)
    }
    return String(format: "%02d:%02d", 秒 / 60, 秒 % 60)
}
