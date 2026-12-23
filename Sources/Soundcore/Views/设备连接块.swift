import SoundcoreKit
import SwiftUI

/// 设备验收页使用与录音匣相同的管理窗口。
struct 设备连接块: View {
    let 设备: 设备控制器
    let 打开管理: () -> Void

    var body: some View {
        GroupBox("连接") {
            HStack {
                Text("状态：\(设备.连接状态.描述)")
                if 设备.连接状态 == .已连上 {
                    Text(设备.当前设备显示名).foregroundStyle(.secondary)
                    Button("断开", role: .destructive) { 设备.断开() }
                }
                Button("管理录音豆", action: 打开管理)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
