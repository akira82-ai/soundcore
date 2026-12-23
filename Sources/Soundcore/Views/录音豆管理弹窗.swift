import AppKit
import SoundcoreKit
import SwiftUI

struct 录音豆管理弹窗: View {
    let 设备: 设备控制器
    let 关闭: () -> Void

    @State private var 搜索 = ""
    @State private var 修改设备: String?
    @State private var 确认移除: String?
    @FocusState private var 关闭已聚焦: Bool

    private let 边线 = Color(nsColor: .separatorColor).opacity(0.55)
    private var 新设备: [找到的设备] { 设备.新发现设备 }
    private var 候选列表: [找到的设备] {
        let 新标识 = Set(新设备.map(\.id))
        return 设备.管理候选.filter { 新标识.contains($0.id) || 设备.管理候选的已连接记录($0) != nil }
    }
    private var 筛选结果: [找到的设备] {
        let 词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
        guard 新设备.count > 6, !词.isEmpty else { return 候选列表 }
        return 候选列表.filter {
            设备.管理候选的已连接记录($0) != nil || 设备.正在切换设备 == $0.管理标识 ||
                "\($0.名字) \($0.识别码) \($0.管理标识)".localizedCaseInsensitiveContains(词)
        }
    }
    private var 重复短码: Set<String> {
        let 短码 = 新设备.map(\.识别码) + 设备.历史设备.map(\.识别码)
        return Set(Dictionary(grouping: 短码, by: { $0 }).filter { $0.value.count > 1 }.keys)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("管理录音豆").font(.system(size: 18, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("关闭") { 关闭() }.focused($关闭已聚焦)
            }
            列表
                .frame(height: 240)
            HStack {
                Text(底部提示).lineLimit(2).font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(height: 32, alignment: .leading)
                    .accessibilityHidden(底部提示.isEmpty)
                Spacer(minLength: 8)
                操作按钮("扫描新设备", 宽度: 96, 转圈: 设备.正在管理扫描) {
                    确认移除 = nil
                    设备.管理扫描()
                }
                .disabled(设备.正在管理扫描 || 设备.正在切换设备 != nil)
            }
        }
        .padding(22)
        .frame(width: 430)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(边线).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.16), radius: 24, y: 8)
        .onAppear { 关闭已聚焦 = true }
        .onExitCommand {
            if 修改设备 != nil { 修改设备 = nil }
            else if 确认移除 != nil { 确认移除 = nil }
            else { 关闭() }
        }
        .accessibilityElement(children: .contain)
    }

    private var 底部提示: String {
        if let 确认移除, 确认移除 == 设备.当前设备标识 { return "移除后，这台录音豆会断开" }
        if !设备.管理提示.isEmpty { return 设备.管理提示 }
        if 设备.在等上次的设备 { return "正在回连上次的录音豆…" }
        if 设备.切换受限 { return "同步结束后可切换设备" }
        if 新设备.count > 6, !搜索.isEmpty {
            let 可见数量 = 筛选结果.filter { 设备.管理候选的已连接记录($0) == nil }.count
            return "显示 \(可见数量) 台，共 \(新设备.count) 台新设备"
        }
        return ""
    }

    private var 列表: some View {
        VStack(spacing: 8) {
            if 新设备.count > 6 {
                TextField("按名称或识别码搜索新设备", text: $搜索)
                    .onChange(of: 搜索) { _, _ in 确认移除 = nil }
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    if 新设备.isEmpty, 设备.历史设备.isEmpty {
                        Text("还没有连接过的录音豆。").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(筛选结果, id: \.id) { 候选 in
                        if let 历史 = 设备.管理候选的已连接记录(候选) { 历史行(历史) }
                        else { 新设备行(候选) }
                    }
                    ForEach(设备.管理原有历史) { 历史行($0) }
                }
            }
        }
    }

    private func 历史行(_ 历史: 录音豆记录) -> some View {
        let 当前 = 设备.当前设备标识 == 历史.id
        let 附近 = 设备.附近设备(历史) != nil
        let 切换中 = 设备.正在切换设备 == 历史.id
        let 识别码 = 重复短码.contains(历史.识别码) ? 历史.id : 历史.识别码
        let 等待确认 = 确认移除 == 历史.id
        let 错误 = 设备.管理连接错误[历史.id]
        return 行(底色: 当前 ? Color(red: 239/255, green: 246/255, blue: 1) : .clear) {
            VStack(alignment: .leading, spacing: 2) {
                if 修改设备 == 历史.id {
                    录音豆备注输入框(初值: 历史.备注, 占位: 历史.名称, 标签: "设备备注 \(识别码)") { 备注 in
                        设备.保存备注(备注, 设备: 历史.id)
                        修改设备 = nil
                    } 取消: {
                        修改设备 = nil
                    }
                    .frame(height: 20)
                    .overlay(alignment: .bottom) { Rectangle().fill(边线).frame(height: 1) }
                } else {
                    Button {
                        确认移除 = nil
                        修改设备 = 历史.id
                    } label: {
                        Text(历史.显示名).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .frame(height: 20)
                    .help("编辑设备备注")
                }
                行状态(识别码, 状态: 切换中 ? "正在连接" : 错误 ?? (当前 ? "已连接" : 附近 ? "附近可连接" : "离线"),
                     失败: 错误 != nil)
            }
            .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 4)
            if (!当前 && 附近) || 切换中 {
                连接按钮(识别码, 切换中: 切换中, 重试: 错误 != nil) {
                    设备.切换设备(历史)
                }
            }
            操作按钮("移除", 确认: 等待确认) {
                // 移除键只经按钮触发，按住回车不会把确认状态当成下一次操作。
                if let 事件 = NSApp.currentEvent, 事件.type == .keyDown, 事件.isARepeat { return }
                if 等待确认 {
                    确认移除 = nil
                    if 修改设备 == 历史.id { 修改设备 = nil }
                    设备.移除设备(历史)
                } else {
                    确认移除 = 历史.id
                }
            }
            .disabled(设备.正在切换设备 != nil || (当前 && 设备.切换受限))
            .accessibilityLabel(等待确认 ? "确认移除 \(识别码)\(当前 ? "，当前设备将断开" : "")" : "移除 \(识别码)")
            .help(等待确认 && 当前 ? "确认移除，当前设备将断开" : 等待确认 ? "确认移除" : "移除")
            .background {
                if 等待确认 { 确认取消监听 { 确认移除 = nil } }
            }
        }
    }

    private func 新设备行(_ 候选: 找到的设备) -> some View {
        let 识别码 = 重复短码.contains(候选.识别码) ? 候选.管理标识 : 候选.识别码
        let 切换中 = 设备.正在切换设备 == 候选.管理标识
        let 错误 = 设备.管理连接错误[候选.管理标识]
        return 行(底色: Color(red: 247/255, green: 249/255, blue: 243/255)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(候选.名字).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                行状态(识别码, 状态: 切换中 ? "正在连接" : 错误 ?? "新设备", 失败: 错误 != nil)
            }
            Spacer(minLength: 4)
            连接按钮(识别码, 切换中: 切换中, 重试: 错误 != nil) { 设备.连接新设备(候选) }
        }
    }

    private func 行状态(_ 识别码: String, 状态: String, 失败: Bool) -> some View {
        Text("\(识别码) · \(状态)")
            .font(.caption)
            .foregroundStyle(失败 ? Color.red : Color.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help("\(识别码) · \(状态)")
    }

    private func 连接按钮(_ 识别码: String, 切换中: Bool, 重试: Bool, 操作: @escaping () -> Void) -> some View {
        操作按钮(重试 ? "重试" : "连接", 转圈: 切换中) {
            确认移除 = nil
            操作()
        }
        .disabled(设备.切换受限 || 设备.正在切换设备 != nil || 设备.正在管理扫描 || 设备.连接状态 == .正在连接)
        .accessibilityLabel("\(切换中 ? "正在连接" : 重试 ? "重试连接" : "连接")录音豆 \(识别码)")
    }

    private func 行<内容: View>(底色: Color, @ViewBuilder 内容: () -> 内容) -> some View {
        HStack(spacing: 4) {
            if let 图片 = Bundle.录音匣资源.url(forResource: "录音豆本体", withExtension: "png"),
               let 图 = NSImage(contentsOf: 图片) {
                Image(nsImage: 图).resizable().scaledToFit().frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                    .padding(.trailing, 6)
            }
            内容()
        }
        .padding(.horizontal, 10)
        .frame(height: 54)
        .background(底色, in: RoundedRectangle(cornerRadius: 8))
        .background {
            Rectangle().fill(.clear).contentShape(Rectangle())
                .onTapGesture { 确认移除 = nil }
                .accessibilityHidden(true)
        }
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(边线).allowsHitTesting(false) }
    }

    private func 操作按钮(_ 标题: String, 宽度: CGFloat = 40, 转圈: Bool = false,
                        确认: Bool = false, 操作: @escaping () -> Void) -> some View {
        Button(action: 操作) {
            Group {
                if 转圈 { ProgressView().controlSize(.small).accessibilityHidden(true) }
                else if 确认 { Image(systemName: "checkmark").foregroundStyle(.red) }
                else { Text(标题).font(.system(size: 12)) }
            }
            .frame(width: 宽度, height: 28)
            .background(确认 ? Color(red: 252/255, green: 232/255, blue: 230/255) : .clear,
                        in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(边线).allowsHitTesting(false) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(转圈 ? "正在\(标题)" : 标题)
    }
}


private struct 录音豆备注输入框: NSViewRepresentable {
    let 初值: String
    let 占位: String
    let 标签: String
    let 提交: (String) -> Void
    let 取消: () -> Void

    func makeCoordinator() -> 协调器 { 协调器(self) }

    func makeNSView(context: Context) -> NSTextField {
        let 输入框 = NSTextField(string: 初值)
        输入框.placeholderString = 占位
        输入框.setAccessibilityLabel(标签)
        输入框.font = .systemFont(ofSize: 13, weight: .semibold)
        输入框.isBordered = false
        输入框.drawsBackground = false
        输入框.focusRingType = .none
        输入框.usesSingleLineMode = true
        输入框.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        输入框.delegate = context.coordinator
        DispatchQueue.main.async { [weak 输入框] in
            guard let 输入框, let 窗口 = 输入框.window, 窗口.makeFirstResponder(输入框) else { return }
            let 编辑器 = 输入框.currentEditor()
            编辑器?.selectedRange = NSRange(location: 输入框.stringValue.utf16.count, length: 0)
        }
        return 输入框
    }

    func updateNSView(_ 输入框: NSTextField, context: Context) {
        context.coordinator.视图 = self
    }

    @MainActor
    final class 协调器: NSObject, NSTextFieldDelegate {
        var 视图: 录音豆备注输入框

        init(_ 视图: 录音豆备注输入框) { self.视图 = 视图 }

        func controlTextDidChange(_ 通知: Notification) {
            guard let 输入框 = 通知.object as? NSTextField,
                  let 编辑器 = 输入框.currentEditor() as? NSTextView, !编辑器.hasMarkedText() else { return }
            let 文字 = 录音豆记录.限制备注(编辑器.string)
            guard 文字 != 编辑器.string else { return }
            let 光标 = min(编辑器.selectedRange().location, 文字.utf16.count)
            编辑器.string = 文字
            编辑器.setSelectedRange(NSRange(location: 光标, length: 0))
        }

        func control(_ 控件: NSControl, textView: NSTextView, doCommandBy 指令: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch 指令 {
            case #selector(NSResponder.insertNewline(_:)):
                视图.提交(textView.string)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                视图.取消()
                return true
            default:
                return false
            }
        }
    }
}
