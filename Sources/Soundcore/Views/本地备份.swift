import AppKit
import SoundcoreKit
import SwiftUI

struct 本地备份按钮: View {
    let 备份: 备份控制器
    let 仅图标: Bool
    @Binding var 展开: Bool
    @Environment(\.accessibilityReduceMotion) private var 减少动态效果
    @State private var 悬停 = false

    var body: some View {
        Button { 展开.toggle() } label: {
            HStack(spacing: 6) {
                图标
                    .frame(width: 17, height: 17)
                    .accessibilityHidden(true)
                if !仅图标 {
                    Text(标题).font(.system(size: 12)).fixedSize()
                }
            }
            .foregroundStyle(颜色)
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(悬停 || 展开 ? Color(red: 0.92, green: 0.95, blue: 0.98) : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { 悬停 = $0 }
        .accessibilityLabel(标题 == "备份" ? 标题 : "备份，\(标题)")
        .help("\(标题) · \(上次备份说明(备份.上次成功))")
    }

    @ViewBuilder private var 图标: some View {
        switch 备份.当前状态 {
        case .空闲: Image(systemName: "internaldrive").font(.system(size: 15))
        case .进行中:
            if 减少动态效果 {
                界面图标.重试.图像(17)
            } else {
                TimelineView(.animation) { 时间 in
                    let 轮转 = 时间.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.95)
                    界面图标.重试.图像(17).rotationEffect(.degrees(轮转 / 0.95 * 360))
                }
            }
        case .成功: 界面图标.已整理.图像(17)
        case .失败: Image(systemName: "exclamationmark.triangle").font(.system(size: 15))
        }
    }

    private var 标题: String {
        switch 备份.当前状态 {
        case .空闲: "备份"
        case .进行中: "备份中"
        case .成功: "已备份"
        case .失败: "备份失败"
        }
    }

    private var 颜色: Color {
        switch 备份.当前状态 {
        case .空闲: Color(red: 0.35, green: 0.40, blue: 0.48)
        case .进行中: Color(red: 0.09, green: 0.35, blue: 0.79)
        case .成功: Color(red: 0.14, green: 0.43, blue: 0.31)
        case .失败: Color(red: 0.64, green: 0.18, blue: 0.22)
        }
    }
}

struct 本地备份面板: View {
    let 备份: 备份控制器
    let 关闭: () -> Void
    @State private var 草稿: 备份控制器.配置
    @State private var 配置反馈: String?
    @State private var 配置失败 = false

    private static let 时间日历: Calendar = {
        var 日历 = Calendar(identifier: .gregorian)
        日历.timeZone = .gmt
        return 日历
    }()

    init(备份: 备份控制器, 关闭: @escaping () -> Void) {
        self.备份 = 备份
        self.关闭 = 关闭
        _草稿 = State(initialValue: 备份.当前配置)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("本地备份").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("关闭", action: 关闭).keyboardShortcut(.cancelAction)
            }
            状态卡.padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 4) {
                Text("本地备份文件夹")
                HStack(spacing: 6) {
                    TextField("本地备份文件夹", text: $草稿.目录, prompt: Text("例如 ~/Documents/声笺备份"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                    Button("选择目录…", action: 选择目录)
                }
            }
            .padding(.bottom, 9)
            HStack {
                Text("自动备份")
                Spacer()
                Toggle("自动备份", isOn: $草稿.自动).labelsHidden().toggleStyle(.switch)
            }
            .frame(minHeight: 32)
            HStack {
                Text("每日备份时间")
                Spacer()
                DatePicker("每日备份时间", selection: Binding(get: { 每日时间 }, set: { 新时间 in
                    let 成分 = Self.时间日历.dateComponents([.hour, .minute], from: 新时间)
                    草稿.小时 = 成分.hour ?? 2
                    草稿.分钟 = 成分.minute ?? 0
                }), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.timeZone, Self.时间日历.timeZone)
                .disabled(!草稿.自动)
            }
            .frame(minHeight: 32)
            HStack {
                Spacer()
                Button(失败 ? "重试备份" : "立即备份") {
                    配置反馈 = nil
                    备份.立即备份()
                }
                .disabled(备份.正在备份 || 备份.当前配置.目录.isEmpty)
                Button("保存配置", action: 保存)
                    .buttonStyle(.borderedProminent)
                    .disabled(草稿.目录.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 13)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(width: 326)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.15), radius: 12, y: 8)
        .onChange(of: 草稿) { _, _ in
            配置反馈 = nil
            配置失败 = false
        }
    }

    private var 状态卡: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let 状态说明 { Text(状态说明).fixedSize(horizontal: false, vertical: true) }
            if let 配置反馈 { Text(配置反馈).foregroundStyle(配置失败 ? Color.red : Color.secondary) }
            Text(上次备份说明(备份.上次成功))
            if case .进行中(_, let 进度) = 备份.当前状态 {
                ProgressView(value: 进度)
                    .controlSize(.small)
                    .tint(.blue)
                    .accessibilityLabel("备份进度")
                    .padding(.top, 4)
            }
        }
        .foregroundStyle(失败 ? Color(red: 0.61, green: 0.20, blue: 0.25) : Color.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background((失败 ? Color.red.opacity(0.07) : Color.blue.opacity(0.06)),
                    in: RoundedRectangle(cornerRadius: 7))
    }

    private var 失败: Bool {
        if case .失败 = 备份.当前状态 { return true }
        return false
    }

    private var 状态说明: String? {
        switch 备份.当前状态 {
        case .空闲: nil
        case .进行中(let 自动, let 进度): "\(自动 ? "自动" : "手动")备份进行中 · \(进度.formatted(.percent.precision(.fractionLength(0))))"
        case .成功(let 自动): "\(自动 ? "自动" : "手动")备份完成"
        case .失败(let 说明): 说明
        }
    }

    private var 每日时间: Date {
        Date(timeIntervalSince1970: Double(草稿.小时 * 3600 + 草稿.分钟 * 60))
    }

    private func 选择目录() {
        let 选择器 = NSOpenPanel()
        选择器.title = "选择本地备份文件夹"
        选择器.prompt = "选择目录"
        选择器.canChooseDirectories = true
        选择器.canChooseFiles = false
        选择器.canCreateDirectories = true
        选择器.allowsMultipleSelection = false
        if !草稿.目录.isEmpty {
            选择器.directoryURL = URL(fileURLWithPath: (草稿.目录 as NSString).expandingTildeInPath)
        }
        if 选择器.runModal() == .OK, let 地址 = 选择器.url { 草稿.目录 = 地址.path }
    }

    private func 保存() {
        do {
            try 备份.保存(草稿)
            配置反馈 = 草稿.自动 ? "已保存 · 每日 \(String(format: "%02d:%02d", 草稿.小时, 草稿.分钟)) 自动备份" : "已保存 · 自动备份关闭"
            配置失败 = false
        } catch {
            配置反馈 = error.localizedDescription
            配置失败 = true
        }
    }
}

private func 上次备份说明(_ 时间: Date?) -> String {
    "上次成功　" + (时间?.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()) ?? "从未备份")
}
