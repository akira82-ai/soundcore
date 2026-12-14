import AppKit
import SoundcoreKit
import SwiftUI

/// 验收时找文件用：录音和日志在哪。
struct 设备页脚: View {
    let 录音目录: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("录音存在 " + 录音目录.path)
                Button("在访达中打开") { NSWorkspace.shared.activateFileViewerSelecting([录音目录]) }
            }
            Text("日志在个人目录的 Library/Logs 里，文件名以 Soundcore- 开头")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
