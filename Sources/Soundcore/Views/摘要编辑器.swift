import SwiftUI
import WebKit

struct 摘要编辑器: View {
    let 正文: String
    var 编辑: ((String) -> Void)?
    var 失焦: (() -> Void)?
    @State private var 高度: CGFloat = 28
    @State private var 错误: String?

    var body: some View {
        if let 错误 {
            异常提示("摘要编辑器加载失败 · \(错误)")
            Text(正文).textSelection(.enabled)
        } else {
            文稿网页(正文: 正文, 编辑: 编辑, 失焦: 失焦, 高度: $高度, 错误: $错误)
                .frame(height: 高度)
        }
    }
}

private struct 文稿网页: NSViewRepresentable {
    let 正文: String
    let 编辑: ((String) -> Void)?
    let 失焦: (() -> Void)?
    @Binding var 高度: CGFloat
    @Binding var 错误: String?

    func makeCoordinator() -> 桥接 { 桥接(self) }

    func makeNSView(context: Context) -> WKWebView {
        let 配置 = WKWebViewConfiguration()
        配置.websiteDataStore = .nonPersistent()
        配置.userContentController.add(context.coordinator, name: "summary")
        let 网页 = 摘要网页(frame: .zero, configuration: 配置)
        网页.underPageBackgroundColor = .clear
        网页.navigationDelegate = context.coordinator
        let 入口 = Bundle.module.resourceURL!
            .appendingPathComponent("摘要编辑器/index.html")
        context.coordinator.入口 = 入口
        网页.loadFileURL(入口, allowingReadAccessTo: 入口.deletingLastPathComponent())
        return 网页
    }

    func updateNSView(_ 网页: WKWebView, context: Context) {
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
            guard 已加载, !渲染中, 正文 != 已显示 else { return }
            已显示 = 正文
            渲染中 = true
            网页.callAsyncJavaScript(
                "await window.renderSummary(markdown, readOnly)",
                arguments: ["markdown": 正文, "readOnly": 界面.编辑 == nil],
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
                guard let 高度 = 数据["value"] as? Double, 高度.isFinite, 高度 >= 0 else { return }
                界面.高度 = max(28, 高度)
            case "edit":
                guard let 编辑 = 界面.编辑, let 正文 = 数据["value"] as? String else { return }
                已显示 = 正文.trimmingCharacters(in: .whitespacesAndNewlines)
                编辑(正文)
            case "blur":
                界面.失焦?()
            default:
                break
            }
        }
    }
}

private final class 摘要网页: WKWebView {
    private var 纵向手势: Bool?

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
