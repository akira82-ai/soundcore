import SoundcoreKit
import SwiftUI

/// 录音状态，和电脑这边能做的操作。验收第 6 条。
struct 录音控制块: View {
    let 设备: 设备控制器

    var body: some View {
        GroupBox("录音") {
            VStack(alignment: .leading, spacing: 10) {
                // 已录时长每秒刷一次
                TimelineView(.periodic(from: .now, by: 1)) { 现在 in
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        GridRow { Text("状态"); Text(状态文字) }
                        GridRow { Text("已录"); Text(时钟文字(设备.已录时长(at: 现在.date))) }
                        GridRow {
                            Text("当前这条的编号")
                            Text(设备.当前录音编号 == 0 ? "没有" : String(设备.当前录音编号))
                        }
                        GridRow {
                            Text("电脑上记的标记")
                            Text(设备.已记的标记.isEmpty ? "没有" : 设备.已记的标记.map { String(format: "%.1f 秒", $0) }.joined(separator: "、"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    if 设备.录音状态 == .暂停中 {
                        Button("继续录音") { 设备.继续录音() }.disabled(!设备.可以继续录音)
                    } else {
                        Button("开始录音") { 设备.开始录音() }.disabled(!设备.可以开始录音)
                    }
                    Button("暂停") { 设备.暂停录音() }.disabled(!设备.可以暂停录音)
                    Button("结束") { 设备.结束录音() }.disabled(!设备.可以结束录音)
                    Button("标记重点", systemImage: "star") { 设备.标记重点() }.disabled(!设备.可以标记重点)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var 状态文字: String {
        switch 设备.录音状态 {
        case .没在录: "没在录"
        case .录音中: "录音中"
        case .暂停中: "暂停中"
        }
    }

    /// 65 秒写成 1:05。
    private func 时钟文字(_ 秒: TimeInterval) -> String {
        let 整 = Int(秒)
        return String(format: "%d:%02d", 整 / 60, 整 % 60)
    }
}
