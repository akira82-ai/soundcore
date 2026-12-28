import AppKit
import SoundcoreKit
import SwiftUI

struct 录音豆状态卡: View {
    private enum 状态: Equatable {
        case 未连接, 正在连接, 已连接, 连接失败, 同步断开, 蓝牙异常(String)
        case 正在同步(下载进度)
        case 同步失败(UInt32)
    }

    enum 入口: Hashable {
        case 管理, 连接操作(String)
    }

    let 设备: 设备控制器
    let 焦点: FocusState<入口?>.Binding
    let 入口已消失: () -> Void
    let 打开连接: (入口) -> Void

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
        let 简洁 = 状态 == .未连接 || 状态 == .已连接
        Group {
            if 简洁 {
                管理按钮 {
                    HStack(spacing: 8) {
                        蓝牙图标
                        VStack(alignment: .leading, spacing: 3) {
                            设备名称
                            if 状态 == .未连接 {
                                状态文字("未连接")
                            } else {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 6) { 电量读数 }
                                    VStack(alignment: .leading, spacing: 2) { 电量读数 }
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        状态圆点(状态)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(minHeight: 51)
                }
                .accessibilityValue(简洁状态描述)
            } else {
                详细卡片(状态)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(height: 88, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity)
        .background(工作台配色.控件, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(异常 ? 工作台配色.错误.opacity(0.6) : 工作台配色.边线)
                .allowsHitTesting(false)
        }
        .onChange(of: 焦点.wrappedValue) { _, 值 in
            if case .连接操作(let 名称) = 值, 名称 != 当前连接操作 {
                入口已消失()
            }
        }
    }

    private func 详细卡片(_ 状态: 状态) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            管理按钮 {
                HStack(spacing: 8) {
                    蓝牙图标
                    设备名称
                    Spacer(minLength: 0)
                    状态圆点(状态)
                }
                .frame(height: 18)
            }
            VStack(alignment: .leading, spacing: 3) {
                switch 状态 {
                case .未连接, .已连接:
                    EmptyView()
                case .正在连接:
                    HStack {
                        状态文字(设备.在等上次的设备 ? "正在回连…" : "正在查找…")
                        Spacer(minLength: 0)
                        ProgressView().controlSize(.mini)
                            .accessibilityHidden(true)
                    }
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
                case .连接失败:
                    状态文字("连接失败", 失败: true)
                case .同步失败(let 编号):
                    状态文字("同步失败", 失败: true)
                    操作("重试同步", 图标: .重试) { 设备.下载(编号) }
                case .同步断开:
                    状态文字("连接已断开", 失败: true)
                }
                if let 名称 = 当前连接操作 {
                    连接操作(名称, 图标: 状态 == .连接失败 || 状态 == .同步断开 ? .重试 : .蓝牙)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func 管理按钮<内容: View>(@ViewBuilder 标签: () -> 内容) -> some View {
        Button { 打开连接(.管理) } label: {
            标签().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮 { 打开连接(.管理) }
        .focused(焦点, equals: .管理)
        .弹窗焦点边线(焦点.wrappedValue == .管理)
        .accessibilityLabel("管理录音豆")
    }

    private var 蓝牙图标: some View {
        界面图标.蓝牙.图像(16).foregroundStyle(工作台配色.次级正文)
    }

    private var 设备名称: some View {
        let 名称 = 设备.连接状态 == .已连上 ? 设备.当前设备显示名 : "录音豆"
        return Text(名称)
            .font(.system(size: 14)).foregroundStyle(工作台配色.次级正文).lineLimit(1)
            .frame(maxWidth: CGFloat(录音豆记录.备注中文字上限) * 12, alignment: .leading)
            .help(名称)
    }

    private var 简洁状态描述: String {
        guard 设备.连接状态 == .已连上 else { return "未连接" }
        let 名称 = 设备.当前设备显示名
        guard let 概况 = 设备.概况 else { return "\(名称)，已连接，电量无读数" }
        return "\(名称)，已连接，本体 \(概况.录音豆电量)%，充电仓 \(概况.充电盒电量)%"
    }

    private func 状态圆点(_ 状态: 状态) -> some View {
        Circle()
            .fill(状态颜色(状态))
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }

    private var 当前连接操作: String? {
        switch 当前状态 {
        case .正在连接 where 设备.在等上次的设备: "查看连接"
        case .蓝牙异常: "连接录音豆"
        case .连接失败: "重试连接"
        case .同步断开: "重新连接"
        default: nil
        }
    }

    private func 连接操作(_ 标题: String, 图标: 界面图标) -> some View {
        let 入口 = 入口.连接操作(标题)
        return 操作(标题, 图标: 图标) { 打开连接(入口) }
            .弹窗键盘按钮 { 打开连接(入口) }
            .focused(焦点, equals: 入口)
    }

    private func 是异常(_ 状态: 状态) -> Bool {
        switch 状态 {
        case .连接失败, .同步失败, .同步断开, .蓝牙异常: true
        default: false
        }
    }

    private func 状态颜色(_ 状态: 状态) -> Color {
        switch 状态 {
        case .已连接: 工作台配色.强调
        case .正在连接, .正在同步: 工作台配色.强调
        case .连接失败, .同步失败, .同步断开, .蓝牙异常: 工作台配色.错误
        case .未连接: 工作台配色.次要文字
        }
    }

    private func 状态文字(_ 标题: String, 失败: Bool = false) -> some View {
        Text(标题).font(.system(size: 12))
            .foregroundStyle(失败 ? 工作台配色.错误 : 工作台配色.次要文字)
    }

    private func 操作(_ 标题: String, 图标: 界面图标, 执行: @escaping () -> Void) -> some View {
        Button(action: 执行) {
            HStack(spacing: 4) {
                图标.图像(12)
                Text(标题).font(.system(size: 12)).fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 24)
            .background(工作台配色.选中, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(是异常(当前状态) ? 工作台配色.错误 : 工作台配色.强调)
    }

    @ViewBuilder
    private var 电量读数: some View {
        电量("本体", 百分比: 设备.概况?.录音豆电量)
        电量("充电仓", 百分比: 设备.概况?.充电盒电量)
    }

    private func 电量(_ 标题: String, 百分比: Int?) -> some View {
        HStack(spacing: 2) {
            Text(标题).foregroundStyle(工作台配色.次级正文).fixedSize()
            if let 百分比 {
                Text("\(百分比)%")
                    .fontWeight(.bold)
                    .foregroundStyle(电量颜色(百分比))
                    .monospacedDigit()
                    .fixedSize()
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("无电量读数")
            }
        }
        .font(.system(size: 10))
        .accessibilityElement(children: .combine)
    }

    private func 电量颜色(_ 百分比: Int) -> Color {
        switch 百分比 {
        case ...10: 工作台配色.错误
        case 11...30: .orange
        default: 工作台配色.强调
        }
    }
}
