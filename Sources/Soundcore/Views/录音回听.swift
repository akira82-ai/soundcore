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
                Text(错误).font(.footnote).foregroundStyle(.red)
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
            Text(当前页签.空状态)
                .font(.footnote)
                .foregroundStyle(次要色)
        }
        .onAppear { 回听.打开(文件) }
        .onDisappear { 回听.暂停() }
        .task(id: 回听.正在播放) { await 回听.更新播放进度() }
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
