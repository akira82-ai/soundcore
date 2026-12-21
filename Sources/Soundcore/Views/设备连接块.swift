import AppKit
import SoundcoreKit
import SwiftUI

/// 设备验收页使用同一个设备选择和回连流程。
struct 设备连接块: View {
    let 设备: 设备控制器
    @State private var 显示连接 = false

    var body: some View {
        GroupBox("连接") {
            HStack {
                Text("状态：\(设备.连接状态.描述)")
                if 设备.连接状态 == .已连上 {
                    Text(设备.设备名).foregroundStyle(.secondary)
                    Button("断开", role: .destructive) { 设备.断开() }
                } else {
                    Button("连接录音豆") {
                        设备.连接录音豆()
                        显示连接 = 设备.连接阶段 != nil
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $显示连接, onDismiss: 设备.关闭连接窗口) {
            if let 阶段 = 设备.连接阶段 {
                设备连接弹窗(设备: 设备, 阶段: 阶段) { 显示连接 = false }
            }
        }
        .onChange(of: 设备.连接阶段) { _, 阶段 in
            if 阶段 == nil { 显示连接 = false }
        }
    }
}

struct 设备连接弹窗: View {
    let 设备: 设备控制器
    let 阶段: 设备连接阶段
    let 关闭: () -> Void

    private let 边线 = Color(nsColor: .separatorColor).opacity(0.55)
    @FocusState private var 关闭已聚焦: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(标题).font(.system(size: 18, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("关闭", action: 关闭).focused($关闭已聚焦)
            }
            内容
                .frame(minHeight: 94, alignment: .topLeading)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                操作
            }
        }
        .padding(22)
        .frame(width: 430)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(边线).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.16), radius: 24, y: 8)
        .onAppear { 关闭已聚焦 = true }
        .onExitCommand(perform: 关闭)
        .accessibilityElement(children: .contain)
    }

    private var 标题: String {
        switch 阶段 {
        case .查找设备: "正在查找录音豆"
        case .选择设备: "发现 \(设备.发现的设备.count) 台录音豆"
        case .未找到设备: "未找到录音豆"
        case .首次配对不可用: "首次配对不可用"
        case .正在回连: "正在回连上次的录音豆"
        case .已回连: "已回连上次的录音豆"
        case .回连失败: "录音豆回连失败"
        case .蓝牙不可用(let 状态): 状态.描述
        }
    }

    @ViewBuilder
    private var 内容: some View {
        switch 阶段 {
        case .查找设备:
            等待提示("请把录音豆和充电仓放在电脑附近。")
        case .选择设备:
            let 找到的 = 设备.发现的设备
            let 需要完整标识 = Set(Dictionary(grouping: 找到的, by: \.识别码).filter { $0.value.count > 1 }.keys)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(找到的) { 候选 in
                        let 识别码 = 需要完整标识.contains(候选.识别码) ? (候选.MAC ?? 候选.id.uuidString) : 候选.识别码
                        HStack(spacing: 10) {
                            图片("录音豆本体", 大小: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("录音豆").fontWeight(.semibold)
                                Text("识别码 \(识别码)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Button("连接") { 设备.连接(候选) }
                                .accessibilityLabel("连接录音豆 \(识别码)")
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 54)
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线).allowsHitTesting(false) }
                    }
                }
            }
            .frame(height: CGFloat(min(240, max(54, 找到的.count * 62 - 8))))
        case .未找到设备:
            Text("请确认录音豆有电、已开启电脑的蓝牙，再重新扫描。").foregroundStyle(.secondary)
        case .首次配对不可用(let 候选):
            HStack(spacing: 14) {
                图片("录音豆充电仓", 大小: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text("录音豆 · \(候选.识别码)").fontWeight(.semibold)
                    Text("声笺暂时无法发送配对请求并接收充电仓的按键确认。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 9))
        case .正在回连:
            等待提示("请把上次使用的录音豆放在电脑附近。")
        case .已回连(let 识别码):
            Text(识别码.map { "录音豆 · \($0)" } ?? "录音豆").foregroundStyle(.secondary)
        case .回连失败:
            Text("请检查上次使用的录音豆是否在附近，再重试。").foregroundStyle(.secondary)
        case .蓝牙不可用(let 状态):
            Text(状态 == .没有蓝牙权限 ? "请在系统设置中允许声笺使用蓝牙。" : "请打开电脑的蓝牙，再重试。")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var 操作: some View {
        switch 阶段 {
        case .查找设备, .正在回连:
            EmptyView()
        case .选择设备:
            Button("重新扫描", action: 设备.重新扫描)
        case .未找到设备:
            Button("重新扫描", action: 设备.重新扫描).buttonStyle(.borderedProminent)
        case .首次配对不可用:
            Button("返回列表", action: 设备.返回设备列表)
        case .已回连:
            Button("完成", action: 关闭).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .回连失败, .蓝牙不可用:
            Button("重新扫描", action: 设备.重新扫描)
            Button("重试", action: 设备.连接录音豆).buttonStyle(.borderedProminent)
        }
    }

    private func 等待提示(_ 文案: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(文案).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func 图片(_ 名称: String, 大小: CGFloat) -> some View {
        if let 地址 = Bundle.录音匣资源.url(forResource: 名称, withExtension: "png"),
           let 图 = NSImage(contentsOf: 地址) {
            Image(nsImage: 图)
                .resizable()
                .scaledToFit()
                .frame(width: 大小, height: 大小)
                .accessibilityHidden(true)
        }
    }
}
