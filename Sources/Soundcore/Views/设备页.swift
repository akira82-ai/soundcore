import SoundcoreKit
import SwiftUI

/// #1 的临时验收页：为了在真机上验「显示电量、存储、固件」「两边都能控制录音」「自动下载」「界面上的删除入口」。
/// 只读设备控制器的状态，把操作转给它，自己不做判断。正式界面是 #5 的事，到时整页替换。
struct 设备页: View {
    let 设备: 设备控制器
    let 录音目录: URL
    @Environment(\.dismiss) private var 关闭

    /// 等着确认要删的那条。确认之前不发删除。
    @State private var 要删的编号: UInt32?
    @State private var 弹出删除确认 = false
    @State private var 显示设备管理 = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text("设备验收").bold().accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("关闭") { 关闭() }
                }
                设备连接块(设备: 设备) {
                    显示设备管理 = 设备.打开设备管理()
                }
                // 断开时控制器会把设备信息、清单清掉，连着才有得看
                if 设备.连接状态 == .已连上 {
                    设备信息块(设备: 设备)
                    录音控制块(设备: 设备)
                }
                设备清单块(设备: 设备, 要删除: { 编号 in
                    要删的编号 = 编号
                    弹出删除确认 = true
                })
                设备页脚(录音目录: 录音目录)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .groupBoxStyle(验收分组样式())
            .controlSize(.large)
        }
        .background(Color(red: 240/255, green: 240/255, blue: 242/255))
        .preferredColorScheme(.light)
        .accessibilityHidden(显示设备管理)
        .overlay {
            if 显示设备管理 {
                录音豆管理浮层(设备: 设备) {
                    设备.关闭设备管理()
                    显示设备管理 = false
                }
            }
        }
        .onDisappear {
            if 显示设备管理 {
                设备.关闭设备管理()
                显示设备管理 = false
            }
        }
        .alert("从录音豆上删除这条录音？", isPresented: $弹出删除确认) {
            Button("删除", role: .destructive) {
                if let 编号 = 要删的编号 { 设备.从录音豆删除(编号) }
                要删的编号 = nil
            }
            Button("取消", role: .cancel) { 要删的编号 = nil }
        } message: {
            Text("删了就找不回来。本机已经下载的那份不受影响。")
        }
    }
}

private struct 验收分组样式: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            configuration.label
                .padding(.leading, 2)
                .accessibilityAddTraits(.isHeader)
            configuration.content
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 7)
                .fill(Color(red: 233/255, green: 233/255, blue: 236/255))
                .padding(.top, 14)
        }
    }
}
