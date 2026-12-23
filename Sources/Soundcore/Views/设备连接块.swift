import SoundcoreKit
import SwiftUI

/// 设备验收页使用与录音匣相同的管理窗口。
struct 设备连接块: View {
    let 设备: 设备控制器
    @State private var 显示连接 = false

    var body: some View {
        GroupBox("连接") {
            HStack {
                Text("状态：\(设备.连接状态.描述)")
                if 设备.连接状态 == .已连上 {
                    Text(设备.当前设备显示名).foregroundStyle(.secondary)
                    Button("断开", role: .destructive) { 设备.断开() }
                }
                Button("管理录音豆") { 显示连接 = 设备.打开设备管理() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $显示连接, onDismiss: 设备.关闭设备管理) {
            录音豆管理弹窗(设备: 设备) { 显示连接 = false }
        }
    }
}
