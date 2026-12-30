import SwiftUI
import WebKit

struct 摘要编辑器: View {
    let 正文: String
    var 编辑: ((String) -> Void)?
    var 失焦: (() -> Void)?
    let 打开预览: (String, @escaping () -> Void) -> Void
    @State private var 高度: CGFloat = 28
    @State private var 错误: String?

    var body: some View {
        Group {
            if let 错误 {
                异常提示("摘要编辑器加载失败 · \(错误)")
                Text(正文).textSelection(.enabled)
            } else {
                文稿网页(正文: 正文, 编辑: 编辑, 失焦: 失焦, 打开预览: 打开预览,
                     高度: $高度, 错误: $错误)
                .frame(height: 高度)
            }
        }
    }
}

struct 摘要图预览: View {
    let 图块: String
    let 可用尺寸: CGSize
    let 关闭: () -> Void
    @FocusState private var 关闭聚焦: Bool
    @State private var 实际大小 = false
    @State private var 错误: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("摘要图预览").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("图片缩放", selection: $实际大小) {
                    Text("适应窗口").tag(false)
                    Text("实际大小").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .disabled(错误 != nil)
                Button("关闭") { 关闭() }
                    .keyboardShortcut(.cancelAction)
                    .focused($关闭聚焦)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            if let 错误 {
                异常提示("摘要图无法显示 · \(错误)")
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                文稿网页(正文: 图块, 实际大小: 实际大小, 关闭预览: 关闭,
                     高度: .constant(0), 错误: $错误)
            }
        }
        .frame(width: min(1128, 可用尺寸.width - 32), height: min(480, 可用尺寸.height))
        .background(Color(red: 28 / 255, green: 28 / 255, blue: 28 / 255))
        .clipShape(.rect(cornerRadius: 8))
        .shadow(color: Color(red: 8 / 255, green: 10 / 255, blue: 21 / 255).opacity(0.37), radius: 35, y: 18)
        .onExitCommand(perform: 关闭)
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            关闭聚焦 = true
        }
    }
}

private struct 文稿网页: NSViewRepresentable {
    let 正文: String
    var 编辑: ((String) -> Void)?
    var 失焦: (() -> Void)?
    var 打开预览: ((String, @escaping () -> Void) -> Void)?
    var 实际大小: Bool?
    var 关闭预览: (() -> Void)?
    @Binding var 高度: CGFloat
    @Binding var 错误: String?

    func makeCoordinator() -> 桥接 { 桥接(self) }

    func makeNSView(context: Context) -> WKWebView {
        let 配置 = WKWebViewConfiguration()
        配置.websiteDataStore = .nonPersistent()
        配置.userContentController.add(context.coordinator, name: "summary")
        let 网页: WKWebView
        if 实际大小 == nil {
            网页 = 摘要网页(frame: .zero, configuration: 配置)
            网页.focusRingType = .none
        } else {
            网页 = WKWebView(frame: .zero, configuration: 配置)
        }
        网页.underPageBackgroundColor = .clear
        网页.navigationDelegate = context.coordinator
        let 入口 = Bundle.录音匣资源.resourceURL!
            .appendingPathComponent("摘要编辑器/index.html")
        context.coordinator.入口 = 入口
        网页.loadFileURL(入口, allowingReadAccessTo: 入口.deletingLastPathComponent())
        return 网页
    }

    func updateNSView(_ 网页: WKWebView, context: Context) {
        if let 摘要 = 网页 as? 摘要网页 {
            摘要.允许交互 = context.environment.isEnabled
        }
        context.coordinator.界面 = self
        context.coordinator.更新(网页)
    }

    static func dismantleNSView(_ 网页: WKWebView, coordinator: 桥接) {
        网页.configuration.userContentController.removeScriptMessageHandler(forName: "summary")
        网页.navigationDelegate = nil
    }

    final class 桥接: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var 界面: 文稿网页
        var 入口: URL?
        private var 已加载 = false
        private var 渲染中 = false
        private var 已显示: String?
        private var 已显示实际大小: Bool?

        init(_ 界面: 文稿网页) { self.界面 = 界面 }

        func webView(_ 网页: WKWebView, decidePolicyFor 动作: WKNavigationAction) async -> WKNavigationActionPolicy {
            动作.targetFrame?.isMainFrame == true && 动作.request.url == 入口 ? .allow : .cancel
        }

        func webView(_ 网页: WKWebView, didFinish 导航: WKNavigation!) {
            已加载 = true
            更新(网页)
        }

        func webView(_ 网页: WKWebView, didFailProvisionalNavigation 导航: WKNavigation!, withError 错误: Error) {
            界面.错误 = 错误.localizedDescription
        }

        func webViewWebContentProcessDidTerminate(_ 网页: WKWebView) {
            界面.错误 = "网页进程已退出"
        }

        func 更新(_ 网页: WKWebView) {
            let 正文 = 界面.正文.trimmingCharacters(in: .whitespacesAndNewlines)
            let 实际大小 = 界面.实际大小
            guard 已加载, !渲染中, 正文 != 已显示 || 实际大小 != 已显示实际大小 else { return }
            let 脚本: String
            let 参数: [String: Any]
            if let 实际大小 {
                if 正文 == 已显示 {
                    脚本 = "window.resizeSummaryFigure(actualSize)"
                    参数 = ["actualSize": 实际大小]
                } else {
                    脚本 = "await window.renderSummaryFigure(markdown, actualSize)"
                    参数 = ["markdown": 正文, "actualSize": 实际大小]
                }
            } else {
                脚本 = "await window.renderSummary(markdown, readOnly)"
                参数 = ["markdown": 正文, "readOnly": 界面.编辑 == nil]
            }
            已显示 = 正文
            已显示实际大小 = 实际大小
            渲染中 = true
            网页.callAsyncJavaScript(
                脚本,
                arguments: 参数,
                in: nil, in: .page
            ) { [weak self, weak 网页] 结果 in
                guard let self, let 网页 else { return }
                渲染中 = false
                switch 结果 {
                case .success: 更新(网页)
                case .failure(let 错误): 界面.错误 = 错误.localizedDescription
                }
            }
        }

        func userContentController(_ 控制器: WKUserContentController, didReceive 消息: WKScriptMessage) {
            guard 消息.frameInfo.isMainFrame, 消息.frameInfo.request.url == 入口,
                  let 数据 = 消息.body as? [String: Any], let 类型 = 数据["kind"] as? String else { return }
            switch 类型 {
            case "height":
                guard 界面.实际大小 == nil,
                      let 高度 = 数据["value"] as? Double, 高度.isFinite, 高度 >= 0 else { return }
                界面.高度 = max(28, 高度)
            case "edit":
                guard let 编辑 = 界面.编辑, let 正文 = 数据["value"] as? String else { return }
                已显示 = 正文.trimmingCharacters(in: .whitespacesAndNewlines)
                编辑(正文)
            case "blur":
                界面.失焦?()
            case "preview":
                guard let 打开 = 界面.打开预览, let 图块 = 数据["value"] as? String,
                      let 网页 = 消息.webView else { return }
                打开(图块) { [weak 网页] in
                    guard let 网页, let 窗口 = 网页.window else { return }
                    窗口.makeFirstResponder(网页)
                    网页.evaluateJavaScript("window.focusSummaryFigureTrigger?.()")
                }
            case "closePreview":
                界面.关闭预览?()
            default:
                break
            }
        }
    }
}

private final class 摘要网页: WKWebView {
    private var 纵向手势: Bool?
    var 允许交互 = true {
        didSet {
            guard !允许交互, let 窗口 = window, let 焦点 = 窗口.firstResponder as? NSView,
                  焦点.isDescendant(of: self) else { return }
            窗口.makeFirstResponder(nil)
        }
    }

    override var canBecomeKeyView: Bool { 允许交互 && super.canBecomeKeyView }
    override var acceptsFirstResponder: Bool { 允许交互 && super.acceptsFirstResponder }

    override func hitTest(_ point: NSPoint) -> NSView? {
        允许交互 ? super.hitTest(point) : nil
    }

    override func scrollWheel(with 事件: NSEvent) {
        let 分段手势 = !事件.phase.isEmpty || !事件.momentumPhase.isEmpty
        if 事件.phase == .mayBegin || 事件.phase == .began || !分段手势 {
            纵向手势 = nil
        }

        let 横向 = abs(事件.scrollingDeltaX)
        let 纵向 = abs(事件.scrollingDeltaY)
        if 纵向手势 == nil, 横向 > 0 || 纵向 > 0 {
            纵向手势 = 纵向 >= 横向
        }

        // 摘要网页按正文高度展开，由外层详情处理纵向滚动。
        if 纵向手势 == true, let 外层滚动 = enclosingScrollView {
            外层滚动.scrollWheel(with: 事件)
        } else {
            super.scrollWheel(with: 事件)
        }
    }
}
