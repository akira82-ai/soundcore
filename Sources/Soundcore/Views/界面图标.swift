import AppKit
import SwiftUI

@MainActor
enum 界面图标: String, CaseIterable {
    case 录音匣 = "inbox"
    case 波形 = "audio-lines"
    case 待整理 = "list-todo"
    case 已整理 = "circle-check"
    case 回收站 = "trash"
    case 星形 = "star"
    case 实心星 = "star-filled"
    case 向下箭头 = "chevron-down"
    case 搜索 = "search"
    case 播放 = "play"
    case 暂停 = "pause"
    case 旗形 = "flag"
    case 蓝牙 = "bluetooth"
    case 多选 = "list-checks"
    case 闪光 = "sparkles"
    case 勾选 = "check"
    case 重试 = "refresh-cw"

    private static let 资源 = Dictionary(uniqueKeysWithValues: allCases.map { 图标 in
        (图标, 读取图片(图标.rawValue, 扩展名: "svg", 子目录: "Lucide"))
    })

    private static let 品牌图片 = 读取图片("声笺", 扩展名: "png")

    static var 品牌图像: some View {
        Image(nsImage: 品牌图片)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }

    func 图像(_ 尺寸: CGFloat = 16) -> some View {
        Image(nsImage: Self.资源[self]!)
            .renderingMode(self == .星形 || self == .实心星 ? .original : .template)
            .resizable()
            .scaledToFit()
            .frame(width: 尺寸, height: 尺寸)
            .accessibilityHidden(true)
    }

    private static func 读取图片(_ 名称: String, 扩展名: String, 子目录: String? = nil) -> NSImage {
        let 地址 = Bundle.录音匣资源.url(forResource: 名称, withExtension: 扩展名, subdirectory: 子目录)
        guard let 地址, let 图 = NSImage(contentsOf: 地址) else {
            preconditionFailure("无法读取界面图标：\(名称).\(扩展名)")
        }
        return 图
    }
}
