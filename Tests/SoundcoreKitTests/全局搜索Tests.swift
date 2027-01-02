import Foundation
import Testing
@testable import SoundcoreKit

@Test func 全局搜索标记五类命中并区分同名标签的去向() {
    let 事项 = UUID()
    let 文字稿 = 转录控制器.文字稿(采样率: 100, 段落列表: [
        .init(开始帧: 720_000, 结束帧: 720_100, 文字: "两小时后的试点")
    ])
    let 录音 = 全局搜索.资料(编号: 42, 标题: "试点会议",
                         标签: [(.摘要, "试点"), (.待办, "试点"), (.文字稿, "试点")], 摘要: "试点范围",
                         事项: [(事项, "提交试点方案")], 文字稿: 文字稿)

    let 命中 = 全局搜索.查找([录音], 关键词: "试点")
    #expect(命中.map(\.位置) == [.标题, .标签(.摘要, 名称: "试点"), .标签(.待办, 名称: "试点"),
                             .标签(.文字稿, 名称: "试点"), .摘要, .关键事项(事项), .文字稿(720_000)])
    #expect(命中.map(\.页面) == [nil, .摘要, .待办, .文字稿, .摘要, .待办, nil])
    #expect(命中.map(\.事项) == [nil, nil, nil, nil, nil, 事项, nil])
    #expect(命中.last?.帧 == 720_000)
    #expect(命中.last?.秒数 == 7_200)
    #expect(全局搜索.查找([录音], 关键词: "无匹配").isEmpty)
}

@Test func 全局搜索保留中文片段且限制结果数() {
    let 原文 = String(repeating: "背景说明。", count: 30) + "关键原话：" + String(repeating: "后续。", count: 60)
    let 录音 = (1...24).map { 编号 in
        全局搜索.资料(编号: UInt32(编号), 标题: "录音 \(编号)", 标签: [], 摘要: 原文,
                  事项: [], 文字稿: nil)
    }
    let 命中 = 全局搜索.查找(录音, 关键词: "关键原话")
    #expect(命中.map(\.编号) == Array(UInt32(1)...20))
    #expect(命中.first?.片段.contains("关键原话") == true)
    #expect(命中.first?.片段.hasPrefix("…") == true)
    #expect(命中.first?.片段.hasSuffix("…") == true)
    #expect(全局搜索.查找(录音, 关键词: "").map(\.位置) == Array(repeating: .最近录音, count: 20))
}
