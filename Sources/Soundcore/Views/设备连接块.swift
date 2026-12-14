import SoundcoreKit
import SwiftUI

/// 连接状态，和扫描时看到的设备。
struct 设备连接块: View {
    let 设备: 设备控制器

    var body: some View {
        GroupBox("连接") {
            VStack(alignment: .leading, spacing: 8) {
                if 设备.连接失败 || 设备.同步断开 ||
                    设备.连接状态 == .没有蓝牙权限 || 设备.连接状态 == .蓝牙没开 {
                    异常提示(状态文字)
                } else {
                    Text(状态文字)
                }
                HStack {
                    if 设备.连接状态 == .已连上 {
                        Button("断开", role: .destructive) { 设备.断开() }
                    }
                    Button("重新扫描", systemImage: "arrow.clockwise") { 设备.重新扫描() }
                        .disabled(设备.连接状态 == .正在扫描)
                }
                ForEach(设备.发现的设备) { 找到的 in
                    HStack {
                        Text(找到的.名字)
                        Text(找到的.是录音豆 ? "录音豆" : "别的设备")
                        Text("信号 \(找到的.信号)")
                        Spacer()
                        Button("连接") { 设备.连接(找到的) }
                            .disabled(设备.连接状态 != .正在扫描)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var 状态文字: String {
        var 文字 = "状态：" + 设备.连接状态.描述
        if 设备.在等上次的设备 { 文字 += "（在等上次的设备）" }
        if 设备.连接状态 == .已连上 { 文字 += "：" + 设备.设备名 }
        return 文字
    }
}
