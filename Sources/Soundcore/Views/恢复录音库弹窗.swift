import Foundation
import SoundcoreKit
import SwiftUI

struct 本地备份恢复: View {
    let 备份: 备份控制器
    let 转录: 转录控制器
    let 整理: 整理控制器
    let 设备: 设备控制器
    let 列表高度: CGFloat
    let 关闭: () -> Void
    let 显示覆盖警示: () -> Void

    static let 覆盖警示位置 = "备份恢复覆盖警示"

    @State private var 列表: [可恢复备份] = []
    @State private var 选择: 可恢复备份?
    @State private var 校验失败: [URL: String] = [:]
    @State private var 正在读取 = true
    @State private var 正在恢复 = false
    @State private var 已完成 = false
    @State private var 错误: String?
    @FocusState private var 取消聚焦: Bool
    private static let 时间格式: DateFormatter = {
        let 格式 = DateFormatter()
        格式.locale = Locale(identifier: "en_US_POSIX")
        格式.timeZone = .autoupdatingCurrent
        格式.dateFormat = "yyyy-MM-dd HH:mm"
        return 格式
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            操作
            VStack(alignment: .leading, spacing: 8) {
                if 正在恢复 {
                    Text("正在从所选备份恢复录音库…")
                    if let 进度 = 备份.恢复进度 {
                        ProgressView(value: 进度) { Text("恢复进度") }.labelsHidden()
                    } else {
                        ProgressView("恢复进度").labelsHidden()
                    }
                } else if 已完成 {
                    Text("录音库已恢复到所选备份。")
                } else {
                    if let 选择, 选择错误 == nil {
                        覆盖提示(选择)
                            .id(Self.覆盖警示位置)
                    }
                    备份列表
                    if let 错误 = 错误 ?? 选择错误 {
                        Text(错误).foregroundStyle(设置配色.警示文字).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.leading, 114)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12))
        .onAppear { DispatchQueue.main.async { 取消聚焦 = true } }
        .onChange(of: 选择?.id) { _, 新选择 in
            if 新选择 != nil, 选择错误 == nil {
                DispatchQueue.main.async { 显示覆盖警示() }
            }
        }
        .onKeyPress(.escape) {
            guard !正在恢复 else { return .handled }
            if 选择 != nil, !已完成 {
                选择 = nil
                错误 = nil
                取消聚焦 = true
            } else {
                关闭()
            }
            return .handled
        }
        .task {
            defer { 正在读取 = false }
            do { 列表 = try await 备份.列出可恢复备份() }
            catch { 错误 = error.localizedDescription }
        }
    }

    private var 选择错误: String? {
        选择.flatMap { $0.错误 ?? 校验失败[$0.id] }
    }

    @ViewBuilder private var 备份列表: some View {
        if 正在读取 {
            ProgressView("正在读取备份…").controlSize(.small)
        } else if 列表.isEmpty {
            if 错误 == nil { Text("备份文件夹里还没有备份。").foregroundStyle(设置配色.次要文字) }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("最近的备份")
                    Spacer()
                    Text("\(列表.count) 份").font(.system(size: 12)).foregroundStyle(设置配色.次要文字)
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(列表) { 备份行($0) }
                    }
                }
                .frame(height: min(列表高度, CGFloat(列表.count) * 38))
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(设置配色.边框).allowsHitTesting(false) }
            }
        }
    }

    private func 备份行(_ 条目: 可恢复备份) -> some View {
        let 已选 = 选择?.id == 条目.id
        let 选中 = {
            选择 = 条目
            错误 = nil
        }
        return Button(action: 选中) {
            HStack(spacing: 8) {
                Image(systemName: 已选 ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(已选 ? 设置配色.焦点绿 : 设置配色.次要文字)
                    .accessibilityHidden(true)
                Text(Self.时间格式.string(from: 条目.时间))
                    .monospacedDigit()
                Spacer(minLength: 6)
                if let 大小 = 条目.大小, 校验失败[条目.id] == nil {
                    Text(大小, format: .byteCount(style: .file, allowedUnits: [.kb, .mb, .gb]))
                        .foregroundStyle(设置配色.次要文字)
                        .monospacedDigit()
                    Text(条目.含音频 ? "含音频" : "无音频")
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .foregroundStyle(条目.含音频 ? 设置配色.色(0xACCDFF) : 设置配色.色(0xDFCCAE))
                        .background(条目.含音频 ? 设置配色.色(0x283952) : 设置配色.色(0x3B3333),
                                    in: RoundedRectangle(cornerRadius: 4))
                } else {
                    Text("校验失败").foregroundStyle(设置配色.警示文字)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 9)
            .frame(height: 38)
            .background(设置配色.控件底色)
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(已选 ? 设置配色.焦点绿 : 设置配色.边框)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .弹窗键盘按钮(执行: 选中)
        .modifier(设置焦点线(圆角: 5))
        .accessibilityAddTraits(已选 ? .isSelected : [])
    }

    private func 覆盖提示(_ 条目: 可恢复备份) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("注意：") + Text("将覆盖当前录音库的全部内容").bold()
            if !条目.含音频 {
                Text("这份备份不含音频文件，恢复后无法播放备份中的录音。")
            }
        }
        .foregroundStyle(设置配色.警示文字)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(设置配色.色(0x38262F), in: RoundedRectangle(cornerRadius: 7))
    }

    private var 操作: some View {
        设置行("备份操作", 间距: 5) {
            Button(已完成 ? "完成" : "取消", action: 关闭)
                .buttonStyle(备份面板按钮样式())
                .弹窗键盘按钮(执行: 关闭)
                .focusEffectDisabled()
                .focused($取消聚焦)
                .overlay {
                    if 取消聚焦 {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(设置配色.焦点绿).allowsHitTesting(false)
                    }
                }
                .disabled(正在恢复)
            if !正在恢复, !已完成 {
                Button("确认覆盖并恢复", action: 开始恢复)
                    .buttonStyle(备份面板按钮样式(主要: true))
                    .弹窗键盘按钮(执行: 开始恢复)
                    .modifier(设置焦点线())
                    .disabled(选择 == nil || 选择错误 != nil || 备份.恢复锁定)
            }
            Spacer(minLength: 0)
        }
    }

    private func 开始恢复() {
        guard let 选择 else { return }
        正在恢复 = true
        错误 = nil
        Task {
            defer {
                正在恢复 = false
                DispatchQueue.main.async { 取消聚焦 = true }
            }
            do {
                try await 备份.恢复(选择, 转录: 转录, 整理: 整理, 设备: 设备)
                已完成 = true
            } catch let 校验 as 恢复校验错误 {
                校验失败[选择.id] = 校验.localizedDescription
            } catch {
                错误 = error.localizedDescription
            }
        }
    }
}
