import AppKit
import SoundcoreKit
import SwiftUI

struct 录音豆状态卡: View {
    private enum 状态: Equatable {
        case 未连接, 正在连接, 已连接, 连接失败, 同步断开, 蓝牙异常(String)
        case 正在同步(下载进度)
        case 同步失败(UInt32)
    }

    let 设备: 设备控制器
    let 打开连接: () -> Void

    private var 当前状态: 状态 {
        switch 设备.连接状态 {
        case .已连上:
            if let 进度 = 设备.下载中 { return .正在同步(进度) }
            if case .没下载下来(let 编号, _)? = 设备.最近的问题,
               设备.可以下载(编号) { return .同步失败(编号) }
            return .已连接
        case .正在连接, .正在扫描:
            return .正在连接
        case .没有蓝牙权限, .蓝牙没开:
            return .蓝牙异常(设备.连接状态.描述)
        case .没连接:
            if 设备.同步断开 { return .同步断开 }
            if 设备.连接失败 { return .连接失败 }
            return .未连接
        }
    }

    var body: some View {
        let 状态 = 当前状态
        let 异常 = 是异常(状态)
        VStack(alignment: .leading, spacing: 3) {
            Button(action: 打开连接) {
                HStack(spacing: 4) {
                    界面图标.蓝牙.图像(12).foregroundStyle(状态颜色(状态))
                    Text(设备.连接状态 == .已连上 ? 设备.当前设备显示名 : "录音豆")
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        .frame(maxWidth: CGFloat(录音豆记录.备注中文字上限) * 12, alignment: .leading)
                        .help(设备.连接状态 == .已连上 ? 设备.当前设备显示名 : "录音豆")
                    Spacer(minLength: 0)
                    Image(systemName: "slider.horizontal.3").font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("管理录音豆")

            VStack(alignment: .leading, spacing: 3) {
                switch 状态 {
                case .未连接:
                    状态文字("未连接")
                case .正在连接:
                    HStack {
                        状态文字(设备.在等上次的设备 ? "正在回连…" : "正在查找…")
                        Spacer(minLength: 0)
                        ProgressView().controlSize(.mini)
                            .accessibilityHidden(true)
                    }
                    if 设备.在等上次的设备 { 操作("查看连接", 图标: .蓝牙, 执行: 打开连接) }
                case .已连接:
                    电量("本体", 图片: "录音豆本体", 百分比: 设备.概况?.录音豆电量)
                    电量("充电仓", 图片: "录音豆充电仓", 百分比: 设备.概况?.充电盒电量)
                case .正在同步(let 进度):
                    Text("正在同步第 \(设备.同步序号) 条，共 \(设备.同步总数) 条")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Group {
                        if 进度.预期 > 0 {
                            HStack(spacing: 6) {
                                ProgressView(value: 进度.比例)
                                    .accessibilityLabel("当前录音同步进度")
                                Text(进度.比例.formatted(.percent.rounded(rule: .down).precision(.fractionLength(0))))
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                                .accessibilityLabel("当前录音同步进度")
                        }
                    }
                case .蓝牙异常(let 描述):
                    状态文字(描述, 失败: true)
                    操作("连接录音豆", 图标: .蓝牙, 执行: 打开连接)
                case .连接失败:
                    状态文字("连接失败", 失败: true)
                    操作("重试连接", 图标: .重试, 执行: 打开连接)
                case .同步失败(let 编号):
                    状态文字("同步失败", 失败: true)
                    操作("重试同步", 图标: .重试) { 设备.下载(编号) }
                case .同步断开:
                    状态文字("连接已断开", 失败: true)
                    操作("重新连接", 图标: .重试, 执行: 打开连接)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .frame(height: 88, alignment: .topLeading)
        .background(异常 ? 异常样式.底色 : .white, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(异常 ? 异常样式.边线 : Color(red: 0.86, green: 0.9, blue: 0.94))
                .allowsHitTesting(false)
        }
    }

    private func 是异常(_ 状态: 状态) -> Bool {
        switch 状态 {
        case .连接失败, .同步失败, .同步断开, .蓝牙异常: true
        default: false
        }
    }

    private func 状态颜色(_ 状态: 状态) -> Color {
        switch 状态 {
        case .已连接: .green
        case .正在连接, .正在同步: .blue
        case .连接失败, .同步失败, .同步断开, .蓝牙异常: 异常样式.文字
        case .未连接: .gray
        }
    }

    private func 状态文字(_ 标题: String, 失败: Bool = false) -> some View {
        Text(标题).font(.system(size: 12))
            .foregroundStyle(失败 ? 异常样式.文字 : .secondary)
    }

    private func 操作(_ 标题: String, 图标: 界面图标, 执行: @escaping () -> Void) -> some View {
        Button(action: 执行) {
            HStack(spacing: 4) {
                图标.图像(12)
                Text(标题).font(.system(size: 12)).fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 24)
            .background(是异常(当前状态) ? .white : Color(red: 0.95, green: 0.97, blue: 1), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(是异常(当前状态) ? AnyShapeStyle(异常样式.文字) : AnyShapeStyle(.tint))
    }

    private func 电量(_ 标题: String, 图片: String, 百分比: Int?) -> some View {
        HStack(spacing: 2) {
            if let 地址 = Bundle.录音匣资源.url(forResource: 图片, withExtension: "png"),
               let 图 = NSImage(contentsOf: 地址) {
                Image(nsImage: 图).resizable().scaledToFit()
                    .frame(width: 13, height: 16)
                    .accessibilityHidden(true)
            }
            Text(标题).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 0)
            if let 百分比 {
                Text("\(百分比)%")
                    .font(.system(size: 12))
                    .foregroundStyle(电量颜色(百分比))
                    .monospacedDigit()
                    .fixedSize()
            } else {
                Text("—").font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("无电量读数")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func 电量颜色(_ 百分比: Int) -> Color {
        switch 百分比 {
        case ...10: Color(red: 180.0 / 255, green: 35.0 / 255, blue: 24.0 / 255)
        case 11...30: Color(red: 154.0 / 255, green: 75.0 / 255, blue: 8.0 / 255)
        default: .primary
        }
    }
}
