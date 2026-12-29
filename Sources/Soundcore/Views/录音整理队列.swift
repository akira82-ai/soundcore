import SoundcoreKit
import SwiftUI

struct 录音整理队列: View {
    struct 条目: Identifiable {
        let 录音: 本机录音库.条目
        let 说明: String
        var id: UInt32 { 录音.id }
    }

    let 条目列表: [条目]
    let 当前录音: UInt32
    let 紧凑: Bool
    let 打开: (本机录音库.条目) -> Void
    @FocusState private var 焦点: UInt32?
    @State private var 悬停: UInt32?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("待处理 · \(条目列表.count)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(工作台配色.辅助操作)
                .accessibilityAddTraits(.isHeader)
            if 条目列表.isEmpty {
                Text("待处理录音已清空")
                    .font(.system(size: 12))
                    .foregroundStyle(工作台配色.次要文字)
                    .padding(6)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(条目列表) { 条目 in
                            let 已选 = 条目.id == 当前录音
                            let 执行 = { 打开(条目.录音) }
                            Button(action: 执行) {
                                HStack(spacing: 6) {
                                    Text(条目.录音.标题)
                                        .font(.system(size: 12))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(条目.说明)
                                        .font(.system(size: 11))
                                        .foregroundStyle(工作台配色.辅助操作)
                                        .lineLimit(2)
                                        .frame(maxWidth: 紧凑 ? nil : 95, alignment: .trailing)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundStyle(已选 || 悬停 == 条目.id ? 工作台配色.正文 : 工作台配色.次级正文)
                                .padding(.horizontal, 6)
                                .frame(height: 30)
                                .background(已选 || 悬停 == 条目.id ? 工作台配色.选中 : .clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .弹窗键盘按钮(执行: 执行)
                            .focused($焦点, equals: 条目.id)
                            .弹窗焦点边线(焦点 == 条目.id, 圆角: 6)
                            .onHover { 悬停 = $0 ? 条目.id : (悬停 == 条目.id ? nil : 悬停) }
                            .help(条目.录音.标题)
                            .accessibilityLabel("\(条目.录音.标题)，\(条目.说明)")
                            .accessibilityAddTraits(已选 ? .isSelected : [])
                        }
                    }
                }
                .frame(height: min(紧凑 ? 104 : 220, CGFloat(条目列表.count) * 34 - 4))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(工作台配色.导航, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(工作台配色.边线)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
    }
}
