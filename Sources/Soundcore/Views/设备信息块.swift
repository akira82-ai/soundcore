import SoundcoreKit
import SwiftUI

/// 电量、存储、固件。验收第 3 条。
struct 设备信息块: View {
    let 设备: 设备控制器

    var body: some View {
        GroupBox("设备信息") {
            if let 概况 = 设备.概况 {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    GridRow {
                        Text("录音豆电量")
                        Text("\(概况.录音豆电量)%" + (概况.录音豆在充电 ? "，充电中" : ""))
                    }
                    GridRow {
                        Text("充电盒电量")
                        Text("\(概况.充电盒电量)%" + (概况.充电盒在充电 ? "，充电中" : ""))
                    }
                    GridRow { Text("存储"); Text("已用 \(概况.已用KB / 1024) MB，共 \(概况.共KB / 1024) MB") }
                    GridRow { Text("固件"); Text(概况.固件) }
                    GridRow { Text("充电盒固件"); Text(概况.充电盒固件) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("还没拿到设备信息")
            }
        }
    }
}
